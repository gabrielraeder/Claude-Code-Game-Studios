#!/usr/bin/env bash
# Story 051 Castle gates (Git bash), then the Castle bench row. Holds godot.lock for the whole run. Full logs to scratch.
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad; L=$S/godot.lock
G=$S/s051/castle/gates; B=$S/s051/castle/bench; mkdir -p $G $B; X=$G/exits.txt; : > $X
GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'rmdir $L 2>/dev/null' EXIT
echo "head $(git rev-parse --short HEAD) start $(date +%T)" >> $X
"$GODOT" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/integration/race/castle_laps_respawn_test.gd res://tests/integration/race/race_autopilot.gd res://tools/bench_race_stage7.gd > $G/parse_check.txt 2>&1; echo "parse_check $?" >> $X
bash tools/build_native.sh --check > $G/build_native_check.txt 2>&1; echo "build_native_check $?" >> $X
bash tools/core_greps.sh > $G/core_greps.txt 2>&1; echo "core_greps $?" >> $X
bash tools/native_exit_safety.sh > $G/native_exit_safety.txt 2>&1; echo "native_exit_safety $?" >> $X
run() { timeout 3000 "$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/$1 --continue --ignoreHeadlessMode > $G/$2.txt 2>&1; echo "$2 $?" >> $X; }
run unit unit
for d in race course kart networking drive_test pipeline; do run integration/$d integration_$d; done
PORT=24690 bash tools/regression.sh $G/regression > $G/regression.txt 2>&1; echo "regression $?" >> $X
"$GODOT" --headless --path . -s res://tools/bench_race_stage7.gd -- --out=$B/bench_race_stage7-castle.txt --track=castle_circuit > $B/bench_race_stage7-castle.log 2>&1; echo "bench_castle $?" >> $X
cp addons/dogworks_core/bin/build_hash.txt $B/build_hash.txt 2>/dev/null
echo "end $(date +%T)" >> $X
