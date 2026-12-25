#!/usr/bin/env python3
"""用本地 ComfyUI 的 Qwen3-TTS 重新生成全部朗读 mp3（25 岁亲和女声）。

与 tools/gen_audio.py（macOS say）共用同一份任务清单 build_tasks() 与输出路径/格式：
  - 中文（识字 / 游戏 / 看图乐园 / UI 固定语音）→ Qwen3-TTS CustomVoice 预设音色 Serena，
    指令「温柔亲切、有亲和力的语气，像幼儿园老师对三岁小朋友说话，吐字清晰自然，语速适中」；
    再统一用 AVAudioUnitTimePitch 变速 ×0.88（保持音高，约慢 13%）——与试听确认的
    「找出字母 A」同一条音色/语速。
  - 英文单词（英语 96 词，含「听一听找图片」复用的音频）→ VoiceClone，
    参考音色为 tools/voice_refs/en_teacher_ref.flac（由 VoiceDesign 设计的
    25 岁美式英语女教师音色），保证 96 个单词音色一致、发音标准（不变速）。

质量检查（默认开启）：
  - 时长 / 停顿 / 语音段检查：识字要求「单字 + 词组」两段以上、单字时长 ≤0.8s，
    并把字词间停顿统一收紧到 0.32s；其他中文短句检查异常时长与长停顿。
  - Whisper 回读（tools/audio_qc_whisper.py，Whisper small）：识别文本转拼音后与预期
    比较，字数不一致或拼音相似度过低（多字/漏字/读错）则换 seed 重试（最多 --max-tries 次）。

输出：audio/<key>.mp3（MP3 32 kbps CBR / 22.05 kHz / 单声道，裁掉首尾静音），
与设备端 gst-launch + mad 解码链匹配。

前置：本地 ComfyUI 已启动（默认 http://127.0.0.1:8188），已装 qwen3-tts-comfyui
节点与 Qwen3-TTS-12Hz-1.7B-CustomVoice / VoiceDesign 模型；本机有 afconvert、swiftc、
lameenc；Whisper small 模型在 ~/ComfyUI-Shared/models/whisper-small（可用 --no-asr 关闭质检）。

用法：
  python3 tools/gen_audio_qwen.py                       # 生成全部（已存在的跳过，可断点续跑）
  python3 tools/gen_audio_qwen.py --force               # 全部重生成
  python3 tools/gen_audio_qwen.py --only yingyu         # 只生成英语单词
  python3 tools/gen_audio_qwen.py --keys shizi_虎,yingyu_cat
  python3 tools/gen_audio_qwen.py --only shizi --limit 3 --force   # 先试听 3 条
  python3 tools/gen_audio_qwen.py --dry-run             # 只列出任务，不合成
"""
import argparse
import array
import json
import os
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
import urllib.request
import uuid
import zlib
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
PLUGIN_DIR = os.path.dirname(HERE)
AUDIO_DIR = os.path.join(PLUGIN_DIR, "audio")
sys.path.insert(0, HERE)

from gen_audio import BITRATE, SAMPLE_RATE, build_tasks, trim_pcm  # noqa: E402

# ---- 音色配置 -------------------------------------------------------------
ZH_SPEAKER = "Serena"
# 全部中文统一用这一条指令（= 试听里「找出字母 A」那条的音色/语气）。
# 注：不在指令里写"语速稍慢"（实测会拖到 2.6s+ 且偶尔多出语气音节）；
# 统一的速度微调用后期变速（TEMPO_ZH，保持音高不变调，默认 0.88 ≈ 慢 13%）。
ZH_INSTRUCT = (
    "用温柔亲切、有亲和力的语气，像幼儿园老师对三岁小朋友说话，吐字清晰自然，语速适中。"
)
TEMPO_ZH = 0.88  # 中文统一慢一点点（1.0 = 不变速）
STRETCH_SWIFT = os.path.join(HERE, "tempo_stretch.swift")
STRETCH_BIN = "/tmp/mengmeng_tempo_stretch"
EN_REF_FILE = os.path.join(HERE, "voice_refs", "en_teacher_ref.flac")
EN_REF_NAME = "mm_en_teacher_ref.flac"  # 复制到 ComfyUI input 目录后的文件名
EN_REF_TEXT = "Cat. Apple. Good job!"
EN_INSTRUCT = (
    "Speak in clear, natural American English with a warm, gentle, friendly tone, "
    "slowly, like a kindergarten teacher talking to a three-year-old."
)

