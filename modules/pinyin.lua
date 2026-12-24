-- 拼音模块：声母、韵母、鼻韵母、整体认读、拼读、声调（四声调音节选项）、拼音找汉字
-- 声调关 items 第3项为该题选项池；s2h 关 items 为 { 音节, 正确汉字, 干扰汉字池 }。

local GROUPS = {
    {
        id = "shengmu", title = "第1关 · 声母小火车", label = "声母",
        mode = "standard",
        items = {
            { "b", "bà 爸" },
            { "p", "pá 爬" },
            { "m", "mā 妈" },
            { "f", "fó 佛" },
            { "d", "dà 大" },
            { "t", "tù 兔" },
            { "n", "nǐ 你" },
            { "l", "lè 乐" },
            { "g", "gē 哥" },
            { "k", "kǒu 口" },
            { "h", "hē 喝" },
            { "j", "jī 鸡" },
        },
    },
    {
        id = "shengmu2", title = "第2关 · 声母大冒险", label = "声母",
        mode = "standard",
        items = {
            { "q", "qì 气" },
            { "x", "xī 西" },
            { "zh", "zhī 知" },
            { "ch", "chī 吃" },
            { "sh", "shī 狮" },
            { "r", "rì 日" },
            { "z", "zì 字" },
            { "c", "cài 菜" },
            { "s", "sǎn 伞" },
            { "y", "yā 鸭" },
            { "w", "wā 蛙" },
        },
    },
    {
        id = "yunmu", title = "第3关 · 韵母彩虹桥", label = "韵母",
        mode = "standard",
        items = {
            { "a", "mā 妈" },
            { "o", "bō 波" },
            { "e", "é 鹅" },
            { "i", "yī 一" },
            { "u", "wū 屋" },
            { "ü", "yú 鱼" },
            { "ai", "bái 白" },
            { "ei", "bēi 杯" },
            { "ui", "shuǐ 水" },
            { "ao", "māo 猫" },
            { "ou", "hóu 猴" },
            { "iu", "niú 牛" },
            { "ie", "yè 叶" },
            { "üe", "yuè 月" },
            { "er", "ěr 耳" },
            { "an", "shān 山" },
            { "en", "mén 门" },
            { "in", "xīn 心" },
            { "ang", "yáng 羊" },
            { "eng", "dēng 灯" },
        },
    },
    {
        id = "yunmu2", title = "第4关 · 鼻韵母小勇士", label = "韵母",
        mode = "standard",
        items = {
            { "un", "wén 蚊子" },
            { "ün", "yún 云朵" },
            { "ong", "hóng 红花" },
            { "iang", "xiǎng 想念" },
            { "uang", "guāng 光明" },
            { "iong", "xiōng 兄弟" },
        },
    },
    {
        id = "zhengti", title = "第5关 · 整体认读岛", label = "整体认读音节",
        mode = "standard",
        items = {
            { "zhi", "zhī 蜘蛛" },
            { "chi", "chī 吃饭" },
            { "shi", "shī 狮子" },
            { "ri", "rì 日出" },
            { "zi", "zì 写字" },
            { "ci", "cì 刺猬" },
            { "si", "sī 丝带" },
            { "yi", "yī 一个" },
            { "wu", "wū 乌鸦" },
            { "yu", "yú 小鱼" },
            { "ye", "yè 树叶" },
            { "yue", "yuè 月亮" },
            { "yuan", "yuán 圆圆" },
            { "yin", "yīn 声音" },
            { "yun", "yún 白云" },
            { "ying", "yīng 老鹰" },
        },
    },
    {
        id = "pindu", title = "第6关 · 拼读小火车", label = "拼读音节",
        mode = "standard",
        items = {
            { "ba", "bā 八" },
            { "bo", "bō 波浪" },
            { "ma", "mā 妈妈" },
            { "fa", "fā 发现" },
            { "da", "dà 大象" },
            { "di", "dī 水滴" },
            { "tu", "tù 兔子" },
            { "ni", "nǐ 你好" },
            { "lu", "lù 马路" },
            { "ge", "gē 哥哥" },
            { "ku", "kū 哭泣" },
            { "he", "hē 喝水" },
            { "ji", "jī 小鸡" },
            { "qi", "qì 气球" },
            { "xi", "xī 西瓜" },
            { "zhu", "zhū 小猪" },
            { "chi", "chī 吃饭" },
            { "shu", "shū 书本" },
            { "zi", "zì 写字" },
            { "yu", "yú 小鱼" },
        },
    },
    {
        id = "shengdiao", title = "第7关 · 声调小山坡", label = "声调",
        mode = "tone",
        items = {
            { "mā", "mā 妈", { "mā", "má", "mǎ", "mà" } },
            { "má", "má 麻", { "mā", "má", "mǎ", "mà" } },
            { "mǎ", "mǎ 马", { "mā", "má", "mǎ", "mà" } },
            { "mà", "mà 骂", { "mā", "má", "mǎ", "mà" } },
            { "yī", "yī 一", { "yī", "yí", "yǐ", "yì" } },
            { "yí", "yí 移", { "yī", "yí", "yǐ", "yì" } },
            { "yǐ", "yǐ 椅", { "yī", "yí", "yǐ", "yì" } },
            { "yì", "yì 亿", { "yī", "yí", "yǐ", "yì" } },
            { "shū", "shū 书", { "shū", "shú", "shǔ", "shù" } },
            { "shú", "shú 熟", { "shū", "shú", "shǔ", "shù" } },
            { "shǔ", "shǔ 数", { "shū", "shú", "shǔ", "shù" } },
            { "shù", "shù 树", { "shū", "shú", "shǔ", "shù" } },
            { "xī", "xī 西", { "xī", "xí", "xǐ", "xì" } },
            { "xí", "xí 习", { "xī", "xí", "xǐ", "xì" } },
            { "xǐ", "xǐ 洗", { "xī", "xí", "xǐ", "xì" } },
            { "xì", "xì 戏", { "xī", "xí", "xǐ", "xì" } },
        },
    },
    {
        id = "s2h", title = "第8关 · 拼音找汉字", label = "汉字",
        mode = "s2h",
        items = {
            { "māo", "猫", { "狗", "鸟" } },
            { "gǒu", "狗", { "猫", "猪" } },
            { "niǎo", "鸟", { "猫", "虫" } },
            { "yú", "鱼", { "鸟", "虾" } },
            { "huā", "花", { "草", "叶" } },
            { "cǎo", "草", { "花", "树" } },
            { "shù", "树", { "草", "山" } },
            { "shān", "山", { "水", "石" } },
            { "shuǐ", "水", { "火", "山" } },
            { "huǒ", "火", { "水", "光" } },
            { "xuě", "雪", { "雨", "霜" } },
            { "yǔ", "雨", { "雪", "云" } },
            { "mā", "妈", { "爸", "爷" } },
            { "bà", "爸", { "妈", "奶" } },
            { "shǒu", "手", { "足", "头" } },
            { "zú", "足", { "手", "耳" } },
            { "hóng", "红", { "黄", "绿" } },
            { "lǜ", "绿", { "蓝", "紫" } },
        },
    }
}

