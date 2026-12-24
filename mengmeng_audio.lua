-- 小小启蒙家 — 音频播放后端（方案一：复用 Kindle 固件音频管线）。
--
-- 架构
--   gst-launch-0.10 <文件> ! <解码链> ! mixersink  ──▶  audiomgrd  ──▶  已配对的蓝牙音响
--   * 蓝牙配对完全交给 Kindle 系统设置（设置 → 蓝牙），本模块不碰蓝牙协议栈；
--   * 不修改/替换系统 gst-launch，不接管 audiomgrd，不做 LIPC 劫持；
--   * 播放是一次性短子进程（适合 1~2 秒的单词/汉字读音），无需常驻守护进程。
--
-- 设计目标（高内聚 / 低耦合 / 可测试）
--   * 本文件不 require 任何 UI 或 KOReader 模块：只用 Lua 标准库（os/io）。
--   * 所有外部副作用都可注入，便于离线测试：
--       Audio._exec(cmd)      -> 退出码（0 = 成功），默认 os.execute
--       Audio._capture(cmd)   -> stdout 字符串，默认 io.popen
--       Audio._file_exists(p) -> boolean，默认 io.open
--       Audio._read(path)     -> 文本或 nil，默认 io.open
--   * 探测不到可用音频链路时全部静默降级：detect().available == false，
--     play() 返回 false + 原因，不抛错（无音频设备/老固件上等同 NO-OP）。
--   * 界面入口暂不开放；UI 层需要时直接调用 Audio.play(key) 即可。
--
-- 设备前提（跑 tools/probe_audio.sh 在 Kindle 上确认）
--   1) gst-launch-0.10 与 gst-inspect-0.10 存在
--   2) 能识别 mixersink，且至少有一种解码链（mp3-mad / mp3-mpg123 / decodebin / wav / ogg）
--   3) 系统设置里已配对并连接蓝牙音响（未连接时固件不出声）

local Paths = require("mengmeng_paths")

local Audio = {}

local GST_LAUNCH = "gst-launch-0.10"
local GST_INSPECT = "gst-inspect-0.10"
local DEFAULT_PID_FILE = "/tmp/mengmeng_audio.pid"

-- 候选解码链：按优先级探测，第一个"元素齐全"的胜出。
-- chain 里的 %s 会被替换为经过 shell 转义的音频文件路径。
local CHAINS = {
    {
        name = "mp3-mad",
        ext = "mp3",
        elements = { "filesrc", "mp3parse", "mad", "audioconvert", "audioresample", "mixersink" },
        chain = "filesrc location=%s ! mp3parse ! mad ! audioconvert ! audioresample ! mixersink",
    },
    {
        name = "mp3-mpg123",
        ext = "mp3",
        elements = { "filesrc", "mpg123audiodec", "audioconvert", "audioresample", "mixersink" },
        chain = "filesrc location=%s ! mpg123audiodec ! audioconvert ! audioresample ! mixersink",
    },
    {
        name = "decodebin",
        ext = "mp3",
        elements = { "filesrc", "decodebin", "audioconvert", "audioresample", "mixersink" },
        chain = "filesrc location=%s ! decodebin ! audioconvert ! audioresample ! mixersink",
    },
    {
        name = "wav",
        ext = "wav",
        elements = { "filesrc", "wavparse", "audioconvert", "audioresample", "mixersink" },
        chain = "filesrc location=%s ! wavparse ! audioconvert ! audioresample ! mixersink",
    },
    {
        name = "ogg-vorbis",
        ext = "ogg",
        elements = { "filesrc", "oggdemux", "vorbisdec", "audioconvert", "audioresample", "mixersink" },
        chain = "filesrc location=%s ! oggdemux ! vorbisdec ! audioconvert ! audioresample ! mixersink",
    },
}

-- 一次 shell 调用探测全部元素（busybox ash 兼容的写法）。
local PROBE_ELEMENTS_CMD = "for e in filesrc mp3parse mad mpg123audiodec decodebin"
    .. " wavparse oggdemux vorbisdec audioconvert audioresample mixersink;"
    .. " do " .. GST_INSPECT .. " \"$e\" >/dev/null 2>&1 && echo \"$e\"; done"

local CMD_FIND_GST = "command -v " .. GST_LAUNCH .. " 2>/dev/null"
local CMD_FIND_INSPECT = "command -v " .. GST_INSPECT .. " 2>/dev/null"

-- 可在测试中覆盖的依赖
Audio._dir = nil
Audio._pid_file = DEFAULT_PID_FILE
Audio._exec = nil
Audio._capture = nil
Audio._file_exists = nil
Audio._read = nil
Audio._cache = nil

-- ---------------------------------------------------------------- 工具函数

-- POSIX shell 单引号转义：a'b -> 'a'\''b'
local function shQuote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

-- os.execute 返回值跨版本归一化：0 = 成功，非 0 = 失败。
-- LuaJIT/Lua 5.1 返回原始 wait status（number）；Lua 5.4+ 返回 ok, "exit", code。
local function defaultExec(cmd)
    local a, why, code = os.execute(cmd)
    if a == true then return 0 end
    if a == false then
        if why == "exit" and type(code) == "number" then return code end
        return 1
    end
    if type(a) == "number" then
        -- 5.1 语义：成功是 0；其余一律按失败处理
        return a == 0 and 0 or 1
    end
    return 1
end

local function run(cmd)
    local fn = Audio._exec or defaultExec
    local ok, rc = pcall(fn, cmd)
    if not ok then return 1 end
    if rc == true then return 0 end
    if type(rc) == "number" then return rc end
    return 0
