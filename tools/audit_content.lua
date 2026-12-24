-- Content audit + human-review dump for mengmeng.koplugin.
-- Runs entirely inside Lua (writes its own report file) so no Python-side
-- string decoding is involved.
--
-- Usage: python3 tools/run_audit.py [report_path]

local plugin_path = arg and arg[1] or "."
package.path = plugin_path .. "/?.lua;" .. plugin_path .. "/modules/?.lua;" .. package.path

local Registry = require("mengmeng_registry")
Registry._test_files = { "qimeng.lua", "shizi.lua", "pinyin.lua", "yuwen.lua", "shuxue.lua", "yingyu.lua", "game.lua" }
local modules, load_errors = Registry.load(plugin_path, loadfile)

local OUT_PATH = (arg and arg[2]) or (plugin_path .. "/tools/content_report.txt")
local out = io.open(OUT_PATH, "w")
if not out then
    io.stderr:write("cannot open report file: " .. tostring(OUT_PATH) .. "\n")
    os.exit(1)
end

local function w(s) out:write(s .. "\n") end

local issues = {}
local function issue(sev, where, msg)
    issues[#issues + 1] = { sev = sev, where = where, msg = msg }
end

-- Suspicious placeholder / draft text that must never ship.
-- NOTE: do NOT add words like "随便" here — they legitimately appear as
-- *wrong* options in safety questions (e.g. "随便跟一个陌生人走").
local BAD_PATTERNS = {
    "草稿", "TODO", "FIXME", "待补", "待定", "xxx", "XXX", "占位",
    "换一题", "不合适", "凑合", "也改",
}

local function scanBadText(where, text)
    if type(text) ~= "string" then return end
    for _, pat in ipairs(BAD_PATTERNS) do
        if text:find(pat, 1, true) then
            issue("HIGH", where, "包含可疑占位/草稿文本「" .. pat .. "」: " .. text)
        end
    end
end

-- ---------------------------------------------------------------- helpers
local function trim(s)
    -- ASCII-only trim: %s is locale-dependent and can eat byte 0xA0, which is
    -- the 2nd byte of "à" (C3 A0) — that would silently truncate UTF-8 text.
    return (tostring(s or ""):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", ""))
end

-- Verify a string is well-formed UTF-8 (no truncated multi-byte sequences).
-- A lone continuation/lead byte renders as garbage on the e-ink screen.
local function isValidUtf8(s)
    if type(s) ~= "string" then return true end
    local i, n = 1, #s
    while i <= n do
        local c = s:byte(i)
        local extra
        if c < 0x80 then extra = 0
        elseif c >= 0xC2 and c <= 0xDF then extra = 1
        elseif c >= 0xE0 and c <= 0xEF then extra = 2
        elseif c >= 0xF0 and c <= 0xF4 then extra = 3
        else return false, i, c end
        if i + extra > n then return false, i, c end
        for k = 1, extra do
            local cc = s:byte(i + k)
            if cc == nil or cc < 0x80 or cc > 0xBF then return false, i + k, cc end
        end
        i = i + extra + 1
    end
    return true
end

-- Split on a literal separator, byte-exact.
-- NEVER use "[^sep]" character classes with a multi-byte separator: Lua
-- character classes match *bytes*, so "[^·]" would split on every 0xC2 / 0xB7
-- byte and shred unrelated Chinese characters. (Same trap as the pinyin bug.)
local function splitBy(s, sep)
    local out = {}
    local pos = 1
    while true do
        local i = s:find(sep, pos, true)  -- plain find, no pattern
        if not i then
            out[#out + 1] = s:sub(pos)
            break
        end
        out[#out + 1] = s:sub(pos, i - 1)
        pos = i + #sep
    end
    return out
end

local function checkUtf8(where, field, v)
    if type(v) ~= "string" then return end
    local ok, at, byte = isValidUtf8(v)
    if not ok then
        issue("HIGH", where, string.format(
            "字段 %s 含非法 UTF-8（偏移 %d，字节 0x%02X）: %q", field, at or -1, byte or 0, v))
    end
end

local function nonEmpty(where, field, v)
    if v == nil or trim(v) == "" then
        issue("HIGH", where, "字段 " .. field .. " 为空")
        return false
    end
    return true
end

-- ---------------------------------------------------------------- checks
local counts = { total = 0, choice = 0, flashcard = 0, game = 0, flip = 0 }
local per_module = {}

for _, mod in ipairs(modules) do
    per_module[mod.id] = { name = mod.name, units = 0, questions = 0, kinds = {} }
    w("")
    w("================================================================")
    w("模块 " .. mod.id .. "（" .. mod.name .. "）— " .. tostring(mod.desc or ""))
    w("================================================================")

    for _, unit in ipairs(mod.units) do
        per_module[mod.id].units = per_module[mod.id].units + 1
        local qs = Registry.getUnitQuestions(mod, unit.id)
        per_module[mod.id].questions = per_module[mod.id].questions + #qs
        w("")
        w("---- 单元 " .. unit.id .. "｜" .. unit.title .. "｜" .. #qs .. " 题 ----")

        for qi, q in ipairs(qs) do
            counts.total = counts.total + 1
            counts[q.kind] = (counts[q.kind] or 0) + 1
            per_module[mod.id].kinds[q.kind] = (per_module[mod.id].kinds[q.kind] or 0) + 1
            local where = mod.id .. "/" .. unit.id .. "#" .. qi .. " [" .. tostring(q.id) .. "]"

            nonEmpty(where, "prompt", q.prompt)
            scanBadText(where, q.prompt)
            scanBadText(where, q.hint)
            scanBadText(where, q.explain)
            checkUtf8(where, "prompt", q.prompt)
            checkUtf8(where, "hint", q.hint)
            checkUtf8(where, "explain", q.explain)
            checkUtf8(where, "answer_text", q.answer_text)

            if q.kind == "choice" then
                local opts = q.options or {}
                if #opts < 2 or #opts > 4 then
                    issue("HIGH", where, "选项数量异常: " .. #opts)
                end
                if type(q.answer) ~= "number" or q.answer < 1 or q.answer > #opts then
                    issue("HIGH", where, "answer 越界: " .. tostring(q.answer))
                end
                local seen = {}
                for oi, o in ipairs(opts) do
                    if trim(o) == "" then issue("HIGH", where, "选项 " .. oi .. " 为空") end
                    scanBadText(where, o)
                    checkUtf8(where, "option" .. oi, o)
                    local key = trim(o)
                    if seen[key] then
                        issue("HIGH", where, "选项重复「" .. key .. "」")
                    end
                    seen[key] = true
                end
                local ans_text = opts[q.answer]
                if ans_text ~= nil and trim(ans_text) == "" then
                    issue("HIGH", where, "正确答案文本为空")
                end
                w(string.format("[%s] %s", q.id, q.prompt))
                if q.hint and q.hint ~= "" then w("    提示: " .. q.hint) end
                for oi, o in ipairs(opts) do
                    w(string.format("    %s%d) %s", (oi == q.answer) and "★" or " ", oi, o))
                end
                if q.explain and q.explain ~= "" then w("    讲解: " .. q.explain) end

            elseif q.kind == "flashcard" then
                if q.hint and trim(q.hint) ~= "" then
                    -- hint should not merely repeat the prompt
                    if trim(q.hint) == trim(q.prompt) then
                        issue("MED", where, "hint 与 prompt 完全相同")
                    end
                    -- Every 组词 must actually contain the character being taught,
                    -- otherwise the hint defeats its purpose (found: 紫/葡萄, 粉/桃花).
                    for _, word in ipairs(splitBy(tostring(q.hint), "·")) do
                        local w = trim(word)
                        if w ~= "" and not w:find(tostring(q.prompt), 1, true) then
                            issue("HIGH", where, "组词「" .. w .. "」不含生字「" .. tostring(q.prompt) .. "」")
                        end
                    end
                end
                w(string.format("[%s] 大字: %s", q.id, q.prompt))
                if q.hint and q.hint ~= "" then w("    组词/提示: " .. q.hint) end
                if q.explain and q.explain ~= "" then w("    讲解: " .. q.explain) end

            elseif q.kind == "game" then
                local g = q.game or {}
                local gk = g.kind
                if gk == "match" then
                    local pairs_ = g.pairs or {}
                    if #pairs_ < 2 then issue("HIGH", where, "match 配对数不足: " .. #pairs_) end
                    local seenL, seenR = {}, {}
                    for pi, p in ipairs(pairs_) do
                        local l, r = tostring(p[1] or ""), tostring(p[2] or "")
                        if trim(l) == "" or trim(r) == "" then
                            issue("HIGH", where, "配对 " .. pi .. " 有空文本")
                        end
                        if g.pic then
                            -- 图片记忆配对：两侧是同一图标 key（记位置找相同）
                            if l ~= r then
                                issue("HIGH", where, "图片配对两侧应相同图标: " .. l .. " / " .. r)
                            end
                            local f = io.open(plugin_path .. "/images/" .. l .. ".png", "rb")
                            if not f then
                                issue("HIGH", where, "图片配对图标不存在: " .. l)
                            else
                                f:close()
                            end
                        else
                            if l == r then issue("HIGH", where, "配对左右相同: " .. l) end
                            if seenL[l] then issue("MED", where, "配对左侧重复: " .. l) end
                            if seenR[r] then issue("MED", where, "配对右侧重复: " .. r) end
                            seenL[l], seenR[r] = true, true
                            scanBadText(where, l); scanBadText(where, r)
                        end
                    end
                    w(string.format("[%s] %s (翻牌 %d 对)", q.id, q.prompt, #pairs_))
                    for pi, p in ipairs(pairs_) do
                        w(string.format("    %d) %s  <->  %s", pi, tostring(p[1]), tostring(p[2])))
                    end
                else
                    local cells = g.cells or {}
                    if #cells < 4 then issue("HIGH", where, "格子数不足: " .. #cells) end
                    for ci, c in ipairs(cells) do checkUtf8(where, "cell" .. ci, tostring(c)) end
                    for ti, t in ipairs(g.targets or {}) do checkUtf8(where, "target" .. ti, tostring(t)) end
                    if gk == "spot" then
                        local targets = g.targets or {}
                        if #targets == 0 then issue("HIGH", where, "spot 无目标") end
                        local cellset = {}
                        for _, c in ipairs(cells) do cellset[tostring(c)] = true end
                        for _, t in ipairs(targets) do
                            if not cellset[tostring(t)] then
                                issue("HIGH", where, "目标「" .. tostring(t) .. "」不在格子中")
                            end
                        end
                        -- count how many target cells exist; must be findable
                        local tset = {}
                        for _, t in ipairs(targets) do tset[tostring(t)] = true end
                        local avail = 0
                        for _, c in ipairs(cells) do
                            if tset[tostring(c)] then avail = avail + 1 end
                        end
                        if avail == 0 then issue("HIGH", where, "格子里没有任何目标") end
                        if avail < #targets then
                            issue("MED", where, string.format("目标数 %d 多于可点格 %d", #targets, avail))
                        end
                        if g.pic then
                            -- 图片版找一找：格子/目标都是图标 key，确认图片存在
                            local seen_ic = {}
                            for _, c in ipairs(cells) do
                                local key = tostring(c)
                                if not seen_ic[key] then
                                    seen_ic[key] = true
                                    local f = io.open(plugin_path .. "/images/" .. key .. ".png", "rb")
                                    if not f then
                                        issue("HIGH", where, "图片格子 icon 不存在: " .. key)
                                    else
                                        f:close()
                                    end
                                end
                            end
                            for _, t in ipairs(targets) do
                                local f = io.open(plugin_path .. "/images/" .. tostring(t) .. ".png", "rb")
                                if not f then
                                    issue("HIGH", where, "图片目标 icon 不存在: " .. tostring(t))
                                else
                                    f:close()
                                end
                            end
                        end
                        w(string.format("[%s] %s (找一找, %d 格, 目标 %d 个, 最多错 %s)",
                            q.id, q.prompt, #cells, #targets, tostring(g.max_wrong or 3)))
                        w("    格子: " .. table.concat((function()
                            local t = {}
                            for i, c in ipairs(cells) do t[i] = tostring(c) end
                            return t
                        end)(), " "))
                        w("    目标: " .. table.concat((function()
                            local t = {}
                            for i, c in ipairs(targets) do t[i] = tostring(c) end
                            return t
                        end)(), " "))
                    elseif gk == "sum10" then
                        local ts = g.target_sum or 10
                        local nums = {}
                        for i, c in ipairs(cells) do nums[i] = tonumber(c) end
                        local solvable = false
                        for i = 1, #nums do
                            for j = i + 1, #nums do
                                if nums[i] and nums[j] and (nums[i] + nums[j]) == ts then
                                    solvable = true
                                end
                            end
                        end
                        if not solvable then
                            issue("HIGH", where, "凑数游戏无解 (target=" .. ts .. ")")
                        end
                        w(string.format("[%s] %s (凑 %s, %d 格)", q.id, q.prompt, tostring(ts), #cells))
                        w("    格子: " .. table.concat((function()
                            local t = {}
                            for i, c in ipairs(cells) do t[i] = tostring(c) end
                            return t
                        end)(), " "))
                    else
                        issue("MED", where, "未知游戏类型: " .. tostring(gk))
                        w(string.format("[%s] %s (未知类型 %s)", q.id, q.prompt, tostring(gk)))
                    end
                end
                if q.hint and q.hint ~= "" then w("    提示: " .. q.hint) end

            elseif q.kind == "pic_choice" then
                local opts = q.options or {}
                if #opts < 2 or #opts > 4 then
                    issue("HIGH", where, "图片选项数量异常: " .. #opts)
                end
                if type(q.answer) ~= "number" or q.answer < 1 or q.answer > #opts then
                    issue("HIGH", where, "answer 越界: " .. tostring(q.answer))
                end
                local seen = {}
                for oi, o in ipairs(opts) do
                    if type(o) ~= "table" or type(o.icon) ~= "string" or o.icon == "" then
                        issue("HIGH", where, "图片选项 " .. oi .. " 缺少 icon")
                    else
                        local okey = o.icon .. "|" .. tostring(o.scale or 1)
                        if seen[okey] then
                            issue("HIGH", where, "图片选项重复「" .. okey .. "」")
                        end
                        seen[okey] = true
                        if o.scale ~= nil and (type(o.scale) ~= "number" or o.scale <= 0 or o.scale > 2) then
                            issue("HIGH", where, "图片选项 scale 异常: " .. tostring(o.scale))
                        end
                        local f = io.open(plugin_path .. "/images/" .. o.icon .. ".png", "rb")
                        if not f then
                            issue("HIGH", where, "图片 icon 不存在: " .. o.icon)
                        else
                            f:close()
                        end
                    end
                    scanBadText(where, o.label)
                    checkUtf8(where, "option" .. oi, o.label)
                end
                if q.visual_icon then
                    local f = io.open(plugin_path .. "/images/" .. q.visual_icon .. ".png", "rb")
                    if not f then
                        issue("HIGH", where, "visual_icon 不存在: " .. tostring(q.visual_icon))
                    else
                        f:close()
                    end
                end
                w(string.format("[%s] %s（图片题）", q.id, q.prompt))
                if q.visual_icon then w("    看图: [" .. q.visual_icon .. "]") end
                for oi, o in ipairs(opts) do
                    w(string.format("    %s%d) [%s] %s", (oi == q.answer) and "★" or " ", oi,
                        tostring(o.icon), tostring(o.label or "")))
                end
                if q.explain and q.explain ~= "" then w("    讲解: " .. q.explain) end

            elseif q.kind == "flip" then
                w(string.format("[%s] %s", q.id, q.prompt))
                if q.answer_text then w("    答案: " .. q.answer_text) end
            else
                issue("MED", where, "未知题型: " .. tostring(q.kind))
            end
        end
    end
end

-- ---------------------------------------------------------------- report
w("")
w("================================================================")
w("自动检查汇总")
w("================================================================")
local high, med = 0, 0
for _, it in ipairs(issues) do
    if it.sev == "HIGH" then high = high + 1 else med = med + 1 end
end
w(string.format("题目总数: %d（choice=%d pic_choice=%d flashcard=%d game=%d flip=%d）",
    counts.total, counts.choice or 0, counts.pic_choice or 0, counts.flashcard or 0,
    counts.game or 0, counts.flip or 0))
w(string.format("自动发现: HIGH=%d  MED=%d", high, med))
w("")
for _, it in ipairs(issues) do
    w(string.format("[%s] %s | %s", it.sev, it.where, it.msg))
end

out:close()

print(string.format("content audit: %d questions, HIGH=%d MED=%d -> %s",
    counts.total, high, med, OUT_PATH))
for id, info in pairs(per_module) do
    local kk = {}
    for k, v in pairs(info.kinds) do kk[#kk + 1] = k .. "=" .. v end
    table.sort(kk)
    print(string.format("  %-8s %-6s %2d 单元 %4d 题  %s",
        id, info.name, info.units, info.questions, table.concat(kk, " ")))
end
if load_errors and #load_errors > 0 then
    print("MODULE LOAD ERRORS:")
    for _, e in ipairs(load_errors) do print("  " .. tostring(e)) end
end
