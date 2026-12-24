-- 小小启蒙家 — 无 widget 依赖的小工具集（时钟 / CJK 字体选择 / 延时调度）。
-- 与 mengmeng_ui.lua（widget 组件）分层：这里不创建任何控件，方便纯逻辑模块复用。

local Font = require("ui/font")

local Util = {}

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

function Util.nowSec()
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

function Util.getCjkFont(preferred)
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

-- 延时执行（秒）。KOReader 的 UIManager:scheduleIn(seconds, fn)；
-- 无 UIManager（离线测试等）时立即执行，保证流程不丢。
function Util.scheduleIn(delay, fn)
    if type(fn) ~= "function" then return end
    local ok, UIManager = pcall(require, "ui/uimanager")
    if ok and type(UIManager) == "table" and UIManager.scheduleIn then
        UIManager:scheduleIn(delay or 0.8, fn)
    else
        fn()
    end
end

return Util
