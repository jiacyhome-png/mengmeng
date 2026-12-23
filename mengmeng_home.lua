-- Dynamic module grid home screen for mengmeng.koplugin.
-- Cards are generated straight from Registry.load(), so adding a module file
-- automatically adds a home card with zero changes to this file.

local Blitbuffer = require("ffi/blitbuffer")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Font = require("ui/font")
local UI = require("mengmeng_ui")
local Screen = Device.screen

local function formatStats(s)
    if not s then return "点击开始学习" end
    if (s.due_count or 0) > 0 then
        return string.format("待复习 %d · 已学 %d/%d", s.due_count, s.seen_count, s.total)
    elseif (s.seen_count or 0) == 0 then
        return string.format("共 %d 题 · 点击开始", s.total)
    else
        return string.format("今日完成 ✓ · 已掌握 %d", s.mastered_count)
    end
end

local MengmengHomeScreen = InputContainer:extend{
    modules = {},
    prefs = nil,
    standalone_mode = false,
    suppress_close_refresh = false,
    get_summary = nil,
    get_rewards = nil,
    on_select_module = nil,
    on_open_settings = nil,
    on_close = nil,
}

function MengmengHomeScreen:init()
    self.covers_fullscreen = true
    self.stop_events_propagation = true
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
    self:rebuild(true)
end

function MengmengHomeScreen:onShow()
    UIManager:setDirty(self, function() return "flashui", self.dimen end)
    return true
end

function MengmengHomeScreen:onScreenResize()
    self:rebuild(false)
    return true
end

function MengmengHomeScreen:refresh()
    self:rebuild(false)
end

function MengmengHomeScreen:rebuild(skip_dirty)
    if self[1] then self[1]:free() end

    local W, H = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
    local font_name = UI.getCjkFont(self.prefs and self.prefs.font_name)

    local total_due = 0
    local total_items = 0
    local summaries = {}
    for _, mod in ipairs(self.modules) do
        local s = self.get_summary and self.get_summary(mod) or nil
        summaries[mod.id] = s
        total_due = total_due + ((s and s.due_count) or 0)
        total_items = total_items + ((s and s.total) or 0)
    end

    local rewards = self.get_rewards and self.get_rewards() or nil
    local star_tag = rewards and string.format(" · ★%d %s", rewards.stars or 0, rewards.title or "")
        or ""
    local subtitle = (total_due > 0
        and string.format("今日待复习 %d 题 · 共 %d 个启蒙模块", total_due, #self.modules)
        or string.format("共 %d 个启蒙模块 · %d 道题", #self.modules, total_items)) .. star_tag

    local title_bar = TitleBar:new{
        width = W,
        fullscreen = true,
        align = "center",
        with_bottom_line = true,
        show_parent = self,
        title = "小小启蒙家",
        subtitle = subtitle,
        left_icon = "appbar.menu",
        left_icon_tap_callback = function()
            if self.on_open_settings then self.on_open_settings() end
        end,
        close_callback = function() self:confirmClose() end,
    }

    local body_h = math.max(240, H - title_bar:getHeight())
    local margin = math.floor(W * 0.05)
    local content_w = W - margin * 2
    local is_landscape = W > H
    local cols = is_landscape and 3 or 2
    local rows = math.max(1, math.ceil(#self.modules / cols))
    local gap = math.floor(Screen:scaleBySize(16))
    local card_w = math.floor((content_w - gap * (cols - 1)) / cols)
    local card_h = math.min(
        math.floor((body_h - gap * (rows + 1) - Screen:scaleBySize(40)) / rows),
        math.floor(Screen:scaleBySize(185))
    )
    card_h = math.max(card_h, math.floor(Screen:scaleBySize(105)))

    local grid_rows = VerticalGroup:new{ align = "center" }
    for r = 0, rows - 1 do
        local row = HorizontalGroup:new{ align = "center" }
        for c = 0, cols - 1 do
            local idx = r * cols + c + 1
            local mod = self.modules[idx]
            if mod then
                local s = summaries[mod.id]
                row[#row + 1] = UI.BigButton:new{
                    width = card_w,
                    height = card_h,
                    badge = mod.badge,
                    title = mod.name,
                    subtitle = mod.desc,
                    stats_line = formatStats(s),
                    font_name = font_name,
                    bold = true,
                    background = (r + c) % 2 == 0
                        and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_GRAY_E,
                    callback = function()
                        if self.on_select_module then self.on_select_module(mod) end
                    end,
                }
            else
                row[#row + 1] = HorizontalSpan:new{ width = card_w }
            end
            if c < cols - 1 then
                row[#row + 1] = HorizontalSpan:new{ width = gap }
            end
        end
        grid_rows[#grid_rows + 1] = row
        if r < rows - 1 then
            grid_rows[#grid_rows + 1] = VerticalSpan:new{ width = gap }
        end
    end

    local tip = TextWidget:new{
        text = "点选一个主题开始 · 左上角菜单可查看统计与设置",
        face = Font:getFace("xx_smallinfofont", 15),
        fgcolor = Blitbuffer.COLOR_DARK_GRAY,
        max_width = content_w,
    }

    local body = VerticalGroup:new{
        align = "center",
        VerticalSpan:new{ width = gap },
        grid_rows,
        VerticalSpan:new{ width = Screen:scaleBySize(18) },
        tip,
    }

    self[1] = FrameContainer:new{
        bordersize = 0,
        padding = 0,
        margin = 0,
        background = Blitbuffer.COLOR_WHITE,
        width = W,
        height = H,
        VerticalGroup:new{
            align = "center",
            title_bar,
            body,
        },
    }

    if not skip_dirty then UI.setDirty(self, "ui") end
end

function MengmengHomeScreen:confirmClose()
    local prompt = self.standalone_mode
        and "确定要退出「小小启蒙家」回到 Kindle 主页吗？"
        or "确定要退出「小小启蒙家」吗？"
    UIManager:show(ConfirmBox:new{
        text = prompt,
        ok_text = "退出",
        cancel_text = "取消",
        ok_callback = function() self:closeScreen() end,
    })
end

function MengmengHomeScreen:closeScreen()
    if self.standalone_mode then self.suppress_close_refresh = true end
    UIManager:close(self)
    if self.on_close then self.on_close() end
end

function MengmengHomeScreen:onClose()
    self:confirmClose()
    return true
end

function MengmengHomeScreen:onCloseWidget()
    if self[1] then self[1]:free(); self[1] = nil end
    if not self.suppress_close_refresh then UIManager:setDirty(nil, "ui") end
end

return MengmengHomeScreen
