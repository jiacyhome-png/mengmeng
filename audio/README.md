# audio/ — 朗读音频资源（MP3）

本目录是随插件离线分发的朗读音频，供 `mengmeng_audio.lua` 播放
（Kindle 固件音频管线 / `mixersink` → 蓝牙音响；蓝牙配对在系统设置里完成）。

## 当前内容（共 271 个 mp3，约 1.1 MB）

| 类别 | 数量 | 文件名 | 朗读内容 | 语音 |
|---|---|---|---|---|
| 识字（176 题，175 字） | 175 | `shizi_<字>.mp3` | 「字，首个组词」例：`shizi_虎.mp3` → "虎，老虎" | Tingting（中文，rate 150） |
| 英语单词（96 词） | 96 | `yingyu_<word>.mp3` | 单词英文读音，例：`yingyu_cat.mp3` → "cat" | Samantha（英文，rate 130） |

- 格式：MP3（32 kbps CBR / 22.05 kHz / 单声道），已裁掉首尾静音。
- 识字的多音字按「首个组词」的读音（如 `发` → "发，头发" 读 fà；`乐` → "乐，乐器" 类）。
- 英语只生成非字母题（字母大小写 26 题不生成音频）。

## 题目里的引用

题目数据里用 `audio = "<key>"` 指向这里（与 `icon` 字段同一模式）：

- `shizi.lua`：每个字题都带 `audio = "shizi_" .. char`；
- `yingyu.lua`：只挂在「英文题干」题（`...:cn`，题干已显示英文拼写，不泄答）；
  `...:en`（中文题干、答案为英文）**不挂音频**，避免把答案读出来；
  这些词的音频文件已生成，可在反馈页答对后朗读正确答案时使用。

## 生成 / 重新生成

```sh
python3 tools/gen_audio.py                  # 生成全部（已存在的跳过）
python3 tools/gen_audio.py --only shizi     # 只生成识字
python3 tools/gen_audio.py --force          # 全部重生成
python3 tools/gen_audio.py --list-voices    # 查看可用语音
```

依赖：macOS 的 `say`、`afconvert`，Python 包 `lameenc`（`pip install lameenc`）与 `lupa`。
脚本直接读取 `modules/shizi.lua` 与 `modules/yingyu.lua` 的题库数据（经 lupa）。

## 设备端前提

播放走 `gst-launch-0.10 … ! mp3parse ! mad … ! mixersink`（或自动探测到的其它 mp3 解码链）。
实际固件里有哪些 GStreamer 元素，先在 Kindle 上跑：

```sh
sh tools/probe_audio.sh /mnt/us/audio_test.mp3
```

（拷任意一个 `audio/*.mp3` 到 `/mnt/us/audio_test.mp3` 即可试播。）

## 当前状态

- 音频后端 `mengmeng_audio.lua` 已实现并在 `main.lua` 初始化（`Paths.setRoot` → `audio/`）；
- **界面入口暂不开放**（不显示喇叭按钮、不自动播放）；
- 入口开放后，界面层调用 `Audio.play("shizi_虎")` / `Audio.play("yingyu_cat")` 即可，
  缺文件或设备不支持时返回 `false, 原因` 并静默降级。
