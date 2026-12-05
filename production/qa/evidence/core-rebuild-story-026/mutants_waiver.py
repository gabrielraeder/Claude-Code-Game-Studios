#!/usr/bin/env python3
"""Story 026 waiver and sector 4 mutation pass (evidence script). Applies one mutant at a time to tools/parity/parity_report.py
(the sector waivers) or the new-kart adapter (the frozen mover-hit spin), runs the suite that should kill it with gdUnit4,
records which tests fail beyond that suite's baseline, and restores the file (try/finally, from an in-memory copy). Run from
the repo root with the Godot lock held:
    python -I production/qa/evidence/core-rebuild-story-026/mutants_waiver.py GODOT OUT_DIR
"""
import os
import re
import subprocess
import sys

REPORT = "tools/parity/parity_report.py"
ADAPTER = "tests/integration/parity/new_kart_adapter.gd"
WAIVER_SUITE = "res://tests/integration/parity/parity_waiver_test.gd"
GATE_SUITE = "res://tests/integration/parity/parity_gate_test.gd"
MUTANTS = [
    # The three the owner named.
    ("W1 waiver applied to every sector", REPORT, WAIVER_SUITE,
     'idx = {e["index"] for e in out if e["trace"] == n and e["status"] in ("WAIVED", "ABOVE-CAP")}',
     'idx = set(range(len(t["golden"]["sector_splits"]))) if any(e["trace"] == n for e in out) else set()'),
    ("W2 cap ignored", REPORT, WAIVER_SUITE,
     'e["within"] = e["error"] <= e["max"]', 'e["within"] = True'),
    ("W3 waiver keyed by track only", REPORT, WAIVER_SUITE,
     'idx = {e["index"] for e in out if e["trace"] == n and e["status"]',
     'idx = {e["index"] for e in out if e["trace"].rsplit("_", 1)[0] == n.rsplit("_", 1)[0] and e["status"]'),
    # More waiver rules.
    ("W4 no NO-SECTOR check", REPORT, WAIVER_SUITE,
     'elif i >= len(t["golden"]["sector_splits"]):', 'elif False:'),
    ("W5 missing trace passes", REPORT, WAIVER_SUITE,
     'e.update(status="NO-TRACE", within=False)', 'e.update(status="NO-TRACE", within=True)'),
    ("W6 waivers read for a frozen-kart run", REPORT, WAIVER_SUITE,
     'if waivers is not None and any(_adapter(run_dir, n) == NEW_KART_ADAPTER for n in names):',
     'if waivers is not None:'),
    ("W7 waiver verdict left out of the gate", REPORT, WAIVER_SUITE,
     'rep["all_within"] = rep["all_within"] and all(e["within"] for e in waived)', 'pass'),
    ("W8 sector counted from 0", REPORT, WAIVER_SUITE,
     'i = w["sector"] - 1', 'i = w["sector"]'),
    ("W9 empty waiver list without a waivers file", REPORT, WAIVER_SUITE,
     "    if not os.path.exists(path):\n        return None\n", "    if not os.path.exists(path):\n        return []\n"),
    # Sector 4 finding: the frozen mover-hit spin.
    ("S1 no hit slowdown", ADAPTER, GATE_SUITE,
     "\t\t\t\t\tdrive.apply_hit_slowdown(profile)\n", "\t\t\t\t\tpass\n"),
    ("S2 no immunity check", ADAPTER, GATE_SUITE,
     "if not drive.is_hit_immune() and drive.hit():", "if drive.hit():"),
    ("S3 no hit immunity", ADAPTER, GATE_SUITE,
     "\t\t\t\tdrive.start_hit_immunity()\n", "\t\t\t\tpass\n"),
    ("S4 first spin's profile for every spin", ADAPTER, GATE_SUITE,
     "spin_profile[_next_spin] if _next_spin < spin_profile.size()", "spin_profile[0] if _next_spin < spin_profile.size()"),
    ("S5 tied movers need not agree", ADAPTER, GATE_SUITE,
     "return int(found.keys()[0]) if found.size() == 1 else -1", "return int(found.keys()[0]) if found.size() >= 1 else -1"),
    ("S6 farthest span wins", ADAPTER, GATE_SUITE,
     "if d < best - SPAN_TIE_M:", "if d > best + SPAN_TIE_M or best == INF:"),
    ("S7 hit_profile line ignored", ADAPTER, GATE_SUITE,
     'profile = int(l.trim_prefix("hit_profile = "))', "profile = 1"),
]
FAIL_LINE = re.compile(r"(test_[a-z0-9_]+)\b.*\b(FAILED|ERROR)")


def run_suite(godot, suite):
    p = subprocess.run([godot, "--headless", "--path", ".", "-s", "-d", "--remote-debug", "tcp://127.0.0.1:24690",
                        "res://addons/gdUnit4/bin/GdUnitCmdTool.gd", "-a", suite, "--ignoreHeadlessMode", "--continue"],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    out = p.stdout + p.stderr
    return set(m.group(1) for m in FAIL_LINE.finditer(out)), out


def main(godot, out_dir):
    os.makedirs(out_dir, exist_ok=True)
    base = {}
    lines = []
    for suite in (WAIVER_SUITE, GATE_SUITE):
        base[suite], out = run_suite(godot, suite)
        open(os.path.join(out_dir, "baseline-%s.txt" % os.path.basename(suite)), "w", encoding="utf-8").write(out)
        lines.append("baseline failing in %s: %s" % (os.path.basename(suite), sorted(base[suite])))
    for mid, path, suite, old, new in MUTANTS:
        src = open(path, encoding="utf-8").read()
        if src.count(old) != 1:
            lines.append("%s NOT APPLIED (pattern count %d)" % (mid, src.count(old)))
            continue
        try:
            open(path, "w", encoding="utf-8", newline="\n").write(src.replace(old, new))
            fails, out = run_suite(godot, suite)
        finally:
            open(path, "w", encoding="utf-8", newline="\n").write(src)
        open(os.path.join(out_dir, mid.split(" ")[0] + ".txt"), "w", encoding="utf-8").write(out)
        killers = sorted(fails - base[suite])
        lines.append("%s (%s) %s" % (mid, os.path.basename(path), "KILLED by " + ", ".join(killers) if killers else "SURVIVED"))
    text = "\n".join(lines) + "\n"
    open(os.path.join(out_dir, "mutants.txt"), "w", encoding="utf-8").write(text)
    print(text)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
