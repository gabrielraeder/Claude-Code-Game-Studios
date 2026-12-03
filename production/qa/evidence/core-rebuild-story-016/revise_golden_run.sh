#!/usr/bin/env bash
# Story 016 revise: the golden-hash test run twice in two processes (determinism), then the drive, kart and race suites.
# The caller holds the shared lock. Results in revise_golden_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-016
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
: > "$E/revise_golden_codes.txt"
echo "old e657fbd792faedb0c509a4bb2fb176802cadc609f7bf4f66c6ace4d89055ee28" >> "$E/revise_golden_codes.txt"
echo "new 1714af9cda79222b64eff3edd6a6bb7181f44af823f45ae4c13bfe3e785899fc (reason: story 016 grounded steering; the scripted driver steers)" >> "$E/revise_golden_codes.txt"
for run in 1 2; do
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/race/race_sim_drive_wiring_test.gd --ignoreHeadlessMode > "$E/revise_golden_run$run.txt" 2>&1; echo "golden_run$run $?" >> "$E/revise_golden_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/revise_golden_run$run.txt" | grep -E 'golden_hash.* (PASSED|FAILED)|golden hash changed|Overall Summary' >> "$E/revise_golden_codes.txt"
done
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive -a res://tests/unit/kart -a res://tests/unit/race --ignoreHeadlessMode --continue > "$E/revise_dev_unit2.txt" 2>&1; echo "unit $?" >> "$E/revise_golden_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_dev_unit2.txt" | grep -E 'Overall Summary| FAILED' >> "$E/revise_golden_codes.txt"
