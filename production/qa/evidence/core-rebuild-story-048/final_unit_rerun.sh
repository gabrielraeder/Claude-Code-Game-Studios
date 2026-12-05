#!/usr/bin/env bash
# Story 048: the full tests/unit run again, minus tests/unit/course/course_progress_test.gd (story 031's untracked file,
# which does not parse while its native CourseProgress/CourseRuntime is in flight and aborts gdUnit discovery), plus
# tests/integration/networking. Takes and releases the shared Godot lock.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-048
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd \
  -a res://tests/unit/collision -a res://tests/unit/data -a res://tests/unit/drive -a res://tests/unit/kart \
  -a res://tests/unit/native -a res://tests/unit/networking -a res://tests/unit/race \
  -a res://tests/unit/course/course_builder_gates_test.gd -a res://tests/unit/course/course_builder_routes_test.gd \
  -a res://tests/unit/course/course_data_schema_test.gd -a res://tests/integration/networking \
  --continue --ignoreHeadlessMode > "$E/final_unit_rerun.txt" 2>&1
echo "exit $?" > "$E/final_unit_rerun_summary.txt"
rmdir "$LOCK"
sed 's/\x1b\[[0-9;]*m//g' "$E/final_unit_rerun.txt" | grep -E 'Overall Summary|Executed test|> test_.* FAILED|Abnormal|Parse Error' | sort -u >> "$E/final_unit_rerun_summary.txt"