end

local function defaultCapture(cmd)
    local ok, p = pcall(io.popen, cmd)
    if not ok or not p then return "" end
    local out = p:read("*a")
    p:close()
    return out or ""
end

local function capture(cmd)
    local fn = Audio._capture or defaultCapture
    local ok, out = pcall(fn, cmd)
    if not ok or type(out) ~= "string" then return "" end
    return out
end

local function fileExists(path)
    if Audio._file_exists then
        local ok, v = pcall(Audio._file_exists, path)
        return ok and v == true
    end
    local f = io.open(path, "rb")
    if not f then return false end
    f:close()
    return true
end

local function readFile(path)
    if Audio._read then
        local ok, v = pcall(Audio._read, path)
        if ok then return v end
        return nil
    end
    local f = io.open(path, "r")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

-- ---------------------------------------------------------------- 公共 API

function Audio.setDir(dir)
    Audio._dir = dir
end

-- 未显式设置目录时默认取 Paths.audio()（main.lua 初始化）
local function baseDir()
    return Audio._dir or Paths.audio()
end

function Audio.setPidFile(path)
    Audio._pid_file = path or DEFAULT_PID_FILE
end

-- 清空探测缓存（测试 / 重新探测时使用）
function Audio.reset()
    Audio._cache = nil
end

-- 探测可用音频链路；结果缓存。返回：
--   { available=bool, gst=bool, inspect=bool, chain=name, pipeline=string,
--     ext="mp3"|"wav"|"ogg"|nil, elements={...}, reason=string }
function Audio.detect(force)
    if Audio._cache and not force then
        return Audio._cache
    end
    local info = {
        available = false, gst = false, inspect = false,
        chain = nil, pipeline = nil, ext = nil, elements = nil,
        reason = "",
    }
    if capture(CMD_FIND_GST) == "" then
        info.reason = GST_LAUNCH .. " 不存在"
        Audio._cache = info
        return info
    end
    info.gst = true
    if capture(CMD_FIND_INSPECT) == "" then
        info.reason = GST_INSPECT .. " 不存在，无法探测解码/输出插件"
        Audio._cache = info
        return info
    end
    info.inspect = true

    -- 一次 shell 调用列出可用元素
    local found = {}
    for word in capture(PROBE_ELEMENTS_CMD):gmatch("%S+") do
        found[word] = true
    end

    for _, c in ipairs(CHAINS) do
        local ok = true
        for _, el in ipairs(c.elements) do
            if not found[el] then ok = false; break end
        end
        if ok then
            info.available = true
            info.chain = c.name
            info.pipeline = c.chain
            info.ext = c.ext
            info.elements = c.elements
            info.reason = "ok"
            break
        end
    end
    if not info.available then
        info.reason = "缺少可用 GStreamer 元素（需要 mixersink + 一种解码链）"
    end
    Audio._cache = info
    return info
end

function Audio.available()
    return Audio.detect().available == true
end

-- 把 key（如 "tiger" 或 "tiger.mp3"）解析成真实音频文件路径；找不到返回 nil。
function Audio.resolve(key, preferred_ext)
    if type(key) ~= "string" or key == "" then
        return nil
    end
    local base = baseDir()
    if not base then return nil end
    if key:match("%.[%w]+$") then
        local p = base .. "/" .. key
        return fileExists(p) and p or nil
    end
    local info = Audio._cache or Audio.detect()
    local order = { preferred_ext or info.ext, info.ext, "mp3", "wav", "ogg" }
    local seen = {}
    for _, ext in ipairs(order) do
        if ext and not seen[ext] then
            seen[ext] = true
            local p = base .. "/" .. key .. "." .. ext
            if fileExists(p) then return p end
        end
    end
    return nil
end

-- 播放一个音频（key 对应 audio/<key>.<ext>）。成功启动返回 true；
-- 不可用或文件缺失返回 false, 原因。启动前会先停掉上一条（避免叠音）。
function Audio.play(key)
    local info = Audio.detect()
    if not info.available then
        return false, info.reason or "audio unavailable"
    end
    local path = Audio.resolve(key, info.ext)
    if not path then
        return false, "音频文件不存在: " .. tostring(key)
    end
    Audio.stop()
    local cmd = GST_LAUNCH .. " " .. string.format(info.pipeline, shQuote(path))
        .. " >/dev/null 2>&1 & echo $! > " .. shQuote(Audio._pid_file)
    run(cmd)
    return true
end

-- 停止当前播放（kill 上一个 gst-launch 进程并清理 pid 文件）
function Audio.stop()
    local pid = (readFile(Audio._pid_file) or ""):match("%d+")
    if pid then
        run("kill " .. pid .. " >/dev/null 2>&1")
    end
    run("rm -f " .. shQuote(Audio._pid_file) .. " >/dev/null 2>&1")
end

-- 当前是否有音频在播（用 kill -0 验证 pid 仍然存活）
function Audio.isPlaying()
    local pid = (readFile(Audio._pid_file) or ""):match("%d+")
    if not pid then return false end
    return run("kill -0 " .. pid .. " >/dev/null 2>&1") == 0
end

-- 诊断信息（以后设置页/调试用）
function Audio.describe()
    local info = Audio.detect()
    if info.available then
        return string.format("音频可用：%s (%s)", info.chain, info.ext)
    end
    return "音频不可用：" .. tostring(info.reason)
end

return Audio
