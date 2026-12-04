#!/usr/bin/env bash
# Story 020 review-revise final gates on the committed source, under the shared lock, in the brief's order: parse, build, --check,
# core_greps, native_exit_safety, full tests/unit, regression (port 24690, never 24680). Results in revise_final_codes.txt.
# item_net is a known flake (TD-014): when it fails, it is re-run alone and both runs are recorded.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-020
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_final_codes.txt"
: > "$E/revise_final_parse.txt"
echo "head $(git rev-parse --short HEAD) native_tests_diff_lines $(git diff -- native/ tests/unit/drive/ tests/unit/race/ tools/ | wc -l)" >> "$E/revise_final_codes.txt"
for f in tests/unit/drive/drive_surfaces_determinism_test.gd tests/unit/drive/drive_trick_pads_test.gd tests/unit/drive/drive_hits_start_test.gd tests/unit/drive/drive_drift_end_test.gd tests/unit/drive/drive_drift_test.gd tests/unit/drive/drive_steer_test.gd tests/unit/drive/drive_speed_test.gd tests/unit/drive/drive_fixtures.gd tests/unit/race/race_sim_drive_wiring_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/revise_final_parse.txt" 2>&1; echo "parse $f $?" >> "$E/revise_final_codes.txt"
done
bash tools/build_native.sh > "$E/revise_final_build.txt" 2>&1; echo "build $?" >> "$E/revise_final_codes.txt"
bash tools/build_native.sh --check > "$E/revise_final_check.txt" 2>&1; echo "check $?" >> "$E/revise_final_codes.txt"
bash tools/core_greps.sh > "$E/revise_final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/revise_final_codes.txt"
bash tools/native_exit_safety.sh "$E/revise_final_exit_safety" > "$E/revise_final_exit_safety.txt" 2>&1; echo "exit_safety $?" >> "$E/revise_final_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/revise_final_unit.txt" 2>&1; echo "unit $?" >> "$E/revise_final_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_final_unit.txt" | grep -E 'Overall Summary| FAILED |golden_hash.* (PASSED|FAILED)' >> "$E/revise_final_codes.txt"
PORT=24690 bash tools/regression.sh "$E/revise_final_regression" > "$E/revise_final_regression.txt" 2>&1; echo "regression $?" >> "$E/revise_final_codes.txt"
grep -E "^(PASS|FAIL|NOT RUN|RESULT)" "$E/revise_final_regression.txt" >> "$E/revise_final_codes.txt"
if grep -qE "^FAIL item_net" "$E/revise_final_regression.txt"; then
  PORT=24690 CHECKS=item_net bash tools/regression.sh "$E/revise_final_rerun_item_net" > "$E/revise_final_rerun_item_net.txt" 2>&1; echo "item_net rerun $?" >> "$E/revise_final_codes.txt"
fi
rmdir "$LOCK"
echo finished >> "$E/revise_final_codes.txt"
