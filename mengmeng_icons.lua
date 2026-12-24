-- 小小启蒙家 — 卡通图标加载器。
-- 图标是 tools/gen_icons.py 生成的灰度 PNG（电子墨水屏友好），随插件打包在 images/。
-- KOReader 2023+ 提供 ui/widget/imagewidget（ImageWidget），可把 PNG 精确缩放到
-- 指定宽高。这里全部用 pcall 包裹：老版本 KOReader 或图片缺失时静默降级为纯文字，
-- 绝不让答题流程崩溃。

local Paths = require("mengmeng_paths")

local Icons = {}

Icons._dir = nil

-- 显式设置图标目录（测试用）；未设置时默认取 Paths.images()（main.lua 初始化）。
function Icons.setDir(dir)
    Icons._dir = dir
end

local function baseDir()
    return Icons._dir or Paths.images()
end

local function fileExists(path)
    local f = io.open(path, "rb")
    if not f then return false end
    f:close()
    return true
end

-- 返回 key 对应的 ImageWidget（正方形 size_px 像素），不可用时返回 nil。
function Icons.make(key, size_px)
    local dir = baseDir()
    if not key or key == "" or not dir or not size_px or size_px < 8 then
        return nil
    end
    local path = dir .. "/" .. key .. ".png"
    if not fileExists(path) then return nil end
    local ok, ImageWidget = pcall(require, "ui/widget/imagewidget")
    if not ok or type(ImageWidget) ~= "table" or type(ImageWidget.new) ~= "function" then
        return nil
    end
    local ok2, w = pcall(function()
        return ImageWidget:new{
            file = path,
            width = size_px,
            height = size_px,
            scale_for_dpi = false,
            alpha = false,
        }
    end)
    if not ok2 or not w then return nil end
    return w
end

return Icons