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

local function makeAdd20Questions()
    local qs = {}
    local idx = 0
    for a = 6, 15 do
        for b = 1, 20 - a do
            if a + b > 10 then
                idx = idx + 1
                local sum = a + b
                local opts, ans = makeNumericOptions(sum, 1, 20, idx)
                qs[#qs + 1] = {
                    id = string.format("shuxue:add20:%d+%d", a, b),
                    kind = "choice",
                    prompt = string.format("%d + %d = ?", a, b),
                    hint = "先凑成 10，再加剩下的",
                    options = opts,
                    answer = ans,
                    explain = string.format("%d + %d = %d", a, b, sum),
                }
            end
        end
    end
    return qs
end

local function makeSub20Questions()
    local qs = {}
    local idx = 0
    for a = 11, 20 do
        for b = 1, 9 do
            if a - b >= 1 then
                idx = idx + 1
                local diff = a - b
                local opts, ans = makeNumericOptions(diff, 1, 20, idx)
                qs[#qs + 1] = {
                    id = string.format("shuxue:sub20:%d-%d", a, b),
                    kind = "choice",
                    prompt = string.format("%d - %d = ?", a, b),
                    hint = "先减到 10，再减剩下的",
                    options = opts,
                    answer = ans,
                    explain = string.format("%d - %d = %d", a, b, diff),
                }
            end
        end
    end
    return qs
end

local function makePatternQuestions()
    local qs = {}
    local symbols = { "●", "▲", "★", "◆" }
    local patterns = {
        { "ABAB", { 1, 2, 1, 2 } },
        { "AABB", { 1, 1, 2, 2 } },
        { "ABC",  { 1, 2, 3, 1, 2, 3 } },
    }
    for i = 1, 18 do
        local p = patterns[((i - 1) % #patterns) + 1]
        local s1 = symbols[((i - 1) % #symbols) + 1]
        local s2 = symbols[((i) % #symbols) + 1]
        local s3 = symbols[((i + 1) % #symbols) + 1]
        local map = { [1] = s1, [2] = s2, [3] = s3 }
        local seq, next_code = {}, nil
        for k = 1, #p[2] do
            seq[#seq + 1] = map[p[2][k]]
            if k == #p[2] then
                next_code = p[2][(k % #p[2]) + 1]
            end
        end
        local answer_text = map[next_code]
        local opts = { answer_text }
        for _, sym in ipairs(symbols) do
            local dup = false
            for _, o in ipairs(opts) do if o == sym then dup = true end end
            if not dup then opts[#opts + 1] = sym end
            if #opts >= 3 then break end
        end
        local rot = (i % 3)
        if rot > 0 then
            local tmp = opts; opts = {}
            for k = 1, #tmp do opts[((k + rot - 1) % #tmp) + 1] = tmp[k] end
        end
        local ans
        for k, o in ipairs(opts) do if o == answer_text then ans = k end end
        qs[#qs + 1] = {
            id = "shuxue:pattern:" .. i,
            kind = "choice",
            prompt = "找规律，下一个是什么？",
            hint = table.concat(seq, "  ") .. "  ?",
            options = opts,
            answer = ans,
            explain = "按规律接着排，下一个是 " .. answer_text,
        }
    end
    return qs
end

local function makeClockQuestions()
    local qs = {}
    for h = 1, 12 do
        local correct = tostring(h) .. " 点"
        local opts = { correct }
        local delta = 1
        while #opts < 3 do
            local cand = ((h + delta - 1) % 12) + 1
            local text = tostring(cand) .. " 点"
            local dup = false
            for _, o in ipairs(opts) do if o == text then dup = true end end
            if not dup then opts[#opts + 1] = text end
            delta = delta + 1
        end
        local rot = (h % 3)
        if rot > 0 then
            local tmp = opts; opts = {}
            for k = 1, #tmp do opts[((k + rot - 1) % #tmp) + 1] = tmp[k] end
        end
        local ans
        for k, o in ipairs(opts) do if o == correct then ans = k end end
        qs[#qs + 1] = {
            id = "shuxue:clock:" .. h,
            kind = "choice",
            prompt = "分针指着 12，时针指着 " .. h .. "，是几点？",
            hint = "分针指 12 就是整点",
            options = opts,
            answer = ans,
            explain = "现在是 " .. correct,
        }
    end
    return qs
end

local function makeMulIntroQuestions()
    local qs = {}
    local n = 0
    for a = 2, 5 do
        for b = 2, 5 do
            local val = a * b
            local opts, ans = makeNumericOptions(val, math.max(2, val - 3), val + 4, a * 10 + b)
            n = n + 1
            local plus_terms = {}
            for _ = 1, b do plus_terms[#plus_terms + 1] = tostring(a) end
            qs[#qs + 1] = {
                id = string.format("shuxue:mul:%dx%d", a, b),
                kind = "choice",
                prompt = string.format("%d × %d = ？", a, b),
                hint = string.format("%d 个 %d 相加是多少？", b, a),
                options = opts,
                answer = ans,
                explain = string.format("%d × %d = %s = %d", a, b, table.concat(plus_terms, " + "), val),
            }
        end
    end
    return qs
end

local UNITS = {
    { id = "add", title = "第1关 · 加法糖果屋", build = makeAddQuestions },
    { id = "sub", title = "第2关 · 减法小超市", build = makeSubQuestions },
    { id = "cmp", title = "第3关 · 比大小擂台", build = makeCompareQuestions },
    { id = "count", title = "第4关 · 图形数数屋", build = makeCountQuestions },
    { id = "sum10", title = "第5关 · 凑十好朋友", build = makeSum10Questions },
    { id = "add20", title = "第6关 · 20以内加法", build = makeAdd20Questions },
    { id = "sub20", title = "第7关 · 20以内减法", build = makeSub20Questions },
    { id = "pattern", title = "第8关 · 图形找规律", build = makePatternQuestions },
    { id = "clock", title = "第9关 · 认识时钟", build = makeClockQuestions },
    { id = "mul", title = "第10关 · 乘法小启蒙", build = makeMulIntroQuestions },
}

local UNIT_ICONS = {
    add = "plus", sub = "minus", cmp = "scales", count = "n5",
    sum10 = "tenframe", add20 = "plus", sub20 = "minus",
    pattern = "cards", clock = "clock", mul = "times",
}

return {
    id = "shuxue",
    name = "数学",
    badge = "数",
    icon = "abacus",
    desc = "加减法比大小凑十",
    order = 40,
    units = (function()
        local out = {}
        for _, u in ipairs(UNITS) do out[#out + 1] = { id = u.id, title = u.title, icon = UNIT_ICONS[u.id] } end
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
