#!/usr/bin/env python3
"""Stamp PS4 + vector Pro pill on icon, launch splash, and installer slides.

The old pipeline cut a ~456×68 raster from ps4-pro-example.png and LANCZOS-
scaled it onto 1080p art — the Pro pill turned to mush on big TVs.

Now:
  * PS4 + ™ wordmark is kept as a transparent mask (from the example cutout)
  * Pro pill is true vector (SVG source + PIL path rasterizer) drawn at the
    exact target pixel size for each surface
  * PIL-only (no cairosvg) so Docker release images stay happy
"""
from __future__ import annotations

import hashlib
import json
import re
import shutil
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent
BRANDING = ROOT.parents[2] / "branding"
SOURCES = ROOT / "shell-asset-sources.json"
EXAMPLE = ROOT / "ps4-pro-example.png"
MARK = ROOT / "ps4-pro-mark.png"
WORDMARK = ROOT / "ps4-wordmark-mask.png"
PILL_SVG = ROOT / "ps4-pro-pill.svg"
MARK_SVG = ROOT / "ps4-pro-mark.svg"

# Existing PS/PS4 lockup boxes on pristine masters (replaced wholesale).
ICON_LOGO = (101, 306, 401, 369)
SPLASH_LOGO = (582, 698, 1337, 854)
SLIDE_LOGO = (1042, 57, 1206, 91)

# Arial Bold "Pro" outlines (fontTools one-shot extract; unitsPerEm=2048).
# Advance width ≈ 3414. Embedded so Docker needs no font files.
_PRO_PATHS = (
    # P
    "M149 0V-1466H624Q894-1466 976-1444Q1102-1411 1187-1300.5Q1272-1190 1272-1015"
    "Q1272-880 1223-788Q1174-696 1098.5-643.5Q1023-591 945-574Q839-553 638-553H445V0Z"
    "M445-1218V-802H607Q782-802 841-825Q900-848 933.5-897Q967-946 967-1011"
    "Q967-1091 920-1143Q873-1195 801-1208Q748-1218 588-1218Z",
    # r
    "M1782 0H1501V-1062H1762V-911Q1829-1018 1882.5-1052Q1936-1086 2004-1086"
    "Q2100-1086 2189-1033L2102-788Q2031-834 1970-834Q1911-834 1870-801.5"
    "Q1829-769 1805.5-684Q1782-599 1782-328Z",
    # o
    "M2245-546Q2245-686 2314-817Q2383-948 2509.5-1017Q2636-1086 2792-1086"
    "Q3033-1086 3187-929.5Q3341-773 3341-534Q3341-293 3185.5-134.5Q3030 24 2794 24"
    "Q2648 24 2515.5-42Q2383-108 2314-235.5Q2245-363 2245-546Z"
    "M2533-531Q2533-373 2608-289Q2683-205 2793-205Q2903-205 2977.5-289"
    "Q3052-373 3052-533Q3052-689 2977.5-773Q2903-857 2793-857Q2683-857 2608-773"
    "Q2533-689 2533-531Z",
)
_PRO_ADVANCE = 3414.0


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def _svg_path_to_polygons(d: str, samples_per_curve: int = 12) -> list[list[tuple[float, float]]]:
    """Rasterize a minimal SVG path (M/L/H/V/Q/Z, absolute + relative) to polygons."""
    tokens = re.findall(r"[MmLlHhVvQqZz]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?", d)
    i = 0
    cmd = None
    polys: list[list[tuple[float, float]]] = []
    cur: list[tuple[float, float]] = []
    cx = cy = 0.0
    start = (0.0, 0.0)

    def flush() -> None:
        nonlocal cur
        if len(cur) >= 3:
            polys.append(cur)
        cur = []

    def take() -> float:
        nonlocal i
        v = float(tokens[i])
        i += 1
        return v

    while i < len(tokens):
        t = tokens[i]
        if re.match(r"[MmLlHhVvQqZz]", t):
            cmd = t
            i += 1
            if cmd in "Zz":
                if cur:
                    cur.append(start)
                flush()
            continue

        if cmd in "Mm":
            x, y = take(), take()
            if cmd == "m":
                x += cx
                y += cy
            flush()
            cur = [(x, y)]
            start = (x, y)
            cx, cy = x, y
            cmd = "l" if cmd == "m" else "L"
        elif cmd in "Ll":
            x, y = take(), take()
            if cmd == "l":
                x += cx
                y += cy
            cur.append((x, y))
            cx, cy = x, y
        elif cmd in "Hh":
            x = take()
            if cmd == "h":
                x += cx
            cur.append((x, cy))
            cx = x
        elif cmd in "Vv":
            y = take()
            if cmd == "v":
                y += cy
            cur.append((cx, y))
            cy = y
        elif cmd in "Qq":
            x1, y1, x, y = take(), take(), take(), take()
            if cmd == "q":
                x1 += cx
                y1 += cy
                x += cx
                y += cy
            for s in range(1, samples_per_curve + 1):
                tt = s / samples_per_curve
                ox = (1 - tt) * (1 - tt) * cx + 2 * (1 - tt) * tt * x1 + tt * tt * x
                oy = (1 - tt) * (1 - tt) * cy + 2 * (1 - tt) * tt * y1 + tt * tt * y
                cur.append((ox, oy))
            cx, cy = x, y
        else:
            # Unknown / stray number — skip
            i += 1
    flush()
    return polys


