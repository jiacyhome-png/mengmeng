-- Offline unit tests for mengmeng.koplugin (pure Lua, no KOReader runtime needed).
-- Run via: python3 tools/run_tests.py

local plugin_path = arg and arg[1] or "."
package.path = plugin_path .. "/?.lua;" .. plugin_path .. "/modules/?.lua;" .. package.path

local asserts = 0
local function check(cond, msg)
    asserts = asserts + 1
    if not cond then error("FAIL: " .. tostring(msg), 2) end
end

local Registry = require("mengmeng_registry")
local Rewards = require("mengmeng_rewards")
local SRS = require("mengmeng_srs")
local Storage = require("mengmeng_storage")

local MODULE_FILES = {
    "qimeng.lua", "shizi.lua", "pinyin.lua", "yuwen.lua", "shuxue.lua", "yingyu.lua", "game.lua",
}
Registry._test_files = MODULE_FILES

local function run()
    -- 1. Metadata
    local meta = dofile(plugin_path .. "/_meta.lua")
    check(type(meta.fullname) == "string" and meta.fullname ~= "", "meta.fullname")
    check(type(meta.version) == "string", "meta.version")
    print("[PASS] 1. Plugin metadata verified")

    -- 2. Registry discovery & contract
    local modules, errors = Registry.load(plugin_path, loadfile)
    check(#errors == 0, "registry errors: " .. table.concat(errors, "; "))
    check(#modules == #MODULE_FILES, "module count = " .. #modules)
    local expected_ids = { "qimeng", "shizi", "pinyin", "yuwen", "shuxue", "yingyu", "game" }
    for i, id in ipairs(expected_ids) do
        check(modules[i].id == id, "module order: " .. id)
    end
    print("[PASS] 2. Auto-discovery of " .. #modules .. " modules verified")

    -- 3. All questions conform to the uniform contract, IDs unique
    local seen_ids = {}
    local total_questions = 0
    local kind_counts = {}
    for _, mod in ipairs(modules) do
        local all = Registry.getAllQuestions(mod)
        check(#all > 0, mod.id .. " has questions")
        for _, q in ipairs(all) do
            check(Registry.validateQuestion(q) == true, "question contract: " .. q.id)
            check(q.id:find("^" .. mod.id .. ":"), "question id prefix: " .. q.id)
            check(not seen_ids[q.id], "duplicate question id: " .. q.id)
            seen_ids[q.id] = true
            if q.kind == "choice" then
                local seen_opt = {}
                for _, o in ipairs(q.options) do
                    check(not seen_opt[o], "duplicate option text in " .. q.id .. ": " .. tostring(o))
                    seen_opt[o] = true
                end
                check(q.options[q.answer] ~= nil, "answer points to existing option: " .. q.id)
            end
            if q.kind == "pic_choice" then
                local seen_icon = {}
                for oi, o in ipairs(q.options) do
                    check(type(o) == "table" and type(o.icon) == "string" and o.icon ~= "",
                        "pic_choice option icon: " .. q.id .. "#" .. oi)
                    if o.scale ~= nil then
                        check(type(o.scale) == "number" and o.scale > 0 and o.scale <= 2,
                            "pic_choice option scale range: " .. q.id .. "#" .. oi)
                    end
                    local okey = o.icon .. "|" .. tostring(o.scale or 1)
                    check(not seen_icon[okey], "duplicate pic_choice option: " .. q.id .. " " .. okey)
                    seen_icon[okey] = true
                end
                check(q.options[q.answer] ~= nil, "pic_choice answer in range: " .. q.id)
            end
            if q.kind == "game" then
                check(type(q.game) == "table" and type(q.game.kind) == "string", "game payload: " .. q.id)
                if q.game.kind == "match" then
                    check(#(q.game.pairs or {}) >= 2, "game pairs: " .. q.id)
                    local seen_side = {}
                    for _, p in ipairs(q.game.pairs) do
                        if q.game.pic then
                            -- 图片记忆配对：两侧是同一图标 key
                            check(p[1] == p[2], "pic match pair sides equal: " .. tostring(p[1]))
                            check(type(p[1]) == "string" and p[1] ~= "", "pic match icon key")
                        else
                            check(p[1] ~= p[2], "pair must have two distinct sides: " .. tostring(p[1]))
                            check(not seen_side[p[1]] and not seen_side[p[2]], "ambiguous duplicate pair text: " .. tostring(p[1]))
                            seen_side[p[1]] = true
                            seen_side[p[2]] = true
                        end
                    end
                else
                    check(#(q.game.cells or {}) >= 4, "game cells: " .. q.id)
                    if q.game.kind == "spot" then
                        for _, t in ipairs(q.game.targets or {}) do
                            local found_t = false
                            for _, c in ipairs(q.game.cells) do if tostring(c) == tostring(t) then found_t = true end end
                            check(found_t, "spot target present in cells: " .. q.id .. " target=" .. tostring(t))
                        end
                    end
                end
            end
            kind_counts[q.kind] = (kind_counts[q.kind] or 0) + 1
            total_questions = total_questions + 1
        end
        for _, u in ipairs(mod.units) do
            local uqs = Registry.getUnitQuestions(mod, u.id)
            check(#uqs > 0, mod.id .. "/" .. u.id .. " unit questions")
            local unit_ids = {}
            for _, q in ipairs(uqs) do
                check(not unit_ids[q.id], "duplicate id within unit " .. u.id .. ": " .. q.id)
                unit_ids[q.id] = true
            end
        end
    end
    local yuwen_qs = nil
    for _, m in ipairs(modules) do if m.id == "yuwen" then yuwen_qs = Registry.getAllQuestions(m) end end
    check(yuwen_qs ~= nil and #yuwen_qs >= 450, "yuwen expanded >= 450 questions, got " .. tostring(yuwen_qs and #yuwen_qs))
    print(string.format("[PASS] 3. %d questions verified (flashcard=%d choice=%d pic_choice=%d game=%d)",
        total_questions, kind_counts.flashcard or 0, kind_counts.choice or 0,
        kind_counts.pic_choice or 0, kind_counts.game or 0))

    -- 4. SRS engine
    local recs = {}
    local now = 1000000
    local r = SRS.recordAnswer(recs, "q1", true, now, false)
    check(r.stage == 2 and r.due_time > now, "new correct -> stage 2")
    check(SRS.classify(r, now) == "learning", "classify learning")
    local mastered = { id = "m", stage = 6, seen = 3, due_time = now + 100000 }
    check(SRS.classify(mastered, now) == "mastered", "classify mastered before due")
    check(SRS.classify(mastered, mastered.due_time + 1) == "due", "overdue mastered returns to due")
    local r2 = SRS.recordAnswer(recs, "q2", false, now, false)
    check(r2.stage == 0 and r2.lapsed == true, "wrong -> stage 0 lapsed")
    local r2b = SRS.recordAnswer(recs, "q2", true, now + 10, true)
    check(r2b.stage == 1, "recovered wrong -> stage 1")
    local s = SRS.computeStats({ { id = "q1" }, { id = "q2" } }, recs, now)
    check(s.total == 2 and s.seen_count == 2 and s.weak_count == 1, "computeStats")

    local items = { { id = "a" }, { id = "b" }, { id = "c" } }
    local queue = SRS.buildQueue(items, {}, { mode = "unit", now = now })
    check(#queue == 3, "buildQueue unit")
    local session = SRS.Session.new{ title = "test", records = {}, queue = queue }
    local res = session:answer(false, now)
    check(res.scheduled_retry == true, "session schedules retry on miss")
    check(session:canUndo(), "undo available")
    check(session:undo() == true, "undo restores")
    check(session:progress().current == 1, "undo restores index")
    print("[PASS] 4. Ebbinghaus SRS & session state machine verified")

    -- 5. Storage encode/decode & crash-safe writes
    local text = Storage.encode(recs, "shizi")
    check(Storage.decode(text, "shizi").q1.stage == 2, "storage encode/decode")
    check(Storage.decode(text, "pinyin").q1 == nil, "storage mode isolation")
    check(Storage.decode("garbage", "shizi") == nil, "storage rejects corrupt text")
    local path = os.tmpname()
    local store = Storage.new(path, nil, nil)
    local loaded, recovered = store:load("shizi")
    check(type(loaded) == "table" and recovered == false, "first load empty")
    check(store:save(recs, "shizi") == true, "first save")
    local loaded2 = store:load("shizi")
    check(loaded2.q1.stage == 2, "save/load roundtrip")
    recs.q1.stage = 3
    check(store:save(recs, "shizi") == true, "second save")
    local bak = io.open(path .. ".bak", "rb")
    check(bak ~= nil, "backup file created on second save")
    if bak then
        local bak_text = bak:read("*a")
        bak:close()
        check(Storage.decode(bak_text, "shizi").q1.stage == 2, "backup holds previous good state")
    end
    os.remove(path); os.remove(path .. ".bak")
    print("[PASS] 5. Atomic TSV storage & .bak recovery verified")

    -- 6. Spot-check module content correctness
    local function mod_by_id(modules_list, id)
        for _, m in ipairs(modules_list) do
            if m.id == id then return m end
        end
        return nil
    end
    local shizi = Registry.getUnitQuestions(mod_by_id(modules, "shizi"), "nature")
    check(shizi[1].visual and shizi[1].visual.grid == true, "shizi grid visual")
    local qimeng_mod = mod_by_id(modules, "qimeng")
    check(qimeng_mod ~= nil, "qimeng module loaded")
    local qm_count = Registry.getUnitQuestions(qimeng_mod, "count")
    check(#qm_count == 8, "qimeng count unit has 8 questions")
    local qm_ans_ok = true
    for _, q in ipairs(qm_count) do
        local o = q.options[q.answer]
        if not (o and o.icon == q.visual_icon) then qm_ans_ok = false end
    end
    check(qm_ans_ok, "qimeng count answer matches visual_icon dots")

    local function find_q(qs, id)
        for _, q in ipairs(qs) do
            if q.id == id then return q end
        end
        return nil
    end
    local qm_sh = Registry.getUnitQuestions(qimeng_mod, "shadows")
    check(#qm_sh == 8, "qimeng shadows unit has 8 questions")
    for _, q in ipairs(qm_sh) do
        check(type(q.visual_icon) == "string" and q.visual_icon:find("^shadow_") ~= nil,
            "shadow question visual_icon is shadow_*: " .. q.id)
        check(q.options[q.answer] ~= nil, "shadow answer in range: " .. q.id)
    end
    local qm_cmp = Registry.getUnitQuestions(qimeng_mod, "compare")
    check(#qm_cmp == 8, "qimeng compare unit has 8 questions")
    local c1 = find_q(qm_cmp, "qimeng:compare:1")
    check(c1 and c1.options[c1.answer].label == "大" and c1.options[c1.answer].scale == 1.0,
        "compare:1 asks for the big apple (scale 1.0)")
    local c3 = find_q(qm_cmp, "qimeng:compare:3")
    check(c3 and c3.options[c3.answer].label == "小" and c3.options[c3.answer].scale == 0.45,
        "compare:3 asks for the small orange (scale 0.45)")
    local c5 = find_q(qm_cmp, "qimeng:compare:5")
    check(c5 and c5.options[c5.answer].label == "长" and c5.options[c5.answer].icon == "long",
        "compare:5 asks for the long bar")
    local c8 = find_q(qm_cmp, "qimeng:compare:8")
    check(c8 and c8.options[c8.answer].label == "矮" and c8.options[c8.answer].icon == "low",
        "compare:8 asks for the short pillar")
    local qm_find = Registry.getUnitQuestions(qimeng_mod, "find")
    check(#qm_find == 5, "qimeng find unit has 5 questions")
    for _, q in ipairs(qm_find) do
        check(q.kind == "game" and q.game and q.game.kind == "spot" and q.game.pic == true,
            "find question is a picture spot game: " .. q.id)
        local cnt = 0
        for _, c in ipairs(q.game.cells) do
            if tostring(c) == tostring(q.game.targets[1]) then cnt = cnt + 1 end
        end
        check(cnt >= 2, "find game has at least 2 target cells: " .. q.id)
    end
    local f1 = find_q(qm_find, "qimeng:find:1")
    local cat_n = 0
    for _, c in ipairs(f1.game.cells) do if c == "cat" then cat_n = cat_n + 1 end end
    check(cat_n == 3, "find:1 has exactly 3 cat cells")

    local qm_cb = Registry.getUnitQuestions(qimeng_mod, "count_big")
    check(#qm_cb == 8, "qimeng count_big unit has 8 questions")
    for _, q in ipairs(qm_cb) do
        local n = tonumber((tostring(q.visual_icon):gsub("^n", "")))
        check(n and n >= 6 and n <= 10, "count_big uses dot cards 6..10: " .. q.id)
        check(q.options[q.answer].icon == q.visual_icon, "count_big answer matches dots: " .. q.id)
    end
    local qm_mp = Registry.getUnitQuestions(qimeng_mod, "match_pic")
    check(#qm_mp == 5, "qimeng match_pic unit has 5 questions")
    for _, q in ipairs(qm_mp) do
        check(q.game and q.game.kind == "match" and q.game.pic == true,
            "match_pic is a picture match: " .. q.id)
        check(#q.game.pairs == 3, "match_pic has 3 pairs: " .. q.id)
        for _, p in ipairs(q.game.pairs) do
            check(p[1] == p[2], "match_pic pair sides equal: " .. tostring(p[1]))
        end
    end
    local qm_dp = Registry.getUnitQuestions(qimeng_mod, "diff_pic")
    check(#qm_dp == 5, "qimeng diff_pic unit has 5 questions")
    for _, q in ipairs(qm_dp) do
        check(q.game and q.game.kind == "spot" and q.game.pic == true,
            "diff_pic is a picture spot game: " .. q.id)
        local diff_n = 0
        for _, c in ipairs(q.game.cells) do
            if c == q.game.targets[1] then diff_n = diff_n + 1 end
        end
        check(diff_n == 1, "diff_pic has exactly one different cell: " .. q.id)
    end

    local yingyu_mod = mod_by_id(modules, "yingyu")
    local yy_listen = Registry.getUnitQuestions(yingyu_mod, "listen")
    check(#yy_listen == 29, "yingyu listen unit has 29 questions, got " .. #yy_listen)
    for _, q in ipairs(yy_listen) do
        check(q.kind == "pic_choice" and q.audio and q.audio:find("^yingyu_") ~= nil,
            "yingyu listen is pic_choice with word audio: " .. q.id)
        check(q.options[q.answer] ~= nil, "yingyu listen answer in range: " .. q.id)
    end
    local math_qs = Registry.getUnitQuestions(mod_by_id(modules, "shuxue"), "add")
    check(#math_qs == 45, "10以内加法 45 题")
    local found_sum = false
    for _, q in ipairs(math_qs) do
        if q.id == "shuxue:add:3+4" then
            found_sum = true
            check(q.options[q.answer] == "7", "3+4=7")
        end
    end
    check(found_sum, "stable math id")
    print("[PASS] 6. Module content spot checks verified")

    -- 7. Reward engine
    local st = Rewards.newState()
    check(Rewards.titleFor(0) == "启蒙小豆芽", "initial title")
    for i = 1, 5 do
        local r = Rewards.recordAnswer(st, true)
        check(r.combo == i, "combo " .. i)
        if i == 3 or i == 5 then
            check(r.message:find("连对"), "combo milestone praise at " .. i)
        end
    end
    local rw = Rewards.recordAnswer(st, false)
    check(rw.stars_gained == 0 and st.combo == 0 and st.stars == 5, "wrong resets combo")
    st.stars = 100
    check(Rewards.titleFor(st.stars) == "小小院士", "title unlock")
    print("[PASS] 7. Star / combo / title reward engine verified")

    -- 8. Rewards transaction API + Paths config
    local tx_state = Rewards.newState()
    local r1, tx = Rewards.applyAnswer(tx_state, true)
    check(r1.stars_gained >= 1 and tx_state.stars == r1.stars, "applyAnswer awards stars")
    check(type(tx) == "table" and tx.before ~= nil and tx.after ~= nil, "applyAnswer returns tx token")
    check(Rewards.rollback(tx_state, tx) == true, "rollback succeeds")
    check(tx_state.stars == 0 and tx_state.combo == 0 and tx_state.total_right == 0,
        "rollback restores full snapshot")
    check(Rewards.rollback(tx_state, nil) == false, "rollback rejects nil tx")
    check(Rewards.rollback(tx_state, {}) == false, "rollback rejects tx without snapshot")

    local Paths = require("mengmeng_paths")
    Paths.setRoot("/mnt/us/extensions/mengmeng.koplugin")
    check(Paths.root() == "/mnt/us/extensions/mengmeng.koplugin", "Paths.root")
    check(Paths.images() == "/mnt/us/extensions/mengmeng.koplugin/images", "Paths.images")
    check(Paths.audio() == "/mnt/us/extensions/mengmeng.koplugin/audio", "Paths.audio")
    Paths.setRoot(nil)
    check(Paths.images() == nil and Paths.audio() == nil, "Paths cleared")
    print("[PASS] 8. Rewards transaction & Paths config verified")

    -- 9. Audio assets: every question.audio resolves to a real mp3; no answer leaks
    local audio_refs, audio_keys = 0, {}
    local leak = false
    for _, mod in ipairs(modules) do
        for _, u in ipairs(mod.units) do
            for _, q in ipairs(Registry.getUnitQuestions(mod, u.id)) do
                if mod.id == "yingyu" and q.audio and q.id:find(":en$") then leak = true end
                if q.audio then
                    audio_refs = audio_refs + 1
                    audio_keys[q.audio] = true
                    local path = plugin_path .. "/audio/" .. q.audio .. ".mp3"
                    local f = io.open(path, "rb")
                    check(f ~= nil, "missing audio file: " .. tostring(q.audio))
                    if f then
                        local head = f:read(4)
                        f:seek("end")
                        local size = f:seek()
                        f:close()
                        local b1 = head and string.byte(head, 1)
                        local b2 = head and string.byte(head, 2)
                        local ok = head and (head:sub(1, 3) == "ID3"
                            or (b1 == 0xFF and b2 ~= nil and b2 >= 0xE0))
                        check(ok == true, "invalid mp3 header: " .. tostring(q.audio))
                        check(size and size > 800, "audio too small: " .. tostring(q.audio))
                    end
                end
            end
        end
    end
    local unique_audio = 0
    for _ in pairs(audio_keys) do unique_audio = unique_audio + 1 end
    check(audio_refs >= 224 and unique_audio >= 220,
        string.format("audio coverage: %d refs / %d unique keys", audio_refs, unique_audio))
    check(leak == false, "yingyu :en questions must not carry audio (would reveal the answer)")
    print(string.format("[PASS] 9. Audio assets verified (%d refs / %d unique mp3)", audio_refs, unique_audio))

    print(string.format("ALL PASS — %d assertions", asserts))
end

run()
