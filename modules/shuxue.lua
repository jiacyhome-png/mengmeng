-- 数学模块：10 以内加减、比大小、数图形、凑十（动态生成，稳定 ID 接入 SRS）
-- 扩展：新增一个 unit 分支并产出统一 Question 即可。

local function makeNumericOptions(correct, lo, hi, seed)
    local opts = { tostring(correct) }
    local offsets = { 1, -1, 2, -2, 3, -3 }
    for k = 0, #offsets - 1 do
        if #opts >= 3 then break end
        local cand = correct + offsets[((seed + k - 1) % #offsets) + 1]
        if cand >= lo and cand <= hi then
            local dup = false
            for _, o in ipairs(opts) do if o == tostring(cand) then dup = true end end
            if not dup then opts[#opts + 1] = tostring(cand) end
        end
    end
    local answer = 1
    local rot = (seed % 3)
    if rot > 0 then
        local tmp = opts
        opts = {}
        for i = 1, #tmp do opts[((i + rot - 1) % #tmp) + 1] = tmp[i] end
        answer = ((1 + rot - 1) % #tmp) + 1
    end
    return opts, answer
end

local function makeAddQuestions()
    local qs = {}
    local idx = 0
    for a = 1, 9 do
        for b = 1, 10 - a do
            idx = idx + 1
            local sum = a + b
            local opts, ans = makeNumericOptions(sum, 0, 10, idx)
            qs[#qs + 1] = {
                id = string.format("shuxue:add:%d+%d", a, b),
                kind = "choice",
                prompt = string.format("%d + %d = ?", a, b),
                hint = "数一数，合起来一共是多少？",
                options = opts,
                answer = ans,
                explain = string.format("%d + %d = %d", a, b, sum),
            }
        end
    end
    return qs
end

local function makeSubQuestions()
    local qs = {}
    local idx = 0
    for a = 2, 10 do
        for b = 1, a - 1 do
            idx = idx + 1
            local diff = a - b
            local opts, ans = makeNumericOptions(diff, 0, 10, idx)
            qs[#qs + 1] = {
                id = string.format("shuxue:sub:%d-%d", a, b),
                kind = "choice",
                prompt = string.format("%d - %d = ?", a, b),
                hint = "拿走几个，还剩几个？",
                options = opts,
                answer = ans,
                explain = string.format("%d - %d = %d", a, b, diff),
            }
        end
    end
    return qs
end

local function makeCompareQuestions()
    local qs = {}
    local pairs_list = {
        { 1, 3 }, { 2, 2 }, { 5, 4 }, { 3, 7 }, { 8, 6 }, { 9, 9 },
        { 4, 10 }, { 6, 2 }, { 7, 8 }, { 10, 5 }, { 1, 10 }, { 5, 3 },
        { 2, 6 }, { 9, 7 }, { 4, 4 }, { 8, 10 }, { 3, 1 }, { 6, 9 },
    }
    for i, p in ipairs(pairs_list) do
        local a, b = p[1], p[2]
        local correct = (a < b) and "<" or ((a > b) and ">" or "=")
        local choices = { "<", ">", "=" }
        local rot = (i % 3)
        local opts = {}
        for k = 1, 3 do opts[((k + rot - 1) % 3) + 1] = choices[k] end
        local ans
        for k, o in ipairs(opts) do if o == correct then ans = k end end
        qs[#qs + 1] = {
            id = string.format("shuxue:cmp:%d_%d", a, b),
            kind = "choice",
            prompt = string.format("%d  ○  %d", a, b),
            hint = "选一选：左边比右边大、小，还是一样多？",
            options = opts,
            answer = ans,
            explain = string.format("%d %s %d", a, correct, b),
        }
    end
    return qs
end

local function makeCountQuestions()
    local qs = {}
    local shapes = { "●", "▲", "★", "◆", "■" }
    for i = 1, 20 do
        local count = ((i * 3) % 9) + 2
        local shape = shapes[((i - 1) % #shapes) + 1]
        local row = string.rep(shape .. " ", count)
        local opts, ans = makeNumericOptions(count, 1, 10, i)
        qs[#qs + 1] = {
            id = "shuxue:count:" .. i,
            kind = "choice",
            prompt = "数一数，有几个 " .. shape .. " ？",
            hint = row,
            options = opts,
            answer = ans,
            explain = "一共 " .. count .. " 个",
        }
    end
    return qs
end

local function makeSum10Questions()
    local qs = {}
    for a = 1, 9 do
        local need = 10 - a
        local opts, ans = makeNumericOptions(need, 1, 9, a)
        qs[#qs + 1] = {
            id = "shuxue:sum10:" .. a,
            kind = "choice",
            prompt = string.format("%d + ( ) = 10", a),
            hint = "和好朋友凑成 10",
            options = opts,
            answer = ans,
            explain = string.format("%d + %d = 10", a, need),
        }
    end
    return qs
end

local UNITS = {
    { id = "add", title = "10以内加法", build = makeAddQuestions },
    { id = "sub", title = "10以内减法", build = makeSubQuestions },
    { id = "cmp", title = "比大小", build = makeCompareQuestions },
    { id = "count", title = "数图形", build = makeCountQuestions },
    { id = "sum10", title = "凑十好朋友", build = makeSum10Questions },
}

return {
    id = "shuxue",
    name = "数学",
    badge = "数",
    desc = "加减法比大小凑十",
    order = 40,
    units = (function()
        local out = {}
        for _, u in ipairs(UNITS) do out[#out + 1] = { id = u.id, title = u.title } end
        return out
    end)(),
    getQuestions = function(unit_id, opts)
        local qs = {}
        for _, u in ipairs(UNITS) do
            if unit_id == nil or unit_id == "all" or unit_id == u.id then
                for _, q in ipairs(u.build()) do qs[#qs + 1] = q end
            end
        end
        return qs
    end,
}
