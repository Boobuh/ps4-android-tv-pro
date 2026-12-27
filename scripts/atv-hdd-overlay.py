#!/usr/bin/env python3
"""Build the HDD copy of ndk-translation.tar.gz: the fetched base archive plus
releases/release-1.0/hdd-overlay/system/ (Android /system paths). The frozen
initramfs start script unpacks this archive into Android's /system after the
HDD unlocks, so PS4 additions ship without touching the boot initramfs.
Output is reproducible: fixed mtimes, root ownership, gzip mtime 0.
usage: atv-hdd-overlay.py
"""
import gzip
import io
import pathlib
import shutil
import tarfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
ASSETS = ROOT / "build" / "android-tv-assets"
OUT = ASSETS / "ndk-translation.tar.gz"
BASE = ROOT / "build" / "android-tv-overlay-base" / "ndk-translation.base.tar.gz"  # outside assets: the release checks the exact asset list
OVERLAY = ROOT / "releases" / "release-1.0" / "hdd-overlay" / "system"
MARK = "bin/androidtv-ps4-hdd.sh"
MTIME = 1735257600  # 2024-12-27 00:00 UTC, fixed for reproducible archives


def main() -> None:
    if not BASE.exists():
        with tarfile.open(OUT) as t:
            if MARK in t.getnames():
                raise SystemExit(f"{OUT} already has the overlay and {BASE} is missing; re-fetch assets")
        shutil.copyfile(OUT, BASE)
    if not any(f.is_file() for f in OVERLAY.rglob("*")) if OVERLAY.exists() else True:
        shutil.copyfile(BASE, OUT)
        print(f"overlay: empty -> {OUT.name} is the unchanged base archive")
        return
    with tarfile.open(BASE) as base:
        members = [(m, base.extractfile(m).read() if m.isfile() else None) for m in base.getmembers()]
    names = {m.name for m, _ in members}
    extra = []
    for path in sorted(OVERLAY.rglob("*")):
        rel = path.relative_to(OVERLAY).as_posix()
        for parent in list(reversed(pathlib.PurePosixPath(rel).parents))[1:]:
            p = parent.as_posix()
            if p not in names:
                names.add(p)
                d = tarfile.TarInfo(p); d.type = tarfile.DIRTYPE; d.mode = 0o755
                extra.append((d, None))
        if path.is_dir():
            continue
        if rel in names:
            raise SystemExit(f"overlay file {rel} would replace a base file")
        data = path.read_bytes()
        ti = tarfile.TarInfo(rel); ti.size = len(data)
        ti.mode = 0o755 if rel.startswith("bin/") else 0o644
        extra.append((ti, data))
        names.add(rel)
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.GNU_FORMAT) as out:
        for m, data in members:
            out.addfile(m, io.BytesIO(data) if data is not None else None)
        for ti, data in extra:
            ti.uid = ti.gid = 0; ti.uname = ti.gname = "root"; ti.mtime = MTIME
            out.addfile(ti, io.BytesIO(data) if data is not None else None)
    with open(OUT, "wb") as f, gzip.GzipFile(fileobj=f, mode="wb", mtime=0, compresslevel=9) as gz:
        gz.write(buf.getvalue())
    print(f"overlay: {len(extra)} entries added -> {OUT.name} ({OUT.stat().st_size} B)")
    for ti, _ in extra:
        print("  " + ti.name)


if __name__ == "__main__":
    main()
