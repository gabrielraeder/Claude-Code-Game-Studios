#!/usr/bin/env bash
# Story 016 development run (the caller already holds the shared lock): import (the new suite's .uid), parse, the drive
# and race suites. Results in dev_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-016
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
: > "$E/dev_codes.txt"
"$G" --headless --path . --import > "$E/dev_import.txt" 2>&1; echo "import $?" >> "$E/dev_codes.txt"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/unit/drive/drive_drift_test.gd > "$E/dev_parse.txt" 2>&1; echo "parse $?" >> "$E/dev_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive -a res://tests/unit/race --ignoreHeadlessMode > "$E/dev_unit.txt" 2>&1; echo "unit $?" >> "$E/dev_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/dev_unit.txt" | grep -E 'Overall Summary|FAILED|golden_hash' >> "$E/dev_codes.txt"
