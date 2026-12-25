-- Shared e-ink friendly UI building blocks for mengmeng.koplugin.
-- Adapted from the KOReader widget patterns used in kindle-shizi.

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local Screen = Device.screen
local Util = require("mengmeng_util")

local UI = {}

-- 时钟 / CJK 字体 / 延时调度移到了 mengmeng_util.lua（无 widget 依赖）；
-- 这里保留同名委托，老调用方（QuizScreen 等）无需改动。
UI.nowSec = Util.nowSec
UI.getCjkFont = Util.getCjkFont
UI.scheduleIn = Util.scheduleIn

-- Build a TextWidget that fits inside max_w x max_h without clipping.
function UI.makeFittedText(text, font_name, desired_px, max_w, max_h, opts)
    opts = opts or {}
    local scale = Screen:scaleBySize(100) / 100
    if scale <= 0 then scale = 1 end
    local sz = math.max(12, math.floor(desired_px / (scale * 1.18)))
    local tw
    for _ = 1, 5 do
        local face = Font:getFace(font_name, sz) or Font:getFace("cfont", sz)
        tw = TextWidget:new{
            text = text,
            face = face,
            bold = opts.bold or false,
            fgcolor = opts.fgcolor or Blitbuffer.COLOR_BLACK,
            padding = 0,
            max_width = opts.max_width,
        }
        local size = tw:getSize()
        local rw = (max_w and size.w > max_w and size.w > 0) and (max_w / size.w) or 1
        local rh = (max_h and size.h > max_h and size.h > 0) and (max_h / size.h) or 1
        local r = math.min(rw, rh)
        if r >= 0.99 or sz <= 12 then break end
        tw:free()
        sz = math.max(12, math.floor(sz * r * 0.95))
    end
    return tw
end

-- Dashed 田字格 / square guide painted behind a large glyph.
local GridWidget = Widget:extend{ size = 300, dashed = true }

function GridWidget:init()
    self.dimen = Geom:new{ w = self.size, h = self.size }
end

function GridWidget:paintTo(bb, x, y)
    local s = self.size
    local mid = math.floor(s / 2)
    local inset = math.floor(Screen:scaleBySize(10))
    local color = Blitbuffer.COLOR_GRAY_D
    local thickness = math.max(1, math.floor(Screen:scaleBySize(1.2)))
    -- outer border
    bb:paintRect(x + inset, y + inset, s - inset * 2, thickness, color)
    bb:paintRect(x + inset, y + s - inset - thickness, s - inset * 2, thickness, color)
    bb:paintRect(x + inset, y + inset, thickness, s - inset * 2, color)
    bb:paintRect(x + s - inset - thickness, y + inset, thickness, s - inset * 2, color)
    -- center dashed cross
    local dash = math.max(6, math.floor(Screen:scaleBySize(7)))
    local gap = math.max(5, math.floor(Screen:scaleBySize(5)))
    local step = dash + gap
    local dx = inset
    while dx < s - inset do
        bb:paintRect(x + dx, y + mid, math.min(dash, s - inset - dx), thickness, color)
        dx = dx + step
    end
    local dy = inset
    while dy < s - inset do
        bb:paintRect(x + mid, y + dy, thickness, math.min(dash, s - inset - dy), color)
        dy = dy + step
    end
end
UI.GridWidget = GridWidget

-- Thin progress bar for practice screens.
local ProgressTrack = Widget:extend{ width = 400, height = 12, ratio = 0 }

function ProgressTrack:init()
    self.dimen = Geom:new{ w = self.width, h = self.height }
end

function ProgressTrack:paintTo(bb, x, y)
    local w, h = self.width, self.height
    local border = math.max(1, math.floor(Screen:scaleBySize(1)))
    bb:paintRect(x, y, w, h, Blitbuffer.COLOR_GRAY_E)
    bb:paintRect(x, y, w, border, Blitbuffer.COLOR_GRAY_D)
    bb:paintRect(x, y + h - border, w, border, Blitbuffer.COLOR_GRAY_D)
    bb:paintRect(x, y, border, h, Blitbuffer.COLOR_GRAY_D)
    bb:paintRect(x + w - border, y, border, h, Blitbuffer.COLOR_GRAY_D)
    local filled = math.floor((w - border * 2) * math.max(0, math.min(1, self.ratio or 0)))
    if filled > 0 then
        bb:paintRect(x + border, y + border, filled, h - border * 2, Blitbuffer.COLOR_BLACK)
    end
end
UI.ProgressTrack = ProgressTrack

