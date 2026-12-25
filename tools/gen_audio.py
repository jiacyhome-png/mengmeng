#!/usr/bin/env python3
"""【旧方案/备用】用 macOS 系统 TTS（say）+ LAME 生成离线朗读 mp3，写入 audio/。

当前发布的音色由 tools/gen_audio_qwen.py（本地 ComfyUI + Qwen3-TTS 25 岁亲和女声）生成；
本脚本保留作为无 ComfyUI 环境时的兜底生成工具，任务清单/输出格式与之一致。

内容：
  - 识字（modules/shizi.lua 的 176 题）：每个字生成 "字，首个组词" 的朗读
      key = shizi_<字>        例：audio/shizi_虎.mp3  ← "虎，老虎"
  - 英语（modules/yingyu.lua 的 96 个单词，字母题跳过）：单词英文读音
      key = yingyu_<word>     例：audio/yingyu_cat.mp3 ← "cat"
  - 游戏题干（modules/game.lua 的 83 题）：读出题干，例 game_spot_zi_日 ← "找出「日」"
  - UI 固定语音（夸奖/鼓励/指令）：ui_praise_1、ui_oops_1、ui_read …
  - 看图乐园（modules/qimeng.lua 的 84 题）：读 say/prompt，例 qimeng_animals_1 ← "小猫在哪里？点一点它"

格式：MP3（32 kbps CBR / 22.05 kHz / 单声道），与设备端 gst-launch + mad 解码链匹配。

用法：
  python3 tools/gen_audio.py                  # 生成全部（已存在的跳过）
  python3 tools/gen_audio.py --only shizi     # 只生成识字
  python3 tools/gen_audio.py --force          # 全部重生成
  python3 tools/gen_audio.py --list-voices    # 查看可用中文/英文语音
  python3 tools/gen_audio.py --only shizi --jobs 4 --rate-zh 150

依赖：macOS 的 `say`、`afconvert`，以及 Python 包 `lameenc`（pip install lameenc）、`lupa`。
"""
import argparse
import os
import struct
import subprocess
import sys
import tempfile
import wave
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
PLUGIN_DIR = os.path.dirname(HERE)
AUDIO_DIR = os.path.join(PLUGIN_DIR, "audio")

# 界面固定语音（夸奖 / 鼓励 / 指令），由 mengmeng_quiz_screen 播放
UI_CLIPS = {
    "ui_praise_1": "太棒啦！",
    "ui_praise_2": "哇，真厉害，奖励你小星星！",
    "ui_oops_1": "没关系，再试一次！",
    "ui_read": "听一听，读一读",
    "ui_look": "仔细看一看，找一找",
    "ui_win": "太棒啦，全部完成！",
    "ui_lose": "差一点点，再试一次就成功啦",
}

BITRATE = 32
SAMPLE_RATE = 22050
RATE_ZH = 150
RATE_EN = 130

PREFERRED_ZH = ["Tingting"]
PREFERRED_EN = ["Samantha"]


def list_voices(lang):
    """返回 say -v '?' 中指定 locale（如 zh_CN / en_US）的语音短名列表。"""
    out = subprocess.run(["say", "-v", "?"], capture_output=True, text=True).stdout
    res = []
    for line in out.splitlines():
        head = line.split("#", 1)[0].strip()
        if not head:
            continue
        toks = head.split()
        loc, idx = None, None
        for i, t in enumerate(toks):
            if len(t) == 5 and t[2] == "_" and t[:2].isalpha() and t[3:].isalpha():
                loc, idx = t, i
                break
        if loc != lang:
            continue
        full = " ".join(toks[:idx]) if idx else ""
        short = full.split("(")[0].strip() or full
        if short and short not in res:
            res.append(short)
    return res


def pick_voice(lang, preferred):
    voices = list_voices(lang)
    if not voices:
        return None
    for p in preferred:
        for v in voices:
            if v.lower() == p.lower():
                return v
    # 其次 en_US / zh_CN 的常用清晰语音
    for name in ("Tingting", "Flo", "Sandy", "Samantha", "Alex", "Victoria", "Daniel"):
        for v in voices:
            if v.lower() == name.lower():
                return v
    return voices[0]


def load_modules():
    """用 lupa 读取模块题库（与设备端同一份数据）。"""
    from lupa import LuaRuntime
    lua = LuaRuntime()
    lua.execute('package.path = "%s/?.lua;%s/modules/?.lua;" .. package.path'
                % (PLUGIN_DIR, PLUGIN_DIR))
    lua.execute('shizi = require("shizi"); yingyu = require("yingyu"); game = require("game"); qimeng = require("qimeng")')
    return lua


