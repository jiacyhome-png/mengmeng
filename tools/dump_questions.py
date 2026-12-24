#!/usr/bin/env python3
"""Dump every question from all modules into a reviewable JSON file.

Usage:  python3 tools/dump_questions.py [out.json]
"""
import json
import os
import sys

from lupa import LuaRuntime

PLUGIN_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(PLUGIN_DIR, "tools", "questions_dump.json")


def lua_table_to_py(t):
    """Convert a Lua table into a Python object (list if array-like, else dict)."""
    if t is None or isinstance(t, (str, int, float, bool)):
        return t
    if not hasattr(t, "keys"):
        return t
    keys = list(t.keys())
    if keys and all(isinstance(k, (int, float)) for k in keys):
        return [lua_table_to_py(t[k]) for k in sorted(keys)]
    # Use keys() rather than items(): lupa's items() iterator can fail to decode
    # multi-byte UTF-8 when a Lua string is handed back mid-character.
    return {str(k): lua_table_to_py(t[k]) for k in keys}


lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(
    'package.path = "%s/?.lua;%s/modules/?.lua;" .. package.path' % (PLUGIN_DIR, PLUGIN_DIR)
)
registry = lua.require("mengmeng_registry")
if isinstance(registry, tuple):
    registry = registry[0]
registry._test_files = lua.eval('{"qimeng.lua","shizi.lua","pinyin.lua","yuwen.lua","shuxue.lua","yingyu.lua","game.lua"}')
modules, load_errors = registry.load(PLUGIN_DIR, lua.eval("loadfile"))
if isinstance(modules, tuple):
    modules = modules[0]
if isinstance(load_errors, tuple):
    load_errors = load_errors[0]

errs = lua_table_to_py(load_errors) or []
if errs:
    print("MODULE LOAD ERRORS:", errs, file=sys.stderr)

out = {"modules": [], "total": 0}
for i in range(1, len(modules) + 1):
    m = modules[i]
    units_lua = m["units"]
    mod = {
        "id": m.id,
        "name": m.name,
        "desc": m.desc,
        "units": [],
    }
    for j in range(1, len(units_lua) + 1):
        u = units_lua[j]
        qs = lua_table_to_py(registry.getUnitQuestions(m, u["id"], lua.eval("nil")))
        mod["units"].append({
            "id": u["id"],
            "title": u["title"],
            "label": lua_table_to_py(u["label"]) if u["label"] is not None else None,
            "questions": qs,
        })
        out["total"] += len(qs or [])
    out["modules"].append(mod)

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=1)

print(f"dumped {out['total']} questions -> {OUT}")
for mod in out["modules"]:
    n = sum(len(u["questions"] or []) for u in mod["units"])
    print(f"  {mod['id']:8s} {mod['name']:6s} {len(mod['units']):2d} 单元 {n:4d} 题")
