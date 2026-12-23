-- 拼音模块：声母、韵母、整体认读音节与拼读入门（选择题）
-- 扩展：往 GROUPS 里追加 { code, example } 即可。

local GROUPS = {
    {
        id = "shengmu", title = "第1关 · 声母小火车", label = "声母",
        items = {
            { "b", "bà 爸" }, { "p", "pá 爬" }, { "m", "mā 妈" }, { "f", "fó 佛" },
            { "d", "dà 大" }, { "t", "tù 兔" }, { "n", "nǐ 你" }, { "l", "lè 乐" },
            { "g", "gē 哥" }, { "k", "kǒu 口" }, { "h", "hē 喝" }, { "j", "jī 鸡" },
        },
    },
    {
        id = "shengmu2", title = "第2关 · 声母大冒险", label = "声母",
        items = {
            { "q", "qì 气" }, { "x", "xī 西" }, { "zh", "zhī 知" }, { "ch", "chī 吃" },
            { "sh", "shī 狮" }, { "r", "rì 日" }, { "z", "zì 字" }, { "c", "cài 菜" },
            { "s", "sǎn 伞" }, { "y", "yā 鸭" }, { "w", "wā 蛙" },
        },
    },
    {
        id = "yunmu", title = "第3关 · 韵母彩虹桥", label = "韵母",
        items = {
            { "a", "mā 妈" }, { "o", "bō 波" }, { "e", "é 鹅" }, { "i", "yī 一" },
            { "u", "wū 屋" }, { "ü", "yú 鱼" }, { "ai", "bái 白" }, { "ei", "bēi 杯" },
            { "ui", "shuǐ 水" }, { "ao", "māo 猫" }, { "ou", "hóu 猴" }, { "iu", "niú 牛" },
            { "ie", "yè 叶" }, { "üe", "yuè 月" }, { "er", "ěr 耳" }, { "an", "shān 山" },
            { "en", "mén 门" }, { "in", "xīn 心" }, { "ang", "yáng 羊" }, { "eng", "dēng 灯" },
        },
    },
    {
        id = "zhengti", title = "第4关 · 整体认读岛", label = "整体认读音节",
        items = {
            { "zhi", "zhī 蜘蛛" }, { "chi", "chī 吃饭" }, { "shi", "shī 狮子" },
            { "ri", "rì 日出" }, { "zi", "zì 写字" }, { "ci", "cì 刺猬" },
            { "si", "sī 丝带" }, { "yi", "yī 一个" }, { "wu", "wū 乌鸦" },
            { "yu", "yú 小鱼" }, { "ye", "yè 树叶" }, { "yue", "yuè 月亮" },
            { "yuan", "yuán 圆圆" }, { "yin", "yīn 声音" }, { "yun", "yún 白云" },
            { "ying", "yīng 老鹰" },
        },
    },
    {
        id = "pindu", title = "第5关 · 拼读小火车", label = "拼读音节",
        items = {
            { "ba", "bā 八" }, { "bo", "bō 波" }, { "ma", "mā 妈" }, { "fa", "fā 发" },
            { "da", "dà 大" }, { "di", "dī 低" }, { "tu", "tù 兔" }, { "ni", "nǐ 你" },
            { "lu", "lù 路" }, { "ge", "gē 哥" }, { "ku", "kǒu 口" }, { "he", "hē 喝" },
            { "ji", "jī 鸡" }, { "qi", "qì 气" }, { "xi", "xī 西" }, { "zhu", "zhū 猪" },
            { "chi", "chī 吃" }, { "shu", "shū 书" }, { "zi", "zì 字" }, { "yu", "yú 鱼" },
        },
    },
    {
        id = "shengdiao", title = "第6关 · 声调小山坡", label = "声调",
        items = {
            { "一声", "mā 妈" }, { "二声", "má 麻" },
            { "三声", "mǎ 马" }, { "四声", "mà 骂" },
        },
    },
}

local function makeOptions(items, idx)
    local correct = items[idx][1]
    local opts = { correct }
    local step = 3
    while #opts < 3 and step < #items do
        local cand = items[((idx + step - 1) % #items) + 1][1]
        local dup = false
        for _, o in ipairs(opts) do if o == cand then dup = true end end
        if not dup then opts[#opts + 1] = cand end
        step = step + 3
    end
    local answer = 1
    -- Deterministic rotation so the correct answer is not always first.
    local rot = (idx % 3) + 1
    if rot > 1 then
        local tmp = opts
        opts = {}
        for i = 1, #tmp do opts[((i + rot - 2) % #tmp) + 1] = tmp[i] end
        for i, o in ipairs(opts) do if o == correct then answer = i end end
    end
    return opts, answer
end

local function buildQuestions(unit_id)
    local qs = {}
    for _, g in ipairs(GROUPS) do
        if unit_id == nil or unit_id == "all" or unit_id == g.id then
            for i, entry in ipairs(g.items) do
                local code, example = entry[1], entry[2]
                local syllable, hanzi = example:match("^(%S+)%s+(.+)$")
                syllable = syllable or example
                hanzi = hanzi or example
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
    return qs
end

return {
    id = "pinyin",
    name = "拼音",
    badge = "拼",
    desc = "声母韵母与拼读",
    order = 20,
    units = (function()
        local out = {}
        for _, g in ipairs(GROUPS) do out[#out + 1] = { id = g.id, title = g.title } end
        return out
    end)(),
    getQuestions = function(unit_id) return buildQuestions(unit_id) end,
}
