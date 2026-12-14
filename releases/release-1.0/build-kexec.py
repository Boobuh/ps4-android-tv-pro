#!/usr/bin/env python3
"""Compile the pinned v25.1 source with bounded allocation/ownership handling,
once per firmware in magic.h. The payload picks the blob for the running
firmware, so one PKG covers every firmware the loader has offsets for."""
from pathlib import Path
import os, subprocess, sys, hashlib, json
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

def _loader_fp():
    return loader_source_fingerprint(loader_root)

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
    bid=(root/'source'/'build-id.h').read_text()
    def _flag(name: str) -> str:
        return '1' if (f'#define {name} 1' in bid or f'#define {name}\t1' in bid) else '0'
    l1=_flag('ATV_L1_PREJUMP_DRY_RUN')
    l2m=_flag('ATV_L2_SKIP_MTRR')
    l2i=_flag('ATV_L2_SKIP_ORBIS_IDENT')
    l2p=_flag('ATV_L2_SKIP_PAGE0_MEMSET')
    sgf=_flag('ATV_SKIP_GPU_FW')
    sfreq=_flag('ATV_SKIP_GPU_FREQ')
    mgv=_flag('ATV_MINIMAL_GPU_VRAM')
    mgs=_flag('ATV_MINIMAL_GPU_SOFTRESET')
    msd=_flag('ATV_MINIMAL_GPU_SDMA_RESET')
    msb=_flag('ATV_MINIMAL_STOCK_BAIKAL')
    ogc=_flag('ATV_ORBIS_GPU_CLEAR')
    ogh=_flag('ATV_ORBIS_GPU_HALT')
    extra=(
        '-fcf-protection=none -mno-sse -mno-sse2 -mno-mmx -msoft-float '
        '-Wa,--noexecstack -Wl,--no-warn-rwx-segments '
        f'-DATV_L1_PREJUMP_DRY_RUN={l1} -DATV_L2_SKIP_MTRR={l2m} '
        f'-DATV_L2_SKIP_ORBIS_IDENT={l2i} -DATV_L2_SKIP_PAGE0_MEMSET={l2p} '
        f'-DATV_SKIP_GPU_FW={sgf} -DATV_SKIP_GPU_FREQ={sfreq} '
        f'-DATV_MINIMAL_GPU_VRAM={mgv} -DATV_MINIMAL_GPU_SOFTRESET={mgs} '
        f'-DATV_MINIMAL_GPU_SDMA_RESET={msd} -DATV_MINIMAL_STOCK_BAIKAL={msb} '
        f'-DATV_ORBIS_GPU_CLEAR={ogc} -DATV_ORBIS_GPU_HALT={ogh}'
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
print('Source-built loaders:', len(images), 'firmware;', total_bytes, 'bytes')