MODEL_CHOICE = "1.7B"
DEVICE = "mps"
PRECISION = "bf16"

DEFAULT_API = "http://127.0.0.1:8188"
DEFAULT_INPUT_DIR = "/Users/jiachengyu/ComfyUI-Shared/input"
DEFAULT_OUTPUT_DIR = "/Users/jiachengyu/ComfyUI-Shared/output"


# ---- 极简 ComfyUI HTTP 客户端 --------------------------------------------
class Comfy:
    def __init__(self, api=DEFAULT_API):
        self.api = api.rstrip("/")
        self.client_id = str(uuid.uuid4())

    def _get(self, path):
        with urllib.request.urlopen(self.api + path, timeout=60) as r:
            return r.read()

    def system_stats(self):
        return json.loads(self._get("/system_stats"))

    def submit(self, workflow):
        body = json.dumps({"prompt": workflow, "client_id": self.client_id}).encode()
        req = urllib.request.Request(self.api + "/prompt", data=body,
                                     headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.loads(r.read())

    def wait(self, prompt_id, timeout=300):
        t0 = time.time()
        while time.time() - t0 < timeout:
            with urllib.request.urlopen(self.api + "/history/" + prompt_id, timeout=60) as r:
                h = json.loads(r.read())
            if prompt_id in h:
                entry = h[prompt_id]
                st = entry.get("status", {})
                if st.get("status_str") != "success":
                    raise RuntimeError("ComfyUI 执行失败：%s"
                                       % json.dumps(st.get("messages", []), ensure_ascii=False)[:800])
                return entry
            time.sleep(0.5)
        raise TimeoutError("生成超时（%ds）：%s" % (timeout, prompt_id))

    def fetch(self, filename, subfolder="", kind="output"):
        q = urllib.parse.urlencode({"filename": filename, "subfolder": subfolder, "type": kind})
        return self._get("/view?" + q)


# ---- 工作流构造 -----------------------------------------------------------
def seed_for(key):
    """每个 key 固定 seed：结果可复现，且避免不同 key 撞 ComfyUI 缓存。"""
    return zlib.crc32(key.encode("utf-8")) % 1000000


def zh_workflow(text, seed, save_prefix, instruct=None):
    return {
        "1": {"class_type": "FB_Qwen3TTSCustomVoice", "inputs": {
            "text": text,
            "speaker": ZH_SPEAKER,
            "model_choice": MODEL_CHOICE,
            "device": DEVICE,
            "precision": PRECISION,
            "language": "Chinese",
            "instruct": instruct or ZH_INSTRUCT,
            "seed": seed,
        }},
        "2": {"class_type": "SaveAudio", "inputs": {
            "audio": ["1", 0], "filename_prefix": save_prefix,
        }},
    }


def en_workflow(text, seed, save_prefix, ref_name=EN_REF_NAME):
    return {
        "1": {"class_type": "LoadAudio", "inputs": {"audio": ref_name}},
        "2": {"class_type": "FB_Qwen3TTSVoiceClone", "inputs": {
            "target_text": text,
            "ref_audio": ["1", 0],
            "ref_text": EN_REF_TEXT,
            "model_choice": MODEL_CHOICE,
            "device": DEVICE,
            "precision": PRECISION,
            "language": "English",
            "instruct": EN_INSTRUCT,
            "seed": seed,
        }},
        "3": {"class_type": "SaveAudio", "inputs": {
            "audio": ["2", 0], "filename_prefix": save_prefix,
        }},
    }


# ---- 音频转换 -------------------------------------------------------------
def decode_to_pcm(flac_bytes, tmpdir):
    """flac（24 kHz）→ WAV（22.05 kHz / 16-bit / 单声道）→ PCM bytes。"""
    src = os.path.join(tmpdir, "in.flac")
    dst = os.path.join(tmpdir, "out.wav")
    with open(src, "wb") as f:
        f.write(flac_bytes)
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@%d" % SAMPLE_RATE,
                    "-c", "1", src, dst], check=True, capture_output=True)
    return wav_to_pcm(open(dst, "rb").read())


