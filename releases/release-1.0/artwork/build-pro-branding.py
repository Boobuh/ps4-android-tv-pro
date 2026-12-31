#!/usr/bin/env python3
"""Stamp official PS4 + Pro mark on icon, launch splash, and installer slides.

The Pro pill must match the user-provided official artwork
(artwork/ps4-pro-example.png) — not a reinvented stadium + Arial stand-in.

Pipeline:
  1. Cut white PS4+Pro lockup from the blue example plate → ps4-pro-mark.png
  2. Also save a clean Pro-pill crop → ps4-pro-pill-official.png (reference)
  3. Paste the official mark into each surface at the lockup box height
     (LANCZOS; supersample when upscaling so big TVs stay as sharp as the
     source allows)

PIL-only (no cairosvg) so Docker release images stay happy.
"""
from __future__ import annotations

import hashlib
import json
import shutil
from pathlib import Path

from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parent
BRANDING = ROOT.parents[2] / "branding"
SOURCES = ROOT / "shell-asset-sources.json"
# 4K plate: PS4 + Pro lockup cut from ps4-linux-pro assets/boot-splash/ps4-arch-boot-splash-2160p.png
# (1523x227 lockup vs 464x90 from the old 670x383 example) -> sharp downscales everywhere.
EXAMPLE = ROOT / "ps4-pro-example-4k.png"
MARK = ROOT / "ps4-pro-mark.png"
PILL_OFFICIAL = ROOT / "ps4-pro-pill-official.png"
PILL_SVG = ROOT / "ps4-pro-pill.svg"
MARK_SVG = ROOT / "ps4-pro-mark.svg"

# Existing PS/PS4 lockup boxes on pristine masters (replaced wholesale).
# Icon box must cover the pristine ® to the right of the letters — a tight
# x1=401 left that mark behind, which then reads as trash under Pro's "r".
ICON_LOGO = (101, 305, 420, 370)
SPLASH_LOGO = (582, 698, 1337, 854)
SLIDE_LOGO = (1042, 57, 1206, 91)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def _pad_rgba(im: Image.Image, pad_x: int = 2, pad_y: int = 8) -> Image.Image:
    """Keep Pro pill rim + letter feet off the canvas edge (tight getbbox clips them)."""
    w, h = im.size
    out = Image.new("RGBA", (w + 2 * pad_x, h + 2 * pad_y), (0, 0, 0, 0))
    out.paste(im, (pad_x, pad_y), im)
    return out


