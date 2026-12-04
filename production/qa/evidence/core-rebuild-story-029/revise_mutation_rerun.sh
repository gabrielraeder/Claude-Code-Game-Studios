#!/usr/bin/env bash
# Story 029 review: walk_cap_zero was CAUGHT_ELSEWHERE in revise_mutation_codes.txt (its intended killer passed: a walk that stores
# no sequence made the legal fixture PASS vacuously with "0 distinct"). The killer now pins "1 distinct"; this re-runs that mutant
# and then the unmutated course suites. Results in revise_mutation_rerun_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-029
F=src/core/course/course_builder.gd
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
: > "$E/revise_mutation_rerun_codes.txt"
m=walk_cap_zero; killer=$(python "$E/revise_mutants.py" killer $m)
python "$E/revise_mutants.py" apply $m >> "$E/revise_mutation_rerun_codes.txt" 2>&1
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/course/course_builder_gates_test.gd --continue --ignoreHeadlessMode > "$E/revise_mutation/${m}_rerun.txt" 2>&1; rc=$?
git checkout -- "$F"
clean=$(sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation/${m}_rerun.txt")
if printf '%s\n' "$clean" | grep -qE "> $killer FAILED"; then v=KILLED; elif [ $rc != 0 ]; then v=CAUGHT_ELSEWHERE; else v=SURVIVED; fi
echo "$m | $killer | exit $rc | $v" >> "$E/revise_mutation_rerun_codes.txt"
printf '%s\n' "$clean" | grep -E ' FAILED|Overall Summary' | sed 's/^/    /' >> "$E/revise_mutation_rerun_codes.txt"
echo "builder diff lines after restore: $(git diff -- "$F" | wc -l)" >> "$E/revise_mutation_rerun_codes.txt"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/unit/course/course_builder_gates_test.gd > "$E/revise_mutation_rerun_parse.txt" 2>&1; echo "parse test $?" >> "$E/revise_mutation_rerun_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/course --continue --ignoreHeadlessMode > "$E/revise_course_suite.txt" 2>&1; echo "course_suites $?" >> "$E/revise_mutation_rerun_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_course_suite.txt" | grep -E ' FAILED|Overall Summary' >> "$E/revise_mutation_rerun_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/revise_mutation_rerun_codes.txt"
