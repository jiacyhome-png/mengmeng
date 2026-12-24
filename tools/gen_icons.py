#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""【备用/离线】用 Pillow 为 mengmeng.koplugin 生成统一风格的卡通图标。

正式图标由 tools/comfy_icons.py 通过本地 ComfyUI（Z-Image Turbo）重绘到 images/；
本脚本是纯离线备用方案，输出到 tools/icons_pil/（不会覆盖 images/），
需要时可把输出拷到 images/ 使用。

风格：简笔卡通 —— 粗黑描边 + 浅灰填充 + 简单表情（眼睛+微笑）。
所有图标在 2 倍超采样画布上绘制后缩到 240x240，输出 8-bit 灰度 PNG，
供 KOReader ImageWidget 在墨水屏上直接渲染。

用法:
    python3 tools/gen_icons.py            # 生成 tools/icons_pil/*.png + tools/icon_preview_pil.png
"""
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, ".."))
# 旧版 Pillow 生成器输出到 tools/icons_pil/（备用/离线方案）。
# 正式图标由 tools/comfy_icons.py（本地 ComfyUI）生成到 images/，避免互相覆盖。
IMG_DIR = os.path.join(HERE, "icons_pil")

SS = 2            # 超采样倍数
SIZE = 240        # 输出图标边长（像素）
N = SIZE * SS     # 工作画布边长

PAPER = 252       # 背景（近白）
INK = 0           # 描边（黑）
FILL = 214        # 浅灰填充
MID = 150         # 中灰填充
DARK = 92         # 深灰填充
OL = 10           # 标准描边宽度（SS 像素）
OL2 = 7           # 细节描边宽度

ICONS = {}        # name -> (draw_fn, category)


def icon(name, cat):
    """注册一个图标绘制函数。"""
    def deco(fn):
        ICONS[name] = (fn, cat)
        return fn
    return deco


class Painter:
    """在 SS 倍画布上作图的小画笔。坐标以 SS 像素计（画布 480x480）。"""

    def __init__(self):
        self.img = Image.new("L", (N, N), PAPER)
        self.d = ImageDraw.Draw(self.img)

    def ell(self, cx, cy, rx, ry, fill=FILL, ow=OL):
        self.d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry],
                       fill=fill, outline=INK, width=ow)

    def ellf(self, cx, cy, rx, ry, fill=INK):
        self.d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=fill)

    def rrect(self, x0, y0, x1, y1, fill=FILL, ow=OL, r=12):
        self.d.rounded_rectangle([x0, y0, x1, y1], fill=fill,
                                 outline=INK, width=ow, radius=r)

    def poly(self, pts, fill=FILL, ow=OL):
        self.d.polygon(pts, fill=fill)
        self.d.line(list(pts) + [pts[0]], fill=INK, width=ow, joint="curve")

    def line(self, pts, w=OL, fill=INK):
        self.d.line(pts, fill=fill, width=w, joint="curve")

    def arc(self, cx, cy, r, a0, a1, w=OL, fill=INK):
        self.d.arc([cx - r, cy - r, cx + r, cy + r], a0, a1,
                   fill=fill, width=w)

    def chord(self, cx, cy, r, a0, a1, fill=MID):
        self.d.chord([cx - r, cy - r, cx + r, cy + r], a0, a1, fill=fill)

    def dot(self, cx, cy, r, fill=INK):
        self.d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=fill)

    def face(self, cx, cy, r, mood="happy", eyes=True):
        """可爱表情：两只眼睛（带高光）+ 微笑/难过嘴巴。"""
        er = max(4, int(r * 0.16))
        ex = int(r * 0.45)
        if eyes:
            self.dot(cx - ex, cy - int(r * 0.18), er)
            self.dot(cx + ex, cy - int(r * 0.18), er)
            self.dot(cx - ex + er * 0.4, cy - int(r * 0.18) - er * 0.45,
                     max(2, er * 0.35), PAPER)
            self.dot(cx + ex + er * 0.4, cy - int(r * 0.18) - er * 0.45,
                     max(2, er * 0.35), PAPER)
        mr = int(r * 0.55)
        my = cy + int(r * 0.12)
        mw = max(4, OL - 3)
        if mood == "happy":
            self.arc(cx, my, mr, 15, 165, w=mw)
        elif mood == "sad":
            self.arc(cx, my, mr, 195, 345, w=mw)
        elif mood == "open":
            self.ellf(cx, my + mr * 0.45, mr * 0.32, mr * 0.4)

    def finish(self):
        return self.img.resize((SIZE, SIZE), Image.LANCZOS)


def star_pts(cx, cy, r_out, r_in, points=5, rot=-90):
    pts = []
    for i in range(points * 2):
        ang = math.radians(rot + i * 360.0 / (points * 2))
        r = r_out if i % 2 == 0 else r_in
        pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang)))
    return pts


def heart_pts(cx, cy, r):
    return [
        (cx, cy + r * 1.05),
        (cx - r * 0.92, cy + r * 0.05),
        (cx - r * 0.98, cy - r * 0.55),
        (cx - r * 0.45, cy - r * 0.85),
        (cx, cy - r * 0.38),
        (cx + r * 0.45, cy - r * 0.85),
        (cx + r * 0.98, cy - r * 0.55),
        (cx + r * 0.92, cy + r * 0.05),
    ]


def wave_line(P, y, x0, x1, amp=22, w=OL, fill=INK, steps=36):
    pts = []
    for i in range(steps + 1):
        x = x0 + (x1 - x0) * i / steps
        yy = y + amp * math.sin(i / steps * math.pi * 3)
        pts.append((x, yy))
    P.line(pts, w=w, fill=fill)


def drop(P, x, y, r, fill=FILL):
    """水滴形。"""
    P.poly([(x, y - r * 1.7), (x - r * 0.85, y + r * 0.25),
            (x, y + r), (x + r * 0.85, y + r * 0.25)], fill=fill)


def cloud(P, cx, cy, s=1.0, fill=FILL):
    """ fluffy 云朵：几个圆 bumps + 底座。"""
    P.ell(cx - 62 * s, cy + 14 * s, 52 * s, 42 * s, fill=fill)
    P.ell(cx + 8 * s, cy - 14 * s, 62 * s, 54 * s, fill=fill)
    P.ell(cx + 66 * s, cy + 16 * s, 46 * s, 40 * s, fill=fill)
    P.rrect(cx - 80 * s, cy + 8 * s, cx + 90 * s, cy + 52 * s,
            fill=fill, r=int(30 * s))


# =====================================================================
# 自然（nature）
# =====================================================================

@icon("sun", "nature")
def i_sun(P):
    for k in range(8):
        a = math.radians(k * 45)
        P.line([(240 + 150 * math.cos(a), 240 + 150 * math.sin(a)),
                (240 + 196 * math.cos(a), 240 + 196 * math.sin(a))], w=OL)
    P.ell(240, 240, 116, 116)
    P.face(240, 240, 116)


@icon("moon", "nature")
def i_moon(P):
    P.arc(252, 240, 104, 65, 295, w=58)
    P.face(206, 246, 56)
    P.poly(star_pts(352, 110, 30, 13), fill=MID)
    P.poly(star_pts(330, 330, 22, 9), fill=MID)


@icon("star", "nature")
def i_star(P):
    P.poly(star_pts(240, 240, 132, 56), fill=FILL)
    P.face(240, 262, 56)


@icon("sky", "nature")
def i_sky(P):
    # 太阳 + 云
    for k in range(6):
        a = math.radians(k * 60)
        P.line([(136 + 66 * math.cos(a), 130 + 66 * math.sin(a)),
                (136 + 92 * math.cos(a), 130 + 92 * math.sin(a))], w=OL2)
    P.ell(136, 130, 50, 50)
    cloud(P, 280, 280, 1.05)


@icon("ground", "nature")
def i_ground(P):
    P.poly([(110, 340), (240, 210), (370, 340)], fill=MID)
    # 草丛
    P.arc(180, 330, 34, 200, 340, w=OL2)
    P.arc(260, 320, 40, 200, 340, w=OL2)
    P.arc(330, 335, 30, 200, 340, w=OL2)
    P.line([(100, 340), (380, 340)], w=OL)
    P.dot(160, 380, 12, DARK)
    P.dot(300, 385, 10, DARK)


@icon("mountain", "nature")
def i_mountain(P):
    P.poly([(150, 360), (290, 110), (430, 360)], fill=MID)
    P.poly([(60, 360), (185, 175), (310, 360)], fill=FILL)
    # 雪顶
    P.poly([(185, 175), (150, 235), (220, 235)], fill=PAPER, ow=OL2)


@icon("water", "nature")
def i_water(P):
    wave_line(P, 200, 90, 390, 20, OL)
    wave_line(P, 280, 90, 390, 24, OL)
    wave_line(P, 360, 110, 370, 20, OL)
    drop(P, 380, 110, 42, MID)


@icon("fire", "nature")
def i_fire(P):
    P.poly([(240, 70), (168, 205), (158, 330), (240, 392),
            (322, 330), (312, 205)], fill=FILL)
    P.poly([(240, 185), (202, 285), (240, 345), (278, 285)], fill=MID, ow=OL2)
    P.face(240, 268, 52)


@icon("wind", "nature")
def i_wind(P):
    wave_line(P, 160, 100, 340, 16, OL)
    P.arc(360, 160, 26, 0, 300, w=OL)
    wave_line(P, 250, 90, 330, 20, OL)
    wave_line(P, 340, 110, 320, 14, OL)


@icon("rain", "nature")
def i_rain(P):
    cloud(P, 240, 170, 1.05)
    drop(P, 170, 320, 30, MID)
    drop(P, 240, 355, 30, MID)
    drop(P, 310, 320, 30, MID)


@icon("cloud", "nature")
def i_cloud(P):
    cloud(P, 240, 230, 1.3)


@icon("snow", "nature")
def i_snow(P):
    # 雪人
    P.ell(240, 330, 92, 88)
    P.ell(240, 212, 58, 58)
    P.face(240, 212, 58)
    # 帽子
    P.rrect(196, 128, 284, 158, fill=MID, r=8)
    P.rrect(210, 92, 270, 132, fill=MID, r=8)
    # 手臂
    P.line([(150, 300), (96, 260)], w=OL2)
    P.line([(120, 285), (104, 250)], w=OL2)
    P.line([(330, 300), (384, 260)], w=OL2)
    P.line([(360, 285), (376, 250)], w=OL2)


@icon("flower", "nature")
def i_flower(P):
    for k in range(6):
        a = math.radians(k * 60 - 90)
        P.ell(240 + 82 * math.cos(a), 240 + 82 * math.sin(a), 44, 44)
    P.ell(240, 240, 42, 42, fill=MID)
    P.face(240, 240, 42)
    P.line([(240, 320), (240, 420)], w=OL2)
    P.ell(272, 366, 26, 16, fill=MID, ow=OL2)


@icon("grass", "nature")
def i_grass(P):
    P.arc(150, 340, 52, 205, 335, w=OL)
    P.arc(215, 345, 46, 210, 330, w=OL)
    P.arc(290, 340, 56, 200, 340, w=OL)
    P.arc(355, 345, 44, 210, 330, w=OL)
    P.line([(100, 350), (390, 350)], w=OL)


@icon("tree", "nature")
def i_tree(P):
    P.rrect(222, 280, 258, 410, fill=MID, r=10)
    P.ell(166, 226, 56, 52)
    P.ell(314, 226, 56, 52)
    P.ell(240, 170, 92, 82)
    P.face(240, 176, 62)


@icon("stone", "nature")
def i_stone(P):
    P.poly([(150, 330), (168, 205), (258, 160), (345, 225), (352, 330)],
           fill=MID)
    P.line([(258, 180), (238, 262), (278, 300)], w=OL2)
    P.face(250, 252, 52)


@icon("field", "nature")
def i_field(P):
    P.rrect(120, 160, 360, 360, fill=FILL, r=8)
    P.line([(240, 160), (240, 360)], w=OL)
    P.line([(120, 260), (360, 260)], w=OL)
    # 嫩芽
    P.arc(180, 140, 24, 200, 340, w=OL2)
    P.arc(300, 140, 24, 200, 340, w=OL2)


@icon("soil", "nature")
def i_soil(P):
    P.ell(240, 330, 118, 66, fill=MID)
    P.arc(200, 260, 30, 200, 340, w=OL2)
    P.arc(262, 250, 34, 200, 340, w=OL2)
    P.dot(160, 372, 11, DARK)
    P.dot(310, 376, 9, DARK)


@icon("gold", "nature")
def i_gold(P):
    P.ell(240, 240, 112, 112)
    P.ell(240, 240, 76, 76, fill=PAPER)
    P.poly(star_pts(240, 240, 46, 20), fill=DARK, ow=OL2)


@icon("light", "nature")
def i_light(P):
    P.ell(240, 200, 84, 84)
    P.line([(222, 218), (240, 182), (258, 218)], w=OL2)
    P.rrect(212, 284, 268, 348, fill=MID, r=10)
    for k in range(5):
        a = math.radians(-160 + k * 40)
        P.line([(240 + 100 * math.cos(a), 200 + 100 * math.sin(a)),
                (240 + 128 * math.cos(a), 200 + 128 * math.sin(a))], w=OL2)


# =====================================================================
# 动物（animals）
# =====================================================================

@icon("cat", "animals")
def i_cat(P):
    P.poly([(168, 175), (138, 88), (218, 152)], fill=FILL)
    P.poly([(312, 175), (342, 88), (262, 152)], fill=FILL)
    P.poly([(172, 168), (152, 108), (206, 150)], fill=PAPER, ow=OL2)
    P.poly([(308, 168), (328, 108), (274, 150)], fill=PAPER, ow=OL2)
    P.ell(240, 258, 104, 104)
    P.face(240, 262, 92)
    # 胡须
    P.line([(128, 272), (168, 266)], w=OL2)
    P.line([(128, 296), (168, 290)], w=OL2)
    P.line([(312, 266), (352, 272)], w=OL2)
    P.line([(312, 290), (352, 296)], w=OL2)
    P.dot(240, 292, 10, DARK)


@icon("dog", "animals")
def i_dog(P):
    P.ell(146, 226, 34, 62, fill=MID)
    P.ell(334, 226, 34, 62, fill=MID)
    P.ell(240, 258, 100, 100)
    P.face(240, 258, 88)
    P.ell(240, 330, 22, 30, fill=MID, ow=OL2)  # 舌头
    P.dot(240, 288, 11, DARK)


@icon("bird", "animals")
def i_bird(P):
    P.ell(228, 272, 88, 88)
    P.ell(196, 284, 46, 34, fill=MID, ow=OL2)   # 翅膀
    P.poly([(316, 246), (372, 262), (316, 282)], fill=DARK)  # 嘴
    P.face(240, 250, 60)
    P.poly([(140, 262), (84, 230), (96, 300)], fill=MID, ow=OL2)  # 尾羽
    P.line([(240, 180), (252, 130)], w=OL2)     # 呆毛


@icon("fish", "animals")
def i_fish(P):
    P.ell(210, 262, 108, 68)
    P.poly([(318, 262), (392, 192), (392, 332)], fill=MID)
    P.arc(210, 196, 40, 200, 340, w=OL2)        # 背鳍
    P.dot(162, 238, 12)
    P.arc(190, 280, 26, 15, 165, w=OL2)         # 微笑
    P.dot(388, 262, 8, PAPER)


@icon("cow", "animals")
def i_cow(P):
    P.arc(172, 168, 36, 180, 360, w=13)         # 角
    P.arc(308, 168, 36, 180, 360, w=13)
    P.ell(150, 240, 26, 18, fill=MID, ow=OL2)   # 耳
    P.ell(330, 240, 26, 18, fill=MID, ow=OL2)
    P.ell(240, 268, 96, 96)
    P.ell(292, 210, 34, 28, fill=DARK, ow=OL2)  # 斑块
    P.face(240, 272, 84)
    P.dot(218, 318, 8, DARK)
    P.dot(262, 318, 8, DARK)


@icon("sheep", "animals")
def i_sheep(P):
    P.ell(168, 252, 48, 46)
    P.ell(312, 252, 48, 46)
    P.ell(240, 168, 54, 46)
    P.ell(240, 246, 96, 92)
    P.face(240, 250, 80)
    P.arc(186, 170, 24, 180, 360, w=OL2)        # 卷角
    P.arc(294, 170, 24, 180, 360, w=OL2)


@icon("horse", "animals")
def i_horse(P):
    P.ell(252, 252, 82, 100)
    P.poly([(196, 168), (168, 96), (232, 158)], fill=FILL, ow=OL2)  # 耳
    P.arc(196, 190, 44, 90, 270, w=OL2)         # 鬃毛
    P.arc(180, 250, 40, 90, 270, w=OL2)
    P.face(258, 252, 66)
    P.dot(218, 300, 9, DARK)                    # 鼻孔


@icon("chicken", "animals")
def i_chicken(P):
    P.ell(230, 292, 92, 86)
    P.ell(292, 200, 48, 48)
    # 鸡冠
    P.ell(272, 152, 18, 20, fill=MID, ow=OL2)
    P.ell(296, 144, 18, 22, fill=MID, ow=OL2)
    P.ell(318, 156, 16, 18, fill=MID, ow=OL2)
    P.poly([(340, 196), (392, 210), (340, 224)], fill=DARK)  # 嘴
    P.face(296, 204, 40)
    P.ell(206, 296, 44, 32, fill=MID, ow=OL2)   # 翅膀
    P.line([(206, 378), (206, 420)], w=OL2)
    P.line([(262, 378), (262, 420)], w=OL2)


@icon("duck", "animals")
def i_duck(P):
    P.ell(226, 296, 90, 84)
    P.ell(288, 202, 46, 46)
    P.rrect(310, 196, 386, 222, fill=MID, r=10, ow=OL2)  # 扁嘴
    P.face(292, 202, 40)
    P.ell(200, 300, 42, 30, fill=MID, ow=OL2)
    wave_line(P, 396, 120, 360, 10, OL2)


@icon("rabbit", "animals")
def i_rabbit(P):
    P.ell(198, 148, 24, 74)
    P.ell(282, 148, 24, 74)
    P.ell(198, 152, 10, 50, fill=PAPER, ow=OL2)
    P.ell(282, 152, 10, 50, fill=PAPER, ow=OL2)
    P.ell(240, 272, 92, 92)
    P.face(240, 276, 80)
    P.dot(240, 300, 9, DARK)
    P.ell(186, 306, 18, 14, fill=PAPER, ow=OL2)  # 腮红
    P.ell(294, 306, 18, 14, fill=PAPER, ow=OL2)


@icon("bear", "animals")
def i_bear(P):
    P.ell(162, 176, 36, 36, fill=MID)
    P.ell(318, 176, 36, 36, fill=MID)
    P.ell(162, 176, 16, 16, fill=PAPER, ow=OL2)
    P.ell(318, 176, 16, 16, fill=PAPER, ow=OL2)
    P.ell(240, 262, 100, 100)
    P.face(240, 262, 88)
    P.ell(240, 306, 44, 32, fill=PAPER, ow=OL2)  # 口鼻
    P.dot(240, 300, 10, DARK)


@icon("elephant", "animals")
def i_elephant(P):
    P.ell(138, 240, 54, 70)
    P.ell(342, 240, 54, 70)
    P.ell(240, 250, 94, 94)
    P.face(240, 240, 80)
    P.line([(240, 330), (222, 396), (262, 428)], w=20)   # 鼻子
    P.line([(240, 330), (222, 396), (262, 428)], w=12, fill=FILL)
    P.poly([(196, 330), (172, 368), (206, 344)], fill=PAPER, ow=OL2)  # 象牙


@icon("tiger", "animals")
def i_tiger(P):
    P.poly([(170, 172), (140, 86), (220, 150)], fill=FILL)
    P.poly([(310, 172), (340, 86), (260, 150)], fill=FILL)
    P.ell(240, 260, 102, 102)
    # 额条纹
    P.line([(196, 196), (240, 214), (284, 196)], w=12)
    P.line([(186, 232), (240, 248), (294, 232)], w=12)
    P.line([(160, 280), (196, 268)], w=10)
    P.line([(320, 280), (284, 268)], w=10)
    P.face(240, 268, 90)
    P.dot(240, 300, 10, DARK)


@icon("lion", "animals")
def i_lion(P):
    for k in range(10):
        a = math.radians(k * 36 - 90)
        P.ell(240 + 108 * math.cos(a), 252 + 108 * math.sin(a), 42, 42, fill=MID)
    P.ell(240, 252, 82, 82)
    P.face(240, 256, 70)
    P.dot(240, 288, 9, DARK)


@icon("monkey", "animals")
def i_monkey(P):
    P.ell(146, 252, 34, 46, fill=MID)
    P.ell(334, 252, 34, 46, fill=MID)
    P.ell(240, 256, 96, 96)
    P.ell(240, 292, 52, 40, fill=PAPER, ow=OL2)   # 浅色口鼻
    P.face(240, 240, 84)
    P.dot(240, 288, 9, DARK)
    P.arc(240, 150, 22, 180, 360, w=OL2)          # 头顶小卷毛


@icon("snake", "animals")
def i_snake(P):
    pts = [(348, 356), (248, 322), (158, 272), (248, 196), (348, 152)]
    P.line(pts, w=30)
    P.line(pts, w=20, fill=FILL)
    P.ell(356, 146, 42, 36)
    P.face(352, 146, 30)
    P.line([(398, 150), (430, 150)], w=8, fill=DARK)   # 信子
    P.line([(430, 150), (444, 136)], w=6, fill=DARK)
    P.line([(430, 150), (444, 164)], w=6, fill=DARK)


@icon("frog", "animals")
def i_frog(P):
    P.ell(240, 300, 100, 78)
    P.ell(188, 216, 36, 36)
    P.ell(292, 216, 36, 36)
    P.dot(188, 216, 13)
    P.dot(292, 216, 13)
    P.arc(240, 300, 56, 15, 165, w=OL)           #  wide 嘴
    P.ell(150, 344, 26, 18, fill=MID, ow=OL2)    # 腿
    P.ell(330, 344, 26, 18, fill=MID, ow=OL2)


@icon("butterfly", "animals")
def i_butterfly(P):
    P.ell(158, 196, 56, 62)
    P.ell(322, 196, 56, 62, fill=MID)
    P.ell(164, 300, 50, 54, fill=MID)
    P.ell(316, 300, 50, 54)
    P.rrect(226, 176, 254, 330, fill=MID, r=14, ow=OL2)
    P.arc(232, 156, 18, 180, 360, w=OL2)
    P.arc(248, 156, 18, 180, 360, w=OL2)
    P.dot(240, 200, 8)
    P.dot(240, 232, 8)
    P.arc(240, 250, 12, 15, 165, w=OL2)


@icon("pig", "animals")
def i_pig(P):
    P.poly([(176, 190), (146, 122), (222, 182)], fill=FILL)
    P.poly([(304, 190), (334, 122), (258, 182)], fill=FILL)
    P.ell(240, 270, 100, 96)
    P.face(240, 258, 86)
    P.ell(240, 302, 44, 34, fill=PAPER, ow=OL2)  # 鼻子
    P.dot(226, 302, 8, DARK)
    P.dot(254, 302, 8, DARK)

# =====================================================================
# 家人人物（family people）—— 基础小人 + 特征配件
# =====================================================================

def person(P, cx, head_y, hr, torso_w, torso_h, fill=FILL, mood="happy"):
    """基础小人：头 + 身体，返回头部圆心 y。"""
    ty = head_y + hr * 0.75
    P.rrect(cx - torso_w, ty, cx + torso_w, ty + torso_h, fill=fill, r=int(torso_w * 0.5))
    P.ell(cx, head_y, hr, hr)
    P.face(cx, head_y + hr * 0.1, hr * 0.85, mood=mood)


def glasses(P, cx, cy, r):
    P.ell(cx - r * 0.6, cy, r * 0.42, r * 0.34, fill=PAPER, ow=OL2)
    P.ell(cx + r * 0.6, cy, r * 0.42, r * 0.34, fill=PAPER, ow=OL2)
    P.line([(cx - r * 0.18, cy - r * 0.1), (cx + r * 0.18, cy - r * 0.1)], w=OL2)


@icon("dad", "family")
def i_dad(P):
    person(P, 240, 170, 62, 78, 150)
    glasses(P, 240, 176, 62)
    P.rrect(196, 330, 284, 408, fill=MID, r=14)   # 裤子/鞋


@icon("mom", "family")
def i_mom(P):
    P.ell(240, 118, 34, 30, fill=DARK)            # 发髻
    person(P, 240, 176, 60, 70, 140)
    P.poly([(170, 316), (310, 316), (290, 408), (190, 408)], fill=MID)  # 裙摆


@icon("grandpa", "family")
def i_grandpa(P):
    person(P, 240, 170, 62, 78, 150)
    glasses(P, 240, 176, 62)
    P.arc(240, 218, 40, 0, 180, w=16, fill=DARK)  # 胡子
    P.rrect(196, 330, 284, 408, fill=MID, r=14)


@icon("grandma", "family")
def i_grandma(P):
    P.ell(240, 118, 34, 30, fill=DARK)
    person(P, 240, 176, 60, 70, 140)
    glasses(P, 240, 182, 60)
    P.arc(240, 226, 34, 10, 170, w=12, fill=DARK)
    P.poly([(176, 316), (304, 316), (286, 408), (194, 408)], fill=MID)


@icon("brother", "family")
def i_brother(P):
    person(P, 240, 176, 56, 66, 130)
    P.rrect(184, 128, 296, 160, fill=MID, r=10)   # 帽子
    P.rrect(196, 100, 284, 134, fill=MID, r=12)
    P.rrect(198, 320, 282, 400, fill=MID, r=12)


@icon("sister", "family")
def i_sister(P):
    P.ell(158, 190, 22, 30, fill=DARK)            # 双马尾
    P.ell(322, 190, 22, 30, fill=DARK)
    person(P, 240, 176, 56, 66, 130)
    P.poly([(180, 320), (300, 320), (284, 400), (196, 400)], fill=MID)


@icon("boy", "family")
def i_boy(P):
    person(P, 240, 186, 48, 54, 110)
    P.rrect(196, 146, 284, 172, fill=MID, r=8)
    P.rrect(206, 122, 274, 152, fill=MID, r=10)
    P.rrect(206, 310, 274, 392, fill=MID, r=10)


@icon("girl", "family")
def i_girl(P):
    P.ell(166, 200, 18, 26, fill=DARK)
    P.ell(314, 200, 18, 26, fill=DARK)
    person(P, 240, 186, 48, 54, 110)
    P.poly([(192, 310), (288, 310), (274, 392), (206, 392)], fill=MID)


@icon("baby", "family")
def i_baby(P):
    P.arc(240, 190, 62, 180, 360, w=14)           # 帽子弧线
    P.dot(240, 128, 12, DARK)                     # 帽顶小球
    P.ell(240, 220, 54, 54)
    P.face(240, 224, 44)
    P.rrect(212, 272, 268, 340, fill=FILL, r=18)
    P.ell(300, 250, 16, 16, fill=MID, ow=OL2)     # 奶嘴


@icon("friend", "family")
def i_friend(P):
    person(P, 176, 190, 46, 46, 110)
    person(P, 304, 210, 40, 44, 96)
    P.line([(222, 260), (262, 260)], w=OL2)       # 拉着手


# =====================================================================
# 家人物品（family objects）
# =====================================================================

@icon("house", "family")
def i_house(P):
    P.poly([(110, 226), (240, 112), (370, 226)], fill=MID)
    P.rrect(146, 226, 334, 392, fill=FILL, r=8)
    P.rrect(216, 300, 264, 392, fill=MID, r=6)    # 门
    P.dot(240, 340, 8, PAPER)
    P.rrect(276, 250, 316, 290, fill=PAPER, r=6, ow=OL2)  # 窗


@icon("door", "family")
def i_door(P):
    P.rrect(172, 130, 308, 390, fill=FILL, r=8)
    P.rrect(196, 158, 284, 366, fill=PAPER, r=6, ow=OL2)
    P.dot(262, 262, 11, DARK)


@icon("window", "family")
def i_window(P):
    P.rrect(150, 150, 330, 350, fill=FILL, r=8)
    P.line([(240, 150), (240, 350)], w=OL)
    P.line([(150, 250), (330, 250)], w=OL)
    P.arc(200, 210, 20, 0, 360, w=OL2)            # 窗花小圆
    P.arc(280, 300, 20, 0, 360, w=OL2)


@icon("bed", "family")
def i_bed(P):
    P.rrect(130, 280, 350, 368, fill=FILL, r=12)  # 床垫
    P.ell(176, 268, 40, 24, fill=PAPER, ow=OL2)   # 枕头
    P.arc(268, 288, 52, 180, 360, w=OL)           # 被子隆起
    P.line([(130, 368), (130, 404)], w=OL2)
    P.line([(350, 368), (350, 404)], w=OL2)
    P.rrect(120, 190, 146, 368, fill=MID, r=8)    # 床头板


@icon("book", "family")
def draw_book(P):
    P.poly([(130, 210), (238, 186), (238, 372), (130, 396)], fill=FILL)
    P.poly([(242, 186), (350, 210), (350, 396), (242, 372)], fill=PAPER)
    P.line([(240, 186), (240, 372)], w=OL)
    P.line([(160, 250), (216, 240)], w=OL2)
    P.line([(160, 290), (216, 280)], w=OL2)
    P.line([(266, 240), (322, 250)], w=OL2)
    P.line([(266, 280), (322, 290)], w=OL2)


@icon("pen", "family")
def i_pen(P):
    P.line([(150, 340), (330, 150)], w=30)
    P.line([(150, 340), (330, 150)], w=20, fill=FILL)
    P.poly([(330, 150), (368, 118), (344, 176)], fill=DARK, ow=OL2)  # 笔尖
    P.line([(176, 322), (214, 288)], w=8, fill=MID)                  # 笔帽环


@icon("shirt", "family")
def i_shirt(P):
    P.poly([(196, 140), (140, 216), (184, 244), (184, 388),
            (296, 388), (296, 244), (340, 216), (284, 140),
            (240, 168)], fill=FILL)
    P.arc(240, 140, 34, 0, 180, w=OL2)            # 领口


@icon("shoe", "family")
def i_shoe(P):
    P.poly([(150, 300), (150, 240), (238, 236), (300, 272), (352, 296), (352, 340)],
           fill=FILL)
    P.rrect(140, 336, 362, 368, fill=MID, r=10)   # 鞋底
    P.dot(210, 268, 9, DARK)
    P.dot(250, 280, 9, DARK)


@icon("hat", "family")
def i_hat(P):
    P.ell(240, 246, 78, 78)
    P.rrect(132, 288, 348, 330, fill=MID, r=16)   # 帽檐遮住下半
    P.dot(240, 176, 10, DARK)


@icon("bowl", "family")
def i_bowl(P):
    P.line([(150, 262), (330, 262)], w=OL)        # 碗口
    P.arc(240, 262, 90, 0, 180, w=OL)             # 碗底
    P.ell(200, 244, 26, 20, fill=PAPER, ow=OL2)   # 米饭堆
    P.ell(248, 234, 28, 22, fill=PAPER, ow=OL2)
    P.ell(292, 246, 24, 18, fill=PAPER, ow=OL2)
    P.line([(300, 140), (352, 240)], w=OL2)       # 筷子
    P.line([(316, 132), (368, 234)], w=OL2)


@icon("vegetable", "family")
def i_vegetable(P):
    P.ell(196, 236, 34, 62)
    P.ell(284, 236, 34, 62)
    P.ell(240, 180, 34, 58, fill=MID)
    P.line([(240, 260), (240, 350)], w=OL2)       # 茎
    P.rrect(204, 340, 276, 396, fill=MID, r=12)   # 菜筐底


@icon("cup", "family")
def i_cup(P):
    P.rrect(172, 196, 292, 356, fill=FILL, r=14)
    P.arc(296, 276, 42, 300, 420, w=OL)           # 把手
    P.arc(212, 160, 18, 200, 340, w=OL2)          # 热气
    P.arc(256, 150, 18, 200, 340, w=OL2)
    P.face(232, 276, 48)


# =====================================================================
# 城市与交通（city & traffic）
# =====================================================================

def wheels(P, xs, y, r):
    for x in xs:
        P.ell(x, y, r, r, fill=MID)
        P.dot(x, y, r * 0.42, PAPER)


@icon("car", "city")
def i_car(P):
    P.rrect(132, 256, 348, 340, fill=FILL, r=26)
    P.rrect(176, 196, 304, 268, fill=FILL, r=20)
    P.rrect(192, 212, 240, 258, fill=PAPER, r=8, ow=OL2)
    P.rrect(252, 212, 292, 258, fill=PAPER, r=8, ow=OL2)
    wheels(P, [192, 308], 340, 32)
    P.dot(336, 288, 10, DARK)                     # 车灯


@icon("bus", "city")
def i_bus(P):
    P.rrect(140, 172, 340, 344, fill=FILL, r=18)
    for x in (168, 228, 288):
        P.rrect(x, 196, x + 44, 244, fill=PAPER, r=6, ow=OL2)
    P.rrect(140, 268, 340, 288, fill=MID, r=4, ow=OL2)
    wheels(P, [196, 300], 344, 30)
    P.dot(326, 250, 9, DARK)


@icon("bike", "city")
def i_bike(P):
    P.ell(166, 320, 54, 54, ow=OL)
    P.ell(314, 320, 54, 54, ow=OL)
    P.dot(166, 320, 20, PAPER)
    P.dot(314, 320, 20, PAPER)
    P.line([(166, 320), (240, 240), (314, 320)], w=10)
    P.line([(240, 240), (240, 320)], w=10)
    P.line([(240, 240), (216, 196)], w=10)        # 车座
    P.line([(216, 196), (180, 196)], w=10)
    P.line([(314, 320), (330, 210)], w=10)        # 车把柱
    P.line([(306, 210), (352, 210)], w=10)
    P.dot(240, 240, 10, DARK)


@icon("train", "city")
def i_train(P):
    P.rrect(128, 240, 352, 344, fill=FILL, r=14)
    P.rrect(262, 176, 352, 252, fill=FILL, r=12)
    P.rrect(278, 196, 334, 240, fill=PAPER, r=6, ow=OL2)
    P.rrect(150, 176, 182, 244, fill=MID, r=8)    # 烟囱
    P.ell(166, 130, 18, 16, fill=MID, ow=OL2)     # 烟雾
    P.ell(166, 92, 14, 12, fill=PAPER, ow=OL2)
    P.dot(180, 268, 10, DARK)
    wheels(P, [180, 300], 344, 28)


@icon("plane", "city")
def i_plane(P):
    P.ell(240, 262, 122, 44)
    P.poly([(216, 258), (120, 168), (232, 246)], fill=MID)   # 上翼
    P.poly([(216, 268), (140, 352), (238, 280)], fill=MID, ow=OL2)  # 下翼
    P.poly([(330, 246), (300, 180), (352, 240)], fill=MID, ow=OL2)  # 尾翼
    for x in (200, 240, 280):
        P.dot(x, 250, 9, DARK)
    P.face(330, 262, 30)


@icon("boat", "city")
def i_boat(P):
    P.poly([(130, 300), (350, 300), (322, 364), (158, 364)], fill=FILL)
    P.line([(240, 130), (240, 300)], w=OL2)       # 桅杆
    P.poly([(248, 140), (330, 268), (248, 268)], fill=PAPER)  # 帆
    wave_line(P, 396, 110, 370, 10, OL2)


@icon("ship", "city")
def i_ship(P):
    P.poly([(110, 296), (370, 296), (340, 368), (140, 368)], fill=FILL)
    P.rrect(240, 220, 320, 296, fill=PAPER, r=8, ow=OL2)   # 船舱
    P.rrect(150, 240, 190, 296, fill=MID, r=6, ow=OL2)     # 烟囱
    P.ell(170, 208, 14, 12, fill=MID, ow=OL2)
    wave_line(P, 398, 100, 380, 10, OL2)


@icon("subway", "city")
def i_subway(P):
    P.arc(240, 360, 150, 180, 360, w=14)          # 隧道拱
    P.rrect(180, 176, 300, 344, fill=FILL, r=26)
    P.rrect(200, 200, 280, 260, fill=PAPER, r=10, ow=OL2)
    P.dot(240, 300, 12, DARK)
    wheels(P, [212, 268], 344, 22)
    P.line([(120, 368), (360, 368)], w=OL2)       # 轨道


@icon("taxi", "city")
def i_taxi(P):
    P.rrect(216, 156, 284, 196, fill=MID, r=10)   # 顶灯
    P.dot(240, 176, 9, PAPER)
    i_car(P)


@icon("rocket", "city")
def i_rocket(P):
    P.poly([(240, 76), (196, 176), (284, 176)], fill=FILL)
    P.rrect(198, 176, 282, 330, fill=FILL, r=10)
    P.ell(240, 226, 26, 26, fill=PAPER, ow=OL2)   # 舷窗
    P.poly([(198, 280), (150, 352), (198, 330)], fill=MID, ow=OL2)
    P.poly([(282, 280), (330, 352), (282, 330)], fill=MID, ow=OL2)
    P.poly([(220, 330), (240, 420), (260, 330)], fill=DARK, ow=OL2)  # 尾焰


@icon("truck", "city")
def i_truck(P):
    P.rrect(236, 168, 356, 344, fill=FILL, r=10)  # 货箱
    P.rrect(124, 224, 236, 344, fill=FILL, r=12)  # 驾驶室
    P.rrect(140, 244, 216, 292, fill=PAPER, r=6, ow=OL2)
    wheels(P, [168, 296], 344, 28)


@icon("scooter", "city")
def i_scooter(P):
    P.rrect(150, 316, 330, 344, fill=MID, r=10)   # 踏板
    wheels(P, [166, 314], 344, 26)
    P.line([(314, 316), (314, 190)], w=12)        # 立杆
    P.line([(290, 190), (338, 190)], w=12)        # 把手
    P.line([(150, 316), (150, 260)], w=10)


@icon("bridge", "city")
def i_bridge(P):
    P.arc(240, 340, 120, 180, 360, w=16)
    P.line([(100, 300), (380, 300)], w=12)
    P.line([(120, 300), (120, 340)], w=OL2)
    P.line([(360, 300), (360, 340)], w=OL2)
    wave_line(P, 384, 110, 370, 8, OL2)


@icon("road", "city")
def i_road(P):
    P.rrect(110, 210, 370, 350, fill=MID, r=8)
    for x in (150, 230, 310):
        P.rrect(x, 272, x + 40, 288, fill=PAPER, r=4, ow=OL2)


@icon("street", "city")
def i_street(P):
    i_road(P)
    P.line([(240, 120), (240, 210)], w=12)        # 路牌杆
    P.rrect(150, 96, 240, 130, fill=FILL, r=8, ow=OL2)
    P.rrect(240, 96, 330, 130, fill=FILL, r=8, ow=OL2)


@icon("streetlamp", "city")
def i_streetlamp(P):
    P.rrect(228, 176, 252, 388, fill=MID, r=8)
    P.ell(240, 140, 46, 38, fill=FILL)
    P.arc(240, 140, 60, 20, 160, w=OL2)           # 光晕
    P.arc(240, 140, 78, 30, 150, w=OL2)
    P.rrect(206, 388, 274, 412, fill=MID, r=8)


@icon("station", "city")
def i_station(P):
    P.line([(240, 200), (240, 392)], w=12)
    P.rrect(160, 120, 320, 204, fill=FILL, r=10)
    for x in (184, 224, 264):
        P.dot(x, 162, 10, DARK)
    P.rrect(200, 392, 280, 416, fill=MID, r=8)


@icon("medical", "city")
def i_medical(P):
    P.rrect(146, 146, 334, 334, fill=FILL, r=40)
    P.rrect(226, 176, 254, 304, fill=DARK, r=6, ow=OL2)
    P.rrect(176, 226, 304, 254, fill=DARK, r=6, ow=OL2)


@icon("hospital", "city")
def i_hospital(P):
    P.rrect(140, 200, 340, 392, fill=FILL, r=10)
    P.rrect(222, 224, 258, 300, fill=DARK, r=6, ow=OL2)   # 十字
    P.rrect(184, 248, 296, 284, fill=DARK, r=6, ow=OL2)
    P.rrect(228, 320, 272, 392, fill=MID, r=6)            # 门


@icon("school", "city")
def i_school(P):
    P.rrect(140, 210, 340, 392, fill=FILL, r=10)
    P.line([(240, 120), (240, 210)], w=12)
    P.poly([(244, 124), (320, 148), (244, 172)], fill=MID, ow=OL2)  # 旗
    for x in (164, 224, 284):
        P.rrect(x, 234, x + 40, 274, fill=PAPER, r=6, ow=OL2)
    P.rrect(226, 316, 274, 392, fill=MID, r=6)


@icon("teacher", "city")
def i_teacher(P):
    P.rrect(260, 160, 420, 320, fill=MID, r=8)     # 黑板
    P.line([(284, 200), (396, 200)], w=OL2, fill=PAPER)
    P.line([(284, 244), (368, 244)], w=OL2, fill=PAPER)
    person(P, 170, 210, 48, 52, 120)
    P.line([(210, 250), (262, 240)], w=OL2)        # 教鞭


@icon("shop", "city")
def i_shop(P):
    P.rrect(140, 220, 340, 392, fill=FILL, r=10)
    P.arc(190, 220, 46, 0, 180, w=12)             # 遮阳篷波浪
    P.arc(240, 220, 46, 0, 180, w=12)
    P.arc(290, 220, 46, 0, 180, w=12)
    P.rrect(164, 244, 230, 296, fill=PAPER, r=8, ow=OL2)
    P.rrect(260, 244, 320, 392, fill=MID, r=6)    # 门


@icon("park", "city")
def i_park(P):
    P.rrect(226, 260, 254, 380, fill=MID, r=8)
    P.ell(240, 210, 74, 66)
    P.ell(160, 330, 40, 34, fill=MID, ow=OL2)     # 灌木
    P.ell(320, 330, 40, 34, fill=MID, ow=OL2)
    P.line([(110, 380), (370, 380)], w=OL)


@icon("tower", "city")
def i_tower(P):
    P.poly([(240, 80), (212, 150), (268, 150)], fill=MID, ow=OL2)  # 尖顶
    P.rrect(206, 150, 274, 230, fill=FILL, r=6)
    P.rrect(186, 230, 294, 310, fill=FILL, r=6)
    P.rrect(166, 310, 314, 392, fill=FILL, r=6)
    P.dot(240, 190, 9, DARK)


@icon("city", "city")
def i_city(P):
    P.rrect(120, 240, 180, 392, fill=FILL, r=6)
    P.rrect(180, 170, 244, 392, fill=MID, r=6)
    P.rrect(244, 220, 308, 392, fill=FILL, r=6)
    P.rrect(308, 140, 372, 392, fill=MID, r=6)
    for x, y in ((136, 270), (136, 320), (196, 200), (196, 260), (196, 320),
                 (260, 250), (260, 310), (324, 170), (324, 230), (324, 300)):
        P.dot(x, y, 8, PAPER)
    P.line([(100, 392), (392, 392)], w=OL)


@icon("bandage", "city")
def i_bandage(P):
    P.rrect(130, 210, 350, 300, fill=FILL, r=42)
    for x, y in ((212, 255), (268, 255), (240, 227), (240, 283)):
        P.dot(x, y, 14, DARK)


@icon("birthday_cake", "city")
def i_birthday_cake(P):
    P.rrect(150, 280, 330, 380, fill=FILL, r=14)
    P.rrect(174, 232, 306, 292, fill=MID, r=12)
    P.arc(240, 232, 60, 0, 180, w=OL2, fill=PAPER)  # 奶油
    P.rrect(228, 150, 252, 232, fill=MID, r=8)      # 蜡烛
    P.ell(240, 132, 14, 18, fill=DARK, ow=OL2)      # 火苗
    P.dot(150, 180, 9, DARK)
    P.dot(330, 160, 9, DARK)
    P.dot(240, 100, 8, DARK)


# =====================================================================
# 食物与水果（food & fruits）
# =====================================================================

@icon("apple", "food")
def i_apple(P):
    P.ell(240, 268, 96, 96)
    P.line([(240, 172), (248, 122)], w=12)
    P.ell(284, 132, 28, 16, fill=MID, ow=OL2)
    P.face(240, 268, 72)


@icon("banana", "food")
def i_banana(P):
    pts = []
    for i in range(25):
        t = i / 24.0
        x = (1 - t) ** 2 * 150 + 2 * (1 - t) * t * 252 + t ** 2 * 352
        y = (1 - t) ** 2 * 300 + 2 * (1 - t) * t * 372 + t ** 2 * 196
        pts.append((x, y))
    P.line(pts, w=42)
    P.line(pts, w=28, fill=FILL)
    P.dot(150, 300, 13, DARK)
    P.dot(352, 196, 13, DARK)


@icon("orange", "food")
def i_orange(P):
    P.ell(240, 264, 100, 100)
    P.line([(240, 164), (250, 120)], w=10)
    P.ell(288, 128, 26, 15, fill=MID, ow=OL2)
    P.face(240, 264, 74)


@icon("pear", "food")
def i_pear(P):
    P.ell(240, 176, 44, 50)
    P.ell(240, 288, 76, 82)
    P.line([(240, 126), (246, 90)], w=10)
    P.ell(280, 96, 22, 13, fill=MID, ow=OL2)
    P.face(240, 288, 56)


@icon("grape", "food")
def i_grape(P):
    pts = [(196, 220), (284, 220), (160, 280), (240, 260), (320, 280),
           (200, 330), (280, 330), (240, 380)]
    for x, y in pts:
        P.ell(x, y, 34, 34, fill=MID, ow=OL2)
    P.line([(240, 186), (250, 130)], w=10)
    P.ell(286, 138, 22, 13, fill=FILL, ow=OL2)


@icon("peach", "food")
def i_peach(P):
    P.ell(240, 268, 94, 94)
    P.arc(240, 268, 60, 250, 290, w=OL2)          # 缝线
    P.line([(240, 174), (250, 126)], w=10)
    P.ell(286, 134, 24, 14, fill=MID, ow=OL2)
    P.face(240, 268, 70)


@icon("lemon", "food")
def i_lemon(P):
    P.ell(240, 264, 104, 78)
    P.line([(240, 186), (250, 138)], w=10)
    P.ell(284, 146, 22, 13, fill=MID, ow=OL2)
    P.face(240, 264, 58)


@icon("melon", "food")
def i_melon(P):
    P.ell(240, 264, 104, 80)
    P.arc(240, 264, 66, 200, 340, w=OL2)
    P.arc(240, 264, 66, 20, 160, w=OL2)
    P.line([(240, 184), (248, 136)], w=10)


@icon("bread", "food")
def i_bread(P):
    P.rrect(140, 210, 340, 344, fill=FILL, r=44)
    P.arc(200, 224, 26, 200, 340, w=OL2)
    P.arc(248, 216, 26, 200, 340, w=OL2)
    P.arc(296, 224, 26, 200, 340, w=OL2)


@icon("milk", "food")
def i_milk(P):
    P.rrect(180, 196, 300, 368, fill=FILL, r=14)
    P.rrect(206, 150, 274, 200, fill=FILL, r=8)
    P.rrect(200, 122, 280, 156, fill=MID, r=10)
    P.line([(196, 260), (284, 260)], w=OL2)       # 奶位线
    wave_line(P, 300, 196, 284, 8, OL2)


@icon("egg", "food")
def i_egg(P):
    P.ell(240, 268, 74, 96)
    P.line([(200, 250), (232, 268), (206, 288)], w=OL2)  # 裂纹
    P.face(240, 240, 46)


@icon("water_glass", "food")
def i_water_glass(P):
    P.poly([(170, 180), (310, 180), (288, 368), (192, 368)], fill=PAPER)
    P.line([(186, 260), (294, 260)], w=OL2)       # 水位
    P.dot(226, 300, 10, MID)
    P.dot(262, 320, 9, MID)


@icon("juice", "food")
def i_juice(P):
    P.poly([(170, 180), (310, 180), (288, 368), (192, 368)], fill=PAPER)
    P.line([(186, 240), (294, 240)], w=OL2)
    P.chord(240, 300, 60, 0, 180, fill=MID)
    P.line([(280, 140), (240, 240)], w=12)        # 吸管
    P.dot(280, 140, 10, DARK)


@icon("cake", "food")
def i_cake(P):
    P.rrect(150, 280, 330, 380, fill=FILL, r=14)
    P.rrect(174, 232, 306, 292, fill=FILL, r=12)
    wave_line(P, 238, 178, 302, 9, OL2)           # 奶油波浪
    P.rrect(228, 150, 252, 232, fill=MID, r=8)    # 蜡烛
    P.ell(240, 132, 14, 18, fill=DARK, ow=OL2)    # 火苗
    P.dot(160, 180, 9, DARK)
    P.dot(320, 160, 9, DARK)


@icon("noodles", "food")
def i_noodles(P):
    P.line([(150, 262), (330, 262)], w=OL)
    P.arc(240, 262, 90, 0, 180, w=OL)
    wave_line(P, 220, 160, 320, 12, OL2)
    wave_line(P, 190, 170, 310, 12, OL2)
    P.line([(300, 120), (344, 230)], w=OL2)
    P.line([(316, 112), (360, 224)], w=OL2)


@icon("candy", "food")
def i_candy(P):
    P.ell(240, 260, 62, 62)
    P.poly([(178, 260), (120, 210), (120, 310)], fill=MID, ow=OL2)
    P.poly([(302, 260), (360, 210), (360, 310)], fill=MID, ow=OL2)
    P.arc(240, 260, 34, 200, 340, w=OL2)
    P.face(240, 260, 44)


@icon("cookie", "food")
def i_cookie(P):
    P.ell(240, 260, 96, 96)
    for x, y in ((210, 226), (270, 240), (230, 300), (284, 296), (240, 250)):
        P.dot(x, y, 12, DARK)
    P.arc(240, 260, 66, 200, 340, w=OL2)


@icon("tea", "food")
def i_tea(P):
    P.rrect(172, 200, 292, 356, fill=FILL, r=14)
    P.arc(296, 278, 42, 300, 420, w=OL)
    P.arc(212, 164, 18, 200, 340, w=OL2)
    P.arc(256, 154, 18, 200, 340, w=OL2)
    P.line([(150, 368), (330, 368)], w=OL2)       # 茶托


@icon("cheese", "food")
def i_cheese(P):
    P.poly([(140, 344), (340, 200), (340, 344)], fill=FILL)
    P.line([(140, 208), (340, 208)], w=OL2)       # 外皮线近似
    P.dot(220, 280, 13, PAPER)
    P.dot(272, 250, 11, PAPER)
    P.dot(300, 300, 12, PAPER)


@icon("soup", "food")
def i_soup(P):
    P.line([(150, 262), (330, 262)], w=OL)
    P.arc(240, 262, 90, 0, 180, w=OL)
    wave_line(P, 220, 170, 310, 10, OL2)
    P.line([(300, 150), (330, 240)], w=12)        # 勺柄
    P.ell(300, 140, 20, 26, fill=MID, ow=OL2)     # 勺头


@icon("honey", "food")
def i_honey(P):
    P.rrect(170, 240, 310, 368, fill=MID, r=20)
    P.ell(240, 230, 76, 22, fill=FILL)
    P.rrect(222, 196, 258, 232, fill=FILL, r=8)
    drop(P, 240, 400, 22, MID)
    P.arc(240, 300, 40, 200, 340, w=OL2, fill=PAPER)


# =====================================================================
# 动作与天气（actions & weather）
# =====================================================================

@icon("lightning", "actions")
def i_lightning(P):
    P.poly([(268, 80), (160, 272), (236, 272), (168, 420),
            (330, 190), (252, 190), (330, 80)], fill=DARK)


@icon("hot", "actions")
def i_hot(P):
    P.rrect(226, 140, 254, 360, fill=PAPER, r=12)
    P.ell(240, 368, 30, 30, fill=DARK, ow=OL2)
    P.rrect(232, 220, 248, 360, fill=DARK, r=4, ow=0)
    for k in range(4):
        a = math.radians(-150 + k * 40)
        P.line([(140 + 40 * math.cos(a), 140 + 40 * math.sin(a)),
                (140 + 62 * math.cos(a), 140 + 62 * math.sin(a))], w=OL2)
    P.ell(140, 140, 30, 30)


@icon("cold", "actions")
def i_cold(P):
    P.rrect(226, 140, 254, 360, fill=PAPER, r=12)
    P.ell(240, 368, 30, 30, fill=MID, ow=OL2)
    P.rrect(232, 280, 248, 360, fill=MID, r=4, ow=0)
    # 小雪花
    for k in range(3):
        a = math.radians(k * 60)
        P.line([(340 - 30 * math.cos(a), 150 - 30 * math.sin(a)),
                (340 + 30 * math.cos(a), 150 + 30 * math.sin(a))], w=OL2)


@icon("warm", "actions")
def i_warm(P):
    P.rrect(226, 140, 254, 360, fill=PAPER, r=12)
    P.ell(240, 368, 30, 30, fill=MID, ow=OL2)
    P.rrect(232, 250, 248, 360, fill=MID, r=4, ow=0)
    P.poly(heart_pts(340, 150, 30), fill=DARK, ow=OL2)


@icon("cool", "actions")
def i_cool(P):
    P.rrect(226, 140, 254, 360, fill=PAPER, r=12)
    P.ell(240, 368, 30, 30, fill=MID, ow=OL2)
    P.rrect(232, 290, 248, 360, fill=MID, r=4, ow=0)
    P.rrect(310, 120, 370, 180, fill=FILL, r=12, ow=OL2)  # 小冰块


@icon("ice", "actions")
def i_ice(P):
    P.rrect(150, 170, 330, 350, fill=FILL, r=16)
    P.arc(200, 220, 24, 200, 340, w=OL2)
    P.face(240, 262, 56)


@icon("smile", "actions")
def i_smile(P):
    P.ell(240, 240, 110, 110)
    P.face(240, 240, 100)


@icon("music", "actions")
def i_music(P):
    P.ellf(196, 320, 36, 32)
    P.line([(232, 320), (232, 150)], w=14)
    P.poly([(232, 150), (310, 172), (232, 196)], fill=INK, ow=OL2)
    P.ellf(300, 300, 30, 26)
    P.line([(330, 300), (330, 180)], w=12)
    P.line([(232, 150), (330, 180)], w=12)


@icon("swim", "actions")
def i_swim(P):
    P.ell(170, 210, 28, 28)
    P.face(170, 214, 22)
    P.line([(198, 224), (320, 250)], w=14)        # 身体
    P.line([(200, 220), (140, 160)], w=12)        # 划水手臂
    P.line([(320, 250), (360, 200)], w=12)
    wave_line(P, 320, 100, 380, 12, OL)
    wave_line(P, 360, 110, 370, 10, OL2)


@icon("walk", "actions")
def i_walk(P):
    P.ell(240, 150, 36, 36)
    P.face(240, 154, 30)
    P.line([(240, 186), (240, 300)], w=14)
    P.line([(240, 300), (190, 390)], w=12)
    P.line([(240, 300), (290, 380)], w=12)
    P.line([(240, 226), (170, 260)], w=12)
    P.line([(240, 226), (310, 246)], w=12)


@icon("run", "actions")
def i_run(P):
    P.ell(262, 140, 36, 36)
    P.face(262, 144, 30)
    P.line([(262, 176), (240, 290)], w=14)
    P.line([(240, 290), (170, 380)], w=12)
    P.line([(240, 290), (310, 370)], w=12)
    P.line([(250, 216), (160, 236)], w=12)
    P.line([(256, 216), (340, 200)], w=12)
    P.line([(100, 160), (150, 160)], w=OL2)       # 速度线
    P.line([(90, 220), (140, 220)], w=OL2)


@icon("jump_rope", "actions")
def i_jump_rope(P):
    P.ell(240, 120, 32, 32)
    P.face(240, 124, 26)
    P.line([(240, 152), (240, 250)], w=12)
    P.line([(240, 250), (200, 330)], w=10)
    P.line([(240, 250), (280, 330)], w=10)
    P.line([(240, 180), (160, 210)], w=10)
    P.line([(240, 180), (320, 210)], w=10)
    P.arc(240, 240, 130, 20, 160, w=OL2)          # 绳（下方弧）
    P.dot(160, 210, 9, DARK)
    P.dot(320, 210, 9, DARK)


@icon("palette", "actions")
def i_palette(P):
    P.ell(240, 260, 112, 92)
    P.dot(180, 240, 26, PAPER)                    # 拇指洞
    P.dot(220, 220, 14, DARK)
    P.dot(280, 210, 14, MID)
    P.dot(320, 250, 14, DARK)
    P.dot(250, 300, 14, MID)
    P.line([(330, 330), (390, 390)], w=12)        # 画笔
    P.poly([(390, 390), (410, 370), (376, 360)], fill=DARK, ow=OL2)


@icon("ball", "actions")
def i_ball(P):
    P.ell(240, 240, 100, 100)
    P.arc(240, 240, 66, 200, 340, w=OL2)
    P.arc(240, 240, 66, 20, 160, w=OL2)
    P.face(240, 240, 74)
    P.line([(160, 372), (320, 372)], w=OL2)       # 弹跳线


@icon("weather", "actions")
def i_weather(P):
    for k in range(6):
        a = math.radians(k * 60)
        P.line([(330 + 60 * math.cos(a), 150 + 60 * math.sin(a)),
                (330 + 86 * math.cos(a), 150 + 86 * math.sin(a))], w=OL2)
    P.ell(330, 150, 46, 46)
    cloud(P, 200, 280, 1.1)


@icon("check", "actions")
def i_check(P):
    P.line([(150, 250), (220, 330), (350, 160)], w=24)


@icon("cross", "actions")
def i_cross(P):
    P.line([(170, 170), (310, 330)], w=18)
    P.line([(310, 170), (170, 330)], w=18)


@icon("wave", "actions")
def i_wave(P):
    P.ell(240, 290, 52, 56, fill=FILL)
    for x, y, rx, ry in ((196, 210, 14, 30), (224, 192, 14, 34),
                         (256, 192, 14, 34), (284, 210, 14, 30)):
        P.ell(x, y, rx, ry, fill=FILL, ow=OL2)
    P.ell(170, 262, 16, 24, fill=FILL, ow=OL2)    # 拇指
    P.arc(120, 240, 30, 200, 340, w=OL2)          # 挥动弧线
    P.arc(100, 280, 34, 200, 340, w=OL2)


@icon("sad", "actions")
def i_sad(P):
    P.ell(240, 240, 100, 100)
    P.face(240, 240, 90, mood="sad")
    drop(P, 176, 300, 20, MID)


@icon("thank", "actions")
def i_thank(P):
    P.poly(heart_pts(240, 140, 34), fill=DARK, ow=OL2)
    P.ell(240, 300, 52, 56, fill=FILL)
    for x, y, rx, ry in ((200, 224, 14, 28), (228, 208, 14, 32),
                         (256, 208, 14, 32), (284, 224, 14, 28)):
        P.ell(x, y, rx, ry, fill=FILL, ow=OL2)
    P.ell(172, 272, 16, 22, fill=FILL, ow=OL2)


@icon("handshake", "actions")
def i_handshake(P):
    P.rrect(86, 236, 222, 304, fill=MID, r=16)    # 左袖
    P.rrect(258, 236, 394, 304, fill=MID, r=16)   # 右袖
    P.ell(240, 270, 58, 36, fill=FILL)
    P.arc(240, 270, 20, 200, 340, w=OL2)


@icon("dove", "actions")
def i_dove(P):
    P.ell(210, 260, 72, 56)
    P.ell(288, 216, 36, 36)
    P.poly([(324, 212), (360, 224), (324, 236)], fill=MID, ow=OL2)
    P.face(288, 218, 28)
    P.arc(190, 250, 36, 200, 340, w=OL2)          # 翅膀
    P.poly([(138, 258), (86, 230), (98, 296)], fill=MID, ow=OL2)
    P.line([(300, 280), (370, 300)], w=10)        # 橄榄枝
    P.ell(330, 288, 16, 10, fill=MID, ow=OL2)
    P.ell(360, 298, 16, 10, fill=MID, ow=OL2)


@icon("scales", "actions")
def i_scales(P):
    P.line([(240, 130), (240, 330)], w=12)
    P.line([(130, 180), (350, 180)], w=12)
    P.line([(130, 180), (130, 230)], w=OL2)
    P.line([(350, 180), (350, 230)], w=OL2)
    P.arc(130, 230, 44, 0, 180, w=OL)
    P.arc(350, 230, 44, 0, 180, w=OL)
    P.rrect(200, 330, 280, 368, fill=MID, r=10)


@icon("lantern", "actions")
def i_lantern(P):
    P.arc(240, 160, 40, 180, 360, w=OL2)          # 提手
    P.rrect(206, 156, 274, 182, fill=MID, r=8)
    P.ell(240, 260, 84, 92, fill=FILL)
    P.arc(240, 260, 52, 200, 340, w=OL2)
    P.arc(240, 260, 52, 20, 160, w=OL2)
    P.rrect(210, 348, 270, 372, fill=MID, r=8)
    P.line([(240, 372), (240, 410)], w=OL2)
    P.dot(240, 416, 10, DARK)


@icon("piggy_bank", "actions")
def i_piggy_bank(P):
    P.ell(240, 280, 106, 86)
    P.poly([(160, 210), (134, 146), (206, 200)], fill=FILL, ow=OL2)
    P.ell(330, 280, 28, 24, fill=PAPER, ow=OL2)   # 鼻
    P.dot(330, 276, 8, DARK)
    P.dot(280, 240, 10)
    P.rrect(216, 196, 264, 208, fill=DARK, r=4, ow=OL2)  # 投币口
    P.ell(240, 150, 16, 14, fill=MID, ow=OL2)     # 硬币
    P.rrect(170, 350, 200, 392, fill=MID, r=8)
    P.rrect(280, 350, 310, 392, fill=MID, r=8)


@icon("house_heart", "actions")
def i_house_heart(P):
    P.poly([(110, 230), (240, 120), (370, 230)], fill=MID)
    P.rrect(146, 230, 334, 396, fill=FILL, r=8)
    P.rrect(216, 304, 264, 396, fill=MID, r=6)
    P.dot(240, 344, 8, PAPER)
    P.poly(heart_pts(240, 170, 30), fill=DARK, ow=OL2)


@icon("flag", "actions")
def i_flag(P):
    P.line([(200, 110), (200, 400)], w=12)
    P.dot(200, 104, 10, DARK)
    P.poly([(204, 116), (330, 140), (306, 214), (204, 196)], fill=FILL)


@icon("shield", "actions")
def i_shield(P):
    P.poly([(240, 90), (146, 130), (146, 270), (240, 400), (334, 270), (334, 130)],
           fill=FILL)
    P.line([(196, 230), (232, 272), (296, 190)], w=16)


@icon("clock", "actions")
def i_clock(P):
    P.ell(240, 240, 110, 110)
    P.dot(240, 130, 8, DARK)
    P.dot(350, 240, 8, DARK)
    P.dot(240, 350, 8, DARK)
    P.dot(130, 240, 8, DARK)
    P.line([(240, 240), (240, 165)], w=12)
    P.line([(240, 240), (296, 268)], w=10)
    P.dot(240, 240, 10, DARK)


@icon("plus", "actions")
def i_plus(P):
    P.poly([(226, 130), (254, 130), (254, 226), (350, 226), (350, 254),
            (254, 254), (254, 350), (226, 350), (226, 254), (130, 254),
            (130, 226), (226, 226)], fill=DARK, ow=OL2)


@icon("minus", "actions")
def i_minus(P):
    P.rrect(150, 226, 330, 254, fill=DARK, r=6, ow=OL2)


@icon("times", "actions")
def i_times(P):
    P.line([(160, 160), (320, 320)], w=30)
    P.line([(320, 160), (160, 320)], w=30)


# =====================================================================
# 数字骰子（numbers）
# =====================================================================

def dice(P, n):
    P.rrect(140, 140, 340, 340, fill=FILL, r=34)
    L, R, T, B, C = 190, 290, 190, 290, 240
    layouts = {
        1: [(C, 240)],
        2: [(L, T), (R, B)],
        3: [(L, T), (C, 240), (R, B)],
        4: [(L, T), (R, T), (L, B), (R, B)],
        5: [(L, T), (R, T), (C, 240), (L, B), (R, B)],
        6: [(L, T), (R, T), (L, 240), (R, 240), (L, B), (R, B)],
    }
    if n <= 6:
        pts = layouts[n]
    else:
        cols, rows = 2, math.ceil(n / 2)
        pts = []
        for i in range(n):
            r, c = i // cols, i % cols
            pts.append((L if c == 0 else R, T + (B - T) * r / max(1, rows - 1)))
    for x, y in pts:
        P.dot(x, y, 22, DARK)


for _n in range(1, 11):
    ICONS["n%d" % _n] = (lambda P, _n=_n: dice(P, _n), "numbers")


# =====================================================================
# 方位（directions）
# =====================================================================

def arrow_pts(cx, cy, rot):
    base = [(0, -130), (62, -40), (26, -40), (26, 120), (-26, 120),
            (-26, -40), (-62, -40)]
    a = math.radians(rot)
    out = []
    for x, y in base:
        out.append((cx + x * math.cos(a) - y * math.sin(a),
                    cy + x * math.sin(a) + y * math.cos(a)))
    return out


@icon("arrow_up", "directions")
def i_arrow_up(P):
    P.poly(arrow_pts(240, 240, 0), fill=FILL)


@icon("arrow_down", "directions")
def i_arrow_down(P):
    P.poly(arrow_pts(240, 240, 180), fill=FILL)


@icon("arrow_left", "directions")
def i_arrow_left(P):
    P.poly(arrow_pts(240, 240, 270), fill=FILL)


@icon("arrow_right", "directions")
def i_arrow_right(P):
    P.poly(arrow_pts(240, 240, 90), fill=FILL)


@icon("chev_fwd", "directions")
def i_chev_fwd(P):
    P.line([(160, 160), (250, 240), (160, 320)], w=18)
    P.line([(230, 160), (320, 240), (230, 320)], w=18)


@icon("chev_back", "directions")
def i_chev_back(P):
    P.line([(320, 160), (230, 240), (320, 320)], w=18)
    P.line([(250, 160), (160, 240), (250, 320)], w=18)


@icon("inside", "directions")
def i_inside(P):
    P.rrect(150, 150, 330, 330, fill=PAPER, r=12)
    P.dot(240, 240, 38, DARK)


@icon("outside", "directions")
def i_outside(P):
    P.rrect(140, 160, 280, 320, fill=PAPER, r=12)
    P.dot(344, 240, 32, DARK)
    P.line([(284, 240), (312, 240)], w=OL2)


@icon("middle", "directions")
def i_middle(P):
    P.ell(240, 240, 112, 112, fill=PAPER)
    P.ell(240, 240, 72, 72, fill=PAPER)
    P.dot(240, 240, 34, DARK)


@icon("half", "directions")
def i_half(P):
    P.chord(240, 240, 110, 0, 180, fill=DARK)
    P.ell(240, 240, 110, 110, fill=PAPER)
    P.line([(130, 240), (350, 240)], w=OL)


# =====================================================================
# 形状与大小（shapes & sizes）
# =====================================================================

@icon("circle", "shapes")
def i_circle(P):
    P.ell(240, 240, 112, 112, fill=PAPER)


@icon("square", "shapes")
def i_square(P):
    P.rrect(130, 130, 350, 350, fill=PAPER, r=10)


@icon("triangle", "shapes")
def i_triangle(P):
    P.poly([(240, 110), (110, 340), (370, 340)], fill=PAPER)


@icon("big", "shapes")
def i_big(P):
    P.ell(240, 240, 118, 118)
    P.dot(360, 340, 16, MID)


@icon("small", "shapes")
def i_small(P):
    P.ell(240, 240, 52, 52)
    P.dot(360, 340, 16, MID)


@icon("long", "shapes")
def i_long(P):
    P.rrect(100, 216, 380, 264, fill=FILL, r=22)


@icon("short", "shapes")
def i_short(P):
    P.rrect(180, 216, 300, 264, fill=FILL, r=22)


@icon("tall", "shapes")
def i_tall(P):
    P.rrect(216, 100, 264, 380, fill=FILL, r=22)


@icon("low", "shapes")
def i_low(P):
    P.rrect(216, 240, 264, 380, fill=FILL, r=22)


# =====================================================================
# 关卡主题图标（themes）
# =====================================================================

def tree_at(P, cx, base_y, s):
    P.rrect(cx - 14 * s, base_y - 60 * s, cx + 14 * s, base_y, fill=MID, r=6)
    P.ell(cx, base_y - 92 * s, 56 * s, 50 * s)
    P.ell(cx - 40 * s, base_y - 56 * s, 34 * s, 32 * s)
    P.ell(cx + 40 * s, base_y - 56 * s, 34 * s, 32 * s)


@icon("forest", "themes")
def i_forest(P):
    tree_at(P, 240, 380, 1.3)
    tree_at(P, 130, 360, 0.8)
    tree_at(P, 350, 350, 0.7)
    P.line([(80, 380), (400, 380)], w=OL)


@icon("rainbow", "themes")
def i_rainbow(P):
    P.arc(240, 320, 150, 180, 360, w=26, fill=DARK)
    P.arc(240, 320, 116, 180, 360, w=24, fill=MID)
    P.arc(240, 320, 84, 180, 360, w=22, fill=FILL)
    cloud(P, 110, 330, 0.6)
    cloud(P, 370, 330, 0.6)


@icon("island", "themes")
def i_island(P):
    P.ell(240, 330, 116, 42, fill=MID)
    P.line([(240, 300), (232, 180)], w=14)
    P.arc(200, 180, 42, 200, 340, w=OL2)
    P.arc(262, 170, 42, 200, 340, w=OL2)
    P.arc(232, 140, 40, 220, 320, w=OL2)
    wave_line(P, 380, 100, 380, 8, OL2)
    wave_line(P, 410, 110, 370, 7, OL2)


@icon("hill", "themes")
def i_hill(P):
    P.ell(240, 380, 150, 120, fill=MID)
    P.rrect(80, 380, 400, 440, fill=PAPER, ow=0)
    P.arc(240, 380, 150, 180, 360, w=OL)
    P.line([(80, 380), (400, 380)], w=OL)
    i_flag(P)


@icon("magnifier", "themes")
def i_magnifier(P):
    P.ell(196, 196, 92, 92, fill=PAPER)
    P.arc(196, 196, 56, 200, 320, w=OL2)
    P.line([(268, 268), (360, 360)], w=22)
    P.dot(360, 360, 12, DARK)


@icon("cards", "themes")
def i_cards(P):
    P.rrect(140, 140, 260, 340, fill=MID, r=14)
    P.dot(200, 200, 12, PAPER)
    P.dot(200, 280, 12, PAPER)
    P.rrect(220, 180, 340, 380, fill=FILL, r=14)
    P.poly(heart_pts(280, 280, 30), fill=DARK, ow=OL2)


@icon("tenframe", "themes")
def i_tenframe(P):
    P.rrect(120, 190, 360, 310, fill=PAPER, r=8)
    for x in (168, 216, 264, 312):
        P.line([(x, 190), (x, 310)], w=OL2)
    P.line([(120, 250), (360, 250)], w=OL2)
    filled = [(144, 220), (192, 220), (240, 220), (288, 220),
              (144, 280), (192, 280), (240, 280)]
    for x, y in filled:
        P.dot(x, y, 13, DARK)


@icon("magic_hat", "themes")
def i_magic_hat(P):
    P.ell(240, 320, 112, 30, fill=FILL)
    P.poly([(240, 120), (170, 320), (310, 320)], fill=FILL)
    P.rrect(180, 268, 300, 300, fill=MID, r=8, ow=OL2)
    P.poly(star_pts(120, 140, 22, 9), fill=DARK, ow=OL2)
    P.dot(360, 180, 10, DARK)
    P.dot(330, 100, 8, DARK)


@icon("mystery_box", "themes")
def i_mystery_box(P):
    P.rrect(150, 170, 330, 370, fill=FILL, r=12)
    P.line([(240, 170), (240, 370)], w=OL2, fill=MID)
    P.line([(150, 270), (330, 270)], w=OL2, fill=MID)
    P.arc(240, 230, 30, 150, 450, w=12)
    P.line([(240, 260), (240, 300)], w=12)
    P.dot(240, 330, 12, DARK)


@icon("basket", "themes")
def i_basket(P):
    P.arc(240, 240, 84, 180, 360, w=12)           # 提手
    P.poly([(140, 240), (340, 240), (316, 368), (164, 368)], fill=FILL)
    P.line([(152, 280), (328, 280)], w=OL2)
    P.line([(158, 324), (322, 324)], w=OL2)
    P.dot(200, 220, 16, MID)
    P.dot(250, 210, 16, DARK)
    P.dot(296, 222, 16, MID)


@icon("paw", "themes")
def i_paw(P):
    P.ell(240, 300, 62, 56, fill=MID)
    for x, y, rx, ry in ((166, 226, 22, 28), (212, 194, 22, 30),
                         (268, 194, 22, 30), (314, 226, 22, 28)):
        P.ell(x, y, rx, ry, fill=MID, ow=OL2)


@icon("abc_blocks", "themes")
def i_abc_blocks(P):
    font = ImageFont.load_default(size=48)
    for i, x0 in enumerate((130, 215, 300)):
        P.rrect(x0, 200, x0 + 80, 300, fill=FILL if i != 1 else MID, r=8)
        P.d.text((x0 + 40, 250), "ABC"[i], fill=INK, font=font, anchor="mm")
    P.line([(110, 316), (400, 316)], w=OL2)


@icon("gamepad", "themes")
def i_gamepad(P):
    P.rrect(130, 210, 350, 330, fill=FILL, r=42)
    P.ell(130, 270, 30, 34, fill=MID, ow=OL2)
    P.ell(350, 270, 30, 34, fill=MID, ow=OL2)
    P.rrect(180, 240, 200, 300, fill=DARK, r=4, ow=OL2)
    P.rrect(165, 255, 225, 285, fill=DARK, r=4, ow=OL2)
    P.dot(290, 250, 13, DARK)
    P.dot(316, 284, 13, DARK)


@icon("abacus", "themes")
def i_abacus(P):
    P.rrect(140, 150, 340, 350, fill=PAPER, r=10)
    for y in (200, 250, 300):
        P.line([(150, y), (330, y)], w=OL2)
        P.dot(180, y, 15, DARK)
        P.dot(230, y, 15, MID)
        P.dot(290, y, 15, DARK)
    P.line([(240, 150), (240, 350)], w=OL2)


@icon("scroll", "themes")
def i_scroll(P):
    P.ell(240, 170, 66, 22, fill=MID)
    P.rrect(180, 170, 300, 360, fill=FILL, r=6)
    P.ell(240, 360, 66, 22, fill=MID)
    P.line([(204, 230), (276, 230)], w=OL2)
    P.line([(204, 270), (276, 270)], w=OL2)
    P.line([(204, 310), (260, 310)], w=OL2)


# =====================================================================
# 身体部件与补充图标（body parts & extras）
# =====================================================================

@icon("person", "body")
def i_person(P):
    person(P, 240, 170, 62, 78, 150)


@icon("body", "body")
def i_body(P):
    person(P, 240, 170, 56, 70, 140)
    P.ell(240, 240, 30, 26, fill=PAPER, ow=OL2)


@icon("mouth", "body")
def i_mouth(P):
    P.ell(240, 260, 84, 58)
    P.ell(240, 266, 54, 36, fill=DARK, ow=OL2)


@icon("eye", "body")
def i_eye(P):
    P.ell(240, 240, 112, 62)
    P.ell(240, 240, 46, 46, fill=DARK)
    P.dot(226, 224, 12, PAPER)


@icon("ear", "body")
def i_ear(P):
    P.arc(252, 240, 84, 100, 440, w=16)
    P.arc(252, 240, 46, 120, 420, w=OL2)
    P.dot(180, 240, 14, DARK)


@icon("nose", "body")
def i_nose(P):
    P.ell(240, 250, 34, 56)
    P.dot(228, 292, 8, DARK)
    P.dot(252, 292, 8, DARK)


@icon("hand", "body")
def i_hand(P):
    P.ell(240, 300, 58, 52, fill=FILL)
    for x, y, rx, ry in ((198, 226, 13, 30), (224, 202, 13, 34),
                         (258, 202, 13, 34), (284, 226, 13, 30)):
        P.ell(x, y, rx, ry, fill=FILL, ow=OL2)
    P.ell(168, 282, 15, 24, fill=FILL, ow=OL2)


@icon("foot", "body")
def i_foot(P):
    P.ell(240, 306, 50, 58, fill=FILL)
    for x, y, r in ((202, 224, 12), (232, 208, 13), (264, 218, 12), (288, 240, 10)):
        P.ell(x, y, r, r, fill=FILL, ow=OL2)


@icon("head", "body")
def i_head(P):
    P.ell(240, 250, 78, 78)
    P.arc(240, 190, 52, 180, 360, w=13)
    P.face(240, 254, 60)


@icon("heart", "body")
def i_heart(P):
    P.poly(heart_pts(240, 264, 84), fill=FILL)


@icon("tooth", "body")
def i_tooth(P):
    P.poly([(180, 150), (300, 150), (300, 260), (272, 350),
            (240, 280), (208, 350), (180, 260)], fill=PAPER)


@icon("hair", "body")
def i_hair(P):
    P.ell(240, 268, 66, 66)
    P.arc(240, 208, 58, 180, 360, w=13)
    P.ell(176, 268, 14, 30, fill=MID, ow=OL2)
    P.ell(304, 268, 14, 30, fill=MID, ow=OL2)
    P.face(240, 272, 48)


@icon("leg", "body")
def i_leg(P):
    P.line([(240, 140), (240, 280)], w=16)
    P.ell(268, 300, 42, 22, fill=FILL)
    P.dot(240, 140, 12, DARK)


@icon("finger", "body")
def i_finger(P):
    P.ell(240, 300, 52, 46, fill=FILL)
    P.ell(240, 216, 15, 42, fill=FILL, ow=OL2)
    for x, y, rx, ry in ((200, 288, 12, 22), (272, 288, 12, 22)):
        P.ell(x, y, rx, ry, fill=FILL, ow=OL2)


@icon("arm", "body")
def i_arm(P):
    P.ell(190, 200, 28, 28, fill=FILL)
    P.line([(190, 228), (238, 306), (306, 232)], w=14)
    P.ell(306, 232, 22, 22, fill=FILL, ow=OL2)


@icon("gift", "virtue")
def i_gift(P):
    P.rrect(150, 240, 330, 368, fill=FILL, r=10)
    P.rrect(226, 240, 254, 368, fill=MID, r=4, ow=OL2)
    P.rrect(150, 262, 330, 286, fill=MID, r=4, ow=OL2)
    P.arc(216, 210, 26, 180, 360, w=12)
    P.arc(264, 210, 26, 180, 360, w=12)
    P.dot(240, 226, 10, DARK)


@icon("dance", "actions")
def i_dance(P):
    P.ell(240, 150, 34, 34)
    P.face(240, 154, 28)
    P.line([(240, 184), (240, 290)], w=13)
    P.line([(240, 210), (160, 150)], w=11)
    P.line([(240, 210), (320, 150)], w=11)
    P.line([(240, 290), (200, 370)], w=11)
    P.line([(240, 290), (280, 370)], w=11)
    P.dot(160, 150, 9, DARK)
    P.dot(320, 150, 9, DARK)


# =====================================================================
# 主程序
# =====================================================================

def build_all():
    os.makedirs(IMG_DIR, exist_ok=True)
    made = []
    for name, (fn, _cat) in sorted(ICONS.items()):
        P = Painter()
        fn(P)
        img = P.finish()
        path = os.path.join(IMG_DIR, name + ".png")
        img.save(path, optimize=True)
        made.append((name, path, img))
    return made


def make_preview(made, out_path, per_row=7, cell=150):
    cols = per_row
    rows = math.ceil(len(made) / cols)
    label_h = 26
    sheet = Image.new("L", (cols * (cell + 20) + 20,
                           rows * (cell + label_h + 12) + 20), PAPER)
    d = ImageDraw.Draw(sheet)
    font = ImageFont.load_default(size=16)
    for i, (name, _path, img) in enumerate(made):
        r, c = divmod(i, cols)
        x = 20 + c * (cell + 20)
        y = 20 + r * (cell + label_h + 12)
        sheet.paste(img.resize((cell, cell), Image.LANCZOS), (x, y))
        d.rectangle([x - 2, y - 2, x + cell + 1, y + cell + 1], outline=INK)
        d.text((x + cell // 2, y + cell + label_h // 2 + 2), name,
               fill=INK, font=font, anchor="mm")
    sheet.save(out_path, optimize=True)
    return sheet


def main():
    made = build_all()
    print("generated %d icons -> %s" % (len(made), IMG_DIR))
    sheet_path = os.path.join(HERE, "icon_preview_pil.png")
    make_preview(made, sheet_path)
    print("preview ->", sheet_path)
    total = sum(os.path.getsize(p) for _n, p, _i in made)
    print("total size: %.1f KB" % (total / 1024.0))


if __name__ == "__main__":
    main()
