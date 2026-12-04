#!/usr/bin/env bash
# Story 017 coverage gaps (tests only) under the shared lock: parse, the drive suites, then full tests/unit. No native source
# changed (native_diff_lines below), so no rebuild and no regression; --check confirms the DLL matches the source.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-017
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/gaps_codes.txt"
echo "head $(git rev-parse --short HEAD) native_diff_lines $(git diff HEAD -- native/ | wc -l)" >> "$E/gaps_codes.txt"
bash tools/build_native.sh --check > "$E/gaps_check.txt" 2>&1; echo "check $?" >> "$E/gaps_codes.txt"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/unit/drive/drive_drift_end_test.gd > "$E/gaps_parse.txt" 2>&1; echo "parse tests/unit/drive/drive_drift_end_test.gd $?" >> "$E/gaps_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive --ignoreHeadlessMode --continue > "$E/gaps_drive_unit.txt" 2>&1; echo "drive_unit $?" >> "$E/gaps_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/gaps_drive_unit.txt" | grep -E 'Overall Summary| FAILED [0-9]+ms' >> "$E/gaps_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/gaps_unit.txt" 2>&1; echo "unit $?" >> "$E/gaps_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/gaps_unit.txt" | grep -E 'Overall Summary|golden_hash.* (PASSED|FAILED)| FAILED [0-9]+ms' >> "$E/gaps_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/gaps_codes.txt"
