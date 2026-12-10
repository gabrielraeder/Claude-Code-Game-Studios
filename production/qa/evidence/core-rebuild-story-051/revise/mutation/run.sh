#!/usr/bin/env bash
# Story 051 revise mutation run (Git bash). Each mutant: apply, build, run the story suite, restore. Then rebuild + check.
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
L=$S/godot.lock; M=$S/s051/mut2; E=production/qa/evidence/core-rebuild-story-051/revise/mutation
GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
cp native/src/race/race_sim.cpp $M/race_sim.cpp.orig
restore() { cp $M/race_sim.cpp.orig native/src/race/race_sim.cpp; }
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'restore; rmdir $L 2>/dev/null' EXIT
: > $E/results.txt
for id in R1_remote_slot_lap_not_written R2_lap_key_ignored_in_ranking R3_lap_over_distance_reversed R4_over_12_message_limit_wrong; do
  echo "$id start $(date +%T)" >> $E/results.txt
  python $M/mutate.py $id > $E/$id.txt 2>&1 || { echo "$id APPLY_FAILED" >> $E/results.txt; restore; continue; }
  bash tools/build_native.sh > $E/$id.build.txt 2>&1 || { echo "$id BUILD_FAILED" >> $E/results.txt; restore; continue; }
  timeout 900 "$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/integration/race/castle_laps_respawn_test.gd --continue --ignoreHeadlessMode >> $E/$id.txt 2>&1
  rc=$?
  failed=$(sed 's/\x1b\[[0-9;]*m//g' $E/$id.txt | grep -E "> test_.* FAILED" | sed 's/.*> \(test_[a-z0-9_]*\).*/\1/' | tr '\n' ' ')
  echo "$id exit=$rc failed: $failed" >> $E/results.txt
  restore
done
restore
bash tools/build_native.sh > $E/restore_build.txt 2>&1; echo "restore_build exit=$? $(date +%T)" >> $E/results.txt
bash tools/build_native.sh --check > $E/restore_check.txt 2>&1; echo "restore_check exit=$?" >> $E/results.txt
git diff -- native src tests > $E/after-git-diff.txt; echo "after_git_diff_bytes=$(wc -c < $E/after-git-diff.txt)" >> $E/results.txt
