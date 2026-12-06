#!/usr/bin/env bash
# Story 040 revise gates. Each phase takes the Godot lock and releases it after its runs.
# Usage: revise.sh <phase...>   phases: gates mutate build regression
L=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock
S=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s040
G=C:/Godot/Godot_v4.8-beta3_win64_console.exe
B="C:/Program Files/Blender Foundation/Blender 5.3/blender.exe"
R=/c/writechoice/Claude-Code-Game-Studios
E=$R/production/qa/evidence/core-rebuild-story-040/revise
CHANGED_GD="src/pipeline/track_loader.gd src/pipeline/loaded_track.gd src/pipeline/track_package.gd src/pipeline/track_baker.gd tests/integration/pipeline/track_loader_test.gd"
cd $R
take() { until mkdir $L 2>/dev/null; do sleep 5; done; }
give() { rmdir $L; }
nhash() { find native/src -type f \( -name '*.cpp' -o -name '*.h' -o -name '*.inc' \) | sort | xargs cat | tr -d '\r' | sha256sum | cut -d' ' -f1; }
head_of() { echo "HEAD $(git -C $R rev-parse HEAD)  $(date '+%F %T')"; echo "git status --short src tests tools native:"; git -C $R status --short src tests tools native; echo "native source hash (LF): $(nhash)"; echo "---"; }
GD() { $G --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$@" --ignoreHeadlessMode; }
gates() {
	local D=$E/gates; mkdir -p $D; take
	{ head_of; for f in $CHANGED_GD; do timeout 120 $G --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://$f 2>&1 | grep -E "^ok|rror"; done; } > $D/parse.txt 2>&1
	{ head_of; bash tools/core_greps.sh; echo "rc=$?"; } > $D/core_greps.txt 2>&1
	{ head_of; GD res://tests/integration/pipeline/track_loader_test.gd; echo "rc=$?"; } > $D/track_loader_test.txt 2>&1
	{ head_of; GD res://tests/integration/pipeline; echo "rc=$?"; } > $D/integration_pipeline.txt 2>&1
	{ head_of; GD res://tests/unit --continue; echo "rc=$?"; } > $D/unit_full.txt 2>&1
	give
}
mutate() { local D=$E/mutation; mkdir -p $D; take; head_of > $D/head.txt; python $S/kit/mutate_rv.py $D; { echo "after the pass:"; git -C $R status --short src tools; } >> $D/head.txt; give; }
build() {  # track_build.sh on real files in a scratch project: git archive HEAD plus the revised files
	local D=$E/track_build P=$S/proj_rv_$(date +%H%M%S)
	mkdir -p $D/logs $P; head_of > $D/head.txt
	git archive HEAD src assets/data tools addons project.godot tests/unit/pipeline/track_scene_fixtures.gd tests/unit/course/course_builder_fixtures.gd | tar -x -C $P
	for f in src/pipeline/track_loader.gd src/pipeline/loaded_track.gd src/pipeline/track_package.gd src/pipeline/track_baker.gd tools/track_build.sh; do cp $f $P/$f; done
	cp -r addons/dogworks_core/bin $P/addons/dogworks_core/
	mkdir -p $P/.godot $P/art_src/tracks; cp .godot/global_script_class_cache.cfg $P/.godot/; : > $P/art_src/.gdignore
	printf '%s\n' 'res://addons/dogworks_core/dogworks_core.gdextension' > $P/.godot/extension_list.cfg
	cp $S/kit/load_check.gd $S/kit/make_pass_glb.gd $P/
	echo "project $P" >> $D/head.txt
	"$B" --background --factory-startup --python-exit-code 1 --python $P/tools/blender/make_fixtures.py -- --out-dir $S/fx_rv_$$ --save-blend $P/art_src/tracks > $D/make_fixtures_blends.txt 2>&1; echo "make_fixtures rc=$?" >> $D/make_fixtures_blends.txt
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
	give
	{ for f in b1_failing_fixture b2_asymmetric_fixture b3_test_track_pass b4_failing_fixture_again; do echo "== $f"; cat $D/$f.txt; echo "RESULT lines in its --import log: $(sed 's/\x1b\[[0-9;]*m//g' $D/${f}__*.import.log 2>/dev/null | grep -c '^TRACK_IMPORT RESULT')"; grep -h "TRACK_BUILD --import exit code" $D/${f}__*.import.log; grep -h "filesystem_cache" $D/${f}__*.force.log; done
	  echo "== loader after the imports"; cat $D/load_1.txt; } > $D/summary.txt
}
regression() {  # waits (up to 60 min) for a clean native tree, then runs the regression inside the lock
	local D=$E/regression_run.txt w=0
	until [ -z "$(git -C $R status --short native)" ] || [ $w -ge 60 ]; do sleep 60; w=$((w + 1)); done
	if [ -n "$(git -C $R status --short native)" ]; then { echo "PENDING: native still dirty after $w min"; head_of; } > $D; return; fi
	take; { echo "BEFORE (waited $w min for a clean native tree)"; head_of; PORT=24690 bash tools/regression.sh $E/regression; echo "rc=$?"; echo "AFTER"; head_of; } > $D 2>&1; give
}
for p in "$@"; do $p; done
echo REVISE_DONE "$@"
