#!/usr/bin/env bash
# Story 028 revise mutation sanity: three mutants, each run against the course suite, then restored from HEAD.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-028
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
: > "$E/revise_mutation_codes.txt"
run() { # name file old new
  python -c 'import sys; p,o,n=sys.argv[1:4]; s=open(p,encoding="utf-8",newline="").read(); assert s.count(o)==1, o; open(p,"w",encoding="utf-8",newline="").write(s.replace(o,n))' "$2" "$3" "$4" || { echo "mutant $1 NOT APPLIED" >> "$E/revise_mutation_codes.txt"; return; }
  echo "mutant $1: $(git diff --stat -- "$2" | tail -1)" >> "$E/revise_mutation_codes.txt"
  until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/course --ignoreHeadlessMode > "$E/revise_mutation_$1.txt" 2>&1; echo "mutant $1 unit $?" >> "$E/revise_mutation_codes.txt"
  rmdir "$LOCK"
  sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation_$1.txt" | grep -E ' FAILED|Overall Summary' >> "$E/revise_mutation_codes.txt"
  git checkout -- "$2"
}
run main_route_returns_first src/core/course/course_data.gd $'func main_route() -> CourseRoute:\n\tfor r in routes:' $'func main_route() -> CourseRoute:\n\treturn routes[0]\n\tfor r in routes:'
run checkpoint_next_one_link src/core/course/course_data.gd 'out.next = gate_next.slice(from, to)' 'out.next = gate_next.slice(from, from + 1)'
run tolerance_strict src/core/course/course_build_settings.gd 'gate_sector_tolerance_m >= 0.0' 'gate_sector_tolerance_m > 0.0'
git diff --quiet -- src/core/course && echo "restored: clean diff on src/core/course" >> "$E/revise_mutation_codes.txt" || echo "NOT CLEAN" >> "$E/revise_mutation_codes.txt"
