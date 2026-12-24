-- 看图乐园（3 岁启蒙专属）：纯图片选择题（kind = "pic_choice"）
--   * 认一认：听/看题干，从 3 张图片里点出目标（不依赖识字）
--   * 数一数：看点数卡（n1–n10），点出相同数量的点子卡
-- 题目结构：options = { { icon = "<图标 key>", label = "中文名" }, ... }
-- 音频 key 由题目 id 生成（qimeng:<unit>:<n> → qimeng_<unit>_<n>.mp3），
-- 由 tools/gen_audio.py 生成（读 say 或 prompt）。

-- 从 pool 里给 target_idx 选 count 张图（目标 + 轮转干扰项），并把目标放到变化的位置。
local function rotateOptions(pool, target_idx, count)
    local total = #pool
    local picked = { target_idx }
    local step = 1
    while #picked < math.min(count, total) do
        local cand = ((target_idx - 1 + step) % total) + 1
        if cand ~= target_idx then
            local dup = false
            for _, p in ipairs(picked) do
                if p == cand then dup = true end
            end
            if not dup then picked[#picked + 1] = cand end
        end
        step = step + 1
        if step > total * 2 then break end
    end
    local target_pos = ((target_idx - 1) % #picked) + 1
    if target_pos ~= 1 then
        local t = table.remove(picked, 1)
        table.insert(picked, target_pos, t)
    end
    local opts = {}
    local answer = 1
    for i, pi in ipairs(picked) do
        opts[#opts + 1] = pool[pi]
        if pi == target_idx then answer = i end
    end
    return opts, answer
end

local function identifyQuestions(unit_id, pool, targets)
    local qs = {}
    for i, ti in ipairs(targets) do
        local opts, answer = rotateOptions(pool, ti, 3)
        local target = pool[ti]
        qs[#qs + 1] = {
            id = "qimeng:" .. unit_id .. ":" .. i,
            kind = "pic_choice",
            prompt = target.label .. "在哪里？点一点它",
            explain = target.label,
            options = opts,
            answer = answer,
        }
    end
    return qs
end

local P_ANIMALS = {
    { icon = "cat", label = "小猫" }, { icon = "dog", label = "小狗" },
    { icon = "bird", label = "小鸟" }, { icon = "fish", label = "小鱼" },
    { icon = "rabbit", label = "兔子" }, { icon = "tiger", label = "小老虎" },
    { icon = "elephant", label = "大象" }, { icon = "monkey", label = "小猴子" },
    { icon = "duck", label = "小鸭子" }, { icon = "bear", label = "小熊" },
    { icon = "pig", label = "小猪" }, { icon = "lion", label = "小狮子" },
}

local P_FRUITS = {
    { icon = "apple", label = "苹果" }, { icon = "banana", label = "香蕉" },
    { icon = "orange", label = "橙子" }, { icon = "pear", label = "梨" },
    { icon = "grape", label = "葡萄" }, { icon = "peach", label = "桃子" },
    { icon = "lemon", label = "柠檬" }, { icon = "melon", label = "西瓜" },
}

local P_TRAFFIC = {
    { icon = "car", label = "小汽车" }, { icon = "bus", label = "公交车" },
    { icon = "bike", label = "自行车" }, { icon = "train", label = "火车" },
    { icon = "plane", label = "飞机" }, { icon = "boat", label = "小船" },
    { icon = "ship", label = "轮船" }, { icon = "rocket", label = "火箭" },
    { icon = "truck", label = "卡车" }, { icon = "taxi", label = "出租车" },
    { icon = "scooter", label = "滑板车" }, { icon = "subway", label = "地铁" },
}

local P_SHAPES = {
    { icon = "circle", label = "圆形" }, { icon = "square", label = "正方形" },
    { icon = "triangle", label = "三角形" }, { icon = "star", label = "星星" },
    { icon = "heart", label = "爱心" },
}

local P_BODY = {
    { icon = "eye", label = "眼睛" }, { icon = "ear", label = "耳朵" },
    { icon = "nose", label = "鼻子" }, { icon = "mouth", label = "嘴巴" },
    { icon = "hand", label = "小手" }, { icon = "foot", label = "小脚" },
    { icon = "tooth", label = "牙齿" }, { icon = "head", label = "小脑袋" },
}

local function countQuestions(unit_id, targets, max_n)
    unit_id = unit_id or "count"
    targets = targets or { 2, 3, 4, 5, 1, 3, 2, 4 }
    max_n = max_n or 5
    local qs = {}
    for i, n in ipairs(targets) do
        -- 干扰项：相邻的数字（1..max_n 范围内）
        local cands = { n }
        local d = 1
        while #cands < 3 do
            local a, b = n - d, n + d
            if a >= 1 and a <= max_n and #cands < 3 then cands[#cands + 1] = a end
            if b >= 1 and b <= max_n and #cands < 3 then cands[#cands + 1] = b end
            d = d + 1
        end
        if #cands < 3 then
            for k = 1, max_n do
                if #cands >= 3 then break end
                local found = false
                for _, v in ipairs(cands) do
                    if v == k then found = true end
                end
                if not found then cands[#cands + 1] = k end
            end
        end
        -- 轮换位置，避免答案总在同一格
        local opts = {}
        local start = (i % #cands) + 1
        for k = 0, #cands - 1 do
            local val = cands[((start - 1 + k) % #cands) + 1]
            opts[#opts + 1] = { icon = "n" .. val, label = tostring(val) }
        end
        local answer = 1
        for j, o in ipairs(opts) do
            if o.icon == "n" .. n then answer = j end
        end
        qs[#qs + 1] = {
            id = "qimeng:" .. unit_id .. ":" .. i,
            kind = "pic_choice",
            prompt = "数一数，有几个？",
            say = "数一数，有几个？点出一样的点子卡",
            visual_icon = "n" .. n,
            explain = string.format("%d 个", n),
            options = opts,
            answer = answer,
        }
    end
    return qs
end

-- 图片翻牌配对（记忆配对：两张一样的图片是一对，pic = true）
local function matchPicQuestions()
    local rounds = {
        { "cat", "dog", "rabbit" },
        { "apple", "banana", "orange" },
        { "car", "bus", "plane" },
        { "star", "circle", "triangle" },
        { "fish", "duck", "bird" },
    }
    local qs = {}
    for i, icons in ipairs(rounds) do
        local pairs_ = {}
        for _, icon in ipairs(icons) do
            pairs_[#pairs_ + 1] = { icon, icon }
        end
        qs[#qs + 1] = {
            id = "qimeng:match_pic:" .. i,
            kind = "game",
            prompt = "翻牌配对：找出一样的两张",
            say = "翻一翻卡片，找出一样的两张图片",
            hint = "记住位置，点开两张一样的图片",
            explain = "真棒！全部配对成功",
            game = { kind = "match", pairs = pairs_, max_wrong = 6, pic = true },
        }
    end
    return qs
end

-- 图片版找不同（6 格里 5 个一样，1 个不一样）
local function diffPicQuestions()
    local rounds = {
        { "cat", "dog" }, { "apple", "banana" }, { "car", "bus" },
        { "star", "heart" }, { "circle", "square" },
    }
    local qs = {}
    for i, r in ipairs(rounds) do
        local cells = {}
        local pos = ((i * 2) % 6) + 1
        for k = 1, 6 do
            cells[k] = (k == pos) and r[2] or r[1]
        end
        qs[#qs + 1] = {
            id = "qimeng:diff_pic:" .. i,
            kind = "game",
            prompt = "找不同：哪个和别人不一样？",
            say = "仔细看一看，点出不一样的那个",
            hint = "点出那个特别的小家伙",
            explain = "找到啦！真棒",
            game = { kind = "spot", cells = cells, targets = { r[2] }, max_wrong = 6, pic = true },
        }
    end
    return qs
end


-- 影子配对：看黑色影子，点出对应的图片（visual_icon = "shadow_<icon>"）
local SHADOW_ANIMALS = {
    { icon = "cat", label = "小猫" }, { icon = "dog", label = "小狗" },
    { icon = "bird", label = "小鸟" }, { icon = "fish", label = "小鱼" },
    { icon = "rabbit", label = "兔子" }, { icon = "duck", label = "小鸭子" },
    { icon = "tiger", label = "小老虎" }, { icon = "elephant", label = "大象" },
    { icon = "monkey", label = "小猴子" }, { icon = "bear", label = "小熊" },
}

local function shadowQuestions()
    local qs = {}
    for i = 1, 8 do
        local opts, answer = rotateOptions(SHADOW_ANIMALS, i, 3)
        local target = SHADOW_ANIMALS[i]
        qs[#qs + 1] = {
            id = "qimeng:shadows:" .. i,
            kind = "pic_choice",
            prompt = "这是谁的影子？点一点它",
            say = "猜猜这是谁的影子？点一点它",
            visual_icon = "shadow_" .. target.icon,
            explain = target.label,
            options = opts,
            answer = answer,
        }
    end
    return qs
end

-- 比一比：大小（同一图标不同缩放 scale）、长短、高矮
local function compareQuestions()
    local qs = {}
    local function push(id, prompt, opts, answer, explain)
        qs[#qs + 1] = {
            id = "qimeng:compare:" .. id,
            kind = "pic_choice",
            prompt = prompt,
            explain = explain,
            options = opts,
            answer = answer,
        }
    end
    -- 大小：同一图标，一个大（scale 1.0）一个小（scale 0.45）
    local size_specs = {
        { key = "apple", word = "苹果", ask_big = true, big_first = true },
        { key = "star", word = "星星", ask_big = true, big_first = false },
        { key = "orange", word = "橙子", ask_big = false, big_first = true },
        { key = "heart", word = "爱心", ask_big = false, big_first = false },
    }
    for i, sp in ipairs(size_specs) do
        local big = { icon = sp.key, scale = 1.0, label = "大" }
        local small = { icon = sp.key, scale = 0.45, label = "小" }
        local opts, answer
        if sp.big_first then
            opts = { big, small }
            answer = sp.ask_big and 1 or 2
        else
            opts = { small, big }
            answer = sp.ask_big and 2 or 1
        end
        push(i, string.format("哪个%s更%s？点一点它", sp.word, sp.ask_big and "大" or "小"),
            opts, answer, sp.ask_big and "大" or "小")
    end
    -- 长短
    local len_specs = {
        { ask_long = true, long_first = true },
        { ask_long = false, long_first = false },
    }
    for i, sp in ipairs(len_specs) do
        local long_o = { icon = "long", label = "长" }
        local short_o = { icon = "short", label = "短" }
        local opts, answer
        if sp.long_first then
            opts = { long_o, short_o }
            answer = sp.ask_long and 1 or 2
        else
            opts = { short_o, long_o }
            answer = sp.ask_long and 2 or 1
        end
        push(4 + i, sp.ask_long and "哪根小棒更长？点一点它" or "哪根小棒更短？点一点它",
            opts, answer, sp.ask_long and "长" or "短")
    end
    -- 高矮
    local tall_specs = {
        { ask_tall = true, tall_first = true },
        { ask_tall = false, tall_first = false },
    }
    for i, sp in ipairs(tall_specs) do
        local tall_o = { icon = "tall", label = "高" }
        local low_o = { icon = "low", label = "矮" }
        local opts, answer
        if sp.tall_first then
            opts = { tall_o, low_o }
            answer = sp.ask_tall and 1 or 2
        else
            opts = { low_o, tall_o }
            answer = sp.ask_tall and 2 or 1
        end
        push(6 + i, sp.ask_tall and "哪根柱子更高？点一点它" or "哪根柱子更矮？点一点它",
            opts, answer, sp.ask_tall and "高" or "矮")
    end
    return qs
end

-- 图片版找一找：图标网格里点出全部目标（复用 game 的 spot 状态机，pic = true）
local function findQuestions()
    local rounds = {
        { "找出所有的小猫", "一共有 3 只，把它们都找出来", "cat", {
            "cat", "dog", "cat", "bird", "fish", "cat", "rabbit", "duck", "pig" } },
        { "找出所有的苹果", "一共有 2 个，把它们都找出来", "apple", {
            "apple", "banana", "orange", "apple", "pear", "grape", "lemon", "peach", "melon" } },
        { "找出所有的小汽车", "一共有 2 辆，把它们都找出来", "car", {
            "car", "bus", "train", "car", "plane", "boat", "ship", "rocket", "truck" } },
        { "找出所有的星星", "一共有 3 颗，把它们都找出来", "star", {
            "star", "circle", "square", "star", "triangle", "heart", "star", "circle", "square" } },
        { "找出所有的小鱼", "一共有 3 条，把它们都找出来", "fish", {
            "fish", "bird", "fish", "cat", "fish", "dog", "rabbit", "duck", "bear" } },
    }
    local qs = {}
    for i, r in ipairs(rounds) do
        qs[#qs + 1] = {
            id = "qimeng:find:" .. i,
            kind = "game",
            prompt = r[1],
            hint = r[2],
            explain = "真棒！全部找到啦",
            game = { kind = "spot", cells = r[4], targets = { r[3] }, max_wrong = 6, pic = true },
        }
    end
    return qs
end

local UNITS = {
    { id = "animals", title = "认一认 · 小动物", icon = "paw",
      build = function() return identifyQuestions("animals", P_ANIMALS, { 1, 2, 3, 4, 5, 6, 7, 8 }) end },
    { id = "fruits", title = "认一认 · 水果", icon = "apple",
      build = function() return identifyQuestions("fruits", P_FRUITS, { 1, 2, 3, 4, 5, 6, 7, 8 }) end },
    { id = "traffic", title = "认一认 · 交通工具", icon = "car",
      build = function() return identifyQuestions("traffic", P_TRAFFIC, { 1, 2, 3, 4, 5, 6, 7, 8 }) end },
    { id = "shapes", title = "认一认 · 形状", icon = "triangle",
      build = function() return identifyQuestions("shapes", P_SHAPES, { 1, 2, 3, 4, 5 }) end },
    { id = "body", title = "认一认 · 身体", icon = "smile",
      build = function() return identifyQuestions("body", P_BODY, { 1, 2, 3, 4, 5, 6, 7, 8 }) end },
    { id = "count", title = "数一数 · 有几个", icon = "tenframe",
      build = function() return countQuestions("count") end },
    { id = "count_big", title = "数一数 · 6到10", icon = "tenframe",
      build = function() return countQuestions("count_big", { 6, 7, 8, 9, 10, 6, 8, 10 }, 10) end },
    { id = "match_pic", title = "翻牌配对 · 找朋友", icon = "cards",
      build = matchPicQuestions },
    { id = "diff_pic", title = "找不同 · 谁不一样", icon = "eye",
      build = diffPicQuestions },
    { id = "shadows", title = "影子配对 · 猜猜是谁", icon = "mystery_box",
      build = shadowQuestions },
    { id = "compare", title = "比一比 · 大小长短", icon = "big",
      build = compareQuestions },
    { id = "find", title = "找一找 · 小眼睛", icon = "magnifier",
      build = findQuestions },
}

return {
    id = "qimeng",
    name = "看图乐园",
    badge = "图",
    icon = "cards",
    desc = "看图听音 认物数数 影子找一找（3 岁启蒙）",
    order = 5,
    units = (function()
        local out = {}
        for _, u in ipairs(UNITS) do
            out[#out + 1] = { id = u.id, title = u.title, icon = u.icon }
        end
        return out
    end)(),
    getQuestions = function(unit_id)
        local qs = {}
        for _, u in ipairs(UNITS) do
            if unit_id == nil or unit_id == "all" or unit_id == u.id then
                for _, q in ipairs(u.build()) do
                    -- 朗读题干音频 key（audio/qimeng_<unit>_<n>.mp3）
                    q.audio = q.audio or q.id:gsub(":", "_")
                    qs[#qs + 1] = q
                end
            end
        end
        return qs
    end,
}
