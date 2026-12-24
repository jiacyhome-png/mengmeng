-- 英语模块：字母、动物、水果、颜色、数字（中英互译选择题）
-- 扩展：往 UNITS 的 items 里追加 { english, chinese } 即可。

local UNITS = {
    {
        id = "letters", title = "第1关 · 字母大小写",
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
        id = "animals", title = "第2关 · 动物 Animals",
        items = {
            { "cat", "猫" }, { "dog", "狗" }, { "bird", "鸟" }, { "fish", "鱼" },
            { "duck", "鸭子" }, { "pig", "猪" }, { "cow", "牛" }, { "horse", "马" },
            { "rabbit", "兔子" }, { "monkey", "猴子" }, { "tiger", "老虎" }, { "elephant", "大象" },
        },
    },
    {
        id = "fruits", title = "第3关 · 水果 Fruits",
        items = {
            { "apple", "苹果" }, { "banana", "香蕉" }, { "orange", "橙子" }, { "pear", "梨" },
            { "grape", "葡萄" }, { "peach", "桃子" }, { "lemon", "柠檬" }, { "melon", "瓜" },
        },
    },
    {
        id = "colors", title = "第4关 · 颜色 Colors",
        items = {
            { "red", "红色" }, { "blue", "蓝色" }, { "yellow", "黄色" }, { "green", "绿色" },
            { "black", "黑色" }, { "white", "白色" }, { "pink", "粉色" }, { "purple", "紫色" },
        },
    },
    {
        id = "numbers", title = "第5关 · 数字 Numbers",
        items = {
            { "one", "1" }, { "two", "2" }, { "three", "3" }, { "four", "4" }, { "five", "5" },
            { "six", "6" }, { "seven", "7" }, { "eight", "8" }, { "nine", "9" }, { "ten", "10" },
        },
    },
    {
        id = "body", title = "第6关 · 身体 Body",
        items = {
            { "head", "头" }, { "eye", "眼睛" }, { "ear", "耳朵" }, { "nose", "鼻子" },
            { "mouth", "嘴巴" }, { "hand", "手" }, { "foot", "脚" }, { "hair", "头发" },
            { "face", "脸" }, { "arm", "手臂" }, { "leg", "腿" }, { "tooth", "牙齿" },
        },
    },
    {
        id = "family", title = "第7关 · 家人 Family",
        items = {
            { "dad", "爸爸" }, { "mum", "妈妈" }, { "grandpa", "爷爷" }, { "grandma", "奶奶" },
            { "brother", "哥哥/弟弟" }, { "sister", "姐姐/妹妹" }, { "baby", "宝宝" }, { "friend", "朋友" },
        },
    },
    {
        id = "greetings", title = "第8关 · 问候与动作",
        items = {
            { "hello", "你好" }, { "bye", "再见" }, { "thanks", "谢谢" }, { "sorry", "对不起" },
            { "yes", "是的" }, { "no", "不是" }, { "run", "跑" }, { "jump", "跳" },
            { "walk", "走" }, { "sing", "唱歌" }, { "dance", "跳舞" }, { "read", "读书" },
        },
    },
    {
        id = "food", title = "第9关 · 美食与饮品 Food",
        items = {
            { "rice", "米饭" },
            { "bread", "面包" },
            { "milk", "牛奶" },
            { "egg", "鸡蛋" },
            { "water", "水" },
            { "juice", "果汁" },
            { "cake", "蛋糕" },
            { "noodles", "面条" },
            { "candy", "糖果" },
            { "cookie", "饼干" },
            { "tea", "茶" },
            { "cheese", "奶酪" },
            { "soup", "汤" },
            { "honey", "蜂蜜" },
        },
    },
    {
        id = "traffic", title = "第10关 · 交通工具 Vehicles",
        items = {
            { "car", "小汽车" },
            { "bus", "公交车" },
            { "bike", "自行车" },
            { "train", "火车" },
            { "plane", "飞机" },
            { "boat", "小船" },
            { "ship", "轮船" },
            { "subway", "地铁" },
            { "taxi", "出租车" },
            { "rocket", "火箭" },
            { "truck", "卡车" },
            { "scooter", "滑板车" },
        },
    }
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
    local rot = (seed % #opts)
    if rot > 0 then
        local tmp = opts
        opts = {}
        for i = 1, #tmp do opts[((i + rot - 1) % #tmp) + 1] = tmp[i] end
    end
    local answer = 1
    for i, o in ipairs(opts) do if o == correct_value then answer = i end end
    return opts, answer
end

-- 卡通图标：仅挂在「中文→英文」题上（看图选词），英文题干题不配图以免泄答。
-- 朗读音频：仅挂在「英文题干」题上（读一遍英文单词，帮助对照）；中文题干题不读音，
-- 否则相当于直接把答案读出来。
local EN_ICONS = {
    cat = "cat", dog = "dog", bird = "bird", fish = "fish", duck = "duck",
    pig = "pig", cow = "cow", horse = "horse", rabbit = "rabbit",
    monkey = "monkey", tiger = "tiger", elephant = "elephant",
    apple = "apple", banana = "banana", orange = "orange", pear = "pear",
    grape = "grape", peach = "peach", lemon = "lemon", melon = "melon",
    one = "n1", two = "n2", three = "n3", four = "n4", five = "n5",
    six = "n6", seven = "n7", eight = "n8", nine = "n9", ten = "n10",
    head = "head", eye = "eye", ear = "ear", nose = "nose", mouth = "mouth",
    hand = "hand", foot = "foot", hair = "hair", face = "smile",
    arm = "arm", leg = "leg", tooth = "tooth",
    dad = "dad", mum = "mom", grandpa = "grandpa", grandma = "grandma",
    brother = "brother", sister = "sister", baby = "baby", friend = "friend",
    hello = "wave", bye = "wave", thanks = "thank", sorry = "sad",
    yes = "check", no = "cross", run = "run", jump = "jump_rope",
    walk = "walk", sing = "music", dance = "dance", read = "book",
    rice = "bowl", bread = "bread", milk = "milk", egg = "egg",
    water = "water_glass", juice = "juice", cake = "cake", noodles = "noodles",
    candy = "candy", cookie = "cookie", tea = "tea", cheese = "cheese",
    soup = "soup", honey = "honey",
    car = "car", bus = "bus", bike = "bike", train = "train", plane = "plane",
    boat = "boat", ship = "ship", subway = "subway", taxi = "taxi",
    rocket = "rocket", truck = "truck", scooter = "scooter",
}
local UNIT_ICONS = {
    letters = "abc_blocks", animals = "paw", fruits = "apple", colors = "rainbow",
    numbers = "tenframe", body = "smile", family = "house", greetings = "thank",
    food = "bowl", traffic = "car", listen = "speaker",
}

-- 听音选图（3 岁启蒙）：播放英文单词（复用 yingyu_<word>.mp3），从 3 张图片里点出听到的
local LISTEN_SPECS = {
    { unit = "animals", count = 8 },
    { unit = "fruits", count = 8 },
    { unit = "numbers", count = 5 },
    { unit = "traffic", count = 8 },
}

local function find_unit(id)
    for _, u in ipairs(UNITS) do
        if u.id == id then return u end
    end
    return nil
end

local function buildListenQuestions()
    local qs = {}
    for _, spec in ipairs(LISTEN_SPECS) do
        local u = find_unit(spec.unit)
        if u then
            for i = 1, math.min(spec.count, #u.items) do
                local en, cn = u.items[i][1], u.items[i][2]
                local icon = EN_ICONS[en]
                if icon then
                    local opts = { { icon = icon, label = cn } }
                    local step = 1
                    while #opts < 3 and step <= #u.items * 2 do
                        local j = ((i - 1 + step) % #u.items) + 1
                        local en2, cn2 = u.items[j][1], u.items[j][2]
                        local ic2 = EN_ICONS[en2]
                        if j ~= i and ic2 then
                            local dup = false
                            for _, o in ipairs(opts) do
                                if o.icon == ic2 then dup = true end
                            end
                            if not dup then opts[#opts + 1] = { icon = ic2, label = cn2 } end
                        end
                        step = step + 1
                    end
                    local pos = ((i - 1) % #opts) + 1
                    if pos > 1 then
                        local t = table.remove(opts, 1)
                        table.insert(opts, pos, t)
                    end
                    local answer = 1
                    for oi, o in ipairs(opts) do
                        if o.icon == icon then answer = oi end
                    end
                    qs[#qs + 1] = {
                        id = "yingyu:listen:" .. spec.unit .. ":" .. en,
                        kind = "pic_choice",
                        prompt = "听一听，点出听到的图片",
                        hint = "听清楚单词，再选图片",
                        audio = "yingyu_" .. en, -- 播放英文单词（已有音频），听音选图
                        explain = en .. " = " .. cn,
                        options = opts,
                        answer = answer,
                    }
                end
            end
        end
    end
    return qs
end

local function buildQuestions(unit_id)
    local qs = {}
    if unit_id == nil or unit_id == "all" or unit_id == "listen" then
        for _, q in ipairs(buildListenQuestions()) do qs[#qs + 1] = q end
    end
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
                            audio = "yingyu_" .. en, -- 读英文单词（题干已显示拼写，不泄答）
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
                            icon = EN_ICONS[en],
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
    icon = "abc_blocks",
    desc = "字母单词与中英互译",
    order = 50,
    units = (function()
        local out = {}
        for _, u in ipairs(UNITS) do out[#out + 1] = { id = u.id, title = u.title, icon = UNIT_ICONS[u.id] } end
        out[#out + 1] = { id = "listen", title = "第11关 · 听一听找图片", icon = UNIT_ICONS.listen }
        return out
    end)(),
    getQuestions = function(unit_id) return buildQuestions(unit_id) end,
}
