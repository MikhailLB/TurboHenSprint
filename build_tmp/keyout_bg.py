#!/usr/bin/env python3
"""Remove a baked-in background by flood-filling from the image borders and
stopping at the dark cartoon outline of the subject. Anything reachable from
the edges (the checkerboard / white bg) becomes transparent; the outlined
object (including its light interior) is preserved.
"""
import sys
from collections import deque
from PIL import Image

SRC = sys.argv[1]
DST = sys.argv[2]
# luminance below this is treated as the object's dark outline (a barrier)
BARRIER = int(sys.argv[3]) if len(sys.argv) > 3 else 95

im = Image.open(SRC).convert("RGBA")
w, h = im.size
px = im.load()

def lum(p):
    return 0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2]

# barrier = dark outline pixels (flood cannot pass through them)
barrier = bytearray(w * h)
for y in range(h):
    for x in range(w):
        if lum(px[x, y]) < BARRIER:
            barrier[y * w + x] = 1

visited = bytearray(w * h)
q = deque()

def seed(x, y):
    i = y * w + x
    if not visited[i] and not barrier[i]:
        visited[i] = 1
        q.append((x, y))

for x in range(w):
    seed(x, 0); seed(x, h - 1)
for y in range(h):
    seed(0, y); seed(w - 1, y)

while q:
    x, y = q.popleft()
    if x > 0: seed(x - 1, y)
    if x < w - 1: seed(x + 1, y)
    if y > 0: seed(x, y - 1)
    if y < h - 1: seed(x, y + 1)

# make flooded background transparent; soften the boundary a touch
cleared = 0
for y in range(h):
    for x in range(w):
        if visited[y * w + x]:
            r, g, b, a = px[x, y]
            px[x, y] = (r, g, b, 0)
            cleared += 1

# autocrop to content + small padding, then keep square-ish
bbox = im.getbbox()
if bbox:
    pad = 16
    l, t, r, b = bbox
    l = max(0, l - pad); t = max(0, t - pad)
    r = min(w, r + pad); b = min(h, b + pad)
    im = im.crop((l, t, r, b))

im.save(DST)
print(f"{DST}: cleared {cleared} px ({100*cleared/(w*h):.1f}%), final {im.size}")
