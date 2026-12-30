#!/usr/bin/env python3
"""Compile the pinned v25.1 source with bounded allocation/ownership handling,
once per firmware in magic.h. The payload picks the blob for the running
firmware, so one PKG covers every firmware the loader has offsets for."""
import json
import os
import subprocess
import sys
from pathlib import Path

from atv_lib.kexec import (
    build_kexec_manifest,
    fw_code_from_define,
    kexec_confirmed_check,
    loader_source_fingerprint,
    parse_magic_defines,
    per_fw_cache_hit,
    render_kexec_images_h,
    try_kexec_cache,
)

root=Path(__file__).resolve().parent
loader_root=root/'loader-source'
out=Path(sys.argv[1]).resolve();out.mkdir(parents=True,exist_ok=True)
source=root/'loader-source/linux/ps4-kexec-common'

# Loader switches mirrored from source/build-id.h into kexec CFLAGS.
FLAG_NAMES=('ATV_L1_PREJUMP_DRY_RUN','ATV_L2_SKIP_MTRR','ATV_L2_SKIP_ORBIS_IDENT',
    'ATV_L2_SKIP_PAGE0_MEMSET','ATV_SKIP_GPU_FW','ATV_SKIP_GPU_FREQ','ATV_MINIMAL_GPU_VRAM',
    'ATV_MINIMAL_GPU_SOFTRESET','ATV_MINIMAL_GPU_SDMA_RESET','ATV_MINIMAL_STOCK_BAIKAL',
    'ATV_ORBIS_GPU_CLEAR','ATV_ORBIS_GPU_HALT','ATV_WLANBT_RESET','ATV_STOCK_BAIKAL_MSI',
    'ATV_STOCK_BAIKAL_DMA_OFF','ATV_LAND_WITHOUT_RESERVE')
def _loader_flags():
    bid=(root/'source'/'build-id.h').read_text()
    return {n: ('1' if (f'#define {n} 1' in bid or f'#define {n}\t1' in bid) else '0') for n in FLAG_NAMES}

def _loader_fp():
    # b280: the switches are part of the cache key. Before, a build-id.h flag
    # flip (e.g. ATV_MINIMAL_STOCK_BAIKAL) hit the cache and shipped the old loader.
    return {'src': loader_source_fingerprint(loader_root), 'flags': _loader_flags()}

flags_file=out/'kexec-flags.json'
cur_flags=json.dumps(_loader_flags(),sort_keys=True)
if not flags_file.is_file() or flags_file.read_text()!=cur_flags:
    os.environ['ATV_KEXEC_FORCE']='1'
    print('kexec: loader switches changed (or unknown) -> rebuilding:', cur_flags)

if try_kexec_cache(out, loader_root):
    stamp=out/'kexec-build.json'
    header=out/'kexec-images.h'
    old=json.loads(stamp.read_text())
    n=len(old.get('images') or {})
    print(f'kexec: cache hit ({n} firmware, {header.stat().st_size} bytes header)')
    sys.exit(0)
