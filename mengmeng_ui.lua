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

local UI = {}

-- Wall-clock seconds (monotonic).
--
-- CRITICAL: KOReader ships its clock as "ui/time" (NOT "time"), and time.now()
-- returns an *fts fixed-point* value that MUST be converted via time.to_s().
--
-- NEVER fall back to os.clock(): that is *CPU time*, which barely advances while
-- an e-ink device sleeps waiting for touch. Using it made every debounce window
-- swallow real taps ("question 2 won't advance" / "game cells won't respond").
local ok_time, KOTime = pcall(require, "ui/time")
local ok_socket, socket = pcall(require, "socket")

function UI.nowSec()
    if ok_time and type(KOTime) == "table"
        and type(KOTime.now) == "function" and type(KOTime.to_s) == "function" then
        local ok, secs = pcall(function() return KOTime.to_s(KOTime.now()) end)
        if ok and type(secs) == "number" then return secs end
    end
    if ok_socket and type(socket) == "table" and type(socket.gettime) == "function" then
        local ok, secs = pcall(socket.gettime)
        if ok and type(secs) == "number" then return secs end
    end
    -- Last resort: wall clock (1s resolution). Still far safer than CPU time,
    -- which stalls whenever the device idles.
    return os.time()
end

function UI.getCjkFont(preferred)
    if preferred and preferred ~= "" and Font:getFace(preferred, 24) then
        return preferred
    end
    for _, c in ipairs({
        "noto/NotoSansCJKsc-Regular.otf",
        "NotoSansCJKsc-Regular.otf",
        "cfont",
    }) do
        if Font:getFace(c, 24) then return c end
    end
    return "cfont"
end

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
local BigButton = InputContainer:extend{
    width = 300,
    height = 120,
    badge = nil,
    title = "",
    subtitle = "",
    stats_line = "",
    font_name = "cfont",
    background = Blitbuffer.COLOR_WHITE,
    bold = false,
    tap_debounce_ms = 140,
    callback = nil,
}

function BigButton:init()
    local border = math.max(2, Screen:scaleBySize(2.5))
    local radius = Screen:scaleBySize(14)
    local pad = math.floor(Screen:scaleBySize(14))
    local inner_w = self.width - border * 2
    local inner_h = self.height - border * 2

    local left = nil
    local gap = 0
    local text_w = inner_w - pad * 2
    if self.badge then
        local badge_size = math.min(math.floor(inner_h * 0.66), math.floor(inner_w * 0.26))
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
        { bold = self.bold, fgcolor = Blitbuffer.COLOR_BLACK }
    )
    if self.subtitle ~= "" then
        rows[#rows + 1] = VerticalSpan:new{ width = Screen:scaleBySize(6) }
        rows[#rows + 1] = UI.makeFittedText(
            self.subtitle, "cfont",
            math.floor(Screen:scaleBySize(16)),
            text_w, math.floor(inner_h * 0.24),
            { fgcolor = Blitbuffer.COLOR_GRAY_3 }
        )
    end
    if self.stats_line ~= "" then
        rows[#rows + 1] = VerticalSpan:new{ width = Screen:scaleBySize(6) }
        rows[#rows + 1] = UI.makeFittedText(
            self.stats_line, "cfont",
            math.floor(Screen:scaleBySize(15)),
            text_w, math.floor(inner_h * 0.22),
            { fgcolor = Blitbuffer.COLOR_DARK_GRAY }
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
UI.BigButton = BigButton

function UI.setDirty(widget, mode)
    UIManager:setDirty(widget, function()
        return mode or "ui", widget.dimen
    end)
end

return UI
