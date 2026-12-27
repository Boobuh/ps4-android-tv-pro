#!/usr/bin/env python3
"""PS4 Orbis menu tile: pic1-orbis-menu.png + optional snd0.at9 (does not touch installer slides)."""
from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SOURCES = ROOT / "shell-asset-sources.json"

WALLPAPER_URL = (
    "https://www.gstatic.com/marketing-cms/assets/images/ad/6c/"
    "0610e4e3417fb71bd6c728eb5108/share-image.png"
    "=n-w1920-h1080-fcrop64=1,00000000ffffffff-rw"
)
PIC1_SIZE = (1920, 1080)
LOOP_SEC = 45.0
SAMPLE_RATE = 48000


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def ensure_wallpaper_pic1() -> dict:
    from PIL import Image

    cached = ROOT / "android-tv-official-wallpaper.webp"
    info = {"url": WALLPAPER_URL, "page": "https://www.android.com/tv/"}
    if not cached.is_file() or os.environ.get("ATV_REFRESH_MENU_ART") == "1":
        urllib.request.urlretrieve(WALLPAPER_URL, cached)
    info["cached_sha256"] = sha256_file(cached)
    im = Image.open(cached).convert("RGBA")
    if im.size != PIC1_SIZE:
        im = im.resize(PIC1_SIZE, Image.Resampling.LANCZOS)
    # Slight footer gradient so the PS4 title strip stays readable.
    overlay = Image.new("RGBA", PIC1_SIZE, (0, 0, 0, 0))
    for y in range(PIC1_SIZE[1] - 220, PIC1_SIZE[1]):
        t = (y - (PIC1_SIZE[1] - 220)) / 220.0
        for x in range(PIC1_SIZE[0]):
            overlay.putpixel((x, y), (0, 0, 0, int(140 * t)))
    im = Image.alpha_composite(im, overlay)
    out = ROOT / "pic1-orbis-menu.png"
    im.convert("RGB").save(out, format="PNG", optimize=True)
    info["pic1_orbis_menu_sha256"] = sha256_file(out)
    return info


def ensure_launch_pic0() -> dict:
    """Launch / system splash — match legacy full-frame pic1 (RGBA like PS4 Linux loader PKGs)."""
    from PIL import Image

    for name in ("pkg-launch-backdrop.png", "pic1.png"):
        src = ROOT / name
        if not src.is_file():
            continue
        im = Image.open(src).convert("RGBA")
        if im.size != PIC1_SIZE:
            im = im.resize(PIC1_SIZE, Image.Resampling.LANCZOS)
        out = ROOT / "pic0.png"
        im.save(out, format="PNG", optimize=True)
        return {
            "pic0_sha256": sha256_file(out),
            "size": f"{PIC1_SIZE[0]}x{PIC1_SIZE[1]}",
            "source": src.name,
        }
    return {"skipped": "no pkg-launch-backdrop.png or pic1.png"}


def write_canon_midi(path: Path) -> None:
    try:
        from midiutil import MIDIFile
    except ImportError as err:
        raise RuntimeError(
            "MIDIUtil not installed (optional snd0 menu music); set ATV_SKIP_SND0=1"
        ) from err

    # Pachelbel Canon in D (simplified): repeating eight chord arpeggios (public-domain composition).
    mf = MIDIFile(1)
    track = 0
    mf.addTrackName(track, 0, "Canon in D (excerpt)")
    mf.addTempo(track, 0, 56)
    chord_notes = [
        (62, 66, 69),  # D
        (57, 61, 64),  # A
        (59, 62, 66),  # Bm
        (54, 57, 61),  # F#m
        (55, 59, 62),  # G
        (62, 66, 69),  # D
        (55, 59, 62),  # G
        (57, 61, 64),  # A
    ]
    t = 0.0
    step = 0.55
    velocity = 72
    for _ in range(3):
        for notes in chord_notes:
            for n in notes:
                mf.addNote(track, 0, n, t, step * 0.92, velocity)
                t += step
    with path.open("wb") as handle:
        mf.writeFile(handle)


