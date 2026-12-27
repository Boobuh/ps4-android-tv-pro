#!/usr/bin/env python3
"""Rebuild runtime text and the power supervisor using verified package assets.

The Android system and hardware binaries remain pinned external inputs. This
path lets contributors edit the published runtime snapshot without an older,
unpublished base archive. Outputs go to a new directory; source assets survive.
"""
import argparse
import gzip
import hashlib
import io
import json
import lzma
import os
import runpy
import shutil
import subprocess
import tarfile
import tempfile
from pathlib import Path

ROOT=Path(__file__).resolve().parent
REPO_ROOT=Path(__file__).resolve().parents[2]
CACHE_DIR=REPO_ROOT/'build/android-tv-cache'

def digest(data):return hashlib.sha256(data).hexdigest()

def find_cc():
    for name in ('cc', 'gcc', 'clang'):
        path = shutil.which(name)
        if path:
            return path
    raise SystemExit(
        'No C compiler (cc/gcc/clang).\n'
        '  macOS: bash scripts/android-tv-repack-initramfs-docker.sh\n'
        '  Linux/Docker: bash scripts/android-tv-docker-release.sh (installs gcc)'
    )

def build_display_ready(source: Path) -> bytes:
    src_bytes = source.read_bytes()
    src_hash = digest(src_bytes)
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    stamp = CACHE_DIR / 'androidtv-display-ready.source_sha256'
    cached = CACHE_DIR / 'androidtv-display-ready'
    if stamp.is_file() and cached.is_file() and stamp.read_text().strip() == src_hash:
        return cached.read_bytes()
    cc = find_cc()
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / 'androidtv-display-ready'
        subprocess.run(
            [cc, '-static', '-O2', '-Wall', '-Wextra', str(source), '-o', str(out), '-ldrm'],
            check=True,
        )
        blob = out.read_bytes()
    cached.write_bytes(blob)
    stamp.write_text(src_hash + '\n')
    return blob

def build_android_supervisor(source: Path) -> bytes:
    src_bytes = source.read_bytes()
    src_hash = digest(src_bytes)
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    stamp = CACHE_DIR / 'android-supervisor.source_sha256'
    cached = CACHE_DIR / 'android-supervisor'
    if stamp.is_file() and cached.is_file() and stamp.read_text().strip() == src_hash:
        return cached.read_bytes()
    cc = find_cc()
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / 'android-supervisor'
        subprocess.run(
            [cc, '-static', '-O2', '-Wall', '-Wextra', '-Werror', str(source), '-o', str(out)],
            check=True,
        )
        power = out.read_bytes()
    cached.write_bytes(power)
    stamp.write_text(src_hash + '\n')
    return power
