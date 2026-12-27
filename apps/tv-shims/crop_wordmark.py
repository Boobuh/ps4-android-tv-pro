"""Cut an app's own wordmark out of a console screenshot into a transparent PNG.
usage: crop_wordmark.py SCREENSHOT OUT x0 y0 x1 y1 MODE
MODE blue: keep saturated-blue pixels (Facebook header); white: keep bright pixels
on a dark header (Instagram dark mode). Wordmarks are not committed (tools/ is gitignored)."""
import sys

from PIL import Image

src, out, x0, y0, x1, y1, mode = sys.argv[1], sys.argv[2], *map(int, sys.argv[3:7]), sys.argv[7]
im = Image.open(src).convert('RGB').crop((x0, y0, x1, y1))
w, h = im.size
alpha = Image.new('L', (w, h)); px = im.load(); ap = alpha.load()
for y in range(h):
    for x in range(w):
        r, g, b = px[x, y]
        if mode == 'blue':
            a = max(0, min(255, (b - r) * 2)) if b > 150 and r < 120 else 0
        else:
            a = max(0, min(255, (min(r, g, b) - 60) * 2))
        ap[x, y] = a
box = alpha.getbbox()
assert box, 'no wordmark pixels found in box'
color = (24, 119, 242) if mode == 'blue' else (255, 255, 255)
res = Image.new('RGBA', (w, h), color + (0,)); res.putalpha(alpha)
res = res.crop(box)
res.save(out); print(out, res.size)