local function rotateList(opts, rot)
    local n = #opts
    if n == 0 then return opts end
    local out = {}
    for i = 1, n do out[((i + rot - 1) % n) + 1] = opts[i] end
    return out
end

local function findIdx(opts, val)
    for i, o in ipairs(opts) do if o == val then return i end end
    return 1
end

-- Split "音节 汉字" on the FIRST ASCII space.
--
-- NEVER use %s / %S here. Lua character classes are locale-dependent: some
-- builds treat byte 0xA0 as whitespace, and 0xA0 is the 2nd byte of "à"
-- (U+00E0 = C3 A0). Matching on it sliced the multi-byte character in half and
-- produced a corrupt syllable ("bà" -> "b" + lone 0xC3) that renders as
-- garbage on the e-ink screen. Plain find() on a literal space is byte-exact.
local function splitSyllableHanzi(s)
    s = tostring(s or "")
    local i = s:find(" ", 1, true)
    if not i then return s, s end
    return s:sub(1, i - 1), s:sub(i + 1)
end

local function makeOptions(items, idx)
    local correct = items[idx][1]
    local opts = { correct }
    local step = 1
    while #opts < 3 and step <= #items do
        local cand = items[((idx - 1 + step) % #items) + 1][1]
        local dup = false
        for _, o in ipairs(opts) do if o == cand then dup = true end end
        if not dup then opts[#opts + 1] = cand end
        step = step + 1
    end
    opts = rotateList(opts, idx % #opts)
    return opts, findIdx(opts, correct)
end

local function buildQuestions(unit_id)
    local qs = {}
    for _, g in ipairs(GROUPS) do
        if unit_id == nil or unit_id == "all" or unit_id == g.id then
            for i, entry in ipairs(g.items) do
                if g.mode == "tone" then
                    local code, example, pool = entry[1], entry[2], entry[3]
                    local opts = rotateList(pool, i % #pool)
                    local _, tone_hanzi = splitSyllableHanzi(example)
                    qs[#qs + 1] = {
                        id = "pinyin:" .. g.id .. ":" .. code,
                        kind = "choice",
                        prompt = "「" .. tone_hanzi .. "」的正确拼音是？",
                        hint = "一声平 · 二声扬 · 三声拐弯 · 四声降",
                        options = opts,
                        answer = findIdx(opts, code),
                        explain = example .. " → " .. code,
                    }
                elseif g.mode == "s2h" then
                    local syllable, hanzi, dist = entry[1], entry[2], entry[3]
                    local opts = { hanzi, dist[1], dist[2] }
                    opts = rotateList(opts, i % 3)
                    qs[#qs + 1] = {
                        id = "pinyin:" .. g.id .. ":" .. syllable,
                        kind = "choice",
                        prompt = "拼音「" .. syllable .. "」是哪个汉字？",
                        hint = "读一读，选出正确的汉字",
                        options = opts,
                        answer = findIdx(opts, hanzi),
                        explain = syllable .. " → " .. hanzi,
                    }
                else
                    local code, example = entry[1], entry[2]
                    local syllable, hanzi = splitSyllableHanzi(example)
                    local opts, answer = makeOptions(g.items, i)
                    qs[#qs + 1] = {
                        id = "pinyin:" .. g.id .. ":" .. code,
                        kind = "choice",
                        prompt = "「" .. hanzi .. "」的" .. (g.label or "拼音") .. "是哪个？",
                        hint = "读音：" .. syllable,
                        options = opts,
                        answer = answer,
                        explain = hanzi .. " → " .. syllable .. "（" .. code .. "）",
                    }
                end
            end
        end
    end
    return qs
end

local UNIT_ICONS = {
    shengmu = "train", shengmu2 = "mystery_box", yunmu = "rainbow",
    yunmu2 = "shield", zhengti = "island", pindu = "cards",
    shengdiao = "hill", s2h = "book",
}

return {
    id = "pinyin",
    name = "拼音",
    badge = "拼",
    icon = "train",
    desc = "声母韵母与拼读声调",
    order = 20,
    units = (function()
        local out = {}
        for _, g in ipairs(GROUPS) do out[#out + 1] = { id = g.id, title = g.title, icon = UNIT_ICONS[g.id] } end
        return out
    end)(),
    getQuestions = function(unit_id) return buildQuestions(unit_id) end,
}
