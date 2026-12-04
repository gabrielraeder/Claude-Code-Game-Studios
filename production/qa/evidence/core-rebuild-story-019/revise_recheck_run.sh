#!/usr/bin/env bash
# Story 019 revise recheck, under the shared lock: the full unit run aborted (exit 105) on a parse error in another story's
# untracked files (tests/unit/networking/remote_kart_view_test.gd, story 046 in progress) and native_negative failed one
# case of story 029's course grep rule. Re-runs: the full unit suite, the drive/race/kart suites alone, native_negative alone.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-019
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_recheck_codes.txt"
echo "head $(git rev-parse --short HEAD); outside work in progress: $(git status --short src/networking tests/unit/networking src/core/course tools | tr '\n' ' ')" >> "$E/revise_recheck_codes.txt"
bash tools/build_native.sh --check > "$E/revise_recheck_check.txt" 2>&1; echo "check $?" >> "$E/revise_recheck_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/revise_recheck_unit.txt" 2>&1; echo "unit_full $?" >> "$E/revise_recheck_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_recheck_unit.txt" | grep -E 'Overall Summary| FAILED |Abnormal exit' >> "$E/revise_recheck_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive -a res://tests/unit/race -a res://tests/unit/kart -a res://tests/unit/native --ignoreHeadlessMode > "$E/revise_recheck_unit_story.txt" 2>&1; echo "unit_drive_race_kart_native $?" >> "$E/revise_recheck_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_recheck_unit_story.txt" | grep -E 'Overall Summary| FAILED |golden_hash.* (PASSED|FAILED)' >> "$E/revise_recheck_codes.txt"
bash tools/native_negative_checks.sh "$E/revise_recheck_native_negative" > "$E/revise_recheck_native_negative.txt" 2>&1; echo "native_negative $?" >> "$E/revise_recheck_codes.txt"
grep -E '^FAIL' "$E/revise_recheck_native_negative.txt" >> "$E/revise_recheck_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/revise_recheck_codes.txt"
