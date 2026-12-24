#!/usr/bin/env python3
"""用本地 ComfyUI（Z-Image Turbo）重绘全套卡通图标。

流程：
  1. 向 http://127.0.0.1:8188 逐张提交文生图任务（512x512，8 步，euler/simple）
  2. 把原始彩色 PNG 存到 tools/icons_raw/<key>.png
  3. 后处理为电子墨水屏友好的 240x240 灰度 PNG，覆盖到 images/<key>.png
     （自动裁白边 + 居中留白 + 拉伸对比度）
  4. 生成预览拼图 tools/icon_preview_ai.png

用法：
  python3 tools/comfy_icons.py                 # 全部 202 个（已存在的跳过）
  python3 tools/comfy_icons.py --only tiger,cat,apple
  python3 tools/comfy_icons.py --only tiger --seed 123 --force
  python3 tools/comfy_icons.py --post-only     # 只用 icons_raw 重新后处理

依赖：仅 Python 标准库（无需 Pillow 即可提交任务；后处理需要 Pillow）。
"""
import argparse
import json
import math
import os
import re
import sys
import time
import urllib.request
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
PLUGIN_DIR = os.path.dirname(HERE)
RAW_DIR = os.path.join(HERE, "icons_raw")
IMG_DIR = os.path.join(PLUGIN_DIR, "images")
PREVIEW_PATH = os.path.join(HERE, "icon_preview.png")

COMFY = os.environ.get("COMFY_URL", "http://127.0.0.1:8188")
MODEL_UNET = "z_image/z_image_turbo_bf16.safetensors"
MODEL_CLIP = "qwen_3_4b.safetensors"
MODEL_VAE = "ae.safetensors"
SIZE = 512
STEPS = 8
FINAL_SIZE = 240
CONTENT_PAD = 10  # 图标四周留白（240 画布上）

STYLE = ("。粗黑描边，黑白灰配色，纯白背景，无文字，无阴影渐变，"
         "扁平儿童绘本风格简笔画图标，居中构图，四周留白")

# 这些图标的后处理保留原始画布比例（不裁白边、不放大主体），
# 以保留"一小一大 / 一长一短 / 一高一矮"的相对大小对比。
NO_TRIM_KEYS = {"big", "small", "long", "short", "tall", "low"}

