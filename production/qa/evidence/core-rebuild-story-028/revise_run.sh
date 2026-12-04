#!/usr/bin/env bash
# Story 028 revise gates on the final source, under the shared lock. Results in revise_codes.txt.
# Native: only `build_native.sh --check` (this story changes no native code). Port 24690 for the regression (never 24680).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-028
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_codes.txt"
: > "$E/revise_parse.txt"
echo "head $(git rev-parse --short HEAD) course_diff_lines $(git diff HEAD -- src/core/course tests/unit/course assets/data/core/course_tuning.tres assets/data/core/course_build_settings.tres | wc -l)" >> "$E/revise_codes.txt"
for f in src/core/course/course_data.gd src/core/course/course_route.gd src/core/course/route_sample.gd src/core/course/route_location.gd src/core/course/course_gate.gd src/core/course/course_tuning.gd src/core/course/course_build_settings.gd tests/unit/course/course_data_schema_test.gd tests/unit/course/course_fixtures.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/revise_parse.txt" 2>&1; echo "parse $f $?" >> "$E/revise_codes.txt"
done
bash tools/build_native.sh --check > "$E/revise_native_check.txt" 2>&1; echo "native_check $?" >> "$E/revise_codes.txt"
bash tools/core_greps.sh > "$E/revise_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/revise_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/revise_unit.txt" 2>&1; echo "unit $?" >> "$E/revise_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_unit.txt" | grep -E 'Overall Summary|golden_hash.* (PASSED|FAILED)' >> "$E/revise_codes.txt"
PORT=24690 bash tools/regression.sh "$E/revise_regression" > "$E/revise_regression.txt" 2>&1; echo "regression $?" >> "$E/revise_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/revise_codes.txt"