def render_midi_to_wav(midi: Path, wav: Path) -> str:
    timidity = shutil.which("timidity") or shutil.which("timidity++")
    if timidity:
        subprocess.run(
            [
                timidity,
                str(midi),
                "-Ow",
                "-o",
                str(wav),
                "-s",
                str(SAMPLE_RATE),
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return "timidity"
    fluidsynth = shutil.which("fluidsynth")
    sf2 = os.environ.get("ATV_SOUNDFONT")
    if not sf2:
        for cand in (
            "/usr/share/sounds/sf2/FluidR3_GM.sf2",
            "/usr/share/soundfonts/FluidR3_GM.sf2",
        ):
            if Path(cand).is_file():
                sf2 = cand
                break
    if fluidsynth and sf2:
        subprocess.run(
            [
                fluidsynth,
                "-ni",
                sf2,
                str(midi),
                "-F",
                str(wav),
                "-r",
                str(SAMPLE_RATE),
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return "fluidsynth"
    return render_canon_ffmpeg(midi, wav)


def render_canon_ffmpeg(midi: Path, wav: Path) -> str:
    """Fallback: arpeggiated sine chords (no timidity). MIDI path is unused."""
    del midi  # composition fixed in ffmpeg graph
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        raise RuntimeError(
            "Install timidity++ or fluidsynth for better Canon rendering, or ffmpeg for fallback"
        )
    # Frequencies for Canon in D chord roots (Hz), eight-bar pattern × 3 passes.
    chords = [
        (146.83, 185.0, 220.0),
        (110.0, 138.59, 164.81),
        (123.47, 155.56, 185.0),
        (92.5, 116.54, 138.59),
        (98.0, 123.47, 146.83),
        (146.83, 185.0, 220.0),
        (98.0, 123.47, 146.83),
        (110.0, 138.59, 164.81),
    ]
    filters = []
    labels = []
    idx = 0
    note_dur = 0.45
    for _rep in range(3):
        for freqs in chords:
            for f in freqs:
                label = f"a{idx}"
                filters.append(
                    f"aevalsrc=sin(2*PI*{f:.4f}*t)*exp(-4*t/{note_dur}):d={note_dur}:sample_rate={SAMPLE_RATE}[{label}]"
                )
                labels.append(f"[{label}]")
                idx += 1
    n = len(labels)
    filters.append("".join(labels) + f"amix=inputs={n}:duration=longest,volume=0.35[out]")
    subprocess.run(
        [
            ffmpeg,
            "-y",
            "-filter_complex",
            ";".join(filters),
            "-map",
            "[out]",
            "-ac",
            "2",
            str(wav),
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    return "ffmpeg-sine"


def trim_wav_loop(src: Path, dst: Path, seconds: float) -> None:
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        raise RuntimeError("ffmpeg required to trim selection music")
    subprocess.run(
        [
            ffmpeg,
            "-y",
            "-i",
            str(src),
            "-ac",
            "2",
            "-ar",
            str(SAMPLE_RATE),
            "-t",
            str(seconds),
            str(dst),
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def encode_snd0_at9(wav: Path, at9: Path) -> str:
    tool = os.environ.get("ATV_AT9_TOOL")
    if not tool:
        bundled = (
            Path(__file__).resolve().parents[3]
            / "build/android-tv-deps/at9/PS4_at9tool.exe"
        )
        if bundled.is_file():
            tool = str(bundled)
    if not tool or not Path(tool).is_file():
        raise RuntimeError(
            "Set ATV_AT9_TOOL to PS4_at9tool (AT9 AT3 Converter V2.3) "
            "or place PS4_at9tool.exe in build/android-tv-deps/at9/"
        )
    at9.unlink(missing_ok=True)
    cmd = [tool, "-e", "-br", "192", "-fs", str(SAMPLE_RATE), "-wholeloop", str(wav), str(at9)]
    if tool.endswith(".exe"):
        wine = shutil.which("wine64") or shutil.which("wine")
        if not wine:
            raise RuntimeError("Wine required to run PS4_at9tool.exe")
        cmd = [wine, *cmd]
    subprocess.run(cmd, check=True, cwd=at9.parent)
    if not at9.is_file():
        raise RuntimeError(f"AT9 encoder did not produce {at9}")
    if at9.stat().st_size > 2 * 1024 * 1024:
        raise RuntimeError("snd0.at9 exceeds PS4 2 MiB shell limit")
    return tool


def build_snd0(manifest: dict, *, require_at9: bool) -> None:
    midi = ROOT / "pachelbel-canon-in-d.mid"
    wav_full = ROOT / "snd0-render.wav"
    wav_loop = ROOT / "snd0-loop.wav"
    at9 = ROOT / "snd0.at9"
    write_canon_midi(midi)
    engine = render_midi_to_wav(midi, wav_full)
    trim_wav_loop(wav_full, wav_loop, LOOP_SEC)
    manifest["music"] = {
        "composition": "Pachelbel, Canon in D major (public domain)",
        "render_engine": engine,
        "loop_seconds": LOOP_SEC,
        "wav_loop_sha256": sha256_file(wav_loop),
    }
    if require_at9:
        tool = encode_snd0_at9(wav_loop, at9)
        manifest["music"]["at9_tool"] = tool
        manifest["music"]["snd0_sha256"] = sha256_file(at9)
        manifest["music"]["snd0_bytes"] = at9.stat().st_size
    elif at9.is_file():
        manifest["music"]["snd0_sha256"] = sha256_file(at9)
        manifest["music"]["snd0_bytes"] = at9.stat().st_size
        manifest["music"]["at9_note"] = "kept existing snd0.at9; set ATV_AT9_TOOL to refresh"


def main() -> int:
    prior = json.loads(SOURCES.read_text()) if SOURCES.is_file() else {}
    manifest: dict = {
        "orbis_menu_wallpaper": ensure_wallpaper_pic1(),
        "launch_pic0": ensure_launch_pic0(),
    }
    if "pro_branding" in prior:
        manifest["pro_branding"] = prior["pro_branding"]
    require_at9 = os.environ.get("ATV_REQUIRE_SND0") == "1"
    skip_snd0 = os.environ.get("ATV_SKIP_SND0") == "1"
    if not skip_snd0:
        try:
            build_snd0(manifest, require_at9=require_at9)
        except RuntimeError as err:
            if require_at9:
                print(err, file=sys.stderr)
                return 1
            manifest["music"] = {"skipped": str(err)}
    SOURCES.write_text(json.dumps(manifest, indent=2) + "\n")
    print("Menu assets:", json.dumps({k: manifest[k] for k in manifest}, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())