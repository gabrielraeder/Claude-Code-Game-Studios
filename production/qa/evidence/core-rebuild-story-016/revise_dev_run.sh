#!/usr/bin/env bash
# Story 016 revise development run (the caller holds the shared lock): import (new suite .uid), parse, the drive, kart and
# race suites. Results in revise_dev_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-016
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
: > "$E/revise_dev_codes.txt"
"$G" --headless --path . --import > "$E/revise_dev_import.txt" 2>&1; echo "import $?" >> "$E/revise_dev_codes.txt"
: > "$E/revise_dev_parse.txt"
for f in tests/unit/drive/drive_drift_test.gd tests/unit/drive/drive_steer_test.gd tests/unit/kart/vehicle_data_fork_test.gd src/data/vehicle_stats.gd tests/unit/race/race_sim_drive_wiring_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/revise_dev_parse.txt" 2>&1; echo "parse $f $?" >> "$E/revise_dev_codes.txt"
done
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive -a res://tests/unit/kart -a res://tests/unit/race --ignoreHeadlessMode --continue > "$E/revise_dev_unit.txt" 2>&1; echo "unit $?" >> "$E/revise_dev_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_dev_unit.txt" | grep -E 'Overall Summary| FAILED|golden hash changed' >> "$E/revise_dev_codes.txt"