def _thicken_pro_bottom_rim(im: Image.Image) -> None:
    """Match Pro pill bottom stroke to top thickness (upscale thins the rim)."""
    mw, mh = im.size
    if mw < 40 or mh < 20:
        return
    px = im.load()

    def is_ink(x: int, y: int) -> bool:
        r, g, b, a = px[x, y]
        return a > 40 and (r + g + b) / 3 > 80

    def outline_col(x: int) -> bool:
        top = any(is_ink(x, y) for y in range(max(2, mh // 5)))
        bot = any(is_ink(x, y) for y in range(mh - max(2, mh // 5), mh))
        return top and bot

    right = mw - 1
    while right > 0 and not outline_col(right):
        right -= 1
    left = right
    while left > 0 and outline_col(left):
        left -= 1
    while left < right and not outline_col(left):
        left += 1
    if right - left < 20 or (right - left) > mw * 0.55:
        right = mw - 1
        while right > 0 and not outline_col(right):
            right -= 1
        left = right
        while left > 0 and outline_col(left):
            left -= 1
        while left < right and not outline_col(left):
            left += 1
    if right - left < 20:
        return

    width = right - left + 1

    def rim_thick(start: int, step: int) -> int:
        t = 0
        y = start
        while 0 <= y < mh and sum(1 for x in range(left, right + 1) if is_ink(x, y)) >= width * 0.4:
            t += 1
            y += step
        return t

    top_y = next(
        (
            y
            for y in range(mh)
            if sum(1 for x in range(left, right + 1) if is_ink(x, y)) >= width * 0.55
        ),
        None,
    )
    bot_y = next(
        (
            y
            for y in range(mh - 1, -1, -1)
            if sum(1 for x in range(left, right + 1) if is_ink(x, y)) >= width * 0.55
        ),
        None,
    )
    if top_y is None or bot_y is None:
        return
    want = max(rim_thick(top_y, 1), 3)
    have = rim_thick(bot_y, -1)
    # Grow downward into transparent pad so bottom rim matches top.
    for extra in range(have, want):
        y = bot_y + 1 + (extra - have)
        if y >= mh - 1:
            break
        for x in range(left, right + 1):
            if is_ink(x, bot_y) and px[x, y][3] < 40:
                px[x, y] = (255, 255, 255, 255)


def _cut_white_logo(src: Image.Image) -> Image.Image:
    """Alpha from luminance (white logo on blue plate) → white on transparent."""
    px = src.load()
    w, h = src.size
    alpha_img = Image.new("L", (w, h), 0)
    ap = alpha_img.load()
    for y in range(h):
        for x in range(w):
            r, g, b, _a = px[x, y]
            lum = int(0.299 * r + 0.587 * g + 0.114 * b)
            if lum <= 90:
                ap[x, y] = 0
            elif lum >= 200:
                ap[x, y] = 255
            else:
                ap[x, y] = int((lum - 90) * 255 / (200 - 90))
    white = Image.new("RGB", (w, h), (255, 255, 255))
    mark = Image.merge("RGBA", (*white.split(), alpha_img))
    bbox = mark.getbbox()
    if bbox:
        # Expand 2px before crop so faint Pro rim / "o" AA just outside the
        # hard threshold is kept (do NOT MaxFilter the whole blue plate).
        x0, y0, x1, y1 = bbox
        mark = mark.crop(
            (max(0, x0 - 2), max(0, y0 - 2), min(w, x1 + 2), min(h, y1 + 2))
        )
        # Close tiny AA holes only on the tight lockup, then re-trim.
        a = mark.getchannel("A").filter(ImageFilter.MaxFilter(3))
        mark = Image.merge("RGBA", (*mark.convert("RGB").split(), a))
        bb2 = mark.getbbox()
        if bb2:
            mark = mark.crop(bb2)
    # Pad after tight bbox so splash/icon scale never puts the Pro rim on y=max.
    mark = _pad_rgba(mark, pad_x=3, pad_y=10)
    _thicken_pro_bottom_rim(mark)
    return mark


def _scrub_pro_pill_gutter(im: Image.Image) -> int:
    """Clear LANCZOS ringing under Pro (looks like a tiny ® under the 'r').

    Source cut is clean; scaling to icon/splash height invents gutter noise
    between the letter baseline and the pill's bottom rim. Pro has no
    descenders — wipe that band only.
    """
    mw, mh = im.size
    if mw < 40 or mh < 20:
        return 0
    px = im.load()

    def outline_col(x: int) -> bool:
        top = any(px[x, y][3] > 100 for y in range(max(2, mh // 5)))
        bot = any(px[x, y][3] > 100 for y in range(mh - max(2, mh // 5), mh))
        return top and bot

    right = mw - 1
    while right > 0 and not outline_col(right):
        right -= 1
    left = right
    while left > 0 and outline_col(left):
        left -= 1
    while left < right and not outline_col(left):
        left += 1
    # Prefer the Pro pill (rightmost outline block) when the whole PS4+Pro
    # mark is passed in.
    if right - left < 20 or (right - left) > mw * 0.55:
        # Search again from the right for a pill-sized outline (~15–35% width).
        right = mw - 1
        while right > 0 and not outline_col(right):
            right -= 1
        left = right
        while left > 0 and outline_col(left):
            left -= 1
        while left < right and not outline_col(left):
            left += 1
    if right - left < 20:
        return 0

    def is_ink(x: int, y: int) -> bool:
        r, g, b, a = px[x, y]
        return a > 25 and (r + g + b) / 3 > 70

    # Letter feet live in the middle of the pill; stop before the empty gutter.
    # Use columns that are clearly letter stems (dense mid-band ink).
    letter_ymax = 0
    for x in range(left + 5, right - 4):
        col = [y for y in range(mh // 5, (mh * 3) // 4) if is_ink(x, y)]
        if len(col) >= max(4, mh // 8):
            letter_ymax = max(letter_ymax, max(col))

    width = right - left + 1
    rim_y = mh - 1
    for y in range(mh - 1, (mh * 2) // 3, -1):
        ink = sum(1 for x in range(left, right + 1) if is_ink(x, y))
        if ink >= width * 0.55:
            rim_y = y
            break

    if letter_ymax < mh // 5:
        return 0
    # The rim can be several rows thick after scaling; stop above its top row.
    rim_top = rim_y
    while rim_top - 1 > letter_ymax and sum(
            1 for x in range(left, right + 1) if is_ink(x, rim_top - 1)) >= width * 0.55:
        rim_top -= 1
    y0 = letter_ymax + 1
    y1 = rim_top - 1
    if y1 < y0:
        return 0

    # Stay clear of the rounded bottom corners: their arcs rise above the flat
    # rim, and wiping them cut the Pro box corners square.
    corner = max(4, int(mh * 0.14) + 2)
    cleared = 0
    for y in range(y0, y1 + 1):
        for x in range(left + corner, right - corner + 1):
            if is_ink(x, y):
                px[x, y] = (0, 0, 0, 0)
                cleared += 1
    return cleared


def build_mark_from_example(*, force: bool = False) -> dict:
    """Cut official PS4 + Pro lockup (and a clean Pro-pill crop) from the example."""
    if not EXAMPLE.is_file():
        raise SystemExit(f"missing example mark: {EXAMPLE}")

    cached = (
        not force
        and MARK.is_file()
        and PILL_OFFICIAL.is_file()
        and MARK.stat().st_mtime >= EXAMPLE.stat().st_mtime
        and PILL_OFFICIAL.stat().st_mtime >= EXAMPLE.stat().st_mtime
    )
    if cached:
        im = Image.open(MARK).convert("RGBA")
        return {
            "size": f"{im.size[0]}x{im.size[1]}",
            "sha256": sha256_file(MARK),
            "pill_official": PILL_OFFICIAL.name,
            "cached": True,
        }

    mark = _cut_white_logo(Image.open(EXAMPLE).convert("RGBA"))
    mark.save(MARK, format="PNG", optimize=True)

    # Clean Pro-pill crop (rightmost outline block) for side-by-side QA / SVG ref.
    mw, mh = mark.size
    mpx = mark.load()

    def outline_col(x: int) -> bool:
        top = any(mpx[x, y][3] > 100 for y in range(max(2, mh // 5)))
        bot = any(mpx[x, y][3] > 100 for y in range(mh - max(2, mh // 5), mh))
        return top and bot

    right = mw - 1
    while right > 0 and not outline_col(right):
        right -= 1
    left = right
    while left > 0 and outline_col(left):
        left -= 1
    while left < right and not outline_col(left):
        left += 1
    pill = mark.crop((left, 0, right + 1, mh))
    pb = pill.getbbox()
    if pb:
        pill = pill.crop(pb)
    pill.save(PILL_OFFICIAL, format="PNG", optimize=True)

    return {
        "size": f"{mark.size[0]}x{mark.size[1]}",
        "sha256": sha256_file(MARK),
        "pill_official": PILL_OFFICIAL.name,
        "pill_size": f"{pill.size[0]}x{pill.size[1]}",
    }


def _scale_mark(mark: Image.Image, height: int) -> Image.Image:
    """Scale official mark to target height. Supersample when upscaling."""
    scale = height / mark.size[1]
    new_w = max(1, round(mark.size[0] * scale))
    new_h = max(1, height)
    if scale > 1.05:
        # Upscale via 2× intermediate for slightly cleaner LANCZOS on big splash.
        mid = mark.resize(
            (max(1, round(mark.size[0] * scale * 2)), max(1, height * 2)),
            Image.Resampling.LANCZOS,
        )
        scaled = mid.resize((new_w, new_h), Image.Resampling.LANCZOS)
    else:
        scaled = mark.resize((new_w, new_h), Image.Resampling.LANCZOS)
    if scale < 0.98:
        # Downscaling turns the 1-2 px Pro box rim into half-transparent pixels
        # that read as a broken bottom edge. Lift partial alpha (curve, not clip).
        r, g, b, a = scaled.split()
        a = a.point(lambda v: round(255 * (v / 255) ** 0.7))
        scaled = Image.merge("RGBA", (r, g, b, a))
    # Downscale invents a fake ® under Pro 'r' — scrub only then.
    # Upscale scrub was eating Pro 'o' feet + thinning the pill bottom rim.
    if scale < 0.98:
        _scrub_pro_pill_gutter(scaled)
    return scaled


def _erase_logo_pixels(im: Image.Image, box: tuple[int, int, int, int], pad: int = 4) -> None:
    """Remove old logo (including AA fringes) with a local background fill."""
    x0, y0, x1, y1 = box
    x0 = max(0, x0 - pad)
    y0 = max(0, y0 - pad)
    x1 = min(im.size[0] - 1, x1 + pad)
    y1 = min(im.size[1] - 1, y1 + pad)

    samples: list[tuple[int, int, int]] = []
    for sx, sy in (
        (max(0, x0 - 4), y0 + (y1 - y0) // 2),
        (min(im.size[0] - 1, x1 + 4), y0 + (y1 - y0) // 2),
        (x0 + (x1 - x0) // 2, max(0, y0 - 4)),
        (x0 + (x1 - x0) // 2, min(im.size[1] - 1, y1 + 4)),
    ):
        p = im.getpixel((sx, sy))
        samples.append((p[0], p[1], p[2]))
    bg = tuple(sum(c[i] for c in samples) // len(samples) for i in range(3))
    bg_lum = 0.299 * bg[0] + 0.587 * bg[1] + 0.114 * bg[2]

    region = im.crop((x0, y0, x1 + 1, y1 + 1)).convert("RGBA")
    rp = region.load()
    rw, rh = region.size
    mask = Image.new("L", (rw, rh), 0)
    mp = mask.load()
    for y in range(rh):
        for x in range(rw):
            r, g, b, _a = rp[x, y]
            lum = 0.299 * r + 0.587 * g + 0.114 * b
            if lum > bg_lum + 18 or lum > 90:
                mp[x, y] = 255
    mask = mask.filter(ImageFilter.MaxFilter(5))
    mp = mask.load()
    # Fill each column by blending the background just above and just below the
    # box. Backdrops are gradients: one flat colour left a visible silhouette of
    # the old PlayStation logo behind the new mark.
    top_y = max(0, y0 - 1)
    bot_y = min(im.size[1] - 1, y1 + 1)
    for x in range(rw):
        a = im.getpixel((x0 + x, top_y))
        b = im.getpixel((x0 + x, bot_y))
        for y in range(rh):
            if mp[x, y] > 0:
                t = (y + 1) / (rh + 1)
                rp[x, y] = tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3)) + (255,)
    im.paste(region, (x0, y0))


def replace_logo(
    src: Path,
    dst: Path,
    logo_box: tuple[int, int, int, int],
    *,
    mark: Image.Image,
    align: str = "center",
    right_margin: int | None = None,
    as_rgb: bool = False,
    clear_pad: int = 4,
) -> dict:
    """Cover old PS4 lockup and paste the official PS4 Pro mark at matching height."""
    im = Image.open(src).convert("RGBA")
    x0, y0, x1, y1 = logo_box
    old_h = y1 - y0
    old_w = x1 - x0

    _erase_logo_pixels(im, logo_box, pad=clear_pad)

    # Leave room inside the lockup box so Pro pill rim + 'o' stay clear of edges
    # (Orbis/TV overscan + LANCZOS upscale both nibble the bottom stroke).
    inset = 18 if old_h >= 80 else 6
    target_h = max(1, old_h - inset)
    scaled = _scale_mark(mark, target_h)
    new_w, new_h = scaled.size

    if align == "top-right":
        margin = 48 if right_margin is None else right_margin
        px = im.size[0] - margin - new_w
        py = y0 + (old_h - new_h) // 2
    elif align == "left":
        px = x0
        py = y0 + (old_h - new_h) // 2
    else:
        px = x0 + (old_w - new_w) // 2
        py = y0 + (old_h - new_h) // 2

    px = max(0, min(px, im.size[0] - new_w))
    py = max(0, min(py, im.size[1] - new_h))
    im.alpha_composite(scaled, (px, py))

    if as_rgb:
        im.convert("RGB").save(dst, format="PNG", optimize=True)
    else:
        im.save(dst, format="PNG", optimize=True)

    return {
        "source": src.name,
        "size": f"{im.size[0]}x{im.size[1]}",
        "sha256": sha256_file(dst),
        "old_logo_bbox": list(logo_box),
        "new_mark_bbox": [px, py, px + new_w, py + new_h],
        "align": align,
    }


def ensure_slide_pristine(i: int) -> Path:
    slide = ROOT / f"slide-{i}.png"
    pristine = ROOT / f"slide-{i}-pristine.png"
    if not pristine.is_file() and slide.is_file():
        shutil.copy2(slide, pristine)
    return pristine if pristine.is_file() else slide


def main() -> None:
    # Always rebuild from example so a bad cached mark cannot stick.
    if MARK.is_file():
        MARK.unlink()
    if PILL_OFFICIAL.is_file():
        PILL_OFFICIAL.unlink()

    mark_info = build_mark_from_example()
    mark = Image.open(MARK).convert("RGBA")

    pristine_icon = ROOT / "icon0-pristine.png"
    pristine_splash = ROOT / "pkg-launch-backdrop-pristine.png"
    if not pristine_icon.is_file():
        raise SystemExit(f"missing {pristine_icon}")
    if not pristine_splash.is_file():
        raise SystemExit(f"missing {pristine_splash}")

    icon_info = replace_logo(
        pristine_icon,
        ROOT / "icon0.png",
        ICON_LOGO,
        mark=mark,
        align="center",
        clear_pad=8,
    )
    splash_info = replace_logo(
        pristine_splash,
        ROOT / "pkg-launch-backdrop.png",
        SPLASH_LOGO,
        mark=mark,
        align="center",
        as_rgb=True,
    )

    Image.open(ROOT / "pkg-launch-backdrop.png").convert("RGBA").save(
        ROOT / "pic0.png", format="PNG", optimize=True
    )
    Image.open(ROOT / "pkg-launch-backdrop.png").convert("RGBA").save(
        ROOT / "pic1.png", format="PNG", optimize=True
    )
    pic0_info = {
        "pic0_sha256": sha256_file(ROOT / "pic0.png"),
        "size": "1920x1080",
        "source": "pkg-launch-backdrop.png",
    }

    slide_infos: dict[str, dict] = {}
    for i in range(4):
        pristine = ensure_slide_pristine(i)
        if not pristine.is_file():
            continue
        slide_infos[f"slide-{i}"] = replace_logo(
            pristine,
            ROOT / f"slide-{i}.png",
            SLIDE_LOGO,
            mark=mark,
            align="top-right",
            right_margin=48,
            as_rgb=True,
            clear_pad=6,
        )

    (ROOT / "ps4-pro-official.png").write_bytes(MARK.read_bytes())

    if BRANDING.is_dir():
        Image.open(ROOT / "icon0.png").save(
            BRANDING / "icon-official-assets-v6.png", format="PNG", optimize=True
        )

    meta = {
        "pro_branding": {
            "note": "Official PS4 + Pro cutout from ps4-pro-example.png (no reinvented pill).",
            "example": EXAMPLE.name,
            "mark": mark_info,
            "pill_svg": PILL_SVG.name if PILL_SVG.is_file() else None,
            "mark_svg": MARK_SVG.name if MARK_SVG.is_file() else None,
            "icon0": icon_info,
            "pkg_launch_backdrop": splash_info,
            "launch_pic0": pic0_info,
            "slides": slide_infos,
        }
    }
    existing = json.loads(SOURCES.read_text()) if SOURCES.is_file() else {}
    existing["pro_branding"] = meta["pro_branding"]
    existing.setdefault("launch_pic0", {})
    existing["launch_pic0"].update(pic0_info)
    SOURCES.write_text(json.dumps(existing, indent=2) + "\n")
    # One concise build-log line (matches build-slides.py), not a raw multi-line JSON
    # dump: the full meta is persisted to the manifest file above, which consumers read.
    print(f"Pro branding applied: mark + icon0 + launch backdrop + pic0 + "
          f"{len(slide_infos)} slides; manifest -> {SOURCES.name}")


if __name__ == "__main__":
    main()
