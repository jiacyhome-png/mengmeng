-- Ebbinghaus spaced repetition engine & practice session manager for mengmeng.koplugin.
-- Pure Lua (no UI dependencies) so it can be thoroughly unit-tested offline.
local ShiziSRS = {}

-- Day-friendly Ebbinghaus memory curve intervals (subtract 4h so evening practice
-- is reliably due the next evening even if started slightly earlier).
ShiziSRS.INTERVALS = {
    [1] = 20 * 3600,             -- Stage 1: 1 天后复习
    [2] = (2 * 24 - 4) * 3600,   -- Stage 2: 2 天后复习
    [3] = (4 * 24 - 4) * 3600,   -- Stage 3: 4 天后复习
    [4] = (7 * 24 - 4) * 3600,   -- Stage 4: 7 天后复习
    [5] = (15 * 24 - 4) * 3600,  -- Stage 5: 15 天后复习
    [6] = (30 * 24 - 4) * 3600,  -- Stage 6: 30 天后复习
    [7] = (60 * 24 - 4) * 3600,  -- Stage 7: 60 天后复习（已掌握）
}

ShiziSRS.STAGE_LABELS = {
    [0] = "立即强化",
    [1] = "1天后复习",
    [2] = "2天后复习",
    [3] = "4天后复习",
    [4] = "7天后复习",
    [5] = "15天后复习",
    [6] = "30天后复习",
    [7] = "60天后复习",
}

ShiziSRS.MASTERED_STAGE = 5
ShiziSRS.MAX_IN_SESSION_RETRIES = 2
ShiziSRS.RETRY_OFFSET = 4 -- re-insert missed card 3-4 cards later

local function cloneRecord(r)
    if not r then
        return nil
    end
    return {
        id = r.id,
        stage = r.stage,
        seen = r.seen,
        know = r.know,
        unknow = r.unknow,
        streak = r.streak,
        lapsed = r.lapsed,
        last_time = r.last_time,
        due_time = r.due_time,
    }
end

function ShiziSRS.newRecord(id)
    return {
        id = id,
        stage = 0,
        seen = 0,
        know = 0,
        unknow = 0,
        streak = 0,
        lapsed = false,
        last_time = 0,
        due_time = 0,
    }
end

function ShiziSRS.cloneRecord(r)
    return cloneRecord(r)
end

-- Classify a character's current memory status.
function ShiziSRS.classify(rec, now)
    now = now or os.time()
    if not rec or (rec.seen or 0) == 0 then
        return "new"
    end
    if (rec.due_time or 0) <= now then
        if (rec.stage or 0) == 0 or rec.lapsed then
            return "due_hard"
        end
        return "due"
    end
    if (rec.stage or 0) >= ShiziSRS.MASTERED_STAGE then
        return "mastered"
    end
    return "learning"
end

