#!/usr/bin/env python3
"""Run the Lua content audit (tools/audit_content.lua) and print its summary.

Usage:  python3 tools/run_audit.py [report_path]
"""
import os
import sys

from lupa import LuaRuntime

PLUGIN_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
REPORT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(PLUGIN_DIR, "tools", "content_report.txt")
AUDIT = os.path.join(os.path.dirname(__file__), "audit_content.lua")

lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(
    'package.path = "%s/?.lua;%s/modules/?.lua;" .. package.path\narg = { "%s", "%s" }\n'
    % (PLUGIN_DIR, PLUGIN_DIR, PLUGIN_DIR, REPORT)
)

with open(AUDIT, "r", encoding="utf-8") as f:
    code = f.read()

try:
    lua.execute(code)
except Exception as exc:
    print("AUDIT FAILED:", exc, file=sys.stderr)
    sys.exit(1)

print(f"\nfull report written to: {REPORT}")
