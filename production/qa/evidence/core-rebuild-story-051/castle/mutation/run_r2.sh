#!/usr/bin/env bash
# Story 051 Castle round 2 (Git bash). Lock hold 1: the story suite on the reviewed tree (baseline), then mutants C5, C6
# (GDScript, CourseData.pack_native) and C5b (native: applied, built, tested, restored and rebuilt inside this hold).
# Lock hold 2: the gates. Backups are the CURRENT files, so a restore puts any other agent's work back byte for byte.
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad; L=$S/godot.lock; M=$S/s051/r2/mut; E=$M/out; G=$S/s051/r2/gates
mkdir -p $E $G
GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
FILES="native/src/course/course_tables.cpp src/core/course/course_data.gd"
backup() { for f in $FILES; do cp $f $M/$(basename $f).orig; done; }
restore() { for f in $FILES; do cp $M/$(basename $f).orig $f; done; }
check() { for f in $FILES; do cmp -s $M/$(basename $f).orig $f && echo "cmp OK $f" || echo "cmp DIFF $f"; done; }
suite() { timeout 3000 "$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/integration/race/castle_laps_respawn_test.gd --continue --ignoreHeadlessMode >> $1 2>&1; }
failed() { sed 's/\x1b\[[0-9;]*m//g' $1 | grep -E "> test_.* FAILED" | sed 's/.*> \(test_[a-z0-9_]*\).*/\1/' | sort -u | tr '\n' ' '; }
until mkdir $L 2>/dev/null; do sleep 5; done
backup
trap 'restore; rmdir $L 2>/dev/null' EXIT
X=$E/results.txt; : > $X
git diff --stat -- native/ > $E/native_diff_before.txt
bash tools/build_native.sh --check > $E/pre_check.txt 2>&1; echo "pre_check exit=$? $(date +%T)" >> $X
suite $E/baseline_suite.txt; echo "baseline failed: $(failed $E/baseline_suite.txt)" >> $X
for id in C5_branch_key_gate_not_credited C6_branch_s_mapping_offset C5b_last_key_group_never_credited; do
  echo "$id start $(date +%T)" >> $X
  false \
    || python production/qa/evidence/core-rebuild-story-051/castle/mutation/mutate_r2.py $id > $E/$id.txt 2>&1 || { echo "$id APPLY_FAILED" >> $X; restore; continue; }
  case $id in C5b_*) bash tools/build_native.sh > $E/$id.build.txt 2>&1 || { echo "$id BUILD_FAILED" >> $X; restore; bash tools/build_native.sh > $E/$id.rebuild.txt 2>&1; continue; } ;; esac
  suite $E/$id.txt
  echo "$id failed: $(failed $E/$id.txt)" >> $X
  restore
  check >> $X
done
restore
bash tools/build_native.sh > $E/restore_build.txt 2>&1; echo "restore_build exit=$? $(date +%T)" >> $X
bash tools/build_native.sh --check > $E/restore_check.txt 2>&1; echo "restore_check exit=$?" >> $X
check >> $X
git diff --stat -- native/ > $E/native_diff_after.txt; echo "native diff before/after identical: $(cmp -s $E/native_diff_before.txt $E/native_diff_after.txt && echo yes || echo NO)" >> $X
trap - EXIT
rmdir $L
# Lock hold 2: gates.
X=$G/exits.txt; : > $X
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'rmdir $L 2>/dev/null' EXIT
echo "head $(git rev-parse --short HEAD) start $(date +%T)" >> $X
"$GODOT" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/integration/race/castle_laps_respawn_test.gd res://tests/integration/race/race_autopilot.gd > $G/parse_check.txt 2>&1; echo "parse_check $?" >> $X
bash tools/build_native.sh --check > $G/build_native_check.txt 2>&1; echo "build_native_check $?" >> $X
bash tools/core_greps.sh > $G/core_greps.txt 2>&1; echo "core_greps $?" >> $X
bash tools/native_exit_safety.sh > $G/native_exit_safety.txt 2>&1; echo "native_exit_safety $?" >> $X
run() { timeout 3000 "$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/$1 --continue --ignoreHeadlessMode > $G/$2.txt 2>&1; echo "$2 $?" >> $X; }
run unit unit
for d in race course kart networking drive_test; do run integration/$d integration_$d; done
PORT=24690 bash tools/regression.sh $G/regression > $G/regression.txt 2>&1; echo "regression $?" >> $X
git diff --stat -- native/ > $G/native_diff.txt
echo "end $(date +%T)" >> $X
