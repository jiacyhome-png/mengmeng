-- 小小启蒙家 — 音频播放后端（复用 Kindle 固件音频管线，全程离线）。
--
-- 架构（按可用元素自动探测，择优）
--   1) 固件精简 GStreamer（仅 filesrc + mixersink）：
--        lipc-set-prop audiomgrd setFocus Music
--        gst-launch-0.10 filesrc location=<PCM> ! 'audio/x-raw-int,...' ! mixersink stream-type=Music sync=true
--      ──▶ audiomgrd ──▶ 蓝牙。素材为预解码的 22050Hz 单声道 s16le raw PCM（*.pcm）；
--      若机型 mixersink 的 sink caps 不支持 22050，播放时线性插值重采样到其支持的采样率。
--   2) 老固件元素齐全：gst-launch-0.10 <文件> ! <解码链> ! mixersink（直接播 MP3）。
--   注：com.lab126.playermgr 是 Kindle 的 TTS 接口（Open '{"type":"TTS"}' +
--       PlayParameter 传文本），不能播文件，故不作为播放后端。
--   * 蓝牙配对完全交给 Kindle 系统设置（设置 → 蓝牙），本模块不碰蓝牙协议栈；
--   * 播放是一次性短命令（适合 1~2 秒的单词/汉字读音），无需常驻守护进程。
--
-- 设计目标（高内聚 / 低耦合 / 可测试）
--   * 本文件不 require 任何 UI 或 KOReader 模块：只用 Lua 标准库（os/io）。
--   * 所有外部副作用都可注入，便于离线测试：
--       Audio._exec(cmd)      -> 退出码（0 = 成功），默认 os.execute
--       Audio._capture(cmd)   -> stdout 字符串，默认 io.popen
--       Audio._file_exists(p) -> boolean，默认 io.open
--       Audio._read(path)     -> 文本或 nil，默认 io.open
--       Audio._write(path, s) -> 写入诊断/状态文件，默认 io.open
--   * 探测不到可用音频链路时全部静默降级：detect().available == false，
--     play() 返回 false + 原因，不抛错（无音频设备/老固件上等同 NO-OP）。
--   * UI 层直接调用 Audio.play(key) 播放；失败时返回 false + 原因，不抛错。
--   * needs_verify 的链路（pcm-mixersink）要经「朗读试听」实证出声后
--     Audio.isVerified() 才为 true，UI 据此决定是否显示朗读入口。
--
-- 设备前提
--   1) gst-launch-0.10 与 gst-inspect-0.10 存在
--   2) 能识别 mixersink（老固件另有解码链，新固件只需 filesrc + mixersink）
--   3) 系统设置里已配对并连接蓝牙音响（未连接时固件不出声）

local Paths = require("mengmeng_paths")

local Audio = {}

