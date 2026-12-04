#!/usr/bin/env bash
# TD-024 implementation run under the shared lock: build, --check, parse the changed .gd files, then the race and kart suites
# (--continue). Codes in impl_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/td-024
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/impl_codes.txt"
: > "$E/impl_parse.txt"
bash tools/build_native.sh > "$E/impl_build.txt" 2>&1; echo "build $?" >> "$E/impl_codes.txt"
bash tools/build_native.sh --check > "$E/impl_check.txt" 2>&1; echo "check $?" >> "$E/impl_codes.txt"
for f in src/core/race_layout.gd tests/unit/race/race_layout_test.gd tests/unit/kart/kart_types_and_pack_native_test.gd tests/unit/race/race_sim_snapshot_fields_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/impl_parse.txt" 2>&1; echo "parse $f $?" >> "$E/impl_codes.txt"
done
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/race -a res://tests/unit/kart --ignoreHeadlessMode --continue > "$E/impl_unit.txt" 2>&1; echo "unit $?" >> "$E/impl_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/impl_unit.txt" | grep -E 'Overall Summary| FAILED |golden' >> "$E/impl_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/impl_codes.txt"
