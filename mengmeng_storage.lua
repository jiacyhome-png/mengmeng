-- Crash-safe atomic TSV storage for mengmeng.koplugin.
-- Keeps learning progress outside the plugin folder so upgrades preserve data.
local MengmengStorage = {}
MengmengStorage.__index = MengmengStorage

local HEADER = "# mengmeng_progress v1"

function MengmengStorage.new(path, sync_file, sync_dir)
    return setmetatable({
        path = path,
        sync_file = sync_file,
        sync_dir = sync_dir,
        last_good = nil,
        loaded = false,
    }, MengmengStorage)
end

function MengmengStorage.encode(records, mode)
    mode = mode or "default"
    local keys = {}
    for id in pairs(records) do
        keys[#keys + 1] = id
    end
    table.sort(keys)

    local lines = { HEADER }
    for _, id in ipairs(keys) do
        local r = records[id]
        if r and type(id) == "string" and id ~= "" then
            lines[#lines + 1] = string.format(
                "%s\t%s\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d",
                mode,
                id,
                tonumber(r.stage) or 0,
                tonumber(r.seen) or 0,
                tonumber(r.know) or 0,
                tonumber(r.unknow) or 0,
                tonumber(r.streak) or 0,
                r.lapsed and 1 or 0,
                tonumber(r.last_time) or 0,
                tonumber(r.due_time) or 0
            )
        end
    end
    return table.concat(lines, "\n") .. "\n"
end

function MengmengStorage.decode(text, target_mode)
    if type(text) ~= "string" then
        return nil
    end
    target_mode = target_mode or "default"
    local records = {}
    local saw_header = false

    for line in (text .. "\n"):gmatch("(.-)\r?\n") do
        if line == "" then
            -- ignore empty lines
        elseif not saw_header then
            if line ~= HEADER then
                return nil
            end
            saw_header = true
        elseif line:sub(1, 1) ~= "#" then
            local mode, id, stage, seen, know, unknow, streak, lapsed, last_time, due_time =
                line:match("^([^\t]+)\t([^\t]+)\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)\t([01])\t(%-?%d+)\t(%-?%d+)$")
            if not mode then
                return nil
            end
            if mode == target_mode then
                records[id] = {
                    id = id,
                    stage = tonumber(stage),
                    seen = tonumber(seen),
                    know = tonumber(know),
                    unknow = tonumber(unknow),
                    streak = tonumber(streak),
                    lapsed = (lapsed == "1"),
                    last_time = tonumber(last_time),
                    due_time = tonumber(due_time),
                }
            end
        end
    end

    if not saw_header then
        return nil
    end
    return records
end

function MengmengStorage:_readFile(path)
    local f, err, code = io.open(path, "rb")
    if not f then
        return nil, err, code
    end
    local content, read_err = f:read(4194304) -- 4 MiB ceiling
    f:close()
    if not content and read_err then
        return nil, read_err
    end
    return content or ""
end

function MengmengStorage:load(mode)
    self.last_good = nil
    self.loaded = false

    local main_text, main_err, main_code = self:_readFile(self.path)
    local records = main_text and MengmengStorage.decode(main_text, mode)
    if records then
        self.last_good = main_text
        self.loaded = true
        return records, false
    end

    local bak_text, bak_err, bak_code = self:_readFile(self.path .. ".bak")
    records = bak_text and MengmengStorage.decode(bak_text, mode)
    if records then
        self.last_good = bak_text
        self.loaded = true
        return records, true
    end

    if main_text == nil and (main_code == 2 or main_code == nil)
        and bak_text == nil and (bak_code == 2 or bak_code == nil) then
        -- First run: no data file yet.
        self.loaded = true
        return {}, false
    end

    return nil, "读取学习进度失败，原文件已保留。\n" .. tostring(main_err or bak_err or "数据文件格式损坏")
end

function MengmengStorage:_atomicWrite(path, text)
    local tmp = path .. ".tmp"
    local f, err = io.open(tmp, "wb")
    if not f then
        return nil, err
    end
    local ok_w, w_err = f:write(text)
    if not ok_w then
        f:close()
        os.remove(tmp)
        return nil, w_err
    end
    local ok_f, f_err = f:flush()
    if not ok_f then
        f:close()
        os.remove(tmp)
        return nil, f_err
    end
    if self.sync_file then
        local ok_s, s_err = pcall(self.sync_file, f)
        if not ok_s then
            f:close()
            os.remove(tmp)
            return nil, s_err
        end
    end
    local ok_c, c_err = f:close()
    if not ok_c then
        os.remove(tmp)
        return nil, c_err
    end
    -- On Windows os.rename fails if destination exists; on Linux/Kindle it is atomic.
    local ok_r, r_err = os.rename(tmp, path)
    if not ok_r then
        os.remove(path)
        ok_r, r_err = os.rename(tmp, path)
    end
    if not ok_r then
        os.remove(tmp)
        return nil, r_err
    end
    if self.sync_dir then
        pcall(self.sync_dir, path)
    end
    return true
end

function MengmengStorage:save(records, mode)
    if not self.loaded then
        return nil, "进度未完成读取，已阻止覆盖保存。"
    end
    local text = MengmengStorage.encode(records, mode)
    if not MengmengStorage.decode(text, mode) then
        return nil, "学习进度校验失败。"
    end
    if self.last_good then
        local ok_b, b_err = self:_atomicWrite(self.path .. ".bak", self.last_good)
        if not ok_b then
            return nil, b_err
        end
    end
    local ok, err = self:_atomicWrite(self.path, text)
    if not ok then
        return nil, err
    end
    self.last_good = text
    return true
end

return MengmengStorage
