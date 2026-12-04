#!/usr/bin/env bash
# Story 019 revise final gates (review batch) on the final source, under the shared lock. Results in revise_final_codes.txt.
# Port 24690 for the regression (never 24680). If item_net fails, re-run it alone (TD-014 flake): ITEM_NET_RERUN=1.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-019
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_final_codes.txt"
: > "$E/revise_final_parse.txt"
echo "head $(git rev-parse --short HEAD) native_tests_diff_lines $(git diff -- native/ tests/unit/drive/ tests/unit/race/ | wc -l)" >> "$E/revise_final_codes.txt"
for f in tests/unit/drive/drive_trick_pads_test.gd tests/unit/drive/drive_hits_start_test.gd tests/unit/drive/drive_drift_end_test.gd tests/unit/drive/drive_drift_test.gd tests/unit/drive/drive_steer_test.gd tests/unit/drive/drive_speed_test.gd tests/unit/drive/drive_fixtures.gd tests/unit/race/race_sim_drive_wiring_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/revise_final_parse.txt" 2>&1; echo "parse $f $?" >> "$E/revise_final_codes.txt"
done
bash tools/build_native.sh > "$E/revise_final_build.txt" 2>&1; echo "build $?" >> "$E/revise_final_codes.txt"
bash tools/build_native.sh --check > "$E/revise_final_check.txt" 2>&1; echo "check $?" >> "$E/revise_final_codes.txt"
bash tools/core_greps.sh > "$E/revise_final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/revise_final_codes.txt"
bash tools/native_exit_safety.sh "$E/revise_final_exit_safety" > "$E/revise_final_exit_safety.txt" 2>&1; echo "exit_safety $?" >> "$E/revise_final_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/revise_final_unit.txt" 2>&1; echo "unit $?" >> "$E/revise_final_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_final_unit.txt" | grep -E 'Overall Summary| FAILED |golden_hash.* (PASSED|FAILED)' >> "$E/revise_final_codes.txt"
PORT=24690 bash tools/regression.sh "$E/revise_final_regression" > "$E/revise_final_regression.txt" 2>&1; echo "regression $?" >> "$E/revise_final_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/revise_final_codes.txt"
