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
    -- KOReader ButtonDialog 只渲染 title（TextBoxWidget），不渲染 text 字段
    dialog = ButtonDialog:new{
        title = string.format("家长验证\n请选择 %d + %d 的答案（防止宝宝误入设置）", p.a, p.b),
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
        title = table.concat({
            "给家长的话",
            "",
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

-- 最近 N 天（含今天）的每日统计合计
local function sumDaily(daily, days, now)
    local total_a, total_c, total_secs, active = 0, 0, 0, 0
    for i = 0, days - 1 do
        local day = os.date("%Y-%m-%d", now - i * 86400)
        local e = daily and daily[day]
        if e then
            local a = tonumber(e.stage) or 0
            local c = tonumber(e.seen) or 0
            local s = tonumber(e.know) or 0
            total_a = total_a + a
            total_c = total_c + c
            total_secs = total_secs + s
            if a > 0 or s > 0 then active = active + 1 end
        end
    end
    return total_a, total_c, total_secs, active
end

local function pctText(correct, total)
    if total <= 0 then return "" end
    return string.format("（%.0f%%）", correct * 100.0 / total)
end

-- 家长报告：今日 / 最近 7 天答题与用时、各学科进度、已掌握 / 易错清单
function Settings.showReport(plugin)
    local now = os.time()
    local daily = plugin.daily or {}
    local lines = {}
    lines[#lines + 1] = "【今日】"
    local today = daily[os.date("%Y-%m-%d", now)]
    local ta = today and tonumber(today.stage) or 0
    local tc = today and tonumber(today.seen) or 0
    local ts = today and tonumber(today.know) or 0
    lines[#lines + 1] = string.format("  答题 %d 题 · 答对 %d 题%s · 约 %d 分钟",
        ta, tc, pctText(tc, ta), math.floor(ts / 60 + 0.5))

    local wa, wc, ws, wd = sumDaily(daily, 7, now)
    lines[#lines + 1] = "【最近 7 天】"
    lines[#lines + 1] = string.format("  答题 %d 题 · 答对 %d 题%s · 约 %d 分钟 · 学习 %d 天",
        wa, wc, pctText(wc, wa), math.floor(ws / 60 + 0.5), wd)

    local mods = plugin.modules or {}
    local exam_cache = {}
    local function mod_questions(mod)
        if exam_cache[mod.id] == nil then
            if plugin.ensureLoaded and not plugin.records[mod.id] then
                plugin:ensureLoaded(mod.id)
            end
            local qs
            if plugin.getAllQuestionsRaw then
                qs = plugin:getAllQuestionsRaw(mod)
            elseif plugin.getAllQuestions then
                qs = plugin:getAllQuestions(mod)
            else
                qs = {}
            end
            exam_cache[mod.id] = qs or {}
        end
        return exam_cache[mod.id]
    end

    lines[#lines + 1] = ""
    lines[#lines + 1] = "【各学科】"
    for _, mod in ipairs(mods) do
        local qs = mod_questions(mod)
        local recs = plugin.records[mod.id] or {}
        local s = SRS.computeStats(qs, recs, now)
        lines[#lines + 1] = string.format("  %s：已学 %d/%d · 已掌握 %d · 待复习 %d · 错题 %d",
            mod.name, s.seen_count, s.total, s.mastered_count, s.due_count, s.weak_count)
    end

    -- 已掌握 / 易错清单（每科最多各列 10 个 / 5 个）
    local mastered, weak = {}, {}
    for _, mod in ipairs(mods) do
        local qs = mod_questions(mod)
        local recs = plugin.records[mod.id] or {}
        local mlist, wlist = {}, {}
        for _, q in ipairs(qs) do
            local r = recs[q.id]
            if r and (r.seen or 0) > 0 then
                local label = tostring(q.prompt or q.id)
                if (r.stage or 0) >= SRS.MASTERED_STAGE then
                    mlist[#mlist + 1] = label
                elseif (r.stage or 0) == 0 or r.lapsed then
                    wlist[#wlist + 1] = { label = label, unknow = r.unknow or 0 }
                end
            end
        end
        table.sort(wlist, function(a, b)
            if (a.unknow or 0) ~= (b.unknow or 0) then
                return (a.unknow or 0) > (b.unknow or 0)
            end
            return a.label < b.label
        end)
        for i = 1, math.min(10, #mlist) do mastered[#mastered + 1] = mlist[i] end
        for i = 1, math.min(5, #wlist) do
            weak[#weak + 1] = string.format("%s(%d次)", wlist[i].label, wlist[i].unknow or 0)
        end
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "【已掌握】" .. (#mastered > 0 and table.concat(mastered, " ") or " 暂无")
    lines[#lines + 1] = "【易错】" .. (#weak > 0 and table.concat(weak, " ") or " 暂无")
    lines[#lines + 1] = ""
    lines[#lines + 1] = "小提示：3 岁宝宝每次 5–10 分钟为宜，学完一轮可以休息一下。"
    plugin:message(table.concat(lines, "\n"))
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
    buttons[#buttons + 1] = {{ text = "家长报告（今日/本周）", callback = function()
        close(); Settings.showReport(plugin)
    end }}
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
    -- 每日时长上限（循环：20 → 30 → 不限 → 15 → 20）
    local lim_now = (plugin.prefs.daily_limit == nil) and 20
        or (tonumber(plugin.prefs.daily_limit) or 0)
    buttons[#buttons + 1] = {{ text = "每日时长上限：" .. (lim_now <= 0 and "不限" or (lim_now .. " 分钟")),
        callback = function()
            close()
            local choices = { 20, 30, 0, 15 }
            local next_v = 20
            for i, v in ipairs(choices) do
                if v == lim_now then next_v = choices[(i % #choices) + 1]; break end
            end
            plugin.prefs.daily_limit = next_v
            plugin:savePrefs()
            Settings.showSettingsDialog(plugin, mod)
        end }}
    -- 用眼休息提醒
    buttons[#buttons + 1] = {{ text = "用眼休息提醒：" .. (plugin.prefs.rest_reminder == false and "关" or "每 15 分钟"),
        callback = function()
            close()
            plugin.prefs.rest_reminder = plugin.prefs.rest_reminder == false
            plugin:savePrefs()
            Settings.showSettingsDialog(plugin, mod)
        end }}
    -- 朗读声音：纯开关（开/关持久化，不自动试听）
    local sound_on = plugin.prefs.sound_enabled ~= false
    local audio_info = Audio.detect()
    local audio_ok = audio_info.available == true
    local verified = audio_ok and Audio.isVerified()
    local sound_suffix = ""
    if not audio_ok then
        sound_suffix = "（未检测到音频：" .. tostring(audio_info.reason) .. "）"
    elseif sound_on and verified then
        sound_suffix = "（已就绪）"
    elseif sound_on then
        sound_suffix = "（未校准）"
    end
    buttons[#buttons + 1] = {{ text = "朗读声音：" .. (sound_on and "开" or "关") .. sound_suffix,
        callback = function()
            close()
            plugin.prefs.sound_enabled = not sound_on
            plugin:savePrefs()
            if not plugin.prefs.sound_enabled then
                Audio.stop()
            end
            Settings.showSettingsDialog(plugin, mod)
        end }}
    -- 独立「试听朗读」：已校准直接播 ui_read；未校准则自动校准（8 个候选）后播放
    local function runAudioCalibration()
        local started, why = Audio.calibrateStart()
        if not started then
            plugin:message("无法开始音频校准：" .. tostring(why))
            return
        end
        plugin:message("正在校准音频格式（约 20 秒），完成后会自动播放试听……")
        local function pollCalib(tries)
            UIManager:scheduleIn(0.8, function()
                if Audio.calibStatus() == "done" then
                    local best, good = Audio.calibFinish()
                    if not best then
                        plugin:message("音频校准失败：没有可用的播放格式。")
                        return
                    end
                    Audio.play("ui_read")
                    plugin:message(string.format(
                        "校准完成：%s（%dHz %s，实测 %.2fs / 标准 2.30s）。\n%s\n已自动播放试听。",
                        tostring(best.id), best.rate,
                        best.channels == 2 and "立体声" or "单声道",
                        best.elapsed or -1,
                        good and "已选定该格式用于所有朗读。" or "警告：所有候选时长都偏离标准，仍可能不理想。"))
                elseif tries > 1 then
                    pollCalib(tries - 1)
                else
                    plugin:message("音频校准超时，请重试「试听朗读」。")
                end
            end)
        end
        pollCalib(40)
    end
    if audio_ok then
        buttons[#buttons + 1] = {{ text = "试听朗读", callback = function()
            close()
            if Audio.hasCalibration() then
                Audio.play("ui_read")
                plugin:message("正在播放试听朗读。")
            else
                runAudioCalibration()
            end
        end }}
        if Audio.hasCalibration() then
            buttons[#buttons + 1] = {{ text = "重新校准音频格式（约 20 秒）", callback = function()
                close()
                runAudioCalibration()
            end }}
        end
    end
    -- 自动朗读开关
    buttons[#buttons + 1] = {{ text = "自动朗读题目：" .. (plugin.prefs.auto_audio == false and "关" or "开"),
        callback = function()
            close()
            plugin.prefs.auto_audio = plugin.prefs.auto_audio == false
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
            .. "• 左上角 ↩ 可撤销上一题，长按单元可重置该单元进度。\n"
            .. "• 题目可自动朗读（需先在系统设置连接蓝牙音响）；\n"
            .. "• 每学 15 分钟会提醒宝宝休息眼睛（设置里可关闭）；\n"
            .. "• 每日默认最多学 20 分钟，到点会提示明天再来（设置里可调 15/20/30 或关闭）；\n"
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
