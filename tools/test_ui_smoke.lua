-- Offline UI smoke tests for mengmeng.koplugin.
-- Mocks KOReader widgets/screen/clock so real mengmeng_ui + mengmeng_quiz_screen run,
-- then simulates real taps on option buttons, "继续下一题" and game cells.

local plugin_path = arg and arg[1] or "."
package.path = plugin_path .. "/?.lua;" .. plugin_path .. "/modules/?.lua;" .. package.path

local asserts = 0
local function check(cond, msg)
    asserts = asserts + 1
    if not cond then error("UI SMOKE FAIL: " .. tostring(msg), 2) end
end

-- Controllable wall clock; os.clock() is deliberately never advanced.
local fake_now = 1000000.0
local scheduled_tasks = {}
local shown_widgets = {}

-- Mock the REAL KOReader module name ("ui/time"), not "time".
-- Its now() returns an *fts fixed-point* value, exactly like the device:
-- ui/time.time.now = monotonic_coarse, and seconds must be read via to_s().
local FTS_PRECISION = 1e6
package.preload["ui/time"] = function()
    return {
        now = function() return math.floor(fake_now * FTS_PRECISION) end,
        to_s = function(fts) return fts / FTS_PRECISION end,
        s = function(sec) return math.floor(sec * FTS_PRECISION) end,
        since = function(start) return math.floor(fake_now * FTS_PRECISION) - start end,
    }
end

-- Guard: the plugin must NEVER fall back to os.clock() (CPU time).
-- On a real e-ink device os.clock() barely advances while waiting for touch,
-- which silently swallowed taps on question 2 and on game cells.
local real_clock = os.clock
os.clock = function()
    error("FATAL: os.clock() used as a clock source — CPU time stalls on e-ink", 2)
end

local function makeClass(parent)
    local cls = {}
    cls.__index = cls
    cls.super = parent
    setmetatable(cls, { __index = parent })
    function cls:extend(def)
        local sub = {}
        for k, v in pairs(def or {}) do sub[k] = v end
        sub.__index = sub
        return setmetatable(sub, { __index = self })
    end
    function cls:new(opts)
        local obj = {}
        setmetatable(obj, self)
        if opts then for k, v in pairs(opts) do obj[k] = v end end
        if obj.init then obj:init() end
        return obj
    end
    return cls
end

local Widget = makeClass(nil)
function Widget:init()
    if self.dimen and self.dimen.w and self.dimen.h then return end
    if self.width and self.height then
        self.dimen = { x = 0, y = 0, w = self.width, h = self.height }
    elseif self[1] and self[1].getSize then
        local s = self[1]:getSize()
        local b = (self.bordersize or 0) * 2
        self.dimen = { x = 0, y = 0, w = s.w + b, h = s.h + b }
    else
        self.dimen = { x = 0, y = 0, w = self.width or 120, h = self.height or 40 }
    end
end
function Widget:getSize() return self.dimen end
function Widget:free() end
function Widget:paintTo() end

local InputContainer = makeClass(Widget)
local VerticalGroup = makeClass(Widget)
function VerticalGroup:init()
    local w, h = 0, 0
    for i = 1, #self do
        if self[i] and self[i].getSize then
            local s = self[i]:getSize()
            w = math.max(w, s.w)
            h = h + s.h
        end
    end
    self.dimen = { x = 0, y = 0, w = w, h = h }
end
local HorizontalGroup = makeClass(Widget)
function HorizontalGroup:init()
    local w, h = 0, 0
    for i = 1, #self do
        if self[i] and self[i].getSize then
            local s = self[i]:getSize()
            w = w + s.w
            h = math.max(h, s.h)
        end
    end
    self.dimen = { x = 0, y = 0, w = w, h = h }
end
local CenterContainer = makeClass(Widget)
local BottomContainer = makeClass(Widget)
local FrameContainer = makeClass(Widget)
local OverlapGroup = makeClass(Widget)
function OverlapGroup:init()
    if not (self.dimen and self.dimen.w) then
        self.dimen = { x = 0, y = 0, w = 1072, h = 1448 }
    end
end

local VerticalSpan = makeClass(Widget)
function VerticalSpan:init() self.dimen = { x = 0, y = 0, w = self.width or 10, h = self.width or 10 } end
local HorizontalSpan = makeClass(Widget)
function HorizontalSpan:init() self.dimen = { x = 0, y = 0, w = self.width or 10, h = 10 } end

