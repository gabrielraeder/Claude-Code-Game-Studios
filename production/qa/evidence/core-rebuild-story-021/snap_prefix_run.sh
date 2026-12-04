#!/usr/bin/env bash
# Story 021 follow-up (owner decision 2026-12-04, knock snaps to exactly zero): the new test watched failing against the
# unfixed native build (the build at HEAD, no snap) before the fix goes in. Run while holding godot.lock (taken by the caller).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-021
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
: > "$E/snap_prefix_codes.txt"
echo "head $(git rev-parse --short HEAD) native_diff_lines $(git diff -- native/ | wc -l)" >> "$E/snap_prefix_codes.txt"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/unit/kart/kart_body_platform_test.gd > "$E/snap_prefix_parse.txt" 2>&1; echo "parse $?" >> "$E/snap_prefix_codes.txt"
bash tools/build_native.sh --check > "$E/snap_prefix_check.txt" 2>&1; echo "check $?" >> "$E/snap_prefix_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/kart/kart_body_platform_test.gd --ignoreHeadlessMode > "$E/snap_prefix_unit.txt" 2>&1 < /dev/null; echo "unit $?" >> "$E/snap_prefix_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/snap_prefix_unit.txt" | grep -E 'Overall Summary| FAILED|knock_decays_to_exactly_zero' >> "$E/snap_prefix_codes.txt"
echo finished >> "$E/snap_prefix_codes.txt"