# key -> 中文主体描述（风格后缀自动拼接）
PROMPTS = {
    # ---- nature ----
    "sun": "一个圆圆的太阳，带微笑表情，周围一圈三角形光芒",
    "moon": "一弯月亮，带微笑表情，旁边两颗小星星",
    "star": "一颗五角星",
    "sky": "一朵微笑的云和一个小太阳",
    "ground": "一片圆弧形的草地小丘，草地上长着几棵整齐的小草",
    "mountain": "一座高山，山顶有积雪",
    "water": "三滴下落的水滴和水波纹",
    "fire": "一团燃烧的火焰",
    "wind": "几条弯曲的风线，表示刮风",
    "rain": "一朵云下面下着雨滴",
    "cloud": "一朵微笑的云",
    "snow": "一个雪人，戴帽子，圆滚滚",
    "flower": "一朵五瓣小花，花心是圆形",
    "grass": "三丛整齐简单的小草，每丛几片叶子，底部一条地面线",
    "tree": "一棵大树，圆圆的树冠",
    "stone": "一块圆润的石头",
    "field": "一块方形的农田，整齐的田垄格子，田里长着几棵小苗",
    "soil": "一小堆泥土",
    "gold": "一个中国传统金元宝，两头翘起的船形锭子",
    "light": "一个发光的灯泡",

    # ---- animals ----
    "tiger": "一只可爱的小老虎，正面坐姿，圆脸大眼，额头有条纹",
    "cat": "一只可爱的小猫，正面坐姿，尖耳朵长尾巴",
    "dog": "一只可爱的小狗，正面坐姿，垂耳朵",
    "bird": "一只圆滚滚的小鸟，侧身站立",
    "fish": "一条小鱼，侧身游泳，有鱼鳍",
    "cow": "一头奶牛的头，有牛角和耳朵",
    "sheep": "一只小绵羊，卷卷的羊毛",
    "horse": "一匹小马，侧身站立，有鬃毛",
    "chicken": "一只小公鸡，头上有鸡冠",
    "duck": "一只小鸭子，扁嘴巴",
    "rabbit": "一只小兔子，长耳朵，三瓣嘴",
    "bear": "一只小熊，圆耳朵",
    "elephant": "一头大象，长鼻子大耳朵",
    "lion": "一只狮子，蓬松的鬃毛",
    "monkey": "一只小猴子，长尾巴",
    "snake": "一条小蛇，弯曲身体",
    "frog": "一只小青蛙，蹲坐姿态",
    "butterfly": "一只蝴蝶，对称的大翅膀",
    "pig": "一只小猪，圆鼻子",

    # ---- body ----
    "person": "一个卡通小人，正面站立",
    "body": "一个卡通小朋友全身像",
    "mouth": "一张微笑的嘴巴",
    "eye": "一只大眼睛，有眼珠和睫毛",
    "ear": "一只耳朵",
    "nose": "一个鼻子",
    "hand": "一只张开的手掌",
    "foot": "一只脚丫，五个脚趾",
    "head": "一个卡通小朋友的头像",
    "heart": "一颗爱心",
    "tooth": "一颗牙齿",
    "hair": "一顶整齐的短发发型，只有头发的轮廓和发丝，没有脸",
    "leg": "一条卡通腿：直立的腿和脚掌，侧面视角，简笔画",
    "finger": "一根手指向上指",
    "arm": "一只弯曲的卡通手臂，末端握拳，手肘弯出直角",

    # ---- family ----
    "dad": "爸爸的半身像，短发，戴眼镜，微笑",
    "mom": "妈妈的半身像，长发，微笑",
    "grandpa": "爷爷的半身像，白发，戴眼镜，有胡子",
    "grandma": "奶奶的半身像，白发，发髻，圆眼镜",
    "brother": "一个大哥哥男孩的半身像，短发",
    "sister": "一个大姐姐女孩的半身像，双马尾",
    "boy": "一个小男孩，短发，微笑",
    "girl": "一个小女孩，双马尾，微笑",
    "baby": "一个婴儿宝宝，含着奶嘴，胖嘟嘟",
    "friend": "两个小朋友手拉手",
    "house": "一栋小房子，尖屋顶，有门有窗",
    "door": "一扇门，带门把手",
    "window": "一扇窗户，十字窗格",
    "bed": "一张小床，有枕头和被子",
    "book": "一本打开的书",
    "pen": "一支铅笔",
    "shirt": "一件短袖T恤",
    "shoe": "一只运动鞋",
    "hat": "一顶圆顶帽子",
    "bowl": "一碗米饭，上面插着筷子",
    "vegetable": "一篮子青菜蔬菜",
    "cup": "一个带把手的杯子，冒着热气",

    # ---- city & traffic ----
    "car": "一辆小汽车，侧面视角",
    "bus": "一辆公交车，侧面视角，有车窗",
    "bike": "一辆自行车，侧面视角",
    "train": "一列小火车头，有烟囱冒烟",
    "plane": "一架飞机，侧面视角",
    "boat": "一艘小帆船，水面上",
    "ship": "一艘大轮船，有烟囱",
    "subway": "一列地铁列车驶出隧道",
    "taxi": "一辆出租车，车顶有顶灯",
    "rocket": "一枚火箭，尾部喷火",
    "truck": "一辆卡车，侧面视角",
    "scooter": "一辆滑板车",
    "bridge": "一座拱桥，下面有水波",
    "road": "一条马路，中间有虚线",
    "street": "一条街道，有路牌",
    "streetlamp": "一盏路灯，发出光线",
    "station": "一个公交站牌",
    "school": "一栋学校教学楼，有旗杆和旗帜",
    "hospital": "一栋医院大楼，有十字标记",
    "teacher": "一位老师站在黑板前，拿着教鞭",
    "shop": "一间小商店，有遮阳篷",
    "park": "一个公园，一棵大树和一张长椅",
    "tower": "一座高塔，尖顶",
    "city": "城市天际线，几栋高楼",
    "bandage": "一片创可贴",
    "birthday_cake": "一个生日蛋糕，上面插着蜡烛",
    "medical": "一个圆形医疗十字标志",

    # ---- food ----
    "apple": "一个苹果，带一片叶子",
    "banana": "一根香蕉",
    "orange": "一个橙子，带一片叶子",
    "pear": "一个梨，带一片叶子",
    "grape": "一串葡萄，带叶子",
    "peach": "一个桃子，带叶子",
    "lemon": "一个柠檬，带叶子",
    "melon": "一个圆西瓜，有纹路",
    "bread": "一条面包，有切口",
    "milk": "一盒牛奶，带吸管",
    "egg": "一颗鸡蛋，蛋壳有裂纹",
    "water_glass": "一杯清水，透明玻璃杯",
    "juice": "一杯果汁，插着吸管",
    "cake": "一块三角形蛋糕，上面有樱桃",
    "noodles": "一碗面条，插着筷子",
    "candy": "一颗糖果，两端有糖纸",
    "cookie": "一块圆曲奇饼干，有巧克力豆",
    "tea": "一杯热茶，冒着热气",
    "cheese": "一块奶酪，有孔洞",
    "soup": "一碗热汤，配勺子",
    "honey": "一罐蜂蜜，滴下一滴",

    # ---- actions & weather ----
    "lightning": "一道闪电",
    "hot": "一个温度计，旁边有太阳",
    "cold": "一个温度计，旁边有雪花",
    "warm": "一个温度计，旁边有一颗爱心",
    "cool": "一个温度计，旁边有一块冰",
    "ice": "一块透明的冰块",
    "smile": "一个圆圆的笑脸",
    "music": "两个音符",
    "swim": "一个小朋友在游泳",
    "walk": "一个小朋友在走路",
    "run": "一个小朋友在奔跑",
    "jump_rope": "一个小朋友在跳绳",
    "palette": "一个调色板和一支画笔",
    "ball": "一个条纹皮球，在地上弹跳",
    "weather": "天气图标：太阳躲在云后面",
    "check": "一个对勾符号",
    "cross": "一个叉号符号",
    "wave": "一只挥手的手掌，旁边有挥动弧线",
    "sad": "一个难过的表情脸，流着眼泪",
    "thank": "一颗爱心下面有双手",
    "handshake": "两只手握在一起",
    "dove": "一只和平鸽，嘴里衔着橄榄枝",
    "scales": "一架天平",
    "lantern": "一个传统灯笼，有提手和穗子",
    "piggy_bank": "一个小猪存钱罐，上面有硬币",
    "house_heart": "一栋房子，屋顶中间有爱心",
    "flag": "一面旗帜在旗杆上飘",
    "shield": "一面盾牌，上面有对勾",
    "clock": "一个圆形时钟，有指针",
    "plus": "一个加号符号",
    "minus": "一个减号符号",
    "times": "一个乘号符号",
    "dance": "一个小朋友在跳舞",

    # ---- shapes & sizes ----
    "circle": "一个圆形",
    "square": "一个正方形",
    "triangle": "一个三角形",
    # 相对大小图标不裁白边（保留画面留白比例，否则大/小会被归一化成一样大）
    "big": "两个大小不同的圆球并排对比，大圆球在左边，小圆球在右边，两球分开，明显一大一小",
    "small": "一个很小的圆球，放在画面中央，四周留出大量空白，明显很小",
    "long": "一根很长的横条，横跨整个画面",
    "short": "一根很短的横条，放在画面中央，四周留出大量空白，明显很短",
    "tall": "一根很高的竖条，从上到下贯穿整个画面",
    "low": "一根很矮的竖条，竖着放在画面底部中间，上方留出大片空白，明显很矮",

    # ---- directions ----
    "arrow_up": "一个向上的粗箭头",
    "arrow_down": "一个向下的粗箭头",
    "arrow_left": "一个向左的粗箭头",
    "arrow_right": "一个向右的粗箭头",
    "chev_fwd": "两个并排向右的双箭头",
    "chev_back": "两个并排向左的双箭头",
    "inside": "一个方形框，里面有一个实心圆点",
    "outside": "左边一个空心方形框，右边一个黑色实心圆点，圆点在方框外面，两者分开一段距离",
    "middle": "一个圆形，正中间有一个实心圆点",
    "half": "一个被分成两半的圆形，一半涂黑一半空白",

    # ---- virtue ----
    "gift": "一个礼物盒，绑着蝴蝶结丝带",

    # ---- numbers (dice dots) ----
    "n1": "一个白色圆角方块，里面整齐排列1个黑色圆点",
    "n2": "一个白色圆角方块，里面整齐排列2个黑色圆点",
    "n3": "一个白色圆角方块，里面整齐排列3个黑色圆点",
    "n4": "一个白色圆角方块，里面整齐排列4个黑色圆点",
    "n5": "一个白色圆角方块，里面整齐排列5个黑色圆点",
    "n6": "一个白色圆角方块，里面整齐排列6个黑色圆点",
    "n7": "一个白色圆角方块，里面整齐排列7个黑色圆点",
    "n8": "一个白色圆角方块，里面整齐排列8个黑色圆点",
    "n9": "一个白色圆角方块，里面整齐排列9个黑色圆点",
    "n10": "一个白色圆角方块，里面整齐排列10个黑色圆点",

    # ---- ui / misc ----
    "speaker": "一个喇叭图标，右侧有三条弧形声波线，简笔画",

    # ---- themes ----
    "forest": "一片森林，几棵大树",
    "rainbow": "一道彩虹，下面有云朵",
    "island": "一座小岛，上面有一棵椰子树，周围是海浪",
    "hill": "一个小山坡，山顶插着一面小旗",
    "magnifier": "一个放大镜",
    "cards": "两张叠放的卡片，上面有爱心",
    "tenframe": "一个两行五列的计数板（十个格子），其中七个格子各有一个黑点，三个格子空白",
    "magic_hat": "一顶魔术帽，旁边有星星",
    "mystery_box": "一个神秘的宝箱，箱子上有问号",
    "basket": "一个野餐篮子",
    "paw": "一个动物爪印",
    "abc_blocks": "三块字母积木，从上到下印着字母A、B、C",
    "gamepad": "一个游戏手柄，有方向键和按钮",
    "abacus": "一个算盘，有珠子和横梁",
    "scroll": "一卷展开的卷轴",
}


