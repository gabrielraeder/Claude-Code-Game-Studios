#!/usr/bin/env bash
# Story 051 Castle mutation run (Git bash). Holds godot.lock for the whole run. Each mutant: back up, apply, build when
# native, run the story suite, restore from the backup and cmp. Story 070 has uncommitted native edits in race_sim.cpp:
# the backups are the CURRENT files, so a restore puts 070's work back byte for byte.
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad; L=$S/godot.lock; M=$S/s051/castle/mut
E=$M/out; mkdir -p $E
GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
FILES="native/src/course/course_tables.cpp native/src/race/race_sim.cpp src/core/course/course_data.gd"
until mkdir $L 2>/dev/null; do sleep 5; done
backup() { for f in $FILES; do cp $f $M/$(basename $f).orig; done; }
restore() { for f in $FILES; do cp $M/$(basename $f).orig $f; done; }
check() { for f in $FILES; do cmp -s $M/$(basename $f).orig $f && echo "cmp OK $f" || echo "cmp DIFF $f"; done; }
backup
trap 'restore; rmdir $L 2>/dev/null' EXIT
: > $E/results.txt
bash tools/build_native.sh --check > $E/pre_check.txt 2>&1; echo "pre_check exit=$? $(date +%T)" >> $E/results.txt
for id in C1_key_groups_ignored_at_the_line C2_wrapped_refusal_labelled_as_cheat C3_mirror_writes_the_cached_poses C4_rank_written_as_order; do
  echo "$id start $(date +%T)" >> $E/results.txt
  python $M/mutate.py $id > $E/$id.txt 2>&1 || { echo "$id APPLY_FAILED" >> $E/results.txt; restore; continue; }
  case $id in C3_*) ;; *) bash tools/build_native.sh > $E/$id.build.txt 2>&1 || { echo "$id BUILD_FAILED" >> $E/results.txt; restore; continue; } ;; esac
  timeout 3000 "$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/integration/race/castle_laps_respawn_test.gd --continue --ignoreHeadlessMode >> $E/$id.txt 2>&1
  failed=$(sed 's/\x1b\[[0-9;]*m//g' $E/$id.txt | grep -E "> test_.* FAILED" | sed 's/.*> \(test_[a-z0-9_]*\).*/\1/' | sort -u | tr '\n' ' ')
  echo "$id failed: $failed" >> $E/results.txt
  restore
  check >> $E/results.txt
done
restore
bash tools/build_native.sh > $E/restore_build.txt 2>&1; echo "restore_build exit=$? $(date +%T)" >> $E/results.txt
bash tools/build_native.sh --check > $E/restore_check.txt 2>&1; echo "restore_check exit=$?" >> $E/results.txt
check >> $E/results.txt