def _draw_pro_glyphs(
    img: Image.Image,
    origin_x: float,
    baseline_y: float,
    scale: float,
    *,
    fill: tuple[int, int, int, int] = (255, 255, 255, 255),
) -> None:
    """Paint embedded Arial Bold 'Pro' outlines into img (RGBA).

    TrueType counters (P bowl, o hole) need even-odd fill — XOR each subpath.
    """
    mask = Image.new("1", img.size, 0)
    for d in _PRO_PATHS:
        for poly in _svg_path_to_polygons(d):
            pts = [(origin_x + x * scale, baseline_y + y * scale) for x, y in poly]
            if len(pts) < 3:
                continue
            layer = Image.new("1", img.size, 0)
            ImageDraw.Draw(layer).polygon(pts, fill=1)
            mask = ImageChops.logical_xor(mask, layer)
    overlay = Image.new("RGBA", img.size, (0, 0, 0, 0))
    overlay.paste(fill, mask=mask.convert("L"))
    img.alpha_composite(overlay)


def draw_pro_pill(height: int) -> Image.Image:
    """Render a crisp vector Pro pill at the given pixel height."""
    if height < 8:
        height = 8
    # Match source mark proportions (~135×68).
    width = max(12, int(round(height * (135.0 / 68.0))))
    stroke = max(1, int(round(height * (3.2 / 68.0))))
    # Supersample for clean curves, then downscale.
    ss = 4 if height < 200 else 2
    W, H = width * ss, height * ss
    stroke_ss = max(1, stroke * ss)

    im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(im)
    inset = stroke_ss / 2.0
    # Stadium: radius = half inner height.
    radius = (H - stroke_ss) / 2.0
    box = [inset, inset, W - 1 - inset, H - 1 - inset]
    draw.rounded_rectangle(box, radius=radius, outline=(255, 255, 255, 255), width=stroke_ss)

    # Glyph scale: design advance 3414 → ~70% of pill width, baseline ~78% down.
    target_text_w = W * 0.62
    gscale = target_text_w / _PRO_ADVANCE
    # Font paths have baseline at y=0 and caps near y=-1466.
    text_w = _PRO_ADVANCE * gscale
    origin_x = (W - text_w) / 2.0
    # Optical vertical center of caps box [-1466, 24] ≈ -720.
    caps_mid = -720.0 * gscale
    baseline_y = H / 2.0 - caps_mid
    _draw_pro_glyphs(im, origin_x, baseline_y, gscale)

    if ss != 1:
        im = im.resize((width, height), Image.Resampling.LANCZOS)
    return im


