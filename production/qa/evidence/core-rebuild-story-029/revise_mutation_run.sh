#!/usr/bin/env bash
# Story 029 review mutation run, under the shared lock: each mutant of revise_mutants.py is applied to
# src/core/course/course_builder.gd, the builder suite runs with gdUnit --continue, and the source is restored from HEAD.
# A mutant is KILLED when its intended killer test FAILED; CAUGHT_ELSEWHERE when only other tests failed; SURVIVED when the
# suite passed. Results in revise_mutation_codes.txt (the kill table); per-mutant logs in revise_mutation/<name>.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-029
F=src/core/course/course_builder.gd
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
mkdir -p "$E/revise_mutation"
: > "$E/revise_mutation_codes.txt"
echo "head $(git rev-parse --short HEAD) builder_diff_lines_before $(git diff -- "$F" | wc -l)" >> "$E/revise_mutation_codes.txt"
for m in $(python "$E/revise_mutants.py" list); do
	killer=$(python "$E/revise_mutants.py" killer "$m")
	if ! python "$E/revise_mutants.py" apply "$m" >> "$E/revise_mutation_codes.txt" 2>&1; then git checkout -- "$F"; continue; fi
	until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
	"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/course/course_builder_gates_test.gd --continue --ignoreHeadlessMode > "$E/revise_mutation/$m.txt" 2>&1; rc=$?
	rmdir "$LOCK"
	git checkout -- "$F"
	clean=$(sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation/$m.txt")
	if printf '%s\n' "$clean" | grep -qE "> $killer FAILED"; then v=KILLED
	elif [ $rc != 0 ]; then v=CAUGHT_ELSEWHERE
	else v=SURVIVED; fi
	echo "$m | $killer | exit $rc | $v" >> "$E/revise_mutation_codes.txt"
	printf '%s\n' "$clean" | grep -E ' FAILED|Overall Summary' | sed 's/^/    /' >> "$E/revise_mutation_codes.txt"
done
echo "builder diff lines after restore: $(git diff -- "$F" | wc -l)" >> "$E/revise_mutation_codes.txt"
echo finished >> "$E/revise_mutation_codes.txt"