def wav_to_pcm(raw):
    """从 WAV 字节里取出 PCM data 块（兼容 WAVE_FORMAT_EXTENSIBLE）。"""
    pos = 12
    while pos + 8 <= len(raw):
        cid = raw[pos:pos + 4]
        size = struct.unpack("<I", raw[pos + 4:pos + 8])[0]
        if cid == b"data":
            return raw[pos + 8:pos + 8 + size]
        pos += 8 + size + (size & 1)
    raise RuntimeError("WAV 缺少 data 块")


def _wav_header(n_samples, sr=SAMPLE_RATE):
    """生成 44 字节标准 RIFF/WAVE 头（16-bit 单声道）。"""
    data_size = n_samples * 2
    return (b"RIFF" + struct.pack("<I", 36 + data_size) + b"WAVE"
            + b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, sr, sr * 2, 2, 16)
            + b"data" + struct.pack("<I", data_size))


def build_stretch_tool():
    """编译 tempo_stretch.swift（一次编译，结果缓存到 /tmp）。返回可执行文件路径或 None。"""
    if not os.path.exists(STRETCH_SWIFT):
        return None
    if os.path.exists(STRETCH_BIN):
        if os.path.getmtime(STRETCH_BIN) >= os.path.getmtime(STRETCH_SWIFT):
            return STRETCH_BIN
    r = subprocess.run(["swiftc", "-O", "-o", STRETCH_BIN, STRETCH_SWIFT],
                       capture_output=True, text=True)
    if r.returncode != 0:
        print("编译 tempo_stretch 失败：%s" % r.stderr[:400])
        return None
    return STRETCH_BIN


def stretch_pcm(pcm, tempo, tool):
    """把 22.05 kHz 16-bit 单声道 PCM 变速到 tempo 倍速（保持音高）。返回新 PCM。"""
    if abs(tempo - 1.0) < 1e-3 or not tool:
        return pcm
    with tempfile.TemporaryDirectory() as td:
        src = os.path.join(td, "in.wav")
        dst = os.path.join(td, "out.wav")
        dst16 = os.path.join(td, "out16.wav")
        with open(src, "wb") as f:
            f.write(_wav_header(len(pcm) // 2) + pcm)
        r = subprocess.run([tool, src, dst, "%.4f" % tempo],
                           capture_output=True, text=True, timeout=120)
        if r.returncode != 0 or not os.path.exists(dst):
            raise RuntimeError("tempo_stretch 失败：%s" % (r.stdout + r.stderr)[:300])
        subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@%d" % SAMPLE_RATE,
                        "-c", "1", dst, dst16], check=True, capture_output=True)
        return wav_to_pcm(open(dst16, "rb").read())


def pcm_to_mp3(pcm):
    import lameenc
    pcm = trim_pcm(pcm)
    enc = lameenc.Encoder()
    enc.set_bit_rate(BITRATE)
    enc.set_in_sample_rate(SAMPLE_RATE)
    enc.set_channels(1)
    enc.set_quality(5)
    return enc.encode(pcm) + enc.flush()


def write_atomic(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, path)


# ---- 质量检查（避免多余语气音节 / 异常长停顿） ----------------------------
AMP_THRESHOLD = 400
FRAME_SEC = 0.01
SEED_STEP = 7919
SHIZI_PAUSE_TARGET = 0.32   # 识字「字，词」之间统一缩短到的停顿时长（秒，变速后）

