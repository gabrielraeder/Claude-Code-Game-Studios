#!/usr/bin/env bash
# Story 020 revise: the fixed wobble tests, then QL M9 re-run (it survived revise_mutation_run.sh because the drift test
# compared against sin(get_surface_phase()), which stays 0 when the wobble is skipped). Under the shared lock: the suite on
# the committed source, then the M9 mutant, then restore, rebuild, --check and the suite again. Results in revise_m9_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-020
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
D=native/src/drive/drive_state.cpp
suite() { "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive/drive_surfaces_determinism_test.gd --ignoreHeadlessMode --continue > "$E/revise_m9_$1_unit.txt" 2>&1; echo "$1 unit $?" >> "$E/revise_m9_codes.txt"; sed 's/\x1b\[[0-9;]*m//g' "$E/revise_m9_$1_unit.txt" | grep -E 'Statistics| FAILED' | sed 's/^.*> //' | sort -u | sed "s/^/$1 /" >> "$E/revise_m9_codes.txt"; }
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_m9_codes.txt"
echo "head $(git rev-parse --short HEAD) native_diff_lines $(git diff -- native/ | wc -l)" >> "$E/revise_m9_codes.txt"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/unit/drive/drive_surfaces_determinism_test.gd > "$E/revise_m9_parse.txt" 2>&1; echo "parse $?" >> "$E/revise_m9_codes.txt"
suite before
python - "$D" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8', newline='').read()
old = "	return ground_yaw_rate + rubble_wobble(p_speed, p_surface, p_dt);"
assert s.count(old) == 1
open(p, 'w', encoding='utf-8', newline='').write(s.replace(old, "	return ground_yaw_rate + (drifting ? 0.0 : rubble_wobble(p_speed, p_surface, p_dt));"))
PY
bash tools/build_native.sh > "$E/revise_m9_mutant_build.txt" 2>&1; echo "ql_m9 build $?" >> "$E/revise_m9_codes.txt"
suite ql_m9_wobble_only_when_steering
git checkout -- "$D"
echo "restored_diff_lines $(git diff -- native/ | wc -l)" >> "$E/revise_m9_codes.txt"
bash tools/build_native.sh > "$E/revise_m9_restore_build.txt" 2>&1; echo "restore build $?" >> "$E/revise_m9_codes.txt"
bash tools/build_native.sh --check > "$E/revise_m9_restore_check.txt" 2>&1; echo "restore check $?" >> "$E/revise_m9_codes.txt"
suite after
rmdir "$LOCK"
echo finished >> "$E/revise_m9_codes.txt"
