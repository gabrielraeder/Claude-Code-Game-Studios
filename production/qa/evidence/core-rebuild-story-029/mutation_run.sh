#!/usr/bin/env bash
# Story 029 mutation sanity, under the shared lock: each mutation is applied to src/core/course/course_builder.gd, the
# builder suite runs, the file is restored from HEAD. A mutation is caught when the suite exits non-zero. Results in
# mutation_codes.txt; per-mutation output in mutation_<name>.txt. Ends with the diff of the builder (must be empty).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-029
F=src/core/course/course_builder.gd
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
: > "$E/mutation_codes.txt"
mutate() {  # name, sed expression, the original text the expression must change
	local name="$1" expr="$2" want="$3"
	if [ "$(grep -cF -- "$want" "$F")" != 1 ]; then echo "$name NOT_RUN (anchor not found once: $want)" >> "$E/mutation_codes.txt"; return; fi
	sed -i "$expr" "$F"
	if grep -qF -- "$want" "$F"; then echo "$name NOT_RUN (sed changed nothing)" >> "$E/mutation_codes.txt"; git checkout -- "$F"; return; fi
	until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
	"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/course/course_builder_gates_test.gd --ignoreHeadlessMode > "$E/mutation_$name.txt" 2>&1; rc=$?
	rmdir "$LOCK"
	git checkout -- "$F"
	echo "$name exit $rc $([ $rc != 0 ] && echo CAUGHT || echo SURVIVED)" >> "$E/mutation_codes.txt"
	sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_$name.txt" | grep -E ' FAILED|Overall Summary' | sed 's/^/    /' >> "$E/mutation_codes.txt"
}
mutate lift_full_height 's|pose.basis.y.normalized() \* (height / 2.0)|pose.basis.y.normalized() * height|' 'pose.basis.y.normalized() * (height / 2.0)'
mutate missing_input_is_pass 's|const _NA: CourseCheckLine.Verdict = CourseCheckLine.Verdict.NOT_ASSESSED|const _NA: CourseCheckLine.Verdict = CourseCheckLine.Verdict.PASS|' 'const _NA: CourseCheckLine.Verdict = CourseCheckLine.Verdict.NOT_ASSESSED'
mutate key_agreement_skipped 's|elif gates\[first_of_group\[grp\]\].key != gates\[i\].key:|elif false:|' 'elif gates[first_of_group[grp]].key != gates[i].key:'
mutate default_next_no_wrap 's|out.append((i + 1) % n)|out.append(mini(i + 1, n - 1))|' 'out.append((i + 1) % n)'
mutate coverage_ignores_gate_key "s|var own: String = str(group\[g\]) if key\[g\] == 1 and|var own: String = str(group[g]) if true and|" 'var own: String = str(group[g]) if key[g] == 1 and'
mutate default_respawn_ahead 's|if respawn_s\[k\] <= gate_s64\[i\] and|if respawn_s[k] >= gate_s64[i] and|' 'if respawn_s[k] <= gate_s64[i] and'
echo "builder diff lines after restore: $(git diff -- "$F" | wc -l)" >> "$E/mutation_codes.txt"
echo finished >> "$E/mutation_codes.txt"
