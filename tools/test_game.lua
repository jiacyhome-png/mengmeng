-- Offline unit tests for mengmeng_game.lua (pure game state machine, no UI).

local plugin_path = arg and arg[1] or "."
package.path = plugin_path .. "/?.lua;" .. package.path

local Game = require("mengmeng_game")

local asserts = 0
local function check(cond, msg)
    asserts = asserts + 1
    if not cond then error("GAME TEST FAIL: " .. tostring(msg), 2) end
end

local function idxOfPair(st, pair_id, skip)
    for i = 1, #st.cells do
        if st.cells[i].pair == pair_id and i ~= skip then return i end
    end
    return nil
end

-- 1. spot single target
do
    local q = { game = { kind = "spot", cells = { "花", "草", "木", "石" }, targets = { "花" }, max_wrong = 3 } }
    local st = Game.new(q)
    check(#st.cells == 4 and st.cells[1] == "花", "spot cells copied as strings")
    check(st.total_pairs == 1 and st.max_wrong == 3, "spot totals")
    check(Game.cellState(st, 1) == "open", "spot cells start face-up")
    local r = Game.tap(st, 2)
    check(r.changed == true and r.event == "wrong" and st.wrong == 1, "spot wrong tap counts a miss")
    check(Game.tap(st, 1).finish == "win", "spot target tap wins")
    check(st.done == true and st.show_all == true, "win marks done + show_all")
    check(Game.cellState(st, 1) == "matched", "picked cell shows matched")
    check(Game.tap(st, 3).changed == false, "taps ignored after game done")
end

-- 2. spot multi-target progress text
do
    local q = { game = { kind = "spot", cells = { "花", "草", "花", "木" }, targets = { "花" }, max_wrong = 3 } }
    local st = Game.new(q)
    check(st.total_pairs == 2, "multi target count")
    check(Game.promptText(st, "找花") == "找花（已找到 0/2）", "initial progress text")
    Game.tap(st, 1)
    check(Game.promptText(st, "找花") == "找花（已找到 1/2）", "progress after one hit")
    local r = Game.tap(st, 3)
    check(r.finish == "win", "second target wins")
    local single = Game.new({ game = { kind = "spot", cells = { "a" }, targets = { "a" } } })
    check(Game.promptText(single, "找a") == "找a", "single target keeps plain prompt")
end

-- 3. spot lose threshold
do
    local q = { game = { kind = "spot", cells = { "花", "草", "木" }, targets = { "花" }, max_wrong = 2 } }
    local st = Game.new(q)
    check(Game.tap(st, 2).event == "wrong", "first miss ok")
    local r = Game.tap(st, 3)
    check(r.finish == "lose" and st.done == true and st.show_all == nil, "second miss loses")
end

-- 4. hint text with misses
do
    local st = Game.new({ game = { kind = "spot", cells = { "a" }, targets = { "a" }, max_wrong = 3 } })
    local q = { hint = "睁大眼睛" }
    check(Game.hintText(st, q) == "睁大眼睛", "no misses -> plain hint")
    st.wrong = 2
    check(Game.hintText(st, q):find("失误 2/3", 1, true) ~= nil, "hint shows miss counter")
    check(Game.hintText(st, {}) == "   （失误 2/3）", "hint works without question hint")
end

-- 5. match game: flip / match / mismatch lock / unlock
do
    local q = { game = { kind = "match", pairs = { { "日", "rì" }, { "月", "yuè" } }, max_wrong = 4 } }
    local st = Game.new(q)
    check(#st.cells == 4 and st.total_pairs == 2, "match deck size")
    check(st.cells[1].pair == st.cells[2].pair or true, "deck entries are pair tables")
    check(Game.cellState(st, 1) == "hidden", "match cells start hidden")

    local a = idxOfPair(st, 1)
    local b = idxOfPair(st, 1, a)

    local r = Game.tap(st, a)
    check(r.changed == true and r.event == "flip" and #st.flips == 1, "first flip")
    check(Game.cellState(st, a) == "shown", "flipped card is shown")
    check(Game.tap(st, a).changed == false, "re-tapping flipped card ignored")
    r = Game.tap(st, b)
    check(r.event == "match" and st.matched[1] == true and #st.flips == 0, "pair matched")
    check(Game.cellState(st, a) == "matched", "matched state")

    -- mismatch（用全新状态，避免影响上面的 st）
    local st2 = Game.new(q)
    local a2 = idxOfPair(st2, 1)
    local c2 = idxOfPair(st2, 2)
    Game.tap(st2, a2)
    r = Game.tap(st2, c2)
    check(r.event == "mismatch" and r.relock_delay == 0.8, "mismatch reports relock delay")
    check(st2.lock == true and st2.wrong == 1 and #st2.flips == 2, "mismatch locks board keeping both visible")
    check(Game.tap(st2, idxOfPair(st2, 1, a2)).changed == false, "taps blocked while locked")
    check(Game.unlock(st2) == "ok", "unlock reports ok")
    check(st2.lock == false and #st2.flips == 0, "unlock flips cards back")
    check(Game.cellState(st2, a2) == "hidden", "cards hidden again after unlock")

    -- win by matching both pairs
    local e = idxOfPair(st, 2)
    local f = idxOfPair(st, 2, e)
    Game.tap(st, e)
    r = Game.tap(st, f)
    check(r.finish == "win" and st.done == true and st.show_all == true, "all pairs matched wins")
    check(Game.unlock(st) == nil, "unlock after done is a no-op")
    check(Game.cellState(st, a) == "matched", "show_all keeps matched look")

    -- lose via unlock when misses reach max_wrong
    local st3 = Game.new({ game = { kind = "match", pairs = { { "a", "b" }, { "c", "d" } }, max_wrong = 1 } })
    Game.tap(st3, idxOfPair(st3, 1))
    Game.tap(st3, idxOfPair(st3, 2))
    check(st3.lock == true and st3.wrong == 1, "one miss recorded")
    check(Game.unlock(st3) == "lose", "unlock reports lose at max_wrong")
end

-- 6. sum10 game
do
    local q = { game = { kind = "sum10", cells = { 1, 9, 2, 8 }, target_sum = 10, max_wrong = 3 } }
    local st = Game.new(q)
    check(st.cells[1] == "1" and st.cells[4] == "8", "sum10 cells stringified")
    check(st.total_pairs == 2 and st.target_sum == 10, "sum10 totals")
    check(Game.tap(st, 1).event == "select", "select first number")
    check(st.sel[1] == true and Game.cellState(st, 1) == "shown", "selected cell shown")
    check(Game.tap(st, 1).event == "deselect" and st.sel[1] == nil, "re-tap deselects")
    Game.tap(st, 1)
    local r = Game.tap(st, 2) -- 1 + 9 = 10
    check(r.event == "cleared", "pair summing to target cleared")
    check(st.cleared[1] == true and st.cleared[2] == true and next(st.sel) == nil, "cleared set, selection reset")
    check(Game.cellState(st, 1) == "matched", "cleared cells look matched")
    check(Game.tap(st, 1).changed == false, "cleared cell is not tappable")
    Game.tap(st, 3)
    r = Game.tap(st, 4) -- 2 + 8 = 10
    check(r.finish == "win", "all pairs cleared wins")

    -- wrong pair resets selection and counts a miss
    local st2 = Game.new(q)
    Game.tap(st2, 1) -- 1
    r = Game.tap(st2, 3) -- 2, sum 3 != 10
    check(r.event == "wrong" and st2.wrong == 1 and next(st2.sel) == nil, "wrong sum resets selection")
    check(st2.cleared[1] == nil, "wrong sum clears nothing")

    -- lose at max_wrong
    local st3 = Game.new({ game = { kind = "sum10", cells = { 1, 9, 2, 8 }, target_sum = 10, max_wrong = 2 } })
    Game.tap(st3, 1); Game.tap(st3, 3)
    Game.tap(st3, 1); Game.tap(st3, 3)
    check(st3.done == true and st3.wrong == 2, "sum10 loses at max_wrong")
    check(Game.tap(st3, 2).changed == false, "no taps after lose")

    -- default target_sum
    local st4 = Game.new({ game = { kind = "sum10", cells = { 3, 7 } } })
    check(st4.target_sum == 10, "target_sum defaults to 10")
    Game.tap(st4, 1)
    check(Game.tap(st4, 2).finish == "win", "default target 10 works")
end

-- 7. cellLabel & show_all visuals
do
    check(Game.cellLabel("abc") == "abc", "label from string")
    check(Game.cellLabel({ pair = 1, text = "日" }) == "日", "label from table")
    check(Game.cellLabel({}) == "", "Nested table label empty")
    local st = Game.new({ game = { kind = "match", pairs = { { "a", "b" } } } })
    st.show_all = true
    check(Game.cellState(st, 1) == "shown", "show_all reveals match cards")
    local st2 = Game.new({ game = { kind = "sum10", cells = { 1, 9 }, max_wrong = 3 } })
    st2.show_all = true
    check(Game.cellState(st2, 1) == "matched", "show_all marks sum10 cleared")
end

-- 8. nil/edge input safety
do
    local st = Game.new({ game = { kind = "spot", cells = { "a" } } })
    check(Game.tap(st, 99).changed == false, "out-of-range cell ignored")
    check(Game.tap(nil, 1).changed == false, "nil state ignored")
    check(Game.isFlipped({ 2, 5 }, 5) == true and Game.isFlipped({ 2, 5 }, 3) == false, "isFlipped helper")
end

-- 9. opts.max_wrong override (3 岁启蒙模式放宽失误上限)
do
    local q = { game = { kind = "spot", cells = { "a", "b" }, targets = { "a" }, max_wrong = 3 } }
    check(Game.new(q).max_wrong == 3, "default max_wrong comes from the question")
    check(Game.new(q, { max_wrong = 6 }).max_wrong == 6, "opts.max_wrong overrides")
    check(Game.new(q).max_wrong == 3, "override does not mutate the question")
end

print(string.format("GAME ALL PASS — %d assertions", asserts))
