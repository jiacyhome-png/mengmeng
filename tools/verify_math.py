#!/usr/bin/env python3
"""Independently re-derive every math answer and compare with the shipped one.

Parses tools/content_report.txt (produced by tools/run_audit.py), so it never
touches Lua strings directly.

Usage:  python3 tools/verify_math.py [report.txt]
"""
import os
import re
import sys

REPORT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    os.path.dirname(__file__), "content_report.txt")

if not os.path.exists(REPORT):
    print(f"report not found: {REPORT}\nrun tools/run_audit.py first", file=sys.stderr)
    sys.exit(1)

text = open(REPORT, encoding="utf-8").read()
lines = text.split("\n")

# Collect (id, prompt, hint, options[], answer_index, explain) for shuxue only.
questions = []
cur = None
in_shuxue = False
for line in lines:
    if line.startswith("模块 "):
        in_shuxue = line.startswith("模块 shuxue")
        continue
    if not in_shuxue:
        continue
    m = re.match(r"^\[(shuxue:[^\]]+)\]\s*(.*)$", line)
    if m:
        cur = {"id": m.group(1), "prompt": m.group(2), "hint": "",
               "options": [], "answer": None, "explain": ""}
        questions.append(cur)
        continue
    if cur is None:
        continue
    m = re.match(r"^    提示: (.*)$", line)
    if m:
        cur["hint"] = m.group(1)
        continue
    m = re.match(r"^\s+(★?)(\d+)\) (.*)$", line)
    if m:
        idx = int(m.group(2))
        cur["options"].append(m.group(3))
        if m.group(1) == "★":
            cur["answer"] = idx
        continue
    m = re.match(r"^    讲解: (.*)$", line)
    if m:
        cur["explain"] = m.group(1)
        continue

errors = []
checked = 0


def fail(q, msg):
    errors.append(f"{q['id']}: {msg}  | prompt={q['prompt']!r} "
                  f"opts={q['options']} ans={q['answer']} explain={q['explain']!r}")


def answered(q, expected):
    """The ★ option text must equal expected."""
    global checked
    checked += 1
    if q["answer"] is None:
        fail(q, "未找到正确答案标记")
        return
    got = q["options"][q["answer"] - 1] if q["answer"] - 1 < len(q["options"]) else None
    if str(got).strip() != str(expected).strip():
        fail(q, f"答案错误：应为 {expected!r}，实际 {got!r}")


for q in questions:
    p = q["prompt"]
    qid = q["id"]

    m = re.match(r"^(\d+)\s*\+\s*(\d+)\s*=\s*\??$", p)
    if m:
        a, b = int(m.group(1)), int(m.group(2))
        answered(q, a + b)
        if q["explain"] and f"{a} + {b} = {a+b}" not in q["explain"]:
            fail(q, f"讲解与算式不符：{q['explain']!r}")
        continue

    m = re.match(r"^(\d+)\s*-\s*(\d+)\s*=\s*\??$", p)
    if m:
        a, b = int(m.group(1)), int(m.group(2))
        answered(q, a - b)
        if a - b < 0:
            fail(q, "减法结果为负，不适合学前")
        if q["explain"] and f"{a} - {b} = {a-b}" not in q["explain"]:
            fail(q, f"讲解与算式不符：{q['explain']!r}")
        continue

    m = re.match(r"^(\d+)\s*×\s*(\d+)\s*=\s*？$", p)
    if m:
        a, b = int(m.group(1)), int(m.group(2))
        answered(q, a * b)
        if q["explain"]:
            # explain should show b copies of a added together
            if f"{a} × {b}" not in q["explain"] or f"= {a*b}" not in q["explain"]:
                fail(q, f"讲解与算式不符：{q['explain']!r}")
        continue

    m = re.match(r"^(\d+)\s*○\s*(\d+)$", p)
    if m:
        a, b = int(m.group(1)), int(m.group(2))
        expected = "<" if a < b else (">" if a > b else "=")
        answered(q, expected)
        continue

    m = re.match(r"^(\d+)\s*\+\s*\(\s*\)\s*=\s*10$", p)
    if m:
        a = int(m.group(1))
        answered(q, 10 - a)
        continue

    m = re.match(r"^数一数，有几个 (.+?) ？$", p)
    if m:
        shape = m.group(1)
        n = q["hint"].count(shape)
        answered(q, n)
        continue

    m = re.match(r"^分针指着 12，时针指着 (\d+)，是几点？$", p)
    if m:
        h = int(m.group(1))
        answered(q, f"{h} 点")
        continue

    if p.startswith("找规律，下一个是什么"):
        # hint looks like "●  ▲  ●  ▲  ?" -> infer the repeating unit
        seq = [t for t in q["hint"].replace("?", "").split() if t]
        if len(seq) < 2:
            fail(q, f"规律序列过短: {q['hint']!r}")
            continue
        # find smallest period p such that seq[i] == seq[i % p]
        period = None
        for cand in range(1, len(seq) + 1):
            if all(seq[i] == seq[i % cand] for i in range(len(seq))):
                period = cand
                break
        if period is None:
            fail(q, f"无法识别周期: {q['hint']!r}")
            continue
        expected = seq[len(seq) % period]
        answered(q, expected)
        continue

    fail(q, f"未识别的数学题格式: {p!r}")

print(f"math questions parsed: {len(questions)}")
print(f"answers independently verified: {checked}")
print(f"errors: {len(errors)}")
for e in errors[:40]:
    print("  " + e)
if len(errors) > 40:
    print(f"  ... and {len(errors) - 40} more")
sys.exit(1 if errors else 0)
