#!/usr/bin/env bash
# TD-020 final gates on the final source (commit f1f13b8 plus the register row), under the shared lock. Results in final_codes.txt.
# Port 24690 for the regression (never 24680).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/td-020
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/final_codes.txt"
: > "$E/final_parse.txt"
for f in tests/unit/race/race_sim_wall_attrs_test.gd tests/unit/race/race_sim_drive_wiring_test.gd tests/unit/race/race_sim_wall_timing_test.gd tools/bench_first_slice.gd tools/race_sim_exit_probe.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/final_parse.txt" 2>&1; echo "parse $f $?" >> "$E/final_codes.txt"
done
bash tools/build_native.sh > "$E/final_build.txt" 2>&1; echo "build $?" >> "$E/final_codes.txt"
bash tools/build_native.sh --check > "$E/final_check.txt" 2>&1; echo "check $?" >> "$E/final_codes.txt"
bash tools/core_greps.sh > "$E/final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/final_codes.txt"
bash tools/native_exit_safety.sh "$E/final_exit_safety" > "$E/final_exit_safety.txt" 2>&1; echo "exit_safety $?" >> "$E/final_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/final_unit.txt" 2>&1; echo "unit $?" >> "$E/final_codes.txt"
PORT=24690 bash tools/regression.sh "$E/final_regression" > "$E/final_regression.txt" 2>&1; echo "regression $?" >> "$E/final_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/final_codes.txt"
