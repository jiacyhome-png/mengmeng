-- Universal practice screen for mengmeng.koplugin.
-- Renders any Question from the uniform contract:
--   kind = "flashcard" | "choice" | "flip" | "game"
-- with Ebbinghaus SRS integration, undo, cheerful feedback and interactive games.

local Blitbuffer = require("ffi/blitbuffer")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local ButtonDialog = require("ui/widget/buttondialog")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local OverlapGroup = require("ui/widget/overlapgroup")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local UI = require("mengmeng_ui")
local Rewards = require("mengmeng_rewards")
local Screen = Device.screen

local TAP_DEBOUNCE = 0.15       -- wall-clock seconds
local ADVANCE_DEBOUNCE = 0.12   -- continue button reacts promptly on e-ink
local FULL_REFRESH_EVERY = 10

local QuizScreen = InputContainer:extend{
    session = nil,
    prefs = nil,
    rewards_state = nil,
    on_rewards_change = nil,
    on_save = nil,
    on_close = nil,
    on_retry_missed = nil,
    on_open_frontlight = nil,
}

-- A single cell inside an interactive game grid.
-- "hidden" = face-down card back ("?"); "open" / "shown" / "matched" show label.
local GameCell = InputContainer:extend{
    width = 120,
    height = 100,
    label = "",
    state = "open", -- hidden | open | shown | matched | wrong
    font_name = "cfont",
    on_tap = nil,
}

function GameCell:init()
    self._last_tap = 0
    local bg, fg = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK
    if self.state == "matched" then
        bg, fg = Blitbuffer.COLOR_GRAY_E, Blitbuffer.COLOR_GRAY_3
    elseif self.state == "shown" then
        bg = Blitbuffer.COLOR_GRAY_D
    elseif self.state == "wrong" then
        bg = Blitbuffer.COLOR_GRAY_D
    elseif self.state == "open" then
        bg = Blitbuffer.COLOR_WHITE
    end
    local border = math.max(2, Screen:scaleBySize(2))
    local shown_text = (self.state == "hidden") and "?" or tostring(self.label)
    local label_w = UI.makeFittedText(
        shown_text,
        self.font_name,
        math.floor(Screen:scaleBySize(30)),
        self.width - border * 2 - 8,
        self.height - border * 2 - 8,
        { bold = true, fgcolor = fg }
    )
    self.frame = FrameContainer:new{
        bordersize = border,
        color = Blitbuffer.COLOR_BLACK,
        background = bg,
        radius = Screen:scaleBySize(8),
        padding = 0,
        margin = 0,
        CenterContainer:new{
            dimen = Geom:new{ w = self.width - border * 2, h = self.height - border * 2 },
            label_w,
        },
    }
    self.dimen = self.frame:getSize()
    self[1] = self.frame
    self.ges_events = {
        TapCell = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
    }
end

function GameCell:onTapCell()
    if self.state == "matched" then return true end
    -- Instance-level debounce: each rebuilt cell is a fresh object, so a new
    -- question can never inherit a stale lock from the previous one.
    local now = UI.nowSec()
    if now - (self._last_tap or 0) < TAP_DEBOUNCE then return true end
    self._last_tap = now
    if self.on_tap then self.on_tap() end
    return true
end

function QuizScreen:init()
    self.covers_fullscreen = true
    self.stop_events_propagation = true
    self.font_name = UI.getCjkFont(self.prefs and self.prefs.font_name)
    self.rewards_state = self.rewards_state or Rewards.newState()
    self._last_action = 0
    self._last_advance = 0
    self._flipped = false
    self._feedback = nil
    self._game_state = nil
    self._closed = false
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
    self:rebuild(true)
end

function QuizScreen:onShow()
    UIManager:setDirty(self, function() return "flashui", self.dimen end)
    return true
end

function QuizScreen:onScreenResize()
    self:rebuild(false)
    return true
end

function QuizScreen:currentCard()
    return self.session and self.session:current() or nil
end

function QuizScreen:currentQuestion()
    local card = self:currentCard()
    return card and card.item or nil
