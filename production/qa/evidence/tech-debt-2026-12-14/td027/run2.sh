#!/usr/bin/env bash
# TD-027 gates: unit, integration networking/drive_test/race, core_greps, regression. Lock per step.
set -u
cd /c/writechoice/Claude-Code-Game-Studios
SP=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
OUT=$SP/td/td027
export GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
export PORT=24690
LOCK=$SP/godot.lock
suite() { # $1 dir, $2 log name
  until mkdir $LOCK 2>/dev/null; do sleep 5; done
  "$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "res://tests/$1" --ignoreHeadlessMode --continue > "$OUT/$2.log" 2>&1
  local rc=$?
  rmdir $LOCK
  echo "$2 exit $rc $(grep -E 'Overall Summary|Total time|Executed test suites|Executed test cases' "$OUT/$2.log" | tr -s ' ' | tr '\n' ' ')"
}
suite unit gates_unit
suite integration/networking gates_int_networking
suite integration/drive_test gates_int_drive_test
suite integration/race gates_int_race
until mkdir $LOCK 2>/dev/null; do sleep 5; done
bash tools/core_greps.sh > $OUT/gates_core_greps.log 2>&1; echo "core_greps exit $?"
rmdir $LOCK
until mkdir $LOCK 2>/dev/null; do sleep 5; done
RDIR=$OUT/regression-$(date +%H%M%S)
bash tools/regression.sh "$RDIR" > $OUT/gates_regression.log 2>&1; echo "regression exit $?"
rmdir $LOCK
grep -E "^(PASS|FAIL|WARN|RESULT)" $OUT/gates_regression.log
echo "regdir $RDIR"