-- Large high-contrast tappable button (used for home cards and answers).
-- icon_factory(px) -> widget|nil: 可选，由调用方提供"给定像素尺寸的图标控件"
--   （UI 层不依赖具体图标加载器；为空时用 badge 单字或纯文字兜底）。
-- hold_callback: long-press action (used by the unit screen cards).
local BigButton = InputContainer:extend{
    width = 300,
    height = 120,
    badge = nil,
    icon_factory = nil,
    title = "",
    subtitle = "",
    stats_line = "",
    font_name = "cfont",
    background = Blitbuffer.COLOR_WHITE,
    bold = false,
    tap_debounce_ms = 140,
    callback = nil,
    hold_callback = nil,
}

function BigButton:init()
    local border = math.max(2, Screen:scaleBySize(2.5))
    local radius = Screen:scaleBySize(14)
    local inner_w = self.width - border * 2
    local inner_h = self.height - border * 2
    -- 矮卡片（二级页顶部快捷条）收紧内边距与行距，防止两行文字挤出文本列压到图标
    local compact = inner_h < math.floor(Screen:scaleBySize(110))
    local pad = math.floor(Screen:scaleBySize(compact and 6 or 14))
    local vgap = math.floor(Screen:scaleBySize(compact and 2 or 6))

    local left = nil
    local gap = 0
    local text_w = inner_w - pad * 2
    local badge_size = math.min(math.floor(inner_h * 0.66), math.floor(inner_w * 0.26))
    local icon_w = nil
    if self.icon_factory then
        local ok, w = pcall(self.icon_factory, badge_size - 8)
        if ok then icon_w = w end
    end
    if icon_w then
        gap = math.floor(Screen:scaleBySize(16))
        left = FrameContainer:new{
            bordersize = math.max(2, Screen:scaleBySize(2)),
            color = Blitbuffer.COLOR_BLACK,
            background = Blitbuffer.COLOR_WHITE,
            radius = Screen:scaleBySize(8),
            padding = 0,
            margin = 0,
            CenterContainer:new{
                dimen = Geom:new{ w = badge_size - 4, h = badge_size - 4 },
                icon_w,
            },
        }
        text_w = math.max(100, inner_w - pad * 2 - badge_size - gap)
    elseif self.badge then
        gap = math.floor(Screen:scaleBySize(16))
        local badge_text = UI.makeFittedText(
            self.badge, self.font_name,
            math.floor(badge_size * 0.68),
            math.floor(badge_size * 0.86), math.floor(badge_size * 0.86),
            { bold = true, fgcolor = Blitbuffer.COLOR_BLACK }
        )
        left = FrameContainer:new{
            bordersize = math.max(2, Screen:scaleBySize(2)),
            color = Blitbuffer.COLOR_BLACK,
            background = Blitbuffer.COLOR_WHITE,
            radius = Screen:scaleBySize(8),
            padding = 0,
            margin = 0,
            CenterContainer:new{
                dimen = Geom:new{ w = badge_size - 4, h = badge_size - 4 },
                badge_text,
            },
        }
        text_w = math.max(100, inner_w - pad * 2 - badge_size - gap)
    end

    local rows = VerticalGroup:new{ align = "left" }
    local title_px = self.stats_line ~= "" and math.floor(inner_h * 0.30) or math.floor(inner_h * 0.42)
    rows[#rows + 1] = UI.makeFittedText(
        self.title, self.font_name,
        math.floor(Screen:scaleBySize(title_px)),
        text_w, math.floor(inner_h * 0.40),
        { bold = self.bold, fgcolor = Blitbuffer.COLOR_BLACK, max_width = text_w }
    )
    if self.subtitle ~= "" then
        rows[#rows + 1] = VerticalSpan:new{ width = vgap }
        rows[#rows + 1] = UI.makeFittedText(
            self.subtitle, "cfont",
            math.floor(Screen:scaleBySize(16)),
            text_w, math.floor(inner_h * 0.24),
            { fgcolor = Blitbuffer.COLOR_GRAY_3, max_width = text_w }
        )
    end
    if self.stats_line ~= "" then
        rows[#rows + 1] = VerticalSpan:new{ width = vgap }
        rows[#rows + 1] = UI.makeFittedText(
            self.stats_line, "cfont",
            math.floor(Screen:scaleBySize(15)),
            text_w, math.floor(inner_h * 0.22),
            { fgcolor = Blitbuffer.COLOR_DARK_GRAY, max_width = text_w }
        )
    end

    local content = left
        and HorizontalGroup:new{
            align = "center",
            left,
            HorizontalSpan:new{ width = gap },
            CenterContainer:new{ dimen = Geom:new{ w = text_w, h = inner_h - pad * 2 }, rows },
        }
        or CenterContainer:new{ dimen = Geom:new{ w = text_w, h = inner_h - pad * 2 }, rows }

    self.frame = FrameContainer:new{
        bordersize = border,
        color = Blitbuffer.COLOR_BLACK,
        background = self.background,
        radius = radius,
        padding = 0,
        margin = 0,
        CenterContainer:new{
            dimen = Geom:new{ w = inner_w, h = inner_h },
            content,
        },
    }
    self.dimen = self.frame:getSize()
    self[1] = self.frame
    self._last_tap = 0
    self.ges_events = {
        TapButton = {
            GestureRange:new{ ges = "tap", range = function() return self.dimen end },
        },
    }
    if self.hold_callback then
        self.ges_events.HoldCard = {
            GestureRange:new{ ges = "hold", range = function() return self.dimen end },
        }
    end
end

function BigButton:onTapButton()
    local now = UI.nowSec()
    if (now - (self._last_tap or 0)) * 1000 < (self.tap_debounce_ms or 140) then
        return true
    end
    self._last_tap = now
    if self.callback then self.callback() end
    return true
end

function BigButton:onHoldCard()
    if self.hold_callback then self.hold_callback() end
    return true
end
UI.BigButton = BigButton

function UI.setDirty(widget, mode)
    UIManager:setDirty(widget, function()
        return mode or "ui", widget.dimen
    end)
end

-- 统一的卡片网格布局（首页 / 二级目录共用）：
--   items: 列表；opts = { content_w, card_h, gap, cols, make_card(item, idx, card_w, card_h, r, c) }
--   返回 { widget = VerticalGroup, rows, cols, card_w, gap }；cols 默认竖屏 2 / 横屏 3。
function UI.buildCardGrid(items, opts)
    items = items or {}
    opts = opts or {}
    local cols = opts.cols or ((Screen:getWidth() > Screen:getHeight()) and 3 or 2)
    cols = math.max(1, cols)
    local gap = opts.gap or math.floor(Screen:scaleBySize(14))
    local content_w = opts.content_w or Screen:getWidth()
    local card_w = math.floor((content_w - gap * (cols - 1)) / cols)
    local rows = math.max(1, math.ceil(#items / cols))
    local grid = VerticalGroup:new{ align = "center" }
    for r = 0, rows - 1 do
        local row = HorizontalGroup:new{ align = "center" }
        for c = 0, cols - 1 do
            local idx = r * cols + c + 1
            local item = items[idx]
            if item and opts.make_card then
                row[#row + 1] = opts.make_card(item, idx, card_w, opts.card_h, r, c)
            else
                row[#row + 1] = HorizontalSpan:new{ width = card_w }
            end
            if c < cols - 1 then
                row[#row + 1] = HorizontalSpan:new{ width = gap }
            end
        end
        grid[#grid + 1] = row
        if r < rows - 1 then
            grid[#grid + 1] = VerticalSpan:new{ width = gap }
        end
    end
    return { widget = grid, rows = rows, cols = cols, card_w = card_w, gap = gap }
end

-- 纯图片选项按钮（3 岁启蒙图片题用）：大图居中 + 可选小字说明
local PicButton = InputContainer:extend{
    width = 200,
    height = 200,
    icon_factory = nil,
    label = "",
    font_name = "cfont",
    background = Blitbuffer.COLOR_WHITE,
    tap_debounce_ms = 140,
    callback = nil,
}

function PicButton:init()
    local border = math.max(2, Screen:scaleBySize(2.5))
    local radius = Screen:scaleBySize(14)
    local pad = math.floor(Screen:scaleBySize(10))
    local inner_w = self.width - border * 2
    local inner_h = self.height - border * 2
    local has_label = self.label ~= nil and self.label ~= ""
    local label_h = has_label and math.floor(inner_h * 0.20) or 0
    local icon_size = math.max(20, math.min(inner_w - pad * 2, inner_h - pad * 2 - label_h))
    local content = VerticalGroup:new{ align = "center" }
    if self.icon_factory then
        local ok, w = pcall(self.icon_factory, icon_size)
        if ok and w then content[#content + 1] = w end
    end
    if has_label then
        content[#content + 1] = UI.makeFittedText(
            self.label, self.font_name,
            math.floor(label_h * 0.72), inner_w - pad * 2, label_h,
            { fgcolor = Blitbuffer.COLOR_DARK_GRAY }
        )
    end
    self.frame = FrameContainer:new{
        bordersize = border,
        color = Blitbuffer.COLOR_BLACK,
        background = self.background,
        radius = radius,
        padding = 0,
        margin = 0,
        CenterContainer:new{
            dimen = Geom:new{ w = inner_w, h = inner_h },
            content,
        },
    }
    self.dimen = self.frame:getSize()
    self[1] = self.frame
    self._last_tap = 0
    self.ges_events = {
        TapButton = {
            GestureRange:new{ ges = "tap", range = function() return self.dimen end },
        },
    }
end

function PicButton:onTapButton()
    local now = UI.nowSec()
    if (now - (self._last_tap or 0)) * 1000 < (self.tap_debounce_ms or 140) then
        return true
    end
    self._last_tap = now
    if self.callback then self.callback() end
    return true
end

UI.PicButton = PicButton

return UI
