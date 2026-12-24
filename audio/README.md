# audio/ — 朗读音频资源（MP3）

本目录是随插件离线分发的朗读音频，供 `mengmeng_audio.lua` 播放
（Kindle 固件音频管线 / `mixersink` → 蓝牙音响；蓝牙配对在系统设置里完成）。

## 当前内容（共 445 个 mp3，约 2.9 MB）

| 类别 | 数量 | 文件名 | 朗读内容 | 语音 |
|---|---|---|---|---|
| 识字（176 题，175 字） | 175 | `shizi_<字>.mp3` | 「字，首个组词」例：`shizi_虎.mp3` → "虎，老虎" | Tingting（中文，rate 150） |
| 英语单词（96 词） | 96 | `yingyu_<word>.mp3` | 单词英文读音，例：`yingyu_cat.mp3` → "cat" | Samantha（英文，rate 130） |
| 游戏题干（83 题） | 83 | `game_<题目 id>.mp3` | 读题干，例：`game_spot_zi_日.mp3` → "找出「日」" | Tingting（中文） |
| 看图乐园题干（84 题） | 84 | `qimeng_<单元>_<序号>.mp3` | 读题干，例：`qimeng_animals_1.mp3` → "小猫在哪里？点一点它"；数数/影子题读 `say` 文本；比大小/找一找/找不同/翻牌读 prompt | Tingting（中文） |
| 界面固定语音 | 7 | `ui_*.mp3` | 夸奖 `ui_praise_1/2`、鼓励 `ui_oops_1`、指令 `ui_read`/`ui_look`/`ui_win`/`ui_lose` | Tingting（中文） |

- 格式：MP3（32 kbps CBR / 22.05 kHz / 单声道），已裁掉首尾静音。
- 识字的多音字按「首个组词」的读音（如 `发` → "发，头发" 读 fà；`乐` → "乐，乐器" 类）。
- 英语只生成非字母题（字母大小写 26 题不生成音频）；「听音选图」与中译英反馈页直接复用 `yingyu_<word>.mp3`。
- 游戏题干 key 由题目 id 把 `:` 换成 `_`（`game:spot_zi:日` → `game_spot_zi_日`）；
  看图乐园同理（`qimeng:animals:1` → `qimeng_animals_1`，`qimeng:count:1` → `qimeng_count_1`，`qimeng:shadows:1` → `qimeng_shadows_1` 等）。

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

## 界面接入（已开放）

- 闪卡卡片下方、选择题/游戏/图片题页脚固定位置显示「听一听」按钮（喇叭图标）；
- 进入新题自动朗读一次（设置「自动朗读题目」开关，默认开）；同一题重建不重播；
- 答对播放 `ui_praise_1`（连击≥2 用 `ui_praise_2`），答错播放 `ui_oops_1`；
- 设置里可开关「朗读声音」「自动朗读题目」并试听；音频不可用时按钮自动隐藏、静默降级。
