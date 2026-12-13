#!/usr/bin/env bash
# Story 071 gates and real runs, one script (kept as evidence). Every Godot/Blender run is behind the shared lock.
# Usage: LOCK=<lock dir> bash production/qa/evidence/core-rebuild-story-071/gates.sh [real|suites|mutant|all]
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

if [ "$WHAT" = all ] || [ "$WHAT" = real ]; then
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
echo "GATES DONE $WHAT"
