#!/usr/bin/env python3
"""Build the previously successful GoldHEN runner for the bundled boot files."""
import argparse
import json
import os
import subprocess
from pathlib import Path

from atv_lib.payload import resolve_kexec_expected, sha256_file

p=argparse.ArgumentParser()
for n in ['build','probe-build','probe-linker']:p.add_argument('--'+n,type=Path,required=True)
a=p.parse_args();b=a.build.resolve();probe=a.probe_build.resolve();root=Path(__file__).resolve().parent
def run(args):subprocess.run([str(x) for x in args],check=True)
def sha(p):return sha256_file(p)
# The handoff loader pinned in build-kexec.py (piece staging, pending its
# console boot test; 86ab8e60 was the console-confirmed 1.1 loader).
expected='60e9cac4b2d698f8cdd9f48b810228e7280b27c39a2be8386c26657cdee67bcd'
actual=sha(b/'kexec/kexec.bin')
relax=os.environ.get('ATV_KEXEC_RELAX_CONFIRMED')=='1'
pin=expected
try:
    expected=resolve_kexec_expected(actual, pin, relax=relax)
except AssertionError as err:
    raise AssertionError('Do not substitute the failed native handoff loader') from err
flags=['-Os','-ffreestanding','-fno-builtin','-fno-stack-protector','-fno-asynchronous-unwind-tables','-mno-red-zone','-mno-sse','-mno-sse2','-mno-mmx','-msoft-float','-masm=intel','-march=btver2','-fPIE','-Wall','-Wextra']
run(['gcc',*flags,'-I',probe,'-I',b,'-I',root/'loader-source/linux/ps4-kexec-common','-c',root/'source/boot-payload.c','-o',b/'boot-payload.o'])
assert 'R_X86_64_64' not in subprocess.check_output(['readelf','-r',b/'boot-payload.o'],text=True)
objects=[probe/(x+'.o') for x in ['kernel','module','file','syscall']]+[b/'boot-payload.o']+[probe/(x+'.o') for x in ['start','memory']]
run(['ld','-T',a.probe_linker,'--gc-sections','--build-id=none','-z','noexecstack','--no-warn-rwx-segments',
     '-o',b/'boot-payload.elf',*objects])
run(['objcopy','-O','binary',b/'boot-payload.elf',b/'boot-payload.bin'])
assert 'There are no relocations' in subprocess.check_output(['readelf','-r',b/'boot-payload.elf'],text=True)
# BOOT EXPERIMENT (ATV_BUNDLE_STOCK_LOADER=<file>): send the stock ps4-linux-loader
# .bin (which boots dirty by reclaiming contiguous RAM via VRAM/GPU reset) to 9090
# instead of the forked kexec runner. The default build is byte-identical (flag unset).
# boot-payload.c is still compiled above so the build and its checks stay valid.
sent_file=b/'boot-payload.bin'
_stock=os.environ.get('ATV_BUNDLE_STOCK_LOADER')
if _stock:
    sent_file=Path(_stock).resolve()
    print('EXPERIMENT ATV_BUNDLE_STOCK_LOADER: bundling stock loader',sent_file)
blob=sent_file.read_bytes();assert 0<len(blob)<1024*1024
# Fail-closed payload-size ceiling (single source: scripts/atv-boot-limits.env).
# android-tv-build-live.sh enforces this, but any path calling build-payload.py
# directly (build-release.py, docker) MUST NOT silently emit an over-ceiling
# payload: a larger payload grew the boot and broke boot b283-b286.
_limit=int(os.environ.get('ATV_LIMIT_PAYLOAD_BYTES') or 0)
if not _limit:
    for _ln in (root.parent.parent/'scripts/atv-boot-limits.env').read_text().splitlines():
        if _ln.strip().startswith('ATV_LIMIT_PAYLOAD_BYTES='):
            _limit=int(_ln.split('=',1)[1].split('#',1)[0].strip());break
if _limit and len(blob)>_limit:
    if os.environ.get('ATV_ALLOW_OVERSIZE_PAYLOAD')=='1':
        print(f'WARNING: payload {len(blob)} B > ceiling {_limit} B — ALLOWED by ATV_ALLOW_OVERSIZE_PAYLOAD=1 (may not boot)')
    else:
        raise SystemExit(f'ERROR: bundled payload {len(blob)} B exceeds ceiling {_limit} B (largest proven-booting; bigger broke boot b283-b286). Trim the loader/payload, or set ATV_ALLOW_OVERSIZE_PAYLOAD=1 for a deliberate boot experiment.')
rows=[','.join(f'0x{v:02x}' for v in blob[i:i+16]) for i in range(0,len(blob),16)]
(b/'bundled-payload.h').write_text('#define ATV_PAYLOAD_SHA256 "'+sha(sent_file)+'"\nstatic const unsigned char atv_bundled_payload[]={\n'+',\n'.join(rows)+'\n};\n')
m={'bytes':len(blob),'sha256':sha(sent_file),'kernel_loader_sha256':expected,
   'execution':'GoldHEN BinLoader, delivered by app to 127.0.0.1:9090',
   'source_sha256':sha(root/'source/boot-payload.c'),
   'boot_input_checks':(b/'boot-inputs.h').read_text().splitlines(),
   'helper_object_sha256':{x.name:sha(x) for x in objects if x.parent==probe},
   'changed_from_successful_runner':'Keeps the small launcher visible during PREP; waits for matching display release after verified preparation and before ARM. Kernel handoff bytes unchanged.',
   'console_tested':False}
(b/'payload-build.json').write_text(json.dumps(m,indent=2)+'\n')
print('Bundled GoldHEN payload:',len(blob),'bytes;',m['sha256'])
