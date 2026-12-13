#!/usr/bin/env bash
# Story 071 gates and real runs, one script (kept as evidence). Every Godot/Blender run is behind the shared lock.
# Usage: LOCK=<lock dir> bash production/qa/evidence/core-rebuild-story-071/gates.sh [real|suites|mutant|all|review]
#   review (story 071 review fixes): real, then mutants M1-M4, then one lock for build_native --check, parse and the
#   suites (suites/*_review.txt).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-071
G=${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}
LOCK=${LOCK:?set LOCK}
WHAT=${1:-all}
lock() { until mkdir "$LOCK" 2>/dev/null; do sleep 5; done; }
unlock() { rmdir "$LOCK"; }
strip() { sed 's/\x1b\[[0-9;]*m//g' | tr -d '\r'; }
# trim <file>: keeps the first 400 and last 400 lines of a long log
trim() { local n; n=$(wc -l < "$1"); if [ "$n" -gt 1000 ]; then { head -n 400 "$1"; echo "... [$((n - 800)) lines trimmed] ..."; tail -n 400 "$1"; } > "$1.t" && mv "$1.t" "$1"; fi; }
gdunit() { "$G" --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$1" --continue --ignoreHeadlessMode; }
CHANGED_GD="tools/track_load_check.gd tests/integration/pipeline/track_build_load_test.gd tests/integration/pipeline/track_loader_test.gd"
CHANGED_SH="tools/track_build.sh $E/gates.sh"

# SKIP_REAL=1 with review: the retained real runs stay as they are (a test-only change after them).
if [ "$WHAT" = all ] || [ "$WHAT" = real ] || { [ "$WHAT" = review ] && [ -z "${SKIP_REAL:-}" ]; }; then
	mkdir -p "$E/parse" "$E/real"
	: > "$E/parse/bash_n.txt"
	for f in $CHANGED_SH; do bash -n "$f"; echo "bash -n $f exit $?" >> "$E/parse/bash_n.txt"; done
	lock
	: > "$E/parse/parse.txt"
	for f in $CHANGED_GD; do
		"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" 2>&1 | strip | grep -E "^(ok|ERROR|SCRIPT ERROR|FAIL|PARSE)" >> "$E/parse/parse.txt"
		echo "parse $f exit ${PIPESTATUS[0]}" >> "$E/parse/parse.txt"
	done
	# AC1/AC3: the real test track, Blender export and real --import, then the load.
	bash tools/track_build.sh test_track > "$E/real/track_build_test_track.txt" 2>&1
	echo "exit $?" >> "$E/real/track_build_test_track.txt"
	strip < .godot/track_build/test_track.load.log > "$E/real/test_track.load.txt"
	# The script these runs were made with (the AC3 test compares it with the current file).
	echo "$(tr -d '\r' < tools/track_build.sh | sha256sum | cut -c1-64)  tools/track_build.sh (LF text)" > "$E/real/track_build_sh.sha256"
	unlock
	# AC3: castle_circuit through story 042's run of record (track_build.sh is one of its stamped inputs, so the
	# change makes it stale; it re-runs the whole sequence and takes the lock per step itself).
	LOCK=$LOCK bash production/qa/evidence/core-rebuild-story-042/run_of_record/run_of_record.sh > "$E/real/run_of_record_042.txt" 2>&1
	echo "run_of_record exit $?" >> "$E/real/run_of_record_042.txt"
	R=production/qa/evidence/core-rebuild-story-042/run_of_record
	{ cat "$R/track_build.txt"; grep '^track_build ' "$R/exit_codes.txt" | sed 's/^track_build /exit /'; } > "$E/real/track_build_castle_circuit.txt"
	strip < .godot/track_build/castle_circuit.load.log > "$E/real/castle_circuit.load.txt"
	git status --short art_src > "$E/real/art_src_status_after.txt"
fi

if [ "$WHAT" = all ] || [ "$WHAT" = suites ]; then
	mkdir -p "$E/suites"
	lock
	gdunit res://tests/integration/pipeline/track_build_load_test.gd 2>&1 | strip > "$E/suites/track_build_load.txt"; echo "exit ${PIPESTATUS[0]}" >> "$E/suites/track_build_load.txt"
	gdunit res://tests/integration/pipeline 2>&1 | strip > "$E/suites/pipeline.txt"; echo "exit ${PIPESTATUS[0]}" >> "$E/suites/pipeline.txt"
	gdunit res://tests/unit 2>&1 | strip > "$E/suites/unit.txt"; echo "exit ${PIPESTATUS[0]}" >> "$E/suites/unit.txt"
	unlock
	for f in "$E"/suites/*.txt; do trim "$f"; done
fi

if [ "$WHAT" = all ] || [ "$WHAT" = mutant ]; then
	# Mutant M1: the load step skipped (the PASS branch prints PASS without loading, the pre-071 line).
	mkdir -p "$E/mutation"
	lock
	cp tools/track_build.sh "$E/mutation/track_build.sh.kept"
	sed -i 's|^\t\tload_package "\$results" ;;$|\t\techo "TRACK_BUILD RESULT PASS $ID: $results"; exit 0 ;;|' tools/track_build.sh
	diff "$E/mutation/track_build.sh.kept" tools/track_build.sh > "$E/mutation/m1_skip_load.diff"
	gdunit res://tests/integration/pipeline/track_build_load_test.gd 2>&1 | strip > "$E/mutation/m1_skip_load.txt"; echo "exit ${PIPESTATUS[0]}" >> "$E/mutation/m1_skip_load.txt"
	cp "$E/mutation/track_build.sh.kept" tools/track_build.sh
	cmp "$E/mutation/track_build.sh.kept" tools/track_build.sh && echo "restored: cmp identical" >> "$E/mutation/m1_skip_load.txt"
	rm "$E/mutation/track_build.sh.kept"
	unlock
fi
# mutant <name> <file> <sed expression>: applies it, keeps the diff, runs the suite, restores and cmp-checks.
mutant() {
	local name=$1 file=$2 expr=$3 kept="$E/mutation/$1.kept"
	cp "$file" "$kept"
	sed -i "$expr" "$file"
	diff "$kept" "$file" > "$E/mutation/$name.diff" || true
	if [ ! -s "$E/mutation/$name.diff" ]; then echo "MUTANT $name NOT APPLIED (empty diff)" > "$E/mutation/$name.txt"
	else gdunit res://tests/integration/pipeline/track_build_load_test.gd 2>&1 | strip > "$E/mutation/$name.txt"; echo "exit ${PIPESTATUS[0]}" >> "$E/mutation/$name.txt"; fi
	cp "$kept" "$file"
	if cmp "$kept" "$file"; then echo "restored: cmp identical" >> "$E/mutation/$name.txt"; else echo "RESTORE FAILED" >> "$E/mutation/$name.txt"; fi
	rm "$kept"
}
cache_sha() { sha256sum .godot/global_script_class_cache.cfg | cut -c1-64; }

if [ "$WHAT" = review ]; then
	mkdir -p "$E/mutation" "$E/suites"
	lock
	mutant m1_skip_load tools/track_build.sh 's|^\t\tload_package "\$results" ;;.*$|\t\techo "TRACK_BUILD RESULT PASS $ID: $results"; exit 0 ;;|'
	mutant m2_no_load_exit_check tools/track_build.sh '/\[ "\$lrc" -eq 0 \] || fail/d'
	mutant m3_unanchored_load_result tools/track_build.sh "s|grep -E '^TRACK_LOAD RESULT '|grep -E 'TRACK_LOAD RESULT '|"
	mutant m4_always_unmirrored tools/track_load_check.gd 's|loader.load_track(track_id, mirrored, loaded)|loader.load_track(track_id, false, loaded)|'
	unlock
	lock
	o=$E/suites/class_cache_review.txt
	echo "class cache before a direct load-check run: $(cache_sha)" > "$o"
	"$G" --headless --path . -s res://tools/track_load_check.gd -- --track=test_track > /dev/null 2>&1
	echo "after it: $(cache_sha)" >> "$o"
	bash tools/build_native.sh --check 2>&1 | strip > "$E/suites/build_native_check_review.txt"; echo "exit ${PIPESTATUS[0]}" >> "$E/suites/build_native_check_review.txt"
	: > "$E/suites/parse_review.txt"
	for f in $CHANGED_GD; do
		"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" 2>&1 | strip | grep -E "^(ok|ERROR|SCRIPT ERROR|FAIL|PARSE)" >> "$E/suites/parse_review.txt"
		echo "parse $f exit ${PIPESTATUS[0]}" >> "$E/suites/parse_review.txt"
	done
	for f in $CHANGED_SH; do bash -n "$f"; echo "bash -n $f exit $?" >> "$E/suites/parse_review.txt"; done
	echo "before the track_build_load suite: $(cache_sha)" >> "$o"
	gdunit res://tests/integration/pipeline/track_build_load_test.gd 2>&1 | strip > "$E/suites/track_build_load_review.txt"; echo "exit ${PIPESTATUS[0]}" >> "$E/suites/track_build_load_review.txt"
	echo "after it: $(cache_sha)" >> "$o"
	gdunit res://tests/integration/pipeline 2>&1 | strip > "$E/suites/pipeline_review.txt"; echo "exit ${PIPESTATUS[0]}" >> "$E/suites/pipeline_review.txt"
	gdunit res://tests/unit 2>&1 | strip > "$E/suites/unit_review.txt"; echo "exit ${PIPESTATUS[0]}" >> "$E/suites/unit_review.txt"
	unlock
	for f in "$E"/suites/*_review.txt; do trim "$f"; done
fi
# review2 (story 071 review round 2): parse, the story's suite and the pipeline suite under one lock, stripped in the
# same step (the round-1 logs were stripped afterwards by hand, which is what rewrote their mtimes).
if [ "$WHAT" = review2 ]; then
	mkdir -p "$E/suites"
	lock
	: > "$E/suites/parse_review2.txt"
	for f in $CHANGED_GD; do
		"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" 2>&1 | strip | grep -E "^(ok|ERROR|SCRIPT ERROR|FAIL|PARSE)" >> "$E/suites/parse_review2.txt"
		echo "parse $f exit ${PIPESTATUS[0]}" >> "$E/suites/parse_review2.txt"
	done
	for f in $CHANGED_SH; do bash -n "$f"; echo "bash -n $f exit $?" >> "$E/suites/parse_review2.txt"; done
	gdunit res://tests/integration/pipeline/track_build_load_test.gd 2>&1 | strip > "$E/suites/track_build_load_review2.txt"; echo "exit ${PIPESTATUS[0]}" >> "$E/suites/track_build_load_review2.txt"
	gdunit res://tests/integration/pipeline 2>&1 | strip > "$E/suites/pipeline_review2.txt"; echo "exit ${PIPESTATUS[0]}" >> "$E/suites/pipeline_review2.txt"
	unlock
	for f in "$E"/suites/*_review2.txt; do sed -i 's/\x1b\[[0-9;?]*[A-Za-z]//g; s/\x1b//g' "$f"; trim "$f"; done
fi
echo "GATES DONE $WHAT"