def http_json(path, data=None, timeout=60):
    if data is None:
        req = urllib.request.Request(COMFY + path)
    else:
        req = urllib.request.Request(
            COMFY + path, data=json.dumps(data).encode("utf-8"),
            headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read())


def build_workflow(prompt, seed, width=SIZE, height=SIZE, prefix="mmicon"):
    return {
        "1": {"class_type": "UNETLoader",
              "inputs": {"unet_name": MODEL_UNET, "weight_dtype": "default"}},
        "2": {"class_type": "CLIPLoader",
              "inputs": {"clip_name": MODEL_CLIP, "type": "qwen_image", "device": "default"}},
        "3": {"class_type": "CLIPTextEncode",
              "inputs": {"clip": ["2", 0], "text": prompt + STYLE}},
        "4": {"class_type": "VAELoader", "inputs": {"vae_name": MODEL_VAE}},
        "5": {"class_type": "EmptyLatentImage",
              "inputs": {"width": width, "height": height, "batch_size": 1}},
        "6": {"class_type": "KSampler",
              "inputs": {"model": ["1", 0], "seed": seed, "steps": STEPS, "cfg": 1.0,
                         "sampler_name": "euler", "scheduler": "simple",
                         "positive": ["3", 0], "negative": ["3", 0],
                         "latent_image": ["5", 0], "denoise": 1.0}},
        "7": {"class_type": "VAEDecode",
              "inputs": {"samples": ["6", 0], "vae": ["4", 0]}},
        "8": {"class_type": "SaveImage",
              "inputs": {"images": ["7", 0], "filename_prefix": prefix}},
    }


