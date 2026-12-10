#!/usr/bin/env bash
# Story 051 part 2 mutation run (Git bash). Each mutant: apply, build, run the story suite and the platform unit suite, restore.
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
L=$S/godot.lock; M=$S/s051/mut3; E=production/qa/evidence/core-rebuild-story-051/part2/mutation
GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
cp native/src/race/race_sim.cpp $M/race_sim.cpp.orig; cp native/src/kart/kart_body.cpp $M/kart_body.cpp.orig
restore() { cp $M/race_sim.cpp.orig native/src/race/race_sim.cpp; cp $M/kart_body.cpp.orig native/src/kart/kart_body.cpp; }
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'restore; rmdir $L 2>/dev/null' EXIT
: > $E/results.txt
for id in P1a_depth_trigger_on_course P1b_airtime_one_tick_late P2_frozen_not_zeroed P3_teleport_during_fall P4_finish_input_not_cleared P5_finish_tick_not_ranked P6_respawned_bit_not_set P7_depth_zero_accepted P8_release_carries_one_tick_only; do
  echo "$id start $(date +%T)" >> $E/results.txt
  python $M/mutate.py $id > $E/$id.txt 2>&1 || { echo "$id APPLY_FAILED" >> $E/results.txt; restore; continue; }
  bash tools/build_native.sh > $E/$id.build.txt 2>&1 || { echo "$id BUILD_FAILED" >> $E/results.txt; restore; continue; }
  for t in integration/race/castle_laps_respawn_test.gd unit/kart/kart_body_platform_test.gd; do
    timeout 900 "$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/$t --continue --ignoreHeadlessMode >> $E/$id.txt 2>&1
  done
  failed=$(sed 's/\x1b\[[0-9;]*m//g' $E/$id.txt | grep -E "> test_.* FAILED" | sed 's/.*> \(test_[a-z0-9_]*\).*/\1/' | sort -u | tr '\n' ' ')
  echo "$id failed: $failed" >> $E/results.txt
  restore
done
restore
bash tools/build_native.sh > $E/restore_build.txt 2>&1; echo "restore_build exit=$? $(date +%T)" >> $E/results.txt
bash tools/build_native.sh --check > $E/restore_check.txt 2>&1; echo "restore_check exit=$?" >> $E/results.txt
git diff -- native src tests > $E/after-git-diff.txt; echo "after_git_diff_bytes=$(wc -c < $E/after-git-diff.txt)" >> $E/results.txt
