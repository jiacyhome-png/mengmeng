-- 小小启蒙家 (mengmeng.koplugin) — modular preschool learning suite for KOReader.
-- Core is data-driven: modules/*.lua are auto-discovered by mengmeng_registry,
-- each with its own SRS progress file. Adding a new subject = adding one Lua file.

local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ffiUtil = require("ffi/util")

local Registry = require("mengmeng_registry")
local Rewards = require("mengmeng_rewards")
local SRS = require("mengmeng_srs")
local Storage = require("mengmeng_storage")
local HomeScreen = require("mengmeng_home")
local QuizScreen = require("mengmeng_quiz_screen")
local UnitScreen = require("mengmeng_unit_screen")
local UI = require("mengmeng_ui")
local Paths = require("mengmeng_paths")
local Util = require("mengmeng_util")
local Settings = require("mengmeng_settings")

local PREFS_KEY = "mengmeng_plugin_prefs"

local MengmengPlugin = WidgetContainer:extend{
    name = "mengmeng",
    is_doc_only = false,
}

-- 「3 岁启蒙」模式白名单：只展示适龄的学科与单元（原始数据不变，可随时切回全部）
local AGE3_MODULE_ORDER = { "qimeng", "shizi", "yingyu", "game" }
local AGE3_UNITS = {
    qimeng = { animals = true, fruits = true, traffic = true, shapes = true, body = true,
        count = true, count_big = true, match_pic = true, diff_pic = true,
        shadows = true, compare = true, find = true },
    shizi = { nature = true, body = true, family = true, animals = true, numbers = true },
    yingyu = { animals = true, fruits = true, numbers = true, body = true, family = true,
        food = true, traffic = true, listen = true },
    game = { spot_num = true, spot_diff = true },
}

local function loadPrefs()
    local saved = G_reader_settings:readSetting(PREFS_KEY) or {}
    return {
        shuffle_new = saved.shuffle_new == true,
        font_name = saved.font_name or nil,
        sound_enabled = saved.sound_enabled ~= false,  -- 默认开
        auto_audio = saved.auto_audio ~= false,        -- 默认开
        age_mode = saved.age_mode == "age3" and "age3" or "all",
        round_cap = type(saved.round_cap) == "number" and saved.round_cap or 10,
        onboarded = saved.onboarded == true,
        rest_reminder = saved.rest_reminder ~= false, -- 用眼休息提醒（每 15 分钟），默认开
        daily_limit = (saved.daily_limit == nil) and 20 or (tonumber(saved.daily_limit) or 0),
        -- 每日学习时长上限（分钟；0 = 不限），默认 20 分钟
    }
end

local function savePrefs(prefs)
    G_reader_settings:saveSetting(PREFS_KEY, {
        shuffle_new = prefs.shuffle_new == true,
        font_name = prefs.font_name,
        sound_enabled = prefs.sound_enabled ~= false,
        auto_audio = prefs.auto_audio ~= false,
        age_mode = prefs.age_mode == "age3" and "age3" or "all",
        round_cap = tonumber(prefs.round_cap) or 10,
        onboarded = prefs.onboarded == true,
        rest_reminder = prefs.rest_reminder ~= false,
        daily_limit = tonumber(prefs.daily_limit) or 0,
    })
end

function MengmengPlugin:init()
    self.prefs = loadPrefs()
    Paths.setRoot(self.path)  -- 图标 images/ 与音频 audio/ 由 Paths 统一解析
    local settings_dir = DataStorage:getSettingsDir()
    self.modules, self.module_errors = Registry.load(self.path)
    self.stores = {}
    self.records = {}
    for _, mod in ipairs(self.modules) do
        self.stores[mod.id] = Storage.new(
            settings_dir .. "/mengmeng_" .. mod.id .. ".tsv",
            ffiUtil.fsyncOpenedFile,
            ffiUtil.fsyncDirectory
        )
    end
    self.reward_store = Storage.new(
        settings_dir .. "/mengmeng_rewards.tsv",
        ffiUtil.fsyncOpenedFile,
        ffiUtil.fsyncDirectory
    )
    -- 每日学习统计（按天一行：stage=答题数 seen=答对数 know=学习秒数）
    self.daily_store = Storage.new(
        settings_dir .. "/mengmeng_daily.tsv",
        ffiUtil.fsyncOpenedFile,
        ffiUtil.fsyncDirectory
    )
    local saved_daily = self.daily_store:load("daily")
    self.daily = saved_daily or {}
    local saved_rewards, rec_ok = self.reward_store:load("rewards")
    if saved_rewards and saved_rewards.global then
        local v = saved_rewards.global
        self.rewards = {
            stars = v.stage or 0,
            combo = v.seen or 0,
            best_combo = v.know or 0,
            total_right = v.unknow or 0,
            total_wrong = v.streak or 0,
        }
    else
        self.rewards = Rewards.newState()
    end
    if not rec_ok then
        -- rewards file is optional; ignore first-run absence
    end
    self.home_screen = nil
    self.unit_screen = nil
    self.active_module = nil
    self.quiz_screen = nil
    self.standalone_mode = false
    self.standalone_flag_path = settings_dir .. "/mengmeng_standalone.flag"
    self.ui.menu:registerToMainMenu(self)
    self:onDispatcherRegisterActions()

    if self:consumeStandaloneFlag() then
        self.standalone_mode = true
        UIManager:nextTick(function() self:showHome() end)
    end
    if self.module_errors and #self.module_errors > 0 then
        UIManager:nextTick(function()
            self:message("以下启蒙模块加载失败：\n" .. table.concat(self.module_errors, "\n"))
        end)
    end
end

function MengmengPlugin:consumeStandaloneFlag()
    local f = io.open(self.standalone_flag_path, "rb")
    if not f then return false end
    f:close()
    os.remove(self.standalone_flag_path)
    return true
end

function MengmengPlugin:onDispatcherRegisterActions()
    Dispatcher:registerAction("mengmeng_open", {
        category = "none",
        event = "MengmengOpen",
        title = "打开小小启蒙家",
        general = true,
    })
end

function MengmengPlugin:addToMainMenu(menu_items)
    menu_items.mengmeng_practice = {
        text = "小小启蒙家",
        callback = function() self:showHome() end,
    }
end

function MengmengPlugin:onMengmengOpen()
    self:showHome()
    return true
end

function MengmengPlugin:message(text)
    UIManager:show(InfoMessage:new{ text = text })
end

function MengmengPlugin:ensureLoaded(mod_id)
    local recs, recovered = self.stores[mod_id]:load(mod_id)
    if not recs then
        self:message(recovered)
        return false
    end
    self.records[mod_id] = recs
    if recovered then
        self:message("已从备份恢复「" .. mod_id .. "」学习进度。")
    end
    return true
end

function MengmengPlugin:saveProgress(mod_id)
    local recs = self.records[mod_id]
    if not recs then return false end
    local ok, err = self.stores[mod_id]:save(recs, mod_id)
    if not ok then
        self:message("保存进度失败：\n" .. tostring(err or "请检查剩余空间"))
        return false
    end
    return true
end

function MengmengPlugin:savePrefs()
    savePrefs(self.prefs)
end

function MengmengPlugin:saveRewards()
    local r = self.rewards or Rewards.newState()
    local recs = {
        global = {
            id = "global",
            stage = r.stars or 0,
            seen = r.combo or 0,
            know = r.best_combo or 0,
            unknow = r.total_right or 0,
            streak = r.total_wrong or 0,
            lapsed = false,
            last_time = os.time(),
            due_time = 0,
        },
    }
    self.reward_store:save(recs, "rewards")
end

-- ---- 适龄模式（3 岁启蒙）辅助 ----
function MengmengPlugin:isAge3()
    return self.prefs ~= nil and self.prefs.age_mode == "age3"
end

-- 当前模式下可见的学科列表：age3 走白名单，否则全部
function MengmengPlugin:visibleModules()
    if not self:isAge3() then return self.modules end
    local by_id = {}
    for _, m in ipairs(self.modules) do by_id[m.id] = m end
    local out = {}
    for _, id in ipairs(AGE3_MODULE_ORDER) do
        if by_id[id] then out[#out + 1] = by_id[id] end
    end
    return out
end

-- 当前模式下可见的单元列表（age3 白名单之外返回空表）
function MengmengPlugin:visibleUnits(mod)
    local units = (mod and mod.units) or {}
    if not self:isAge3() then return units end
    local wl = AGE3_UNITS[mod.id]
    if not wl then return {} end
    local out = {}
    for _, u in ipairs(units) do
        if wl[u.id] then out[#out + 1] = u end
    end
    return out
end

-- 一轮最多几题（0 = 不限）；3 岁模式最多 8 题
function MengmengPlugin:roundCap()
    local cap = tonumber(self.prefs and self.prefs.round_cap) or 10
    if cap < 0 then cap = 0 end
    if self:isAge3() and (cap == 0 or cap > 8) then cap = 8 end
    return cap
end

-- ---- 每日学习统计（家长报告用） ----
local function todayKey(now)
    return os.date("%Y-%m-%d", now or os.time())
end

local function dailyEntry(self, now)
    local key = todayKey(now)
    local e = self.daily[key]
    if not e then
        e = { id = key, stage = 0, seen = 0, know = 0, unknow = 0,
              streak = 0, lapsed = false, last_time = 0, due_time = 0 }
        self.daily[key] = e
    end
    e.last_time = now or os.time()
    return e
end

function MengmengPlugin:saveDaily()
    if self.daily_store then self.daily_store:save(self.daily, "daily") end
end

-- 记一次已提交的答题（stage=答题数，seen=答对数）
function MengmengPlugin:recordDailyAnswer(correct)
    self.daily = self.daily or {}
    local e = dailyEntry(self)
    e.stage = (e.stage or 0) + 1
    if correct then e.seen = (e.seen or 0) + 1 end
    self:saveDaily()
end

-- 提交后撤销时回退该题的每日统计，避免与星星一起被刷高
function MengmengPlugin:undoDailyAnswer(correct)
    self.daily = self.daily or {}
    local e = dailyEntry(self)
    e.stage = math.max(0, (e.stage or 0) - 1)
    if correct then e.seen = math.max(0, (e.seen or 0) - 1) end
    self:saveDaily()
end

-- 累加学习时长（秒）；单次最多计 30 分钟，避免挂机虚高
function MengmengPlugin:recordDailyStudyTime(secs)
    secs = tonumber(secs) or 0
    if secs < 2 then return end
    if secs > 1800 then secs = 1800 end
    self.daily = self.daily or {}
    local e = dailyEntry(self)
    e.know = (e.know or 0) + math.floor(secs)
    self:saveDaily()
end

-- 用眼休息提醒：今日累计学习每满 15 分钟提醒一次（跨越多个 15 分钟档位都能触发）
local REST_STEP_SECONDS = 15 * 60

function MengmengPlugin:showRestReminder(minutes, on_rest)
    local dialog
    local function dismiss()
        if dialog then UIManager:close(dialog) end
    end
    local buttons = {}
    if on_rest then
        buttons[#buttons + 1] = { { text = "好，休息一下", callback = function()
            dismiss()
            on_rest()
        end } }
        buttons[#buttons + 1] = { { text = "再玩一会儿", callback = dismiss } }
    else
        buttons[#buttons + 1] = { { text = "知道啦", callback = dismiss } }
    end
    dialog = ButtonDialog:new{
        title = string.format("休息一下眼睛\n今天已经学了 %d 分钟啦！\n看看远处、伸伸懒腰，休息一会儿再玩吧～", minutes),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

-- pending_secs：当前这一轮尚未写进 daily.know 的时长（秒）
-- 返回 true 表示本次触发了提醒；同一 15 分钟档位只提醒一次（记录在 daily.unknow）
function MengmengPlugin:checkRestReminder(pending_secs, on_rest)
    if self.prefs and self.prefs.rest_reminder == false then return false end
    pending_secs = tonumber(pending_secs) or 0
    if pending_secs < 0 then pending_secs = 0 end
    self.daily = self.daily or {}
    local e = dailyEntry(self)
    local total = (tonumber(e.know) or 0) + pending_secs
    local reached = math.floor(total / REST_STEP_SECONDS) * 15
    local last = tonumber(e.unknow) or 0
    if reached <= 0 or reached <= last then return false end
    e.unknow = reached
    self:saveDaily()
    self:showRestReminder(reached, on_rest)
    return true
end

-- ---------------- 每日学习时长上限 & 首页今日目标 ----------------
function MengmengPlugin:todayStudySeconds(pending_secs)
    local e = (self.daily and self.daily[todayKey()]) or {}
    return (tonumber(e.know) or 0) + math.max(0, tonumber(pending_secs) or 0)
end

-- 是否达到每日时长上限（prefs.daily_limit 分钟；0 或未设置 = 不限）
function MengmengPlugin:dailyLimitReached(pending_secs)
    local lim = tonumber(self.prefs and self.prefs.daily_limit) or 0
    if lim <= 0 then return false end
    return self:todayStudySeconds(pending_secs) >= lim * 60
end

function MengmengPlugin:showDailyLimitDialog(on_ok)
    local lim = tonumber(self.prefs and self.prefs.daily_limit) or 20
    local dialog
    dialog = ButtonDialog:new{
        title = string.format("今天学得真棒！\n今天已经学满 %d 分钟啦！\n小眼睛和脑袋都要休息，明天再来玩吧～", lim),
        buttons = { { { text = on_ok and "好的，今天到这里" or "知道啦", callback = function()
            if dialog then UIManager:close(dialog) end
            if on_ok then on_ok() end
        end } } },
    }
    UIManager:show(dialog)
end

-- 达到每日上限：弹出提示（每天只弹一次）；返回 true 表示已达上限
function MengmengPlugin:checkDailyLimit(pending_secs, on_finish)
    if not self:dailyLimitReached(pending_secs) then return false end
    local tk = todayKey()
    if self._limit_notified_day ~= tk then
        self._limit_notified_day = tk
        self:showDailyLimitDialog(on_finish)
    end
    return true
end

-- 首页「今日目标 / 连续学习天数」
function MengmengPlugin:getHomeSummary()
    local now = os.time()
    local today = self.daily and self.daily[todayKey(now)]
    local answered = today and tonumber(today.stage) or 0
    local cap = self:roundCap()
    local goal = 8
    if cap > 0 and cap < 8 then goal = cap end
    -- 连续学习天数：今天学过从今天算，今天没学从昨天算
    local streak = 0
    local today_active = answered > 0 or (today and (tonumber(today.know) or 0) > 0)
    local start_off = today_active and 0 or 1
    for i = start_off, start_off + 366 do
        local key = todayKey(now - i * 86400)
        local e = self.daily and self.daily[key]
        if e and ((tonumber(e.stage) or 0) > 0 or (tonumber(e.know) or 0) > 0) then
            streak = streak + 1
        else
            break
        end
    end
    return {
        today_answered = answered,
        goal = goal,
        goal_done = answered >= goal,
        streak = streak,
        today_minutes = math.floor(((today and tonumber(today.know) or 0) / 60) + 0.5),
    }
end

-- 学科全部题目（不受年龄模式过滤；家长报告用）
function MengmengPlugin:getAllQuestionsRaw(mod)
    return Registry.getAllQuestions(mod, { shuffle = false })
end

function MengmengPlugin:getAllQuestions(mod)
    if not self:isAge3() then
        return Registry.getAllQuestions(mod, { shuffle = self.prefs.shuffle_new })
    end
    local out = {}
    for _, u in ipairs(self:visibleUnits(mod)) do
        local qs = Registry.getUnitQuestions(mod, u.id, { shuffle = self.prefs.shuffle_new })
        for _, q in ipairs(qs) do out[#out + 1] = q end
    end
    return out
end

function MengmengPlugin:getUnitQuestions(mod, unit_id)
    if self:isAge3() then
        local visible = false
        for _, u in ipairs(self:visibleUnits(mod)) do
            if u.id == unit_id then visible = true; break end
        end
        if not visible then return {} end
    end
    return Registry.getUnitQuestions(mod, unit_id, { shuffle = self.prefs.shuffle_new })
end

function MengmengPlugin:getStats(mod)
    return SRS.computeStats(self:getAllQuestions(mod), self.records[mod.id] or {}, os.time())
end

-- ============================================================
-- Level 1: Dynamic Home Grid
-- ============================================================
function MengmengPlugin:showHome()
    if self.home_screen then return end
    for _, mod in ipairs(self:visibleModules()) do
        if not self.records[mod.id] and not self:ensureLoaded(mod.id) then return end
    end
    local home
    home = HomeScreen:new{
        modules = self:visibleModules(),
        prefs = self.prefs,
        standalone_mode = self.standalone_mode,
        get_summary = function(mod) return self:getStats(mod) end,
        get_rewards = function() return self.rewards end,
        get_daily = function() return self:getHomeSummary() end,
        on_select_module = function(mod)
            self:showUnitMenu(mod)
        end,
        on_open_settings = function()
            self:openSettingsGuarded(nil)
        end,
        on_close = function()
            if self.home_screen == home then self.home_screen = nil end
            if self.standalone_mode then
                self.standalone_mode = false
                UIManager:nextTick(function() UIManager:broadcastEvent(Event:new("Exit")) end)
            end
        end,
    }
    self.home_screen = home
    UIManager:show(home)
    -- 首次使用：给家长的一页说明（只弹一次）
    if not self.prefs.onboarded then
        Settings.showOnboarding(self)
    end
end

function MengmengPlugin:refreshHomeScreen()
    if self.home_screen then
        -- 切换年龄模式后首页可见模块会变，刷新前先同步列表
        self.home_screen.modules = self:visibleModules()
        self.home_screen:refresh()
    end
end

-- ============================================================
-- Level 2: Unit & Review Menu
-- ============================================================
local function formatUnitMandatory(s)
    if s.due_count > 0 and s.new_count > 0 then
        return string.format("待复习 %d · 未学 %d / %d", s.due_count, s.new_count, s.total)
    elseif s.due_count > 0 then
        return string.format("待复习 %d / %d", s.due_count, s.total)
    elseif s.new_count > 0 then
        return string.format("未学 %d / %d题", s.new_count, s.total)
    else
        return "今日已完成 ✓"
    end
end

-- 顶部快捷条宽度有限，综合练习统计用短文案避免挤到图标与标题
local function formatStripStats(s)
    if s.due_count > 0 and s.new_count > 0 then
        return string.format("复习 %d · 新 %d", s.due_count, s.new_count)
    elseif s.due_count > 0 then
        return string.format("复习 %d / %d", s.due_count, s.total)
    elseif s.new_count > 0 then
        return string.format("新 %d / %d 题", s.new_count, s.total)
    else
        return "今日已完成 ✓"
    end
end

-- 二级目录数据：顶部快捷条（复习/错题/综合）+ 单元大卡片列表（带图标）。
function MengmengPlugin:buildUnitEntries(mod)
    local now = os.time()
    local recs = self.records[mod.id]
    local all = self:getAllQuestions(mod)
    local all_stats = SRS.computeStats(all, recs, now)
    local specials = {
        {
            title = "今日复习",
            icon_key = "clock",
            stats = all_stats.due_count > 0
                and string.format("待复习 %d 题", all_stats.due_count) or "今日已完成 ✓",
            bold = all_stats.due_count > 0,
            callback = function() self:startReviewAll(mod) end,
        },
        {
            title = "错题本",
            icon_key = "cross",
            stats = all_stats.weak_count > 0
                and string.format("重点 %d 题", all_stats.weak_count) or "暂无错题",
            callback = function() self:startMistakes(mod, nil, mod.name .. " · 错题强化本") end,
        },
        {
            title = "综合练习",
            icon_key = "book",
            stats = formatStripStats(all_stats),
            callback = function() self:startAllUnits(mod) end,
        },
    }
    local units = {}
    for _, unit in ipairs(self:visibleUnits(mod)) do
        local u_qs = self:getUnitQuestions(mod, unit.id)
        local u_stats = SRS.computeStats(u_qs, recs, now)
        units[#units + 1] = {
            title = unit.title,
            icon_key = unit.icon,
            badge = unit.badge,
            stats = (mod.id == "game")
                and string.format("共 %d 局 · 随时可玩", #u_qs)
                or formatUnitMandatory(u_stats),
            callback = function() self:onUnitTap(mod, unit.id) end,
            hold_callback = function() self:showUnitActionsDialog(mod, unit.id) end,
        }
    end
    return {
        title = mod.name,
        subtitle = self:modeSubtitle(mod),
        specials = specials,
        units = units,
    }
end

function MengmengPlugin:modeSubtitle(mod)
    local s = self:getStats(mod)
    return string.format("已学 %d / %d 题 · 今日待复习 %d · 已掌握 %d",
        s.seen_count, s.total, s.due_count, s.mastered_count)
end

function MengmengPlugin:showUnitMenu(mod)
    if self.unit_screen then return end
    if not self.records[mod.id] and not self:ensureLoaded(mod.id) then return end
    local screen
    screen = UnitScreen:new{
        entries = self:buildUnitEntries(mod),
        font_name = UI.getCjkFont(self.prefs and self.prefs.font_name),
        on_open_settings = function() self:openSettingsGuarded(mod) end,
        on_close = function()
            if self.unit_screen == screen then
                self.unit_screen = nil
                self.active_module = nil
            end
            self:refreshHomeScreen()
        end,
    }
    self.active_module = mod
    self.unit_screen = screen
    UIManager:show(screen)
end

function MengmengPlugin:refreshUnitScreen()
    if not self.unit_screen or not self.active_module then return end
    self.unit_screen.font_name = UI.getCjkFont(self.prefs and self.prefs.font_name)
    self.unit_screen:refresh(self:buildUnitEntries(self.active_module))
end

function MengmengPlugin:refreshVisibleScreens()
    self:refreshUnitScreen()
    self:refreshHomeScreen()
end

-- ============================================================
-- Level 3: Practice Session
-- ============================================================
function MengmengPlugin:launchSession(mod, title, questions, queue_mode, source_questions)
    self._limit_blocked = false
    -- 每日时长上限：到点后不再开新的一轮
    if self:dailyLimitReached(0) then
        self._limit_blocked = true
        self:showDailyLimitDialog(nil)
        return false
    end
    local queue = SRS.buildQueue(questions, self.records[mod.id], {
        mode = queue_mode or "unit",
        now = os.time(),
        shuffle_new = self.prefs.shuffle_new,
    })
    if #queue == 0 then return false end
    -- 每轮题量上限（3 岁模式最多 8 题；round_cap=0 表示不限）
    local cap = self:roundCap()
    if cap > 0 and #queue > cap then
        local trimmed = {}
        for i = 1, cap do trimmed[i] = queue[i] end
        queue = trimmed
    end
    local session = SRS.Session.new{
        title = title,
        records = self.records[mod.id],
        queue = queue,
    }
    local screen
    screen = QuizScreen:new{
        session = session,
        prefs = self.prefs,
        rewards_state = self.rewards,
        on_rewards_change = function() self:saveRewards() end,
        on_save = function() self:saveProgress(mod.id) end,
        on_answer = function(correct)
            self:recordDailyAnswer(correct)
            -- 每日时长上限 / 用眼提醒：本轮未落盘的时长也算进今日累计
            local pending = Util.nowSec() - (self._quiz_started or Util.nowSec())
            if self:checkDailyLimit(pending, function()
                if self.quiz_screen then self.quiz_screen:onClose() end
            end) then
                return
            end
            self:checkRestReminder(pending, function()
                if self.quiz_screen then self.quiz_screen:onClose() end
            end)
        end,
        on_answer_undo = function(correct) self:undoDailyAnswer(correct) end,
        on_close = function()
            if self.quiz_screen == screen then self.quiz_screen = nil end
            if self._quiz_started then
                self:recordDailyStudyTime(Util.nowSec() - self._quiz_started)
                self._quiz_started = nil
            end
            self:checkRestReminder(0)
            self:refreshVisibleScreens()
        end,
        on_retry_missed = function(missed)
            if missed and #missed > 0 then
                self:launchSession(mod, title .. "（错题巩固）", missed, "all_unit", missed)
            end
        end,
        on_replay = function()
            -- 结算页「再玩一轮」：先关掉旧答题屏（会记录本轮时长），再开新会话
            local old = self.quiz_screen
            if old then old:onClose() end
            self:launchSession(mod, title, source_questions or questions, queue_mode, source_questions)
        end,
        on_open_frontlight = Device:hasFrontlight() and function()
            self:openFrontlightDialog()
        end or nil,
    }
    self.quiz_screen = screen
    self._quiz_started = Util.nowSec()
    UIManager:show(screen)
    return true
end

function MengmengPlugin:startReviewAll(mod)
    local all = self:getAllQuestions(mod)
    if not self:launchSession(mod, mod.name .. " · 今日强化复习", all, "review", all) then
        if not self._limit_blocked then
            local s = SRS.computeStats(all, self.records[mod.id], os.time())
            self:message(s.seen_count == 0
                and "还没有学习记录哦，先选一个单元开始吧！"
                or "今日待复习已全部完成，可以继续学新单元！")
        end
    end
end

function MengmengPlugin:startMistakes(mod, unit_id, title)
    local qs = unit_id and self:getUnitQuestions(mod, unit_id) or self:getAllQuestions(mod)
    if not self:launchSession(mod, title or (mod.name .. " · 错题强化本"), qs, "mistakes", qs) then
        if not self._limit_blocked then
            self:message("目前没有需要重点强化的错题，真棒！")
        end
    end
end

function MengmengPlugin:onUnitTap(mod, unit_id)
    local unit = Registry.getUnit(mod, unit_id)
    if not unit then return end
    local qs = self:getUnitQuestions(mod, unit_id)
    -- Games are for free replay: never lock a level behind "今日已完成".
    local queue_mode = (mod.id == "game") and "all_unit" or "unit"
    if not self:launchSession(mod, mod.name .. " · " .. unit.title, qs, queue_mode, qs) then
        if not self._limit_blocked then
            self:showUnitDoneDialog(mod, unit_id)
        end
    end
end

function MengmengPlugin:startAllUnits(mod)
    local all = self:getAllQuestions(mod)
    if not self:launchSession(mod, mod.name .. " · 全部综合", all, "unit", all) then
        if not self._limit_blocked then
            local dialog
            local function close() UIManager:close(dialog) end
            dialog = ButtonDialog:new{
                title = mod.name .. " 今日任务已完成！",
                buttons = {
                    {{ text = "提前重练全部题", callback = function()
                        close()
                        self:launchSession(mod, mod.name .. " · 全部巩固", all, "all_unit", all)
                    end }},
                    {{ text = "返回", callback = close }},
                },
            }
            UIManager:show(dialog)
        end
    end
end

function MengmengPlugin:showUnitDoneDialog(mod, unit_id)
    local unit = Registry.getUnit(mod, unit_id)
    if not unit then return end
    local qs = self:getUnitQuestions(mod, unit_id)
    local s = SRS.computeStats(qs, self.records[mod.id], os.time())
    local dialog
    local function close() UIManager:close(dialog) end
    local buttons = {
        {{ text = string.format("提前重练本单元（%d题）", s.total), callback = function()
            close()
            self:launchSession(mod, mod.name .. " · " .. unit.title .. "（巩固）", qs, "all_unit", qs)
        end }},
    }
    if s.weak_count > 0 then
        buttons[#buttons + 1] = {{ text = string.format("只练本单元错题（%d题）", s.weak_count), callback = function()
            close()
            self:startMistakes(mod, unit_id, mod.name .. " · " .. unit.title .. "错题")
        end }}
    end
    buttons[#buttons + 1] = {{ text = "返回", callback = close }}
    dialog = ButtonDialog:new{ title = mod.name .. " · " .. unit.title .. "（今日已完成）", buttons = buttons }
    UIManager:show(dialog)
end

function MengmengPlugin:showUnitActionsDialog(mod, unit_id)
    local unit = Registry.getUnit(mod, unit_id)
    if not unit then return end
    local qs = self:getUnitQuestions(mod, unit_id)
    local s = SRS.computeStats(qs, self.records[mod.id], os.time())
    local dialog
    local function close() UIManager:close(dialog) end
    dialog = ButtonDialog:new{
        title = string.format("%s · %s（共 %d 题）", mod.name, unit.title, s.total),
        buttons = {
            {{ text = "智能练习（先复习后新题）", callback = function()
                close(); self:onUnitTap(mod, unit_id)
            end }},
            {{ text = "重练本单元全部题", callback = function()
                close(); self:launchSession(mod, mod.name .. " · " .. unit.title .. "（全练）", qs, "all_unit", qs)
            end }},
            {{ text = "重置本单元进度", callback = function()
                close()
                UIManager:show(ConfirmBox:new{
                    text = string.format("确定重置「%s · %s」进度吗？其他单元不受影响。", mod.name, unit.title),
                    ok_text = "重置", cancel_text = "取消",
                    ok_callback = function()
                        for _, q in ipairs(qs) do self.records[mod.id][q.id] = nil end
                        self:saveProgress(mod.id)
                        self:refreshVisibleScreens()
                    end,
                })
            end }},
            {{ text = "取消", callback = close }},
        },
    }
    UIManager:show(dialog)
end

-- ============================================================
-- Settings & Stats（实现见 mengmeng_settings.lua，这里保留薄封装）
-- ============================================================
function MengmengPlugin:showStats(mod)
    return Settings.showStats(self, mod)
end

function MengmengPlugin:showFontPicker()
    return Settings.showFontPicker(self)
end

function MengmengPlugin:openFrontlightDialog()
    return Settings.openFrontlightDialog(self)
end

function MengmengPlugin:showSettingsDialog(mod)
    return Settings.showSettingsDialog(self, mod)
end

-- 设置入口加家长验证（防宝宝误入）
function MengmengPlugin:openSettingsGuarded(mod)
    return Settings.showParentGate(self, function()
        self:showSettingsDialog(mod)
    end)
end

return MengmengPlugin
