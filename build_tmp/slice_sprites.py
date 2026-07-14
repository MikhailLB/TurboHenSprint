#!/usr/bin/env python3
"""Auto-slice the chicken sprite sheet into individual transparent PNGs.
Pure-PIL implementation using connected-component labeling on a downscaled
foreground mask (fast, no numpy/scipy).
"""
import sys
from collections import deque
from PIL import Image, ImageChops

SRC = sys.argv[1]
OUT = sys.argv[2]
THR = 244

img = Image.open(SRC).convert("RGBA")
w, h = img.size
r, g, b, a = img.split()
opaque_bg = a.getextrema()[0] > 250


def white_mask(rr, gg, bb):
    rm = rr.point(lambda p: 255 if p > THR else 0)
    gm = gg.point(lambda p: 255 if p > THR else 0)
    bm = bb.point(lambda p: 255 if p > THR else 0)
    return ImageChops.multiply(ImageChops.multiply(rm, gm), bm)


if opaque_bg:
    fg = ImageChops.invert(white_mask(r, g, b))
else:
    fg = a.point(lambda p: 255 if p > 30 else 0)

fg_data = list(fg.getdata())

# ---- downscaled mask via max-pool ----
SCALE = 4
sw = (w + SCALE - 1) // SCALE
sh = (h + SCALE - 1) // SCALE
small = [False] * (sw * sh)
for sy in range(sh):
    for sx in range(sw):
        hit = False
        for dy in range(SCALE):
            y = sy * SCALE + dy
            if y >= h:
                break
            base = y * w
            for dx in range(SCALE):
                x = sx * SCALE + dx
                if x >= w:
                    break
                if fg_data[base + x]:
                    hit = True
                    break
            if hit:
                break
        small[sy * sw + sx] = hit

# ---- connected components (4-neighour BFS) ----
labels = [0] * (sw * sh)
comps = []  # (area, sx0, sy0, sx1, sy1)
cur = 0
for i in range(sw * sh):
    if small[i] and labels[i] == 0:
        cur += 1
        q = deque([i])
        labels[i] = cur
        area = 0
        sx0 = sx1 = i % sw
        sy0 = sy1 = i // sw
        while q:
            p = q.popleft()
            area += 1
            px = p % sw
            py = p // sw
            if px < sx0: sx0 = px
            if px > sx1: sx1 = px
            if py < sy0: sy0 = py
            if py > sy1: sy1 = py
            for np_ in (p - 1 if px > 0 else -1,
                        p + 1 if px < sw - 1 else -1,
                        p - sw if py > 0 else -1,
                        p + sw if py < sh - 1 else -1):
                if np_ >= 0 and small[np_] and labels[np_] == 0:
                    labels[np_] = cur
                    q.append(np_)
        comps.append((area, sx0, sy0, sx1, sy1))

comps = [c for c in comps if c[0] > 60]  # drop tiny blobs (small-px area)
print("components:", len(comps))

# Refine each to a tight full-res bbox
refined = []
for (area, sx0, sy0, sx1, sy1) in comps:
    x0 = max(0, sx0 * SCALE - SCALE)
    y0 = max(0, sy0 * SCALE - SCALE)
    x1 = min(w - 1, (sx1 + 1) * SCALE + SCALE)
    y1 = min(h - 1, (sy1 + 1) * SCALE + SCALE)
    minx = x1; maxx = x0; miny = y1; maxy = y0; cnt = 0
    for y in range(y0, y1 + 1):
        rb = y * w
        for x in range(x0, x1 + 1):
            if fg_data[rb + x]:
                cnt += 1
                if x < minx: minx = x
                if x > maxx: maxx = x
                if y < miny: miny = y
                if y > maxy: maxy = y
    if cnt < 3000:
        continue
    refined.append((cnt, minx, miny, maxx, maxy))

refined.sort(key=lambda s: -s[0])
hero = refined[0]
rest = sorted(refined[1:], key=lambda s: s[1])
ordered = [hero] + rest
names = ["hen_run", "hen_happy", "hen_turbo", "hen_tired", "hen_victory"]
print("final sprites:", len(refined))

pad = 10
for idx, (cnt, x0, y0, x1, y1) in enumerate(ordered):
    if idx >= len(names):
        break
    name = names[idx]
    cx0 = max(0, x0 - pad)
    cy0 = max(0, y0 - pad)
    cx1 = min(w, x1 + pad + 1)
    cy1 = min(h, y1 + pad + 1)
    crop = img.crop((cx0, cy0, cx1, cy1))
    if opaque_bg:
        cr, cg, cb, ca = crop.split()
        crop.putalpha(ImageChops.invert(white_mask(cr, cg, cb)))
    crop.save(f"{OUT}/{name}.png")
    print(f"saved {name}: {crop.width}x{crop.height} (px={cnt})")
