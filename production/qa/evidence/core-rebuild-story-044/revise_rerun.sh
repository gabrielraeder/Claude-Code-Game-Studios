#!/usr/bin/env bash
# Story 044 revise re-run of the two gate parts that failed outside story 044's files (course_builder_gates_test, and
# native_negative greps_course_pipeline_limits; story 028/029 work in progress). Waits up to 30 min for src/core/course,
# tests/unit/course and tools/core_greps.sh to have no uncommitted change, then re-runs the full unit suite and the
# native_negative regression check under the lock. Results in revise_rerun_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-044
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
for _ in $(seq 1 180); do [ -z "$(git status --short src/core/course tests/unit/course tools/core_greps.sh)" ] && break; sleep 10; done
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_rerun_codes.txt"
echo "head $(git rev-parse --short HEAD) course_dirty_lines $(git status --short src/core/course tests/unit/course tools/core_greps.sh | wc -l)" >> "$E/revise_rerun_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/revise_rerun_unit.txt" 2>&1; echo "unit $?" >> "$E/revise_rerun_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_rerun_unit.txt" | grep -E 'Overall Summary|golden_hash.* (PASSED|FAILED)|(net_event_codec|race_config)_test.gd > .* FAILED|FAILED [0-9]' >> "$E/revise_rerun_codes.txt"
PORT=24690 CHECKS=native_negative bash tools/regression.sh "$E/revise_rerun_regression" > "$E/revise_rerun_regression.txt" 2>&1; echo "regression native_negative $?" >> "$E/revise_rerun_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/revise_rerun_codes.txt"
