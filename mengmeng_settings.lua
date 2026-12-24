-- 小小启蒙家 — 设置 / 统计 / 字体 / 背光对话框（从 main.lua 抽出的 UI 层）。
-- 通过传入的 plugin 对象访问：plugin.prefs / plugin.records / plugin.modules；
-- 调用 plugin:getStats / getUnitQuestions / savePrefs / saveProgress /
--            refreshVisibleScreens / message / unit_screen。
-- main.lua 里保留同名薄封装方法，调用方（首页、二级目录）无需改动。

local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local FontList = require("fontlist")
local UIManager = require("ui/uimanager")
local util = require("util")
local SRS = require("mengmeng_srs")
local Audio = require("mengmeng_audio")

local Settings = {}

function Settings.showStats(plugin, mod)
    local lines = {}
    if not mod then
        local total = 0
        local mods = (plugin.visibleModules and plugin:visibleModules()) or plugin.modules
        for _, m in ipairs(mods) do
            local s = plugin:getStats(m)
            total = total + s.total
            lines[#lines + 1] = string.format("【%s】%d 题 · 已学 %d · 待复习 %d · 已掌握 %d",
                m.name, s.total, s.seen_count, s.due_count, s.mastered_count)
        end
        table.insert(lines, 1, string.format("小小启蒙家总览：%d 个模块 · 共 %d 题", #mods, total))
    else
        local s = plugin:getStats(mod)
        lines[#lines + 1] = string.format("【%s】共 %d 题 · 已学 %d · 待复习 %d · 错题 %d · 已掌握 %d",
            mod.name, s.total, s.seen_count, s.due_count, s.weak_count, s.mastered_count)
        local units = (plugin.visibleUnits and plugin:visibleUnits(mod)) or mod.units
        for _, u in ipairs(units) do
            local us = SRS.computeStats(plugin:getUnitQuestions(mod, u.id), plugin.records[mod.id], os.time())
            lines[#lines + 1] = string.format("  %s：已学 %d/%d · 待复习 %d · 已掌握 %d",
                u.title, us.seen_count, us.total, us.due_count, us.mastered_count)
        end
    end
    plugin:message(table.concat(lines, "\n"))
end

function Settings.showFontPicker(plugin)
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
            text = (plugin.prefs.font_name == c.value and "✓  " or "") .. c.label,
            callback = function()
                UIManager:close(dialog)
                plugin.prefs.font_name = c.value
                plugin:savePrefs()
                plugin:refreshVisibleScreens()
            end,
        }}
    end
    buttons[#buttons + 1] = {{ text = "关闭", callback = function() UIManager:close(dialog) end }}
    dialog = ButtonDialog:new{ title = "选择大字字体", buttons = buttons }
    UIManager:show(dialog)
end

function Settings.openFrontlightDialog(plugin)
    if Device.hasFrontlight and Device:hasFrontlight() then
        Device:showLightDialog()
    else
        plugin:message("当前设备不支持背光调节。")
    end
end

-- 家长门禁：进入设置前先答一道简单加法，避免宝宝误入
-- （测试可设置 Settings._gate_problem = { a = 2, b = 3 } 固定题目）
local function gateProblem()
    if Settings._gate_problem then return Settings._gate_problem end
    return {
        a = 2 + (os.time() % 4), -- 2..5
        b = 2 + (os.time() % 3), -- 2..4
    }
end

function Settings.showParentGate(plugin, on_pass)
    local p = gateProblem()
    local answer = p.a + p.b
    local raw = { answer + 1, answer, answer - 1 }
    -- 按题目变化轮换选项位置，避免总点同一个位置
    local shift = p.a % 3
    local ordered = {}
    for i = 1, 3 do
        ordered[i] = raw[((i + shift - 1) % 3) + 1]
    end
    local dialog
    local function close() UIManager:close(dialog) end
    local buttons = {}
    for _, v in ipairs(ordered) do
        buttons[#buttons + 1] = {{
            text = tostring(v),
            callback = function()
                close()
                if v == answer then
                    if on_pass then on_pass() end
                else
                    plugin:message("答案不对哦，请家长再试一次。")
                end
            end,
        }}
    end
    buttons[#buttons + 1] = {{ text = "取消", callback = close }}
    dialog = ButtonDialog:new{
        title = "家长验证",
        text = string.format("请选择 %d + %d 的答案（防止宝宝误入设置）", p.a, p.b),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

-- 首次使用：给家长的一页说明（只弹一次）
function Settings.showOnboarding(plugin)
    local dialog
    local function close()
        UIManager:close(dialog)
        plugin.prefs.onboarded = true
        if plugin.savePrefs then plugin:savePrefs() end
    end
    dialog = ButtonDialog:new{
        title = "给家长的话",
        text = table.concat({
            "欢迎使用「小小启蒙家」！",
            "",
            "• 首页点大卡片选主题 → 选关卡 → 宝宝点大按钮作答。",
            "• 题目会自动朗读；没声音时请先在 Kindle 系统设置里连接蓝牙音响。",
            "• 长按关卡卡片可重练 / 重置；左上角菜单里有统计、字体与年龄模式。",
            "• 3 岁宝宝建议在左上角菜单开启「3 岁启蒙」模式，每次 5–10 分钟，家长陪同更好。",
        }, "\n"),
        buttons = { {{ text = "知道啦，开始使用", callback = close }} },
    }
    UIManager:show(dialog)
end

function Settings.showSettingsDialog(plugin, mod)
    local dialog
    local function close() UIManager:close(dialog) end
    local title = mod and (mod.name .. " · 设置与统计") or "小小启蒙家 · 通用设置"
    local buttons = {}
    if Device.hasFrontlight and Device:hasFrontlight() then
        buttons[#buttons + 1] = {{ text = "调节背光亮度", callback = function()
            close(); Settings.openFrontlightDialog(plugin)
        end }}
    end
    buttons[#buttons + 1] = {{ text = "查看学习统计", callback = function()
        close(); Settings.showStats(plugin, mod)
    end }}
    buttons[#buttons + 1] = {{ text = "新题顺序：" .. (plugin.prefs.shuffle_new and "随机" or "按单元顺序"),
        callback = function()
            close()
            plugin.prefs.shuffle_new = not plugin.prefs.shuffle_new
            plugin:savePrefs()
            Settings.showSettingsDialog(plugin, mod)
        end }}
    -- 年龄模式（3 岁启蒙 / 全部内容）
    local age3 = plugin.prefs.age_mode == "age3"
    buttons[#buttons + 1] = {{ text = "年龄模式：" .. (age3 and "3岁启蒙（精选内容）" or "全部内容（3-6岁）"),
        callback = function()
            close()
            plugin.prefs.age_mode = age3 and "all" or "age3"
            plugin:savePrefs()
            if plugin.unit_screen then plugin.unit_screen:onClose() end
            plugin:refreshVisibleScreens()
            plugin:message(plugin.prefs.age_mode == "age3"
                and "已切换到「3 岁启蒙」：首页只显示适龄学科与关卡，每轮最多 8 题，选择题 2 个选项。"
                or "已切换到「全部内容（3-6岁）」。")
        end }}
    -- 每轮题量（循环：8 → 12 → 20 → 不限）
    local cap_now = (plugin.roundCap and plugin:roundCap()) or (plugin.prefs.round_cap or 10)
    buttons[#buttons + 1] = {{ text = "每轮题数：" .. (cap_now == 0 and "不限" or (cap_now .. " 题")),
        callback = function()
            close()
            local choices = { 8, 12, 20, 0 }
            local cur = tonumber(plugin.prefs.round_cap) or 10
            local next_v = 8
            for i, v in ipairs(choices) do
                if v == cur then next_v = choices[(i % #choices) + 1]; break end
            end
            plugin.prefs.round_cap = next_v
            plugin:savePrefs()
            Settings.showSettingsDialog(plugin, mod)
        end }}
    -- 朗读声音开关
    local sound_on = plugin.prefs.sound_enabled ~= false
    local audio_ok = Audio.available()
    buttons[#buttons + 1] = {{ text = "朗读声音：" .. (sound_on and "开" or "关")
            .. (audio_ok and "" or "（未检测到音频）"),
        callback = function()
            close()
            plugin.prefs.sound_enabled = not sound_on
            plugin:savePrefs()
            Settings.showSettingsDialog(plugin, mod)
        end }}
    -- 自动朗读开关
    buttons[#buttons + 1] = {{ text = "自动朗读题目：" .. (plugin.prefs.auto_audio == false and "关" or "开"),
        callback = function()
            close()
            plugin.prefs.auto_audio = plugin.prefs.auto_audio == false
            plugin:savePrefs()
            Settings.showSettingsDialog(plugin, mod)
        end }}
    if audio_ok and sound_on then
        buttons[#buttons + 1] = {{ text = "试听朗读（听一听）", callback = function()
            close()
            Audio.play("ui_read")
        end }}
    end
    buttons[#buttons + 1] = {{ text = "切换显示字体", callback = function()
        close(); Settings.showFontPicker(plugin)
    end }}
    buttons[#buttons + 1] = {{ text = "使用与扩展说明", callback = function()
        close()
        plugin:message(
            "【小小启蒙家】\n"
            .. "首页点选主题 → 选单元或今日复习 → 大按钮作答。\n\n"
            .. "【艾宾浩斯记忆曲线】\n"
            .. "• 答对按 1/2/4/7/15/30/60 天逐步拉长间隔。\n"
            .. "• 答错会在本轮隔几题再次出现，并进入错题强化本。\n"
            .. "• 左上角 ↩ 可撤销上一题，长按单元可重置该单元进度。\n"
            .. "• 题目可自动朗读（需先在系统设置连接蓝牙音响）；\n"
            .. " 3 岁宝宝建议在「左上角菜单」开启「3 岁启蒙」模式。\n\n"
            .. "【扩展新学科】\n"
            .. "在 modules/ 下新增一个 .lua 文件并返回模块表即可，\n"
            .. "首页、菜单、记忆曲线与进度存储会自动接入。"
        )
    end }}
    if mod then
        buttons[#buttons + 1] = {{ text = "返回首页", callback = function()
            close()
            if plugin.unit_screen then plugin.unit_screen:onClose() end
        end }}
        buttons[#buttons + 1] = {{ text = "重置" .. mod.name .. "全部进度", callback = function()
            close()
            UIManager:show(ConfirmBox:new{
                text = "确定清空「" .. mod.name .. "」全部进度吗？此操作不可恢复。",
                ok_text = "全部重置", cancel_text = "取消",
                ok_callback = function()
                    plugin.records[mod.id] = {}
                    plugin:saveProgress(mod.id)
                    plugin:refreshVisibleScreens()
                end,
            })
        end }}
    end
    buttons[#buttons + 1] = {{ text = "关闭菜单", callback = close }}
    dialog = ButtonDialog:new{ title = title, buttons = buttons }
    UIManager:show(dialog)
end

return Settings