local TextWidget = makeClass(Widget)
function TextWidget:init()
    local sz = (self.face and self.face.size) or 20
    local t = tostring(self.text or "")
    local units = 0
    for _ in t:gmatch("[\0-\x7F]") do units = units + 0.55 end
    units = math.max(1, #t / 3 + 1) -- rough CJK width estimate
    self.dimen = { x = 0, y = 0, w = math.min(self.max_width or 2000, units * sz * 0.95), h = sz * 1.4 }
end

local Font = { getFace = function(self, name, sz) return { name = name, size = sz or 20 } end }
local function newGeom(o) o = o or {}; o.x = o.x or 0; o.y = o.y or 0; return o end
local Geom = setmetatable({}, { __call = function(_, o) return newGeom(o) end, __index = { new = function(_, o) return newGeom(o) end } })
local GestureRange = { new = function(_, o) return o end }

local Device = {
    screen = {
        getWidth = function() return 1072 end,
        getHeight = function() return 1448 end,
        scaleBySize = function(_, n) return math.floor(n * 1.5) end,
    },
    input = { group = { Back = 1 } },
}
function Device:hasKeys() return false end
function Device:hasFrontlight() return false end

local UIManager = {
    setDirty = function() end,
    close = function() end,
    show = function(_, w) shown_widgets[#shown_widgets + 1] = w end,
    nextTick = function(_, fn) if fn then fn() end end,
    scheduleIn = function(_, delay, fn) scheduled_tasks[#scheduled_tasks + 1] = { delay = delay, fn = fn } end,
}
local ButtonDialog = makeClass(Widget)
function ButtonDialog:init() self.dimen = { w = 600, h = 400 } end
local TitleBar = makeClass(Widget)
function TitleBar:init() self.dimen = { w = self.width or 1072, h = 110 } end
function TitleBar:getHeight() return self.dimen.h end
local ImageWidget = makeClass(Widget)
function ImageWidget:init() self.dimen = { w = self.width or 10, h = self.height or 10 } end
local ConfirmBox = makeClass(Widget)
local InfoMessage = makeClass(Widget)
local WidgetContainer = makeClass(InputContainer)
local DataStorage = { getSettingsDir = function() return (os.getenv("TMPDIR") or "/tmp") end }
local Dispatcher = {}
local Event = { new = function(_, name) return { name = name } end }
local FontList = { getFontList = function() return {} end }
local ffiUtil = { fsyncOpenedFile = function() end, fsyncDirectory = function() end }
local util = { splitFilePathName = function(p) return "", p end }

local BB = {}
for _, c in ipairs({ "COLOR_WHITE", "COLOR_BLACK", "COLOR_GRAY_E", "COLOR_GRAY_3", "COLOR_GRAY_D", "COLOR_DARK_GRAY" }) do
    BB[c] = 0
end

local mods = {
    ["ffi/blitbuffer"] = BB,
    ["ui/widget/buttondialog"] = ButtonDialog,
    ["ui/widget/container/bottomcontainer"] = BottomContainer,
    ["ui/widget/container/centercontainer"] = CenterContainer,
    ["ui/widget/container/framecontainer"] = FrameContainer,
    ["ui/widget/container/inputcontainer"] = InputContainer,
    ["device"] = Device,
    ["ui/font"] = Font,
    ["ui/geometry"] = Geom,
    ["ui/gesturerange"] = GestureRange,
    ["ui/widget/horizontalgroup"] = HorizontalGroup,
    ["ui/widget/horizontalspan"] = HorizontalSpan,
    ["ui/widget/overlapgroup"] = OverlapGroup,
    ["ui/widget/textwidget"] = TextWidget,
    ["ui/widget/titlebar"] = TitleBar,
    ["ui/uimanager"] = UIManager,
    ["ui/widget/verticalgroup"] = VerticalGroup,
    ["ui/widget/verticalspan"] = VerticalSpan,
    ["ui/widget/widget"] = Widget,
    ["ui/widget/imagewidget"] = ImageWidget,
    ["ui/widget/confirmbox"] = ConfirmBox,
    ["ui/widget/infomessage"] = InfoMessage,
    ["ui/widget/container/widgetcontainer"] = WidgetContainer,
    ["datastorage"] = DataStorage,
    ["dispatcher"] = Dispatcher,
    ["ui/event"] = Event,
    ["fontlist"] = FontList,
    ["ffi/util"] = ffiUtil,
    ["util"] = util,
}
for k, v in pairs(mods) do package.preload[k] = function() return v end end

-- Load real modules under test.
local UI = require("mengmeng_ui")
local QuizScreen = require("mengmeng_quiz_screen")
local SRS = require("mengmeng_srs")
local Registry = require("mengmeng_registry")
local Rewards = require("mengmeng_rewards")
local Icons = require("mengmeng_icons")
Icons.setDir(plugin_path .. "/images")

-- Audio fake: pretend gst-launch + mp3-mad chain is available; record every play command.
local Audio = require("mengmeng_audio")
local audio_cmds = {}
Audio.reset()
Audio.setDir(plugin_path .. "/audio")
Audio.setPidFile("/tmp/mm_ui_audio_test.pid")
Audio._capture = function(cmd)
    if cmd:find("for e in", 1, true) then
        return "filesrc mp3parse mad audioconvert audioresample mixersink "
    end
    if cmd:find("gst-launch", 1, true) then return "/usr/bin/gst-launch-0.10\n" end
    if cmd:find("gst-inspect", 1, true) then return "/usr/bin/gst-inspect-0.10\n" end
    return ""
end
Audio._exec = function(cmd) audio_cmds[#audio_cmds + 1] = cmd; return 0 end
Audio._file_exists = function(p) return type(p) == "string" and p:sub(-4) == ".mp3" end
Audio._read = function() return nil end

local function last_audio_play()
    for i = #audio_cmds, 1, -1 do
        local c = audio_cmds[i]
        if c:find("gst%-launch") then return c end
    end
    return nil
end

local function findWidget(root, pred)
    local seen = {}
    local found
    local function walk(node)
        if found or type(node) ~= "table" or seen[node] then return end
        seen[node] = true
        if pred(node) then found = node; return end
        for i = 1, #node do
            if type(node[i]) == "table" then walk(node[i]) end
        end
        if node.frame and not seen[node.frame] then walk(node.frame) end
    end
    walk(root)
    return found
end

Registry._test_files = { "qimeng.lua", "shizi.lua", "pinyin.lua", "yuwen.lua", "shuxue.lua", "yingyu.lua", "game.lua" }
local all_modules = Registry.load(plugin_path, loadfile)

-- Traverse numeric child slots to collect interactive widgets.
local function collectWidgets(root)
    local buttons, cells, texts, icons = {}, {}, {}, {}
    local seen = {}
    local function walk(node)
        if type(node) ~= "table" or seen[node] then return end
        seen[node] = true
        if node.ges_events then
            if node.ges_events.TapButton then buttons[#buttons + 1] = node end
            if node.ges_events.TapCell then cells[#cells + 1] = node end
        end
        if node.text ~= nil and node.getSize ~= nil then
            texts[#texts + 1] = tostring(node.text)
        end
        if node.file then icons[#icons + 1] = node end
        for i = 1, #node do
            if type(node[i]) == "table" then walk(node[i]) end
        end
        if node.frame and not seen[node.frame] then walk(node.frame) end
    end
    walk(root)
    return buttons, cells, texts, icons
end

-- Execute (and clear) all scheduled timers, like a UI tick after their delay.
local function runScheduledTasks()
    local tasks = scheduled_tasks
    scheduled_tasks = {}
    for _, t in ipairs(tasks) do t.fn() end
    return tasks
end

local function tapNode(node)
    if node.onTapButton then return node:onTapButton() end
    if node.onTapCell then return node:onTapCell() end
end

local function makeQuizScreen(qs_list, title, prefs, extra)
    local session = SRS.Session.new{
        title = title or "smoke",
        records = {},
        queue = SRS.buildQueue(qs_list, {}, { mode = "all_unit" }),
    }
    local opts = {
        session = session,
        prefs = prefs or {},
        rewards_state = Rewards.newState(),
        on_save = function() end,
        on_close = function() end,
    }
    if extra then
        for k, v in pairs(extra) do opts[k] = v end
    end
    local screen = QuizScreen:new(opts)
    return screen, session
end

local function run()
    -- 1. Choice question -> feedback -> tap "继续下一题" advances immediately
    local choice_qs = {
        { id = "t:1", kind = "choice", prompt = "1+1=?", options = { "2", "3", "4" }, answer = 1, explain = "1+1=2" },
        { id = "t:2", kind = "choice", prompt = "2+2=?", options = { "4", "5", "6" }, answer = 1, explain = "2+2=4" },
        { id = "t:3", kind = "choice", prompt = "3+3=?", options = { "6", "7", "8" }, answer = 1, explain = "3+3=6" },
    }
    local screen, session = makeQuizScreen(choice_qs)
    local buttons, _, _ = collectWidgets(screen)
    check(#buttons == 3, "3 option buttons rendered, got " .. #buttons)
    local target_btn
    for _, b in ipairs(buttons) do if b.title == "2" then target_btn = b end end
    check(target_btn ~= nil, "correct option button found")
    tapNode(target_btn)
    check(screen._feedback ~= nil and screen._feedback.correct == true, "feedback screen shown after answering")

    -- Advance WITHOUT advancing os.clock(); only wall clock advances (real device sleep behavior).
    fake_now = fake_now + 1.0
    local _, _, fb_texts = collectWidgets(screen)
    buttons = collectWidgets(screen)
    local cont_btn
    for _, b in ipairs(buttons) do
        if type(b.title) == "string" and b.title:find("继续下一题") then cont_btn = b end
    end
    check(cont_btn ~= nil, "继续下一题 button rendered in tree")
    -- Ensure footer fits inside screen height budget.
    check(screen._footer_box and screen._footer_box:getSize().h <= 1448 * 0.25,
        "footer height reasonable: " .. tostring(screen._footer_box and screen._footer_box:getSize().h))
    tapNode(cont_btn)
    check(screen._feedback == nil, "feedback cleared after tapping 继续下一题")
    check(session:progress().current == 2 and session:current().item.id == "t:2",
        "advanced to question 2, current=" .. tostring(session:progress().current))

    -- Even an immediate tap after another 0.2s must advance (regression for 0.25s CPU-clock lock).
    fake_now = fake_now + 0.3
    local btns2 = collectWidgets(screen)
    for _, b in ipairs(btns2) do if b.title == "4" then tapNode(b) end end
    check(screen._feedback ~= nil, "second question answered")
    fake_now = fake_now + 0.2
    local btns3 = collectWidgets(screen)
    local cont2
    for _, b in ipairs(btns3) do if type(b.title) == "string" and b.title:find("继续下一题") then cont2 = b end end
    tapNode(cont2)
    check(session:progress().current == 3, "advanced to question 3")
    print("[PASS] UI-1. Choice -> feedback -> 继续下一题 tap chain works (wall-clock debounce)")

    -- 1b. REGRESSION (reported on device): "第 2 题无法继续下一题".
    -- Real cause was UI.nowSec() falling back to os.clock() (CPU time), which
    -- stalls while the e-ink screen sleeps, so the debounce window never expired.
    -- Here wall time advances but CPU time is frozen (os.clock is a hard error).
    local r_qs = {}
    for i = 1, 6 do
        r_qs[i] = { id = "r:" .. i, kind = "choice", prompt = "Q" .. i,
                    options = { "A", "B" }, answer = 1, explain = "e" .. i }
    end
    local rs, rsess = makeQuizScreen(r_qs)
    for round = 1, 5 do
        fake_now = fake_now + 3.0 -- user reads the card for 3 real seconds
        local rb = collectWidgets(rs)
        for _, b in ipairs(rb) do
            if b.title == "A" then tapNode(b) end
        end
        check(rs._feedback ~= nil, "round " .. round .. " answered")
        fake_now = fake_now + 1.0
        local rc = collectWidgets(rs)
        local cont
        for _, b in ipairs(rc) do
            if type(b.title) == "string" and b.title:find("继续") then cont = b end
        end
        check(cont ~= nil, "round " .. round .. " continue button present")
        tapNode(cont)
        check(rs._feedback == nil, "round " .. round .. " continue tap accepted (not swallowed)")
        check(rsess:progress().current == round + 1,
            "round " .. round .. " advanced to " .. (round + 1) .. ", got " .. rsess:progress().current)
    end
    print("[PASS] UI-1b. Regression: questions 2..6 all advance while CPU clock is frozen")

    -- 1c. REGRESSION (reported on device): "游戏第 2 题无法点击选项".
    -- Cause: advance() used to write self._last_action, which the screen-level
    -- debounceOk() then rejected for every cell of the NEXT question.
    local g2_qs = {
        { id = "g2:1", kind = "game", prompt = "找 1",
          game = { kind = "spot", cells = { "花", "草", "花", "木" }, targets = { "花" }, max_wrong = 3 } },
        { id = "g2:2", kind = "game", prompt = "找 2",
          game = { kind = "spot", cells = { "石", "水", "石", "火" }, targets = { "石" }, max_wrong = 3 } },
    }
    local g2, g2sess = makeQuizScreen(g2_qs)
    for round = 1, 2 do
        -- NOTE: deliberately do NOT advance the clock between cell taps.
        -- On device, a child taps two cells within one debounce window; if the
        -- screen-level debounce was polluted by advance(), the first tap of the
        -- NEXT question is rejected and the board looks frozen.
        local guard = 0
        while not g2._feedback and guard < 10 do
            guard = guard + 1
            if g2._game_state and g2._game_state.show_all then
                local vb
                for _, b in ipairs(collectWidgets(g2)) do
                    if type(b.title) == "string" and b.title:find("继续") then vb = b end
                end
                if vb then tapNode(vb) break end
            end
            local _, cells = collectWidgets(g2)
            local tgt = (round == 1) and "花" or "石"
            for _, c in ipairs(cells) do
                if tostring(c.label) == tgt and c.state ~= "matched" then
                    tapNode(c)
                    break
                end
            end
        end
        check(g2._feedback ~= nil, "game round " .. round .. " completable (cells accepted taps)")
        fake_now = fake_now + 1.0
        local gb = collectWidgets(g2)
        local gc
        for _, b in ipairs(gb) do
            if type(b.title) == "string" and (b.title:find("继续") or b.title:find("完成啦")) then gc = b end
        end
        check(gc ~= nil, "game round " .. round .. " continue present")
        tapNode(gc)
    end
    check(g2sess:progress().current >= 2 or g2sess:isFinished(),
        "game question 2 was reachable and playable")
    print("[PASS] UI-1c. Regression: game question 2 cells accept taps after advancing")

    -- 1d. Undo during feedback must roll back stars (no star farming).
    local u_qs = { { id = "u:1", kind = "choice", prompt = "U", options = { "A", "B" }, answer = 1, explain = "u" } }
    local us = makeQuizScreen(u_qs)
    local stars0 = us.rewards_state.stars
    for attempt = 1, 4 do
        fake_now = fake_now + 1.0
        for _, b in ipairs(collectWidgets(us)) do
            if b.title == "A" then tapNode(b) end
        end
        check(us._feedback ~= nil, "undo attempt " .. attempt .. " answered")
        fake_now = fake_now + 1.0
        us:undo()
        check(us._feedback == nil, "undo attempt " .. attempt .. " returned to question")
    end
    check(us.rewards_state.stars == stars0,
        "undo rolls back stars: expected " .. stars0 .. ", got " .. us.rewards_state.stars)
    print("[PASS] UI-1d. Undo rolls back stars (no farming)")

    -- 2. Every game level: render without error, spot shows face-up labels, can be completed by tapping.
    local game_mod
    for _, m in ipairs(all_modules) do if m.id == "game" then game_mod = m end end
    check(game_mod ~= nil, "game module exists")
    local total_games = 0
    for _, u in ipairs(game_mod.units) do
        local uqs = Registry.getUnitQuestions(game_mod, u.id)
        for _, q in ipairs(uqs) do
            total_games = total_games + 1
            fake_now = fake_now + 10
            scheduled_tasks = {}
            local gs, gsess = makeQuizScreen({ q }, u.title)
            local kind = q.game.kind
            local _, cells = collectWidgets(gs)
            check(#cells >= 4, "game cells rendered for " .. q.id)
            if kind == "spot" then
                for _, c in ipairs(cells) do
                    local _, _, texts = collectWidgets(c)
                    local joined = table.concat(texts, "|")
                    check(not joined:find("?", 1, true), "spot cell is face-up, not '?': " .. tostring(joined))
                end
                -- Tap matching cells until feedback.
                local guard = 0
                while not gs._feedback and guard < 30 do
                    guard = guard + 1
                    if gs._game_state and gs._game_state.show_all then
                        local vb
                        for _, b in ipairs(collectWidgets(gs)) do
                            if type(b.title) == "string" and b.title:find("继续") then vb = b end
                        end
                        if vb then tapNode(vb) break end
                    end
                    fake_now = fake_now + 1
                    local _, cur_cells = collectWidgets(gs)
                    local tapped = false
                    for _, c in ipairs(cur_cells) do
                        local is_t = false
                        for _, t in ipairs(q.game.targets or {}) do if tostring(t) == tostring(c.label) then is_t = true end end
                        if is_t and c.state ~= "matched" then
                            tapNode(c)
                            tapped = true
                            break
                        end
                    end
                    check(tapped or gs._feedback, "found target cell to tap in " .. q.id)
                end
                check(gs._feedback and gs._feedback.correct == true, "spot game completed: " .. q.id)
            elseif kind == "sum10" then
                local target_sum = q.game.target_sum or 10
                local guard = 0
                while not gs._feedback and guard < 30 do
                    guard = guard + 1
                    if gs._game_state and gs._game_state.show_all then
                        local vb
                        for _, b in ipairs(collectWidgets(gs)) do
                            if type(b.title) == "string" and b.title:find("继续") then vb = b end
                        end
                        if vb then tapNode(vb) break end
                    end
                    local st = gs._game_state
                    -- find two non-cleared numbers that sum to target
                    local pick_a, pick_b
                    for i = 1, #(st.cells or {}) do
                        for j = i + 1, #(st.cells or {}) do
                            if not st.cleared[i] and not st.cleared[j] and not st.sel[i] and not st.sel[j] then
                                if (tonumber(st.cells[i]) + tonumber(st.cells[j])) == target_sum then
                                    pick_a, pick_b = i, j
                                    break
                                end
                            end
                        end
                        if pick_a then break end
                    end
                    check(pick_a and pick_b, "sum pair exists in " .. q.id)
                    fake_now = fake_now + 1
                    local _, cur_cells = collectWidgets(gs)
                    tapNode(cur_cells[pick_a])
                    fake_now = fake_now + 1
                    _, cur_cells = collectWidgets(gs)
                    -- after first tap rebuild happens so re-collect by index in same layout order
                    if cur_cells[pick_b] then tapNode(cur_cells[pick_b]) end
                end
                check(gs._feedback and gs._feedback.correct == true, "sum game completed: " .. q.id)
            elseif kind == "match" then
                -- Test mismatch lock & recovery first: flip two non-matching cards.
                local st = gs._game_state
                local idx1, idx2
                for i = 1, #st.cells do
                    for j = i + 1, #st.cells do
                        if st.cells[i].pair ~= st.cells[j].pair and not idx1 then idx1, idx2 = i, j end
                    end
                end
                fake_now = fake_now + 1
                local _, mcells = collectWidgets(gs)
                tapNode(mcells[idx1])
                fake_now = fake_now + 1
                _, mcells = collectWidgets(gs)
                tapNode(mcells[idx2])
                check(gs._game_state.lock == true and #gs._game_state.flips == 2, "mismatch locks board briefly")
                -- Run scheduled close timer.
                runScheduledTasks()
                check(gs._game_state.lock == false and #gs._game_state.flips == 0, "cards flip back after timer, not locked forever")
                -- Now solve all pairs by matching pair id.
                local guard = 0
                while not gs._feedback and guard < 50 do
                    guard = guard + 1
                    if gs._game_state and gs._game_state.show_all then
                        local vb
                        for _, b in ipairs(collectWidgets(gs)) do
                            if type(b.title) == "string" and b.title:find("继续") then vb = b end
                        end
                        if vb then tapNode(vb) break end
                    end
                    local st2 = gs._game_state
                    local a, b
                    local function alreadyFlipped(idx)
                        for _, f in ipairs(st2.flips) do if f == idx then return true end end
                        return false
                    end
                    for i = 1, #st2.cells do
                        local pi = st2.cells[i].pair
                        if not st2.matched[pi] and not alreadyFlipped(i) then
                            for j = i + 1, #st2.cells do
                                if st2.cells[j].pair == pi and not st2.matched[pi] then a, b = i, j break end
                            end
                        end
                        if a then break end
                    end
                    check(a and b, "unmatched pair remains in " .. q.id)
                    fake_now = fake_now + 1
                    local _, cc = collectWidgets(gs)
                    tapNode(cc[a])
                    fake_now = fake_now + 1
                    _, cc = collectWidgets(gs)
                    -- REGRESSION: tapping card N must reveal card N, not always the
                    -- first card. flips is an ARRAY of indices; reading it as
                    -- flips[cell_idx] made every tap reveal cell #1.
                    -- Verify on EVERY first flip, not just one sampled index.
                    do
                        local _, after = collectWidgets(gs)
                        local shown = {}
                        for k, cell in ipairs(after) do
                            if cell.state == "shown" then shown[#shown + 1] = k end
                        end
                        check(#shown == 1 and shown[1] == a,
                            "tap card " .. a .. " reveals exactly card " .. a ..
                            " (got " .. tostring(shown[1] or "none") .. ") in " .. q.id)
                    end
                    tapNode(cc[b])
                end
                check(gs._feedback and gs._feedback.correct == true, "match game completed: " .. q.id)
            end
            -- Continue button after game feedback.
            fake_now = fake_now + 1
            local gbtns = collectWidgets(gs)
            local gc
            for _, b in ipairs(gbtns) do if type(b.title) == "string" and (b.title:find("继续") or b.title:find("完成啦")) then gc = b end end
            check(gc ~= nil, "continue button present after game " .. q.id)
            tapNode(gc)
        end
    end
    print("[PASS] UI-2. All " .. total_games .. " game levels render face-up / flip and can be completed by taps")

    -- 3. Flashcard flow works with feedback screen too.
    local fq = { { id = "f:1", kind = "flashcard", prompt = "日", hint = "日出", explain = "日" },
                 { id = "f:2", kind = "flashcard", prompt = "月", hint = "月亮", explain = "月" } }
    local fs = makeQuizScreen(fq)
    local fbtns = collectWidgets(fs)
    for _, b in ipairs(fbtns) do if b.title and b.title:find("认识") then tapNode(b) end end
    check(fs._feedback ~= nil, "flashcard feedback shown")
    fake_now = fake_now + 1
    local fbtns2 = collectWidgets(fs)
    for _, b in ipairs(fbtns2) do if b.title and b.title:find("继续") then tapNode(b) end end
    check(fs.session:progress().current == 2, "flashcard advanced")
    print("[PASS] UI-3. Flashcard feedback flow verified")

    -- 4. Game win celebration: board stays face-up with a banner, "继续" advances
    --    early, and the 3s auto-advance still fires (without double-submitting).
    local gq
    for _, u in ipairs(game_mod.units) do
        if u.id == "match_pinyin" then gq = Registry.getUnitQuestions(game_mod, u.id)[1] end
    end
    check(gq ~= nil, "match_pinyin question available for win-display test")

    local function solveMatchAll(gs, stop_on_win)
        local guard = 0
        while not gs._feedback and guard < 60 do
            guard = guard + 1
            local st2 = gs._game_state
            if st2 and st2.show_all then
                if stop_on_win then break end
                local vb
                for _, b in ipairs(collectWidgets(gs)) do
                    if type(b.title) == "string" and b.title:find("继续") then vb = b end
                end
                check(vb ~= nil, "win-state continue button present")
                local _, _, wtexts = collectWidgets(gs)
                check(table.concat(wtexts, "|"):find("太棒啦", 1, true),
                    "celebration banner shown during win display")
                tapNode(vb)
            else
                local a, b
                for i = 1, #st2.cells do
                    local pi = st2.cells[i].pair
                    if not st2.matched[pi] then
                        for j = i + 1, #st2.cells do
                            if st2.cells[j].pair == pi and not st2.matched[pi] then a, b = i, j break end
                        end
                    end
                    if a then break end
                end
                check(a and b, "unmatched pair remains")
                fake_now = fake_now + 1
                local _, cc = collectWidgets(gs)
                tapNode(cc[a])
                fake_now = fake_now + 1
                _, cc = collectWidgets(gs)
                tapNode(cc[b])
            end
        end
    end

    -- early-continue path
    fake_now = fake_now + 10
    scheduled_tasks = {}
    local ws, wsess = makeQuizScreen({ gq }, "win early")
    solveMatchAll(ws, false)
    check(ws._feedback ~= nil and ws._feedback.correct == true, "early continue submits correct answer")
    local cur_before = wsess:progress().current
    runScheduledTasks()
    check(wsess:progress().current == cur_before, "stale win timer does not double-advance")

    -- auto path: solve until win display, then let the 3s timer fire
    fake_now = fake_now + 10
    scheduled_tasks = {}
    local aw, awsess = makeQuizScreen({ gq }, "win auto")
    solveMatchAll(aw, true)
    check(aw._game_state and aw._game_state.show_all, "win display entered (board face-up)")
    local _, _, awtexts = collectWidgets(aw)
    check(table.concat(awtexts, "|"):find("太棒啦", 1, true), "banner visible on win display")
    check(#scheduled_tasks >= 1, "3s auto-advance scheduled on win")
    check(math.abs((scheduled_tasks[#scheduled_tasks].delay or 0) - 3.0) < 1e-6,
        "win display delay is 3.0s (got " .. tostring(scheduled_tasks[#scheduled_tasks].delay) .. ")")
    fake_now = fake_now + 3.0
    runScheduledTasks()
    check(aw._feedback ~= nil and aw._feedback.correct == true, "auto-advance after 3s submits feedback")
    print("[PASS] UI-4. Game win celebration: 3s face-up display + early continue + auto-advance")

    -- 5. Unit screen: big icon cards, long-press management, pagination.
    local UnitScreen = require("mengmeng_unit_screen")
    local hold_fired = false
    local units12 = {}
    for i = 1, 12 do
        units12[#units12 + 1] = {
            title = "第" .. i .. "关 · 测试关",
            icon_key = "star",
            stats = "未学 10 / 10题",
            callback = function() end,
            hold_callback = function() hold_fired = true end,
        }
    end
    local uscreen = UnitScreen:new{
        entries = {
            title = "识字",
            subtitle = "已学 0 / 176 题 · 今日待复习 0",
            specials = {
                { title = "今日复习", icon_key = "clock", stats = "待复习 3 题", bold = true, callback = function() end },
                { title = "错题本", icon_key = "cross", stats = "暂无错题", callback = function() end },
                { title = "综合练习", icon_key = "book", stats = "未学 176 / 176题", callback = function() end },
            },
            units = units12,
        },
        on_open_settings = function() end,
        on_close = function() end,
    }
    local ubtns, _, _, uicons = collectWidgets(uscreen)
    check(#uicons >= 3, "unit screen renders cartoon icons: " .. #uicons)
    local hold_btn
    for _, b in ipairs(ubtns) do if b.hold_callback then hold_btn = b end end
    check(hold_btn ~= nil, "unit cards carry hold gesture")
    do
        -- KOReader stores each gesture as a list: ges_events.<Name> = { GestureRange:new{ ges=... } }
        local hold_ev = hold_btn.ges_events and hold_btn.ges_events.HoldCard
        check(type(hold_ev) == "table" and hold_ev[1] and hold_ev[1].ges == "hold",
            "hold gesture is registered with KOReader ges='hold'")
        local tap_ev = hold_btn.ges_events and hold_btn.ges_events.TapButton
        check(type(tap_ev) == "table" and tap_ev[1] and tap_ev[1].ges == "tap",
            "tap gesture still registered")
    end
    check(type(hold_btn.onHoldCard) == "function", "hold handler onHoldCard exists")
    hold_btn:onHoldCard()
    check(hold_fired, "long-press triggers unit management dialog")
    local next_btn
    for _, b in ipairs(ubtns) do
        if type(b.title) == "string" and b.title:find("下一页") then next_btn = b end
    end
    check(next_btn ~= nil, "pagination buttons shown for 12 units")
    tapNode(next_btn)
    local _, _, utexts2 = collectWidgets(uscreen)
    check(table.concat(utexts2, "|"):find("第 2 / 2 页", 1, true), "page 2 reached after tapping next")
    print("[PASS] UI-5. Unit screen: icon cards + long-press + pagination")

    -- 6. Cartoon icons on flashcards / choices; absent when q.icon is nil.
    local s6 = makeQuizScreen({ { id = "i:1", kind = "flashcard", prompt = "虎", hint = "老虎",
        explain = "虎", visual = { grid = true }, icon = "tiger" } })
    local _, _, _, i6 = collectWidgets(s6)
    check(#i6 >= 1, "flashcard shows cartoon icon next to 虎")

    local s7 = makeQuizScreen({ { id = "i:2", kind = "choice", prompt = "「猫」的英文是？",
        options = { "cat", "dog", "bird" }, answer = 1, explain = "猫 = cat", icon = "cat" } })
    local _, _, _, i7 = collectWidgets(s7)
    check(#i7 >= 1, "choice shows cartoon icon beside prompt")
    local s8 = makeQuizScreen({ { id = "i:3", kind = "flashcard", prompt = "日", hint = "日出", explain = "日" } })
    local _, _, _, i8 = collectWidgets(s8)
    check(#i8 == 0, "question without icon renders no image")
    print("[PASS] UI-6. Cartoon icons attach to flashcards/choices only when provided")

    -- 4b. Regression: undo / close during the 3s celebration must not let the
    --     stale timer answer the (now previous) question.
    fake_now = fake_now + 10
    scheduled_tasks = {}
    local pre_q = { id = "probe:1", kind = "choice", prompt = "1+1=?",
        options = { "2", "3" }, answer = 1, explain = "1+1=2" }
    local ua = makeQuizScreen({ pre_q, gq }, "win undo")
    local correct_btn
    for _, b in ipairs(collectWidgets(ua)) do if b.title == "2" then correct_btn = b end end
    check(correct_btn ~= nil, "probe: first question rendered")
    fake_now = fake_now + 1.0
    tapNode(correct_btn)
    check(ua._feedback ~= nil and ua._feedback.correct == true, "probe: first question answered")
    fake_now = fake_now + 1.0
    for _, b in ipairs(collectWidgets(ua)) do
        if type(b.title) == "string" and b.title:find("继续下一题") then tapNode(b) break end
    end
    check(ua.session:progress().current == 2, "probe: advanced to the game question")
    solveMatchAll(ua, true)
    check(ua._game_state and ua._game_state.show_all, "probe: in celebration display")
    fake_now = fake_now + 1.0
    ua:undo()
    check(ua.session:progress().current == 1, "undo during celebration returns to previous question")
    check(ua._feedback == nil, "no feedback immediately after undo")
    local stars_after_undo = ua.rewards_state.stars
    fake_now = fake_now + 3.0
    runScheduledTasks()
    check(ua._feedback == nil, "stale win timer does NOT submit for the previous question")
    check(ua.rewards_state.stars == stars_after_undo, "stars untouched by stale win timer")

    fake_now = fake_now + 10
    scheduled_tasks = {}
    local cw = makeQuizScreen({ gq }, "win close")
    solveMatchAll(cw, true)
    check(cw._game_state and cw._game_state.show_all, "close probe: in celebration display")
    cw:onClose()
    check(cw._closed == true, "onClose marks screen closed")
    local stars_before_close = cw.rewards_state.stars
    fake_now = fake_now + 3.0
    runScheduledTasks()
    check(cw._feedback == nil, "stale win timer after onClose does nothing")
    check(cw.rewards_state.stars == stars_before_close, "stars untouched after close")
    print("[PASS] UI-4b. Celebration cancelled by undo / close (stale 3s timer guarded)")

    -- 7. main.lua wiring: icon keys flow from modules into unit cards and home cards.
    local Plugin = require("main")
    local HomeScreen = require("mengmeng_home")
    local function fakePlugin()
        local f = {
            path = plugin_path,
            records = {},
            prefs = { font_name = nil },
            getUnitQuestions = function(_, mod, uid) return Registry.getUnitQuestions(mod, uid) end,
            getAllQuestions = function(_, mod) return Registry.getAllQuestions(mod) end,
            getStats = function(self2, mod)
                return SRS.computeStats(Registry.getAllQuestions(mod), self2.records[mod.id] or {}, os.time())
            end,
            ensureLoaded = function() return true end,
            refreshHomeScreen = function() end,
            saveProgress = function() end,
        }
        -- inherit the real MengmengPlugin methods (buildUnitEntries, showUnitMenu, ...)
        setmetatable(f, { __index = Plugin })
        return f
    end
    local shizi_mod
    for _, m in ipairs(all_modules) do if m.id == "shizi" then shizi_mod = m end end
    check(shizi_mod ~= nil and shizi_mod.units[1].icon ~= nil, "shizi units carry icon keys")
    local fp = fakePlugin()
    fp.records.shizi = {}
    local entries = Plugin.buildUnitEntries(fp, shizi_mod)
    check(#entries.units == #shizi_mod.units, "buildUnitEntries: one card per unit")
    check(entries.units[1].icon_key == shizi_mod.units[1].icon,
        "unit card icon_key comes from module unit.icon")
    check(#entries.specials == 3, "three quick-action cards (review / mistakes / all)")
    check(entries.specials[1].icon_key == "clock" and entries.specials[1].title == "今日复习",
        "quick-action cards wired with icons")
    for _, u in ipairs(entries.units) do
        check(u.icon_key ~= nil, "unit card has an icon_key: " .. u.title)
    end
    Plugin.showUnitMenu(fp, shizi_mod)
    check(fp.unit_screen ~= nil, "showUnitMenu builds the custom unit screen")
    local _, _, _, real_icons = collectWidgets(fp.unit_screen)
    check(#real_icons >= 3, "real unit screen renders cartoon icons: " .. #real_icons)
    Plugin.refreshUnitScreen(fp) -- must not error
    fp.unit_screen:onClose()
    check(fp.unit_screen == nil and fp.active_module == nil, "closing unit screen clears plugin refs")

    local hs = HomeScreen:new{
        modules = { { id = "shizi", name = "识字", badge = "字", icon = "book", desc = "大字认读",
            order = 10, units = {}, getQuestions = function() return {} end } },
        prefs = {},
        get_summary = function()
            return { due_count = 0, total = 0, seen_count = 0, mastered_count = 0 }
        end,
        get_rewards = function() return nil end,
        on_select_module = function() end,
        on_open_settings = function() end,
        on_close = function() end,
    }
    local hbtns, _, _, hicons = collectWidgets(hs)
    check(#hbtns >= 1 and type(hbtns[1].icon_factory) == "function",
        "home card receives an icon_factory bound to module.icon")
    check(#hicons >= 1, "home card renders its module icon widget")
    print("[PASS] UI-7. main.lua wiring: module/unit/home icon keys flow into cards")

    -- 8. Renderer registry: new question kinds can be registered without touching rebuild.
    local crafted = 0
    local reg_ok = QuizScreen.registerRenderer("custom_kind", {
        render = function(screen, q, max_w, max_h)
            crafted = crafted + 1
            return UI.makeFittedText(q.prompt, "cfont", 30, max_w, max_h, {})
        end,
        footer = function(screen, q, ctx)
            return UI.BigButton:new{
                width = ctx.max_w, height = ctx.bh, title = "自定义按钮",
                callback = function() screen._custom_tapped = true end,
            }
        end,
    })
    check(reg_ok == true, "registerRenderer accepts a valid spec")
    check(QuizScreen.registerRenderer("bad", {}) == false, "registerRenderer rejects spec without render")
    local cq = makeQuizScreen({ { id = "c:1", kind = "custom_kind", prompt = "自定义题" } })
    check(crafted >= 1, "custom renderer invoked")
    local custom_btn
    for _, b in ipairs(collectWidgets(cq)) do
        if b.title == "自定义按钮" then custom_btn = b end
    end
    check(custom_btn ~= nil, "custom footer rendered")
    tapNode(custom_btn)
    check(cq._custom_tapped == true, "custom footer callback works")
    check(type(QuizScreen.RENDERERS.flashcard.render) == "function"
        and type(QuizScreen.RENDERERS.game.footer) == "function",
        "built-in renderers registered")
    print("[PASS] UI-8. Renderer registry supports new question kinds without touching rebuild")

    -- 9. Settings dialogs (extracted module) driven through the plugin facade.
    local Settings = require("mengmeng_settings")
    local msgs, saved_prefs, refreshed = {}, 0, 0
    local fake_p = {
        prefs = { shuffle_new = false, font_name = nil },
        records = {},
        modules = {},
        unit_screen = nil,
        savePrefs = function() saved_prefs = saved_prefs + 1 end,
        saveProgress = function() end,
        refreshVisibleScreens = function() refreshed = refreshed + 1 end,
        message = function(_, text) msgs[#msgs + 1] = text end,
        getStats = function()
            return { total = 3, seen_count = 1, due_count = 0, weak_count = 0, mastered_count = 1 }
        end,
        getUnitQuestions = function() return {} end,
    }
    local function btnByPrefix(buttons, prefix)
        for _, row in ipairs(buttons or {}) do
            local item = row[1]
            if item and type(item.text) == "string" and item.text:find(prefix, 1, true) then
                return item
            end
        end
    end
    shown_widgets = {}
    Settings.showSettingsDialog(fake_p, nil)
    local dlg = shown_widgets[#shown_widgets]
    check(dlg ~= nil and type(dlg.buttons) == "table", "settings dialog shown")
    local shuffle_btn = btnByPrefix(dlg.buttons, "新题顺序：按单元顺序")
    check(shuffle_btn ~= nil, "shuffle toggle button present")
    shuffle_btn.callback()
    check(fake_p.prefs.shuffle_new == true and saved_prefs == 1, "shuffle toggle persists via plugin:savePrefs")
    dlg = shown_widgets[#shown_widgets]
    local help_btn = btnByPrefix(dlg.buttons, "使用与扩展说明")
    check(help_btn ~= nil, "help button present")
    help_btn.callback()
    check(#msgs == 1 and msgs[1]:find("艾宾浩斯", 1, true) ~= nil, "help text shown through plugin:message")
    dlg = shown_widgets[#shown_widgets]
    local stats_btn = btnByPrefix(dlg.buttons, "查看学习统计")
    stats_btn.callback()
    check(#msgs == 2 and msgs[2]:find("小小启蒙家总览", 1, true) ~= nil, "stats overview shown")
    print("[PASS] UI-9. Settings dialogs extracted into mengmeng_settings still work")

    -- 10. UI.buildCardGrid: shared layout helper for home & unit screen.
    local g5 = UI.buildCardGrid({ 1, 2, 3, 4, 5 }, {
        content_w = 1000, card_h = 100, gap = 20, cols = 2,
        make_card = function() return HorizontalSpan:new{ width = 10 } end,
    })
    check(g5.cols == 2 and g5.rows == 3, "5 items in 2 cols => 3 rows")
    check(g5.card_w == 490, "card width = (1000-20)/2 = 490, got " .. tostring(g5.card_w))
    check(g5.widget ~= nil, "grid widget built")
    local gempty = UI.buildCardGrid({}, { content_w = 1000, cols = 2, gap = 20, card_h = 10 })
    check(gempty.rows == 1, "empty grid keeps one placeholder row")
    print("[PASS] UI-10. UI.buildCardGrid shared layout helper verified")

    -- 11. Audio entry: autoplay + 听一听 button + feedback voice + off switch
    do
        local aq = {
            id = "audio:1", kind = "flashcard", prompt = "虎", hint = "老虎",
            explain = "虎（老虎）", visual = { grid = true }, icon = "tiger", audio = "shizi_虎",
        }
        local aq2 = {
            id = "audio:2", kind = "flashcard", prompt = "猫", hint = "小猫",
            explain = "猫（小猫）", visual = { grid = true }, icon = "cat", audio = "shizi_猫",
        }
        audio_cmds = {}
        local ascreen = makeQuizScreen({ aq, aq2 }, "audio test",
            { sound_enabled = true, auto_audio = true })
        local first = last_audio_play()
        check(first ~= nil, "auto-play launches audio on question show")
        check(first:find("shizi_虎%.mp3") ~= nil, "auto-play plays the question audio: " .. tostring(first))
        local plays_before = #audio_cmds
        ascreen:rebuild(false)
        check(#audio_cmds == plays_before and last_audio_play() == first,
            "rebuilding the same question does not replay audio")
        local listen
        for _, b in ipairs(collectWidgets(ascreen)) do
            if b.title == "听一听" then listen = b end
        end
        check(listen ~= nil, "flashcard shows 听一听 button")
        check(type(listen.icon_factory) == "function", "listen button has speaker icon factory")
        tapNode(listen)
        local after_listen = last_audio_play()
        check(#audio_cmds > plays_before and after_listen:find("shizi_虎%.mp3") ~= nil,
            "tapping 听一听 plays audio")
        fake_now = fake_now + 1
        local fb_before = #audio_cmds
        for _, b in ipairs(collectWidgets(ascreen)) do
            if type(b.title) == "string" and b.title:find("认识", 1, true) then tapNode(b); break end
        end
        check(ascreen._feedback ~= nil, "flashcard answered")
        local praise = last_audio_play()
        check(#audio_cmds > fb_before and praise ~= nil
            and (praise:find("ui_praise_1%.mp3") or praise:find("ui_praise_2%.mp3")),
            "correct answer plays praise clip: " .. tostring(praise))

        audio_cmds = {}
        local off_screen = makeQuizScreen({ aq }, "audio off", { sound_enabled = false })
        for _, b in ipairs(collectWidgets(off_screen)) do
            check(b.title ~= "听一听", "no listen button when sound disabled")
        end
        check(last_audio_play() == nil, "no auto audio when sound disabled")

        audio_cmds = {}
        local cq2 = {
            id = "audio:3", kind = "choice", prompt = "「cat」的中文意思是？",
            options = { "猫", "狗", "鸟" }, answer = 1, explain = "cat = 猫", audio = "yingyu_cat",
        }
        local cscreen = makeQuizScreen({ cq2 }, "choice audio", { auto_audio = false })
        check(last_audio_play() == nil, "auto_audio=false: no autoplay")
        local clisten
        for _, b in ipairs(collectWidgets(cscreen)) do
            if b.title == "听一听" then clisten = b end
        end
        check(clisten ~= nil, "choice question shows 听一听 footer button")
        audio_cmds = {}
        tapNode(clisten)
        local cplay = last_audio_play()
        check(cplay ~= nil and cplay:find("yingyu_cat%.mp3") ~= nil, "choice listen plays its audio")
        audio_cmds = {}
        fake_now = fake_now + 1
        for _, b in ipairs(collectWidgets(cscreen)) do if b.title == "狗" then tapNode(b) end end
        check(cscreen._feedback ~= nil and cscreen._feedback.correct == false, "wrong choice answered")
        local oops = last_audio_play()
        check(oops ~= nil and oops:find("ui_oops_1%.mp3") ~= nil, "wrong answer plays encouragement clip")
        print("[PASS] UI-11. Audio entry: autoplay + 听一听 buttons + feedback voice + off switch")
    end

    -- 12. 3 岁启蒙: choice shows 2 options (with correct answer) / all mode keeps all
    do
        local q4 = { id = "age:1", kind = "choice", prompt = "1+1=?",
            options = { "2", "3", "4", "5" }, answer = 1, explain = "1+1=2" }
        local all_screen = makeQuizScreen({ q4 }, "all mode", { age_mode = "all" })
        local n_all = 0
        for _, b in ipairs(collectWidgets(all_screen)) do
            if type(b.title) == "string" then n_all = n_all + 1 end
        end
        check(n_all == 4, "all mode keeps 4 options, got " .. n_all)
        local a3 = makeQuizScreen({ q4 }, "age3 mode", { age_mode = "age3" })
        local a3btns = {}
        for _, b in ipairs(collectWidgets(a3)) do
            if type(b.title) == "string" then a3btns[#a3btns + 1] = b end
        end
        check(#a3btns == 2, "age3 shows 2 options, got " .. #a3btns)
        local correct_btn
        for _, b in ipairs(a3btns) do if b.title == "2" then correct_btn = b end end
        check(correct_btn ~= nil, "age3 options include the correct answer")
        fake_now = fake_now + 1
        tapNode(correct_btn)
        check(a3._feedback ~= nil and a3._feedback.correct == true, "age3 correct option judged correct")
        print("[PASS] UI-12. 3 岁启蒙 choice shows 2 options (correct answer included)")
    end

    -- 13. Exit confirmation + undo icon (chevron.left instead of menu)
    do
        local eq = { id = "exit:1", kind = "flashcard", prompt = "日", hint = "日出", explain = "日" }
        local es = makeQuizScreen({ eq }, "exit")
        local tb = findWidget(es, function(w)
            return type(w.close_callback) == "function" and w.left_icon ~= nil
        end)
        check(tb ~= nil, "title bar widget found")
        check(tb.left_icon == "chevron.left", "undo uses back-chevron icon, got " .. tostring(tb.left_icon))
        shown_widgets = {}
        tb.close_callback()
        local confirm = shown_widgets[#shown_widgets]
        check(confirm ~= nil and type(confirm.ok_callback) == "function", "exit asks for confirmation")
        check(es._closed ~= true, "screen not closed before confirming")
        confirm.ok_callback()
        check(es._closed == true, "confirming exit closes the screen")
        print("[PASS] UI-13. Exit confirmation + undo icon verified")
    end

    -- 14. Parent gate before settings
    do
        local Settings = require("mengmeng_settings")
        Settings._gate_problem = { a = 2, b = 3 }
        local msgs2 = {}
        local gate_p = {
            message = function(_, t) msgs2[#msgs2 + 1] = t end,
            prefs = {}, records = {}, modules = {},
        }
        local passed = 0
        shown_widgets = {}
        Settings.showParentGate(gate_p, function() passed = passed + 1 end)
        local gate = shown_widgets[#shown_widgets]
        check(gate ~= nil and type(gate.buttons) == "table", "gate dialog shown")
        check(tostring(gate.text):find("2 + 3", 1, true) ~= nil, "gate asks 2 + 3")
        local wrong_btn, right_btn
        for _, row in ipairs(gate.buttons) do
            local item = row[1]
            if item and item.text == "5" then right_btn = item
            elseif item and item.text ~= "取消" then wrong_btn = item end
        end
        check(wrong_btn ~= nil and right_btn ~= nil, "gate offers 3 numeric choices + cancel")
        wrong_btn.callback()
        check(passed == 0, "wrong answer does not pass the gate")
        check(#msgs2 == 1, "wrong answer shows a message")
        shown_widgets = {}
        Settings.showParentGate(gate_p, function() passed = passed + 1 end)
        gate = shown_widgets[#shown_widgets]
        for _, row in ipairs(gate.buttons) do
            local item = row[1]
            if item and item.text == "5" then item.callback() end
        end
        check(passed == 1, "correct answer passes the gate")
        Settings._gate_problem = nil
        print("[PASS] UI-14. Parent gate blocks wrong answers and passes correct ones")
    end

    -- 15. First-run parent onboarding
    do
        local Settings = require("mengmeng_settings")
        local saved2 = 0
        local ob_p = {
            prefs = { onboarded = false },
            savePrefs = function() saved2 = saved2 + 1 end,
        }
        shown_widgets = {}
        Settings.showOnboarding(ob_p)
        local ob = shown_widgets[#shown_widgets]
        check(ob ~= nil and ob.title == "给家长的话", "onboarding dialog shown")
        check(tostring(ob.text):find("3 岁启蒙", 1, true) ~= nil, "onboarding mentions 3-year mode")
        ob.buttons[1][1].callback()
        check(ob_p.prefs.onboarded == true and saved2 == 1, "onboarding marks onboarded and persists")
        print("[PASS] UI-15. First-run parent onboarding dialog verified")
    end

    -- 16. 3 岁启蒙: main.lua visibility filter + round cap
    do
        local Plugin = require("main")
        local mb = {}
        for _, mod in ipairs(all_modules) do mb[mod.id] = mod end
        local fake3 = {
            prefs = { shuffle_new = false, age_mode = "age3", round_cap = 20 },
            records = {},
            modules = all_modules,
        }
        setmetatable(fake3, { __index = Plugin })
        local ids = {}
        for _, m in ipairs(Plugin.visibleModules(fake3)) do ids[#ids + 1] = m.id end
        check(table.concat(ids, ",") == "qimeng,shizi,yingyu,game",
            "age3 modules = " .. table.concat(ids, ","))
        check(#Plugin.visibleUnits(fake3, mb.qimeng) == 12, "age3 shows 12 qimeng units")
        check(#Plugin.getAllQuestions(fake3, mb.qimeng) == 84, "age3 qimeng questions = 84")
        local uids = {}
        for _, u in ipairs(Plugin.visibleUnits(fake3, mb.shizi)) do uids[#uids + 1] = u.id end
        check(table.concat(uids, ",") == "nature,body,family,animals,numbers",
            "age3 shizi units = " .. table.concat(uids, ","))
        check(#Plugin.visibleUnits(fake3, mb.yuwen) == 0, "age3 hides yuwen units")
        check(#Plugin.visibleUnits(fake3, mb.yingyu) == 8, "age3 shows 8 yingyu units (incl. listen)")
        check(#Plugin.visibleUnits(fake3, mb.game) == 2, "age3 shows 2 game units")
        local sq = Plugin.getAllQuestions(fake3, mb.shizi)
        check(#sq == 96, "age3 shizi question count = 96, got " .. #sq)
        check(Plugin.roundCap(fake3) == 8, "age3 caps rounds at 8 even when pref is 20")
        check(#Plugin.getUnitQuestions(fake3, mb.shizi, "actions") == 0,
            "age3 hidden unit returns no questions")

        local fakeall = {
            prefs = { shuffle_new = false, age_mode = "all", round_cap = 20 },
            records = {},
            modules = all_modules,
        }
        setmetatable(fakeall, { __index = Plugin })
        check(#Plugin.visibleModules(fakeall) == #all_modules, "all mode shows every module")
        check(Plugin.roundCap(fakeall) == 20, "all mode honors round_cap")
        fakeall.prefs.round_cap = 0
        check(Plugin.roundCap(fakeall) == 0, "round_cap 0 = unlimited")
        print("[PASS] UI-16. 3 岁启蒙 age mode + round cap verified in main.lua")
    end

    -- 17. pic_choice renderer（3 岁图片题）：图片选项 + 点数卡题干 + 反馈
    do
        local q_pic = {
            id = "qimeng:animals:1", kind = "pic_choice",
            prompt = "小猫在哪里？点一点它", explain = "小猫",
            audio = "qimeng_animals_1",
            options = {
                { icon = "dog", label = "小狗" },
                { icon = "cat", label = "小猫" },
                { icon = "bird", label = "小鸟" },
            },
            answer = 2,
        }
        local ps = makeQuizScreen({ q_pic }, "pic", { auto_audio = false })
        local function picButtons(screen)
            local out = {}
            for _, b in ipairs(collectWidgets(screen)) do
                if type(b.label) == "string" and b.icon_factory ~= nil then out[#out + 1] = b end
            end
            return out
        end
        local pbtns = picButtons(ps)
        check(#pbtns == 3, "pic_choice renders 3 picture buttons, got " .. #pbtns)
        local labels = {}
        for _, b in ipairs(pbtns) do labels[#labels + 1] = b.label end
        check(table.concat(labels, ",") == "小狗,小猫,小鸟", "pic labels = " .. table.concat(labels, ","))
        local plisten
        for _, b in ipairs(collectWidgets(ps)) do
            if b.title == "听一听" then plisten = b end
        end
        check(plisten ~= nil, "pic_choice shows 听一听 footer button")
        check(pbtns[1].icon_factory(120) ~= nil, "pic option icon factory returns widget")
        fake_now = fake_now + 1
        tapNode(pbtns[1])
        check(ps._feedback ~= nil and ps._feedback.correct == false, "wrong picture judged wrong")
        check(ps._feedback.right_text == "小猫", "feedback right_text = 小猫")
        fake_now = fake_now + 1
        ps:undo()
        check(ps._feedback == nil, "undo returns to picture question")
        fake_now = fake_now + 1
        local pbtns2 = picButtons(ps)
        tapNode(pbtns2[2])
        check(ps._feedback ~= nil and ps._feedback.correct == true, "correct picture judged right")

        local q_count = {
            id = "qimeng:count:1", kind = "pic_choice",
            prompt = "数一数，有几个？", visual_icon = "n3", explain = "3 个",
            audio = "qimeng_count_1",
            options = {
                { icon = "n3", label = "3" },
                { icon = "n4", label = "4" },
                { icon = "n2", label = "2" },
            },
            answer = 1,
        }
        local cs = makeQuizScreen({ q_count }, "count", { auto_audio = false })
        local vimg = findWidget(cs, function(w)
            return type(w.file) == "string" and w.file:find("n3%.png") ~= nil
        end)
        check(vimg ~= nil, "count question renders visual dot card n3")
        local cbtns = picButtons(cs)
        check(#cbtns == 3, "count question renders 3 dot-card options")
        fake_now = fake_now + 1
        tapNode(cbtns[1])
        check(cs._feedback ~= nil and cs._feedback.correct == true, "count correct option judged right")
        print("[PASS] UI-17. pic_choice renderer: picture options + dot-card visual + feedback")
    end

    -- 18. 家长报告：今日 / 7 天 / 各学科 / 已掌握 / 易错
    do
        local Settings = require("mengmeng_settings")
        local now = os.time()
        local function dkey(off) return os.date("%Y-%m-%d", now - off * 86400) end
        local daily = {}
        daily[dkey(0)] = { id = dkey(0), stage = 4, seen = 3, know = 125, unknow = 0,
            streak = 0, lapsed = false, last_time = now, due_time = 0 }
        daily[dkey(1)] = { id = dkey(1), stage = 2, seen = 1, know = 60, unknow = 0,
            streak = 0, lapsed = false, last_time = now - 86400, due_time = 0 }
        daily[dkey(10)] = { id = dkey(10), stage = 50, seen = 50, know = 3000, unknow = 0,
            streak = 0, lapsed = false, last_time = now - 10 * 86400, due_time = 0 }
        local msgs3 = {}
        local rep_p = {
            message = function(_, t) msgs3[#msgs3 + 1] = t end,
            prefs = {}, daily = daily,
            modules = { { id = "shizi", name = "识字", units = {} } },
            records = { shizi = {
                ["a:1"] = { id = "a:1", stage = 5, seen = 3, know = 3, unknow = 0,
                    streak = 3, lapsed = false, last_time = now, due_time = now + 864000 },
                ["a:2"] = { id = "a:2", stage = 0, seen = 2, know = 1, unknow = 2,
                    streak = 0, lapsed = true, last_time = now, due_time = now },
            } },
            getAllQuestionsRaw = function(_, mod)
                return {
                    { id = "a:1", prompt = "日" },
                    { id = "a:2", prompt = "月" },
                    { id = "a:3", prompt = "山" },
                }
            end,
        }
        Settings.showReport(rep_p)
        local msg = msgs3[1] or ""
        check(msg:find("【今日】", 1, true) ~= nil, "report has today section")
        check(msg:find("答题 4 题", 1, true) ~= nil, "report today answered = 4")
        check(msg:find("答对 3 题（75%）", 1, true) ~= nil, "report today accuracy = 75%")
        check(msg:find("约 2 分钟", 1, true) ~= nil, "report today study minutes = 2")
        check(msg:find("【最近 7 天】", 1, true) ~= nil, "report has 7-day section")
        check(msg:find("答题 6 题", 1, true) ~= nil, "report 7-day answered = 6 (excludes day 10)")
        check(msg:find("学习 2 天", 1, true) ~= nil, "report 7-day active days = 2")
        check(msg:find("【各学科】", 1, true) ~= nil, "report has per-module section")
        check(msg:find("识字：已学 2/3", 1, true) ~= nil and msg:find("已掌握 1", 1, true) ~= nil,
            "report module line: " .. msg)
        check(msg:find("【已掌握】日", 1, true) ~= nil, "report mastered list has 日")
        check(msg:find("【易错】月(2次)", 1, true) ~= nil, "report weak list has 月(2次)")
        print("[PASS] UI-18. Parent report (today/week/modules/mastered/weak) verified")
    end

    -- 19. on_answer 提交回调 + 每日统计 hooks
    do
        local Plugin = require("main")
        local today = os.date("%Y-%m-%d")
        local fake_d = {
            prefs = { shuffle_new = false, age_mode = "all" },
            records = {}, modules = {}, daily = {},
        }
        setmetatable(fake_d, { __index = Plugin })
        Plugin.recordDailyAnswer(fake_d, true)
        Plugin.recordDailyAnswer(fake_d, false)
        check(fake_d.daily[today] ~= nil, "daily entry created for today")
        check(fake_d.daily[today].stage == 2 and fake_d.daily[today].seen == 1,
            "daily answer counters: stage=" .. tostring(fake_d.daily[today].stage)
            .. " seen=" .. tostring(fake_d.daily[today].seen))
        Plugin.recordDailyStudyTime(fake_d, 90)
        check(fake_d.daily[today].know == 90, "daily study seconds added")
        Plugin.recordDailyStudyTime(fake_d, 3600)
        check(fake_d.daily[today].know == 90 + 1800, "study time per session capped at 30 min")
        Plugin.recordDailyStudyTime(fake_d, 1)
        check(fake_d.daily[today].know == 90 + 1800, "tiny study time ignored")

        local answered = {}
        local q1 = { id = "t:oa1", kind = "choice", prompt = "1+1=?",
            options = { "2", "3" }, answer = 1, explain = "2" }
        local oscreen = makeQuizScreen({ q1 }, "on_answer", {}, {
            on_answer = function(c) answered[#answered + 1] = c end,
        })
        fake_now = fake_now + 1
        for _, b in ipairs(collectWidgets(oscreen)) do
            if b.title == "2" then tapNode(b) end
        end
        check(oscreen._feedback ~= nil and #answered == 0,
            "on_answer fires only after 继续下一题 commit")
        fake_now = fake_now + 1
        for _, b in ipairs(collectWidgets(oscreen)) do
            if type(b.title) == "string" and b.title:find("继续", 1, true) then tapNode(b) end
        end
        check(#answered == 1 and answered[1] == true, "on_answer receives correct=true on commit")
        print("[PASS] UI-19. on_answer hook + daily stats hooks verified")
    end

    -- 20. 用眼休息提醒：每 15 分钟一次，同一档位不重复，可关闭
    do
        local Plugin = require("main")
        local today = os.date("%Y-%m-%d")
        local fake_r = {
            prefs = { shuffle_new = false, age_mode = "all", rest_reminder = true },
            records = {}, modules = {}, daily = {},
        }
        setmetatable(fake_r, { __index = Plugin })
        shown_widgets = {}
        check(Plugin.checkRestReminder(fake_r, 60) == false, "under 15 min: no reminder")
        check(#shown_widgets == 0, "no dialog under 15 min")
        fake_r.daily[today] = { id = today, stage = 20, seen = 18, know = 240, unknow = 0,
            streak = 0, lapsed = false, last_time = os.time(), due_time = 0 }
        shown_widgets = {}
        -- 240s saved + 660s pending = 900s -> first 15-min reminder
        check(Plugin.checkRestReminder(fake_r, 660) == true, "15 min reached -> reminder")
        check(#shown_widgets == 1, "reminder dialog shown")
        local dlg = shown_widgets[1]
        check(dlg ~= nil and type(dlg.buttons) == "table", "reminder dialog has buttons")
        check(tostring(dlg.text):find("15 分钟", 1, true) ~= nil, "reminder text mentions 15 分钟")
        check(fake_r.daily[today].unknow == 15, "milestone recorded (15)")
        shown_widgets = {}
        check(Plugin.checkRestReminder(fake_r, 700) == false, "no repeat in the same 15-min block")
        check(#shown_widgets == 0, "no duplicate dialog")
        fake_r.prefs.rest_reminder = false
        check(Plugin.checkRestReminder(fake_r, 1200) == false, "reminder off -> silent")
        check(#shown_widgets == 0, "disabled reminder shows nothing")
        fake_r.prefs.rest_reminder = true
        shown_widgets = {}
        check(Plugin.checkRestReminder(fake_r, 1560) == true, "30 min reached -> second reminder")
        check(fake_r.daily[today].unknow == 30, "milestone recorded (30)")
        shown_widgets = {}
        local rested = 0
        Plugin.checkRestReminder(fake_r, 4000, function() rested = rested + 1 end)
        local dlg2 = shown_widgets[#shown_widgets]
        check(dlg2 ~= nil and tostring(dlg2.buttons[1][1].text):find("休息", 1, true) ~= nil,
            "in-session reminder offers a rest button")
        dlg2.buttons[1][1].callback()
        check(rested == 1, "rest button triggers on_rest callback")
        print("[PASS] UI-20. Daily rest reminder (every 15 min) verified")
    end

    -- 21. 看图乐园：比大小（scale 选项）与图片版找一找（图标格子）
    do
        local qc = {
            id = "qimeng:compare:1", kind = "pic_choice",
            prompt = "哪个苹果更大？点一点它", explain = "大",
            audio = "qimeng_compare_1",
            options = {
                { icon = "apple", scale = 1.0, label = "大" },
                { icon = "apple", scale = 0.45, label = "小" },
            },
            answer = 1,
        }
        local cs = makeQuizScreen({ qc }, "compare", { auto_audio = false })
        local function picButtons(screen)
            local out = {}
            for _, b in ipairs(collectWidgets(screen)) do
                if type(b.label) == "string" and b.icon_factory ~= nil then out[#out + 1] = b end
            end
            return out
        end
        local cbtns = picButtons(cs)
        check(#cbtns == 2, "compare question renders 2 picture buttons")
        local wbig = cbtns[1].icon_factory(100)
        local wsmall = cbtns[2].icon_factory(100)
        check(wbig ~= nil and wsmall ~= nil and wbig.width > wsmall.width,
            "scale option renders a smaller icon image")
        fake_now = fake_now + 1
        tapNode(cbtns[2])
        check(cs._feedback ~= nil and cs._feedback.correct == false, "compare wrong option judged wrong")
        fake_now = fake_now + 1
        cs:undo()
        fake_now = fake_now + 1
        local cbtns2 = picButtons(cs)
        tapNode(cbtns2[1])
        check(cs._feedback ~= nil and cs._feedback.correct == true, "compare correct option judged right")

        local qf = {
            id = "qimeng:find:1", kind = "game",
            prompt = "找出所有的小猫", hint = "一共有 3 只，把它们都找出来",
            audio = "qimeng_find_1",
            game = { kind = "spot", cells = {
                "cat", "dog", "cat", "bird", "fish", "cat", "rabbit", "duck", "pig" },
                targets = { "cat" }, max_wrong = 6, pic = true },
        }
        local fs = makeQuizScreen({ qf }, "pic find", { auto_audio = false })
        local _, cells = collectWidgets(fs)
        check(#cells == 9, "pic find renders 9 picture cells, got " .. #cells)
        local with_icon = 0
        for _, c in ipairs(cells) do
            if c.icon_key and c.icon_key ~= "" then with_icon = with_icon + 1 end
        end
        check(with_icon == 9, "pic find cells draw icons")
        local target_idxs = {}
        for i, c in ipairs(cells) do
            if c.icon_key == "cat" then target_idxs[#target_idxs + 1] = i end
        end
        check(#target_idxs == 3, "3 cat cells present")
        fake_now = fake_now + 1
        for _, idx in ipairs(target_idxs) do
            local _, cur = collectWidgets(fs)
            fake_now = fake_now + 1
            tapNode(cur[idx])
            fake_now = fake_now + 0.2
        end
        check(fs._game_state ~= nil
            and (fs._game_state.done == true or fs._game_state.show_all == true),
            "tapping all cat pics wins the game")
        print("[PASS] UI-21. Compare (scaled options) & picture spot game verified")
    end

    -- 22. 反馈页「再听一遍」：识字题 + 英语中译英题（读正确答案英文）
    do
        audio_cmds = {}
        local aq = {
            id = "audio:r1", kind = "flashcard", prompt = "虎", hint = "老虎",
            explain = "虎（老虎）", visual = { grid = true }, audio = "shizi_虎",
        }
        local as = makeQuizScreen({ aq }, "feedback listen", { auto_audio = false })
        fake_now = fake_now + 1
        for _, b in ipairs(collectWidgets(as)) do
            if type(b.title) == "string" and b.title:find("认识", 1, true) then tapNode(b); break end
        end
        check(as._feedback ~= nil, "flashcard answered")
        local lbtn
        for _, b in ipairs(collectWidgets(as)) do
            if b.title == "再听一遍" then lbtn = b end
        end
        check(lbtn ~= nil, "feedback shows 再听一遍 button")
        audio_cmds = {}
        tapNode(lbtn)
        local lp = last_audio_play()
        check(lp ~= nil and lp:find("shizi_虎%.mp3") ~= nil, "再听一遍 plays the question audio")

        -- 英语 :en 题（题干不读音）答完后读正确答案英文
        audio_cmds = {}
        local eq = {
            id = "yingyu:animals:cat:en", kind = "choice",
            prompt = "「猫」的英文是？", options = { "cat", "dog", "bird" }, answer = 1,
            explain = "猫 = cat", icon = "cat",
        }
        local es = makeQuizScreen({ eq }, "en feedback", { auto_audio = false })
        fake_now = fake_now + 1
        for _, b in ipairs(collectWidgets(es)) do
            if b.title == "cat" then tapNode(b) end
        end
        check(es._feedback ~= nil and es._feedback.correct == true, "english :en answered")
        local elbtn
        for _, b in ipairs(collectWidgets(es)) do
            if b.title == "再听一遍" then elbtn = b end
        end
        check(elbtn ~= nil, "english :en feedback shows 再听一遍")
        audio_cmds = {}
        tapNode(elbtn)
        local elp = last_audio_play()
        check(elp ~= nil and elp:find("yingyu_cat%.mp3") ~= nil,
            "english :en 再听一遍 plays the correct word audio")

        -- sound off: no 再听一遍 button
        local off = makeQuizScreen({ aq }, "off", { auto_audio = false, sound_enabled = false })
        fake_now = fake_now + 1
        for _, b in ipairs(collectWidgets(off)) do
            if type(b.title) == "string" and b.title:find("认识", 1, true) then tapNode(b); break end
        end
        for _, b in ipairs(collectWidgets(off)) do
            check(b.title ~= "再听一遍", "no 再听一遍 when sound disabled")
        end
        print("[PASS] UI-22. Feedback 再听一遍 button (shizi + english answer audio) verified")
    end

    -- 23. 每日时长上限：到达上限提示一次，不再开新的一轮
    do
        local Plugin = require("main")
        local today = os.date("%Y-%m-%d")
        local fake_l = {
            prefs = { shuffle_new = false, age_mode = "all", daily_limit = 20, rest_reminder = true },
            records = {}, modules = {},
            daily = { [today] = { id = today, stage = 30, seen = 27, know = 1100, unknow = 0,
                streak = 0, lapsed = false, last_time = os.time(), due_time = 0 } },
        }
        setmetatable(fake_l, { __index = Plugin })
        check(Plugin.dailyLimitReached(fake_l, 0) == false, "19 min: under the 20-min limit")
        check(Plugin.dailyLimitReached(fake_l, 100) == true, "19 min + 100s pending reaches 20 min")
        shown_widgets = {}
        local finished = 0
        check(Plugin.checkDailyLimit(fake_l, 100, function() finished = finished + 1 end) == true,
            "checkDailyLimit reports limit reached")
        check(#shown_widgets == 1, "daily-limit dialog shown once")
        local dlg = shown_widgets[1]
        check(tostring(dlg.text):find("20 分钟", 1, true) ~= nil, "dialog mentions 20 分钟")
        local btn = dlg.buttons[1][1]
        check(btn.text == "好的，今天到这里", "in-session limit dialog offers finish button")
        btn.callback()
        check(finished == 1, "finish button triggers on_finish")
        shown_widgets = {}
        check(Plugin.checkDailyLimit(fake_l, 100, function() end) == true, "still over limit")
        check(#shown_widgets == 0, "limit dialog not repeated on the same day")
        -- limit 0 = unlimited
        fake_l.prefs.daily_limit = 0
        check(Plugin.dailyLimitReached(fake_l, 99999) == false, "daily_limit=0 means unlimited")
        print("[PASS] UI-23. Daily study-time limit (20 min default, once per day) verified")
    end

    -- 24. 首页今日目标 + 连续学习天数
    do
        local Plugin = require("main")
        local now = os.time()
        local function dkey(off) return os.date("%Y-%m-%d", now - off * 86400) end
        local fake_h = {
            prefs = { shuffle_new = false, age_mode = "all", round_cap = 10 },
            records = {}, modules = {},
            daily = {
                [dkey(0)] = { id = dkey(0), stage = 3, seen = 3, know = 200, unknow = 0,
                    streak = 0, lapsed = false, last_time = now, due_time = 0 },
                [dkey(1)] = { id = dkey(1), stage = 2, seen = 2, know = 60, unknow = 0,
                    streak = 0, lapsed = false, last_time = now - 86400, due_time = 0 },
                [dkey(2)] = { id = dkey(2), stage = 0, seen = 0, know = 90, unknow = 0,
                    streak = 0, lapsed = false, last_time = now - 2 * 86400, due_time = 0 },
                [dkey(4)] = { id = dkey(4), stage = 5, seen = 5, know = 0, unknow = 0,
                    streak = 0, lapsed = false, last_time = now - 4 * 86400, due_time = 0 },
            },
        }
        setmetatable(fake_h, { __index = Plugin })
        local hs = Plugin.getHomeSummary(fake_h)
        check(hs.today_answered == 3 and hs.goal == 8 and hs.goal_done == false,
            "home summary: today 3 / goal 8")
        check(hs.streak == 3, "streak counts today + 2 active previous days, got " .. tostring(hs.streak))
        fake_h.daily[dkey(0)].stage = 8
        local hs2 = Plugin.getHomeSummary(fake_h)
        check(hs2.goal_done == true, "goal reached at 8 answers today")
        fake_h.prefs.round_cap = 6
        check(Plugin.getHomeSummary(fake_h).goal == 6, "goal follows small round cap")
        -- today inactive -> streak counts from yesterday
        fake_h.daily[dkey(0)] = nil
        local hs3 = Plugin.getHomeSummary(fake_h)
        check(hs3.streak == 2 and hs3.today_answered == 0, "no study today -> streak from yesterday")
        check(hs3.goal_done == false, "no study today -> goal not done")

        -- HomeScreen renders the goal text
        local hs_screen = HomeScreen:new{
            modules = { { id = "shizi", name = "识字", badge = "字", icon = "book", desc = "大字认读",
                order = 10, units = {}, getQuestions = function() return {} end } },
            prefs = {},
            get_summary = function()
                return { due_count = 0, total = 0, seen_count = 0, mastered_count = 0 }
            end,
            get_rewards = function() return nil end,
            get_daily = function()
                return { today_answered = 3, goal = 8, goal_done = false, streak = 2 }
            end,
            on_select_module = function() end,
            on_open_settings = function() end,
            on_close = function() end,
        }
        local _, _, htexts = collectWidgets(hs_screen)
        local joined = table.concat(htexts, " | ")
        check(joined:find("今日目标：3 / 8 题", 1, true) ~= nil, "home shows goal progress: " .. joined)
        check(joined:find("已连续学习 2 天", 1, true) ~= nil, "home shows streak days")
        print("[PASS] UI-24. Home daily goal + streak summary verified")
    end

    -- 25. 结算页视觉化：大星星 + 再玩一轮 / 只练错题 / 换个主题
    do
        local q1 = { id = "sum:1", kind = "choice", prompt = "1+1=?",
            options = { "2", "3" }, answer = 1, explain = "2" }
        local q2 = { id = "sum:2", kind = "choice", prompt = "2+2=?",
            options = { "4", "5" }, answer = 1, explain = "4" }
        local replay_n, close_n, retry_n = 0, 0, 0
        local function tapAdvance(screen)
            fake_now = fake_now + 1
            for _, b in ipairs(collectWidgets(screen)) do
                if type(b.title) == "string"
                    and (b.title:find("继续", 1, true) or b.title:find("看成绩", 1, true)) then
                    tapNode(b)
                    return true
                end
            end
            return false
        end
        local ss = makeQuizScreen({ q1, q2 }, "summary", {}, {
            on_replay = function() replay_n = replay_n + 1 end,
            on_close = function() close_n = close_n + 1 end,
            on_retry_missed = function() retry_n = retry_n + 1 end,
        })
        -- q1 wrong -> in-session retry; q2 correct; then answer retry q1 correctly -> summary
        fake_now = fake_now + 1
        for _, b in ipairs(collectWidgets(ss)) do
            if b.title == "3" then tapNode(b) end
        end
        check(tapAdvance(ss), "q1 feedback advanced")
        fake_now = fake_now + 1
        for _, b in ipairs(collectWidgets(ss)) do
            if b.title == "4" then tapNode(b) end
        end
        check(tapAdvance(ss), "q2 feedback advanced")
        fake_now = fake_now + 1
        for _, b in ipairs(collectWidgets(ss)) do
            if b.title == "2" then tapNode(b) end
        end
        check(tapAdvance(ss), "retry feedback advanced")
        check(ss._summary_dialog ~= nil, "summary overlay created after last question")
        local overlay = ss._summary_dialog
        local star_icon = findWidget(overlay, function(w)
            return type(w.file) == "string" and w.file:find("star%.png") ~= nil
        end)
        check(star_icon ~= nil, "summary overlay shows star icons")
        local _, _, stexts = collectWidgets(overlay)
        local stj = table.concat(stexts, " | ")
        check(stj:find("练习完成", 1, true) ~= nil, "summary shows completion title")
        local sbtns = {}
        for _, b in ipairs(collectWidgets(overlay)) do
            if type(b.title) == "string" then sbtns[b.title] = b end
        end
        check(sbtns["再玩一轮"] ~= nil, "summary has 再玩一轮 button")
        check(sbtns["只练错题（1题）"] ~= nil, "summary has 只练错题 button")
        check(sbtns["换个主题"] ~= nil, "summary has 换个主题 button")
        tapNode(sbtns["再玩一轮"])
        check(replay_n == 1 and ss._summary_dialog == nil, "再玩一轮 invokes on_replay and closes overlay")
        -- "换个主题" closes the quiz screen
        local ss2 = makeQuizScreen({ q1 }, "summary2", {}, {
            on_replay = function() end,
            on_close = function() close_n = close_n + 1 end,
        })
        fake_now = fake_now + 1
        for _, b in ipairs(collectWidgets(ss2)) do
            if b.title == "2" then tapNode(b) end
        end
        check(tapAdvance(ss2), "single-question feedback advanced")
        check(ss2._summary_dialog ~= nil, "single-question summary overlay created")
        for _, b in ipairs(collectWidgets(ss2._summary_dialog)) do
            if b.title == "换个主题" then tapNode(b) end
        end
        check(ss2._closed == true and close_n == 1, "换个主题 closes the quiz screen")
        print("[PASS] UI-25. Visual summary overlay (stars + replay / retry / back) verified")
    end

    -- 26. 图片翻牌配对 & 图片版找不同
    do
        local qm = {
            id = "qimeng:match_pic:1", kind = "game",
            prompt = "翻牌配对：找出一样的两张", hint = "记住位置",
            audio = "qimeng_match_pic_1",
            game = { kind = "match", pairs = {
                { "cat", "cat" }, { "dog", "dog" }, { "rabbit", "rabbit" } },
                max_wrong = 6, pic = true },
        }
        local ms = makeQuizScreen({ qm }, "pic match", { auto_audio = false })
        local _, cells = collectWidgets(ms)
        check(#cells == 6, "pic match renders 6 cards, got " .. #cells)
        local hidden_ok = true
        for _, c in ipairs(cells) do
            if c.icon_key == nil or c.state ~= "hidden" then hidden_ok = false end
        end
        check(hidden_ok, "pic match cards start hidden with icon_key set")
        -- find pairs by label and flip them
        for _, icon in ipairs({ "cat", "dog", "rabbit" }) do
            local _, cur = collectWidgets(ms)
            local idxs = {}
            for i, c in ipairs(cur) do
                if c.label == icon then idxs[#idxs + 1] = i end
            end
            check(#idxs == 2, "two " .. icon .. " cards present")
            fake_now = fake_now + 1
            tapNode(cur[idxs[1]])
            fake_now = fake_now + 1
            local _, cur2 = collectWidgets(ms)
            tapNode(cur2[idxs[2]])
            fake_now = fake_now + 1
        end
        check(ms._game_state ~= nil
            and (ms._game_state.done == true or ms._game_state.show_all == true
                or ms._game_state.total_pairs == 3 and ms._game_state.matched[1]),
            "flipping all matching picture pairs completes the game")

        local qd = {
            id = "qimeng:diff_pic:1", kind = "game",
            prompt = "找不同：哪个和别人不一样？", hint = "点出那个特别的小家伙",
            audio = "qimeng_diff_pic_1",
            game = { kind = "spot", cells = { "cat", "cat", "cat", "dog", "cat", "cat" },
                targets = { "dog" }, max_wrong = 6, pic = true },
        }
        local ds = makeQuizScreen({ qd }, "pic diff", { auto_audio = false })
        local _, dcells = collectWidgets(ds)
        check(#dcells == 6, "pic diff renders 6 picture cells")
        local icons_n = 0
        for _, c in ipairs(dcells) do
            if c.icon_key and c.icon_key ~= "" then icons_n = icons_n + 1 end
        end
        check(icons_n == 6, "pic diff cells draw icons")
        fake_now = fake_now + 1
        for _, c in ipairs(dcells) do
            if c.icon_key == "dog" then tapNode(c); break end
        end
        check(ds._game_state ~= nil
            and (ds._game_state.done == true or ds._game_state.show_all == true),
            "tapping the different picture completes pic diff")
        print("[PASS] UI-26. Picture memory match & picture spot-diff verified")
    end

    print(string.format("UI SMOKE ALL PASS — %d assertions", asserts))
end

run()
