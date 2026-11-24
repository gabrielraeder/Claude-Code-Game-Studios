#!/usr/bin/env bash
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-012
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
waitq() { while tasklist 2>/dev/null | grep -qi "Godot_v4\|scons"; do ping -n 6 127.0.0.1 >/dev/null; done; }
: > $E/finalb_codes.txt
waitq; bash tools/build_native.sh --check > $E/finalb_check.txt 2>&1; echo "check $?" >> $E/finalb_codes.txt
waitq; "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/unit/race/race_sim_drive_wiring_test.gd res://tools/bench_first_slice.gd res://tools/race_sim_exit_probe.gd > $E/finalb_parse.txt 2>&1; echo "parse $?" >> $E/finalb_codes.txt
bash tools/core_greps.sh > $E/finalb_core_greps.txt 2>&1; echo "core_greps $?" >> $E/finalb_codes.txt
waitq; bash tools/native_exit_safety.sh $E/finalb_exit > $E/finalb_native_exit.txt 2>&1; echo "native_exit $?" >> $E/finalb_codes.txt
waitq; "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > $E/finalb_unit.txt 2>&1; echo "unit $?" >> $E/finalb_codes.txt
waitq; bash tools/build_native.sh --check > $E/finalb_commands_test.txt 2>&1 && "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests --ignoreHeadlessMode >> $E/finalb_commands_test.txt 2>&1; echo "commands.test $?" >> $E/finalb_codes.txt
waitq; bash tools/regression.sh $E/regression_finalb > $E/finalb_regression.txt 2>&1; echo "regression $?" >> $E/finalb_codes.txt
echo finished >> $E/finalb_codes.txt
