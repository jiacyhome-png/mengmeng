-- 小小启蒙家 — 互动游戏纯逻辑（无 UI / 无 KOReader 依赖，可离线单测）。
--
-- 从 QuizScreen:renderGame 中抽出的状态机：
--   spot  找一找（明牌网格中找出全部目标）
--   match 翻牌配对（翻两张，配对成功/错配锁定 0.8s）
--   sum10 凑数（选两数之和等于目标）
--
-- 状态表 st 的字段（保持与原实现一致，测试与旧调用方均依赖）：
--   _kind, kind, cells, targets, matched, flips, picked, cleared, sel,
--   wrong, done, lock, total_pairs, max_wrong, target_sum, show_all, win_at
--
-- UI 层（QuizScreen）只负责：渲染、计时（错配解锁 0.8s / 胜利展示 3s）、提交答案。

local Game = {}

local function countKeyed(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

-- 选中的个数（sel 是稀疏表）
local function countSel(t)
    local n = 0
    for _, v in pairs(t or {}) do
        if v then n = n + 1 end
    end
    return n
end

-- picked 以格号为键（稀疏表），不能用 # 求长度
local function countPicked(picked)
    local n = 0
    for _, v in pairs(picked or {}) do
        if v then n = n + 1 end
    end
    return n
end

function Game.isFlipped(flips, idx)
    for _, f in ipairs(flips or {}) do
        if f == idx then return true end
    end
    return false
end

-- 新建一局的状态表（含洗牌/目标统计等初始化）。
-- opts.max_wrong 可覆盖题目自带的失误上限（如 3 岁模式放宽到 6）。
function Game.new(question, opts)
    opts = opts or {}
    local g = (question and question.game) or {}
    local kind = g.kind or "spot"
    local st = {
        _kind = kind,
        kind = kind,
        flips = {},
        matched = {},
        picked = {},
        cleared = {},
        sel = {},
        wrong = 0,
        done = false,
        lock = false,
        max_wrong = opts.max_wrong or g.max_wrong or ((kind == "match") and 4 or 3),
        target_sum = g.target_sum or 10,
    }
    if kind == "match" then
        local pairs = g.pairs or {}
        local deck = {}
        for i, p in ipairs(pairs) do
            deck[#deck + 1] = { pair = i, text = p[1] or "" }
            deck[#deck + 1] = { pair = i, text = p[2] or "" }
        end
        for i = #deck, 2, -1 do
            local j = math.random(1, i)
            deck[i], deck[j] = deck[j], deck[i]
        end
        st.cells = deck
        st.total_pairs = #pairs
    elseif kind == "sum10" then
        st.cells = {}
        for i, v in ipairs(g.cells or {}) do st.cells[i] = tostring(v) end
        st.total_pairs = math.floor(#st.cells / 2)
    else
        st.cells = {}
        for i, v in ipairs(g.cells or {}) do st.cells[i] = tostring(v) end
        st.targets = {}
        local target_set = {}
        for _, t in ipairs(g.targets or {}) do
            local ts = tostring(t)
            st.targets[#st.targets + 1] = ts
            target_set[ts] = true
        end
        local target_count = 0
        for i = 1, #st.cells do
            if target_set[st.cells[i]] then target_count = target_count + 1 end
        end
        st.total_pairs = math.max(1, target_count)
    end
    return st
end

-- 格子显示文本
function Game.cellLabel(cell)
    if type(cell) == "table" then return tostring(cell.text or "") end
    return tostring(cell)
end

-- 格子视觉状态：hidden / shown / matched / open
function Game.cellState(st, idx)
    local kind = st.kind or st._kind
    local cells = st.cells or {}
    local cell = cells[idx]
    local pair_id = (type(cell) == "table") and cell.pair or nil
    local state = "open" -- face-up for spot / sum10
    if kind == "match" then
        if pair_id and st.matched[pair_id] then
            state = "matched"
        elseif Game.isFlipped(st.flips, idx) or st.show_all then
            state = "shown"
        else
            state = "hidden"
        end
    elseif kind == "spot" then
        if st.picked[idx] or st.show_all then state = "matched" end
    elseif kind == "sum10" then
        if st.cleared[idx] or st.show_all then
            state = "matched"
        elseif st.sel[idx] then
            state = "shown"
        end
    end
    return state
end

-- 题干（spot 多目标时附带"已找到 x/y"）
function Game.promptText(st, base_prompt)
    local kind = st.kind or st._kind
    if kind == "spot" and (st.total_pairs or 1) > 1 then
        local found = countPicked(st.picked)
        return string.format("%s（已找到 %d/%d）", base_prompt,
            math.min(found, st.total_pairs), st.total_pairs)
    end
    return base_prompt
end

-- 提示行（含"失误 x/y"）
function Game.hintText(st, question)
    local hint = (question and question.hint) or ""
    if (st.wrong or 0) > 0 then
        hint = hint .. string.format("   （失误 %d/%d）", st.wrong, st.max_wrong or 3)
    end
    return hint
end

local function finish(st, success)
    if st.done then return { changed = false } end
    st.done = true
    st.lock = false
    if success then
        st.show_all = true
    end
    return { changed = true, event = success and "win" or "lose",
        finish = success and "win" or "lose" }
end

-- 点击第 idx 格。返回：
--   { changed = bool, event = "hit|wrong|flip|match|mismatch|select|deselect|cleared|win|lose",
--     finish = "win"|"lose"|nil,          -- 本局结束（UI 负责庆祝/失败反馈）
--     relock_delay = 0.8|nil }            -- 错配锁定，UI 需在延时后调用 Game.unlock(st)
-- 未产生变化的点击（已配对/已翻/已清除/锁定/已结束）返回 changed=false，UI 无需重绘。
function Game.tap(st, idx)
    if not st or st.done or st.lock then return { changed = false } end
    local cells = st.cells or {}
    local cell = cells[idx]
    if cell == nil then return { changed = false } end
    local kind = st.kind or st._kind

    if kind == "spot" then
        local label = Game.cellLabel(cell)
        local is_hit = false
        for _, t in ipairs(st.targets or {}) do
            if t == label and not st.picked[idx] then is_hit = true; break end
        end
        if is_hit then
            st.picked[idx] = true
            if countPicked(st.picked) >= (st.total_pairs or 1) then
                return finish(st, true)
            end
            return { changed = true, event = "hit" }
        end
        st.wrong = (st.wrong or 0) + 1
        if st.wrong >= (st.max_wrong or 3) then
            return finish(st, false)
        end
        return { changed = true, event = "wrong" }

    elseif kind == "match" then
        local pair_id = (type(cell) == "table") and cell.pair or nil
        if pair_id and st.matched[pair_id] then return { changed = false } end
        if Game.isFlipped(st.flips, idx) then return { changed = false } end
        if #st.flips >= 2 then return { changed = false } end
        st.flips[#st.flips + 1] = idx
        if #st.flips == 2 then
            local a, b = st.flips[1], st.flips[2]
            local pa = cells[a] and cells[a].pair
            local pb = cells[b] and cells[b].pair
            if pa and pa == pb then
                st.matched[pa] = true
                st.flips = {}
                if countKeyed(st.matched) >= (st.total_pairs or 1) then
                    return finish(st, true)
                end
                return { changed = true, event = "match" }
            end
            st.wrong = (st.wrong or 0) + 1
            st.lock = true -- 先亮着两张，等 UI 延时后翻回
            return { changed = true, event = "mismatch", relock_delay = 0.8 }
        end
        return { changed = true, event = "flip" }

    elseif kind == "sum10" then
        if st.cleared[idx] then return { changed = false } end
        if st.sel[idx] then
            st.sel[idx] = nil
            return { changed = true, event = "deselect" }
        end
        if countSel(st.sel) >= 2 then return { changed = false } end
        st.sel[idx] = true
        if countSel(st.sel) == 2 then
            local nums = {}
            for i, v in pairs(st.sel) do
                if v then nums[#nums + 1] = tonumber(cells[i]) or 0 end
            end
            if (nums[1] + nums[2]) == (st.target_sum or 10) then
                for i in pairs(st.sel) do st.cleared[i] = true end
                st.sel = {}
                local cleared_count = 0
                for i = 1, #cells do
                    if st.cleared[i] then cleared_count = cleared_count + 1 end
                end
                if cleared_count >= #cells then
                    return finish(st, true)
                end
                return { changed = true, event = "cleared" }
            end
            st.sel = {}
            st.wrong = (st.wrong or 0) + 1
            if st.wrong >= (st.max_wrong or 3) then
                return finish(st, false)
            end
            return { changed = true, event = "wrong" }
        end
        return { changed = true, event = "select" }
    end
    return { changed = false }
end

-- 错配延时结束：翻回两张并解锁。
-- 返回 "lose" 表示本次失误已达上限（UI 走失败反馈）；"ok" 表示继续；
-- nil 表示已结束/状态已离开，UI 什么都不做。
function Game.unlock(st)
    if not st or st.done then return nil end
    st.flips = {}
    st.lock = false
    if (st.wrong or 0) >= (st.max_wrong or 4) then
        return "lose"
    end
    return "ok"
end

return Game
