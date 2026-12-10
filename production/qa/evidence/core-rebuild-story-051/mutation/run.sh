#!/usr/bin/env bash
# Story 051 mutation run (Git bash). Each mutant: apply, build if native, run the story suite, restore.
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
L=$S/godot.lock; M=$S/s051/mut; E=production/qa/evidence/core-rebuild-story-051/mutation
GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
cp native/src/race/race_sim.cpp $M/race_sim.cpp.orig; cp src/core/course/course_data.gd $M/course_data.gd.orig
restore() { cp $M/race_sim.cpp.orig native/src/race/race_sim.cpp; cp $M/course_data.gd.orig src/core/course/course_data.gd; }
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'restore; rmdir $L 2>/dev/null' EXIT
for id in ${IDS:-M1_prog_lap_not_written M2_rank_reversed M3a_rank_skipped_on_tick_0 M3b_rank_skipped_on_odd_ticks M4a_mirror_gates_not_reflected M4b_mirror_writes_the_cached_course M5_over_12_refusal_removed}; do
  python $M/mutate.py $id > $E/$id.txt 2>&1 || { echo "$id APPLY_FAILED" >> $E/results.txt; restore; continue; }
  case $id in M4*) ;; *) bash tools/build_native.sh >> $E/$id.build.txt 2>&1 || { echo "$id BUILD_FAILED" >> $E/results.txt; restore; continue; } ;; esac
  timeout 900 "$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/integration/race/castle_laps_respawn_test.gd --continue --ignoreHeadlessMode >> $E/$id.txt 2>&1
  rc=$?
  failed=$(sed 's/\x1b\[[0-9;]*m//g' $E/$id.txt | grep -E "> test_.* FAILED" | sed 's/.*> \(test_[a-z0-9_]*\).*/\1/' | tr '\n' ' ')
  echo "$id exit=$rc failed: $failed" >> $E/results.txt
  restore
done
[ -n "$NOBUILD" ] && exit 0
bash tools/build_native.sh > $E/restore_build.txt 2>&1; echo "restore_build exit=$?" >> $E/results.txt
bash tools/build_native.sh --check > $E/restore_check.txt 2>&1; echo "restore_check exit=$?" >> $E/results.txt
