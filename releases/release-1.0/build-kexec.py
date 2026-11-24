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
# Ubuntu 24.04 + gcc 13 (Docker amd64). Previous pin was 2be911d9… (LLVM 18 upstream CI).
CONFIRMED={1352:'3e32b44412d674baa9d3e6ff41ecc7da4c6bb72a53b42f7640fac36b4dc08c14'}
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
    subprocess.run(['make','-s','-C',str(source),'FW_DEFINE='+define,'BUILD_DIR='+str(directory),
        'EXTRA_CFLAGS=-fcf-protection=none -mno-sse -mno-sse2 -mno-mmx -msoft-float -Wa,--noexecstack -Wl,--no-warn-rwx-segments'],check=True)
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
    if fw in CONFIRMED and hashlib.sha256(blob).hexdigest()!=CONFIRMED[fw]:
        try:
            kexec_confirmed_check(fw, blob, CONFIRMED)
        except AssertionError:
            raise AssertionError(define) from None
        print(f'WARNING: {define} kexec SHA256 {hashlib.sha256(blob).hexdigest()} != upstream pin {CONFIRMED[fw]}',file=sys.stderr)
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
