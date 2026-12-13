#!/usr/bin/env bash
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
P=$S/s070/ac3/pipe
GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
R=/c/writechoice/Claude-Code-Game-Studios
cd $R || exit 2
EV=$R/production/qa/evidence/core-rebuild-story-070
EVW=C:/writechoice/Claude-Code-Game-Studios/production/qa/evidence/core-rebuild-story-070
mkdir -p $EV/ac3 $EV/gates_ac3 $EV/mutation $EV/drive $EV/bench
ST=$P/pipeline.status
lock() { until mkdir $S/godot.lock 2>/dev/null; do sleep 5; done; echo "lock $1 $(date)" >> $ST; }
unlock() { rmdir $S/godot.lock; echo "unlock $1 $(date)" >> $ST; }
KB=native/src/kart/kart_body.cpp
TEST=res://tests/unit/kart/kart_body_ground_ray_retry_test.gd
gd() { timeout 1800 "$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$1" --ignoreHeadlessMode --continue; }
mutant() { # name, old, new
  lock "mutant $1"
  cmp -s $KB $P/kart_body.cpp.fixed || { echo "kart_body.cpp differs from fixed copy before $1, skip" >> $ST; unlock "$1"; return; }
  python -I -c "import sys;p=sys.argv[1];s=open(p,encoding='utf-8').read();a=sys.argv[2].encode().decode('unicode_escape');b=sys.argv[3].encode().decode('unicode_escape');assert s.count(a)==1,'anchor';open(p,'w',encoding='utf-8',newline='').write(s.replace(a,b))" $KB "$2" "$3" > $P/$1_apply.txt 2>&1
  echo "$1 apply $?" >> $ST
  git diff -- $KB > $EV/mutation/$1_diff.txt
  bash tools/build_native.sh > $P/$1_build.txt 2>&1; echo "$1 build $?" >> $ST
  gd $TEST > $EV/mutation/$1_run.txt 2>&1; echo "$1 run exit $?" >> $ST
  cp $P/kart_body.cpp.fixed $KB
  bash tools/build_native.sh > $P/$1_rebuild.txt 2>&1; echo "$1 restore rebuild $?" >> $ST
  { cmp $KB $P/kart_body.cpp.fixed && echo "IDENTICAL restored $KB"; bash tools/build_native.sh --check | tail -1; } > $EV/mutation/$1_restore.txt 2>&1
  unlock "$1"
}
echo "start $(date)" > $ST
mutant ac3_ma '\t\tif (!hit_valid[i]) {\n\t\t\thit_valid[i] = retry_ground_ray(' '\t\tif (false && !hit_valid[i]) {\n\t\t\thit_valid[i] = retry_ground_ray('
mutant ac3_mb 'if (!found || height > best) {' 'if (!found || height >= best) {'
mutant ac3_mc 'if (!found || height > best) {' 'if (!found) {'
lock restored_run
gd $TEST > $EV/mutation/ac3_restored_run.txt 2>&1; echo "restored run exit $?" >> $ST
unlock restored_run
# Drive (AC2 runner on the fixed DLL)
lock drive
{ git rev-parse HEAD; git status --short native tools tests src assets; } > $EV/drive/head-after.txt
bash tools/build_native.sh --check > $EV/drive/build_native_check-after.txt 2>&1; echo "check exit $?" >> $EV/drive/build_native_check-after.txt
for r in run1 run2; do
  timeout 3000 "$GODOT" --headless --path . -s res://tests/integration/collision/ground_probe_drive_record.gd -- --out=$EVW/drive/drive-after-$r.txt > $P/drive_$r.log 2>&1; echo "drive $r exit $?" >> $ST
