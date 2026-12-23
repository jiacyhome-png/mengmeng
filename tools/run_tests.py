#!/usr/bin/env python3
"""Run offline Lua unit tests for mengmeng.koplugin (requires `pip install lupa`)."""
import os
import sys
from lupa import LuaRuntime

PLUGIN_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
TEST_FILE = os.path.join(os.path.dirname(__file__), "test_mengmeng.lua")

lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(
    f'package.path = "{PLUGIN_DIR}/?.lua;" .. "{PLUGIN_DIR}/modules/?.lua;" .. package.path\n'
    f'arg = {{ "{PLUGIN_DIR}" }}\n'
)

with open(TEST_FILE, "r", encoding="utf-8") as f:
    code = f.read()

try:
    lua.execute(code)
except Exception as exc:
    print("TEST FAILED:", exc, file=sys.stderr)
    sys.exit(1)
