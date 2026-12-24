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

local Settings = {}

function Settings.showStats(plugin, mod)
    local lines = {}
    if not mod then
        local total = 0
        for _, m in ipairs(plugin.modules) do
            local s = plugin:getStats(m)
            total = total + s.total
            lines[#lines + 1] = string.format("【%s】%d 题 · 已学 %d · 待复习 %d · 已掌握 %d",
                m.name, s.total, s.seen_count, s.due_count, s.mastered_count)
        end
        table.insert(lines, 1, string.format("小小启蒙家总览：%d 个模块 · 共 %d 题", #plugin.modules, total))
    else
        local s = plugin:getStats(mod)
        lines[#lines + 1] = string.format("【%s】共 %d 题 · 已学 %d · 待复习 %d · 错题 %d · 已掌握 %d",
            mod.name, s.total, s.seen_count, s.due_count, s.weak_count, s.mastered_count)
        for _, u in ipairs(mod.units) do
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
            .. "• 左上角 ↩ 可撤销上一题，长按单元可重置该单元进度。\n\n"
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