end

function QuizScreen:debounceOk(min_gap)
    local now = UI.nowSec()
    if now - (self._last_action or 0) < (min_gap or TAP_DEBOUNCE) then return false end
    self._last_action = now
    return true
end

local function resetTransient(self)
    self._flipped = false
    self._feedback = nil
    self._game_state = nil
end

-- Show cheerful feedback first; SRS answer is committed on "继续下一题".
function QuizScreen:submitAnswer(is_known, chosen_text, right_text)
    if self._feedback then return end -- already showing feedback; also prevents double submit
    -- Debounce lives at button/cell entry points (instance-level), never here.
    local q = self:currentQuestion()
    if not q then return end
    -- Snapshot rewards so "撤销" can roll back this answer instead of farming stars.
    local before = Rewards.snapshot(self.rewards_state)
    local reward = Rewards.recordAnswer(self.rewards_state, is_known == true)
    if self.on_rewards_change then self.on_rewards_change(self.rewards_state) end
    resetTransient(self)
    self._feedback = {
        correct = (is_known == true),
        reward = reward,
        rewards_before = before,
        explain = q.explain or "",
        prompt = q.prompt,
        chosen = chosen_text,
        right_text = right_text,
        is_last = false,
    }
    self:rebuild(false)
end

function QuizScreen:advance()
    local now = UI.nowSec()
    if now - (self._last_advance or 0) < ADVANCE_DEBOUNCE then return end
    self._last_advance = now
    local fb = self._feedback
    if not fb then return end
    self.session:answer(fb.correct)
    if self.on_save then self.on_save() end
    resetTransient(self)
    if self.session:isFinished() then
        self:showSummary()
    else
        self:rebuild(false)
    end
    return true
end

function QuizScreen:undo()
    if not self:debounceOk() then return end
    if self._feedback then
        -- Feedback not committed yet: roll back stars/combo and return to the question.
        local before = self._feedback.rewards_before
        if before then
            Rewards.restore(self.rewards_state, before)
            if self.on_rewards_change then self.on_rewards_change(self.rewards_state) end
        end
        resetTransient(self)
        self:rebuild(false)
        return
    end
    if self.session:undo() then
        if self.on_save then self.on_save() end
        resetTransient(self)
        self:rebuild(false)
    end
end

function QuizScreen:showSummary()
    local s = self.session:summary()
    local lines = {
        string.format("本轮完成 %d 题", s.total_unique or 0),
        string.format("一次答对：%d 题", s.first_try_know or 0),
        string.format("需要加强：%d 题", s.first_try_unknow or 0),
        string.format("纠错后记住：%d 题", s.recovered_count or 0),
    }
    local buttons = {}
    if s.missed_items and #s.missed_items > 0 and self.on_retry_missed then
        buttons[#buttons + 1] = {{ text = "只练错题（" .. #s.missed_items .. "题）", callback = function()
            UIManager:close(self._summary_dialog)
            self._summary_dialog = nil
            self.on_retry_missed(s.missed_items)
        end }}
    end
    buttons[#buttons + 1] = {{ text = "返回", callback = function()
        UIManager:close(self._summary_dialog)
        self._summary_dialog = nil
        if self.on_close then self.on_close() end
    end }}
    self._summary_dialog = ButtonDialog:new{
        title = "练习完成 · 真棒！",
        text = table.concat(lines, "\n"),
        buttons = buttons,
    }
    UIManager:show(self._summary_dialog)
end

function QuizScreen:onClose()
    self._closed = true
    if self._summary_dialog then
        UIManager:close(self._summary_dialog)
        self._summary_dialog = nil
    end
    UIManager:close(self)
    if self.on_close then self.on_close() end
    return true
end

function QuizScreen:onCloseWidget()
    self._closed = true
    if self[1] then self[1]:free(); self[1] = nil end
    UIManager:setDirty(nil, "ui")
end

-- ============================================================
-- Question renderers
-- ============================================================

