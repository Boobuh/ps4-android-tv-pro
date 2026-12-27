"""Standard (Fat/Slim) branding: same assets as build-pro-branding.py but with the
plain PS4 wordmark (Pro pill cut off the 4K lockup). Outputs *-std.png next to the
Pro files; the launcher picks per console (GPU Gladius 0x9924 = Pro).
Run after build-pro-branding.py (needs ps4-pro-mark.png)."""
import importlib.util
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("pro", ROOT / "build-pro-branding.py")
pro = importlib.util.module_from_spec(spec); spec.loader.exec_module(pro)

mark = Image.open(ROOT / "ps4-pro-mark.png").convert("RGBA")
a = mark.split()[3]; w, h = mark.size
cols = [any(a.getpixel((x, y)) > 40 for y in range(h)) for x in range(w)]
# the Pro pill is the right-most ink run after the widest empty gap in the right half
gaps, x = [], w // 2
while x < w:
    if not cols[x]:
        s = x
        while x < w and not cols[x]: x += 1
        gaps.append((x - s, s))
    x += 1
gap_len, gap_start = max(gaps)
std = mark.crop((0, 0, gap_start, h)); std = std.crop(std.split()[3].getbbox())
std.save(ROOT / "ps4-mark-std.png", optimize=True)
print("std mark", std.size, "cut at", gap_start, "gap", gap_len)

outs = {
    "icon0-std.png": ("icon0-pristine.png", pro.ICON_LOGO, {"align": "center", "clear_pad": 8}),
    "pkg-launch-backdrop-std.png": ("pkg-launch-backdrop-pristine.png", pro.SPLASH_LOGO, {"align": "center", "as_rgb": True}),
}
for i in range(4):
    outs[f"slide-{i}-std.png"] = (f"slide-{i}-pristine.png", pro.SLIDE_LOGO, {"align": "top-right", "right_margin": 48, "as_rgb": True, "clear_pad": 6})
for dst, (src, box, kw) in outs.items():
    if (ROOT / src).is_file():
        pro.replace_logo(ROOT / src, ROOT / dst, box, mark=std, **kw)
        print("built", dst)
