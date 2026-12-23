-- Universal practice screen for mengmeng.koplugin.
-- Renders any Question from the uniform contract:
--   kind = "flashcard" | "choice" | "flip" | "game"
-- with Ebbinghaus SRS integration, undo, feedback and completion summary.

local Blitbuffer = require("ffi/blitbuffer")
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

local TAP_DEBOUNCE = 0.25 -- seconds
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

-- A single selectable cell inside an interactive game grid.
local GameCell = InputContainer:extend{
    width = 120,
    height = 100,
    label = "",
    state = "hidden", -- hidden | shown | matched | wrong
    font_name = "cfont",
    on_tap = nil,
}

function GameCell:init()
    local bg, fg = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK
    if self.state == "matched" then
        bg, fg = Blitbuffer.COLOR_GRAY_E, Blitbuffer.COLOR_GRAY_3
    elseif self.state == "shown" then
        bg = Blitbuffer.COLOR_GRAY_E
    elseif self.state == "wrong" then
        bg = Blitbuffer.COLOR_GRAY_D
    end
    local border = math.max(2, Screen:scaleBySize(2))
    local label_w = UI.makeFittedText(
        self.state == "hidden" and "?" or self.label,
        self.font_name,
        math.floor(Screen:scaleBySize(28)),
        self.width - 16, self.height - 16,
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
    if self.state == "matched" or self.state == "shown" then return true end
    if self.on_tap then self.on_tap() end
    return true
end

function QuizScreen:init()
    self.covers_fullscreen = true
    self.stop_events_propagation = true
    self.font_name = UI.getCjkFont(self.prefs and self.prefs.font_name)
    self.rewards_state = self.rewards_state or Rewards.newState()
    self._last_action = 0
    self._flipped = false
    self._feedback = nil
    self._game_state = nil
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

function QuizScreen:debounceOk()
    local now = os.clock()
    if now - self._last_action < TAP_DEBOUNCE then return false end
    self._last_action = now
    return true
end

local function resetTransient(self)
    self._flipped = false
    self._feedback = nil
    self._game_state = nil
end

-- Show a cheerful feedback screen first, then commit the SRS answer on "继续".
function QuizScreen:submitAnswer(is_known)
    if not self:debounceOk() then return end
    local q = self:currentQuestion()
    if not q then return end
    local reward = Rewards.recordAnswer(self.rewards_state, is_known == true)
    if self.on_rewards_change then self.on_rewards_change(self.rewards_state) end
    resetTransient(self)
    self._feedback = {
        correct = (is_known == true),
        reward = reward,
        explain = q.explain or "",
        prompt = q.prompt,
    }
    self:rebuild(false)
end

function QuizScreen:advance()
    if not self:debounceOk() then return end
    local fb = self._feedback
    if not fb then return end
    local res = self.session:answer(fb.correct)
    if self.on_save then self.on_save() end
    self._feedback = nil
    resetTransient(self)
    if self.session:isFinished() then
        self:showSummary()
    else
        self:rebuild(false)
    end
    return res
end

function QuizScreen:undo()
    if not self:debounceOk() then return end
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
    if self._summary_dialog then
        UIManager:close(self._summary_dialog)
        self._summary_dialog = nil
    end
    UIManager:close(self)
    if self.on_close then self.on_close() end
    return true
end

function QuizScreen:onCloseWidget()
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
    return CenterContainer:new{ dimen = Geom:new{ w = max_w, h = max_h }, content }
end

function QuizScreen:renderChoice(q, max_w, max_h)
    local content = VerticalGroup:new{ align = "center" }
    content[#content + 1] = UI.makeFittedText(q.prompt, self.font_name,
        math.floor(Screen:scaleBySize(54)), max_w, math.floor(max_h * 0.36),
        { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
    if q.hint and q.hint ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(10) }
        content[#content + 1] = UI.makeFittedText(q.hint, "cfont",
            math.floor(Screen:scaleBySize(20)), max_w, math.floor(max_h * 0.12),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 })
    end
    content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(24) }
    local opts = q.options or {}
    local cols = (#opts >= 3) and 2 or #opts
    local rows = math.ceil(#opts / cols)
    local gap = math.floor(Screen:scaleBySize(14))
    local btn_w = math.floor((max_w - gap * (cols - 1)) / cols)
    local btn_h = math.min(math.floor((max_h * 0.52 - gap * (rows - 1)) / rows), math.floor(Screen:scaleBySize(130)))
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
                        self._feedback = correct
                            and ("答对啦！" .. (q.explain or ""))
                            or ("再想想～正确答案是：" .. tostring(opts[q.answer] or "") ..
                                (q.explain and ("\n" .. q.explain) or ""))
                        self:submitAnswer(correct)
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
    return CenterContainer:new{ dimen = Geom:new{ w = max_w, h = max_h }, content }
end

function QuizScreen:renderFlip(q, max_w, max_h)
    if not self._flipped then
        local content = VerticalGroup:new{ align = "center" }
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
                if not self:debounceOk() then return end
                self._flipped = true
                self:rebuild(false)
            end,
        }
        return CenterContainer:new{ dimen = Geom:new{ w = max_w, h = max_h }, content }
    end
    local content = VerticalGroup:new{ align = "center" }
    content[#content + 1] = UI.makeFittedText(q.answer_text or q.prompt, self.font_name,
        math.floor(Screen:scaleBySize(60)), max_w, math.floor(max_h * 0.42),
        { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
    if q.explain and q.explain ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(14) }
        content[#content + 1] = UI.makeFittedText(q.explain, "cfont",
            math.floor(Screen:scaleBySize(20)), max_w, math.floor(max_h * 0.18),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 })
    end
    return CenterContainer:new{ dimen = Geom:new{ w = max_w, h = max_h }, content }
end

-- Interactive games: spot-the-target, memory match, and sum-to-target.
function QuizScreen:renderGame(q, max_w, max_h)
    local g = q.game or {}
    local kind = g.kind or "spot"
    local st = self._game_state
    if not st then
        st = { flips = {}, matched = {}, wrong = 0, done = false }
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
            st.picked = {}
            st.total_pairs = math.floor(#st.cells / 2)
        else
            st.cells = g.cells or {}
            st.total_pairs = 1
        end
        self._game_state = st
    end

    local content = VerticalGroup:new{ align = "center" }
    content[#content + 1] = UI.makeFittedText(q.prompt, self.font_name,
        math.floor(Screen:scaleBySize(30)), max_w, math.floor(max_h * 0.14),
        { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
    if q.hint and q.hint ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(8) }
        content[#content + 1] = UI.makeFittedText(q.hint, "cfont",
            math.floor(Screen:scaleBySize(18)), max_w, math.floor(max_h * 0.08),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 })
    end
    content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(18) }

    local cells = st.cells or {}
    local n = #cells
    local cols = (n <= 4) and 2 or ((n <= 9) and 3 or 4)
    local rows = math.max(1, math.ceil(n / cols))
    local gap = math.floor(Screen:scaleBySize(10))
    local cell_w = math.floor((max_w - gap * (cols - 1)) / cols)
    local cell_h = math.min(
        math.floor((max_h * 0.68 - gap * (rows - 1)) / rows),
        math.floor(Screen:scaleBySize(105))
    )
    cell_h = math.max(cell_h, math.floor(Screen:scaleBySize(64)))

    local function finishGame(success)
        if st.done then return end
        st.done = true
        if success then
            self._feedback = "太棒了，全部完成！"
            self:submitAnswer(true)
        elseif st.wrong >= (g.max_wrong or 3) then
            self._feedback = "没关系，下次再来～"
            self:submitAnswer(false)
        else
            self:rebuild(false)
        end
    end

    for r = 0, rows - 1 do
        local row = HorizontalGroup:new{ align = "center" }
        for c = 0, cols - 1 do
            local idx = r * cols + c + 1
            if cells[idx] then
                local cell_idx = idx
                local item = cells[idx]
                local label = (type(item) == "table") and tostring(item.text) or tostring(item)
                local pair_id = (type(item) == "table") and item.pair or nil
                local state = "hidden"
                if pair_id and st.matched[pair_id] then
                    state = "matched"
                elseif kind == "match" and st.flips[cell_idx] then
                    state = "shown"
                elseif kind == "sum10" and st.picked[cell_idx] then
                    state = "shown"
                elseif kind == "spot" and st.picked[cell_idx] then
                    state = "shown"
                end

                row[#row + 1] = GameCell:new{
                    width = cell_w,
                    height = cell_h,
                    label = label,
                    state = state,
                    font_name = self.font_name,
                    on_tap = function()
                        if not self:debounceOk() or st.done then return end
                        if kind == "spot" then
                            local targets = g.targets or {}
                            local is_hit = false
                            for _, t in ipairs(targets) do
                                if tostring(t) == label then is_hit = true; break end
                            end
                            if is_hit then
                                st.picked[cell_idx] = true
                                finishGame(true)
                            else
                                st.wrong = st.wrong + 1
                                finishGame(false)
                            end
                        elseif kind == "match" then
                            if pair_id and st.matched[pair_id] then return end
                            if #st.flips >= 2 then return end
                            st.flips[#st.flips + 1] = cell_idx
                            if #st.flips == 2 then
                                local a, b = st.flips[1], st.flips[2]
                                local pa = (type(cells[a]) == "table") and cells[a].pair or nil
                                local pb = (type(cells[b]) == "table") and cells[b].pair or nil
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
                                    self:rebuild(false)
                                    if st.wrong >= (g.max_wrong or 3) then
                                        UIManager:nextTick(function() finishGame(false) end)
                                    end
                                end
                            else
                                self:rebuild(false)
                            end
                        elseif kind == "sum10" then
                            if st.picked[cell_idx] then return end
                            st.picked[cell_idx] = true
                            local picked = {}
                            for i, v in pairs(st.picked) do
                                if v then picked[#picked + 1] = tonumber(cells[i]) or 0 end
                            end
                            if #picked == 2 then
                                if (picked[1] + picked[2]) == (g.target_sum or 10) then
                                    local count = 0
                                    for _, v in pairs(st.picked) do if v then count = count + 1 end end
                                    if count >= #cells then
                                        finishGame(true)
                                    else
                                        st.picked = {}
                                        self:rebuild(false)
                                    end
                                else
                                    st.wrong = st.wrong + 1
                                    finishGame(false)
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

    return CenterContainer:new{ dimen = Geom:new{ w = max_w, h = max_h }, content }
end

function QuizScreen:renderFeedback(max_w, max_h)
    local fb = self._feedback
    local r = fb.reward
    local content = VerticalGroup:new{ align = "center" }
    local head = fb.correct
        and (r.stars_gained > 1 and "★★ 太厉害了！" or "★ 答对啦！")
        or "☆ 再试一次"
    content[#content + 1] = UI.makeFittedText(
        head, self.font_name,
        math.floor(Screen:scaleBySize(52)), max_w, math.floor(max_h * 0.20),
        { bold = true, fgcolor = Blitbuffer.COLOR_BLACK }
    )
    content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(18) }
    content[#content + 1] = UI.makeFittedText(
        r.message, "cfont",
        math.floor(Screen:scaleBySize(26)), max_w, math.floor(max_h * 0.18),
        { fgcolor = Blitbuffer.COLOR_BLACK }
    )
    if fb.correct and r.stars_gained > 0 then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(10) }
        content[#content + 1] = UI.makeFittedText(
            string.format("获得 %d 颗小星星 · 连对 %d 题", r.stars_gained, r.combo),
            "cfont", math.floor(Screen:scaleBySize(22)), max_w, math.floor(max_h * 0.10),
            { bold = true, fgcolor = Blitbuffer.COLOR_DARK_GRAY }
        )
    end
    if fb.explain and fb.explain ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(14) }
        content[#content + 1] = UI.makeFittedText(
            fb.explain, "cfont",
            math.floor(Screen:scaleBySize(20)), max_w, math.floor(max_h * 0.12),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 }
        )
    end
    content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(14) }
    content[#content + 1] = UI.makeFittedText(
        string.format("累计 %d 颗星 · %s", r.stars, r.title),
        "cfont", math.floor(Screen:scaleBySize(18)), max_w, math.floor(max_h * 0.08),
        { fgcolor = Blitbuffer.COLOR_DARK_GRAY }
    )
    content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(22) }
    content[#content + 1] = UI.BigButton:new{
        width = math.min(max_w, math.floor(Screen:scaleBySize(300))),
        height = math.floor(Screen:scaleBySize(90)),
        title = "继续下一题",
        bold = true,
        callback = function() self:advance() end,
    }
    return CenterContainer:new{ dimen = Geom:new{ w = max_w, h = max_h }, content }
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
            is_retry and " · 再认一次" or ""),
        left_icon = "appbar.menu",
        left_icon_tap_callback = function() self:undo() end,
        close_callback = function() self:onClose() end,
    }

    local body_h = math.max(240, H - title_bar:getHeight() - math.floor(Screen:scaleBySize(165)))
    local margin = math.floor(W * 0.06)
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
        body = CenterContainer:new{
            dimen = Geom:new{ w = max_w, h = body_h },
            TextWidget:new{ text = "本轮已完成！", face = Font:getFace(self.font_name, 30) },
        }
    end

    local track = UI.ProgressTrack:new{
        width = max_w,
        height = math.floor(Screen:scaleBySize(10)),
        ratio = (prog.total > 0) and (prog.current / prog.total) or 0,
    }

    local footer
    if self._feedback then
        footer = TextWidget:new{ text = " ", face = Font:getFace("xx_smallinfofont", 15) }
    elseif q and q.kind == "flashcard" then
        local gap = math.floor(Screen:scaleBySize(16))
        local bw = math.floor((max_w - gap) / 2)
        local bh = math.floor(Screen:scaleBySize(96))
        local yes = UI.BigButton:new{
            width = bw, height = bh, title = "✓ 认识 / 会了", bold = true,
            callback = function() self:submitAnswer(true) end,
        }
        local no = UI.BigButton:new{
            width = bw, height = bh, title = "✕ 不认识 / 不会", bold = true,
            background = Blitbuffer.COLOR_GRAY_E,
            callback = function() self:submitAnswer(false) end,
        }
        footer = HorizontalGroup:new{ align = "center", yes, HorizontalSpan:new{ width = gap }, no }
    elseif q and q.kind == "flip" and self._flipped then
        local gap = math.floor(Screen:scaleBySize(16))
        local bw = math.floor((max_w - gap) / 2)
        local bh = math.floor(Screen:scaleBySize(96))
        footer = HorizontalGroup:new{
            align = "center",
            UI.BigButton:new{
                width = bw, height = bh, title = "✓ 写对了", bold = true,
                callback = function() self:submitAnswer(true) end,
            },
            HorizontalSpan:new{ width = gap },
            UI.BigButton:new{
                width = bw, height = bh, title = "✕ 没写对", bold = true,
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

    self[1] = FrameContainer:new{
        bordersize = 0, padding = 0, margin = 0,
        background = Blitbuffer.COLOR_WHITE,
        width = W, height = H,
        VerticalGroup:new{
            align = "center",
            title_bar,
            VerticalSpan:new{ width = Screen:scaleBySize(10) },
            track,
            body,
            VerticalSpan:new{ width = Screen:scaleBySize(12) },
            footer,
        },
    }

    if not skip_dirty then
        UI.setDirty(self, (prog.current % FULL_REFRESH_EVERY == 1) and "flashui" or "ui")
    end
end

return QuizScreen
