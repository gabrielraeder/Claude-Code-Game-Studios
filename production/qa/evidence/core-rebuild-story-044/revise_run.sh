#!/usr/bin/env bash
# Story 044 review-revision gates on the revised source, under the shared lock. Results in revise_codes.txt.
# GDScript-only story (src/networking/, tests/unit/networking/): no native build step; build_native.sh --check still runs
# so the unit run is known to use a DLL matching the sources. Port 24690 for the regression (never 24680).
# If item_net fails in the regression, it is re-run alone (TD-014 flake) and both results are recorded.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-044
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_codes.txt"
: > "$E/revise_parse.txt"
echo "head $(git rev-parse --short HEAD) story_files_diff_lines $(git diff HEAD -- src/networking tests/unit/networking | wc -l)" >> "$E/revise_codes.txt"
for f in src/networking/net_event.gd src/networking/race_slot.gd src/networking/net_event_codec.gd src/networking/race_config.gd \
    tests/unit/networking/net_event_codec_test.gd tests/unit/networking/race_config_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/revise_parse.txt" 2>&1; echo "parse $f $?" >> "$E/revise_codes.txt"
done
bash tools/build_native.sh --check > "$E/revise_check.txt" 2>&1; echo "check $?" >> "$E/revise_codes.txt"
bash tools/core_greps.sh > "$E/revise_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/revise_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/revise_unit.txt" 2>&1; echo "unit $?" >> "$E/revise_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_unit.txt" | grep -E 'Overall Summary|golden_hash.* (PASSED|FAILED)|(net_event_codec|race_config)_test.gd > .* (PASSED|FAILED)|FAILED [0-9]' >> "$E/revise_codes.txt"
PORT=24690 bash tools/regression.sh "$E/revise_regression" > "$E/revise_regression.txt" 2>&1; echo "regression $?" >> "$E/revise_codes.txt"
if grep -qE '^FAIL item_net' "$E/revise_regression.txt"; then
  PORT=24690 CHECKS=item_net bash tools/regression.sh "$E/revise_regression_item_net" > "$E/revise_regression_item_net.txt" 2>&1
  echo "regression item_net rerun $?" >> "$E/revise_codes.txt"
fi
rmdir "$LOCK"
echo finished >> "$E/revise_codes.txt"
