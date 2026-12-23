-- 交互游戏模块：找目标、记忆翻牌配对、凑十配对
-- 使用 mengmeng_quiz_screen 内置游戏引擎，题目只需提供 game payload。

local function makeSpotZi()
    local qs = {}
    local rounds = {
        { "日", { "日", "月", "山", "水", "火", "木" } },
        { "月", { "星", "月", "云", "雨", "天", "地" } },
        { "花", { "草", "树", "花", "叶", "果", "米" } },
        { "猫", { "狗", "鱼", "鸟", "猫", "兔", "鸭" } },
        { "手", { "头", "眼", "耳", "口", "手", "足" } },
        { "爸", { "妈", "爸", "爷", "奶", "哥", "姐" } },
        { "大", { "小", "多", "大", "高", "长", "短" } },
        { "红", { "黄", "蓝", "绿", "白", "红", "黑" } },
        { "书", { "笔", "本", "包", "书", "尺", "桌" } },
        { "牛", { "羊", "马", "猪", "牛", "鸡", "狗" } },
    }
    for i, r in ipairs(rounds) do
        qs[#qs + 1] = {
            id = "game:spot_zi:" .. r[1],
            kind = "game",
            prompt = "找出「" .. r[1] .. "」",
            hint = "点一下正确的字",
            game = { kind = "spot", cells = r[2], targets = { r[1] }, max_wrong = 2 },
        }
    end
    return qs
end

local function makeSpotNum()
    local qs = {}
    local targets = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }
    for i, t in ipairs(targets) do
        local cells = {}
        for k = 1, 6 do
            cells[k] = tostring(((t + k * 2 - 1) % 10) + 1)
        end
        cells[((i * 3) % 6) + 1] = tostring(t)
        qs[#qs + 1] = {
            id = "game:spot_num:" .. t,
            kind = "game",
            prompt = "找出数字 " .. t,
            hint = "仔细看，点中它",
            game = { kind = "spot", cells = cells, targets = { tostring(t) }, max_wrong = 2 },
        }
    end
    return qs
end

