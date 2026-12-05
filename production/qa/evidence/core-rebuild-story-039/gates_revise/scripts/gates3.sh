#!/usr/bin/env bash
# Story 039 revise gates on HEAD (2026-12-05): runfix5.sh (regenerated fixtures, determinism and uid phases), mutate3.py (N01-N14). Each Godot/native step takes the lock and releases it right after.
L=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock
O=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s039r
G=C:/Godot/Godot_v4.8-beta3_win64_console.exe
R=/c/writechoice/Claude-Code-Game-Studios
E=$R/production/qa/evidence/core-rebuild-story-039/${1:-gates_revise}
mkdir -p $E; cd $R
hdr() { echo "HEAD $(git rev-parse HEAD)"; echo "git status --short src tests tools native:"; git status --short src tests tools native; echo "---"; }
lock() { until mkdir $L 2>/dev/null; do sleep 5; done; }
unlock() { rmdir $L; }
{ hdr; lock; for f in src/pipeline/*.gd tests/unit/pipeline/track_scene_fixtures.gd tests/unit/pipeline/import_checks_i1_i8_test.gd tests/unit/pipeline/import_checks_i9_i16_test.gd tests/unit/pipeline/track_bake_test.gd; do $G --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://$f 2>&1 | grep -E '^ok:|rror'; done; unlock; } > $E/parse.txt 2>&1
{ hdr; lock; bash tools/build_native.sh --check; echo "exit $?"; unlock; } > $E/build_native_check.txt 2>&1
{ hdr; bash tools/core_greps.sh; echo "exit $?"; } > $E/core_greps.txt 2>&1
{ hdr; lock; bash tools/native_exit_safety.sh; echo "exit $?"; unlock; } > $E/native_exit_safety.txt 2>&1
{ hdr; lock; $G --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode --continue; echo "exit $?"; unlock; } 2>&1 | sed 's/\x1b\[[0-9;]*m//g' > $E/unit_full.txt
{ hdr; lock; $G --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/integration/pipeline --ignoreHeadlessMode --continue; echo "exit $?"; unlock; } 2>&1 | sed 's/\x1b\[[0-9;]*m//g' > $E/integration_pipeline.txt
{ hdr; lock; PORT=24690 bash tools/regression.sh $E/regression; echo "exit $?"; unlock; } > $E/regression.txt 2>&1
bash $O/runfix5.sh g$(date +%H%M%S) $E/fixture_import
{ hdr; python $O/mutate3.py $E/mutation_raw.txt; cat $E/mutation_raw.txt; } > $E/mutation.txt 2>&1
mkdir -p $E/scripts; cp $O/mutate3.py $O/runfix5.sh $O/gates3.sh $O/kit/expect.py $E/scripts/; for f in deps_read pck_read pkg_check make_pass_glb; do cp $O/kit/$f.gd $E/scripts/$f.gd.txt; done
echo GATES_DONE > $E/done.txt