def generate_one(key, seed, timeout=900):
    prompt = PROMPTS[key]
    wf = build_workflow(prompt, seed, prefix="mmicon_" + key)
    res = http_json("/prompt", {"prompt": wf, "client_id": "mengmeng-icons"})
    pid = res["prompt_id"]
    t0 = time.time()
    while time.time() - t0 < timeout:
        h = http_json("/history/" + pid, timeout=30)
        if pid in h:
            entry = h[pid]
            status = entry.get("status", {})
            if status.get("status_str") not in (None, "success"):
                raise RuntimeError("ComfyUI failed for %s: %s" % (key, str(status)[:400]))
            images = []
            for _node, out in entry.get("outputs", {}).items():
                images.extend(out.get("images", []))
            if not images:
                raise RuntimeError("no image output for %s" % key)
            im = images[0]
            q = urllib.parse.urlencode({
                "filename": im["filename"], "subfolder": im.get("subfolder", ""),
                "type": im.get("type", "output"),
            })
            with urllib.request.urlopen(COMFY + "/view?" + q, timeout=120) as r:
                data = r.read()
            os.makedirs(RAW_DIR, exist_ok=True)
            out_path = os.path.join(RAW_DIR, key + ".png")
            with open(out_path, "wb") as f:
                f.write(data)
            return out_path, time.time() - t0
        time.sleep(1.0)
    raise TimeoutError("ComfyUI timeout for " + key)


