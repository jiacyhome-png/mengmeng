#!/usr/bin/env python3
"""Generate shadow-silhouette icons (images/shadow_<key>.png) from existing icons.

Used by the 看图乐园 "影子配对" unit (3 岁启蒙图片题): the child sees a black
silhouette and taps the matching picture.

Usage:
    python3 tools/make_shadows.py            # default animal set
    python3 tools/make_shadows.py cat dog    # specific icon keys
    python3 tools/make_shadows.py --preview  # also write tools/shadows_preview.png

Method: threshold dark ink, close small gaps (dilate), flood-fill the background
from the image borders, then everything not reachable from the border becomes
part of the silhouette (black on white).
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

PLUGIN_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG_DIR = os.path.join(PLUGIN_DIR, "images")
DEFAULT_KEYS = ["cat", "dog", "bird", "fish", "rabbit", "duck", "tiger", "elephant"]


def make_shadow(src_path, dst_path, thresh=150, close=5):
    im = Image.open(src_path).convert("L")
    # white = ink, black = background
    ink = im.point(lambda v: 255 if v < thresh else 0)
    if close >= 3:
        ink = ink.filter(ImageFilter.MaxFilter(close))
    work = ink.copy()
    w, h = work.size
    for pt in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]:
        if work.getpixel(pt) == 0:
            ImageDraw.floodfill(work, pt, 128)
    # border-reachable background -> 128; everything else -> silhouette (black)
    out = work.point(lambda v: 255 if v == 128 else 0)
    out.save(dst_path)
    return out


def main(argv):
    preview = "--preview" in argv
    keys = [a for a in argv[1:] if not a.startswith("--")] or DEFAULT_KEYS
    made = []
    for key in keys:
        src = os.path.join(IMG_DIR, key + ".png")
        if not os.path.exists(src):
            print("skip (missing):", key)
            continue
        dst = os.path.join(IMG_DIR, "shadow_" + key + ".png")
        out = make_shadow(src, dst)
        made.append((key, out))
        print("shadow:", key, "->", os.path.relpath(dst, PLUGIN_DIR))
    if preview and made:
        cell = 200
        sheet = Image.new("L", (cell * len(made), cell * 2), 255)
        for i, (key, sh) in enumerate(made):
            src = Image.open(os.path.join(IMG_DIR, key + ".png")).convert("L")
            sheet.paste(src.resize((cell, cell)), (i * cell, 0))
            sheet.paste(sh.resize((cell, cell)), (i * cell, cell))
        p = os.path.join(PLUGIN_DIR, "tools", "shadows_preview.png")
        sheet.save(p)
        print("preview ->", os.path.relpath(p, PLUGIN_DIR))
    print("done", len(made), "shadows")


if __name__ == "__main__":
    main(sys.argv)
