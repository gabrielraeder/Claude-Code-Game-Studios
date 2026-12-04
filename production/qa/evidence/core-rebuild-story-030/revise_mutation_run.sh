#!/usr/bin/env bash
# Story 030 revise mutation run, under the shared lock: each mutant of revise_mutants.py (or only those named in
# MUTS) is applied to its file, the routes suite runs with gdUnit --continue, and the file is restored from HEAD.
# A mutant is KILLED when its intended killer test FAILED; CAUGHT_ELSEWHERE when only other tests failed; SURVIVED when
# the suite passed. Results in revise_mutation_codes.txt (the kill table); per-mutant logs in revise_mutation/<name>.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-030
OUT="$E/${OUT_NAME:-revise_mutation_codes.txt}"
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
FILES="src/core/course/course_builder.gd src/core/course/course_build_context.gd src/core/course/course_build_settings.gd src/core/collision/mover_def.gd"
mkdir -p "$E/revise_mutation"
: > "$OUT"
echo "head $(git rev-parse --short HEAD) diff_lines_before $(git diff -- $FILES | wc -l)" >> "$OUT"
for m in ${MUTS:-$(python "$E/revise_mutants.py" list)}; do
	F=$(python "$E/revise_mutants.py" file "$m")
	killer=$(python "$E/revise_mutants.py" killer "$m")
	if [ -n "$(git diff --name-only -- "$F")" ]; then echo "$m | $F | SKIPPED: the file has uncommitted changes (not restored)" >> "$OUT"; continue; fi
	# Lock first: another agent's run under the lock must never see a mutated file.
	until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
	if ! python "$E/revise_mutants.py" apply "$m" >> "$OUT" 2>&1; then git checkout -- "$F"; rmdir "$LOCK"; continue; fi
	"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/course/course_builder_routes_test.gd --continue --ignoreHeadlessMode > "$E/revise_mutation/$m.txt" 2>&1; rc=$?
	git checkout -- "$F"
	rmdir "$LOCK"
	clean=$(sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation/$m.txt")
	if printf '%s\n' "$clean" | grep -qE "> $killer FAILED"; then v=KILLED
	elif [ $rc != 0 ]; then v=CAUGHT_ELSEWHERE
	else v=SURVIVED; fi
	echo "$m | $F | $killer | exit $rc | $v" >> "$OUT"
	printf '%s\n' "$clean" | grep -E ' FAILED|Overall Summary' | sed 's/^/    /' >> "$OUT"
done
echo "diff lines after restore: $(git diff -- $FILES | wc -l)" >> "$OUT"
echo finished >> "$OUT"