def main():
    p=argparse.ArgumentParser()
    p.add_argument('--assets',type=Path,required=True);p.add_argument('--output',type=Path,required=True)
    p.add_argument('--runtime-tree',type=Path,default=ROOT/'runtime')
    p.add_argument('--additions',type=Path,help='directory mirroring runtime-additions.json paths');a=p.parse_args()
    manifest=json.loads((ROOT/'runtime-inputs.json').read_text())
    original=(a.assets/'initramfs.cpio.xz').read_bytes();parent_sha=digest(original)
    if parent_sha!=manifest['initramfs_sha256']:raise SystemExit('Input runtime does not match runtime-inputs.json')
    snapshot=json.loads((a.runtime_tree/'manifest.json').read_text())
    if snapshot['initramfs_sha256']!=parent_sha:raise SystemExit('Runtime snapshot belongs to a different archive')
    if a.output.exists() and any(a.output.iterdir()):raise SystemExit('Output directory must be empty')
    a.output.mkdir(parents=True,exist_ok=True)
    api=runpy.run_path(str(ROOT/'prepare-runtime.py'));entries=api['unpack'](lzma.decompress(original))
    before={n:digest(data) for n,(_,data) in entries.items()}
    text_files=snapshot['text_files']
    text_names=list(text_files.keys()) if isinstance(text_files, dict) else list(text_files)
    missing=[n for n in text_names if n not in entries]
    if missing:
        raise SystemExit(
            'Invalid snapshot path: initramfs is missing runtime text entries '
            f'({len(missing)}/{len(text_names)}). Often the asset is a probe cpio '
            '(Android paths stripped). Restore full initramfs first:\n'
            '  bash scripts/android-tv-restore-full-initramfs.sh\n'
            'Missing e.g.: ' + ', '.join(missing[:8])
        )
    for name in text_names:
        if name.startswith('/') or '..' in Path(name).parts:
            raise ValueError(f'Invalid snapshot path: {name!r}')
        data=(a.runtime_tree/name).read_bytes();data.decode('utf-8')
        if b'\0' in data:raise ValueError('Binary in text snapshot')
        if data.startswith(b'#!/bin/sh'):
            bb = shutil.which('busybox')
            if bb:
                subprocess.run([bb, 'sh', '-n'], input=data, check=True)
        entries[name]=(entries[name][0],data)
    # autoboot.sh must match androidtv-ps4-start (HDD-only logging; no USB export).
    start_name, auto_name = 'usr/sbin/androidtv-ps4-start', 'opt/androidtv-ps4/autoboot.sh'
    if auto_name in entries and start_name in entries:
        entries[auto_name] = (entries[auto_name][0], entries[start_name][1])
    start_blob = entries[start_name][1].decode('utf-8', errors='replace')
    for forbidden in ('/mnt/usb-report', '/mnt/usb', 'AndroidTV-PS4-logs',
                      'AndroidTV-PS4-startup-logs', 'plug in a FAT', 'plug in a USB',
                      'exFAT USB', 'copy logs to a USB'):
        if forbidden in start_blob:
            raise SystemExit(f'HDD-only policy: {start_name} must not mention {forbidden!r}')
    if 'removable' not in start_blob or '27' not in start_blob:
        raise SystemExit('HDD-only policy: start script must select internal p27 and skip removable disks')
    source=ROOT/'power/android-supervisor.c'
    power=build_android_supervisor(source)
    name='usr/sbin/android-supervisor';entries[name]=(entries[name][0],power)
    gralloc=runpy.run_path(str(ROOT/'runtime-source/patch-gralloc-yv12.py'))
    name='opt/androidtv-ps4/gralloc-gbm-yv12-stride.so'
    if digest(entries[name][1])!=gralloc['PATCHED_SHA']:entries[name]=(entries[name][0],gralloc['patch'](entries[name][1]))
    # Hardware-support files (Slim/Pro Wi-Fi and Bluetooth) that the base
    # runtime lacks. Each must match runtime-additions.json exactly.
    additions=json.loads((ROOT/'runtime-additions.json').read_text())['files']
    if additions and not a.additions:raise SystemExit('--additions is required for runtime-additions.json')
    inode=max(f[0] for f,_ in entries.values())+1
    dir_fields=entries['lib/firmware'][0];file_fields=entries['lib/firmware/regulatory.db'][0]
    drive=io.BytesIO()
    with tarfile.open(fileobj=drive,mode='w',format=tarfile.USTAR_FORMAT) as tar:
        for name,item in sorted(additions.items()):
            if item.get('location')!='drive':continue
            data=(a.additions/name).read_bytes()
            if digest(data)!=item['sha256']:raise SystemExit('Addition does not match runtime-additions.json: '+name)
            # Drive files never ship in the initramfs, including from an older parent.
            entries.pop(name,None)
            info=tarfile.TarInfo(name);info.size=len(data);info.mode=0o644;info.mtime=0
            tar.addfile(info,io.BytesIO(data))
    wifi=gzip.compress(drive.getvalue(),mtime=0)
    for name,item in sorted(additions.items()):
        if item.get('location')=='drive':continue
        data=(a.additions/name).read_bytes()
        if digest(data)!=item['sha256']:raise SystemExit('Addition does not match runtime-additions.json: '+name)
        parts=name.split('/')
        for depth in range(1,len(parts)):
            parent='/'.join(parts[:depth])
            if parent not in entries:
                fields=dir_fields.copy();fields[0]=inode;inode+=1;entries[parent]=(fields,b'')
        fields=file_fields.copy();fields[0]=inode;inode+=1;fields[1]=0o100000|int(item.get('mode','0644'),8)
        entries[name]=(fields,data)
    raw=api['pack'](entries)
    compressed=lzma.compress(raw,format=lzma.FORMAT_XZ,check=lzma.CHECK_CRC32,filters=[{'id':lzma.FILTER_X86},{'id':lzma.FILTER_LZMA2,'dict_size':8*1024*1024,'preset':6}])
    if len(compressed)>16*1024*1024:raise ValueError('Unexpected initramfs growth; review boot memory budget')
    for asset in a.assets.iterdir():
        if not asset.is_file():raise ValueError('Unexpected asset directory')
        if asset.name not in ('initramfs.cpio.xz', 'mt7668-wifi.tar.gz'):
            try:
                os.link(asset, a.output / asset.name)
            except OSError:
                shutil.copy2(asset, a.output / asset.name)
    (a.output/'initramfs.cpio.xz').write_bytes(compressed)
    (a.output/'mt7668-wifi.tar.gz').write_bytes(wifi)
    manifest.update(parent_initramfs_sha256=parent_sha,initramfs_sha256=digest(compressed),initramfs_bytes=len(compressed),expanded_sha256=digest(raw),expanded_bytes=len(raw),changed_entries=[n for n,(_,data) in entries.items() if before.get(n)!=digest(data)],power_supervisor_sha256=digest(power),power_supervisor_source_sha256=digest(source.read_bytes()),mt7668_wifi_sha256=digest(wifi),mt7668_wifi_bytes=len(wifi),console_boot_tested=False)
    (ROOT/'runtime-inputs.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print(json.dumps(manifest,indent=2))
if __name__=='__main__':main()