def postprocess(raw_path, out_path, keep_canvas=False):
    """灰度化 + 自动裁白边 + 拉伸对比度 + 居中贴到 240x240 白底。

    keep_canvas=True 时不裁白边、直接整幅缩放，用于保留相对大小的对比。
    """
    from PIL import Image, ImageOps, ImageFilter
    im = Image.open(raw_path).convert("L")
    # 轻微去噪后做白底/黑线拉伸，保证电子墨水屏纯白背景
    im = im.filter(ImageFilter.MedianFilter(size=3))
    # 将近似白色(>=246)压成纯白，近似黑色(<=20)压成纯黑
    lut = []
    for v in range(256):
        if v >= 244:
            lut.append(255)
        elif v <= 16:
            lut.append(0)
        else:
            lut.append(int(round(255.0 * (v - 16) / (244 - 16))))
    im = im.point(lut)
    if keep_canvas:
        # 保留完整画面（whitespace/主体大小比例），只做整体缩放
        im = im.resize((FINAL_SIZE, FINAL_SIZE), Image.LANCZOS)
        im.save(out_path, optimize=True)
        return out_path
    # 裁掉白边
    bbox = ImageOps.invert(im).getbbox()
    if bbox:
        im = im.crop(bbox)
    # 等比缩放到 FINAL_SIZE - 2*pad 内
    max_side = FINAL_SIZE - CONTENT_PAD * 2
    w, h = im.size
    scale = min(max_side / float(w), max_side / float(h))
    nw, nh = max(1, int(round(w * scale))), max(1, int(round(h * scale)))
    im = im.resize((nw, nh), Image.LANCZOS)
    # 贴到白底画布，略微加粗描边（大屏小屏都清晰）
    canvas = Image.new("L", (FINAL_SIZE, FINAL_SIZE), 255)
    canvas.paste(im, ((FINAL_SIZE - nw) // 2, (FINAL_SIZE - nh) // 2))
    canvas = canvas.point(lambda v: 0 if v < 60 else (255 if v > 214 else int(60 + (v - 60) * 195.0 / 154.0)))
    canvas.save(out_path, optimize=True)
    return out_path


def make_preview(out_path):
    from PIL import Image, ImageDraw, ImageFont
    keys = sorted(k for k in PROMPTS if os.path.exists(os.path.join(IMG_DIR, k + ".png")))
    if not keys:
        print("no icons to preview")
        return
    per_row = 7
    cell = 150
    label_h = 26
    rows = int(math.ceil(len(keys) / float(per_row)))
    sheet = Image.new("L", (per_row * (cell + 20) + 20,
                            rows * (cell + label_h + 12) + 20), 252)
    d = ImageDraw.Draw(sheet)
    font = ImageFont.load_default(size=16)
    for i, k in enumerate(keys):
        r, c = divmod(i, per_row)
        x = 20 + c * (cell + 20)
        y = 20 + r * (cell + label_h + 12)
        im = Image.open(os.path.join(IMG_DIR, k + ".png")).resize((cell, cell), Image.LANCZOS)
        sheet.paste(im, (x, y))
        d.rectangle([x - 2, y - 2, x + cell + 1, y + cell + 1], outline=0)
        d.text((x + cell // 2, y + cell + label_h // 2 + 2), k, fill=0, font=font, anchor="mm")
    sheet.save(out_path, optimize=True)
    print("preview ->", out_path)


# 数字卡：点数必须与数字一致，因此生成后自动数黑点，不符就换种子重试。
NUMBER_PROMPTS = {
    "n1": "一个骰子的正面，白色圆角方块，上面有1个黑色圆点（骰子1点）",
    "n2": "一个骰子的正面，白色圆角方块，上面有2个黑色圆点（骰子2点，对角线排列）",
    "n3": "一个骰子的正面，白色圆角方块，上面有3个黑色圆点（骰子3点，对角线排列）",
    "n4": "一个骰子的正面，白色圆角方块，上面有4个黑色圆点（骰子4点，四角排列）",
    "n5": "一个骰子的正面，白色圆角方块，上面有5个黑色圆点（骰子5点，四角加中心）",
    "n6": "一个骰子的正面，白色圆角方块，上面有6个黑色圆点（骰子6点，两列各3个）",
    "n7": "一张计数卡：白色圆角方块里有两排黑色圆点，上排5个，下排2个，共7个圆点",
    "n8": "一张计数卡：白色圆角方块里有两排黑色圆点，上排5个，下排3个，共8个圆点",
    "n9": "一张计数卡：白色圆角方块里有两排黑色圆点，上排5个，下排4个，共9个圆点",
    "n10": "一张计数卡：白色圆角方块里有两排黑色圆点，上排5个，下排5个，共10个圆点",
}


def count_dots(path):
    """数圆点个数：忽略外框（面积最大的连通域）。"""
    from PIL import Image
    im = Image.open(path).convert("L")
    w, h = im.size
    px = im.load()
    seen = [[False] * w for _ in range(h)]
    blobs = []
    for y in range(h):
        for x in range(w):
            if not seen[y][x] and px[x, y] < 110:
                stack = [(x, y)]
                seen[y][x] = True
                area = 0
                while stack:
                    cx, cy = stack.pop()
                    area += 1
                    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        nx, ny = cx + dx, cy + dy
                        if 0 <= nx < w and 0 <= ny < h and not seen[ny][nx] and px[nx, ny] < 110:
                            seen[ny][nx] = True
                            stack.append((nx, ny))
                blobs.append(area)
    blobs.sort(reverse=True)
    # 最大的连通域是外框（若有）；其余面积近似的连通域算作圆点
    dots = blobs[1:] if len(blobs) > 1 and blobs[0] > 1200 else blobs
    return len([a for a in dots if a >= 40])


def run_numbers(seed, force, max_attempts=8):
    """生成 n1..n10，并逐个校验点数是否正确。"""
    os.makedirs(IMG_DIR, exist_ok=True)
    old_prompts = {}
    for k, v in NUMBER_PROMPTS.items():
        old_prompts[k] = PROMPTS[k]
        PROMPTS[k] = v
    failed = []
    try:
        for i, key in enumerate(sorted(NUMBER_PROMPTS, key=lambda x: int(x[1:]))):
            want = int(key[1:])
            out = os.path.join(IMG_DIR, key + ".png")
            ok = False
            if os.path.exists(out) and not force and count_dots(out) == want:
                print("[skip] %s already correct (%d dots)" % (key, want))
                continue
            for attempt in range(max_attempts):
                s = seed + want * 13 + attempt * 7919
                path, dt = generate_one(key, s)
                postprocess(path, out)
                got = count_dots(out)
                print("[numbers %d/10] %s want=%d got=%d attempt=%d %.1fs"
                      % (i + 1, key, want, got, attempt + 1, dt), flush=True)
                if got == want:
                    ok = True
                    break
            if not ok:
                failed.append((key, got))
    finally:
        PROMPTS.update(old_prompts)
    if failed:
        print("NUMBER FAILED:", failed)
        return 2
    print("numbers ok")
    return 0


def draw_tenframe():
    """十格阵主题图标：2 行 × 5 列格子，其中 7 格各有一个黑点（精确无误）。"""
    from PIL import Image, ImageDraw
    os.makedirs(IMG_DIR, exist_ok=True)
    S = 2
    C = 240 * S
    ink = 0
    x0, y0, x1, y1 = 24 * S, 54 * S, 216 * S, 186 * S
    im = Image.new("L", (C, C), 255)
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([x0, y0, x1, y1], radius=16 * S, fill=255, outline=ink, width=9 * S)
    cw = (x1 - x0) / 5.0
    rh = (y1 - y0) / 2.0
    for i in range(1, 5):
        xx = x0 + cw * i
        d.line([(xx, y0), (xx, y1)], fill=ink, width=7 * S)
    yy = y0 + rh
    d.line([(x0, yy), (x1, yy)], fill=ink, width=7 * S)
    r = 11 * S
    for idx in range(7):
        row, col = divmod(idx, 5)
        cx = x0 + cw * (col + 0.5)
        cy = y0 + rh * (row + 0.5)
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=ink)
    out = im.resize((240, 240), Image.LANCZOS)
    out.save(os.path.join(IMG_DIR, "tenframe.png"), optimize=True)
    print("[draw] tenframe OK", flush=True)


def draw_number_cards():
    """数字卡：卡片框 + 精确定位的黑点（1~6 骰子排布，7~10 两排）。点数 100% 正确。"""
    from PIL import Image, ImageDraw
    os.makedirs(IMG_DIR, exist_ok=True)
    S = 2  # 2x supersample then downscale for antialiasing
    C = 240 * S
    card = (16 * S, 16 * S, 224 * S, 224 * S)
    radius = 34 * S
    border_w = 10 * S
    ink = 0
    # 骰子排布（1~6）
    dice_layouts = {
        1: [(120, 120)],
        2: [(76, 76), (164, 164)],
        3: [(76, 76), (120, 120), (164, 164)],
        4: [(76, 76), (164, 76), (76, 164), (164, 164)],
        5: [(76, 76), (164, 76), (120, 120), (76, 164), (164, 164)],
        6: [(76, 76), (164, 76), (76, 120), (164, 120), (76, 164), (164, 164)],
    }
    # 7~10：两排，每排最多 5 个（十格阵感觉）
    cols5 = [54, 87, 120, 153, 186]
    rows2 = [86, 154]
    for n in range(1, 11):
        im = Image.new("L", (C, C), 255)
        d = ImageDraw.Draw(im)
        # 白色圆角卡片 + 粗黑描边
        d.rounded_rectangle(card, radius=radius, fill=255, outline=ink, width=border_w)
        if n <= 6:
            r = 17 * S
            for (x, y) in dice_layouts[n]:
                d.ellipse([x * S - r, y * S - r, x * S + r, y * S + r], fill=ink)
        else:
            r = 13 * S
            pts = []
            top = min(n, 5)
            for i in range(top):
                pts.append((cols5[i], rows2[0]))
            for i in range(n - 5):
                pts.append((cols5[i], rows2[1]))
            for (x, y) in pts:
                d.ellipse([x * S - r, y * S - r, x * S + r, y * S + r], fill=ink)
        out = im.resize((240, 240), Image.LANCZOS)
        out.save(os.path.join(IMG_DIR, "n%d.png" % n), optimize=True)
        got = count_dots(os.path.join(IMG_DIR, "n%d.png" % n))
        print("[numbers-draw] n%d dots=%d %s" % (n, got, "OK" if got == n else "MISMATCH!"), flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="", help="逗号分隔的 key 列表")
    ap.add_argument("--seed", type=int, default=20261224, help="基础种子")
    ap.add_argument("--force", action="store_true", help="重新生成已存在的图标")
    ap.add_argument("--post-only", action="store_true", help="只用 raw 图重新后处理")
    ap.add_argument("--skip-post", action="store_true", help="只生成 raw 图，不后处理")
    ap.add_argument("--preview", action="store_true", help="完成后生成预览拼图")
    ap.add_argument("--numbers", action="store_true", help="生成 n1..n10 并校验点数")
    ap.add_argument("--numbers-draw", action="store_true", help="用程序精确绘制 n1..n10 点数卡")
    args = ap.parse_args()

    if args.numbers_draw:
        draw_number_cards()
        draw_tenframe()
        if args.preview:
            make_preview(PREVIEW_PATH)
        return 0

    if args.numbers:
        rc = run_numbers(args.seed, args.force)
        if args.preview:
            make_preview(PREVIEW_PATH)
        return rc

    if args.only:
        keys = [k.strip() for k in args.only.split(",") if k.strip()]
        unknown = [k for k in keys if k not in PROMPTS]
        if unknown:
            print("unknown keys:", unknown)
            return 1
    else:
        keys = sorted(PROMPTS.keys())

    os.makedirs(IMG_DIR, exist_ok=True)
    failed = []
    for i, key in enumerate(keys):
        raw = os.path.join(RAW_DIR, key + ".png")
        out = os.path.join(IMG_DIR, key + ".png")
        if args.post_only:
            if os.path.exists(raw):
                postprocess(raw, out, key in NO_TRIM_KEYS)
                print("[post] %s" % key)
            continue
        if os.path.exists(out) and not args.force:
            print("[skip %d/%d] %s (exists)" % (i + 1, len(keys), key))
            continue
        try:
            t0 = time.time()
            seed = args.seed + (sum(ord(c) for c in key) % 1000)
            path, dt = generate_one(key, seed)
            print("[gen %d/%d] %s %.1fs" % (i + 1, len(keys), key, dt), flush=True)
            if not args.skip_post:
                postprocess(path, out, key in NO_TRIM_KEYS)
        except Exception as e:  # keep going; report at the end
            failed.append((key, str(e)))
            print("[FAIL %d/%d] %s: %s" % (i + 1, len(keys), key, e), flush=True)
    if args.preview:
        make_preview(PREVIEW_PATH)
    if failed:
        print("FAILED:", failed)
        return 2
    print("done %d icons" % len(keys))
    return 0


if __name__ == "__main__":
    sys.exit(main())
