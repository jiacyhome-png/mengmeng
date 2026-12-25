-- Universal practice screen for mengmeng.koplugin.
-- Renders any Question from the uniform contract:
--   kind = "flashcard" | "choice" | "flip" | "game"
-- with Ebbinghaus SRS integration, undo, cheerful feedback and interactive games.

local Blitbuffer = require("ffi/blitbuffer")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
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
local Util = require("mengmeng_util")
local Rewards = require("mengmeng_rewards")
local Icons = require("mengmeng_icons")
local Audio = require("mengmeng_audio")
local Game = require("mengmeng_game")
local Screen = Device.screen

local TAP_DEBOUNCE = 0.15       -- wall-clock seconds
local ADVANCE_DEBOUNCE = 0.12   -- continue button reacts promptly on e-ink
local FULL_REFRESH_EVERY = 10
local WIN_SHOW_SEC = 3.0        -- game win: keep the board visible this long

local QuizScreen = InputContainer:extend{
    session = nil,
    prefs = nil,
    rewards_state = nil,
    on_rewards_change = nil,
    on_save = nil,
    on_answer = nil, -- 每题正式提交（继续下一题）后回调：on_answer(correct)
    on_answer_undo = nil, -- 提交后撤销时回调：on_answer_undo(correct)，用于回退每日统计
    on_replay = nil, -- 结算页「再玩一轮」回调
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
    icon_key = nil, -- 非空时画卡通图标（图片版找一找），label 仅作逻辑/测试用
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
    local content
    if self.icon_key and self.state ~= "hidden" then
        local icon_px = math.max(24, math.min(self.width, self.height) - border * 2 - 8)
        local icon_w = Icons.make(self.icon_key, icon_px)
        if icon_w then content = icon_w end
    end
    if not content then
        content = UI.makeFittedText(
            shown_text,
            self.font_name,
            math.floor(Screen:scaleBySize(30)),
            self.width - border * 2 - 8,
            self.height - border * 2 - 8,
            { bold = true, fgcolor = fg }
        )
    end
    self.frame = FrameContainer:new{
        bordersize = border,
        color = Blitbuffer.COLOR_BLACK,
        background = bg,
        radius = Screen:scaleBySize(8),
        padding = 0,
        margin = 0,
        CenterContainer:new{
            dimen = Geom:new{ w = self.width - border * 2, h = self.height - border * 2 },
            content,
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
    -- 与 Session:answer() 一一对应的已提交奖励事务栈，供提交后撤销回滚。
    self._committed_txs = {}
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
    self._autoplay_qid = nil
end

-- ============================================================
-- 音频入口（朗读）：听一听按钮 / 自动朗读 / 反馈语音
-- ============================================================
function QuizScreen:soundEnabled()
    return not (self.prefs and self.prefs.sound_enabled == false)
end

-- 当前题的朗读音频是否可用（配置开启 + 音频链路可用 + 试听检测已通过 + 文件存在）
-- 试听检测成功前不展示「听一听」，避免宝宝点了没反应。
function QuizScreen:canPlayAudio(q)
    if not q or not q.audio then return false end
    if not self:soundEnabled() then return false end
    if not Audio.available() then return false end
    -- 最近一次播放若被证实失败，立即撤回入口
    Audio.refreshVerified()
    if not Audio.isVerified() then return false end
    return Audio.resolve(q.audio) ~= nil
end

-- 大号「听一听」按钮（带喇叭图标）；q 无可用音频时返回 nil
function QuizScreen:makeListenButton(q, width, height)
    if not self:canPlayAudio(q) then return nil end
    local key = q.audio
    return UI.BigButton:new{
        width = width,
        height = height,
        icon_factory = function(px) return Icons.make("speaker", px) end,
        title = "听一听",
        font_name = self.font_name,
        bold = true,
        callback = function()
            if not Audio.play(key) then
                -- 蓝牙刚连接/路由切换时重探测后再播一次
                Audio.reset()
                Audio.detect(true)
                Audio.play(key)
            end
        end,
    }
end

-- 反馈页「再听一遍」可用的音频 key：
-- 英语「中译英」题（题干不读，防泄答）答完后可读正确答案的英文单词（yingyu_<word>.mp3）
function QuizScreen:feedbackAudioKey(q, right_text)
    if not q then return nil end
    if not self:soundEnabled() or not Audio.available() then return nil end
    if not Audio.isVerified() then return nil end
    if q.id and q.id:find(":en$") and right_text and right_text ~= "" then
        local key = "yingyu_" .. tostring(right_text):lower()
        if Audio.resolve(key) ~= nil then return key end
    end
    if q.audio and Audio.resolve(q.audio) ~= nil then return q.audio end
    return nil
end

-- 进入新题时自动朗读一次（同一题重复 rebuild 不重复播）
function QuizScreen:autoPlayFor(q)
    if not q or self._feedback then return end
    if self.prefs and (self.prefs.auto_audio == false or self.prefs.sound_enabled == false) then
        return
    end
    if not q.audio then return end
    if self._autoplay_qid == q.id then return end
    if not Audio.resolve(q.audio) then return end -- 当前链路无可播素材（如 PCM 缺失）
    if not Audio.available() then
        Audio.detect(true)
        if not Audio.available() then return end
    end
    Audio.refreshVerified()
    if not Audio.isVerified() then return end
    self._autoplay_qid = q.id
    if not Audio.play(q.audio) then
        -- 蓝牙刚连接时音频路由可能未就绪：重探测并延迟重试一次
        Audio.reset()
        Util.scheduleIn(1.0, function()
            if self._closed or self._autoplay_qid ~= q.id or self._feedback then return end
            Audio.detect(true)
            Audio.play(q.audio)
        end)
    end
end

-- 反馈页语音：夸奖 / 鼓励
function QuizScreen:playFeedbackAudio(correct, reward)
    if not self:soundEnabled() then return end
    if not Audio.available() then return end
    if not Audio.isVerified() then return end
    local clip
    if correct then
        clip = (reward and (reward.stars_gained or 0) > 1) and "ui_praise_2" or "ui_praise_1"
    else
        clip = "ui_oops_1"
    end
    Audio.play(clip)
end

-- Show cheerful feedback first; SRS answer is committed on "继续下一题".
function QuizScreen:submitAnswer(is_known, chosen_text, right_text)
    if self._feedback then return end -- already showing feedback; also prevents double submit
    -- Debounce lives at button/cell entry points (instance-level), never here.
    local q = self:currentQuestion()
    if not q then return end
    -- 事务化记分（含快照）：未提交前"撤销"用 Rewards.rollback 回滚，防止刷星。
    local reward, tx = Rewards.applyAnswer(self.rewards_state, is_known == true)
    if self.on_rewards_change then self.on_rewards_change(self.rewards_state) end
    resetTransient(self)
    self._feedback = {
        correct = (is_known == true),
        reward = reward,
        rewards_tx = tx,
        explain = q.explain or "",
        prompt = q.prompt,
        chosen = chosen_text,
        right_text = right_text,
        is_last = false,
    }
    -- 反馈语音（夸奖 / 鼓励），不阻塞界面
    self:playFeedbackAudio(is_known == true, reward)
    self:rebuild(false)
end

function QuizScreen:advance()
    local now = UI.nowSec()
    if now - (self._last_advance or 0) < ADVANCE_DEBOUNCE then return end
    self._last_advance = now
    local fb = self._feedback
    if not fb then return end
    local res = self.session:answer(fb.correct)
    if not res then return end
    -- 记录本次提交对应的奖励事务；只有 Session:undo() 成功时才回滚它。
    self._committed_txs[#self._committed_txs + 1] = {
        tx = fb.rewards_tx,
        correct = fb.correct == true,
    }
    if self.on_answer then self.on_answer(fb.correct == true) end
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
        -- 反馈尚未提交：用奖励事务回滚星星/连击后回到题目。
        if Rewards.rollback(self.rewards_state, self._feedback.rewards_tx) then
            if self.on_rewards_change then self.on_rewards_change(self.rewards_state) end
        end
        resetTransient(self)
        self:rebuild(false)
        return
    end
    if self.session:undo() then
        -- 已提交的答案被撤销：同步回滚该题的星星/连击与每日统计，
        -- 防止「答对 → 继续 → 撤销」循环刷星。
        local entry = table.remove(self._committed_txs)
        if entry then
            if Rewards.rollback(self.rewards_state, entry.tx) then
                if self.on_rewards_change then self.on_rewards_change(self.rewards_state) end
            end
            if self.on_answer_undo then self.on_answer_undo(entry.correct) end
        end
        if self.on_save then self.on_save() end
        resetTransient(self)
        self:rebuild(false)
    end
end

-- 结算页（视觉化）：大标题 + 1–3 颗大星星 + 大字大按钮（再玩一轮 / 只练错题 / 换个主题）
function QuizScreen:showSummary()
    local s = self.session:summary()
    local W, H = Screen:getWidth(), Screen:getHeight()
    local sc = function(v) return math.floor(Screen:scaleBySize(v)) end
    local total = math.max(1, s.total_unique or 1)
    local rate = (s.first_try_know or 0) / total
    local stars_n = (rate >= 0.8) and 3 or ((rate >= 0.5) and 2 or 1)

    local star_row = HorizontalGroup:new{ align = "center" }
    local star_px = sc(64)
    for i = 1, stars_n do
        if i > 1 then star_row[#star_row + 1] = HorizontalSpan:new{ width = sc(12) } end
        local sw = Icons.make("star", star_px)
        if sw then star_row[#star_row + 1] = sw end
    end

    local text_lines = {
        string.format("本轮完成 %d 题", s.total_unique or 0),
        string.format("一次答对 %d · 要加油 %d · 纠错后记住 %d",
            s.first_try_know or 0, s.first_try_unknow or 0, s.recovered_count or 0),
    }

    local content = VerticalGroup:new{ align = "center" }
    content[#content + 1] = VerticalSpan:new{ width = sc(36) }
    content[#content + 1] = UI.makeFittedText("太棒啦！练习完成", self.font_name, sc(40),
        W - sc(80), sc(80), { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
    content[#content + 1] = VerticalSpan:new{ width = sc(20) }
    content[#content + 1] = star_row
    content[#content + 1] = VerticalSpan:new{ width = sc(18) }
    content[#content + 1] = UI.makeFittedText(table.concat(text_lines, "\n"), "cfont", sc(22),
        W - sc(80), sc(110), { fgcolor = Blitbuffer.COLOR_DARK_GRAY })
    content[#content + 1] = VerticalSpan:new{ width = sc(26) }

    local bw = math.min(W - sc(80), sc(340))
    local bh = sc(72)
    local function close_summary()
        if self._summary_dialog then
            UIManager:close(self._summary_dialog)
            self._summary_dialog = nil
        end
    end
    self._summary_buttons = {}
    if self.on_replay then
        local replay = UI.BigButton:new{
            width = bw, height = bh, title = "再玩一轮",
            font_name = self.font_name, bold = true,
            callback = function()
                close_summary()
                self.on_replay()
            end,
        }
        self._summary_buttons.replay = replay
        content[#content + 1] = replay
        content[#content + 1] = VerticalSpan:new{ width = sc(14) }
    end
    if s.missed_items and #s.missed_items > 0 and self.on_retry_missed then
        local retry = UI.BigButton:new{
            width = bw, height = bh,
            title = "只练错题（" .. #s.missed_items .. "题）",
            font_name = self.font_name, bold = true,
            callback = function()
                close_summary()
                self.on_retry_missed(s.missed_items)
            end,
        }
        self._summary_buttons.retry = retry
        content[#content + 1] = retry
        content[#content + 1] = VerticalSpan:new{ width = sc(14) }
    end
    local back = UI.BigButton:new{
        width = bw, height = bh, title = "换个主题",
        font_name = self.font_name, bold = true,
        callback = function()
            close_summary()
            self:onClose()
        end,
    }
    self._summary_buttons.back = back
    content[#content + 1] = back

    self._summary_dialog = FrameContainer:new{
        bordersize = 0,
        padding = 0,
        margin = 0,
        background = Blitbuffer.COLOR_WHITE,
        width = W,
        height = H,
        CenterContainer:new{
            dimen = Geom:new{ w = W, h = H },
            content,
        },
    }
    UIManager:show(self._summary_dialog)
end

-- 退出本轮前二次确认，避免宝宝误触右上角 ×
function QuizScreen:confirmClose()
    if self._closed then return end
    UIManager:show(ConfirmBox:new{
        text = "确定退出本轮练习吗？\n已经答过的题目会自动保存进度。",
        ok_text = "退出",
        cancel_text = "继续练习",
        ok_callback = function() self:onClose() end,
    })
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
    -- 卡通配图（如 虎 + 老虎）：图片放在田字格旁边，帮助记忆。
    local icon_px = math.floor(math.min(max_w * 0.30, max_h * 0.32, Screen:scaleBySize(150)))
    local icon = q.icon and Icons.make(q.icon, icon_px) or nil
    if grid and icon then
        local size = math.min(math.floor(max_w * 0.60), math.floor(max_h * 0.62), math.floor(Screen:scaleBySize(300)))
        local glyph = UI.makeFittedText(q.prompt, self.font_name, math.floor(size * 0.68), size - 24, size - 24,
            { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
        content[#content + 1] = HorizontalGroup:new{
            align = "center",
            icon,
            HorizontalSpan:new{ width = Screen:scaleBySize(16) },
            FrameContainer:new{
                bordersize = 0, padding = 0, margin = 0, background = Blitbuffer.COLOR_WHITE,
                OverlapGroup:new{
                    dimen = Geom:new{ w = size, h = size },
                    UI.GridWidget:new{ size = size },
                    CenterContainer:new{ dimen = Geom:new{ w = size, h = size }, glyph },
                },
            },
        }
    elseif grid then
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
        if icon then
            content[#content + 1] = icon
            content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(14) }
        end
        content[#content + 1] = UI.makeFittedText(q.prompt, self.font_name, glyph_px, max_w, math.floor(max_h * 0.62),
            { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
    end
    if q.hint and q.hint ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(18) }
        content[#content + 1] = UI.makeFittedText(q.hint, "cfont",
            math.floor(Screen:scaleBySize(24)), max_w, math.floor(max_h * 0.16),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 })
    end
    -- 听一听（有朗读音频时固定在卡片下方，方便宝宝记位置）
    local listen = self:makeListenButton(q,
        math.min(max_w, math.floor(Screen:scaleBySize(260))),
        math.floor(Screen:scaleBySize(64)))
    if listen then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(16) }
        content[#content + 1] = listen
    end
    return content
end

function QuizScreen:renderChoice(q, max_w, max_h)
    local content = VerticalGroup:new{ align = "center" }
    -- 配图放在题干旁边（仅英文→中文等"看图选词"题型挂图标，避免泄答）。
    local icon_px = math.floor(math.min(max_w * 0.22, max_h * 0.24, Screen:scaleBySize(120)))
    local icon = q.icon and Icons.make(q.icon, icon_px) or nil
    local prompt_w = icon and (max_w - icon_px - math.floor(Screen:scaleBySize(20))) or max_w
    local prompt = UI.makeFittedText(q.prompt, self.font_name,
        math.floor(Screen:scaleBySize(50)), prompt_w, math.floor(max_h * 0.34),
        { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
    if icon then
        content[#content + 1] = HorizontalGroup:new{
            align = "center",
            icon,
            HorizontalSpan:new{ width = Screen:scaleBySize(16) },
            prompt,
        }
    else
        content[#content + 1] = prompt
    end
    if q.hint and q.hint ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(8) }
        content[#content + 1] = UI.makeFittedText(q.hint, "cfont",
            math.floor(Screen:scaleBySize(20)), max_w, math.floor(max_h * 0.12),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 })
    end
    content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(20) }
    local orig_opts = q.options or {}
    local orig_answer = q.answer
    local opts, answer = orig_opts, orig_answer
    -- 「3 岁启蒙」模式：选项多于 2 个时只用 2 个（正确答案 + 1 个干扰项）
    if self.prefs and self.prefs.age_mode == "age3" and #orig_opts > 2
        and type(orig_answer) == "number" and orig_opts[orig_answer] ~= nil then
        local others = {}
        for i = 1, #orig_opts do
            if i ~= orig_answer then others[#others + 1] = i end
        end
        if #others > 0 then
            local pick = others[((#q.id + #q.prompt) % #others) + 1]
            if (orig_answer + pick) % 2 == 0 then
                opts = { orig_opts[orig_answer], orig_opts[pick] }
                answer = 1
            else
                opts = { orig_opts[pick], orig_opts[orig_answer] }
                answer = 2
            end
        end
    end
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
                        local correct = (choice_idx == answer)
                        self:submitAnswer(correct, tostring(opts[choice_idx]),
                            tostring(orig_opts[orig_answer] or ""))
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

-- 纯图片选择题（kind = "pic_choice"，3 岁启蒙）：
-- 大图/点数卡作题干 + 3 张大图片按钮做选项，不依赖识字。
function QuizScreen:renderPicChoice(q, max_w, max_h)
    local content = VerticalGroup:new{ align = "center" }
    local used_visual = false
    if q.visual_icon then
        local px = math.floor(math.min(max_w * 0.44, max_h * 0.34, Screen:scaleBySize(220)))
        local w = Icons.make(q.visual_icon, px)
        if w then
            used_visual = true
            content[#content + 1] = w
            content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(10) }
        end
    end
    if q.prompt and q.prompt ~= "" then
        content[#content + 1] = UI.makeFittedText(q.prompt, self.font_name,
            math.floor(Screen:scaleBySize(used_visual and 30 or 42)),
            max_w, math.floor(max_h * 0.13),
            { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
    end
    if q.hint and q.hint ~= "" then
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(6) }
        content[#content + 1] = UI.makeFittedText(q.hint, "cfont",
            math.floor(Screen:scaleBySize(20)), max_w, math.floor(max_h * 0.10),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 })
    end
    content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(18) }

    local opts = q.options or {}
    local n = math.max(1, #opts)
    local cols = (n <= 3) and n or 2
    local rows = math.max(1, math.ceil(n / cols))
    local gap = math.floor(Screen:scaleBySize(14))
    local bw = math.floor((max_w - gap * (cols - 1)) / cols)
    local avail_h = math.max(math.floor(Screen:scaleBySize(160)), math.floor(max_h * 0.46))
    local bh = math.floor((avail_h - gap * (rows - 1)) / rows)
    bh = math.max(math.floor(Screen:scaleBySize(120)),
        math.min(bh, math.floor(Screen:scaleBySize(230))))

    for r = 0, rows - 1 do
        local row = HorizontalGroup:new{ align = "center" }
        for c = 0, cols - 1 do
            local idx = r * cols + c + 1
            local o = opts[idx]
            if o then
                local choice_idx = idx
                local answer = q.answer
                row[#row + 1] = UI.PicButton:new{
                    width = bw,
                    height = bh,
                    icon_factory = function(px)
                        local sc = tonumber(o.scale) or 1
                        return Icons.make(o.icon, math.max(16, math.floor(px * sc)))
                    end,
                    label = o.label or "",
                    font_name = self.font_name,
                    callback = function()
                        local correct = (choice_idx == answer)
                        local chosen = o.label or ""
                        local right = (opts[answer] and opts[answer].label) or ""
                        self:submitAnswer(correct, chosen, right)
                    end,
                }
            else
                row[#row + 1] = HorizontalSpan:new{ width = bw }
            end
            if c < cols - 1 then
                row[#row + 1] = HorizontalSpan:new{ width = gap }
            end
        end
        content[#content + 1] = row
        if r < rows - 1 then
            content[#content + 1] = VerticalSpan:new{ width = gap }
        end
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

-- Interactive games: state machine lives in mengmeng_game.lua (pure logic);
-- this renderer only draws the board and translates taps into Game.tap results.
function QuizScreen:renderGame(q, max_w, max_h)
    local kind = (q.game and q.game.kind) or "spot"
    local st = self._game_state
    if not st or st._kind ~= kind then
        local game_opts = nil
        if self.prefs and self.prefs.age_mode == "age3" then
            -- 3 岁启蒙：失误上限放宽到至少 6 次，避免挫败感
            game_opts = { max_wrong = math.max((q.game and q.game.max_wrong) or 3, 6) }
        end
        st = Game.new(q, game_opts)
        self._game_state = st
    end
    local g = q.game or {}
    local cells = st.cells or {}
    local win_show = st.show_all == true

    local content = VerticalGroup:new{ align = "center" }
    content[#content + 1] = UI.makeFittedText(Game.promptText(st, q.prompt), self.font_name,
        math.floor(Screen:scaleBySize(30)), max_w, math.floor(max_h * 0.15),
        { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
    local hint_text = win_show and "" or Game.hintText(st, q)
    if win_show then
        -- 胜利庆祝横幅：整盘翻面 + 大字夸奖，停留 3 秒后自动进反馈页。
        -- 此时隐藏操作提示并略微收窄棋盘，避免总高度超出 body_box 压到页脚。
        content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(6) }
        content[#content + 1] = UI.makeFittedText(
            "太棒啦！全部完成！", self.font_name,
            math.floor(Screen:scaleBySize(34)), max_w, math.floor(max_h * 0.14),
            { bold = true, fgcolor = Blitbuffer.COLOR_BLACK })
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
    local avail_h = math.floor(max_h * (win_show and 0.58 or 0.62))
    local cell_h = math.floor((avail_h - gap * (rows - 1)) / rows)
    cell_h = math.max(math.floor(Screen:scaleBySize(56)), math.min(cell_h, math.floor(Screen:scaleBySize(110))))

    for r = 0, rows - 1 do
        local row = HorizontalGroup:new{ align = "center" }
        for c = 0, cols - 1 do
            local idx = r * cols + c + 1
            if cells[idx] ~= nil then
                local cell_idx = idx
                local cell_label = Game.cellLabel(cells[idx])
                row[#row + 1] = GameCell:new{
                    width = cell_w,
                    height = cell_h,
                    label = cell_label,
                    icon_key = g.pic and cell_label or nil,
                    state = Game.cellState(st, idx),
                    font_name = self.font_name,
                    on_tap = function()
                        if self._closed then return end
                        -- 点击去抖在各 GameCell 内处理；逻辑判定在 Game.tap。
                        local res = Game.tap(st, cell_idx)
                        if not res.changed then return end
                        if res.finish == "win" then
                            self:onGameFinished(st, true)
                            return
                        elseif res.finish == "lose" then
                            self:onGameFinished(st, false)
                            return
                        end
                        self:rebuild(false)
                        if res.relock_delay then
                            -- 错配：先亮着两张，延时后翻回；若失误已到上限则判失败。
                            Util.scheduleIn(res.relock_delay, function()
                                if self._closed or self._game_state ~= st then return end
                                local outcome = Game.unlock(st)
                                if outcome == nil then return end
                                if outcome == "lose" then
                                    self:onGameFinished(st, false)
                                else
                                    self:rebuild(false)
                                end
                            end)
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

-- 游戏结束处理（胜利：整盘展示 WIN_SHOW_SEC 秒再自动提交；失败：直接进失败反馈）。
function QuizScreen:onGameFinished(st, success)
    if not st then return end
    st.done = true
    st.lock = false
    if success then
        st.show_all = true
        st.win_at = UI.nowSec()
        self:rebuild(false)
        Util.scheduleIn(WIN_SHOW_SEC, function()
            -- 守卫：屏幕已关 / 已离开这个游戏（撤销、前进、重建）/ 已被"继续"提前进入，
            -- 都不允许旧定时器再做任何提交，否则会误判当前题目为已答对。
            if self._closed or self._game_state ~= st or not st.win_at then return end
            st.win_at = nil
            self:submitAnswer(true, "全部完成", "完成")
        end)
    else
        self:submitAnswer(false, "差一点点", "再试一次就成功啦")
    end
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
    if fb.correct then
        -- 大星星视觉奖励（1~3 颗，按本次获得的星星数）
        local gained = math.max(1, math.min(3, (r and r.stars_gained) or 1))
        local star_px = math.floor(math.min(max_w * 0.16, max_h * 0.16, Screen:scaleBySize(96)))
        local stars = {}
        for _ = 1, gained do
            local w = Icons.make("star", star_px)
            if w then stars[#stars + 1] = w end
        end
        if #stars > 0 then
            local row = HorizontalGroup:new{ align = "center" }
            for i, w in ipairs(stars) do
                if i > 1 then row[#row + 1] = HorizontalSpan:new{ width = Screen:scaleBySize(14) } end
                row[#row + 1] = w
            end
            content[#content + 1] = VerticalSpan:new{ width = Screen:scaleBySize(4) }
            content[#content + 1] = row
        end
    end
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

-- ============================================================
-- 题型渲染器注册表（扩展点）
--   每种题型注册 { render(screen, q, max_w, max_h) -> widget,
--                  footer(screen, q, ctx) -> widget|nil }（footer 可选）。
--   新增题型只需 QuizScreen.registerRenderer("kind", {...})，无需改 rebuild。
-- ============================================================
local RENDERERS = {}

local function answerPairFooter(screen, ctx, yes_label, no_label)
    local bw = math.floor((ctx.max_w - ctx.gap) / 2)
    return HorizontalGroup:new{
        align = "center",
        UI.BigButton:new{
            width = bw, height = ctx.bh, title = yes_label, bold = true,
            callback = function() screen:submitAnswer(true) end,
        },
        HorizontalSpan:new{ width = ctx.gap },
        UI.BigButton:new{
            width = bw, height = ctx.bh, title = no_label, bold = true,
            background = Blitbuffer.COLOR_GRAY_E,
            callback = function() screen:submitAnswer(false) end,
        },
    }
end

RENDERERS.flashcard = {
    render = QuizScreen.renderFlashcard,
    footer = function(screen, _q, ctx)
        return answerPairFooter(screen, ctx, "✓ 认识 / 会了", "✕ 不认识 / 不会")
    end,
}
RENDERERS.choice = {
    render = QuizScreen.renderChoice,
    footer = function(screen, q, ctx)
        -- 有朗读音频时，底部固定放一个"听一听"大按钮
        return screen:makeListenButton(q, math.min(ctx.max_w, math.floor(ctx.W * 0.82)), ctx.bh)
    end,
}
RENDERERS.pic_choice = {
    render = QuizScreen.renderPicChoice,
    footer = function(screen, q, ctx)
        -- 图片题：底部固定"听一听"按钮（有音频时）
        return screen:makeListenButton(q, math.min(ctx.max_w, math.floor(ctx.W * 0.82)), ctx.bh)
    end,
}
RENDERERS.flip = {
    render = QuizScreen.renderFlip,
    footer = function(screen, _q, ctx)
        if not screen._flipped then return nil end
        return answerPairFooter(screen, ctx, "✓ 答对了", "✕ 没答对")
    end,
}
RENDERERS.game = {
    render = QuizScreen.renderGame,
    footer = function(screen, q, ctx)
        local st = screen._game_state
        if st and st.show_all then
            -- 胜利展示期间的"继续"按钮：提前进入反馈页（取消 3 秒自动跳转）。
            return UI.BigButton:new{
                width = math.min(ctx.max_w, math.floor(ctx.W * 0.82)),
                height = ctx.bh,
                title = "继续 →",
                bold = true,
                callback = function()
                    if screen._closed then return end
                    st.win_at = nil
                    screen:submitAnswer(true, "全部完成", "完成")
                end,
            }
        end
        return screen:makeListenButton(q, math.min(ctx.max_w, math.floor(ctx.W * 0.82)), ctx.bh)
    end,
}

function QuizScreen.registerRenderer(kind, spec)
    if type(kind) ~= "string" or type(spec) ~= "table" or type(spec.render) ~= "function" then
        return false
    end
    RENDERERS[kind] = spec
    return true
end
QuizScreen.RENDERERS = RENDERERS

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
        left_icon = "chevron.left", -- 返回上一题 / 撤销本题（用回退图标，避免被当成菜单）
        left_icon_tap_callback = function() self:undo() end,
        close_callback = function() self:confirmClose() end,
    }

    local sc = function(v) return math.floor(Screen:scaleBySize(v)) end
    local tb_h = title_bar:getHeight()
    local track_h = sc(10)
    local top_gap = sc(10)
    local body_h = math.max(200, H - tb_h - track_h - top_gap - sc(125))
    local margin = math.floor(W * 0.05)
    local max_w = W - margin * 2

    local renderer = q and RENDERERS[q.kind] or nil
    local body_renderer = renderer or RENDERERS.flashcard
    local body
    if self._feedback then
        body = self:renderFeedback(max_w, body_h)
    elseif q then
        body = body_renderer.render(self, q, max_w, body_h)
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
        local fb = self._feedback
        local listen_key = self:feedbackAudioKey(q, fb and fb.right_text)
        local total_w = math.min(max_w, math.floor(W * 0.82))
        local btn = UI.BigButton:new{
            width = listen_key and math.floor(total_w * 0.60) or total_w,
            height = bh,
            title = next_title,
            bold = true,
            callback = function() self:advance() end,
        }
        self._continue_btn = btn
        if listen_key then
            local lbtn = UI.BigButton:new{
                width = math.floor(total_w * 0.36),
                height = bh,
                icon_factory = function(px) return Icons.make("speaker", px) end,
                title = "再听一遍",
                font_name = self.font_name,
                bold = true,
                callback = function() Audio.play(listen_key) end,
            }
            self._feedback_listen_btn = lbtn
            footer = HorizontalGroup:new{
                align = "center",
                lbtn,
                HorizontalSpan:new{ width = gap },
                btn,
            }
        else
            footer = btn
        end
    else
        local ctx = { W = W, max_w = max_w, bh = bh, gap = gap }
        if q and renderer and renderer.footer then
            footer = renderer.footer(self, q, ctx)
        end
        if not footer then
            footer = TextWidget:new{
                text = "左上角 ↩ 可撤销上一题 · 右上角 × 退出",
                face = Font:getFace("xx_smallinfofont", 15),
                fgcolor = Blitbuffer.COLOR_DARK_GRAY,
                max_width = max_w,
            }
        end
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

    -- 进入新题自动朗读（有音频且开启自动朗读时）
    self:autoPlayFor(q)

    if not skip_dirty then
        UI.setDirty(self, (prog.current % FULL_REFRESH_EVERY == 1) and "flashui" or "ui")
    end
end

return QuizScreen
