#!/usr/bin/env python3
"""Story 026 mutation pass (evidence script). Applies one mutant at a time to the adapter or the diagnostics tool, runs
tests/integration/parity/parity_gate_test.gd with gdUnit4, records which tests fail beyond the baseline, and restores the file
(try/finally, from an in-memory copy). Run from the repo root with the Godot lock held:
    python -I production/qa/evidence/core-rebuild-story-026/mutants.py GODOT OUT_DIR
"""
import os
import re
import subprocess
import sys

ADAPTER = "tests/integration/parity/new_kart_adapter.gd"
DIAG = "tools/parity/new_kart_diagnostics.gd"
SUITE = "res://tests/integration/parity/parity_gate_test.gd"
MUTANTS = [
    ("M1", ADAPTER, "and checkpoint_s[next_checkpoint] <= s:", "and checkpoint_s[next_checkpoint] < s:"),
    ("M2", ADAPTER, "\t\t\tlap = 1\n\t\t\t_lap_start = race_time\n", "\t\t\tlap = 1\n\t\t\t_lap_start = 0.0\n"),
    ("M3", ADAPTER, "if next_checkpoint < checkpoint_s.size():", "if next_checkpoint < checkpoint_s.size() - 1:"),
    ("M4", ADAPTER, "return atan2(-h.x, -h.z)", "return atan2(h.x, -h.z)"),
    ("M5", ADAPTER, "clampf(absf(speed) / stats.full_steer_speed", "clampf(speed / stats.full_steer_speed"),
    ("M6", ADAPTER, "float(tick - countdown_ticks + 1) * dt", "float(tick - countdown_ticks) * dt"),
    ("M7", ADAPTER, "String.num_scientific(pos.x), String.num_scientific(pos.z), String.num_scientific(pos.y),",
     "String.num_scientific(pos.x), String.num_scientific(pos.y), String.num_scientific(pos.z),"),
    ("M8", ADAPTER, "if (events & KartBody.EV_DEPEN_GUARD) != 0:", "if (events & KartBody.EV_DEPEN_MOVER) != 0:"),
    ("M9", ADAPTER, "return lerpf(float(path[\"s_in\"]), float(path[\"s_out\"]), f)", "return float(path[\"s_in\"]) + local"),
    ("M10", ADAPTER, "var d2: float = p.distance_squared_to(a + ab * t) + dy * dy", "var d2: float = p.distance_squared_to(a) + dy * dy"),
    ("M11", DIAG, "if most > 0 and int(laps[k][0]) == most:", "if most > 0:"),
    ("M12", DIAG, "var cut: int = rest.rfind(\"_\")", "var cut: int = rest.find(\"_\")"),
    ("M13", DIAG, "t[k] = int(t[k]) + int(diag.get(k, 0))", "t[k] = int(diag.get(k, 0))"),
    # Story 026 revise: the event injection.
    ("M14", ADAPTER, "if pressed and start_level > 0:", "if false:"),
    ("M15", ADAPTER, "if pressed and start_level > 0:", "if start_level > 0:"),
    ("M16", ADAPTER, "while _next_spin < spin_d.size() and d >= spin_d[_next_spin]:",
     "while _next_spin < spin_d.size() and d >= spin_d[_next_spin] + 10.0:"),
    ("M17", ADAPTER, "drive.take_pad(grounded, on, maxf(seconds, 0.0))", "drive.take_pad(grounded, false, maxf(seconds, 0.0))"),
    ("M18", ADAPTER, "if p.x <= d and d <= p.y:", "if p.x <= d and d < p.x:"),
    ("M19", ADAPTER, "and b > float(prev[\"boost\"]) + BOOST_EPS and not release and not trick:",
     "and b > float(prev[\"boost\"]) + BOOST_EPS and not release:"),
    ("M20", ADAPTER, "if float(rows[i][\"race_time\"]) >= t - LOG_T_MATCH:", "if float(rows[i][\"race_time\"]) >= t + LOG_T_MATCH + 0.02:"),
    ("M21", ADAPTER, "if line.begins_with(\"[debug] finished\") and at >= 0:", "if false:"),
]
FAIL_LINE = re.compile(r"(test_[a-z0-9_]+)\b.*\b(FAILED|ERROR)")


def run_suite(godot):
    p = subprocess.run([godot, "--headless", "--path", ".", "-s", "-d", "--remote-debug", "tcp://127.0.0.1:24690",
                        "res://addons/gdUnit4/bin/GdUnitCmdTool.gd", "-a", SUITE, "--ignoreHeadlessMode", "--continue"],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    out = p.stdout + p.stderr
    return set(m.group(1) for m in FAIL_LINE.finditer(out)), out


def main(godot, out_dir):
    os.makedirs(out_dir, exist_ok=True)
    base, out = run_suite(godot)
    open(os.path.join(out_dir, "baseline.txt"), "w", encoding="utf-8").write(out)
    lines = ["baseline failing: %s" % sorted(base)]
    for mid, path, old, new in MUTANTS:
        src = open(path, encoding="utf-8").read()
        if src.count(old) != 1:
            lines.append("%s NOT APPLIED (pattern count %d)" % (mid, src.count(old)))
            continue
        try:
            open(path, "w", encoding="utf-8", newline="\n").write(src.replace(old, new))
            fails, out = run_suite(godot)
        finally:
            open(path, "w", encoding="utf-8", newline="\n").write(src)
        open(os.path.join(out_dir, mid + ".txt"), "w", encoding="utf-8").write(out)
        killers = sorted(fails - base)
        lines.append("%s %s %s -> %s" % (mid, os.path.basename(path), "KILLED by " + ", ".join(killers) if killers else "SURVIVED",
                                         new.strip()[:90]))
    text = "\n".join(lines) + "\n"
    open(os.path.join(out_dir, "mutants.txt"), "w", encoding="utf-8").write(text)
    print(text)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