done
timeout 3000 "$GODOT" --headless --path . -s res://tests/integration/collision/ground_probe_drive_record.gd -- --out=$EVW/drive/drive-after-norecord.txt --record=0 > $P/drive_norecord.log 2>&1; echo "drive norecord exit $?" >> $ST
unlock drive
{ cmp $EV/drive/drive-after-run1.txt $EV/drive/drive-after-run2.txt && echo "IDENTICAL drive-after-run1.txt drive-after-run2.txt"; sha256sum $EV/drive/drive-after-run1.txt $EV/drive/drive-after-run2.txt; } > $EV/drive/cmp-after.txt 2>&1
{ grep '^SIMHASH' $EV/drive/drive-after-run1.txt > $P/sh1.txt; grep '^SIMHASH' $EV/drive/drive-after-norecord.txt > $P/sh0.txt; diff $P/sh1.txt $P/sh0.txt && echo "IDENTICAL SIMHASH lines: recorded after-run1 vs --record=0 ($(wc -l < $P/sh1.txt) runs)"; } > $EV/drive/simhash_cmp-after.txt 2>&1
# Bench
cp $P/bench_after.gd $EV/bench/bench_probe_budget_after.gd.txt
lock bench
{ echo "HEAD $(git rev-parse HEAD)"; echo "date $(date -Iseconds)"; bash tools/build_native.sh --check; echo "exit $?"; } > $EV/bench/build_native_check-after.txt 2>&1
sha256sum addons/dogworks_core/bin/dogworks_core.windows.template_debug.x86_64.dll > $EV/bench/dll_sha256-after.txt
grep -F "template_debug" addons/dogworks_core/bin/build_hash.txt >> $EV/bench/dll_sha256-after.txt
for i in 1 2 3; do
  "$GODOT" --headless --path . -s $P/bench_after.gd -- --track=test_track --out=$EVW/bench/after-test_track-run$i.txt --csv=$EVW/bench/after-test_track-run$i.csv > $P/bench-tt$i.log 2>&1; echo "exit $?" >> $EV/bench/after-test_track-run$i.txt
done
for i in 1 2; do
  "$GODOT" --headless --path . -s $P/bench_after.gd -- --track=test_track --vehicle=res://assets/data/core/vehicles/war_bike.tres --out=$EVW/bench/after-test_track-war_bike-run$i.txt --csv=$EVW/bench/after-test_track-war_bike-run$i.csv > $P/bench-wb$i.log 2>&1; echo "exit $?" >> $EV/bench/after-test_track-war_bike-run$i.txt
done
"$GODOT" --headless --path . -s $P/bench_after.gd -- --track=castle_circuit --out=$EVW/bench/after-castle_circuit-run1.txt --csv=$EVW/bench/after-castle_circuit-run1.csv > $P/bench-cc1.log 2>&1; echo "exit $?" >> $EV/bench/after-castle_circuit-run1.txt
unlock bench
# Gates
G=$EV/gates_ac3
lock gates
{ git rev-parse HEAD; git status --short; } > $G/head.txt
"$GODOT" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/unit/kart/kart_body_ground_ray_retry_test.gd res://src/core/kart/kart_physics_config.gd res://tests/unit/kart/kart_types_and_pack_native_test.gd res://tools/probe_edge_sweep.gd > $G/parse.txt 2>&1; echo "exit $?" >> $G/parse.txt
bash tools/build_native.sh --check > $G/build_native_check.txt 2>&1; echo "exit $?" >> $G/build_native_check.txt
bash tools/core_greps.sh > $G/core_greps.txt 2>&1; echo "exit $?" >> $G/core_greps.txt
bash tools/native_exit_safety.sh > $G/native_exit_safety.txt 2>&1; echo "exit $?" >> $G/native_exit_safety.txt
for d in collision kart course race; do gd res://tests/integration/$d > $G/integration_$d.txt 2>&1; echo "exit $?" >> $G/integration_$d.txt; done
gd res://tests/unit > $P/unit_full.txt 2>&1; echo "exit $?" >> $P/unit_full.txt
PORT=24690 bash tools/regression.sh > $P/regression_full.txt 2>&1; echo "exit $?" >> $P/regression_full.txt
unlock gates
echo "PIPELINE DONE $(date)" >> $ST