# ASR 质检（Whisper small，在 ComfyUI 的 venv 里跑）：防止 TTS 偶发多字/漏字
ASR_PYTHON = "/Users/jiachengyu/ComfyUI-Installs/ComfyUI/ComfyUI/.venv/bin/python3"
ASR_WORKER = os.path.join(HERE, "audio_qc_whisper.py")
ASR_SKIP_PREFIXES = ("game_spot_letter_", "game_spot_multi_A_", "game_match_en_")
ASR_SIM_LOOSE = 0.60   # 识别出的字数与预期一致时（允许同音字/啦了差异）
ASR_SIM_STRICT = 0.90  # 字数不一致时必须非常接近（防止多字/漏字）


class AsrClient:
    """常驻 whisper worker 子进程；线程安全地逐条请求质检。不可用时静默降级（返回 None）。"""

    def __init__(self, python_bin=None, worker=None):
        self.python_bin = python_bin or ASR_PYTHON
        self.worker = worker or ASR_WORKER
        self.proc = None
        self.lock = threading.Lock()
        self.ready = False
        if not (os.path.exists(self.python_bin) and os.path.exists(self.worker)):
            return
        try:
            self.proc = subprocess.Popen(
                [self.python_bin, self.worker],
                stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL, text=True, bufsize=1)
            line = self.proc.stdout.readline()
            info = json.loads(line) if line else {}
            self.ready = bool(info.get("ready"))
            self.model = info.get("model") or os.path.dirname(self.worker)
        except Exception:  # noqa: BLE001
            self.ready = False
            self.proc = None

    def check(self, key, path, text, lang):
        if not self.ready or self.proc is None:
            return None
        if key.startswith(ASR_SKIP_PREFIXES):
            return None
        with self.lock:
            try:
                self.proc.stdin.write(json.dumps(
                    {"id": key, "path": path, "text": text, "lang": lang},
                    ensure_ascii=False) + "\n")
                self.proc.stdin.flush()
                line = self.proc.stdout.readline()
                if not line:
                    self.ready = False
                    return None
                r = json.loads(line)
                if "error" in r:
                    return None
                return r
            except Exception:  # noqa: BLE001
                self.ready = False
                return None

    def close(self):
        self.ready = False
        if self.proc is not None:
            try:
                self.proc.stdin.close()
                self.proc.terminate()
            except Exception:  # noqa: BLE001
                pass
            self.proc = None