local function makeMatchPinyin()
    local pairs_list = {
        { "日", "rì" }, { "月", "yuè" }, { "山", "shān" }, { "水", "shuǐ" },
        { "花", "huā" }, { "猫", "māo" }, { "狗", "gǒu" }, { "牛", "niú" },
        { "手", "shǒu" }, { "星", "xīng" }, { "风", "fēng" }, { "雨", "yǔ" },
    }
    local qs = {}
    for g = 1, math.floor(#pairs_list / 3) do
        local selected = {}
        for k = 1, 3 do selected[k] = pairs_list[(g - 1) * 3 + k] end
        qs[#qs + 1] = {
            id = "game:match_pinyin:" .. g,
            kind = "game",
            prompt = "翻牌配对：汉字 ↔ 拼音",
            hint = "点开两张卡，找出一对好朋友",
            game = { kind = "match", pairs = selected, max_wrong = 4 },
        }
    end
    return qs
end

local function makeMatchEnglish()
    local pairs_list = {
        { "cat", "猫" }, { "dog", "狗" }, { "bird", "鸟" }, { "fish", "鱼" },
        { "apple", "苹果" }, { "banana", "香蕉" }, { "red", "红色" }, { "blue", "蓝色" },
        { "one", "1" }, { "two", "2" }, { "sun", "太阳" }, { "star", "星星" },
    }
    local qs = {}
    for g = 1, math.floor(#pairs_list / 3) do
        local selected = {}
        for k = 1, 3 do selected[k] = pairs_list[(g - 1) * 3 + k] end
        qs[#qs + 1] = {
            id = "game:match_en:" .. g,
            kind = "game",
            prompt = "翻牌配对：English ↔ 中文",
            hint = "记住位置，配对成功会变灰",
            game = { kind = "match", pairs = selected, max_wrong = 4 },
        }
    end
    return qs
end

local function makeSum10()
    local sets = {
        { 1, 9, 2, 8, 3, 7 },
        { 4, 6, 5, 5, 2, 8 },
        { 3, 7, 1, 9, 4, 6 },
        { 2, 8, 4, 6, 5, 5 },
    }
    local qs = {}
    for i, cells in ipairs(sets) do
        qs[#qs + 1] = {
            id = "game:sum10:" .. i,
            kind = "game",
            prompt = "凑十游戏：点两个数，加起来等于 10",
            hint = "把 6 张数字卡全部两两配对",
            game = { kind = "sum10", cells = cells, target_sum = 10, max_wrong = 2 },
        }
    end
    return qs
end

local function makeSpotDiff()
    local rounds = {
        { "●", "▲" }, { "★", "☆" }, { "猫", "猫" }, { "大", "大" },
        { "3", "8" }, { "A", "A" }, { "红", "红" }, { "○", "●" },
    }
    local qs = {}
    for i, r in ipairs(rounds) do
        local same, diff = r[1], r[2]
        if same == diff then
            diff = (same == "猫") and "狗" or ((same == "大") and "小" or ((same == "A") and "B" or "红"))
        end
        local cells = {}
        local pos = ((i * 3) % 6) + 1
        for k = 1, 6 do cells[k] = (k == pos) and diff or same end
        qs[#qs + 1] = {
            id = "game:spot_diff:" .. i,
            kind = "game",
            prompt = "找不同：哪一个和别人不一样？",
            hint = "点出那个特别的小家伙",
            game = { kind = "spot", cells = cells, targets = { diff }, max_wrong = 2 },
        }
    end
    return qs
end

local function makeSpotLetter()
    local letters = { "A", "B", "C", "D", "E", "F", "G", "H", "J", "K" }
    local qs = {}
    for i, t in ipairs(letters) do
        local cells = {}
        for k = 1, 6 do
            cells[k] = string.char(65 + (((i + k * 2) % 12)))
        end
        cells[((i * 5) % 6) + 1] = t
        qs[#qs + 1] = {
            id = "game:spot_letter:" .. t,
            kind = "game",
            prompt = "找出字母 " .. t,
            hint = "睁大眼睛仔细找",
            game = { kind = "spot", cells = cells, targets = { t }, max_wrong = 2 },
        }
    end
    return qs
end

local function makeMatchAntonym()
    local sets = {
        { { "大", "小" }, { "多", "少" }, { "上", "下" } },
        { { "开", "关" }, { "来", "去" }, { "前", "后" } },
        { { "黑", "白" }, { "高", "矮" }, { "长", "短" } },
        { { "冷", "热" }, { "早", "晚" }, { "左", "右" } },
    }
    local qs = {}
    for i, pairs in ipairs(sets) do
        qs[#qs + 1] = {
            id = "game:match_antonym:" .. i,
            kind = "game",
            prompt = "翻牌配对：反义词好朋友",
            hint = "大和小、上和下，找出相反的一对",
            game = { kind = "match", pairs = pairs, max_wrong = 4 },
        }
    end
    return qs
end

local function makeMatchShape()
    local sets = {
        { { "●", "圆形" }, { "▲", "三角" }, { "★", "星星" } },
        { { "■", "方形" }, { "◆", "菱形" }, { "○", "空心圆" } },
    }
    local qs = {}
    for i, pairs in ipairs(sets) do
        qs[#qs + 1] = {
            id = "game:match_shape:" .. i,
            kind = "game",
            prompt = "翻牌配对：图形 ↔ 名字",
            hint = "记住图形的位置",
            game = { kind = "match", pairs = pairs, max_wrong = 4 },
        }
    end
    return qs
end

local UNITS = {
    { id = "spot_zi", title = "第1关 · 找汉字", build = makeSpotZi },
    { id = "spot_num", title = "第2关 · 找数字", build = makeSpotNum },
    { id = "spot_diff", title = "第3关 · 找不同", build = makeSpotDiff },
    { id = "spot_letter", title = "第4关 · 找字母", build = makeSpotLetter },
    { id = "match_pinyin", title = "第5关 · 汉字拼音翻牌", build = makeMatchPinyin },
    { id = "match_en", title = "第6关 · 英语单词翻牌", build = makeMatchEnglish },
    { id = "match_antonym", title = "第7关 · 反义词翻牌", build = makeMatchAntonym },
    { id = "match_shape", title = "第8关 · 图形翻牌", build = makeMatchShape },
    { id = "sum10", title = "第9关 · 凑十配对", build = makeSum10 },
}

return {
    id = "game",
    name = "游戏",
    badge = "玩",
    desc = "找一找翻牌与凑十",
    order = 60,
    units = (function()
        local out = {}
        for _, u in ipairs(UNITS) do out[#out + 1] = { id = u.id, title = u.title } end
        return out
    end)(),
    getQuestions = function(unit_id)
        local qs = {}
        for _, u in ipairs(UNITS) do
            if unit_id == nil or unit_id == "all" or unit_id == u.id then
                for _, q in ipairs(u.build()) do qs[#qs + 1] = q end
            end
        end
        return qs
    end,
}