def build_tasks():
    """返回 [(key, text, lang), ...] 去重后的朗读任务。"""
    lua = load_modules()
    g = lua.globals()
    tasks = []
    seen = set()

    # 识字：字 + 首个组词（例如 "虎，老虎"；多音字按首个组词的读音）
    qs = g.shizi.getQuestions()
    for i in range(1, len(qs) + 1):
        q = qs[i]
        ch = q.prompt
        if not ch or ch in seen:
            continue
        seen.add(ch)
        words = (q.hint or "").split("·")
        first = words[0].strip() if words else ""
        text = (ch + "，" + first) if first else ch
        tasks.append(("shizi_" + ch, text, "zh"))

    # 英语：非字母题的单词读音
    seen_en = set()
    qs = g.yingyu.getQuestions()
    for i in range(1, len(qs) + 1):
        q = qs[i]
        parts = q.id.split(":")
        if len(parts) < 3 or parts[1] in ("letters", "listen"):
            # 字母题不发音；听音选图（listen）复用单词音频（q.audio），不另生成
            continue
        en = parts[2]
        if not en or en in seen_en:
            continue
        seen_en.add(en)
        tasks.append(("yingyu_" + en, en, "en"))

    # 游戏题干（"找出「日」" 等；↔ 读作"和"）
    seen_game = set()
    qs = g.game.getQuestions()
    for i in range(1, len(qs) + 1):
        q = qs[i]
        key = q.audio
        if not key or key in seen_game:
            continue
        seen_game.add(key)
        text = (q.prompt or "").replace("↔", "和")
        tasks.append((key, text, "zh"))

    # 看图乐园（3 岁启蒙图片题，45 题）：读 say 或 prompt
    seen_qm = set()
    qmq = g.qimeng.getQuestions()
    for i in range(1, len(qmq) + 1):
        q = qmq[i]
        key = q.audio
        if not key or key in seen_qm:
            continue
        seen_qm.add(key)
        text = (q.say or q.prompt or "")
        tasks.append((key, text, "zh"))

    # 固定 UI 语音（夸奖/鼓励/指令）
    for key in sorted(UI_CLIPS):
        tasks.append((key, UI_CLIPS[key], "zh"))
    return tasks


def trim_pcm(pcm, threshold=350, pad=700):
    """裁掉首尾静音，前后补一点空白。pcm 为 16-bit 单声道小端。"""
    n = len(pcm) // 2
    if n <= 0:
        return pcm
    frames = struct.unpack("<%dh" % n, pcm)
    i, j = 0, n - 1
    while i < j and abs(frames[i]) < threshold:
        i += 1
    while j > i and abs(frames[j]) < threshold:
        j -= 1
    i = max(0, i - pad)
    j = min(n - 1, j + pad)
    return pcm[i * 2:(j + 1) * 2]


def synthesize(text, voice, rate, out_mp3):
    """say → aiff → wav(22.05k mono) → 裁静音 → LAME mp3。返回 mp3 字节数。"""
    import lameenc
    with tempfile.TemporaryDirectory() as td:
        aiff = os.path.join(td, "a.aiff")
        wav = os.path.join(td, "a.wav")
        subprocess.run(["say", "-v", voice, "-r", str(rate), "-o", aiff, text],
                       check=True, capture_output=True)
        subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@%d" % SAMPLE_RATE,
                        "-c", "1", aiff, wav], check=True, capture_output=True)
        w = wave.open(wav, "rb")
        pcm = w.readframes(w.getnframes())
        w.close()
    pcm = trim_pcm(pcm)
    enc = lameenc.Encoder()
    enc.set_bit_rate(BITRATE)
    enc.set_in_sample_rate(SAMPLE_RATE)
    enc.set_channels(1)
    enc.set_quality(5)
    mp3 = enc.encode(pcm) + enc.flush()
    os.makedirs(os.path.dirname(out_mp3), exist_ok=True)
    tmp = out_mp3 + ".tmp"
    with open(tmp, "wb") as f:
        f.write(mp3)
    os.replace(tmp, out_mp3)
    return len(mp3)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="shizi,yingyu,game,ui,qimeng", help="shizi,yingyu,game,ui,qimeng 的子集")
    ap.add_argument("--force", action="store_true", help="重新生成已存在的文件")
    ap.add_argument("--jobs", type=int, default=4, help="并行任务数")
    ap.add_argument("--rate-zh", type=int, default=RATE_ZH)
    ap.add_argument("--rate-en", type=int, default=RATE_EN)
    ap.add_argument("--voice-zh", default=None)
    ap.add_argument("--voice-en", default=None)
    ap.add_argument("--list-voices", action="store_true")
    args = ap.parse_args()

    if args.list_voices:
        print("zh_CN voices:", list_voices("zh_CN"))
        print("en_US voices:", list_voices("en_US"))
        return 0

    vzh = args.voice_zh or pick_voice("zh_CN", PREFERRED_ZH)
    ven = args.voice_en or pick_voice("en_US", PREFERRED_EN)
    if not vzh or not ven:
        print("找不到可用语音（zh_CN=%s, en_US=%s）" % (vzh, ven))
        return 1
    print("语音：中文=%s (rate %d) · 英文=%s (rate %d)" % (vzh, args.rate_zh, ven, args.rate_en))

    only = {x.strip() for x in args.only.split(",") if x.strip()}
    tasks = [t for t in build_tasks() if t[0].split("_")[0] in only]

    todo = []
    for key, text, lang in tasks:
        out = os.path.join(AUDIO_DIR, key + ".mp3")
        if os.path.exists(out) and not args.force:
            continue
        todo.append((key, text, lang, out))
    print("任务：%d 个（总 %d，已存在跳过 %d）" % (len(todo), len(tasks), len(tasks) - len(todo)))
    if not todo:
        return 0

    failed = []
    done = [0]

    def work(item):
        key, text, lang, out = item
        try:
            n = synthesize(text, vzh if lang == "zh" else ven,
                           args.rate_zh if lang == "zh" else args.rate_en, out)
            done[0] += 1
            if done[0] % 20 == 0 or done[0] == len(todo):
                print("  [%d/%d] %s (%.1f KB)" % (done[0], len(todo), key, n / 1024.0), flush=True)
        except Exception as e:  # noqa: BLE001
            failed.append((key, str(e)))

    with ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        list(pool.map(work, todo))

    files = sorted(f for f in os.listdir(AUDIO_DIR) if f.endswith(".mp3"))
    total = sum(os.path.getsize(os.path.join(AUDIO_DIR, f)) for f in files)
    print("完成：audio/ 共 %d 个 mp3，合计 %.0f KB" % (len(files), total / 1024.0))
    if failed:
        print("失败：", failed[:10])
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
