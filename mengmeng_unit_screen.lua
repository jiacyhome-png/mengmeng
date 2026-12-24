-- 小小启蒙家 — 二级目录：大卡片网格（带卡通图标）+ 分页 + 长按管理。
-- 替代旧版纯文字 KOReader Menu，与一级首页同样的视觉风格，对低龄儿童友好。
--
-- entries 结构（由 main.lua:buildUnitEntries 生成）：
--   { title = 模块名, subtitle = 统计摘要,
--     specials = { { title, stats, icon_key, bold, callback }, ... },  -- 顶部快捷条
--     units    = { { title, stats, icon_key, callback, hold_callback }, ... } }

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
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
local Icons = require("mengmeng_icons")
local Screen = Device.screen

local MengmengUnitScreen = InputContainer:extend{
    entries = nil,
    font_name = nil, -- 由 main.lua 传入的当前大字字体（nil 则用默认 CJK 字体）
    on_open_settings = nil,
    on_close = nil,
}

function MengmengUnitScreen:init()
    self._page = 1
    self:rebuild(false)
    return true
end

-- 数据刷新（答题结束 / 重置进度后由 main.lua 调用），保持当前页码。
function MengmengUnitScreen:refresh(entries)
    if entries then self.entries = entries end
    self:rebuild(false)
end

function MengmengUnitScreen:onClose()
    self._closed = true
    UIManager:close(self)
    if self.on_close then self.on_close() end
    return true
end

function MengmengUnitScreen:onCloseWidget()
    if self[1] then self[1]:free(); self[1] = nil end
    UIManager:setDirty(nil, "ui")
end

function MengmengUnitScreen:rebuild(skip_dirty)
    if self[1] then self[1]:free() end

    local W, H = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
    local font_name = UI.getCjkFont(self.font_name)
    local sc = function(v) return math.floor(Screen:scaleBySize(v)) end
    local e = self.entries
        or { title = "启蒙乐园", subtitle = "", specials = {}, units = {} }

    local title_bar = TitleBar:new{
        width = W,
        fullscreen = true,
        align = "center",
        with_bottom_line = true,
        show_parent = self,
        title = e.title,
        subtitle = e.subtitle or "",
        left_icon = "appbar.menu",
        left_icon_tap_callback = function()
            if self.on_open_settings then self.on_open_settings() end
        end,
        close_callback = function() self:onClose() end,
    }

    local margin = math.floor(W * 0.05)
    local content_w = W - margin * 2
    local is_landscape = W > H
    local gap = sc(14)
    local cols = is_landscape and 3 or 2

    -- 顶部快捷条：今日复习 / 错题本 / 综合练习
    local specials = e.specials or {}
    local strip_h = sc(78)
    local strip_gap = sc(12)
    local strip = nil
    if #specials > 0 then
        local btn_w = math.floor((content_w - strip_gap * (#specials - 1)) / #specials)
        local row = HorizontalGroup:new{ align = "center" }
        for i, sp in ipairs(specials) do
            row[#row + 1] = UI.BigButton:new{
                width = btn_w,
                height = strip_h,
                icon_factory = sp.icon_key and function(px)
                    return Icons.make(sp.icon_key, px)
                end or nil,
                title = sp.title,
                stats_line = sp.stats or "",
                font_name = font_name,
                bold = sp.bold or false,
                background = (i % 2 == 1) and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_GRAY_E,
                callback = sp.callback,
            }
            if i < #specials then row[#row + 1] = HorizontalSpan:new{ width = strip_gap } end
        end
        strip = row
    end

    -- 单元卡片网格 + 分页
    local units = e.units or {}
    local footer_h = sc(58)
    local used = title_bar:getHeight() + sc(12)
        + (strip and (strip_h + sc(12)) or 0)
        + footer_h + sc(16)
    local avail = math.max(sc(140), H - used)
    local max_rows = math.max(1, math.floor((avail + gap) / (sc(150) + gap)))
    local card_h = math.max(sc(92), math.min(
        math.floor((avail - gap * (max_rows - 1)) / max_rows), sc(150)))
    local rows_per_page = math.max(1, math.floor((avail + gap) / (card_h + gap)))
    local per_page = rows_per_page * cols
    local pages = math.max(1, math.ceil(#units / per_page))
    self._page = math.max(1, math.min(self._page or 1, pages))

    local first = (self._page - 1) * per_page + 1
    local last = math.min(first + per_page - 1, #units)
    local page_units = {}
    for i = first, last do page_units[#page_units + 1] = units[i] end
    local grid = UI.buildCardGrid(page_units, {
        content_w = content_w, card_h = card_h, gap = gap, cols = cols,
        make_card = function(u, _idx, cw, ch, r, c)
            return UI.BigButton:new{
                width = cw,
                height = ch,
                icon_factory = u.icon_key and function(px)
                    return Icons.make(u.icon_key, px)
                end or nil,
                badge = u.badge,
                title = u.title,
                stats_line = u.stats or "",
                font_name = font_name,
                bold = true,
                background = (r + c) % 2 == 0
                    and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_GRAY_E,
                callback = u.callback,
                hold_callback = u.hold_callback,
            }
        end,
    })
    local grid_rows = grid.widget

    local grid_box = CenterContainer:new{
        dimen = Geom:new{ w = content_w, h = avail },
        grid_rows,
    }

    -- 底部：分页 or 提示
    local footer
    if pages > 1 then
        local bw = sc(150)
        local btn_h = sc(52)
        footer = HorizontalGroup:new{
            align = "center",
            UI.BigButton:new{
                width = bw, height = btn_h,
                title = self._page > 1 and "← 上一页" or "已是第一页",
                bold = true,
                background = Blitbuffer.COLOR_GRAY_E,
                callback = function()
                    if self._page > 1 then
                        self._page = self._page - 1
                        self:rebuild(false)
                    end
                end,
            },
            HorizontalSpan:new{ width = sc(16) },
            TextWidget:new{
                text = string.format("第 %d / %d 页", self._page, pages),
                face = Font:getFace("cfont", 18),
                fgcolor = Blitbuffer.COLOR_DARK_GRAY,
            },
            HorizontalSpan:new{ width = sc(16) },
            UI.BigButton:new{
                width = bw, height = btn_h,
                title = self._page < pages and "下一页 →" or "已是最后一页",
                bold = true,
                callback = function()
                    if self._page < pages then
                        self._page = self._page + 1
                        self:rebuild(false)
                    end
                end,
            },
        }
    else
        footer = TextWidget:new{
            text = "点卡片开始练习 · 长按卡片可重练 / 重置本单元",
            face = Font:getFace("xx_smallinfofont", 15),
            fgcolor = Blitbuffer.COLOR_DARK_GRAY,
            max_width = content_w,
        }
    end

    local body = VerticalGroup:new{
        align = "center",
        VerticalSpan:new{ width = sc(10) },
        strip or VerticalSpan:new{ width = 0 },
        VerticalSpan:new{ width = sc(10) },
        grid_box,
        VerticalSpan:new{ width = sc(8) },
        footer,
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
    if not skip_dirty then
        UI.setDirty(self, "ui")
    end
end

return MengmengUnitScreen