#!/usr/bin/env bash
# Story 040 gates and evidence. Phases take the Godot lock one at a time and release it after each.
# Usage: run_all.sh <phase...>   phases: build tests greps native mutate regression
L=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock
S=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s040
G=C:/Godot/Godot_v4.8-beta3_win64_console.exe
B="C:/Program Files/Blender Foundation/Blender 5.3/blender.exe"
R=/c/writechoice/Claude-Code-Game-Studios
E=$R/production/qa/evidence/core-rebuild-story-040
cd $R
take() { until mkdir $L 2>/dev/null; do sleep 5; done; }
give() { rmdir $L; }
head_of() { echo "HEAD $(git -C $R rev-parse HEAD)"; echo "git status --short src tests tools native:"; git -C $R status --short src tests tools native; echo "---"; }
GD() { $G --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$@" --ignoreHeadlessMode; }

build() {  # track_build.sh on real files in a scratch project built from HEAD plus the story's new files
	local D=$E/track_build P=$S/proj_build_$(date +%H%M%S)
	mkdir -p $D/logs $P; head_of > $D/head.txt
	git archive HEAD src assets/data tools addons project.godot tests/unit/pipeline/track_scene_fixtures.gd tests/unit/course/course_builder_fixtures.gd | tar -x -C $P
	cp src/pipeline/track_loader.gd src/pipeline/loaded_track.gd $P/src/pipeline/; cp tools/track_build.sh $P/tools/
	cp -r addons/dogworks_core/bin $P/addons/dogworks_core/
	mkdir -p $P/.godot $P/art_src/tracks; cp .godot/global_script_class_cache.cfg $P/.godot/; : > $P/art_src/.gdignore
	printf '%s\n' 'res://addons/dogworks_core/dogworks_core.gdextension' > $P/.godot/extension_list.cfg
	cp $S/kit/load_check.gd $S/kit/make_pass_glb.gd $P/
	echo "project $P" >> $D/head.txt
	"$B" --background --factory-startup --python-exit-code 1 --python $P/tools/blender/make_fixtures.py -- --out-dir $S/fx_out_$$ --save-blend $P/art_src/tracks > $D/make_fixtures_blends.txt 2>&1; echo "make_fixtures rc=$?" >> $D/make_fixtures_blends.txt
	ls -la $P/art_src/tracks >> $D/make_fixtures_blends.txt
	export TRACK_PROJECT=$P TRACK_BLEND_DIR=$P/art_src/tracks TRACK_BUILD_LOGS=$D/logs GODOT=$G
	run() { local tag=$1; shift; echo "\$ tools/track_build.sh $*" > $D/$tag.txt; bash $P/tools/track_build.sh "$@" >> $D/$tag.txt 2>&1; echo "exit=$?" >> $D/$tag.txt
		for f in $D/logs/$1.*.log; do cp "$f" $D/${tag}__$(basename $f); done
		ls $P/assets/tracks/core/$1/ >> $D/$tag.txt 2>&1; }
	take
	run b1_failing_fixture failing_unknown_surface
	run b2_asymmetric_fixture asymmetric_track
	timeout 120 $G --headless --path $P -s res://make_pass_glb.gd -- res://assets/tracks/core/test_track/test_track.glb > $D/make_pass_glb.txt 2>&1; echo "rc=$?" >> $D/make_pass_glb.txt
	run b3_test_track_pass test_track --skip-export
	run b4_failing_fixture_again failing_unknown_surface
	timeout 180 $G --headless --path $P -s res://load_check.gd -- $(cygpath -m $D)/load_1.txt test_track failing_unknown_surface asymmetric_track no_such_track > $D/load_1.log 2>&1
	cp $P/assets/tracks/core/test_track/test_track.glb $S/test_track.glb.orig; printf 'x' >> $P/assets/tracks/core/test_track/test_track.glb
	timeout 180 $G --headless --path $P -s res://load_check.gd -- $(cygpath -m $D)/load_2_stale.txt test_track > $D/load_2_stale.log 2>&1
	cp $S/test_track.glb.orig $P/assets/tracks/core/test_track/test_track.glb
	timeout 180 $G --headless --path $P -s res://load_check.gd -- $(cygpath -m $D)/load_3_restored.txt test_track > $D/load_3_restored.log 2>&1
	give
	cp $P/assets/tracks/core/failing_unknown_surface/failing_unknown_surface.glb.import $D/failing_unknown_surface.glb.import.after.cfg 2>/dev/null
	{ for f in b1_failing_fixture b2_asymmetric_fixture b3_test_track_pass b4_failing_fixture_again; do echo "== $f"; cat $D/$f.txt; echo "RESULT lines in its --import log: $(sed 's/\x1b\[[0-9;]*m//g' $D/${f}__*.import.log 2>/dev/null | grep -c '^TRACK_IMPORT RESULT')"; done
	  echo "== loader after the imports"; cat $D/load_1.txt; echo "== loader, test_track.glb changed (one byte appended)"; cat $D/load_2_stale.txt; echo "== loader, .glb restored"; cat $D/load_3_restored.txt; } > $D/summary.txt
}
tests() {
	local D=$E/${GATES_DIR:-gates}; mkdir -p $D; take
	{ head_of; for f in src/pipeline/track_loader.gd src/pipeline/loaded_track.gd tests/integration/pipeline/track_loader_test.gd; do timeout 120 $G --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://$f 2>&1 | grep -E "^ok|rror"; done; } > $D/parse.txt 2>&1
	{ head_of; GD res://tests/integration/pipeline/track_loader_test.gd; echo "rc=$?"; } > $D/track_loader_test.txt 2>&1
	{ head_of; GD res://tests/integration/pipeline; echo "rc=$?"; } > $D/integration_pipeline.txt 2>&1
	{ head_of; GD res://tests/unit --continue; echo "rc=$?"; } > $D/unit_full.txt 2>&1
	give
}
greps() { local D=$E/gates; mkdir -p $D; { head_of; bash tools/core_greps.sh; echo "rc=$?"; } > $D/core_greps.txt 2>&1; }
native() { local D=$E/${GATES_DIR:-gates}; mkdir -p $D; take; { head_of; bash tools/build_native.sh --check; echo "rc=$?"; } > $D/build_native_check.txt 2>&1
	{ head_of; bash tools/native_exit_safety.sh $S/exit_safety_$$; echo "rc=$?"; } > $D/native_exit_safety.txt 2>&1; give; }
mutate() { local D=$E/mutation; mkdir -p $D; head_of > $D/head.txt; take; python $S/kit/mutate.py $D; give; }
regression() { take; { head_of; PORT=24690 bash tools/regression.sh $E/regression; echo "rc=$?"; } > $E/regression_run.txt 2>&1; give; }
for p in "$@"; do $p; done
echo ALL_DONE
