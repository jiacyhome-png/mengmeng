-- Star / combo / title reward engine for mengmeng.koplugin.
-- Pure Lua (no UI dependencies) so it can be unit-tested offline.

local Rewards = {}

Rewards.PRAISE = {
    "太棒啦！",
    "答对啦，真厉害！",
    "小脑袋转得真快！",
    "又进步一点点！",
    "给你一颗小星星！",
    "做得好，继续加油！",
    "哇，全对的样子真神气！",
}

Rewards.ENCOURAGE = {
    "没关系，再来一次就记住啦！",
    "再想想，你可以的！",
    "慢慢来，多练一次更牢固！",
    "错一次也没关系，勇敢试一试！",
}

Rewards.COMBO_PRAISE = {
    [3] = "连对 3 题，小宇宙爆发！",
    [5] = "连对 5 题，势不可挡！",
    [10] = "连对 10 题，超级小学霸！",
    [20] = "连对 20 题，无人能挡！",
}

Rewards.TITLES = {
    { min = 0,   name = "启蒙小豆芽" },
    { min = 10,  name = "识字小能手" },
    { min = 30,  name = "聪明小博士" },
    { min = 60,  name = "学习小达人" },
    { min = 100, name = "小小院士" },
    { min = 200, name = "知识小星星" },
}

function Rewards.newState()
    return {
        stars = 0,
        combo = 0,
        best_combo = 0,
        total_right = 0,
        total_wrong = 0,
    }
end

-- Snapshot / restore so an uncommitted answer can be rolled back by "撤销"
-- without letting a child farm stars by answering the same card repeatedly.
function Rewards.snapshot(state)
    state = state or Rewards.newState()
    return {
        stars = state.stars or 0,
        combo = state.combo or 0,
        best_combo = state.best_combo or 0,
        total_right = state.total_right or 0,
        total_wrong = state.total_wrong or 0,
    }
end

function Rewards.restore(state, snap)
    if not state or not snap then return state end
    state.stars = snap.stars or 0
    state.combo = snap.combo or 0
    state.best_combo = snap.best_combo or 0
    state.total_right = snap.total_right or 0
    state.total_wrong = snap.total_wrong or 0
    return state
end

function Rewards.titleFor(stars)
    local title = Rewards.TITLES[1].name
    for _, t in ipairs(Rewards.TITLES) do
        if (stars or 0) >= t.min then title = t.name end
    end
    return title
end

-- Pick a deterministic-but-varied message (varies with answer count).
function Rewards.pickMessage(pool, seed)
    if type(pool) ~= "table" or #pool == 0 then return "" end
    return pool[(math.abs(math.floor(seed or 0)) % #pool) + 1]
end

-- Update reward state after an answer; returns feedback details.
function Rewards.recordAnswer(state, is_correct)
    state = state or Rewards.newState()
    local n = (state.total_right or 0) + (state.total_wrong or 0) + 1
    local stars_gained = 0
    local combo_praise = nil
    if is_correct then
        state.total_right = (state.total_right or 0) + 1
        state.combo = (state.combo or 0) + 1
        state.best_combo = math.max(state.best_combo or 0, state.combo)
        stars_gained = 1 + math.min(2, math.floor((state.combo - 1) / 5))
        state.stars = (state.stars or 0) + stars_gained
        combo_praise = Rewards.COMBO_PRAISE[state.combo]
    else
        state.total_wrong = (state.total_wrong or 0) + 1
        state.combo = 0
    end
    local msg = is_correct
        and Rewards.pickMessage(Rewards.PRAISE, n)
        or Rewards.pickMessage(Rewards.ENCOURAGE, n)
    if combo_praise then msg = msg .. "\n" .. combo_praise end
    return {
        stars_gained = stars_gained,
        stars = state.stars,
        combo = state.combo,
        title = Rewards.titleFor(state.stars),
        message = msg,
    }
end

-- 事务化记分：内部完成"先快照再记分"，返回 reward 与 tx 令牌；
-- 未提交的答案被"撤销"时用 Rewards.rollback(state, tx) 回滚，
-- 这样 UI 层不再自己拼 snapshot/restore 协议（奖励规则内聚在本模块）。
function Rewards.applyAnswer(state, is_known)
    local tx = { before = Rewards.snapshot(state) }
    local reward = Rewards.recordAnswer(state, is_known)
    tx.after = Rewards.snapshot(state)
    return reward, tx
end

-- 回滚一次 Rewards.applyAnswer 的效果；成功返回 true。
function Rewards.rollback(state, tx)
    if not state or type(tx) ~= "table" or not tx.before then return false end
    Rewards.restore(state, tx.before)
    return true
end

return Rewards
