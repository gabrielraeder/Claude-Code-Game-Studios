#!/usr/bin/env bash
# Story 014 revision final gates (second pass, after moving the native assertion out of the registries suite: the first
# pass, revise_run.sh, failed core_greps rule "native suites call the shared hash helper"). Under the shared lock.
# Results in revise_final_codes.txt. Native sources unchanged since revise_run.sh rebuilt them; --check proves the DLLs match.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-014
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_final_codes.txt"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/unit/collision/surface_and_wall_registries_test.gd > "$E/revise_final_parse.txt" 2>&1; echo "parse $?" >> "$E/revise_final_codes.txt"
bash tools/build_native.sh --check > "$E/revise_final_check.txt" 2>&1; echo "check $?" >> "$E/revise_final_codes.txt"
bash tools/core_greps.sh > "$E/revise_final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/revise_final_codes.txt"
bash tools/native_exit_safety.sh "$E/revise_final_exit_safety" > "$E/revise_final_exit_safety.txt" 2>&1; echo "exit_safety $?" >> "$E/revise_final_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/revise_final_unit.txt" 2>&1; echo "unit $?" >> "$E/revise_final_codes.txt"
PORT=24690 bash tools/regression.sh "$E/revise_final_regression" > "$E/revise_final_regression.txt" 2>&1; echo "regression $?" >> "$E/revise_final_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/revise_final_codes.txt"