-- Update SRS record for a single answer.
-- session_missed_before: true if this character was already marked ✕ earlier in this session.
function ShiziSRS.recordAnswer(records, id, is_known, now, session_missed_before)
    now = now or os.time()
    local rec = cloneRecord(records[id]) or ShiziSRS.newRecord(id)
    local was_new = (rec.seen == 0)

    rec.seen = rec.seen + 1
    rec.last_time = now

    if not is_known then
        rec.unknow = rec.unknow + 1
        rec.streak = 0
        rec.stage = 0
        rec.lapsed = true
        rec.due_time = now -- Immediately due for reinforcement
    else
        rec.know = rec.know + 1
        rec.streak = rec.streak + 1
        if session_missed_before then
            -- Missed earlier in this session and now recalled: enter Ebbinghaus Stage 1 (tomorrow).
            rec.stage = 1
            rec.due_time = now + ShiziSRS.INTERVALS[1]
        elseif was_new and not rec.lapsed then
            -- Brand-new character recognized cleanly on first sight: jump to Stage 2 (2 days).
            rec.stage = 2
            rec.due_time = now + ShiziSRS.INTERVALS[2]
        else
            -- Graduated review step along Ebbinghaus curve (1 -> 2 -> 4 -> 7 -> 15 -> 30 -> 60 days).
            local next_stage = math.min((rec.stage or 0) + 1, #ShiziSRS.INTERVALS)
            rec.stage = next_stage
            rec.due_time = now + ShiziSRS.INTERVALS[next_stage]
        end
    end

    records[id] = rec
    return rec
end

-- Compute summary statistics over a list of items.
function ShiziSRS.computeStats(items, records, now)
    now = now or os.time()
    local stats = {
        total = #items,
        new_count = 0,
        due_count = 0,
        hard_due_count = 0,
        learning_count = 0,
        mastered_count = 0,
        ever_missed_count = 0,
        weak_count = 0,
        seen_count = 0,
    }
    for _, item in ipairs(items) do
        local rec = records[item.id]
        local st = ShiziSRS.classify(rec, now)
        if st == "new" then
            stats.new_count = stats.new_count + 1
        elseif st == "due_hard" then
            stats.due_count = stats.due_count + 1
            stats.hard_due_count = stats.hard_due_count + 1
            stats.seen_count = stats.seen_count + 1
        elseif st == "due" then
            stats.due_count = stats.due_count + 1
            stats.seen_count = stats.seen_count + 1
        elseif st == "mastered" then
            stats.mastered_count = stats.mastered_count + 1
            stats.seen_count = stats.seen_count + 1
        else
            stats.learning_count = stats.learning_count + 1
            stats.seen_count = stats.seen_count + 1
        end
        if rec and rec.seen > 0 then
            if rec.unknow > 0 or rec.lapsed then
                stats.ever_missed_count = stats.ever_missed_count + 1
            end
            if rec.stage == 0 or (rec.lapsed and rec.stage < ShiziSRS.MASTERED_STAGE) then
                stats.weak_count = stats.weak_count + 1
            end
        end
    end
    return stats
end

-- Fisher-Yates shuffle (in-place) with optional custom random function for deterministic tests.
local function shuffleList(list, rand_fn)
    rand_fn = rand_fn or math.random
    for i = #list, 2, -1 do
        local j = rand_fn(1, i)
        list[i], list[j] = list[j], list[i]
    end
end

-- Sort priority for due / weak cards:
-- 1. Unrecovered misses (stage == 0) first
-- 2. Higher unknow count first
-- 3. Lower stage first
-- 4. Earlier due_time (most overdue) first
-- 5. Original textbook order as deterministic tie-breaker
local function makeDueComparator(records, orig_order)
    return function(a, b)
        local ra = records[a.id]
        local rb = records[b.id]
        local sa = ra and ra.stage or 0
        local sb = rb and rb.stage or 0
        local a_zero = (sa == 0) and 0 or 1
        local b_zero = (sb == 0) and 0 or 1
        if a_zero ~= b_zero then
            return a_zero < b_zero
        end
        local ua = ra and ra.unknow or 0
        local ub = rb and rb.unknow or 0
        if ua ~= ub then
            return ua > ub
        end
        if sa ~= sb then
            return sa < sb
        end
        local da = ra and ra.due_time or 0
        local db = rb and rb.due_time or 0
        if da ~= db then
            return da < db
        end
        return (orig_order[a.id] or 0) < (orig_order[b.id] or 0)
    end
end

-- Build ordered item queue for a practice mode:
--   "unit"     : due cards (memory curve priority) -> new cards
--   "review"   : only currently due cards (memory curve priority)
--   "mistakes" : weak / previously missed cards (stage == 0 or lapsed and not mastered)
--   "all_unit" : due cards -> new cards -> remaining cards (for early re-practice)
function ShiziSRS.buildQueue(items, records, opts)
    opts = opts or {}
    local mode = opts.mode or "unit"
    local now = opts.now or os.time()
    local shuffle_new = opts.shuffle_new or false
    local rand_fn = opts.rand_fn

    local orig_order = {}
    for idx, item in ipairs(items) do
        orig_order[item.id] = idx
    end

    local due_list = {}
    local new_list = {}
    local later_list = {}
    local weak_list = {}

    for _, item in ipairs(items) do
        local rec = records[item.id]
        local st = ShiziSRS.classify(rec, now)
        if st == "due_hard" or st == "due" then
            due_list[#due_list + 1] = item
        elseif st == "new" then
            new_list[#new_list + 1] = item
        else
            later_list[#later_list + 1] = item
        end
        if rec and rec.seen > 0 and (rec.stage == 0 or (rec.lapsed and rec.stage < ShiziSRS.MASTERED_STAGE)) then
            weak_list[#weak_list + 1] = item
        end
    end

    local cmp = makeDueComparator(records, orig_order)
    table.sort(due_list, cmp)
    table.sort(weak_list, cmp)

    if shuffle_new then
        shuffleList(new_list, rand_fn)
        shuffleList(later_list, rand_fn)
    end

    local chosen = {}
    if mode == "review" then
        chosen = due_list
    elseif mode == "mistakes" then
        chosen = weak_list
    elseif mode == "all_unit" then
        for _, it in ipairs(due_list) do chosen[#chosen + 1] = it end
        for _, it in ipairs(new_list) do chosen[#chosen + 1] = it end
        for _, it in ipairs(later_list) do chosen[#chosen + 1] = it end
    else -- "unit"
        for _, it in ipairs(due_list) do chosen[#chosen + 1] = it end
        for _, it in ipairs(new_list) do chosen[#chosen + 1] = it end
    end

    local queue = {}
    for _, item in ipairs(chosen) do
        local rec = records[item.id]
        local st = ShiziSRS.classify(rec, now)
        queue[#queue + 1] = {
            item = item,
            is_retry = false,
            retry_count = 0,
            initial_status = st,
        }
    end
    return queue
end

-- Practice Session state machine (with in-session reinforcement + full undo).
local Session = {}
Session.__index = Session
ShiziSRS.Session = Session

function Session.new(opts)
    local queue = opts.queue or ShiziSRS.buildQueue(opts.items or {}, opts.records or {}, opts)
    return setmetatable({
        title = opts.title or "识字练习",
        records = opts.records or {},
        queue = queue,
        index = 1,
        initial_total = #queue,
        max_retries = opts.max_retries or ShiziSRS.MAX_IN_SESSION_RETRIES,
        retry_offset = opts.retry_offset or ShiziSRS.RETRY_OFFSET,
        -- Per-session analytics (tracked per unique character ID)
        session_missed = {},   -- id -> true if missed at least once in this session
        first_try_know = 0,    -- unique chars recognized on first attempt in this session
        first_try_unknow = 0,  -- unique chars missed on first attempt in this session
        recalled_after_miss = {}, -- id -> true if missed then later recognized in this session
        answered_steps = 0,
        undo_stack = {},
    }, Session)
end

function Session:current()
    return self.queue[self.index]
end

function Session:isFinished()
    return self.index > #self.queue
end

function Session:canUndo()
    return #self.undo_stack > 0
end

function Session:progress()
    local total = #self.queue
    local current_pos = math.min(self.index, total)
    return {
        current = current_pos,
        total = total,
        initial_total = self.initial_total,
        remaining = math.max(0, total - self.index + 1),
        first_try_know = self.first_try_know,
        first_try_unknow = self.first_try_unknow,
        answered_steps = self.answered_steps,
    }
end

local function shallowCopyQueue(q)
    local out = {}
    for i = 1, #q do
        local c = q[i]
        out[i] = {
            item = c.item,
            is_retry = c.is_retry,
            retry_count = c.retry_count,
            initial_status = c.initial_status,
        }
    end
    return out
end

local function shallowCopyMap(m)
    local out = {}
    for k, v in pairs(m) do
        out[k] = v
    end
    return out
end

function Session:answer(is_known, now)
    local card = self:current()
    if not card then
        return nil
    end
    now = now or os.time()
    local id = card.item.id

    -- Save complete undo snapshot
    self.undo_stack[#self.undo_stack + 1] = {
        id = id,
        prev_record = cloneRecord(self.records[id]),
        index = self.index,
        queue = shallowCopyQueue(self.queue),
        session_missed = shallowCopyMap(self.session_missed),
        recalled_after_miss = shallowCopyMap(self.recalled_after_miss),
        first_try_know = self.first_try_know,
        first_try_unknow = self.first_try_unknow,
        answered_steps = self.answered_steps,
    }

    local missed_before = self.session_missed[id] and true or false
    local rec = ShiziSRS.recordAnswer(self.records, id, is_known, now, missed_before)

    self.answered_steps = self.answered_steps + 1

    if not card.is_retry then
        if is_known then
            self.first_try_know = self.first_try_know + 1
        else
            self.first_try_unknow = self.first_try_unknow + 1
        end
    else
        if is_known then
            self.recalled_after_miss[id] = true
        end
    end

    local scheduled_retry = false
    if not is_known then
        self.session_missed[id] = true
        if card.retry_count < self.max_retries then
            local retry_card = {
                item = card.item,
                is_retry = true,
                retry_count = card.retry_count + 1,
                initial_status = "due_hard",
            }
            local remaining_after = #self.queue - self.index
            local insert_pos
            if remaining_after == 0 then
                -- Only card left: re-present once more immediately so child gets a second try
                insert_pos = self.index + 1
            else
                insert_pos = math.min(#self.queue + 1, self.index + self.retry_offset)
            end
            table.insert(self.queue, insert_pos, retry_card)
            scheduled_retry = true
        end
    end

    self.index = self.index + 1

    return {
        record = rec,
        scheduled_retry = scheduled_retry,
        finished = self:isFinished(),
        next_card = self:current(),
    }
end

function Session:undo()
    local snap = table.remove(self.undo_stack)
    if not snap then
        return false
    end
    self.records[snap.id] = snap.prev_record
    self.index = snap.index
    self.queue = snap.queue
    self.session_missed = snap.session_missed
    self.recalled_after_miss = snap.recalled_after_miss
    self.first_try_know = snap.first_try_know
    self.first_try_unknow = snap.first_try_unknow
    self.answered_steps = snap.answered_steps
    return true
end

function Session:summary()
    local missed_items = {}
    local seen_miss = {}
    for _, c in ipairs(self.queue) do
        local id = c.item.id
        if self.session_missed[id] and not seen_miss[id] then
            seen_miss[id] = true
            missed_items[#missed_items + 1] = c.item
        end
    end
    local recovered_count = 0
    for _ in pairs(self.recalled_after_miss) do
        recovered_count = recovered_count + 1
    end
    return {
        total_unique = self.initial_total,
        first_try_know = self.first_try_know,
        first_try_unknow = self.first_try_unknow,
        recovered_count = recovered_count,
        missed_items = missed_items,
        answered_steps = self.answered_steps,
    }
end

return ShiziSRS
