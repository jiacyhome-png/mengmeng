-- 小小启蒙家 (mengmeng.koplugin) — modular preschool learning suite for KOReader.
-- Core is data-driven: modules/*.lua are auto-discovered by mengmeng_registry,
-- each with its own SRS progress file. Adding a new subject = adding one Lua file.

local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local FontList = require("fontlist")
local InfoMessage = require("ui/widget/infomessage")
local Menu = require("ui/widget/menu")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ffiUtil = require("ffi/util")
local util = require("util")

local Registry = require("mengmeng_registry")
local Rewards = require("mengmeng_rewards")
local SRS = require("mengmeng_srs")
local Storage = require("mengmeng_storage")
local HomeScreen = require("mengmeng_home")
local QuizScreen = require("mengmeng_quiz_screen")

local PREFS_KEY = "mengmeng_plugin_prefs"

local MengmengPlugin = WidgetContainer:extend{
    name = "mengmeng",
    is_doc_only = false,
}

local function loadPrefs()
    local saved = G_reader_settings:readSetting(PREFS_KEY) or {}
    return {
        shuffle_new = saved.shuffle_new == true,
        font_name = saved.font_name or nil,
    }
end

local function savePrefs(prefs)
    G_reader_settings:saveSetting(PREFS_KEY, {
        shuffle_new = prefs.shuffle_new == true,
        font_name = prefs.font_name,
    })
end

function MengmengPlugin:init()
    self.prefs = loadPrefs()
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
    self.unit_menu = nil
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

function MengmengPlugin:getAllQuestions(mod)
    return Registry.getAllQuestions(mod, { shuffle = self.prefs.shuffle_new })
end

function MengmengPlugin:getUnitQuestions(mod, unit_id)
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
    for _, mod in ipairs(self.modules) do
        if not self.records[mod.id] and not self:ensureLoaded(mod.id) then return end
    end
    local home
    home = HomeScreen:new{
        modules = self.modules,
        prefs = self.prefs,
        standalone_mode = self.standalone_mode,
        get_summary = function(mod) return self:getStats(mod) end,
        get_rewards = function() return self.rewards end,
        on_select_module = function(mod)
            self:showUnitMenu(mod)
        end,
        on_open_settings = function()
            self:showSettingsDialog(nil)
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
end

function MengmengPlugin:refreshHomeScreen()
    if self.home_screen then self.home_screen:refresh() end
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

function MengmengPlugin:buildUnitMenuItems(mod)
    local now = os.time()
    local recs = self.records[mod.id]
    local all = self:getAllQuestions(mod)
    local all_stats = SRS.computeStats(all, recs, now)
    local items = {
        {
            text = "今日强化复习（记忆曲线）",
            mandatory = all_stats.due_count > 0
                and string.format("待复习 %d 题", all_stats.due_count) or "今日已完成 ✓",
            bold = all_stats.due_count > 0,
            callback = function() self:startReviewAll(mod) end,
        },
        {
            text = "错字 / 错题强化本",
            mandatory = all_stats.weak_count > 0
                and string.format("重点 %d 题", all_stats.weak_count) or "暂无错题",
            callback = function() self:startMistakes(mod, nil, mod.name .. " · 错题强化本") end,
        },
    }
    for _, unit in ipairs(mod.units) do
        local u_qs = self:getUnitQuestions(mod, unit.id)
        local u_stats = SRS.computeStats(u_qs, recs, now)
        items[#items + 1] = {
            text = unit.title,
            mandatory = (mod.id == "game")
                and string.format("共 %d 局 · 随时可玩", #u_qs)
                or formatUnitMandatory(u_stats),
            callback = function() self:onUnitTap(mod, unit.id) end,
            hold_callback = function() self:showUnitActionsDialog(mod, unit.id) end,
        }
    end
    items[#items + 1] = {
        text = "全部单元综合练习",
        mandatory = formatUnitMandatory(all_stats),
        callback = function() self:startAllUnits(mod) end,
    }
    return items
end

function MengmengPlugin:modeSubtitle(mod)
    local s = self:getStats(mod)
    return string.format("已学 %d / %d 题 · 今日待复习 %d · 已掌握 %d",
        s.seen_count, s.total, s.due_count, s.mastered_count)
end

function MengmengPlugin:showUnitMenu(mod)
    if self.unit_menu then return end
    if not self.records[mod.id] and not self:ensureLoaded(mod.id) then return end
    local menu
    menu = Menu:new{
        title = mod.name,
        subtitle = self:modeSubtitle(mod),
        item_table = self:buildUnitMenuItems(mod),
        width = Device.screen:getWidth(),
        height = Device.screen:getHeight(),
        items_per_page = 6,
        items_font_size = 24,
        items_max_lines = 1,
        is_borderless = true,
        title_bar_left_icon = "appbar.menu",
        close_callback = function()
            if self.unit_menu == menu then
                self.unit_menu = nil
                self.active_module = nil
            end
            self:refreshHomeScreen()
        end,
    }
    menu.onMenuSelect = function(_, item)
        if item.select_enabled ~= false and item.callback then item.callback() end
        return true
    end
    menu.onMenuHold = function(_, item)
        if item.hold_callback then item.hold_callback() end
        return true
    end
    menu.onLeftButtonTap = function()
        self:showSettingsDialog(mod)
    end
    self.active_module = mod
    self.unit_menu = menu
    UIManager:show(menu)
end

function MengmengPlugin:refreshUnitMenu()
    if not self.unit_menu or not self.active_module then return end
    local mod = self.active_module
    self.unit_menu:switchItemTable(
        mod.name,
        self:buildUnitMenuItems(mod),
        -1,
        nil,
        self:modeSubtitle(mod)
    )
end

function MengmengPlugin:refreshVisibleScreens()
    self:refreshUnitMenu()
    self:refreshHomeScreen()
end

-- ============================================================
-- Level 3: Practice Session
-- ============================================================
function MengmengPlugin:launchSession(mod, title, questions, queue_mode, source_questions)
    local queue = SRS.buildQueue(questions, self.records[mod.id], {
        mode = queue_mode or "unit",
        now = os.time(),
        shuffle_new = self.prefs.shuffle_new,
    })
    if #queue == 0 then return false end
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
        on_close = function()
            if self.quiz_screen == screen then self.quiz_screen = nil end
            self:refreshVisibleScreens()
        end,
        on_retry_missed = function(missed)
            if missed and #missed > 0 then
                self:launchSession(mod, title .. "（错题巩固）", missed, "all_unit", missed)
            end
        end,
        on_open_frontlight = Device:hasFrontlight() and function()
            self:openFrontlightDialog()
        end or nil,
    }
    self.quiz_screen = screen
    UIManager:show(screen)
    return true
end

function MengmengPlugin:startReviewAll(mod)
    local all = self:getAllQuestions(mod)
    if not self:launchSession(mod, mod.name .. " · 今日强化复习", all, "review", all) then
        local s = SRS.computeStats(all, self.records[mod.id], os.time())
        self:message(s.seen_count == 0
            and "还没有学习记录哦，先选一个单元开始吧！"
            or "今日待复习已全部完成，可以继续学新单元！")
    end
end

function MengmengPlugin:startMistakes(mod, unit_id, title)
    local qs = unit_id and self:getUnitQuestions(mod, unit_id) or self:getAllQuestions(mod)
    if not self:launchSession(mod, title or (mod.name .. " · 错题强化本"), qs, "mistakes", qs) then
        self:message("目前没有需要重点强化的错题，真棒！")
    end
end

function MengmengPlugin:onUnitTap(mod, unit_id)
    local unit = Registry.getUnit(mod, unit_id)
    if not unit then return end
    local qs = self:getUnitQuestions(mod, unit_id)
    -- Games are for free replay: never lock a level behind "今日已完成".
    local queue_mode = (mod.id == "game") and "all_unit" or "unit"
    if not self:launchSession(mod, mod.name .. " · " .. unit.title, qs, queue_mode, qs) then
        self:showUnitDoneDialog(mod, unit_id)
    end
end

function MengmengPlugin:startAllUnits(mod)
    local all = self:getAllQuestions(mod)
    if not self:launchSession(mod, mod.name .. " · 全部综合", all, "unit", all) then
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
-- Settings & Stats
-- ============================================================
function MengmengPlugin:showStats(mod)
    local lines = {}
    if not mod then
        local total = 0
        for _, m in ipairs(self.modules) do
            local s = self:getStats(m)
            total = total + s.total
            lines[#lines + 1] = string.format("【%s】%d 题 · 已学 %d · 待复习 %d · 已掌握 %d",
                m.name, s.total, s.seen_count, s.due_count, s.mastered_count)
        end
        table.insert(lines, 1, string.format("小小启蒙家总览：%d 个模块 · 共 %d 题", #self.modules, total))
    else
        local s = self:getStats(mod)
        lines[#lines + 1] = string.format("【%s】共 %d 题 · 已学 %d · 待复习 %d · 错题 %d · 已掌握 %d",
            mod.name, s.total, s.seen_count, s.due_count, s.weak_count, s.mastered_count)
        for _, u in ipairs(mod.units) do
            local us = SRS.computeStats(self:getUnitQuestions(mod, u.id), self.records[mod.id], os.time())
            lines[#lines + 1] = string.format("  %s：已学 %d/%d · 待复习 %d · 已掌握 %d",
                u.title, us.seen_count, us.total, us.due_count, us.mastered_count)
        end
    end
    self:message(table.concat(lines, "\n"))
end

function MengmengPlugin:showFontPicker()
    local candidates = { { label = "默认字体（思源黑体 SC）", value = nil } }
    local seen = {}
    for _, path in ipairs(FontList:getFontList() or {}) do
        local _, fname = util.splitFilePathName(path)
        if fname and not seen[fname] then
            local l = fname:lower()
            if l:find("cjk") or l:find("kai") or l:find("song") or l:find("hei")
                or l:find("wenkai") or l:find("han") or l:find("sc") then
                seen[fname] = true
                candidates[#candidates + 1] = { label = fname, value = fname }
            end
        end
    end
    local dialog
    local buttons = {}
    for _, c in ipairs(candidates) do
        buttons[#buttons + 1] = {{
            text = (self.prefs.font_name == c.value and "✓  " or "") .. c.label,
            callback = function()
                UIManager:close(dialog)
                self.prefs.font_name = c.value
                savePrefs(self.prefs)
                self:refreshHomeScreen()
            end,
        }}
    end
    buttons[#buttons + 1] = {{ text = "关闭", callback = function() UIManager:close(dialog) end }}
    dialog = ButtonDialog:new{ title = "选择大字字体", buttons = buttons }
    UIManager:show(dialog)
end

function MengmengPlugin:openFrontlightDialog()
    if Device.hasFrontlight and Device:hasFrontlight() then
        Device:showLightDialog()
    else
        self:message("当前设备不支持背光调节。")
    end
end

function MengmengPlugin:showSettingsDialog(mod)
    local dialog
    local function close() UIManager:close(dialog) end
    local title = mod and (mod.name .. " · 设置与统计") or "小小启蒙家 · 通用设置"
    local buttons = {}
    if Device.hasFrontlight and Device:hasFrontlight() then
        buttons[#buttons + 1] = {{ text = "调节背光亮度", callback = function()
            close(); self:openFrontlightDialog()
        end }}
    end
    buttons[#buttons + 1] = {{ text = "查看学习统计", callback = function()
        close(); self:showStats(mod)
    end }}
    buttons[#buttons + 1] = {{ text = "新题顺序：" .. (self.prefs.shuffle_new and "随机" or "按单元顺序"),
        callback = function()
            close()
            self.prefs.shuffle_new = not self.prefs.shuffle_new
            savePrefs(self.prefs)
            self:showSettingsDialog(mod)
        end }}
    buttons[#buttons + 1] = {{ text = "切换显示字体", callback = function()
        close(); self:showFontPicker()
    end }}
    buttons[#buttons + 1] = {{ text = "使用与扩展说明", callback = function()
        close()
        self:message(
            "【小小启蒙家】\n"
            .. "首页点选主题 → 选单元或今日复习 → 大按钮作答。\n\n"
            .. "【艾宾浩斯记忆曲线】\n"
            .. "• 答对按 1/2/4/7/15/30/60 天逐步拉长间隔。\n"
            .. "• 答错会在本轮隔几题再次出现，并进入错题强化本。\n"
            .. "• 左上角 ↩ 可撤销上一题，长按单元可重置该单元进度。\n\n"
            .. "【扩展新学科】\n"
            .. "在 modules/ 下新增一个 .lua 文件并返回模块表即可，\n"
            .. "首页、菜单、记忆曲线与进度存储会自动接入。"
        )
    end }}
    if mod then
        buttons[#buttons + 1] = {{ text = "返回首页", callback = function()
            close()
            if self.unit_menu then self.unit_menu:onClose() end
        end }}
        buttons[#buttons + 1] = {{ text = "重置" .. mod.name .. "全部进度", callback = function()
            close()
            UIManager:show(ConfirmBox:new{
                text = "确定清空「" .. mod.name .. "」全部进度吗？此操作不可恢复。",
                ok_text = "全部重置", cancel_text = "取消",
                ok_callback = function()
                    self.records[mod.id] = {}
                    self:saveProgress(mod.id)
                    self:refreshVisibleScreens()
                end,
            })
        end }}
    end
    buttons[#buttons + 1] = {{ text = "关闭菜单", callback = close }}
    dialog = ButtonDialog:new{ title = title, buttons = buttons }
    UIManager:show(dialog)
end

return MengmengPlugin
