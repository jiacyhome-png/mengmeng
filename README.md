# 小小启蒙家（mengmeng.koplugin）

面向 3–6 岁学龄前儿童的**离线**启蒙学习插件，运行在越狱后的 Kindle + [KOReader](https://github.com/koreader/koreader) 上。

内置 **6 个学科 · 63 个关卡 · 1334 道题**，题库随插件分发，完全离线、不联网、不收集任何数据。

> 针对墨水屏设计：大按钮、高对比、护眼排版；内置艾宾浩斯记忆曲线自动安排复习。

---

## 目录

- [功能概览](#功能概览)
- [题库明细](#题库明细)
- [安装](#安装)
- [使用](#使用)
- [学习机制](#学习机制)
- [扩展新学科](#扩展新学科)
- [目录结构](#目录结构)
- [开发与校验](#开发与校验)
- [常见问题](#常见问题)
- [已知限制](#已知限制)
- [致谢与许可](#致谢与许可)

---

## 功能概览

| 能力 | 说明 |
|---|---|
| 6 个学科 | 识字、拼音、语文、数学、英语、交互游戏 |
| 4 种题型 | 大字认读卡、选择题、翻牌配对、交互网格游戏 |
| 记忆曲线 | 艾宾浩斯间隔重复（1/2/4/7/15/30/60 天），答错自动插入重练 |
| 奖励系统 | 星星、连击、6 级成长称号，答后有鼓励反馈屏 |
| 进度安全 | 原子写入 + `.bak` 双备份，升级插件不丢进度 |
| 主页直启 | 可在 Kindle 书架生成独立图标，一键进入 |
| 卡通图标 | 202 张灰度卡通图标（本地 ComfyUI / Z-Image 重绘，`tools/comfy_icons.py` 可一键再生）：识字/英语配图 + 关卡大卡片图标 |
| 胜利展示 | 翻牌/凑数游戏完成后整盘翻面停留 3 秒庆祝，可点「继续」提前进入反馈 |
| 音频后端 | 复用 Kindle 固件 `gst-launch-0.10 → mixersink → 蓝牙音响` 的朗读播放模块；已备 271 个 mp3 朗读（识字 175 + 英语单词 96），**入口暂未开放** |
| 完全离线 | 无账号、无数据上传、无网络请求 |
| 模块化 | 新增学科只需放一个 Lua 文件，核心代码零改动 |

---

## 题库明细

### 识字（176 字 · 9 关）— 大字认读卡

田字格大字 + 组词提示，自评「认识 / 不认识」。

| 关卡 | 内容 | 题量 |
|---|---|---|
| 第1关 · 自然森林 | 日月星天地山水火风雨云雪花草树石田土金光 | 20 |
| 第2关 · 身体小乐园 | 人口眼耳鼻手足头心牙脸发身背腿肩指力 | 18 |
| 第3关 · 温馨的家 | 爸妈爷奶哥姐弟妹家门窗床书笔衣鞋帽饭菜杯 | 20 |
| 第4关 · 动物王国 | 猫狗鸟鱼牛羊马鸡鸭兔熊象虎狮猴蛇蛙蝶 | 18 |
| 第5关 · 彩虹城堡 | 颜色形状、方位、大小长短高矮 | 20 |
| 第6关 · 数字乐园 | 一到十、上下左右前后里外中半 | 20 |
| 第7关 · 动作与天气 | 走跑跳飞游唱读画笑看听玩、晴阴雷热冷暖凉冰 | 20 |
| 第8关 · 城市与交通 | 车船桥路灯站骑医院校师店园街塔房城市卫生 | 20 |
| 第9关 · 礼貌与美德 | 礼谢帮让友爱诚勇勤俭尊敬亲和平喜乐安康福 | 20 |

### 拼音（119 题 · 8 关）— 选择题

| 关卡 | 内容 | 题量 |
|---|---|---|
| 第1关 · 声母小火车 | b p m f d t n l g k h j | 12 |
| 第2关 · 声母大冒险 | q x zh ch sh r z c s y w | 11 |
| 第3关 · 韵母彩虹桥 | 单韵母 + 复韵母 | 20 |
| 第4关 · 鼻韵母小勇士 | un ün ong iang uang iong | 6 |
| 第5关 · 整体认读岛 | 16 个整体认读音节全覆盖 | 16 |
| 第6关 · 拼读小火车 | 音节拼读 | 20 |
| 第7关 · 声调小山坡 | 四声辨析（mā/má/mǎ/mà 等） | 16 |
| 第8关 · 拼音找汉字 | 音节 → 汉字 | 18 |

### 语文（476 题 · 14 关）— 选择题

| 关卡 | 内容 | 题量 |
|---|---|---|
| 第1关 · 反义词擂台 | 大小、上下、冷热等 | 40 |
| 第2关 · 近义词好朋友 | 美丽/漂亮、高兴/开心等 | 30 |
| 第3关 · 量词小超市 | 只/条/棵/朵/本/支/头/匹/座/把/辆/颗/轮/场/首/幅/封/枚/双/副/张/列/口 | 40 |
| 第4关 · 汉字变魔术 | 加一笔、减一笔变新字 | 30 |
| 第5关 · 字音小耳朵 | 41 个常用字读音 | 41 |
| 第6关 · 偏旁小侦探 | 氵 口 扌 木 艹 ⻊ 犭 宀 女 | 40 |
| 第7关 · 笔画数一数 | 1–5 画基础字 | 28 |
| 第8关 · 词语魔法屋 | 形容词搭配、动宾搭配、生活常识 | 40 |
| 第9关 · 古诗小学堂 | 静夜思、咏鹅、春晓、登鹳雀楼、悯农、小池、池上、所见、村居、绝句、山行、望庐山瀑布、赠汪伦、江雪、风、画 | 44 |
| 第10关 · 成语乐园 | 画蛇添足、守株待兔、亡羊补牢等 | 40 |
| 第11关 · 趣味猜谜语 | 动物、自然现象、植物、水果、物品 | 38 |
| 第12关 · 三字经童谣 | 人之初、孟母三迁、孔融让梨等 | 21 |
| 第13关 · 礼貌小达人 | 礼貌用语、垃圾分类、119/120 急救电话 | 20 |
| 第14关 · 自然与四季 | 季节、动物习性冷知识 | 24 |

### 数学（358 题 · 10 关）— 选择题（代码动态生成）

| 关卡 | 内容 | 题量 |
|---|---|---|
| 第1关 · 加法糖果屋 | 10 以内加法 | 45 |
| 第2关 · 减法小超市 | 10 以内减法 | 45 |
| 第3关 · 比大小擂台 | 大于 / 小于 / 等于 | 18 |
| 第4关 · 图形数数屋 | 数图形 | 20 |
| 第5关 · 凑十好朋友 | 1–9 凑 10 | 9 |
| 第6关 · 20以内加法 | 进位加法 | 85 |
| 第7关 · 20以内减法 | 退位减法 | 90 |
| 第8关 · 图形找规律 | ABAB / AABB / ABC 周期 | 18 |
| 第9关 · 认识时钟 | 整点识别 | 12 |
| 第10关 · 乘法小启蒙 | 2–5 乘法，配连加讲解 | 16 |

> 题目 ID 稳定（如 `shuxue:add:1+1`），因此学习进度可长期累积。

### 英语（122 题 · 10 关）— 选择题

字母大小写（26）、动物（12）、水果（8）、颜色（8）、数字（10）、身体（12）、家人（8）、问候与动作（12）、美食与饮品（14）、交通工具（12）。

### 交互游戏（83 局 · 12 关）

| 关卡 | 类型 | 玩法 |
|---|---|---|
| 第1关 · 火眼金睛找汉字 | 找一找 | 在网格中找出指定汉字 |
| 第2关 · 数字藏猫猫 | 找一找 | 找出指定数字 |
| 第3关 · 大家来找茬 | 找一找 | 找出不同的那一个 |
| 第4关 · 字母特工队 | 找一找 | 找出指定字母 |
| 第5关 · 三个小淘气 | 找一找 | 一次找出 3 个目标 |
| 第6关 · 汉字拼音翻牌 | 翻牌 | 汉字 ↔ 拼音配对 |
| 第7关 · 英语单词翻牌 | 翻牌 | 英文 ↔ 中文配对 |
| 第8关 · 反义词翻牌 | 翻牌 | 反义词配对 |
| 第9关 · 图形翻牌 | 翻牌 | 相同图形配对 |
| 第10关 · 颜色侦探 | 翻牌 | 颜色配对 |
| 第11关 · 凑十小高手 | 凑数 | 选出两数之和为 10 |
| 第12关 · 凑八小能手 | 凑数 | 选出两数之和为 8 |

> 游戏关卡**随时可玩**，不受「今日已完成」限制。

---

## 安装

### 前置条件

1. 已越狱的 Kindle（已在 **Paperwhite 第 10 代 / PW4，固件 5.18.1.1.1** 上验证）
2. 已安装 [KOReader](https://github.com/koreader/koreader)（已在 **v2026.07.1** 上验证）

### 安装步骤

1. 用数据线连接 Kindle 与电脑
2. 把整个 `mengmeng.koplugin` 文件夹复制到 `Kindle/koreader/plugins/` 下
3. 安全弹出 Kindle，**完全退出并重启 KOReader**（插件只在启动时加载）

```
Kindle/
└── koreader/
    └── plugins/
        └── mengmeng.koplugin/   ← 放这里
```

> 本插件目前**未收录在 KPM 官方源**，请使用 USB 拷贝方式安装。

### 主页一键入口（可选）

把 `launcher/` 下的两个文件复制到 `Kindle/documents/`：

```
documents/MengMeng.sh
documents/MengMeng.sh.sdr/icon.png
```

刷新书架后会出现「小小启蒙家」封面，点击即可直接进入，跳过 KOReader 文件管理器。

> ⚠️ 启动命令为 `/var/local/kmc/bin/kpm launch koreader --asap`。若点击图标无反应，说明本机 KPM 路径不同，可用 `tools/build_launcher.py` 修改后重新生成。

---

## 使用

### 进入方式

- **菜单**：`工具（扳手图标）→ 小小启蒙家`
- **主页图标**：点击书架上的「小小启蒙家」封面（需先安装启动器）

### 操作流程

```
首页（6 张学科卡片）
   ↓ 点选学科
单元菜单（大卡片网格 + 卡通图标 + 分页；顶部快捷条：今日复习 / 错题本 / 综合练习）
   ↓ 点选关卡（长按卡片 = 单元操作菜单）
答题页（大按钮作答）
   ↓ 作答
反馈页（星星 + 鼓励语 + 讲解）
   ↓ 点「继续下一题」
下一题 / 成绩页
```

### 答题页操作

| 位置 | 功能 |
|---|---|
| 左上角 `↩` | 撤销上一题（反馈页撤销会回滚星星，无法刷分） |
| 右上角 `×` | 退出练习 |
| 长按单元卡片 | 单元操作菜单（智能练习 / 重练全部 / 重置进度） |
| 游戏胜利 | 整盘翻面 + 庆祝横幅停留 3 秒，然后自动进入反馈页；「继续」可提前进入 |
| 单元菜单左侧按钮 | 设置与统计 |

### 设置项

- 调节背光亮度
- 查看学习统计
- 新题顺序：按单元顺序 / 随机
- 切换显示字体
- 重置该学科全部进度

---

## 学习机制

### 艾宾浩斯记忆曲线

答对后复习间隔逐步拉长：

| 阶段 | 间隔 |
|---|---|
| Stage 1 | 1 天 |
| Stage 2 | 2 天 |
| Stage 3 | 4 天 |
| Stage 4 | 7 天 |
| Stage 5 | 15 天（视为已掌握） |
| Stage 6 | 30 天 |
| Stage 7 | 60 天 |

- **首次答对**新题 → 直接进入 Stage 2（2 天后复习）
- **答错** → 立即标记为待强化，并在**本轮内隔 3–4 题再次出现**（最多重练 2 次）
- **错题本**自动收录 Stage 0 或曾答错且未掌握的题
- 间隔已减去 4 小时，保证晚上练习的内容第二天晚上到期

### 奖励机制

- 每答对 +1 颗星；连对 6 题起每 5 连击额外 +1 星（单题最多 +3）
- 连对 3 / 5 / 10 / 20 题触发喝彩
- 6 级称号：启蒙小豆芽 → 识字小能手 → 聪明小博士 → 学习小达人 → 小小院士 → 知识小星星

> **星星是「累计努力勋章」，与学习进度相互独立。**
>
> 星星全局累计，存放在独立的 `mengmeng_rewards.tsv`，**不记录来自哪个学科或单元**。
> 因此「重置进度」（单元级或学科级）**只清空答题记录，不会扣减或清零星星**——
> 这是刻意的设计：星星衡量孩子累计付出的努力，不应因重学某个单元而回退。
>
> 若你希望把星星当作「当前掌握程度的映射」并让它随重置回退，需要改代码，
> 参见[常见问题](#常见问题)中的说明。

### 进度存储

每个学科独立一个进度文件，位于 `koreader/settings/`：

```
mengmeng_<学科id>.tsv      # 主文件（答题记录 / SRS 阶段）
mengmeng_<学科id>.tsv.bak  # 自动备份
mengmeng_rewards.tsv       # 星星与称号（全局唯一，不分学科）
```

采用「写临时文件 → fsync → 原子重命名」流程；主文件损坏时自动回退到 `.bak`，并提示用户。

**两个文件彼此独立**：`mengmeng_rewards.tsv` 只有一条 `global` 记录，
所以删除任一学科的进度文件都不影响星星；反过来，只删 `mengmeng_rewards.tsv`
才会让星星与称号归零（下次启动时按首次运行处理）。

---

## 扩展新学科

核心是**数据驱动**：新增学科只需添加一个 Lua 文件，首页卡片、单元菜单、记忆曲线、进度存储全部自动接入。

### 一键生成模板

```bash
cd mengmeng.koplugin
python3 tools/new_module.py guoxue 国学 国 三字经与弟子规
```

会生成 `modules/guoxue.lua`，填好 `units` 和 `getQuestions` 即可。

### 模块契约

```lua
return {
    id = "guoxue",              -- 必填，小写字母/数字/下划线，用作进度文件名
    name = "国学",               -- 必填，显示名称
    badge = "国",                -- 必填，首页卡片上的单字图标
    icon = "scroll",             -- 可选，首页卡片卡通图标（images/ 下的文件名，无扩展名）
    desc = "三字经与弟子规",      -- 必填，一句话描述
    order = 60,                 -- 可选，首页排序，越小越靠前（默认 100）
    units = {                   -- 必填，至少一个单元
        -- icon 可选：二级目录卡片上的卡通图标 key（见 images/ 目录）
        { id = "u1", title = "第1关 · 三字经", icon = "book" },
    },
    getQuestions = function(unit_id, opts)
        -- 返回该单元的题目数组；unit_id 为 nil 或 "all" 时返回全部
        return {
            {
                id = "guoxue:u1:renzhi_chu",  -- 必填，必须跨会话稳定（SRS 主键）
                kind = "choice",             -- flashcard | choice | flip | game
                prompt = "人之初，性本（ ）",
                hint = "想一想",              -- 可选
                options = { "善", "恶", "美" },
                answer = 1,                  -- choice：正确答案下标（从 1 开始）
                explain = "人之初，性本善",   -- 可选，反馈页显示
                -- 可选：题干旁的卡通配图 key（对应 images/<key>.png），
                -- 例：q.icon = "tiger" 让「虎」字旁边出现小老虎
            },
        }
    end,
}
```

### 题目契约

| 字段 | 必填 | 说明 |
|---|---|---|
| `id` | ✅ | 跨会话**稳定**的字符串，作记忆曲线主键 |
| `kind` | ✅ | `flashcard` / `choice` / `flip` / `game` |
| `prompt` | ✅ | 主文本 |
| `hint` | — | 副文本 / 提示 |
| `options` | choice | 2–4 个选项 |
| `answer` | choice | 正确答案下标（1 起） |
| `explain` | — | 反馈页讲解 |
| `visual` | — | `{ grid = true }` 显示田字格 |
| `icon` | — | 配图 key（`images/<key>.png`，由 `tools/comfy_icons.py` 生成）；缺图自动降级为纯文字 |
| `audio` | — | 朗读音频 key（`audio/<key>.mp3`，由 `tools/gen_audio.py` 生成）；缺文件/设备不支持时静默降级 |
| `game` | game | 游戏载荷，见下 |

**游戏载荷**

```lua
-- 找一找：明牌网格中找出全部目标
game = { kind = "spot", cells = {"花","草","花","木"}, targets = {"花"}, max_wrong = 3 }

-- 翻牌配对
game = { kind = "match", pairs = { {"日","rì"}, {"月","yuè"} }, max_wrong = 4 }

-- 凑数：选出两数之和等于目标
game = { kind = "sum10", cells = {1, 9, 2, 8}, target_sum = 10, max_wrong = 3 }
```

### 编写题库的两条硬规则

> ⚠️ **这两条是踩过坑总结的，务必遵守。**

1. **不要用 `%s` / `%S` 处理中文**。Lua 字符类按**字节**匹配且依赖 locale，某些环境把 `0xA0` 当作空白，会把 `à`（`C3 A0`）切成两半产生乱码。请用 `find(" ", 1, true)` 这类字节精确写法。

2. **题目 ID 必须稳定且唯一**。ID 变了旧进度就找不到；ID 重复会被注册表静默去重。

---

## 架构分层（高内聚 / 低耦合 / 易扩展）

```
modules/*.lua（纯数据题库）
        │  Registry 校验
        ▼
mengmeng_srs / storage / rewards / game   ← 纯逻辑层：零 UI 依赖、可离线单测
        ▲
mengmeng_util / paths / icons / audio     ← 基础能力：可注入 / 可降级 / 无 widget 依赖
        ▲
mengmeng_ui / home / unit_screen / quiz_screen / settings  ← 界面层：只做渲染与交互
        ▲  回调（on_save/on_close/on_select_module/...）
main.lua（控制器：装配、会话、持久化）
```

- **新学科**：只加 `modules/xxx.lua`（纯数据 + `getQuestions`），核心代码零改动。
- **新题型**：`QuizScreen.registerRenderer(kind, { render = fn, footer = fn })`
  （默认已注册 `flashcard/choice/flip/game`），不需要改 `rebuild`。
- **新资源**：图标放 `images/<key>.png`（`icon` 字段引用）、音频放 `audio/<key>.<ext>`
  （`Audio.play(key)`），缺失/不支持时静默降级。
- **纯逻辑层不 require 任何 KOReader/UI 模块**（`mengmeng_game/audio/srs/storage/rewards`），
  所以数据层测试可以不带 KOReader 运行；界面层通过回调与控制器通信，不反向依赖 `main.lua`。

---

## 目录结构

```
mengmeng.koplugin/
├── _meta.lua                  插件元信息（名称、版本）
├── main.lua                   主控制器：插件生命周期、菜单/会话、进度读写（薄封装）
├── mengmeng_registry.lua      模块注册表：自动发现 modules/*.lua 并校验契约
├── mengmeng_home.lua          首页学科卡片网格
├── mengmeng_unit_screen.lua   二级目录大卡片网格（图标 + 分页 + 长按管理）
├── mengmeng_quiz_screen.lua   通用答题屏：题型渲染器注册表 + 游戏/反馈/计时编排
├── mengmeng_settings.lua      设置 / 统计 / 字体 / 背光对话框
├── mengmeng_game.lua          互动游戏纯逻辑状态机（spot / match / sum10，无 UI 依赖）
├── mengmeng_ui.lua            墨水屏 UI 组件（大按钮、卡片网格、进度条、田字格）
├── mengmeng_util.lua          无 widget 工具（时钟 / CJK 字体 / 延时调度）
├── mengmeng_paths.lua         资源路径配置（images/ audio/ 统一入口）
├── mengmeng_icons.lua         卡通图标加载器（pcall 降级，老版本不崩溃）
├── mengmeng_audio.lua         音频播放后端（固件 mixersink 管线；依赖注入，可降级，入口未开放）
├── mengmeng_srs.lua           艾宾浩斯引擎 + 会话状态机（纯 Lua）
├── mengmeng_storage.lua       原子 TSV 存储（纯 Lua）
├── mengmeng_rewards.lua       星星 / 连击 / 称号引擎（纯 Lua，含事务化记分）
├── modules/                   学科题库（新增学科放这里）
│   ├── shizi.lua              识字 176
│   ├── pinyin.lua             拼音 119
│   ├── yuwen.lua              语文 476
│   ├── shuxue.lua             数学 358（动态生成）
│   ├── yingyu.lua             英语 122
│   └── game.lua               游戏 83
├── images/                    202 张灰度卡通图标 PNG（由 tools/comfy_icons.py 生成）
├── audio/                     271 个 mp3 朗读音频（识字 175 + 英语单词 96；见 audio/README.md）
├── launcher/                  Kindle 主页直启脚本与封面
│   ├── MengMeng.sh
│   └── MengMeng.sh.sdr/icon.png
└── tools/                     开发与校验工具
    ├── new_module.py          新学科脚手架
    ├── build_launcher.py      生成主页启动器与封面（需 Pillow）
    ├── run_tests.py           离线单元测试 + UI 冒烟测试入口
    ├── test_mengmeng.lua      数据层测试（含奖励事务 / 路径）
    ├── test_game.lua          互动游戏状态机测试（纯逻辑）
    ├── test_audio.lua         音频后端测试（依赖注入，离线可跑）
    ├── test_ui_smoke.lua      UI 交互测试（模拟真实点击 + 渲染器注册 + 设置对话框）
    ├── gen_audio.py           用 macOS TTS + LAME 生成 audio/ 全套 mp3 朗读（需 lupa + lameenc）
    ├── probe_audio.sh         在 Kindle 上探测 gst/mixersink/蓝牙管线（只读）
    ├── run_audit.py           内容审计入口
    ├── audit_content.lua      内容审计（非法 UTF-8、选项重复、组词缺字等）
    ├── verify_math.py         数学答案独立重算校验
    ├── dump_questions.py      导出全部题目为 JSON
    ├── comfy_icons.py         【主】用本地 ComfyUI（Z-Image Turbo）重绘 images/ 全套图标；--numbers-draw 精确绘制数字点数卡与十格阵
    ├── gen_icons.py           【备用】纯 Pillow 离线生成器（输出到 tools/icons_pil/）
    └── icon_preview.png       图标预览拼图（方便人工检查）
```

---

## 音频后端（方案一：复用固件音频管线）

本插件的朗读音频走 Kindle 固件已有的音频出口，不改蓝牙协议栈：

```
gst-launch-0.10 <音频文件> ! <解码链> ! audioconvert ! audioresample ! mixersink  →  audiomgrd  →  已配对的蓝牙耳机/音响
```

- **蓝牙配对**：在 Kindle「设置 → 蓝牙」里配对音响，插件不负责配对；
- **解码链自动选择**：`mp3-mad` → `mp3-mpg123` → `decodebin` → `wav` → `ogg-vorbis`，第一个元素齐全的胜出；
- **自动降级**：探测不到 `gst-launch-0.10` / 解码链时，`Audio.play()` 返回 `false, 原因`，不抛错；老设备/无音频设备等同 NO-OP；
- **每次播放**：先 kill 上一条（避免叠音）→ 后台启动 `gst-launch-0.10 … &` → 记 pid 到 `/tmp/mengmeng_audio.pid`；
- **音频资源**：`audio/` 已有 271 个 mp3（32 kbps / 22.05 kHz / 单声道，时长约 0.5–1.5s，合计约 1.1 MB）：
  - 识字 `shizi_<字>.mp3`：读「字，首个组词」（如 `shizi_虎.mp3` → "虎，老虎"），175 个；
  - 英语 `yingyu_<word>.mp3`：单词英文读音（如 `yingyu_cat.mp3` → "cat"），96 个；
  - 题目通过 `audio = "<key>"` 引用（`shizi.lua` 每题；`yingyu.lua` 仅 `...:cn` 题——`:en` 题答案为英文，不配音频以免泄答）。
- **当前状态**：`mengmeng_audio.lua` 已实现并在 `main.lua` 初始化（`Paths.setRoot` → `audio/`），**界面入口暂不开放**（没有喇叭按钮、不自动播放）。

在 Kindle 上探测（越狱后 SSH / kterm）：

```sh
sh tools/probe_audio.sh              # 只读探测，打印可用链路
sh tools/probe_audio.sh /mnt/us/test.mp3   # 若文件存在，会按可用链路试播一次
```

探测结果说明这台机器的固件里实际有哪些解码元素；自定义插件里需要朗读时，界面层直接调用：

```lua
local Audio = require("mengmeng_audio")
local ok, err = Audio.play("shizi_虎")   -- 读取 audio/shizi_虎.mp3 播放
Audio.stop()                             -- 可选：立即停止
```

`mengmeng_audio.lua` 不依赖任何 UI/KOReader 模块（纯 Lua+os/io），外部副作用全部可注入，
见 `tools/test_audio.lua` 的用法。

重新生成朗读音频（macOS 本机）：

```sh
python3 tools/gen_audio.py                 # 全部（已存在跳过）
python3 tools/gen_audio.py --only shizi    # 仅识字
python3 tools/gen_audio.py --force         # 全部重生成
```

依赖 `lameenc`（`pip install lameenc`）+ `lupa` + 系统 `say` / `afconvert`。

---

## 开发与校验

依赖：`python3` + [`lupa`](https://pypi.org/project/lupa/)（离线 Lua 运行时）。

```bash
pip install lupa
```

### 运行测试

```bash
python3 tools/run_tests.py
```

覆盖范围：

- 模块自动发现与契约校验
- 1334 道题的题型、选项唯一性、答案越界、ID 唯一性
- 记忆曲线状态机、撤销、错题重练
- 原子存储与 `.bak` 恢复
- **UI 冒烟测试**：模拟真实点击走完「作答 → 反馈 → 继续」，并通关全部 83 局游戏

### 内容审计

```bash
python3 tools/run_audit.py        # 生成 tools/content_report.txt
python3 tools/verify_math.py      # 独立重算全部数学答案
```

| 检查项 | 说明 |
|---|---|
| 非法 UTF-8 | 防止乱码显示到墨水屏 |
| 选项重复 / 为空 | choice 题 |
| 答案越界 | choice 题 |
| 单元内 ID 重复 | 防止进度错乱 |
| 组词不含生字 | 识字卡 |
| 游戏目标不在格子中 | spot / sum10 |
| 凑数游戏无解 | sum10 |
| 疑似占位文本 | 草稿 / TODO / 待补等 |

> 数学题由代码生成，`verify_math.py` 会**独立重算**每道题的答案并与题库比对，而非信任生成器。

### 重新生成主页启动器

```bash
python3 tools/build_launcher.py
```

---

## 常见问题

**Q：菜单里找不到「小小启蒙家」？**
A：完全退出 KOReader 再重启（插件只在启动时加载）。仍没有的话，查看 `koreader/crash.log`。

**Q：点了「继续下一题」没反应？**
A：确认插件版本 ≥ **1.1.1**。早期版本误用 `require("time")`（KOReader 的时钟模块实际是 `ui/time`），回退到 CPU 时间，而墨水屏待机时 CPU 时间几乎不走，导致防抖窗口永不过期、点击被静默吞掉。

**Q：游戏关卡点不开 / 格子没反应？**
A：同样确认版本 ≥ **1.1.1**。更早的版本存在游戏状态未初始化、翻牌错配后死锁等问题。

**Q：升级插件会丢学习进度吗？**
A：不会。进度存放在 `koreader/settings/`，与插件目录分离，替换插件不影响数据。

**Q：能只装某一个学科吗？**
A：可以。删除 `modules/` 下不需要的 `.lua` 文件，首页会自动只显示剩余学科。

**Q：孩子能不能靠反复撤销刷星星？**
A：不能。撤销会回滚该题的星星与连击（v1.1.1 起）。

**Q：重置学习进度后，星星为什么没有跟着清零？**
A：这是**刻意设计**，不是 bug。星星是「累计努力勋章」，存在独立的 `mengmeng_rewards.tsv`，
不按学科或单元分账，因此「重置本单元进度」和「重置该学科全部进度」都只清答题记录，
星星与称号保持不变。孩子重学同一单元时仍能继续获得星星。

若你确实希望星星随重置回退，当前版本**不支持**——需要先给奖励存储加上「按学科分账」
的字段，再在重置时扣减对应份额。纯文档说明见[奖励机制](#奖励机制)与[已知限制](#已知限制)。

**Q：想让星星和称号彻底归零怎么办？**
A：必须**同时**删除 `koreader/settings/mengmeng_rewards.tsv` **和** `mengmeng_rewards.tsv.bak`，然后重启 KOReader。
只删主文件无效——存储层在主文件缺失时会自动从 `.bak` 恢复，星星会原样回来。

---

## 已知限制

- 仅在 **Kindle Paperwhite 第 10 代（PW4）+ KOReader v2026.07.1** 上真机验证过，其他机型未测试。
- 主页启动器的 KPM 路径（`/var/local/kmc/bin/kpm`）未在所有越狱方案上验证；若失效需按本机情况调整。
- 语文「古诗小学堂」中「歌声振林樾」的「樾」字对学前儿童偏难，讲解中已标注拼音。
- 数学题为代码生成，干扰项为正确答案 ±1/±2/±3 的邻近值，未做难度分级。
- 星星**不随进度重置而回退**，且奖励存储未按学科分账。这意味着「重置进度后重做」可以继续累积星星；
  若需防止刷分或让星星反映当前掌握程度，需要扩展 `mengmeng_rewards.tsv` 的结构（当前仅一条 `global` 记录）。

---

## 致谢与许可

- 本插件以 **MIT 许可**开源，详见仓库根目录 [`LICENSE`](./LICENSE)。
- 架构参考 [hitliang/kindle-shizi](https://github.com/hitliang/kindle-shizi)（MIT），复用其艾宾浩斯 SRS 引擎与原子存储设计思路。
- 运行于 [KOReader](https://github.com/koreader/koreader)（AGPL-3.0）。
- 题库内容仅供个人学习与家庭教学使用。

> 本插件为第三方社区作品，与 Amazon、KOReader 官方无关联。越狱与刷机有风险，请自行评估。
