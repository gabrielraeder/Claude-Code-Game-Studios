#!/usr/bin/env bash
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-012
while tasklist 2>/dev/null | grep -qi "Godot_v4\|scons"; do ping -n 6 127.0.0.1 >/dev/null; done
"C:/Godot/Godot_v4.8-beta3_win64_console.exe" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tools/bench_first_slice.gd > $E/final_parse2.txt 2>&1; echo "parse2 $?" > $E/rerun_codes.txt
CHECKS="native_negative core_greps item_net" bash tools/regression.sh $E/regression_rerun > $E/rerun_regression.txt 2>&1; echo "regression_rerun $?" >> $E/rerun_codes.txt
echo finished >> $E/rerun_codes.txt
