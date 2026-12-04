#!/usr/bin/env bash
# Story 021 implementation run under the shared lock: parse the new suite, build, --check, then the kart suites.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-021
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/impl_codes.txt"
bash tools/build_native.sh > "$E/impl_build.txt" 2>&1; echo "build $?" >> "$E/impl_codes.txt"
bash tools/build_native.sh --check > "$E/impl_check.txt" 2>&1; echo "check $?" >> "$E/impl_codes.txt"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/unit/kart/kart_body_platform_test.gd > "$E/impl_parse.txt" 2>&1; echo "parse $?" >> "$E/impl_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/kart --ignoreHeadlessMode --continue > "$E/impl_unit.txt" 2>&1; echo "unit $?" >> "$E/impl_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/impl_unit.txt" | grep -E 'Overall Summary| FAILED ' >> "$E/impl_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/impl_codes.txt"
