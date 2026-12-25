#!/usr/bin/env python3
"""朗读音频 ASR 质检 worker（配合 tools/gen_audio_qwen.py 使用）。

用途：合成后用语音识别回读一遍，确认「读出来的字」和预期文本一致，
防止 TTS 偶发多出语气音节（如「天啊天空」）、漏字或读错。

实现：本地 Whisper small（transformers pipeline，hf-mirror 下载到
~/ComfyUI-Shared/models/whisper-small），中文/英文都转成拼音/小写词后
用 LCS 相似度比较（同音字不扣分，多字/漏字会扣分）。

通信协议（stdin/stdout 每行一个 JSON）：
  输入:  {"id": "shizi_虎", "path": "/tmp/x.mp3", "text": "虎，老虎", "lang": "zh"}
  输出:  {"id": "shizi_虎", "sim": 0.95, "got": "虎老虎"}
首次就绪时输出一行 {"ready": true, "model": "..."}。

运行解释器需要：transformers、torch、numpy、pypinyin、afconvert（macOS 自带）。
gen_audio_qwen.py 会用 --asr-python 指定的解释器启动它（默认 ComfyUI 的 venv python）。
"""
import json
import os
import re
import struct
import subprocess
import sys

MODEL_DIR = os.environ.get(
    "MM_WHISPER_MODEL_DIR",
    "/Users/jiachengyu/ComfyUI-Shared/models/whisper-small",
)

DIGITS = {
    "0": "零", "1": "一", "2": "二", "3": "三", "4": "四",
    "5": "五", "6": "六", "7": "七", "8": "八", "9": "九", "10": "十",
}


def _digit_to_cn(s):
    if s in DIGITS:
        return DIGITS[s]
    n = int(s)
    if n < 10:
        return DIGITS[str(n)]
    if n < 20:
        return "十" + (DIGITS[str(n % 10)] if n % 10 else "")
    if n < 100:
        t, o = divmod(n, 10)
        return DIGITS[str(t)] + "十" + (DIGITS[str(o)] if o else "")
    return s


def normalize_text(text):
    """↔→和；数字转中文读法；去掉空白。"""
    t = (text or "").replace("↔", "和")
    t = re.sub(r"\d+", lambda m: _digit_to_cn(m.group(0)), t)
    return t


def tokens(text):
    """把文本转成比较单位：汉字→无声调拼音，英文/数字→小写词。"""
    from pypinyin import lazy_pinyin
    t = normalize_text(text)
    out = []
    for tok in re.findall(r"[\u4e00-\u9fff]+|[A-Za-z]+", t):
        if tok[0].isascii():
            out.append(tok.lower())
        else:
            for ch in tok:
                py = lazy_pinyin(ch)
                if py:
                    out.append(py[0])
    return out


def similarity(expected, got):
    """LCS 相似度（0–1）：2*LCS/(n+m)。"""
    a, b = tokens(expected), tokens(got)
    n, m = len(a), len(b)
    if n == 0 or m == 0:
        return 0.0, a, b
    dp = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n):
        ai = a[i]
        row, prev = dp[i + 1], dp[i]
        for j in range(m):
            if ai == b[j]:
                row[j + 1] = prev[j] + 1
            else:
                row[j + 1] = row[j] if row[j] >= prev[j + 1] else prev[j + 1]
    lcs = dp[n][m]
    return 2.0 * lcs / (n + m), a, b


def load_audio_16k(path):
    """用 afconvert 转 16 kHz 单声道 16-bit WAV 再读成 float32 数组。"""
    import numpy as np
    wav = "/tmp/mm_qc_%d.wav" % os.getpid()
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1",
                    path, wav], check=True, capture_output=True)
    raw = open(wav, "rb").read()
    try:
        os.remove(wav)
    except OSError:
        pass
    pos = 12
    pcm = None
    while pos + 8 <= len(raw):
        cid = raw[pos:pos + 4]
        size = struct.unpack("<I", raw[pos + 4:pos + 8])[0]
        if cid == b"data":
            pcm = raw[pos + 8:pos + 8 + size]
            break
        pos += 8 + size + (size & 1)
    if pcm is None:
        raise RuntimeError("WAV 缺少 data 块")
    return np.frombuffer(pcm, dtype=np.int16).astype(np.float32) / 32768.0


def main():
    if not os.path.isdir(MODEL_DIR):
        print(json.dumps({"ready": False, "error": "缺少模型目录 %s" % MODEL_DIR}),
              flush=True)
        return 1
    from transformers import pipeline
    asr = pipeline("automatic-speech-recognition", model=MODEL_DIR, device=-1)
    print(json.dumps({"ready": True, "model": MODEL_DIR}), flush=True)
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        req = json.loads(line)
        rid = req.get("id")
        try:
            audio = load_audio_16k(req["path"])
            lang = "en" if req.get("lang") == "en" else "zh"
            res = asr(audio, generate_kwargs={
                "language": lang, "task": "transcribe",
                "max_new_tokens": 64, "repetition_penalty": 1.2,
                "no_repeat_ngram_size": 3,
            })
            got = (res.get("text") if isinstance(res, dict) else str(res)) or ""
            sim, exp_tok, got_tok = similarity(req.get("text", ""), got)
            out = {"id": rid, "sim": round(float(sim), 3), "got": got.strip()}
        except Exception as e:  # noqa: BLE001
            out = {"id": rid, "error": str(e)[:300]}
        print(json.dumps(out, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    sys.exit(main())
