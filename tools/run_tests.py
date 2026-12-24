#!/usr/bin/env python3
"""Run offline Lua unit tests for mengmeng.koplugin (requires `pip install lupa`)."""
import os
import sys
from lupa import LuaRuntime

PLUGIN_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
TEST_FILES = [
    os.path.join(os.path.dirname(__file__), "test_mengmeng.lua"),
    os.path.join(os.path.dirname(__file__), "test_game.lua"),
    os.path.join(os.path.dirname(__file__), "test_audio.lua"),
    os.path.join(os.path.dirname(__file__), "test_ui_smoke.lua"),
]

for test_file in TEST_FILES:
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(
        f'package.path = "{PLUGIN_DIR}/?.lua;" .. "{PLUGIN_DIR}/modules/?.lua;" .. package.path\n'
        f'arg = {{ "{PLUGIN_DIR}" }}\n'
    )
    with open(test_file, "r", encoding="utf-8") as f:
        code = f.read()
    try:
        lua.execute(code)
    except Exception as exc:
        print(f"TEST FAILED ({os.path.basename(test_file)}):", exc, file=sys.stderr)
        sys.exit(1)