def analyze_pcm(pcm, sr=SAMPLE_RATE):
    """统计语音时长、内部停顿与语音段。

    返回 {'dur': 秒, 'max_gap': 最长内部停顿(>=0.15s), 'groups': [(起,止), ...]}。
    groups 把间隔 <0.12s 的语音合并为同一段。
    """
    a = array.array("h")
    a.frombytes(pcm)
    dur = len(a) / float(sr)
    fl = int(FRAME_SEC * sr)
    voiced = []
    for i in range(len(a) // fl):
        seg = a[i * fl:(i + 1) * fl]
        voiced.append(bool(seg) and max(abs(x) for x in seg) > AMP_THRESHOLD)
    runs = []
    if voiced:
        cur = voiced[0]
        st = 0
        for i, v in enumerate(voiced[1:], 1):
            if v != cur:
                if cur:
                    runs.append([st * FRAME_SEC, i * FRAME_SEC])
                cur = v
                st = i
        if cur:
            runs.append([st * FRAME_SEC, len(voiced) * FRAME_SEC])
    groups = []
    for s0, e0 in runs:
        if groups and s0 - groups[-1][1] < 0.12:
            groups[-1][1] = e0
        else:
            groups.append([s0, e0])
    gaps = [groups[i + 1][0] - groups[i][1] for i in range(len(groups) - 1)]
    gaps = [g for g in gaps if g >= 0.15]
    return {"dur": dur, "max_gap": max(gaps) if gaps else 0.0,
            "groups": [tuple(g) for g in groups]}


def normalize_shizi_pauses(pcm, target=SHIZI_PAUSE_TARGET, sr=SAMPLE_RATE):
    """识字「字，词」：把所有语音段之间的停顿缩短到不超过 target 秒。

    只切掉多余的静音，不改语音本身（多音字仍靠「字，词」同一句上下文定读音）。
    例：「虎，老虎」字与词之间统一 0.32s；「火，火车」词内的长停顿也会被收紧。
    """
    info = analyze_pcm(pcm, sr)
    gs = info["groups"]
    if len(gs) < 2:
        return pcm
    dur = len(pcm) / 2.0 / sr
    pieces = []
    keep_from = 0.0
    for i in range(len(gs) - 1):
        gap = gs[i + 1][0] - gs[i][1]
        if gap > target + 0.02:
            pieces.append((keep_from, gs[i][1] + target))
            keep_from = gs[i + 1][0]
    pieces.append((keep_from, dur))
    out = bytearray()
    for s0, e0 in pieces:
        a = max(0, int(round(s0 * sr)) * 2)
        b = min(len(pcm), int(round(e0 * sr)) * 2)
        if b > a:
            out += pcm[a:b]
    return bytes(out)


def text_units(text):
    """估算朗读长度：汉字 1 个，英文/数字词 1 个。"""
    import re
    return len(re.findall(r"[\u4e00-\u9fff]", text)) + len(re.findall(r"[A-Za-z0-9]+", text))


def spoken_count(text):
    """数「读出来的字/词」个数：汉字 1 个、英文词 1 个、数字串 1 个（忽略标点）。"""
    import re
    t = (text or "").replace("↔", "和")
    return (len(re.findall(r"[\u4e00-\u9fff]", t))
            + len(re.findall(r"[A-Za-z]+", t)) + len(re.findall(r"\d+", t)))


def quality_check(key, text, lang, info, asr=None):
    """返回 (ok, score, reasons)。

    score 越小越自然；ok=False 时用下一个 seed 重试；全部不达标时取 score 最小者。
    判定依据（由实测标定）：
      - 时长：识字约 0.9–2.8s；其他中文短句 0.65s–(0.5*字数+1.2)s；英文词 0.22–2.2s。
      - 停顿：中文 ≤0.95s；英文 ≤0.35s。
      - 识字：至少两段语音（单字 + 词组），且第一段（单字）≤0.80s（过长常意味着多读了语气字）。
      - ASR（可用时）：识别字数与预期一致且拼音相似度 ≥0.60，或相似度 ≥0.90；
        否则判定读错/多字/漏字，换 seed 重试。
    """
    dur = info["dur"]
    gap = info["max_gap"]
    groups = info.get("groups", [])
    reasons = []
    if lang == "en":
        hi, lo, gap_hi = 2.2, 0.22, 0.35
    elif key.startswith("shizi_"):
        hi, lo, gap_hi = 2.8, 0.9, 0.9
    else:
        n = max(1, text_units(text))
        hi = max(2.8, 0.50 * n + 1.2)
        lo = 0.65
        gap_hi = 0.95
    score = 0.0
    if dur > hi:
        reasons.append("too long %.2fs > %.2fs" % (dur, hi))
        score += (dur - hi) * 2
    if dur < lo:
        reasons.append("too short %.2fs < %.2fs" % (dur, lo))
        score += (lo - dur) * 2
    if gap > gap_hi:
        reasons.append("pause %.2fs > %.2fs" % (gap, gap_hi))
        score += (gap - gap_hi) * 3
    if key.startswith("shizi_"):
        if len(groups) < 2:
            reasons.append("no pause between char and word")
            score += 1.5
        else:
            g1 = groups[0][1] - groups[0][0]
            if g1 > 0.80:
                reasons.append("first char too long %.2fs" % g1)
                score += (g1 - 0.72) * 4
            if len(groups) > 4:
                reasons.append("too many voiced segments %d" % len(groups))
                score += 0.4 * (len(groups) - 4)
    if asr is not None:
        sim = float(asr.get("sim", 0.0))
        got = asr.get("got", "")
        ne, ng = spoken_count(text), spoken_count(got)
        # 英文单个词：Whisper 常把词写成同音词/数字（two→2、eye→I），字数一致即视为读对；
        # 中文：3 个字以内的短词允许同音字（0.60），长句要求更高（0.75）；字数不一致则要 ≥0.90。
        if lang == "en":
            loose = 0.0
        else:
            loose = ASR_SIM_LOOSE if ne <= 3 else 0.75
        asr_ok = (ne > 0 and ng == ne and sim >= loose) or sim >= ASR_SIM_STRICT
        if not asr_ok:
            reasons.append("asr mismatch sim=%.2f exp=%d got=%d '%s'"
                           % (sim, ne, ng, got[:24]))
            score += max(0.0, ASR_SIM_STRICT - sim) * 6 + 0.5 * abs(ng - ne)
    return (len(reasons) == 0), score, reasons


def synthesize_once(comfy, key, text, lang, seed, save_prefix, timeout,
                    tempo=1.0, stretch_tool=None, asr_client=None):
    if lang == "en":
        wf = en_workflow(text, seed, save_prefix)
        out_node = "3"
    else:
        wf = zh_workflow(text, seed, save_prefix)
        out_node = "2"
    r = comfy.submit(wf)
    if "prompt_id" not in r:
        raise RuntimeError("提交失败：%s" % json.dumps(r, ensure_ascii=False)[:500])
    entry = comfy.wait(r["prompt_id"], timeout=timeout)
    audio = entry.get("outputs", {}).get(out_node, {}).get("audio", [])
    if not audio:
        raise RuntimeError("没有音频输出：%s" % json.dumps(entry.get("outputs", {}), ensure_ascii=False)[:400])
    fn = audio[0]
    flac = comfy.fetch(fn["filename"], fn.get("subfolder", ""), fn.get("type", "output"))
    with tempfile.TemporaryDirectory() as td:
        pcm = decode_to_pcm(flac, td)
    if lang != "en":
        pcm = stretch_pcm(pcm, tempo, stretch_tool)
    if key.startswith("shizi_"):
        pcm = normalize_shizi_pauses(pcm)
    trimmed = trim_pcm(pcm)
    info = analyze_pcm(trimmed)
    mp3 = pcm_to_mp3(pcm)  # 内部再 trim 一次，结果等价
    asr = None
    if asr_client is not None:
        with tempfile.TemporaryDirectory() as td:
            tmp = os.path.join(td, "c.mp3")
            with open(tmp, "wb") as f:
                f.write(mp3)
            asr = asr_client.check(key, tmp, text, lang)
    return mp3, fn, info, asr


def synthesize(comfy, key, text, lang, save_prefix, timeout, max_tries=5,
               tempo=1.0, stretch_tool=None, asr_client=None):
    """生成单条；质量不达标时换 seed 重试，返回 (mp3, fn, info, tries, reasons, asr)。"""
    base = seed_for(key)
    best = None
    last_reasons = []
    last_err = None
    for attempt in range(max(1, max_tries)):
        seed = (base + attempt * SEED_STEP) % 1000000
        try:
            mp3, fn, info, asr = synthesize_once(
                comfy, key, text, lang, seed, save_prefix + "_t%d" % attempt,
                timeout, tempo=tempo, stretch_tool=stretch_tool, asr_client=asr_client)
        except Exception as e:  # noqa: BLE001
            last_err = str(e)[:300]
            continue
        ok, score, reasons = quality_check(key, text, lang, info, asr)
        if best is None or score < best[0]:
            best = (score, mp3, fn, info, attempt + 1, reasons, asr)
        if ok:
            return mp3, fn, info, attempt + 1, [], asr
        last_reasons = reasons
    if best is None:
        raise RuntimeError("生成失败：%s" % (last_err or "未知错误"))
    _, mp3, fn, info, tries, reasons, asr = best
    return mp3, fn, info, tries, reasons or last_reasons, asr


def ensure_ref(input_dir):
    """把英文参考音色复制到 ComfyUI input 目录（已存在且大小一致则跳过）。"""
    if not os.path.exists(EN_REF_FILE):
        raise RuntimeError("缺少英文参考音色：%s" % EN_REF_FILE)
    os.makedirs(input_dir, exist_ok=True)
    dst = os.path.join(input_dir, EN_REF_NAME)
    src_size = os.path.getsize(EN_REF_FILE)
    if (not os.path.exists(dst)) or os.path.getsize(dst) != src_size:
        with open(EN_REF_FILE, "rb") as f:
            data = f.read()
        with open(dst, "wb") as f:
            f.write(data)
    return dst


def main():
    ap = argparse.ArgumentParser(description="用本地 ComfyUI Qwen3-TTS 生成朗读 mp3")
    ap.add_argument("--only", default="shizi,yingyu,game,ui,qimeng",
                    help="类别子集：shizi,yingyu,game,ui,qimeng")
    ap.add_argument("--keys", default="", help="只生成指定 key（逗号分隔）")
    ap.add_argument("--force", action="store_true", help="重新生成已存在的文件")
    ap.add_argument("--limit", type=int, default=0, help="只处理前 N 条（试听用）")
    ap.add_argument("--jobs", type=int, default=2, help="并行提交数（ComfyUI 串行推理，2 即可）")
    ap.add_argument("--out-dir", default=AUDIO_DIR, help="输出目录（默认 audio/）")
    ap.add_argument("--api", default=DEFAULT_API, help="ComfyUI 地址")
    ap.add_argument("--input-dir", default=DEFAULT_INPUT_DIR, help="ComfyUI input 目录")
    ap.add_argument("--output-dir", default=DEFAULT_OUTPUT_DIR, help="ComfyUI output 目录（清理中间 flac 用）")
    ap.add_argument("--keep-flac", action="store_true", help="保留 ComfyUI 输出目录里的中间 flac")
    ap.add_argument("--timeout", type=int, default=300, help="单条生成超时（秒）")
    ap.add_argument("--max-tries", type=int, default=5, help="质量不达标时换 seed 重试次数")
    ap.add_argument("--tempo", type=float, default=TEMPO_ZH,
                    help="中文整体变速倍率（<1 变慢，保持音高；1.0 不变速；默认 0.88）")
    ap.add_argument("--no-asr", action="store_true", help="关闭 Whisper 回读质检（只做时长/停顿检查）")
    ap.add_argument("--asr-python", default=ASR_PYTHON,
                    help="运行 audio_qc_whisper.py 的 Python（需装 transformers/torch/pypinyin）")
    ap.add_argument("--dry-run", action="store_true", help="只列出任务，不合成")
    args = ap.parse_args()

    only = {x.strip() for x in args.only.split(",") if x.strip()}
    key_filter = {x.strip() for x in args.keys.split(",") if x.strip()}
    tasks = build_tasks()
    if key_filter:
        tasks = [t for t in tasks if t[0] in key_filter]
    else:
        tasks = [t for t in tasks if t[0].split("_")[0] in only]

    todo = []
    for key, text, lang in tasks:
        out = os.path.join(args.out_dir, key + ".mp3")
        if os.path.exists(out) and not args.force:
            continue
        todo.append((key, text, lang, out))
    if args.limit > 0:
        todo = todo[:args.limit]
    print("任务：%d 个（匹配 %d，待生成 %d）" % (len(todo), len(tasks), len(todo)), flush=True)
    if args.dry_run or not todo:
        for key, text, lang, out in todo[:10]:
            print("  ", key, "|", lang, "|", text)
        return 0

    comfy = Comfy(args.api)
    try:
        stats = comfy.system_stats()
        print("ComfyUI %s 在线" % stats.get("system", {}).get("comfyui_version", "?"), flush=True)
    except Exception as e:  # noqa: BLE001
        print("连不上 ComfyUI（%s）：%s" % (args.api, e))
        return 1
    ensure_ref(args.input_dir)
    stretch_tool = None
    if abs(args.tempo - 1.0) > 1e-3:
        stretch_tool = build_stretch_tool()
        if not stretch_tool:
            print("警告：无法编译 tempo_stretch，中文将不变速（tempo=1.0）", flush=True)
            args.tempo = 1.0
    run_tag = time.strftime("%m%d-%H%M%S") + "-%d" % os.getpid()
    asr_client = None
    if args.no_asr:
        print("质检：已关闭 ASR（仅时长/停顿检查）", flush=True)
    else:
        asr_client = AsrClient(python_bin=args.asr_python)
        if asr_client.ready:
            print("质检：Whisper 已就绪（%s）" % getattr(asr_client, "model", ""), flush=True)
        else:
            print("警告：Whisper 质检不可用，只做时长/停顿检查", flush=True)
    print("中文音色：%s（CustomVoice，语速×%.2f）· 英文音色：%s（VoiceClone）"
          % (ZH_SPEAKER, args.tempo, os.path.basename(EN_REF_FILE)), flush=True)

    failed = []
    qc_warn = []
    asr_soft = []
    retried = [0]
    done = [0]
    lock = __import__("threading").Lock()
    total = len(todo)
    t_start = time.time()

    def work(item):
        key, text, lang, out = item
        try:
            mp3, fn, info, tries, reasons, asr = synthesize(
                comfy, key, text, lang, "mengmeng_qwen/" + run_tag + "/" + key,
                args.timeout, max_tries=args.max_tries,
                tempo=args.tempo, stretch_tool=stretch_tool,
                asr_client=asr_client)
            write_atomic(out, mp3)
            if not args.keep_flac:
                sub = fn.get("subfolder", "")
                p = os.path.join(args.output_dir, sub, fn["filename"])
                try:
                    if os.path.isfile(p):
                        os.remove(p)
                except OSError:
                    pass
            with lock:
                retried[0] += max(0, tries - 1)
                if reasons:
                    qc_warn.append((key, reasons))
                if asr is not None and asr.get("sim", 1.0) < 0.9:
                    asr_soft.append((key, round(asr.get("sim", 0.0), 2), asr.get("got", "")[:24]))
                done[0] += 1
                if done[0] % 10 == 0 or done[0] == total:
                    el = time.time() - t_start
                    print("  [%d/%d] %s (%.1f KB, %.2fs, 试%d次) %.0fs 已用"
                          % (done[0], total, key, len(mp3) / 1024.0, info["dur"],
                             tries, el), flush=True)
        except Exception as e:  # noqa: BLE001
            with lock:
                failed.append((key, str(e)[:300]))
                print("  [失败] %s: %s" % (key, str(e)[:200]), flush=True)

    with ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        list(pool.map(work, todo))

    files = sorted(f for f in os.listdir(args.out_dir) if f.endswith(".mp3"))
    total_bytes = sum(os.path.getsize(os.path.join(args.out_dir, f)) for f in files)
    print("完成：%s 共 %d 个 mp3，合计 %.0f KB，耗时 %.1f 分钟（重试 %d 次）"
          % (args.out_dir, len(files), total_bytes / 1024.0,
             (time.time() - t_start) / 60.0, retried[0]))
    if qc_warn:
        print("质量提示 %d 条（多次重试仍不理想，建议试听）：%s"
              % (len(qc_warn), qc_warn[:15]))
    if asr_soft:
        print("ASR 低相似度 %d 条（同音字等，供参考）：%s"
              % (len(asr_soft), asr_soft[:15]))
    if asr_client is not None:
        asr_client.close()
    if failed:
        print("失败 %d 条：" % len(failed), failed[:10])
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
