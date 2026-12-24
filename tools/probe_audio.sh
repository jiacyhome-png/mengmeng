#!/bin/sh
# 小小启蒙家 — Kindle 音频管线探测脚本（方案一：gst-launch-0.10 + mixersink）
#
# 只读探测，不安装/不修改任何东西。在越狱 Kindle 上（SSH / kterm）执行：
#   sh probe_audio.sh [测试音频文件]
# 默认测试文件 /mnt/us/test.mp3；如果存在，会按探测到的链路试播一次。
#
# 输出会告诉 mengmeng_audio.lua 在这台机器上会选哪条解码链（或为什么不可用）。

GST=gst-launch-0.10
INS=gst-inspect-0.10
TEST="$1"
[ -z "$TEST" ] && TEST="/mnt/us/test.mp3"

FOUND=""
has() {
    case " $FOUND " in
        *" $1 "*) return 0 ;;
    esac
    return 1
}

echo "== 设备"
cat /proc/device-tree/model 2>/dev/null; echo
uname -a

echo "== 可执行文件"
command -v "$GST" || echo "  缺少 $GST"
command -v "$INS" || echo "  缺少 $INS"

echo "== GStreamer 0.10 插件 (.so)"
ls /usr/lib/gstreamer-0.10/ 2>/dev/null | sort | tr '\n' ' '; echo

echo "== 元素探测"
if command -v "$INS" >/dev/null 2>&1; then
    for e in filesrc mp3parse mad mpg123audiodec decodebin wavparse oggdemux \
             vorbisdec audioconvert audioresample mixersink; do
        if "$INS" "$e" >/dev/null 2>&1; then
            FOUND="$FOUND $e"
            echo "  + $e"
        fi
    done
else
    echo "  无 $INS，跳过元素探测"
fi

echo "== 音频 / 蓝牙服务"
ps 2>/dev/null | grep -iE 'audiomgd|audiomgrd|gstreamer|bluealsa|bluetoothd' | grep -v grep
ls -d /sys/class/bluetooth/* 2>/dev/null || echo "  (无 /sys/class/bluetooth)"

echo "== 可选链路"
if has filesrc && has mixersink && has audioconvert && has audioresample; then
    has mp3parse && has mad && echo "  mp3-mad"
    has mpg123audiodec && echo "  mp3-mpg123"
    has decodebin && echo "  decodebin"
    has wavparse && echo "  wav"
    has oggdemux && has vorbisdec && echo "  ogg-vorbis"
else
    echo "  没有可用链路（缺 filesrc/mixersink/audioconvert/audioresample 之一）"
fi

if [ -f "$TEST" ]; then
    echo "== 试播 $TEST"
    echo "   请确认已在「设置 → 蓝牙」里配对并连接蓝牙音响。"
    if has mp3parse && has mad && has mixersink; then
        echo "-> mp3-mad"
        "$GST" filesrc location="$TEST" ! mp3parse ! mad ! audioconvert ! audioresample ! mixersink
    elif has mpg123audiodec && has mixersink; then
        echo "-> mp3-mpg123"
        "$GST" filesrc location="$TEST" ! mpg123audiodec ! audioconvert ! audioresample ! mixersink
    elif has decodebin && has mixersink; then
        echo "-> decodebin"
        "$GST" filesrc location="$TEST" ! decodebin ! audioconvert ! audioresample ! mixersink
    else
        echo "  无可用链路，未试播"
    fi
    echo "  试播结束（上面若没有报错且蓝牙音响出声，说明方案一可用）"
else
    echo "== 未找到测试音频 $TEST（可拷一段 mp3 到该路径再跑，或改名传入）"
fi

echo "== lipc 中与音频/蓝牙相关的属性（若能读到）"
if command -v lipc-probe >/dev/null 2>&1; then
    lipc-probe -l 2>/dev/null | grep -iE 'bluetooth|audio' | head -20
fi
echo "== 探测结束"