local GST_LAUNCH = "gst-launch-0.10"
local GST_INSPECT = "gst-inspect-0.10"
local GST_PLUGIN_DIR = "/usr/lib/gstreamer-0.10"
-- PCM 资产（audio/*.pcm）统一按 22050Hz 单声道 s16le 预解码；
-- 播放时若 mixersink 的 sink caps 不支持 22050，会线性插值重采样到它支持的采样率。
local PCM_BASE_RATE = 22050
local DEFAULT_PID_FILE = "/tmp/mengmeng_audio.pid"
local DEFAULT_ERR_FILE = "/mnt/us/koreader/settings/mengmeng_audio.err"
local DEFAULT_OUT_FILE = "/mnt/us/koreader/settings/mengmeng_audio.out"
local DEFAULT_PROBE_FILE = "/mnt/us/koreader/settings/mengmeng_audio_probe.txt"
local DEFAULT_DIAG_FILE = "/mnt/us/koreader/settings/mengmeng_audio_diag.txt"
local DEFAULT_RESULT_FILE = "/mnt/us/koreader/settings/mengmeng_audio_result.txt"
local DEFAULT_VERIFY_FILE = "/mnt/us/koreader/settings/mengmeng_audio_verified.txt"
local DEFAULT_MIXERSINK_FILE = "/mnt/us/koreader/settings/mengmeng_audio_mixersink.txt"
local DEFAULT_CALIB_FILE = "/mnt/us/koreader/settings/mengmeng_audio_calib.txt"
-- 校准素材统一 2.299s（由 ui_read.mp3 生成），用于按实测耗时反推正确播放格式。
local CALIB_DURATION = 2.299

-- 自动校准候选：按不同采样率 / 声道 / filesrc 选项组合试播同一段 PCM，
-- 解析 gst "Execution ended after N ns" 实测耗时，选最接近素材真实时长的那个。
-- （此机型 mixersink 不校验 caps 的 rate/width，协商永远成功，只能实测反推。）
local CALIBRATION = {
    { id = "22050-base",    rate = 22050, channels = 1, opts = "",                   file = "ui_read" },
    { id = "22050-ts",      rate = 22050, channels = 1, opts = "do-timestamp=true ", file = "ui_read" },
    { id = "22050-bs",      rate = 22050, channels = 1, opts = "blocksize=2048 ",    file = "ui_read" },
    { id = "22050-ts-bs",   rate = 22050, channels = 1, opts = "do-timestamp=true blocksize=2048 ", file = "ui_read" },
    { id = "44100-ts",      rate = 44100, channels = 1, opts = "do-timestamp=true ", file = "ui_read_44100" },
    { id = "48000-ts",      rate = 48000, channels = 1, opts = "do-timestamp=true ", file = "ui_read_48000" },
    { id = "48000-st-ts",   rate = 48000, channels = 2, opts = "do-timestamp=true ", file = "ui_read_48000_st" },
    { id = "48000-st",      rate = 48000, channels = 2, opts = "",                   file = "ui_read_48000_st" },
}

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
    -- 现代 Kindle 固件精简 GStreamer 后（只剩 filesrc + mixersink）唯一可行的本机链路：
    -- 预解码好的 raw PCM 直接喂 mixersink（stream-type=Music + sync=true，并需
    -- audiomgrd setFocus Music）。caps 用单引号包住，避免 shell 解析括号/逗号。
    {
        name = "pcm-mixersink",
        ext = "pcm",
        needs_verify = true,
        focus = "Music",
        elements = { "filesrc", "mixersink" },
        chain = "filesrc %slocation=%s ! '"
            .. "audio/x-raw-int,rate=(int)%d,channels=(int)%d,width=(int)16,depth=(int)16,"
            .. "signed=(boolean)true,endianness=(int)1234'"
            .. " ! mixersink stream-type=Music sync=true",
    },
}

-- 一次 shell 调用探测全部元素（busybox ash 兼容的写法）；二进制路径由 detect 动态填入。
local function probeElementsCmd(inspect_bin)
    -- KOReader 进程可能没有 Kindle 固件的 GST_PLUGIN_PATH，显式指向插件目录
    return "export GST_PLUGIN_PATH=" .. GST_PLUGIN_DIR .. "; for e in filesrc mp3parse mad mpg123audiodec decodebin"
        .. " wavparse oggdemux vorbisdec audioconvert audioresample mixersink ttssrc fdsrc fakesink;"
        .. " do " .. inspect_bin .. " \"$e\" >/dev/null 2>&1 && echo \"$e\"; done"
end

-- KOReader 启动环境的 PATH 可能不含 Kindle 固件目录，补绝对路径兜底
local function findBinCmd(name)
    return "command -v " .. name .. " 2>/dev/null"
        .. " || for p in /usr/bin/" .. name .. " /var/local/kmc/bin/" .. name
        .. " /usr/local/bin/" .. name .. "; do [ -x \"$p\" ] && echo \"$p\" && break; done"
end

local CMD_FIND_GST = findBinCmd(GST_LAUNCH)
local CMD_FIND_INSPECT = findBinCmd(GST_INSPECT)
local CMD_FIND_LIPC_SET = findBinCmd("lipc-set-prop")
local CMD_FIND_LIPC_GET = findBinCmd("lipc-get-prop")

-- 可在测试中覆盖的依赖
Audio._dir = nil
Audio._pid_file = DEFAULT_PID_FILE
Audio._err_file = DEFAULT_ERR_FILE
Audio._probe_file = DEFAULT_PROBE_FILE
Audio._diag_file = DEFAULT_DIAG_FILE
Audio._result_file = DEFAULT_RESULT_FILE
Audio._verify_file = DEFAULT_VERIFY_FILE
Audio._mixersink_file = DEFAULT_MIXERSINK_FILE
Audio._out_file = DEFAULT_OUT_FILE
Audio._calib_file = DEFAULT_CALIB_FILE
Audio._calib_dir = nil
Audio._pcm_format = nil
Audio._verified = nil
Audio._exec = nil
Audio._capture = nil
Audio._file_exists = nil
Audio._read = nil
Audio._write = nil
Audio._readbin = nil
Audio._writebin = nil
Audio._cache = nil

-- ---------------------------------------------------------------- 工具函数

-- POSIX shell 单引号转义：a'b -> 'a'\''b'
local function shQuote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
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

local function writeFile(path, content)
    if not path then return false end
    if Audio._write then
        local ok, v = pcall(Audio._write, path, content)
        return ok and v ~= false
    end
    local ok, f = pcall(io.open, path, "w")
    if not ok or not f then return false end
    f:write(content)
    f:close()
    return true
end

local function readBinaryFile(path)
    if Audio._readbin then
        local ok, v = pcall(Audio._readbin, path)
        if ok then return v end
        return nil
    end
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function writeBinaryFile(path, data)
    if Audio._writebin then
        local ok, v = pcall(Audio._writebin, path, data)
        return ok and v ~= false
    end
    local ok, f = pcall(io.open, path, "wb")
    if not ok or not f then return false end
    f:write(data)
    f:close()
    return true
end

-- 从 `gst-inspect mixersink` 文本解析 SINK caps 声明的受支持采样率。
-- GStreamer 0.10 的 caps 打印形如：
--     rate: [ 8000, 48000 ]                （范围）
--     rate: { (int)44100, (int)48000 }     （离散列表）
-- 返回 { range = true, min=, max= } 或 { list = {...} }；解析不到返回 nil。
local function parseSinkRates(text)
    if type(text) ~= "string" then return nil end
    local caps = nil
    for line in text:gmatch("[^\r\n]+") do
        if line:match("^%s*rate%s*[:=]") then
            local lo, hi = line:match("%[%s*(%d+)%s*,%s*(%d+)%s*%]")
            if lo and hi then
                caps = { range = true, min = tonumber(lo), max = tonumber(hi) }
            else
                local list = {}
                for n in line:gmatch("%d+") do
                    list[#list + 1] = tonumber(n)
                end
                if #list > 0 then
                    table.sort(list)
                    caps = { list = list, min = list[1], max = list[#list] }
                end
            end
        end
    end
    return caps
end

local function capsAllowsRate(caps, r)
    if not caps then return true end
    if caps.range then return r >= caps.min and r <= caps.max end
    for _, v in ipairs(caps.list or {}) do
        if v == r then return true end
    end
    return false
end

-- 在多型号 mixersink 允许的采样率里挑一个：优先 PCM 资产基准 22050，
-- 其次按通用程度回退；都不在范围内时取范围端值（避免落到不受支持的 rate）。
local function pickSinkRate(caps)
    if not caps or not caps.min then return PCM_BASE_RATE end
    local prefs = { PCM_BASE_RATE, 44100, 24000, 48000, 32000, 16000, 8000 }
    for _, r in ipairs(prefs) do
        if capsAllowsRate(caps, r) then return r end
    end
    if caps.range then
        if PCM_BASE_RATE < caps.min then return caps.min end
        return caps.max
    end
    return caps.max or PCM_BASE_RATE
end

-- 单声道 s16le PCM 线性插值重采样（纯 Lua；仅在 22050 不被 mixersink 接受时走）。
local function resamplePcm(data, from_rate, to_rate)
    local n = math.floor(#data / 2)
    if n < 2 or from_rate == to_rate then return data end
    local ratio = from_rate / to_rate
    local out_n = math.max(1, math.floor(n / ratio))
    local parts = {}
    for i = 0, out_n - 1 do
        local pos = i * ratio
        local i0 = math.floor(pos)
        local frac = pos - i0
        local i1 = i0 + 1
        if i0 > n - 1 then i0 = n - 1 end
        if i1 > n - 1 then i1 = n - 1 end
        local o0, o1 = i0 * 2, i1 * 2
        local a = data:byte(o0 + 1) + data:byte(o0 + 2) * 256
        local b = data:byte(o1 + 1) + data:byte(o1 + 2) * 256
        if a >= 32768 then a = a - 65536 end
        if b >= 32768 then b = b - 65536 end
        local v = math.floor(a + (b - a) * frac + 0.5)
        if v > 32767 then v = 32767 elseif v < -32768 then v = -32768 end
        if v < 0 then v = v + 65536 end
        local lo = v % 256
        local hi = math.floor((v - lo) / 256)
        parts[#parts + 1] = string.char(lo, hi)
    end
    return table.concat(parts)
end

-- 单声道 s16le 复制成双声道（L=R），给需要立体声的机型用。
local function stereoFromMono(data)
    return (data:gsub("(..)", "%1%1"))
end

-- 取得按目标采样率/声道（to_rate, to_channels）可播的 PCM 文件路径：
-- 与资产基准（22050 mono）一致直接返回原路径；否则重采样/扩声道并缓存 /tmp。
function Audio.preparedPcm(path, from_rate, to_rate, to_channels)
    to_channels = to_channels or 1
    if from_rate == to_rate and to_channels == 1 then return path end
    local name = tostring(path):match("([^/\\]+)%.pcm$") or "audio"
    local dst = "/tmp/mengmeng_pcm_" .. name .. "_" .. tostring(to_rate)
        .. "_" .. tostring(to_channels) .. ".pcm"
    if fileExists(dst) then return dst end
    local data = readBinaryFile(path)
    if not data or #data < 4 then return nil end
    local res = resamplePcm(data, from_rate, to_rate)
    if to_channels == 2 then res = stereoFromMono(res) end
    if not writeBinaryFile(dst, res) then return nil end
    return dst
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

function Audio.setErrFile(path)
    Audio._err_file = path or DEFAULT_ERR_FILE
end

function Audio.setProbeFile(path)
    Audio._probe_file = path or DEFAULT_PROBE_FILE
end

function Audio.setDiagFile(path)
    Audio._diag_file = path or DEFAULT_DIAG_FILE
end

function Audio.setCalibFile(path)
    Audio._calib_file = path or DEFAULT_CALIB_FILE
end

function Audio.setResultFile(path)
    Audio._result_file = path or DEFAULT_RESULT_FILE
end

function Audio.setVerifyFile(path)
    Audio._verify_file = path or DEFAULT_VERIFY_FILE
end

function Audio.setMixersinkFile(path)
    Audio._mixersink_file = path or DEFAULT_MIXERSINK_FILE
end

function Audio.setOutFile(path)
    Audio._out_file = path or DEFAULT_OUT_FILE
end

-- 读取最近一次 gst-launch 的错误输出，便于定位蓝牙/路由问题
function Audio.lastError()
    local s = readFile(Audio._err_file)
    if not s or s == "" then return nil end
    return s
end

-- 清空探测缓存（测试 / 重新探测时使用）
function Audio.reset()
    Audio._cache = nil
    Audio._pcm_format = nil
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
    -- 探测详情落盘到 KOReader 设置目录，插 USB 即可读出具体失败原因
    local function finish()
        Audio._cache = info
        if Audio._probe_file then
            local ok, f = pcall(io.open, Audio._probe_file, "w")
            if ok and f then
                f:write(string.format("gst=%s\ninspect=%s\nelements=%s\nlipc_set=%s\nlipc_get=%s\ninplayback=%s\nchain=%s\nsink_rate=%s\nsink_caps=%s\nreason=%s\n",
                    tostring(info.gst_path or ""), tostring(info.inspect_path or ""),
                    table.concat(info.found or {}, " "),
                    tostring(info.lipc_set_path or ""), tostring(info.lipc_get_path or ""),
                    tostring(info.lipc_inplayback or ""), tostring(info.chain or ""),
                    tostring(info.sink_rate or ""), tostring(info.sink_caps_text or ""),
                    tostring(info.reason or "")))
                f:close()
            end
        end
        return info
    end

    -- 固件音频出口：gst-launch/解码元素可能被精简，改喂 raw PCM 给 mixersink；
    -- 播放前需要 lipc-set-prop 给 audiomgrd 申请焦点（Music）。先探测 lipc 路径。
    info.lipc_set_path = trim(capture(CMD_FIND_LIPC_SET))
    info.lipc_get_path = trim(capture(CMD_FIND_LIPC_GET))

    info.gst_path = trim(capture(CMD_FIND_GST))
    if info.gst_path == "" then
        info.reason = GST_LAUNCH .. " 不存在"
        return finish()
    end
    info.gst = true
    info.inspect_path = trim(capture(CMD_FIND_INSPECT))
    if info.inspect_path == "" then
        info.reason = GST_INSPECT .. " 不存在，无法探测解码/输出插件"
        return finish()
    end
    info.inspect = true

    -- 一次 shell 调用列出可用元素（用探测到的绝对路径调用 gst-inspect）
    local found, found_list = {}, {}
    for word in capture(probeElementsCmd(info.inspect_path)):gmatch("%S+") do
        found[word] = true
        found_list[#found_list + 1] = word
    end
    info.found = found_list

    -- 记录 mixersink 的 sink caps 全文（不同机型支持格式/采样率不同），
    -- 并据此决定 PCM 链的播放采样率（默认 22050，不被支持时自动换）。
    if found["mixersink"] then
        local mtext = capture(info.inspect_path .. " mixersink 2>&1")
        info.mixersink_text = mtext
        writeFile(Audio._mixersink_file, mtext)
        local caps = parseSinkRates(mtext)
        info.sink_caps = caps
        if caps then
            if caps.range then
                info.sink_caps_text = string.format("range[%d..%d]", caps.min, caps.max)
            else
                local strs = {}
                for _, v in ipairs(caps.list or {}) do strs[#strs + 1] = tostring(v) end
                info.sink_caps_text = "list{" .. table.concat(strs, ",") .. "}"
            end
        end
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
            info.needs_verify = c.needs_verify == true
            info.focus = c.focus
            info.reason = "ok"
            break
        end
    end
    if not info.available then
        info.reason = "缺少可用 GStreamer 元素（需要 mixersink + 一种解码链）"
    elseif info.chain == "pcm-mixersink" then
        info.sink_rate = pickSinkRate(info.sink_caps)
    end
    return finish()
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
    -- pcm-mixersink 只接受预解码的 raw PCM；绝不能回退到 mp3（会被当 PCM 播成噪音）
    local order = (info.chain == "pcm-mixersink")
        and { "pcm" }
        or { preferred_ext or info.ext, info.ext, "mp3", "wav", "ogg" }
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

-- ---------------------------------------------------------------- 试听校验状态

-- 最近一次 play 的后台校验结果："ok <链名>" / "fail..." / nil(仍在播或未启动)。
function Audio.lastResult()
    local raw = trim(readFile(Audio._result_file) or "")
    if raw == "" then return nil end
    return raw
end

-- 朗读是否已确认真正出声（只有试听/播放被证实过才为 true）。
--   * 需要实证的链路（pcm-mixersink）读持久化标记，未试听成功前为 false
--     （UI 据此隐藏「听一听」与自动朗读）；
--   * 老固件 mp3 解码链按设计可确定性启动，直接视为已就绪。
function Audio.isVerified()
    local info = Audio.detect()
    if not info.available then return false end
    if not info.needs_verify then return true end
    if Audio._verified ~= nil then return Audio._verified end
    local raw = trim(readFile(Audio._verify_file) or "")
    Audio._verified = raw:match("^1") ~= nil
    return Audio._verified
end

function Audio.setVerified(v)
    Audio._verified = v == true
    writeFile(Audio._verify_file, Audio._verified and "1\n" or "0\n")
end

-- 回读后台校验结果并更新 verified；返回 true(成功) / false(失败) / nil(还没结论)。
function Audio.refreshVerified()
    local res = Audio.lastResult()
    if not res then return nil end
    local ok = res:match("^ok") ~= nil
    if Audio._verified ~= ok then
        Audio.setVerified(ok)
    end
    return ok
end

-- 播放失败时抓一份设备端完整诊断（属性表 / 服务 / 进程），后台写入，插 USB 直接读。
function Audio.diagnose()
    local cmds = {
        "echo '### playermgr'; lipc-probe -v com.lab126.playermgr 2>&1 | head -c 1200",
        "echo '### audiomgrd'; lipc-probe -v com.lab126.audiomgrd 2>&1 | head -c 1200",
        "echo '### audioPlayer'; lipc-probe -v com.lab126.audioPlayer 2>&1 | head -c 1200",
        "echo '### btService'; lipc-probe -v com.lab126.btService 2>&1 | head -c 1200",
        "echo '### gst-elements'; gst-inspect-0.10 2>&1 | head -c 1500",
        "echo '### mixersink'; gst-inspect-0.10 mixersink 2>&1 | head -c 3000",
        "echo '### services'; lipc-probe -l 2>&1 | grep -iE 'audio|play|sound|voice|media|tts|bt'",
        "echo '### ps'; ps 2>/dev/null | grep -iE 'playermgr|audiomgrd|btfd|btService|blue|audio'",
    }
    local script = "export PATH=/usr/bin:/usr/sbin:/sbin:/bin:/usr/local/bin:$PATH; "
        .. table.concat(cmds, "; ")
    run("(" .. script .. ") </dev/null > " .. shQuote(Audio._diag_file) .. " 2>&1 &")
end

-- 已校准的 PCM 播放格式（rate/channels/filesrc 选项）：持久化在 calib 文件。
-- 未校准时 rate=nil，播放退回 caps 建议或 22050 mono。
function Audio.pcmFormat()
    if Audio._pcm_format then return Audio._pcm_format end
    local raw = readFile(Audio._calib_file) or ""
    local rate = tonumber(raw:match("rate=(%d+)"))
    local ch = tonumber(raw:match("channels=(%d+)"))
    local opts = raw:match("opts=([^\r\n]*)") or ""
    if rate then
        Audio._pcm_format = { rate = rate, channels = ch or 1, opts = opts }
    else
        Audio._pcm_format = { channels = 1, opts = "" }
    end
    return Audio._pcm_format
end

function Audio.hasCalibration()
    return Audio.pcmFormat().rate ~= nil
end

-- ---------------------------------------------------------------- 自动校准

-- 后台依次试播校准素材（CALIBRATION），每个 gst 的 "Execution ended after N ns"
-- 落到 settings/mengmeng_audio_calib_<id>.out；全部跑完写 .done 标记。
local function calibDir()
    local err = Audio._err_file or DEFAULT_ERR_FILE
    return err:match("^(.*)/[^/]+$") or "/tmp"
end

function Audio.calibrateStart()
    local info = Audio.detect()
    if not info.available then return false, info.reason or "audio unavailable" end
    local launch = info.gst_path or GST_LAUNCH
    local base = baseDir()
    if not base then return false, "no audio dir" end
    local dir = calibDir()
    Audio._calib_dir = dir
    Audio.stop()
    local pre = ""
    if info.focus and info.lipc_set_path then
        pre = info.lipc_set_path .. " com.lab126.audiomgrd setFocus '" .. info.focus
            .. "' >/dev/null 2>&1; "
    end
    local parts = {}
    for _, c in ipairs(CALIBRATION) do
        local p = base .. "/" .. c.file .. ".pcm"
        if fileExists(p) then
            local caps = "audio/x-raw-int,rate=(int)" .. c.rate
                .. ",channels=(int)" .. c.channels
                .. ",width=(int)16,depth=(int)16,signed=(boolean)true,endianness=(int)1234"
            local pipeline = "filesrc " .. (c.opts or "") .. "location=" .. shQuote(p)
                .. " ! '" .. caps .. "' ! mixersink stream-type=Music sync=true"
            parts[#parts + 1] = "GST_PLUGIN_PATH=" .. GST_PLUGIN_DIR .. " " .. launch .. " "
                .. pipeline .. " >" .. shQuote(dir .. "/mengmeng_audio_calib_" .. c.id .. ".out")
                .. " 2>>" .. shQuote(Audio._err_file)
        end
    end
    if #parts == 0 then return false, "校准素材缺失" end
    run("rm -f " .. shQuote(dir .. "/mengmeng_audio_calib.done") .. " "
        .. shQuote(dir .. "/mengmeng_audio_calib_*.out") .. " "
        .. shQuote(Audio._err_file) .. " >/dev/null 2>&1")
    run("(" .. pre .. table.concat(parts, "; ")
        .. "; echo done > " .. shQuote(dir .. "/mengmeng_audio_calib.done")
        .. ") </dev/null >/dev/null 2>&1 &")
    return true
end

-- "idle"（未开始）/ "running" / "done"
function Audio.calibStatus()
    local dir = Audio._calib_dir or calibDir()
    local done = readFile(dir .. "/mengmeng_audio_calib.done")
    if done and trim(done):find("done", 1, true) then return "done" end
    return Audio._calib_dir and "running" or "idle"
end

local function parseElapsed(out)
    if type(out) ~= "string" then return nil end
    local ns = out:match("Execution ended after (%d+) ns")
    if not ns then return nil end
    return tonumber(ns) / 1e9
end

-- 汇总每个候选的实测耗时与偏差分（|elapsed-expected|/expected）。
function Audio.calibResults()
    local dir = Audio._calib_dir or calibDir()
    local list = {}
    for _, c in ipairs(CALIBRATION) do
        local out = readFile(dir .. "/mengmeng_audio_calib_" .. c.id .. ".out")
        local elapsed = parseElapsed(out)
        local score = 9
        if elapsed then
            score = math.abs(elapsed - CALIB_DURATION) / CALIB_DURATION
        end
        list[#list + 1] = {
            id = c.id, rate = c.rate, channels = c.channels,
            opts = c.opts or "", elapsed = elapsed, score = score,
        }
    end
    return list
end

-- 选实测耗时最接近素材时长（2.299s）的格式：内存生效 + 落盘。
-- 返回 best, good（score <= 0.2 记为可信 → 自动标记 verified）。
function Audio.calibFinish()
    local list = Audio.calibResults()
    local best
    for _, r in ipairs(list) do
        if r.elapsed and (not best or r.score < best.score) then
            best = r
        end
    end
    if not best then return nil, false end
    local good = best.score <= 0.2
    Audio._pcm_format = { rate = best.rate, channels = best.channels, opts = best.opts }
    writeFile(Audio._calib_file, string.format(
        "id=%s\nrate=%d\nchannels=%d\nopts=%s\nelapsed=%.3f\nexpected=%.3f\nscore=%.3f\n",
        best.id, best.rate, best.channels, best.opts, best.elapsed, CALIB_DURATION, best.score))
    if good then Audio.setVerified(true) end
    return best, good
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
    local play_path = path
    local fmt = Audio.pcmFormat()
    local rate = fmt.rate or info.sink_rate or PCM_BASE_RATE
    local channels = fmt.channels or 1
    local opts = fmt.opts or ""
    if info.chain == "pcm-mixersink" then
        play_path = Audio.preparedPcm(path, PCM_BASE_RATE, rate, channels)
        if not play_path then
            return false, "PCM 重采样失败: " .. tostring(key)
        end
    end
    Audio.stop()
    local launch_bin = info.gst_path or GST_LAUNCH
    local pipeline
    if info.chain == "pcm-mixersink" then
        pipeline = string.format(info.pipeline, opts, shQuote(play_path), rate, channels)
    else
        pipeline = string.format(info.pipeline, shQuote(play_path))
    end
    -- 申请音频焦点：mixersink 需要 audiomgrd focus=Music 才会开流
    if info.focus and info.lipc_set_path then
        run(info.lipc_set_path .. " com.lab126.audiomgrd setFocus '" .. info.focus
            .. "' >/dev/null 2>&1")
    end
    -- 保留 stdout/stderr 到诊断文件（蓝牙连接后无声或音质异常时可查 gst 的真实输出）
    run("rm -f " .. shQuote(Audio._err_file) .. " " .. shQuote(Audio._out_file) .. " >/dev/null 2>&1")
    writeFile(Audio._result_file, "")
    local run_gst = "GST_PLUGIN_PATH=" .. GST_PLUGIN_DIR .. " " .. launch_bin .. " "
        .. pipeline .. " >" .. shQuote(Audio._out_file) .. " 2>" .. shQuote(Audio._err_file)
    if info.needs_verify then
        -- 后台起播 + 等 gst 自然结束：rc==0 且 stderr 无 ERROR 判 ok；
        -- 异常退出/被 Stop 打断判 fail，并把 stderr 摘要写进结果文件。
        -- 整段在后台执行，Lua/os.execute 立即返回，不阻塞界面。
        local pidf = shQuote(Audio._pid_file)
        local errf = shQuote(Audio._err_file)
        local resf = shQuote(Audio._result_file)
        local script = "(" .. run_gst
            .. " & pid=$!; echo $pid > " .. pidf
            .. "; n=0; while kill -0 $pid 2>/dev/null && [ $n -lt 150 ]; do"
            .. " sleep 0.2 2>/dev/null || sleep 1; n=$((n+1)); done"
            .. "; if kill -0 $pid 2>/dev/null; then"
            .. " if grep -q ERROR " .. errf .. " 2>/dev/null; then echo 'fail rc=timeout' > " .. resf
            .. "; else echo 'ok " .. info.chain .. " alive' > " .. resf .. "; fi"
            .. "; else wait $pid; rc=$?;"
            .. " if [ $rc -eq 0 ] && ! grep -q ERROR " .. errf .. " 2>/dev/null; then"
            .. " echo 'ok " .. info.chain .. " rc=0' > " .. resf
            .. "; else echo 'fail rc='$rc > " .. resf
            .. "; head -c 400 " .. errf .. " >> " .. resf .. "; fi"
            .. "; fi )"
        run(script .. " </dev/null >/dev/null 2>&1 &")
        return true
    end
    run(run_gst .. " & echo $! > " .. shQuote(Audio._pid_file))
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

-- 当前是否有音频在播（kill -0 验证 pid 存活）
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