function QuizScreen:renderFlashcard(q, max_w, max_h)
    local content = VerticalGroup:new{ align = "center" }
    local grid = q.visual and q.visual.grid
    local glyph_px = math.min(math.floor(max_h * 0.58), math.floor(Screen:scaleBySize(150)))
    if grid then
        local size = math.min(math.floor(max_w * 0.72), math.floor(max_h * 0.68), math.floor(Screen:scaleBySize(300)))
        local glyph = UI.makeFittedText(q.prompt, self.font_name, math.floor(size * 0.68), size - 24, size - 24,
            { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
        content[#content + 1] = FrameContainer:new{
            bordersize = 0, padding = 0, margin = 0, background = Blitbuffer.COLOR_WHITE,
            OverlapGroup:new{
                dimen = Geom:new{ w = size, h = size },
                UI.GridWidget:new{ size = size },
                CenterContainer:new{ dimen = Geom:new{ w = size, h = size }, glyph },
            },
        }
    else
        content[#content + 1] = UI.makeFittedText(q.prompt, self.font_name, glyph_px, max_w, math.floor(max_h * 0.62),
            { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
    end
    if q.hint and q.hint ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(18) }
        content[#content + 1] = UI.makeFittedText(q.hint, "cfont",
            math.floor(Screen:scaleBySize(24)), max_w, math.floor(max_h * 0.16),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 })
    end
    return content
end

function QuizScreen:renderChoice(q, max_w, max_h)
    local content = VerticalGroup:new{ align = "center" }
    content[#content + 1] = UI.makeFittedText(q.prompt, self.font_name,
        math.floor(Screen:scaleBySize(50)), max_w, math.floor(max_h * 0.34),
        { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
    if q.hint and q.hint ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(8) }
        content[#content + 1] = UI.makeFittedText(q.hint, "cfont",
            math.floor(Screen:scaleBySize(20)), max_w, math.floor(max_h * 0.12),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 })
    end
    content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(20) }
    local opts = q.options or {}
    local cols = (#opts >= 3) and 2 or #opts
    local rows = math.max(1, math.ceil(#opts / cols))
    local gap = math.floor(Screen:scaleBySize(14))
    local btn_w = math.floor((max_w - gap * (cols - 1)) / cols)
    local btn_h = math.max(math.floor(Screen:scaleBySize(72)),
        math.min(math.floor((max_h * 0.48 - gap * (rows - 1)) / rows), math.floor(Screen:scaleBySize(130))))
    for r = 0, rows - 1 do
        local row = HorizontalGroup:new{ align = "center" }
        for c = 0, cols - 1 do
            local idx = r * cols + c + 1
            if opts[idx] then
                local choice_idx = idx
                row[#row + 1] = UI.BigButton:new{
                    width = btn_w,
                    height = btn_h,
                    title = opts[idx],
                    font_name = self.font_name,
                    bold = true,
                    background = Blitbuffer.COLOR_WHITE,
                    callback = function()
                        local correct = (choice_idx == q.answer)
                        self:submitAnswer(correct, tostring(opts[choice_idx]), tostring(opts[q.answer] or ""))
                    end,
                }
            else
                row[#row + 1] = HorizontalSpan:new{ width = btn_w }
            end
            if c < cols - 1 then row[#row + 1] = HorizontalSpan:new{ width = gap } end
        end
        content[#content + 1] = row
        if r < rows - 1 then content[#content + 1] = VerticalSpan:new{ width = gap } end
    end
    return content
end

function QuizScreen:renderFlip(q, max_w, max_h)
    local content = VerticalGroup:new{ align = "center" }
    if not self._flipped then
        content[#content + 1] = UI.makeFittedText(q.prompt, self.font_name,
            math.floor(Screen:scaleBySize(44)), max_w, math.floor(max_h * 0.34),
            { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
        if q.hint and q.hint ~= "" then
            content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(16) }
            content[#content + 1] = UI.makeFittedText(q.hint, "cfont",
                math.floor(Screen:scaleBySize(22)), max_w, math.floor(max_h * 0.16),
                { fgcolor = Blitbuffer.COLOR_GRAY_3 })
        end
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(24) }
        content[#content + 1] = UI.BigButton:new{
            width = math.min(max_w, math.floor(Screen:scaleBySize(280))),
            height = math.floor(Screen:scaleBySize(90)),
            title = "查看答案",
            bold = true,
            callback = function()
                self._flipped = true
                self:rebuild(false)
            end,
        }
        return content
    end
    content[#content + 1] = UI.makeFittedText(q.answer_text or q.prompt, self.font_name,
        math.floor(Screen:scaleBySize(60)), max_w, math.floor(max_h * 0.42),
        { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
    if q.explain and q.explain ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(14) }
        content[#content + 1] = UI.makeFittedText(q.explain, "cfont",
            math.floor(Screen:scaleBySize(20)), max_w, math.floor(max_h * 0.18),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 })
    end
    return content
end

-- st.flips is an ARRAY of flipped cell indices (pushed in tap order), NOT a set
-- keyed by cell index. Reading it as st.flips[cell_idx] made every tap reveal
-- the first card instead of the tapped one, so membership must be a scan.
local function isFlipped(flips, cell_idx)
    for _, f in ipairs(flips or {}) do
        if f == cell_idx then return true end
    end
    return false
end

-- Interactive games: spot-the-target (single or multi), memory match, sum-to-target.
function QuizScreen:renderGame(q, max_w, max_h)
    local g = q.game or {}
    local kind = g.kind or "spot"
    local st = self._game_state
    if not st or st._kind ~= kind then
        st = { _kind = kind, flips = {}, matched = {}, picked = {}, cleared = {}, sel = {}, wrong = 0, done = false, lock = false }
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
            for i = 1, #st.cells do if target_set[st.cells[i]] then target_count = target_count + 1 end end
            st.total_pairs = math.max(1, target_count)
        end
        self._game_state = st
    end

    local content = VerticalGroup:new{ align = "center" }
    local cells = st.cells or {}
    local prompt_text = q.prompt
    if kind == "spot" and (st.total_pairs or 1) > 1 then
        local found = 0
        for idx = 1, #cells do if st.picked[idx] then found = found + 1 end end
        prompt_text = string.format("%s（已找到 %d/%d）", q.prompt, math.min(found, st.total_pairs), st.total_pairs)
    end
    content[#content + 1] = UI.makeFittedText(prompt_text, self.font_name,
        math.floor(Screen:scaleBySize(30)), max_w, math.floor(max_h * 0.15),
        { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
    local hint_text = q.hint or ""
    if st.wrong and st.wrong > 0 then
        hint_text = hint_text .. string.format("   （失误 %d/%d）", st.wrong, g.max_wrong or 3)
    end
    if hint_text ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(6) }
        content[#content + 1] = UI.makeFittedText(hint_text, "cfont",
            math.floor(Screen:scaleBySize(18)), max_w, math.floor(max_h * 0.10),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 })
    end
    content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(14) }

    local n = math.max(1, #cells)
    local cols = (n <= 4) and 2 or ((n <= 9) and 3 or 4)
    local rows = math.max(1, math.ceil(n / cols))
    local gap = math.floor(Screen:scaleBySize(10))
    local cell_w = math.floor((max_w - gap * (cols - 1)) / cols)
    local avail_h = math.floor(max_h * 0.62)
    local cell_h = math.floor((avail_h - gap * (rows - 1)) / rows)
    cell_h = math.max(math.floor(Screen:scaleBySize(56)), math.min(cell_h, math.floor(Screen:scaleBySize(110))))

    local function finishGame(success)
        if st.done then return end
        st.done = true
        st.lock = false
        if success then
            self:submitAnswer(true, "全部完成", "完成")
        else
            self:submitAnswer(false, "差一点点", "再试一次就成功啦")
        end
    end

    local function schedule(fn, delay)
        if UIManager.scheduleIn then
            UIManager:scheduleIn(delay or 0.8, fn)
        else
            fn()
        end
    end

    for r = 0, rows - 1 do
        local row = HorizontalGroup:new{ align = "center" }
        for c = 0, cols - 1 do
            local idx = r * cols + c + 1
            if cells[idx] then
                local cell_idx = idx
                local label = tostring(cells[idx].text or cells[idx])
                if type(cells[idx]) == "table" then label = tostring(cells[idx].text) end
                local pair_id = (type(cells[idx]) == "table") and cells[idx].pair or nil
                local state = "open" -- face-up for spot / sum10
                if kind == "match" then
                    if pair_id and st.matched[pair_id] then
                        state = "matched"
                    elseif isFlipped(st.flips, cell_idx) then
                        state = "shown"
                    else
                        state = "hidden"
                    end
                elseif kind == "spot" then
                    if st.picked[cell_idx] then state = "matched" end
                elseif kind == "sum10" then
                    if st.cleared[cell_idx] then
                        state = "matched"
                    elseif st.sel[cell_idx] then
                        state = "shown"
                    end
                end

                row[#row + 1] = GameCell:new{
                    width = cell_w,
                    height = cell_h,
                    label = label,
                    state = state,
                    font_name = self.font_name,
                    on_tap = function()
                        if self._closed or st.done or st.lock then return end
                        -- Debounce is handled per-cell in GameCell:onTapCell, never here.
                        if kind == "spot" then
                            local is_hit = false
                            for _, t in ipairs(st.targets or {}) do
                                if t == label and not st.picked[cell_idx] then is_hit = true; break end
                            end
                            if is_hit then
                                st.picked[cell_idx] = true
                                local found = 0
                                for i = 1, #cells do if st.picked[i] then found = found + 1 end end
                                if found >= (st.total_pairs or 1) then
                                    finishGame(true)
                                else
                                    self:rebuild(false)
                                end
                            else
                                st.wrong = st.wrong + 1
                                if st.wrong >= (g.max_wrong or 3) then
                                    finishGame(false)
                                else
                                    self:rebuild(false)
                                end
                            end
                        elseif kind == "match" then
                            if pair_id and st.matched[pair_id] then return end
                            if isFlipped(st.flips, cell_idx) then return end
                            if #st.flips >= 2 then return end
                            st.flips[#st.flips + 1] = cell_idx
                            if #st.flips == 2 then
                                local a, b = st.flips[1], st.flips[2]
                                local pa = cells[a].pair
                                local pb = cells[b].pair
                                if pa and pa == pb then
                                    st.matched[pa] = true
                                    st.flips = {}
                                    local count = 0
                                    for _ in pairs(st.matched) do count = count + 1 end
                                    if count >= (st.total_pairs or 1) then
                                        finishGame(true)
                                    else
                                        self:rebuild(false)
                                    end
                                else
                                    st.wrong = st.wrong + 1
                                    st.lock = true -- keep both cards visible briefly, then close
                                    self:rebuild(false)
                                    schedule(function()
                                        if self._closed or self._game_state ~= st then return end
                                        st.flips = {}
                                        st.lock = false
                                        if st.wrong >= (g.max_wrong or 4) then
                                            finishGame(false)
                                        else
                                            self:rebuild(false)
                                        end
                                    end, 0.8)
                                end
                            else
                                self:rebuild(false)
                            end
                        elseif kind == "sum10" then
                            if st.cleared[cell_idx] then return end
                            if st.sel[cell_idx] then st.sel[cell_idx] = nil; self:rebuild(false); return end
                            local count_sel = 0
                            for _ in pairs(st.sel) do count_sel = count_sel + 1 end
                            if count_sel >= 2 then return end
                            st.sel[cell_idx] = true
                            count_sel = count_sel + 1
                            if count_sel == 2 then
                                local nums = {}
                                for i, v in pairs(st.sel) do if v then nums[#nums + 1] = tonumber(cells[i]) or 0 end end
                                if (nums[1] + nums[2]) == (g.target_sum or 10) then
                                    for i in pairs(st.sel) do st.cleared[i] = true end
                                    st.sel = {}
                                    local cleared_count = 0
                                    for i = 1, #cells do if st.cleared[i] then cleared_count = cleared_count + 1 end end
                                    if cleared_count >= #cells then
                                        finishGame(true)
                                    else
                                        self:rebuild(false)
                                    end
                                else
                                    st.sel = {}
                                    st.wrong = st.wrong + 1
                                    if st.wrong >= (g.max_wrong or 3) then
                                        finishGame(false)
                                    else
                                        self:rebuild(false)
                                    end
                                end
                            else
                                self:rebuild(false)
                            end
                        end
                    end,
                }
            else
                row[#row + 1] = HorizontalSpan:new{ width = cell_w }
            end
            if c < cols - 1 then row[#row + 1] = HorizontalSpan:new{ width = gap } end
        end
        content[#content + 1] = row
        if r < rows - 1 then content[#content + 1] = VerticalSpan:new{ width = gap } end
    end

    return content
end

-- Text-only feedback body; the big "继续下一题" button lives in the pinned footer.
function QuizScreen:renderFeedback(max_w, max_h)
    local fb = self._feedback
    local r = fb.reward
    local content = VerticalGroup:new{ align = "center" }
    local head = fb.correct
        and (r.stars_gained > 1 and "★★ 太厉害了！" or "★ 答对啦！")
        or "☆ 差一点点，记住它！"
    content[#content + 1] = UI.makeFittedText(
        head, self.font_name,
        math.floor(Screen:scaleBySize(46)), max_w, math.floor(max_h * 0.18),
        { bold = true, fgcolor = Blitbuffer.COLOR_BLACK }
    )
    content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(12) }
    content[#content + 1] = UI.makeFittedText(
        r.message, "cfont",
        math.floor(Screen:scaleBySize(24)), max_w, math.floor(max_h * 0.18),
        { fgcolor = Blitbuffer.COLOR_BLACK }
    )
    local star_line = string.format("累计 %d 颗小星星 · %s", r.stars or 0, r.title or "")
    content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(10) }
    content[#content + 1] = UI.makeFittedText(
        star_line, "cfont", math.floor(Screen:scaleBySize(20)), max_w, math.floor(max_h * 0.12),
        { bold = true, fgcolor = Blitbuffer.COLOR_DARK_GRAY }
    )
    local detail
    if fb.chosen and fb.right_text and fb.chosen ~= fb.right_text and not fb.correct then
        detail = "正确答案：" .. fb.right_text
    elseif fb.explain and fb.explain ~= "" then
        detail = fb.explain
    end
    if detail and detail ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(12) }
        content[#content + 1] = UI.makeFittedText(
            detail, "cfont",
            math.floor(Screen:scaleBySize(20)), max_w, math.floor(max_h * 0.22),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 }
        )
    end
    return content
end

function QuizScreen:rebuild(skip_dirty)
    if self[1] then self[1]:free() end
    local W, H = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
    local q = self:currentQuestion()
    local prog = self.session and self.session:progress() or { current = 1, total = 1 }
    local card = self:currentCard()
    local is_retry = card and card.is_retry
    local title = self.session.title or "启蒙练习"

    local title_bar = TitleBar:new{
        width = W,
        fullscreen = true,
        align = "center",
        with_bottom_line = true,
        show_parent = self,
        title = title,
        subtitle = string.format("第 %d / %d 题%s", prog.current, prog.total,
            is_retry and " · 再试一次" or ""),
        left_icon = "appbar.menu",
        left_icon_tap_callback = function() self:undo() end,
        close_callback = function() self:onClose() end,
    }

    local sc = function(v) return math.floor(Screen:scaleBySize(v)) end
    local tb_h = title_bar:getHeight()
    local track_h = sc(10)
    local top_gap = sc(10)
    local body_h = math.max(200, H - tb_h - track_h - top_gap - sc(125))
    local margin = math.floor(W * 0.05)
    local max_w = W - margin * 2

    local body
    if self._feedback then
        body = self:renderFeedback(max_w, body_h)
    elseif q then
        if q.kind == "choice" then
            body = self:renderChoice(q, max_w, body_h)
        elseif q.kind == "flip" then
            body = self:renderFlip(q, max_w, body_h)
        elseif q.kind == "game" then
            body = self:renderGame(q, max_w, body_h)
        else
            body = self:renderFlashcard(q, max_w, body_h)
        end
    else
        body = VerticalGroup:new{
            align = "center",
            UI.makeFittedText("本轮已完成！", self.font_name, 40, max_w, body_h, { bold = true }),
        }
    end

    local track = UI.ProgressTrack:new{
        width = max_w,
        height = track_h,
        ratio = (prog.total > 0) and (prog.current / prog.total) or 0,
    }

    -- Body is wrapped in a fixed-height CenterContainer so footer never gets pushed off-screen.
    local body_box = CenterContainer:new{
        dimen = Geom:new{ w = max_w, h = body_h },
        body,
    }
    local main_col = VerticalGroup:new{
        align = "center",
        title_bar,
        VerticalSpan:new{ width = top_gap },
        track,
        body_box,
    }

    local footer
    local bh = math.min(sc(96), sc(105))
    local gap = sc(16)
    if self._feedback then
        local next_title = self.session:isFinished() and "完成啦 · 看成绩" or "继续下一题 →"
        local btn = UI.BigButton:new{
            width = math.min(max_w, math.floor(W * 0.82)),
            height = bh,
            title = next_title,
            bold = true,
            callback = function() self:advance() end,
        }
        self._continue_btn = btn
        footer = btn
    elseif q and q.kind == "flashcard" then
        local bw = math.floor((max_w - gap) / 2)
        footer = HorizontalGroup:new{
            align = "center",
            UI.BigButton:new{
                width = bw, height = bh, title = "✓ 认识 / 会了", bold = true,
                callback = function() self:submitAnswer(true) end,
            },
            HorizontalSpan:new{ width = gap },
            UI.BigButton:new{
                width = bw, height = bh, title = "✕ 不认识 / 不会", bold = true,
                background = Blitbuffer.COLOR_GRAY_E,
                callback = function() self:submitAnswer(false) end,
            },
        }
    elseif q and q.kind == "flip" and self._flipped then
        local bw = math.floor((max_w - gap) / 2)
        footer = HorizontalGroup:new{
            align = "center",
            UI.BigButton:new{
                width = bw, height = bh, title = "✓ 答对了", bold = true,
                callback = function() self:submitAnswer(true) end,
            },
            HorizontalSpan:new{ width = gap },
            UI.BigButton:new{
                width = bw, height = bh, title = "✕ 没答对", bold = true,
                background = Blitbuffer.COLOR_GRAY_E,
                callback = function() self:submitAnswer(false) end,
            },
        }
    else
        footer = TextWidget:new{
            text = "左上角 ↩ 可撤销上一题 · 右上角 × 退出",
            face = Font:getFace("xx_smallinfofont", 15),
            fgcolor = Blitbuffer.COLOR_DARK_GRAY,
            max_width = max_w,
        }
    end

    local footer_pad = FrameContainer:new{
        bordersize = 0, padding = 0, margin = 0,
        background = Blitbuffer.COLOR_WHITE,
        width = W,
        height = footer:getSize().h + sc(20),
        CenterContainer:new{ dimen = Geom:new{ w = W, h = footer:getSize().h }, footer },
    }
    self._footer_box = footer_pad

    self[1] = FrameContainer:new{
        bordersize = 0, padding = 0, margin = 0,
        background = Blitbuffer.COLOR_WHITE,
        width = W, height = H,
        OverlapGroup:new{
            dimen = Geom:new{ w = W, h = H },
            main_col,
            BottomContainer:new{
                dimen = Geom:new{ w = W, h = H },
                footer_pad,
            },
        },
    }

    if not skip_dirty then
        UI.setDirty(self, (prog.current % FULL_REFRESH_EVERY == 1) and "flashui" or "ui")
    end
end

return QuizScreen
