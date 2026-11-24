#!/usr/bin/env bash
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-012
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
while tasklist 2>/dev/null | grep -qi "Godot_v4\|scons"; do ping -n 6 127.0.0.1 >/dev/null; done
bash tools/build_native.sh --check > $E/final_check.txt 2>&1; echo "check $?" > $E/final_codes.txt
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/unit/race/race_sim_drive_wiring_test.gd res://tests/unit/race/race_sim_factory_test.gd res://tools/bench_first_slice.gd > $E/final_parse.txt 2>&1; echo "parse $?" >> $E/final_codes.txt
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > $E/final_unit.txt 2>&1; echo "unit $?" >> $E/final_codes.txt
bash tools/build_native.sh --check > $E/final_commands_test.txt 2>&1 && "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests --ignoreHeadlessMode >> $E/final_commands_test.txt 2>&1; echo "commands.test $?" >> $E/final_codes.txt
bash tools/core_greps.sh > $E/final_core_greps.txt 2>&1; echo "core_greps $?" >> $E/final_codes.txt
bash tools/regression.sh $E/regression_final > $E/final_regression.txt 2>&1; echo "regression $?" >> $E/final_codes.txt
echo finished >> $E/final_codes.txt
