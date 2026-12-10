#!/usr/bin/env bash
# Story 051 revise gates, second pass after the bench fix (commit after 81f038f6 changes tools/bench_race_stage7.gd only):
# parse check, build --check, core_greps, native_exit_safety, regression, bench x3. Unit/integration results in exits.txt
# (head 81f038f6) stand: the changed file is a tools/ bench no suite loads, and the DLL is unchanged (build --check).
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad; L=$S/godot.lock
R=production/qa/evidence/core-rebuild-story-051/revise; G=$R/gates; B=$R/bench; X=$G/exits2.txt; : > $X
GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'rmdir $L 2>/dev/null' EXIT
echo "head $(git rev-parse --short HEAD) start $(date +%T)" >> $X
"$GODOT" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/integration/race/castle_laps_respawn_test.gd res://tests/integration/race/race_autopilot.gd res://tools/bench_race_stage7.gd > $G/parse_check2.txt 2>&1; echo "parse_check $?" >> $X
bash tools/build_native.sh --check > $G/build_native_check2.txt 2>&1; echo "build_native_check $?" >> $X
bash tools/core_greps.sh > $G/core_greps2.txt 2>&1; echo "core_greps $?" >> $X
bash tools/native_exit_safety.sh > $G/native_exit_safety2.txt 2>&1; echo "native_exit_safety $?" >> $X
bash tools/regression.sh $G/regression2 > $G/regression2.txt 2>&1; echo "regression $?" >> $X
for i in 1 2 3; do "$GODOT" --headless --path . -s res://tools/bench_race_stage7.gd -- --out=$B/bench_race_stage7-run$i.txt > $B/bench_race_stage7-run$i.log 2>&1; echo "bench_run$i $?" >> $X; done
cp addons/dogworks_core/bin/build_hash.txt $B/build_hash.txt
echo "end $(date +%T)" >> $X
