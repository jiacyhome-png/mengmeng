-- 交互游戏模块：12 关找一找、多目标火眼金睛、翻牌配对、凑十配对
-- 全部明牌/翻牌数据经过无重复干扰校验，可随时重玩（游戏单元不受"今日已完成"限制）。

local function makeSpotZi()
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
        { "星", { "日", "月", "云", "星", "风", "雪" } },
        { "鱼", { "虾", "蟹", "贝", "鱼", "鸟", "虫" } },
    }
    local qs = {}
    for _, r in ipairs(rounds) do
        qs[#qs + 1] = {
            id = "game:spot_zi:" .. r[1],
            kind = "game",
            prompt = "找出「" .. r[1] .. "」",
            hint = "睁大眼睛，点一下正确的字",
            game = { kind = "spot", cells = r[2], targets = { r[1] }, max_wrong = 3 },
        }
    end
    return qs
end

local function makeSpotNum()
    local qs = {}
    for t = 1, 10 do
        local cells = { tostring(t) }
        local k = t + 2
        while #cells < 6 do
            local cand = (k % 10) + 1
            if cand ~= t then
                local dup = false
                for _, c in ipairs(cells) do if c == tostring(cand) then dup = true end end
                if not dup then cells[#cells + 1] = tostring(cand) end
            end
            k = k + 3
        end
        local pos = ((t * 2) % 6) + 1
        cells[1], cells[pos] = cells[pos], cells[1]
        qs[#qs + 1] = {
            id = "game:spot_num:" .. t,
            kind = "game",
            prompt = "找出数字 " .. t,
            hint = "看清楚，点中它",
            game = { kind = "spot", cells = cells, targets = { tostring(t) }, max_wrong = 3 },
        }
    end
    return qs
end

local function makeSpotDiff()
    local pairs_list = {
        { "●", "▲" }, { "★", "☆" }, { "猫", "狗" }, { "大", "小" },
        { "3", "8" }, { "A", "H" }, { "红", "蓝" }, { "日", "目" },
        { "上", "下" }, { "1", "7" }, { "木", "本" }, { "○", "□" },
    }
    local qs = {}
    for i, pr in ipairs(pairs_list) do
        local same, diff = pr[1], pr[2]
        local cells = {}
        local pos = ((i * 3) % 6) + 1
        for k = 1, 6 do cells[k] = (k == pos) and diff or same end
        qs[#qs + 1] = {
            id = "game:spot_diff:" .. i,
            kind = "game",
            prompt = "找不同：哪个和别人不一样？",
            hint = "点出那个特别的小家伙",
            game = { kind = "spot", cells = cells, targets = { diff }, max_wrong = 3 },
        }
    end
    return qs
end

local function makeSpotLetter()
    local letters = { "A", "B", "C", "D", "E", "F", "G", "H", "J", "K", "M", "P" }
    local qs = {}
    for i, t in ipairs(letters) do
        local cells = { t }
        for k = 1, 26 do
            if #cells >= 6 then break end
            local cand = string.char(65 + ((i * 3 + k * 5) % 26))
            if cand ~= t then
                local dup = false
                for _, c in ipairs(cells) do if c == cand then dup = true end end
                if not dup then cells[#cells + 1] = cand end
            end
        end
        local pos = ((i * 5) % 6) + 1
        cells[1], cells[pos] = cells[pos], cells[1]
        qs[#qs + 1] = {
            id = "game:spot_letter:" .. t,
            kind = "game",
            prompt = "找出字母 " .. t,
            hint = "仔细看，只有一个哦",
            game = { kind = "spot", cells = cells, targets = { t }, max_wrong = 3 },
        }
    end
    return qs
end

local function makeSpotMulti()
    local rounds = {
        { "花", "花", { "花", "草", "花", "树", "叶", "花", "果", "根", "枝" } },
        { "星", "星", { "星", "月", "日", "星", "云", "月", "星", "天", "光" } },
        { "鱼", "鱼", { "鱼", "虾", "鱼", "蟹", "贝", "虾", "鱼", "龟", "藻" } },
        { "鸟", "鸟", { "鸟", "虫", "鸟", "蝶", "蜂", "鸟", "蛾", "蚁", "蝉" } },
        { "5", "5", { "5", "3", "8", "2", "5", "6", "9", "5", "7" } },
        { "A", "A", { "A", "B", "E", "A", "F", "H", "A", "C", "D" } },
        { "马", "马", { "马", "牛", "羊", "马", "鹿", "马", "驴", "驼", "象" } },
        { "水", "水", { "水", "火", "木", "水", "土", "金", "水", "石", "田" } },
    }
    local qs = {}
    for i, r in ipairs(rounds) do
        qs[#qs + 1] = {
            id = "game:spot_multi:" .. r[1] .. ":" .. i,
            kind = "game",
            prompt = "找出所有的「" .. r[1] .. "」",
            hint = "一共有 3 个，把它们都找出来",
            game = { kind = "spot", cells = r[3], targets = { r[2] }, max_wrong = 3 },
        }
    end
    return qs
end

local function chunkPairs(pool, prefix, prompt, hint, per_group)
    local qs = {}
    for g = 1, math.floor(#pool / per_group) do
        local selected = {}
        for k = 1, per_group do selected[k] = pool[(g - 1) * per_group + k] end
        qs[#qs + 1] = {
            id = "game:" .. prefix .. ":" .. g,
            kind = "game",
            prompt = prompt,
            hint = hint,
            game = { kind = "match", pairs = selected, max_wrong = 5 },
        }
    end
    return qs
end

local function makeMatchPinyin()
    local pool = {
        { "日", "rì" }, { "月", "yuè" }, { "山", "shān" }, { "水", "shuǐ" },
        { "花", "huā" }, { "猫", "māo" }, { "狗", "gǒu" }, { "牛", "niú" },
        { "手", "shǒu" }, { "星", "xīng" }, { "风", "fēng" }, { "雨", "yǔ" },
        { "云", "yún" }, { "雪", "xuě" }, { "草", "cǎo" }, { "树", "shù" },
        { "鱼", "yú" }, { "鸟", "niǎo" },
    }
    return chunkPairs(pool, "match_pinyin", "翻牌配对：汉字 ↔ 拼音", "点开两张卡，找出一对好朋友", 3)
end

local function makeMatchEnglish()
    local pool = {
        { "cat", "猫" }, { "dog", "狗" }, { "bird", "鸟" }, { "fish", "鱼" },
        { "apple", "苹果" }, { "banana", "香蕉" }, { "red", "红色" }, { "blue", "蓝色" },
        { "one", "1" }, { "two", "2" }, { "sun", "太阳" }, { "star", "星星" },
        { "milk", "牛奶" }, { "egg", "鸡蛋" },
    }
    return chunkPairs(pool, "match_en", "翻牌配对：English ↔ 中文", "记住位置，配对成功会变灰", 3)
end

local function makeMatchAntonym()
    local pool = {
        { "大", "小" }, { "多", "少" }, { "上", "下" },
        { "开", "关" }, { "来", "去" }, { "前", "后" },
        { "黑", "白" }, { "高", "矮" }, { "长", "短" },
        { "冷", "热" }, { "早", "晚" }, { "左", "右" },
        { "快", "慢" }, { "轻", "重" }, { "哭", "笑" },
    }
    return chunkPairs(pool, "match_antonym", "翻牌配对：反义词好朋友", "找出意思相反的一对", 3)
end

local function makeMatchShape()
    local pool = {
        { "●", "圆形" }, { "▲", "三角" }, { "★", "星星" },
        { "■", "方形" }, { "◆", "菱形" }, { "○", "空心圆" },
        { "☆", "空心星" }, { "△", "空心三角" }, { "□", "空心方" },
    }
    return chunkPairs(pool, "match_shape", "翻牌配对：图形 ↔ 名字", "记住图形的位置", 3)
end

local function makeMatchNature()
    local pool = {
        { "天空", "蓝色" }, { "小草", "绿色" }, { "香蕉", "黄色" },
        { "苹果", "红色" }, { "云朵", "白色" }, { "茄子", "紫色" },
    }
    return chunkPairs(pool, "match_nature", "翻牌配对：事物 ↔ 颜色", "连一连生活中最常见的颜色", 3)
end

local function makeSumGame(id_prefix, target, sets, hint)
    local qs = {}
    for i, cells in ipairs(sets) do
        qs[#qs + 1] = {
            id = "game:" .. id_prefix .. ":" .. i,
            kind = "game",
            prompt = "配对游戏：点两个数，加起来等于 " .. target,
            hint = hint,
            game = { kind = "sum10", cells = cells, target_sum = target, max_wrong = 3 },
        }
    end
    return qs
end

local function makeSum10()
    return makeSumGame("sum10", 10, {
        { 1, 9, 2, 8, 3, 7 },
        { 4, 6, 5, 5, 2, 8 },
        { 3, 7, 1, 9, 4, 6 },
        { 2, 8, 4, 6, 5, 5 },
        { 6, 4, 9, 1, 7, 3 },
    }, "配对成功的卡片会变灰消失")
end

local function makeSum8()
    return makeSumGame("sum8", 8, {
        { 1, 7, 2, 6, 3, 5 },
        { 4, 4, 2, 6, 1, 7 },
        { 5, 3, 4, 4, 6, 2 },
        { 7, 1, 3, 5, 2, 6 },
    }, "先找出 8 的好朋友：1 和 7、2 和 6、3 和 5")
end

local UNITS = {
    { id = "spot_zi", title = "第1关 · 火眼金睛找汉字", build = makeSpotZi },
    { id = "spot_num", title = "第2关 · 数字藏猫猫", build = makeSpotNum },
    { id = "spot_diff", title = "第3关 · 大家来找茬", build = makeSpotDiff },
    { id = "spot_letter", title = "第4关 · 字母特工队", build = makeSpotLetter },
    { id = "spot_multi", title = "第5关 · 三个小淘气", build = makeSpotMulti },
    { id = "match_pinyin", title = "第6关 · 汉字拼音翻牌", build = makeMatchPinyin },
    { id = "match_en", title = "第7关 · 英语单词翻牌", build = makeMatchEnglish },
    { id = "match_antonym", title = "第8关 · 反义词翻牌", build = makeMatchAntonym },
    { id = "match_shape", title = "第9关 · 图形翻牌", build = makeMatchShape },
    { id = "match_nature", title = "第10关 · 颜色侦探", build = makeMatchNature },
    { id = "sum10", title = "第11关 · 凑十小高手", build = makeSum10 },
    { id = "sum8", title = "第12关 · 凑八小能手", build = makeSum8 },
}

local UNIT_ICONS = {
    spot_zi = "magnifier", spot_num = "tenframe", spot_diff = "eye",
    spot_letter = "abc_blocks", spot_multi = "cards",
    match_pinyin = "mystery_box", match_en = "abc_blocks",
    match_antonym = "chev_back", match_shape = "triangle", match_nature = "forest",
    sum10 = "tenframe", sum8 = "plus",
}

return {
    id = "game",
    name = "游戏",
    badge = "玩",
    icon = "gamepad",
    desc = "12 关互动游戏随时玩",
    order = 60,
    units = (function()
        local out = {}
        for _, u in ipairs(UNITS) do out[#out + 1] = { id = u.id, title = u.title, icon = UNIT_ICONS[u.id] } end
        return out
    end)(),
    getQuestions = function(unit_id)
        local qs = {}
        for _, u in ipairs(UNITS) do
            if unit_id == nil or unit_id == "all" or unit_id == u.id then
                for _, q in ipairs(u.build()) do
                    -- 朗读题干音频 key（audio/game_*.mp3）
                    q.audio = q.audio or q.id:gsub(":", "_")
                    qs[#qs + 1] = q
                end
            end
        end
        return qs
    end,
}
