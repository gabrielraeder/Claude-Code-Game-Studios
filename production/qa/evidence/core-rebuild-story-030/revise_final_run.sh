#!/usr/bin/env bash
# Story 030 revise final gates on the final source, under the shared lock. Results in revise_final_codes.txt.
# Native: only `build_native.sh --check` (this story changes no native code; story 021 owns the in-progress native edits). Story 030 files are parse-checked. Port 24690 for the regression (never 24680).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-030
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_final_codes.txt"
: > "$E/revise_final_parse.txt"
echo "head $(git rev-parse --short HEAD) course_diff_lines $(git diff HEAD -- src/core/course src/core/collision/mover_def.gd tests/unit/course assets/data/core/course_build_settings.tres | wc -l)" >> "$E/revise_final_codes.txt"
for f in src/core/course/course_builder.gd src/core/course/course_build_context.gd src/core/course/course_build_settings.gd src/core/collision/mover_def.gd tests/unit/course/course_builder_gates_test.gd tests/unit/course/course_builder_fixtures.gd tests/unit/course/course_builder_routes_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/revise_final_parse.txt" 2>&1; echo "parse $f $?" >> "$E/revise_final_codes.txt"
done
bash tools/build_native.sh --check > "$E/revise_final_native_check.txt" 2>&1; echo "native_check $?" >> "$E/revise_final_codes.txt"
bash tools/core_greps.sh > "$E/revise_final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/revise_final_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/revise_final_unit.txt" 2>&1; echo "unit $?" >> "$E/revise_final_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_final_unit.txt" | grep -E 'Overall Summary|golden_hash.* (PASSED|FAILED)| FAILED' >> "$E/revise_final_codes.txt"
PORT=24690 bash tools/regression.sh "$E/revise_final_regression" > "$E/revise_final_regression.txt" 2>&1; echo "regression $?" >> "$E/revise_final_codes.txt"
grep -E '^(PASS|FAIL)' "$E/revise_final_regression.txt" >> "$E/revise_final_codes.txt"
grep -E 'story 030|story 067|greps_course_pipeline|classdb_fed' "$E/revise_final_regression/native_negative.txt" "$E/revise_final_core_greps.txt" 2>/dev/null >> "$E/revise_final_codes.txt"
# TD-014: item_net is a known flake; when it fails, re-run it alone and record both.
if grep -qE '^FAIL item_net' "$E/revise_final_regression.txt"; then
  PORT=24690 CHECKS=item_net bash tools/regression.sh "$E/revise_final_rerun_item_net" > "$E/revise_final_rerun_item_net.txt" 2>&1; echo "rerun_item_net $?" >> "$E/revise_final_codes.txt"
fi
rmdir "$LOCK"
echo finished >> "$E/revise_final_codes.txt"
