-- Offline unit tests for mengmeng_audio.lua (方案一：gst-launch-0.10 + mixersink)。
-- 全部外部副作用都用依赖注入模拟，不依赖真实设备/GStreamer。

local plugin_path = arg and arg[1] or "."
package.path = plugin_path .. "/?.lua;" .. plugin_path .. "/modules/?.lua;" .. package.path

local Audio = require("mengmeng_audio")

local asserts = 0
local function check(cond, msg)
    asserts = asserts + 1
    if not cond then error("AUDIO TEST FAIL: " .. tostring(msg), 2) end
end

local GLOB = plugin_path .. "/audio"

-- 构造一个完全虚拟的运行环境
local function fakeEnv(opts)
    opts = opts or {}
    Audio.reset()
    local env = { cmds = {}, captures = {} }
    Audio.setDir(opts.dir or GLOB)
    Audio.setPidFile(opts.pid_file or "/tmp/mm_audio_test.pid")
    Audio._exec = function(cmd)
        env.cmds[#env.cmds + 1] = cmd
        if opts.exit_fn then return opts.exit_fn(cmd) end
        return opts.exit or 0
    end
    Audio._capture = function(cmd)
        env.captures[#env.captures + 1] = cmd
        if opts.capture then return opts.capture(cmd) end
        return ""
    end
    Audio._file_exists = opts.file_exists or function() return false end
    Audio._read = opts.read or function() return nil end
    return env
end

-- 完整可用的 mp3-mad 元素列表
local FULL_ELEMENTS = "filesrc mp3parse mad mpg123audiodec decodebin wavparse oggdemux"
    .. " vorbisdec audioconvert audioresample mixersink "

-- 标准"设备可用"的 capture：gst-launch 存在、gst-inspect 存在、元素齐全
local function okCapture(elements)
    return function(cmd)
        -- 元素探测命令里也含 "gst-inspect"，要先识别它
        if cmd:find("for e in", 1, true) then return elements or FULL_ELEMENTS end
        if cmd:find("gst-launch", 1, true) then return "/usr/bin/gst-launch-0.10\n" end
        if cmd:find("gst-inspect", 1, true) then return "/usr/bin/gst-inspect-0.10\n" end
        return ""
    end
end

-- 1. 没有 gst-launch 时静默降级，play 返回 false 且不执行任何命令
do
    local env = fakeEnv({ capture = function() return "" end })
    local info = Audio.detect()
    check(info.available == false, "no gst-launch => unavailable")
    check(info.reason:find("gst%-launch") ~= nil, "reason mentions missing gst-launch: " .. tostring(info.reason))
    local ok, err = Audio.play("tiger")
    check(ok == false, "play returns false when unavailable")
    check(type(err) == "string" and #err > 0, "play returns a reason")
    check(#env.cmds == 0, "no command executed when unavailable")
    check(Audio.available() == false, "available() false")
end

-- 2. 有 gst-launch 但缺 gst-inspect
do
    local env = fakeEnv({
        capture = function(cmd)
            if cmd:find("gst-launch", 1, true) then return "/usr/bin/gst-launch-0.10\n" end
            return ""
        end,
    })
    local info = Audio.detect()
    check(info.available == false and info.gst == true and info.inspect == false,
        "no gst-inspect => unavailable but gst detected")
    check(info.reason:find("gst%-inspect") ~= nil, "reason mentions gst-inspect")
    check(#env.cmds == 0, "still no exec")
end

-- 3. 有 gst，但元素不全（没有任何 mixersink）
do
    fakeEnv({ capture = okCapture("filesrc audioconvert audioresample mad mp3parse ") })
    local info = Audio.detect()
    check(info.available == false, "missing mixersink => unavailable")
    check(info.reason:find("GStreamer") ~= nil, "reason explains missing elements")
end

-- 4. 首选链路 mp3-mad
do
    fakeEnv({ capture = okCapture() })
    local info = Audio.detect()
    check(info.available == true, "full elements => available")
    check(info.chain == "mp3-mad", "prefers mp3-mad chain, got " .. tostring(info.chain))
    check(info.ext == "mp3", "ext mp3")
    check(info.pipeline:find("mp3parse ! mad", 1, true) ~= nil, "pipeline uses mp3parse+mad")
    check(info.pipeline:find("mixersink", 1, true) ~= nil, "pipeline ends in mixersink")
end

-- 5. 链路回退：无 mad/mp3parse → decodebin；无 decodebin → wav；无 wavparse → ogg
do
    fakeEnv({ capture = okCapture("filesrc decodebin audioconvert audioresample mixersink ") })
    check(Audio.detect().chain == "decodebin", "falls back to decodebin")

    fakeEnv({ capture = okCapture("filesrc wavparse audioconvert audioresample mixersink ") })
    local wi = Audio.detect()
    check(wi.chain == "wav" and wi.ext == "wav", "falls back to wav")

    fakeEnv({ capture = okCapture("filesrc oggdemux vorbisdec audioconvert audioresample mixersink ") })
    local oi = Audio.detect()
    check(oi.chain == "ogg-vorbis" and oi.ext == "ogg", "falls back to ogg")

    fakeEnv({ capture = okCapture("filesrc mp3parse mad mpg123audiodec audioconvert audioresample mixersink ") })
    check(Audio.detect().chain == "mp3-mad", "mp3-mad preferred over mpg123")
    fakeEnv({ capture = okCapture("filesrc mpg123audiodec audioconvert audioresample mixersink ") })
    check(Audio.detect().chain == "mp3-mpg123", "uses mpg123 when mad missing")
end

-- 6. 探测结果被缓存，不重复调用 capture
do
    local env = fakeEnv({ capture = okCapture() })
    Audio.detect()
    local n1 = #env.captures
    Audio.detect()
    Audio.available()
    Audio.describe()
    check(#env.captures == n1, "detect result cached (captures unchanged)")
    Audio.reset()
    Audio.detect()
    check(#env.captures > n1, "reset forces re-probe")
end

-- 7. resolve：按扩展名解析文件
do
    local files = { [GLOB .. "/tiger.mp3"] = true, [GLOB .. "/cat.wav"] = true }
    local env = fakeEnv({
        capture = okCapture(),
        file_exists = function(p) return files[p] == true end,
    })
    Audio.detect()
    check(Audio.resolve("tiger") == GLOB .. "/tiger.mp3", "resolves tiger -> mp3")
    check(Audio.resolve("cat") == GLOB .. "/cat.wav", "resolves cat -> wav fallback")
    check(Audio.resolve("ghost") == nil, "missing key -> nil")
    check(Audio.resolve("tiger.mp3") == GLOB .. "/tiger.mp3", "explicit filename kept")
    check(Audio.resolve("") == nil and Audio.resolve(nil) == nil, "empty/nil key -> nil")
    check(#env.cmds == 0, "resolve runs no commands")
end

-- 8. play：生成正确的 gst-launch 命令（含 pid 记录）
do
    local files = { [GLOB .. "/tiger.mp3"] = true }
    local env = fakeEnv({
        capture = okCapture(),
        file_exists = function(p) return files[p] == true end,
    })
    local ok, err = Audio.play("tiger")
    check(ok == true, "play ok: " .. tostring(err))
    -- 先清理旧 pid 文件（rm -f），再启动 gst-launch
    local joined = table.concat(env.cmds, "\n")
    check(joined:find("rm %-f '/tmp/mm_audio_test.pid'"), "stops/cleans previous pid first")
    local last = env.cmds[#env.cmds]
    check(last:find("gst-launch-0.10 ", 1, true) == 1, "uses gst-launch-0.10: " .. last)
    check(last:find("filesrc location='" .. GLOB .. "/tiger.mp3'", 1, true) ~= nil, "filesrc points at audio file: " .. last)
    check(last:find("! mp3parse ! mad ! audioconvert ! audioresample ! mixersink", 1, true) ~= nil,
        "full pipeline: " .. last)
    check(last:find("& echo $! > '/tmp/mm_audio_test.pid'", 1, true) ~= nil,
        "backgrounds process and records pid: " .. last)
    check(last:find(">/dev/null 2>&1", 1, true) ~= nil, "silences gst output")
end

-- 9. play：文件缺失时返回原因，且不启动 gst-launch
do
    local env = fakeEnv({ capture = okCapture(), file_exists = function() return false end })
    local ok, err = Audio.play("ghost")
    check(ok == false, "missing audio -> false")
    check(err:find("ghost") ~= nil, "reason names the key: " .. tostring(err))
    for _, c in ipairs(env.cmds) do
        check(c:find("gst%-launch") == nil, "must not launch gst for missing file: " .. c)
    end
end

-- 10. 路径含空格 / 单引号时的 shell 转义
do
    local dir = "/mnt/us/My Books/小小's/audio"
    local files = { [dir .. "/hello.mp3"] = true }
    local env = fakeEnv({
        dir = dir,
        capture = okCapture(),
        file_exists = function(p) return files[p] == true end,
    })
    local ok = Audio.play("hello")
    check(ok == true, "play with quoted dir")
    local last = env.cmds[#env.cmds]
    local expected = "'/mnt/us/My Books/小小'\\''s/audio/hello.mp3'"
    check(last:find(expected, 1, true) ~= nil, "single quotes in path escaped: " .. last)
end

-- 11. play：启动前先 kill 旧的播放进程
do
    local files = { [GLOB .. "/tiger.mp3"] = true }
    local env = fakeEnv({
        capture = okCapture(),
        file_exists = function(p) return files[p] == true end,
        read = function() return "4321\n" end,
    })
    Audio.play("tiger")
    local kill_cmd
    for _, c in ipairs(env.cmds) do
        if c:find("^kill ") then kill_cmd = c end
    end
    check(kill_cmd ~= nil and kill_cmd:find("kill 4321") ~= nil, "killed previous pid 4321")
    local last = env.cmds[#env.cmds]
    check(last:find("gst%-launch") ~= nil, "new gst-launch started after kill")
end

-- 12. stop / isPlaying
do
    local env = fakeEnv({ read = function() return "4321\n" end, exit = 0 })
    Audio.stop()
    local joined = table.concat(env.cmds, "\n")
    check(joined:find("kill 4321 >/dev/null 2>&1", 1, true) ~= nil, "stop kills pid")
    check(joined:find("rm %-f '/tmp/mm_audio_test.pid'", 1) ~= nil, "stop removes pid file")

    env = fakeEnv({ read = function() return "4321\n" end, exit = 0 })
    check(Audio.isPlaying() == true, "isPlaying true when kill -0 succeeds")
    env = fakeEnv({ read = function() return "4321\n" end, exit = 1 })
    check(Audio.isPlaying() == false, "isPlaying false when kill -0 fails")
    env = fakeEnv({ read = function() return nil end })
    check(Audio.isPlaying() == false, "isPlaying false without pid file")
    check(#env.cmds == 0, "no command when pid file absent")

    -- 非数字 pid 文件不应被当作命令注入
    env = fakeEnv({ read = function() return "1; rm -rf /\n" end })
    Audio.stop()
    for _, c in ipairs(env.cmds) do
        check(c:find("rm %-rf /$") == nil, "garbage pid not interpolated: " .. c)
    end
end

-- 13. describe 诊断文本
do
    fakeEnv({ capture = okCapture() })
    local d = Audio.describe()
    check(d:find("mp3%-mad") ~= nil, "describe mentions chain: " .. d)
    fakeEnv({ capture = function() return "" end })
    local d2 = Audio.describe()
    check(d2:find("不可用") ~= nil, "describe reports unavailable: " .. d2)
end

print(string.format("AUDIO ALL PASS — %d assertions", asserts))
