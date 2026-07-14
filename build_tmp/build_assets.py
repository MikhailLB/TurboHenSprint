#!/usr/bin/env python3
"""Assemble the Assets.xcassets catalog for TurboHenSprint."""
import json
import os
import shutil
from PIL import Image

ROOT = "/Users/artsiom/greensun/TurboHenSprint"
CAT = f"{ROOT}/TurboHenSprint/Assets.xcassets"
SLICES = f"{ROOT}/build_tmp/slices"

os.makedirs(CAT, exist_ok=True)


def write_json(path, obj):
    with open(path, "w") as f:
        json.dump(obj, f, indent=2)


INFO = {"info": {"author": "xcode", "version": 1}}

# ---- root catalog ----
write_json(f"{CAT}/Contents.json", INFO)


def make_imageset(name, src_png):
    d = f"{CAT}/{name}.imageset"
    os.makedirs(d, exist_ok=True)
    fname = f"{name}.png"
    shutil.copy(src_png, f"{d}/{fname}")
    contents = {
        "images": [{"idiom": "universal", "filename": fname}],
        "info": {"author": "xcode", "version": 1},
        "properties": {"preserves-vector-representation": False},
    }
    write_json(f"{d}/Contents.json", contents)
    print("imageset:", name)


# Chicken sprites
for n in ["hen_run", "hen_happy", "hen_turbo", "hen_tired", "hen_victory"]:
    make_imageset(n, f"{SLICES}/{n}.png")

# Loading screens (use full-res source copies in project root)
make_imageset("loading_vertical", f"{ROOT}/Vertical_Loading_Screen.png")
make_imageset("loading_horizontal", f"{ROOT}/Horizontal_Loading_Screen.png")

# ---- App icon (flatten, strip alpha -> opaque RGB, 1024) ----
icon_src = f"{ROOT}/Icon.jpg"
icon = Image.open(icon_src).convert("RGB").resize((1024, 1024), Image.LANCZOS)
appdir = f"{CAT}/AppIcon.appiconset"
os.makedirs(appdir, exist_ok=True)
icon.save(f"{appdir}/AppIcon.png")
appicon_contents = {
    "images": [
        {"idiom": "universal", "platform": "ios", "size": "1024x1024",
         "filename": "AppIcon.png"}
    ],
    "info": {"author": "xcode", "version": 1},
}
write_json(f"{appdir}/Contents.json", appicon_contents)
print("appicon done")

# ---- Accent color (cyan) ----
accdir = f"{CAT}/AccentColor.colorset"
os.makedirs(accdir, exist_ok=True)
accent = {
    "colors": [{
        "idiom": "universal",
        "color": {
            "color-space": "srgb",
            "components": {"red": "0.267", "green": "0.847", "blue": "1.000", "alpha": "1.000"},
        },
    }],
    "info": {"author": "xcode", "version": 1},
}
write_json(f"{accdir}/Contents.json", accent)
print("accent done")
print("ALL ASSETS BUILT")