def build_wordmark_mask() -> dict:
    """Cut PS4+™ (everything left of the Pro pill) from the example plate."""
    if not EXAMPLE.is_file():
        raise SystemExit(f"missing example mark: {EXAMPLE}")

    # Prefer rebuilding when example is newer than cached wordmark.
    if (
        WORDMARK.is_file()
        and MARK.is_file()
        and WORDMARK.stat().st_mtime >= EXAMPLE.stat().st_mtime
        and MARK.stat().st_mtime >= EXAMPLE.stat().st_mtime
    ):
        im = Image.open(WORDMARK).convert("RGBA")
        return {"size": f"{im.size[0]}x{im.size[1]}", "sha256": sha256_file(WORDMARK), "cached": True}

    src = Image.open(EXAMPLE).convert("RGBA")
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
    full = Image.merge("RGBA", (*white.split(), alpha_img))
    bbox = full.getbbox()
    if not bbox:
        raise SystemExit("example mark produced empty cutout")
    full = full.crop(bbox)
    fw, fh = full.size
    fpx = full.load()

    # Find the Pro pill: rightmost solid rounded block. Scan for a tall empty gap
    # near the right third, then keep everything left of that gap (+ small pad).
    col_ink = [
        sum(1 for y in range(fh) if fpx[x, y][3] > 40) for x in range(fw)
    ]
    # Pill starts after a vertical gutter (few ink rows) following dense PS4 ink.
    pill_x = fw
    run = 0
    for x in range(int(fw * 0.55), fw):
        if col_ink[x] < max(2, fh // 10):
            run += 1
            if run >= max(3, fw // 120):
                # Start of gutter — pill is to the right; wordmark ends at gutter start.
                pill_x = x - run + 1
                break
        else:
            run = 0

    word = full.crop((0, 0, max(1, pill_x), fh))
    # Trim trailing empty columns.
    wb = word.getbbox()
    if wb:
        word = word.crop(wb)
    word.save(WORDMARK, format="PNG", optimize=True)
    return {"size": f"{word.size[0]}x{word.size[1]}", "sha256": sha256_file(WORDMARK)}


def render_mark(height: int) -> Image.Image:
    """Compose PS4 wordmask + vector Pro pill at the requested pixel height."""
    if not WORDMARK.is_file():
        build_wordmark_mask()
    word = Image.open(WORDMARK).convert("RGBA")
    scale = height / word.size[1]
    ww = max(1, int(round(word.size[0] * scale)))
    wh = max(1, int(round(word.size[1] * scale)))
    word_s = word.resize((ww, wh), Image.Resampling.LANCZOS)

    pill = draw_pro_pill(height)
    gap = max(1, int(round(height * (6.0 / 68.0))))
    out = Image.new("RGBA", (ww + gap + pill.size[0], height), (0, 0, 0, 0))
    # Vertically center both (wordmask may be slightly shorter after trim).
    out.alpha_composite(word_s, (0, (height - wh) // 2))
    out.alpha_composite(pill, (ww + gap, (height - pill.size[1]) // 2))
    return out


def build_mark_reference() -> dict:
    """Write high-res reference PNG (and keep SVG siblings as vector source)."""
    build_wordmark_mask()
    # Reference height large enough that splash (156px) downscales, never upscales.
    mark = render_mark(512)
    mark.save(MARK, format="PNG", optimize=True)
    if not PILL_SVG.is_file() or not MARK_SVG.is_file():
        raise SystemExit("missing vector sources ps4-pro-pill.svg / ps4-pro-mark.svg")
    return {
        "size": f"{mark.size[0]}x{mark.size[1]}",
        "sha256": sha256_file(MARK),
        "pill_svg": PILL_SVG.name,
        "mark_svg": MARK_SVG.name,
        "wordmark": WORDMARK.name,
    }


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
    for y in range(rh):
        for x in range(rw):
            if mp[x, y] > 0:
                rp[x, y] = (bg[0], bg[1], bg[2], 255)
    im.paste(region, (x0, y0))


def replace_logo(
    src: Path,
    dst: Path,
    logo_box: tuple[int, int, int, int],
    *,
    align: str = "center",
    right_margin: int | None = None,
    as_rgb: bool = False,
    clear_pad: int = 4,
) -> dict:
    """Cover old PS4 lockup and paste a native-resolution vector Pro mark."""
    im = Image.open(src).convert("RGBA")
    x0, y0, x1, y1 = logo_box
    old_h = y1 - y0
    old_w = x1 - x0

    _erase_logo_pixels(im, logo_box, pad=clear_pad)

    # Draw at ≥2× box height then downscale into the box — keeps TV upscales sharp.
    render_h = max(old_h * 2, 128)
    mark = render_mark(render_h)
    scale = old_h / mark.size[1]
    new_w = max(1, int(round(mark.size[0] * scale)))
    new_h = max(1, int(round(mark.size[1] * scale)))
    scaled = mark.resize((new_w, new_h), Image.Resampling.LANCZOS)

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
        "render_h": render_h,
    }


def ensure_slide_pristine(i: int) -> Path:
    slide = ROOT / f"slide-{i}.png"
    pristine = ROOT / f"slide-{i}-pristine.png"
    if not pristine.is_file() and slide.is_file():
        shutil.copy2(slide, pristine)
    return pristine if pristine.is_file() else slide


def main() -> None:
    mark_info = build_mark_reference()

    pristine_icon = ROOT / "icon0-pristine.png"
    pristine_splash = ROOT / "pkg-launch-backdrop-pristine.png"
    if not pristine_icon.is_file():
        raise SystemExit(f"missing {pristine_icon}")
    if not pristine_splash.is_file():
        raise SystemExit(f"missing {pristine_splash}")

    icon_info = replace_logo(pristine_icon, ROOT / "icon0.png", ICON_LOGO, align="center")
    splash_info = replace_logo(
        pristine_splash,
        ROOT / "pkg-launch-backdrop.png",
        SPLASH_LOGO,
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
            "note": "PS4 wordmask + vector Pro pill (native size per surface).",
            "example": EXAMPLE.name,
            "mark": mark_info,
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
    print(json.dumps(meta, indent=2))


if __name__ == "__main__":
    main()
