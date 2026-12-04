#!/usr/bin/env bash
# Story 045 review-revise final gates (ClockSync), order: parse, core_greps, full unit, regression (golden in it) on the committed source, under the shared lock. Results in revise_final_codes.txt.
# Adapted from final_run.sh (itself from core-rebuild-story-043/revise_final_run.sh). GDScript-only story; the native
# build is checked inside the regression (native_check). Port 24690 for the regression (never 24680). If item_net fails,
# it is re-run alone (TD-014 flake) and both results are recorded.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-045
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_final_codes.txt"
: > "$E/revise_final_parse.txt"
echo "head $(git rev-parse --short HEAD) story_files_diff_lines $(git diff HEAD -- src/networking/clock_sync.gd tests/unit/networking/clock_sync_test.gd | wc -l)" >> "$E/revise_final_codes.txt"
for f in src/networking/clock_sync.gd tests/unit/networking/clock_sync_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/revise_final_parse.txt" 2>&1; echo "parse $f $?" >> "$E/revise_final_codes.txt"
done
bash tools/core_greps.sh > "$E/revise_final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/revise_final_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/revise_final_unit.txt" 2>&1; echo "unit $?" >> "$E/revise_final_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_final_unit.txt" | grep -E 'Overall Summary|golden_hash.* (PASSED|FAILED)|clock_sync_test.gd > .* (PASSED|FAILED)|clock_sync measured|> .* FAILED' >> "$E/revise_final_codes.txt"
PORT=24690 bash tools/regression.sh "$E/revise_final_regression" > "$E/revise_final_regression.txt" 2>&1; echo "regression $?" >> "$E/revise_final_codes.txt"
grep -E '^(PASS|FAIL|WARN|RESULT)' "$E/revise_final_regression.txt" >> "$E/revise_final_codes.txt"
if grep -q '^FAIL item_net' "$E/revise_final_regression.txt"; then
  PORT=24690 CHECKS=item_net bash tools/regression.sh "$E/revise_rerun_item_net" > "$E/revise_rerun_item_net.txt" 2>&1; echo "revise_rerun_item_net $?" >> "$E/revise_final_codes.txt"
  grep -E '^(PASS|FAIL|RESULT)' "$E/revise_rerun_item_net.txt" >> "$E/revise_final_codes.txt"
fi
rmdir "$LOCK"
echo finished >> "$E/revise_final_codes.txt"
