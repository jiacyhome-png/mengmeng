-- 英语模块：字母、动物、水果、颜色、数字（中英互译选择题）
-- 扩展：往 UNITS 的 items 里追加 { english, chinese } 即可。

local UNITS = {
    {
        id = "letters", title = "字母大小写",
        kind = "case",
        items = {
            { "A", "a" }, { "B", "b" }, { "C", "c" }, { "D", "d" }, { "E", "e" },
            { "F", "f" }, { "G", "g" }, { "H", "h" }, { "I", "i" }, { "J", "j" },
            { "K", "k" }, { "L", "l" }, { "M", "m" }, { "N", "n" }, { "O", "o" },
            { "P", "p" }, { "Q", "q" }, { "R", "r" }, { "S", "s" }, { "T", "t" },
            { "U", "u" }, { "V", "v" }, { "W", "w" }, { "X", "x" }, { "Y", "y" }, { "Z", "z" },
        },
    },
    {
        id = "animals", title = "动物 Animals",
        items = {
            { "cat", "猫" }, { "dog", "狗" }, { "bird", "鸟" }, { "fish", "鱼" },
            { "duck", "鸭子" }, { "pig", "猪" }, { "cow", "牛" }, { "horse", "马" },
            { "rabbit", "兔子" }, { "monkey", "猴子" }, { "tiger", "老虎" }, { "elephant", "大象" },
        },
    },
    {
        id = "fruits", title = "水果 Fruits",
        items = {
            { "apple", "苹果" }, { "banana", "香蕉" }, { "orange", "橙子" }, { "pear", "梨" },
            { "grape", "葡萄" }, { "peach", "桃子" }, { "lemon", "柠檬" }, { "melon", "瓜" },
        },
    },
    {
        id = "colors", title = "颜色 Colors",
        items = {
            { "red", "红色" }, { "blue", "蓝色" }, { "yellow", "黄色" }, { "green", "绿色" },
            { "black", "黑色" }, { "white", "白色" }, { "pink", "粉色" }, { "purple", "紫色" },
        },
    },
    {
        id = "numbers", title = "数字 Numbers",
        items = {
            { "one", "1" }, { "two", "2" }, { "three", "3" }, { "four", "4" }, { "five", "5" },
            { "six", "6" }, { "seven", "7" }, { "eight", "8" }, { "nine", "9" }, { "ten", "10" },
        },
    },
}

local function pickOptions(items, idx, extractor, correct_value, seed)
    local opts = { correct_value }
    local step = 2
    while #opts < 3 and step < #items * 2 do
        local cand_idx = ((idx + step - 1) % #items) + 1
        local cand = extractor(items[cand_idx])
        local dup = false
        for _, o in ipairs(opts) do if o == cand then dup = true end end
        if not dup then opts[#opts + 1] = cand end
        step = step + 1
    end
    local rot = (seed % 3)
    if rot > 0 then
        local tmp = opts
        opts = {}
        for i = 1, #tmp do opts[((i + rot - 1) % #tmp) + 1] = tmp[i] end
    end
    local answer = 1
    for i, o in ipairs(opts) do if o == correct_value then answer = i end end
    return opts, answer
end

local function buildQuestions(unit_id)
    local qs = {}
    for _, u in ipairs(UNITS) do
        if unit_id == nil or unit_id == "all" or unit_id == u.id then
            for i, entry in ipairs(u.items) do
                local en, cn = entry[1], entry[2]
                if u.kind == "case" then
                    local opts, ans = pickOptions(u.items, i, function(x) return x[2] end, en:lower(), i)
                    qs[#qs + 1] = {
                        id = "yingyu:letters:" .. en,
                        kind = "choice",
                        prompt = "小写字母是？  " .. en,
                        options = opts,
                        answer = ans,
                        explain = en .. " → " .. en:lower(),
                    }
                else
                    if i % 2 == 1 then
                        local opts, ans = pickOptions(u.items, i, function(x) return x[2] end, cn, i)
                        qs[#qs + 1] = {
                            id = "yingyu:" .. u.id .. ":" .. en .. ":cn",
                            kind = "choice",
                            prompt = "「" .. en .. "」的中文意思是？",
                            hint = "读一读，选一选",
                            options = opts,
                            answer = ans,
                            explain = en .. " = " .. cn,
                        }
                    else
                        local opts, ans = pickOptions(u.items, i, function(x) return x[1] end, en, i)
                        qs[#qs + 1] = {
                            id = "yingyu:" .. u.id .. ":" .. en .. ":en",
                            kind = "choice",
                            prompt = "「" .. cn .. "」的英文是？",
                            hint = "选一选对应的单词",
                            options = opts,
                            answer = ans,
                            explain = cn .. " = " .. en,
                        }
                    end
                end
            end
        end
    end
    return qs
end

return {
    id = "yingyu",
    name = "英语",
    badge = "A",
    desc = "字母单词与中英互译",
    order = 50,
    units = (function()
        local out = {}
        for _, u in ipairs(UNITS) do out[#out + 1] = { id = u.id, title = u.title } end
        return out
    end)(),
    getQuestions = function(unit_id) return buildQuestions(unit_id) end,
}