# The 13.52 blob is pinned so loader changes are deliberate. 86ab8e60 was the
# console-confirmed 1.1 loader; 2be911d9 stages the kernel and initramfs in
# pieces (no large contiguous block, the cause of error 12), reports memory
# diagnostics, and is pending
# its console boot test.
# Ubuntu 24.04 + gcc 13 (Docker amd64); pin tracks current loader (incl. piece staging / initrd high).
CONFIRMED={1352:'60e9cac4b2d698f8cdd9f48b810228e7280b27c39a2be8386c26657cdee67bcd'}
defines=parse_magic_defines((root/'loader-source/linux/magic.h').read_text())
assert len(defines)==20,defines
def build(define,directory):
    directory.mkdir(parents=True, exist_ok=True)
    src_sig=json.dumps(_loader_fp(),sort_keys=True)
    cached=per_fw_cache_hit(directory, src_sig)
    bin_out=directory/'kexec.bin'
    if cached:
        return bin_out.read_bytes()
    if bin_out.is_file():
        subprocess.run(['make','-s','-C',str(source),'FW_DEFINE='+define,'BUILD_DIR='+str(directory),'clean'],check=True)
    # Mirror L1/L2 flags from source/build-id.h into kexec CFLAGS.
    f=_loader_flags()
    l1,l2m,l2i,l2p,sgf,sfreq,mgv,mgs,msd,msb,ogc,ogh=(f[n] for n in FLAG_NAMES[:12])
    wbt=f['ATV_WLANBT_RESET']  # b283: Marvell WLAN/BT reset under MINIMAL
    smsi=f['ATV_STOCK_BAIKAL_MSI']  # stock linux-1024mb: MSI off on Baikal funcs 0-7
    dma=f['ATV_STOCK_BAIKAL_DMA_OFF']  # b320: clear Bus Master Enable on Baikal funcs 0-7 (stop in-flight DMA)
    lnr=f['ATV_LAND_WITHOUT_RESERVE']  # b320: gather at the fixed dest without an Orbis reservation (stock-loader parity)
    extra=(
        '-fcf-protection=none -mno-sse -mno-sse2 -mno-mmx -msoft-float '
        '-Wa,--noexecstack -Wl,--no-warn-rwx-segments '
        f'-DATV_L1_PREJUMP_DRY_RUN={l1} -DATV_L2_SKIP_MTRR={l2m} '
        f'-DATV_L2_SKIP_ORBIS_IDENT={l2i} -DATV_L2_SKIP_PAGE0_MEMSET={l2p} '
        f'-DATV_SKIP_GPU_FW={sgf} -DATV_SKIP_GPU_FREQ={sfreq} '
        f'-DATV_MINIMAL_GPU_VRAM={mgv} -DATV_MINIMAL_GPU_SOFTRESET={mgs} '
        f'-DATV_MINIMAL_GPU_SDMA_RESET={msd} -DATV_MINIMAL_STOCK_BAIKAL={msb} '
        f'-DATV_ORBIS_GPU_CLEAR={ogc} -DATV_ORBIS_GPU_HALT={ogh} '
        f'-DATV_WLANBT_RESET={wbt} -DATV_STOCK_BAIKAL_MSI={smsi} '
        f'-DATV_STOCK_BAIKAL_DMA_OFF={dma} '
        f'-DATV_LAND_WITHOUT_RESERVE={lnr}'
    )
    subprocess.run(['make','-s','-C',str(source),'FW_DEFINE='+define,'BUILD_DIR='+str(directory),
        'EXTRA_CFLAGS='+extra],check=True)
    (directory/'.source_stamp').write_text(src_sig)
    blob=(directory/'kexec.bin').read_bytes()
    assert 0<len(blob)<128*1024
    elf=directory/'kexec.elf'
    relocations=subprocess.check_output(['readelf','-r',str(elf)],text=True)
    assert 'There are no relocations' in relocations,relocations
    symbols=subprocess.check_output(['nm','-n',str(elf)],text=True).splitlines()
    entry=[int(x.split()[0],16) for x in symbols if x.split()[-1]=='kexec_init']
    assert entry==[0],entry
    return blob
images=[]
for define in defines:
    fw=fw_code_from_define(define)
    blob=build(define,out/'kexec'/define)
    if fw in CONFIRMED:
        try:
            kexec_confirmed_check(fw, blob, CONFIRMED)
        except AssertionError:
            raise AssertionError(define) from None
    images.append((fw,blob))
# Keep the confirmed 13.52 build at the historical path for build-payload.py.
(out/'kexec/kexec.bin').write_bytes(dict(images)[1352])
# One flat array plus offsets: the payload is position-independent and must
# not contain pointer relocations.
(out/'kexec-images.h').write_text(render_kexec_images_h(images))
manifest=build_kexec_manifest(images, loader_root,
    (root/'loader-source/UPSTREAM').read_text().splitlines(), CONFIRMED)
(out/'kexec-build.json').write_text(json.dumps(manifest,indent=2)+'\n')
total_bytes = sum(len(blob) for _, blob in images)
flags_file.write_text(cur_flags)
print('Source-built loaders:', len(images), 'firmware;', total_bytes, 'bytes', 'flags', cur_flags)
