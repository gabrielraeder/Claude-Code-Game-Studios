#!/usr/bin/env bash
# Story 030: parse the story's files and run tests/unit/course under the shared lock. Usage: course_run.sh <tag>
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-030
T=${1:-run}
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/${T}_codes.txt"; : > "$E/${T}_parse.txt"
for f in src/core/course/course_builder.gd src/core/course/course_build_context.gd src/core/course/course_build_settings.gd tests/unit/course/course_builder_fixtures.gd tests/unit/course/course_builder_gates_test.gd tests/unit/course/course_builder_routes_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/${T}_parse.txt" 2>&1; echo "parse $f $?" >> "$E/${T}_codes.txt"
done
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/course --continue --ignoreHeadlessMode > "$E/${T}_course.txt" 2>&1; echo "course $?" >> "$E/${T}_codes.txt"
rmdir "$LOCK"
sed 's/\x1b\[[0-9;]*m//g' "$E/${T}_course.txt" | grep -E ' FAILED|Overall Summary|stale native' | head -60 >> "$E/${T}_codes.txt"
echo finished >> "$E/${T}_codes.txt"
