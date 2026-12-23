#!/usr/bin/env python3
"""Scaffold a new mengmeng.koplugin module.

Usage:
    python3 tools/new_module.py <id> <中文名称> <单字徽章> <一句话描述>

Example:
    python3 tools/new_module.py guoxue 国学 国 三字经与弟子规

Then edit modules/<id>.lua and fill in units / getQuestions.
No other file needs to be touched: registry, home card, SRS and progress
storage are all automatic.
"""
import os
import sys

TEMPLATE = '''-- {name}模块：{desc}
-- 扩展题库：往 UNITS 里追加单元与题目即可，id 需跨会话稳定。

local UNITS = {{
    {{
        id = "u1", title = "第一组",
        items = {{
            {{ "示例题", {{ "选项A", "选项B", "选项C" }}, 1, "答对后的讲解" }},
        }},
    }},
}}

local function buildQuestions(unit_id)
    local qs = {{}}
    for _, u in ipairs(UNITS) do
        if unit_id == nil or unit_id == "all" or unit_id == u.id then
            for i, entry in ipairs(u.items) do
                local opts, answer = entry[2], entry[3]
                qs[#qs + 1] = {{
                    id = "{mod_id}:" .. u.id .. ":" .. entry[1],
                    kind = "choice",
                    prompt = "选一选：" .. entry[1],
                    options = opts,
                    answer = answer,
                    explain = entry[4],
                }}
            end
        end
    end
    return qs
end

return {{
    id = "{mod_id}",
    name = "{name}",
    badge = "{badge}",
    desc = "{desc}",
    order = 90,
    units = (function()
        local out = {{}}
        for _, u in ipairs(UNITS) do out[#out + 1] = {{ id = u.id, title = u.title }} end
        return out
    end)(),
    getQuestions = function(unit_id) return buildQuestions(unit_id) end,
}}
'''


def main():
    if len(sys.argv) < 5:
        print(__doc__)
        sys.exit(1)
    mod_id, name, badge, desc = sys.argv[1:5]
    if not mod_id.islower() or not mod_id.replace("_", "").isalnum():
        print("ERROR: id must be lowercase letters/digits/underscore", file=sys.stderr)
        sys.exit(1)
    module_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "modules"))
    target = os.path.join(module_dir, mod_id + ".lua")
    if os.path.exists(target):
        print("ERROR: module already exists:", target, file=sys.stderr)
        sys.exit(1)
    with open(target, "w", encoding="utf-8") as f:
        f.write(TEMPLATE.format(mod_id=mod_id, name=name, badge=badge, desc=desc))
    print("Created:", target)
    print("Next: edit the template, then run `python3 tools/run_tests.py`.")


if __name__ == "__main__":
    main()
