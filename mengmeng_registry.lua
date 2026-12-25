-- Module registry for mengmeng.koplugin.
-- Pure Lua (no KOReader dependencies) so it can be unit-tested offline.
--
-- HOW TO ADD A NEW MODULE:
--   1. Create modules/<your_id>.lua returning a module table (see contract below).
--   2. That's it. The registry auto-discovers modules/*.lua on load.
--
-- MODULE CONTRACT:
--   {
--     id = "unique_id",          -- required, lowercase ascii, used for SRS storage
--     name = "显示名称",          -- required
--     badge = "字",               -- required, single glyph for home card
--     desc = "一句话描述",        -- required
--     order = 10,                -- optional, lower shows first (default 100)
--     units = {                  -- required, at least one unit
--       { id = "u1", title = "第一组" },
--     },
--     getQuestions = function(unit_id, opts) ... end,  -- required
--   }
--
-- QUESTION CONTRACT (uniform across all modules):
--   {
--     id = "module:unit:stable_key",  -- required, STABLE across sessions (SRS key)
--     kind = "flashcard" | "choice" | "flip" | "game",  -- required
--     prompt = "主文本",              -- required
--     hint = "副文本/提示",           -- optional
--     options = { "A", "B", ... },    -- choice: 2..4 options
--     answer = 1,                    -- choice: 1-based index of correct option
--     explain = "讲解",               -- optional feedback
--     visual = { grid = true },      -- optional (田字格等)
--     game = { ... },                -- game: module-specific payload
--   }
--
local Registry = {}

local REQUIRED_FIELDS = { "id", "name", "badge", "desc", "units", "getQuestions" }

local function validate(mod, filename)
    if type(mod) ~= "table" then
        return nil, filename .. ": 模块必须返回 table"
    end
    for _, field in ipairs(REQUIRED_FIELDS) do
        if mod[field] == nil then
            return nil, filename .. ": 缺少字段 " .. field
        end
    end
    if type(mod.id) ~= "string" or not mod.id:match("^[a-z][a-z0-9_]*$") then
        return nil, filename .. ": id 必须为小写字母/数字/下划线"
    end
    if type(mod.getQuestions) ~= "function" then
        return nil, filename .. ": getQuestions 必须是函数"
    end
    if type(mod.units) ~= "table" or #mod.units == 0 then
        return nil, filename .. ": units 不能为空"
    end
    for i, u in ipairs(mod.units) do
        if type(u) ~= "table" or type(u.id) ~= "string" or type(u.title) ~= "string" then
            return nil, filename .. ": units[" .. i .. "] 需要 id 与 title"
        end
    end
    return true
end

-- Validate a single question object (used by tests and by the UI before rendering).
function Registry.validateQuestion(q)
    if type(q) ~= "table" then return nil, "question 不是 table" end
    if type(q.id) ~= "string" or q.id == "" then return nil, "question.id 缺失" end
    if type(q.kind) ~= "string" then return nil, "question.kind 缺失" end
    if type(q.prompt) ~= "string" then return nil, "question.prompt 缺失" end
    if q.kind == "choice" then
        if type(q.options) ~= "table" or #q.options < 2 or #q.options > 4 then
            return nil, "choice 需要 2~4 个选项: " .. q.id
        end
        if type(q.answer) ~= "number" or q.answer < 1 or q.answer > #q.options then
            return nil, "choice.answer 越界: " .. q.id
        end
    elseif q.kind == "pic_choice" then
        if type(q.options) ~= "table" or #q.options < 2 or #q.options > 4 then
            return nil, "pic_choice 需要 2~4 个图片选项: " .. q.id
        end
        local seen_icon = {}
        for i, o in ipairs(q.options) do
            if type(o) ~= "table" or type(o.icon) ~= "string" or o.icon == "" then
                return nil, "pic_choice.options[" .. i .. "] 需要 { icon = ... }: " .. q.id
            end
            if o.scale ~= nil and (type(o.scale) ~= "number" or o.scale <= 0 or o.scale > 2) then
                return nil, "pic_choice.options[" .. i .. "].scale 需在 (0,2]: " .. q.id
            end
            -- 同一图标不同缩放（比大小题）视为不同选项
            local key = o.icon .. "|" .. tostring(o.scale or 1)
            if seen_icon[key] then
                return nil, "pic_choice 选项重复: " .. key .. " (" .. q.id .. ")"
            end
            seen_icon[key] = true
        end
        if type(q.answer) ~= "number" or q.answer < 1 or q.answer > #q.options then
            return nil, "pic_choice.answer 越界: " .. q.id
        end
    end
    return true
end

-- Discover modules from modules/ directory.
-- plugin_path: absolute path to mengmeng.koplugin
-- loader: optional custom loader (for offline tests), defaults to loadfile
function Registry.load(plugin_path, loader)
    loader = loader or loadfile
    local modules = {}
    local errors = {}
    local dir = plugin_path .. "/modules/"

    local files = {}
    local lfs_ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if not lfs_ok then
        lfs_ok, lfs = pcall(require, "lfs")
    end
    if lfs_ok and lfs and lfs.dir then
        for f in lfs.dir(dir) do
            if f:match("%.lua$") then
                files[#files + 1] = f
            end
        end
    else
        -- Fallback for offline test harnesses: inject explicit module file list.
        files = Registry._test_files or {}
    end
    table.sort(files)

    -- 跳过 macOS AppleDouble 资源派生文件（._*.lua）及隐藏文件：
    -- 它们是二进制元数据，不是 Lua 模块，误加载会报 "unexpected symbol"。
    local visible = {}
    for _, f in ipairs(files) do
        if not f:match("^%.") and f:match("%.lua$") then
            visible[#visible + 1] = f
        end
    end
    files = visible

    for _, filename in ipairs(files) do
        local chunk, err = loader(dir .. filename)
        if not chunk then
            errors[#errors + 1] = filename .. ": " .. tostring(err)
        else
            local ok, mod = pcall(chunk)
            if not ok then
                errors[#errors + 1] = filename .. ": 运行错误 " .. tostring(mod)
            else
                local valid, verr = validate(mod, filename)
                if valid then
                    if modules[mod.id] then
                        errors[#errors + 1] = filename .. ": 重复 id " .. mod.id
                    else
                        mod.order = mod.order or 100
                        modules[mod.id] = mod
                    end
                else
                    errors[#errors + 1] = verr
                end
            end
        end
    end

    local ordered = {}
    for _, m in pairs(modules) do
        ordered[#ordered + 1] = m
    end
    table.sort(ordered, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.id < b.id
    end)

    return ordered, errors
end

function Registry.getUnit(mod, unit_id)
    for _, u in ipairs(mod.units) do
        if u.id == unit_id then return u end
    end
    return nil
end

function Registry.getAllQuestions(mod, opts)
    local seen = {}
    local out = {}
    for _, u in ipairs(mod.units) do
        local ok, qs = pcall(mod.getQuestions, u.id, opts)
        if ok and type(qs) == "table" then
            for _, q in ipairs(qs) do
                local valid = Registry.validateQuestion(q)
                if valid and not seen[q.id] then
                    seen[q.id] = true
                    out[#out + 1] = q
                end
            end
        end
    end
    return out
end

function Registry.getUnitQuestions(mod, unit_id, opts)
    local ok, qs = pcall(mod.getQuestions, unit_id, opts)
    if not ok or type(qs) ~= "table" then return {} end
    local out = {}
    for _, q in ipairs(qs) do
        if Registry.validateQuestion(q) then
            out[#out + 1] = q
        end
    end
    return out
end

return Registry
