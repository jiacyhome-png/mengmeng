#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Generate Kindle Scriptlet standalone launcher (MengMeng.sh) + high-contrast
cover icon (MengMeng.sh.sdr/icon.png), matching KOReader.sh's KMC format.

Copy both to <Kindle>/documents/ to get a one-tap home-screen icon that opens
小小启蒙家 directly (skipping the KOReader file manager).
"""
import base64
import io
import os
from PIL import Image, ImageDraw, ImageFont

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(BASE, "launcher")
FONT_CJK = os.environ.get("MENGMENG_FONT_CJK") or "/System/Library/Fonts/STHeiti Medium.ttc"
if not os.path.exists(FONT_CJK):
    raise FileNotFoundError("Set MENGMENG_FONT_CJK to a CJK font path.")


def render_cover_png():
    W, H = 600, 900
    img = Image.new("RGB", (W, H), (255, 255, 255))
    d = ImageDraw.Draw(img)

    d.rectangle([18, 18, W - 18, H - 18], outline=(20, 20, 20), width=8)
    d.rectangle([32, 32, W - 32, H - 32], outline=(170, 170, 170), width=2)

    banner_w, banner_h = 360, 70
    bx, by = (W - banner_w) // 2, 64
    d.rounded_rectangle([bx, by, bx + banner_w, by + banner_h], radius=35, fill=(25, 25, 25))
    d.text((W // 2, by + banner_h // 2), "学前启蒙 · 3-6岁",
           fill=(255, 255, 255), font=ImageFont.truetype(FONT_CJK, 36), anchor="mm")

    badges = ["字", "拼", "语", "数", "A", "玩"]
    box = 130
    gap = 30
    start_x = (W - (box * 3 + gap * 2)) // 2
    start_y = 175
    for i, ch in enumerate(badges):
        r, c = divmod(i, 3)
        x = start_x + c * (box + gap)
        y = start_y + r * (box + gap)
        d.rounded_rectangle([x, y, x + box, y + box], radius=14,
                            fill=(255, 255, 255), outline=(20, 20, 20), width=6)
        mx, my = x + box // 2, y + box // 2
        for dx in range(18, box - 18, 26):
            d.line([(x + dx, my), (min(x + dx + 12, x + box - 18), my)], fill=(185, 185, 185), width=3)
        for dy in range(18, box - 18, 26):
            d.line([(mx, y + dy), (mx, min(y + dy + 12, y + box - 18))], fill=(185, 185, 185), width=3)
        d.text((mx, my), ch, fill=(10, 10, 10),
               font=ImageFont.truetype(FONT_CJK, 78), anchor="mm")

    d.text((W // 2, 575), "小小启蒙家",
           fill=(10, 10, 10), font=ImageFont.truetype(FONT_CJK, 92), anchor="mm")
    d.line([(90, 650), (W - 90, 650)], fill=(120, 120, 120), width=3)
    d.text((W // 2, 705), "识字 · 拼音 · 语文 · 数学",
           fill=(45, 45, 45), font=ImageFont.truetype(FONT_CJK, 34), anchor="mm")
    d.text((W // 2, 760), "英语 · 趣味游戏",
           fill=(45, 45, 45), font=ImageFont.truetype(FONT_CJK, 34), anchor="mm")
    d.text((W // 2, 830), "点我一键开始",
           fill=(25, 25, 25), font=ImageFont.truetype(FONT_CJK, 30), anchor="mm")

    buf = io.BytesIO()
    img.save(buf, format="PNG", optimize=True)
    return buf.getvalue()


def main():
    os.makedirs(os.path.join(OUT_DIR, "MengMeng.sh.sdr"), exist_ok=True)
    png_bytes = render_cover_png()
    b64 = base64.b64encode(png_bytes).decode("ascii")

    icon_path = os.path.join(OUT_DIR, "MengMeng.sh.sdr", "icon.png")
    with open(icon_path, "wb") as f:
        f.write(png_bytes)

    sh_lines = [
        "#!/bin/sh",
        "# Name: 小小启蒙家",
        "# Author: 学前启蒙",
        f"# Icon: data:image/png;base64,{b64}",
        "# DontUseFBInk",
        "",
        "mkdir -p /mnt/us/koreader/settings",
        "printf '%s\\n' '1' > /mnt/us/koreader/settings/mengmeng_standalone.flag",
        "sync",
        "/var/local/kmc/bin/kpm launch koreader --asap",
        "",
    ]
    sh_path = os.path.join(OUT_DIR, "MengMeng.sh")
    with open(sh_path, "wb") as f:
        f.write("\n".join(sh_lines).encode("utf-8"))

    print(f"Wrote {icon_path} ({len(png_bytes)} bytes)")
    print(f"Wrote {sh_path} ({os.path.getsize(sh_path)} bytes, LF-only UTF-8)")


if __name__ == "__main__":
    main()
