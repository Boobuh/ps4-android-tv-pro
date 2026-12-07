#!/usr/bin/env python3
"""Stamp a PS4-Pro-style PRO mark onto library icon + launch splash (fork distinguish).

Keeps existing Android TV / PS logo rasters. Places geometric white PRO to the
right of the PS4 wordmark (official PS4 Pro placement pattern), without shifting
bands (avoids clipping the PS mark).
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
BRANDING = ROOT.parents[2] / "branding"
SOURCES = ROOT / "shell-asset-sources.json"

FONT_CANDIDATES = (
    "/System/Library/Fonts/Supplemental/DIN Alternate Bold.ttf",
    "/System/Library/Fonts/Supplemental/Arial Narrow.ttf",
    "/System/Library/Fonts/Supplemental/Futura.ttc",
    "/System/Library/Fonts/SFNS.ttf",
    "/System/Library/Fonts/Supplemental/Arial.ttf",
)

# Known PS4 mark boxes on the pristine masters (from icon SVG / splash layout).
# (x0, y0, x1, y1) — PRO is drawn immediately to the right.
# Measured bright-pixel bounds on pristine masters (PS family + PS4 wordmark).
ICON_LOGO_BOX = (101, 306, 401, 369)
SPLASH_LOGO_BOX = (582, 698, 1337, 854)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def load_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for path in FONT_CANDIDATES:
        p = Path(path)
        if not p.is_file():
            continue
        try:
            if p.suffix.lower() == ".ttc":
                return ImageFont.truetype(str(p), size=size, index=0)
            return ImageFont.truetype(str(p), size=size)
        except OSError:
            continue
    return ImageFont.load_default()


def measure_pro(draw: ImageDraw.ImageDraw, font: ImageFont.ImageFont, tracking: float, font_size: int) -> tuple[list[tuple[str, int]], int]:
    advances: list[tuple[str, int]] = []
    total_w = 0
    letters = "PRO"
    for i, ch in enumerate(letters):
        bbox = draw.textbbox((0, 0), ch, font=font)
        cw = bbox[2] - bbox[0]
        advances.append((ch, cw))
        total_w += cw
        if i + 1 < len(letters):
            total_w += int(font_size * tracking)
    return advances, total_w


def draw_pro(
    im: Image.Image,
    *,
    logo_bbox: tuple[int, int, int, int],
    font_size: int,
    gap: int,
    tracking: float = 0.10,
    max_right: int | None = None,
) -> Image.Image:
    out = im.convert("RGBA").copy()
    draw = ImageDraw.Draw(out)
    font = load_font(font_size)
    advances, total_w = measure_pro(draw, font, tracking, font_size)

    lx0, ly0, lx1, ly1 = logo_bbox
    logo_h = ly1 - ly0
    x = lx1 + gap
    y = ly0 + (logo_h - font_size) // 2 - int(font_size * 0.06)
    limit = max_right if max_right is not None else out.size[0] - 12
    if x + total_w > limit:
        # Shrink font until PRO fits beside the mark.
        while font_size >= 18:
            font_size -= 2
            font = load_font(font_size)
            advances, total_w = measure_pro(draw, font, tracking, font_size)
            y = ly0 + (logo_h - font_size) // 2 - int(font_size * 0.06)
            if x + total_w <= limit:
                break

    fill = (255, 255, 255, 255)
    cursor = x
    for i, (ch, cw) in enumerate(advances):
        draw.text((cursor, y), ch, font=font, fill=fill)
        cursor += cw
        if i + 1 < len(advances):
            cursor += int(font_size * tracking)
    return out


def stamp_icon(src: Path, dst: Path) -> dict:
    im = Image.open(src).convert("RGBA")
    # Fit PRO in the ~96px margin right of the PS4 mark on the 512 tile.
    out = draw_pro(
        im,
        logo_bbox=ICON_LOGO_BOX,
        font_size=44,
        gap=14,
        tracking=0.08,
        max_right=500,
    )
    out.save(dst, format="PNG", optimize=True)
    return {
        "source": src.name,
        "size": f"{out.size[0]}x{out.size[1]}",
        "sha256": sha256_file(dst),
        "logo_bbox": list(ICON_LOGO_BOX),
        "font_size": 44,
    }


def stamp_splash(src: Path, dst: Path) -> dict:
    im = Image.open(src).convert("RGBA")
    # Splash has ample right margin; PRO at ~PS4 wordmark height.
    out = draw_pro(
        im,
        logo_bbox=SPLASH_LOGO_BOX,
        font_size=110,
        gap=36,
        tracking=0.12,
        max_right=1900,
    )
    out.convert("RGB").save(dst, format="PNG", optimize=True)
    return {
        "source": src.name,
        "size": f"{out.size[0]}x{out.size[1]}",
        "sha256": sha256_file(dst),
        "logo_bbox": list(SPLASH_LOGO_BOX),
        "font_size": 96,
    }


def main() -> None:
    pristine_icon = ROOT / "icon0-pristine.png"
    pristine_splash = ROOT / "pkg-launch-backdrop-pristine.png"
    if not pristine_icon.is_file():
        raise SystemExit(f"missing {pristine_icon}")
    if not pristine_splash.is_file():
        raise SystemExit(f"missing {pristine_splash}")

    icon_info = stamp_icon(pristine_icon, ROOT / "icon0.png")
    splash_info = stamp_splash(pristine_splash, ROOT / "pkg-launch-backdrop.png")

    pic0 = ROOT / "pic0.png"
    Image.open(ROOT / "pkg-launch-backdrop.png").convert("RGBA").save(pic0, format="PNG", optimize=True)
    # build-release.py packages artwork/pic1.png as sce_sys/pic1 — keep aligned with splash.
    Image.open(ROOT / "pkg-launch-backdrop.png").convert("RGBA").save(
        ROOT / "pic1.png", format="PNG", optimize=True
    )
    pic0_info = {
        "pic0_sha256": sha256_file(pic0),
        "size": "1920x1080",
        "source": "pkg-launch-backdrop.png",
    }

    if BRANDING.is_dir():
        Image.open(ROOT / "icon0.png").save(BRANDING / "icon-official-assets-v6.png", format="PNG", optimize=True)

    meta = {
        "pro_branding": {
            "note": "White geometric PRO to the right of PS4 mark (PS4 Pro placement pattern).",
            "icon0": icon_info,
            "pkg_launch_backdrop": splash_info,
            "launch_pic0": pic0_info,
        }
    }
    existing = json.loads(SOURCES.read_text()) if SOURCES.is_file() else {}
    existing["pro_branding"] = meta["pro_branding"]
    existing.setdefault("launch_pic0", {})
    existing["launch_pic0"].update(pic0_info)
    SOURCES.write_text(json.dumps(existing, indent=2) + "\n")
    print(json.dumps(meta, indent=2))


if __name__ == "__main__":
    main()
