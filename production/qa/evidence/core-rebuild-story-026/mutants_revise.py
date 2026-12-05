#!/usr/bin/env python3
"""Story 026 revise mutation pass (evidence script): the CSV-presence check, the adapter sha1 check and the top-speed pass case. Applies one mutant at a time to tools/parity/parity_report.py
(the sector waivers) or the new-kart adapter (the frozen mover-hit spin), runs the suite that should kill it with gdUnit4,
records which tests fail beyond that suite's baseline, and restores the file (try/finally, from an in-memory copy). Run from
the repo root with the Godot lock held:
    python -I production/qa/evidence/core-rebuild-story-026/mutants_revise.py GODOT OUT_DIR
"""
import os
import re
import subprocess
import sys

REPORT = "tools/parity/parity_report.py"
ADAPTER = "tests/integration/parity/new_kart_adapter.gd"
WAIVER_SUITE = "res://tests/integration/parity/parity_waiver_test.gd"
GATE_SUITE = "res://tests/integration/parity/parity_gate_test.gd"
HARNESS_SUITE = "res://tests/integration/parity/parity_harness_test.gd"
HARNESS = "tests/integration/parity/parity_harness_test.gd"
MUTANTS = [
    ("R5 retained run CSVs absent", HARNESS, HARNESS_SUITE,
     'for run: String in ["run1", "run2"]:', 'for run: String in ["absent1", "absent2"]:'),
    ("R6 adapter changed after the capture", ADAPTER, GATE_SUITE,
     "## Spin movers whose spans lie within", "## spin movers whose spans lie within"),
    ("R7 gate within needs a 2 % margin", REPORT, HARNESS_SUITE,
     '"within": {m: errs[m] <= tols[m]["max"] for m in METRICS},', '"within": {m: errs[m] * 1.02 <= tols[m]["max"] for m in METRICS},'),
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
    for suite in (HARNESS_SUITE, GATE_SUITE):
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
