#!/usr/bin/env bash
# Story 028 mutation sanity: two mutants of CourseRoute.mirrored(), each run against the course suite, then restore.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-028
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
F=src/core/course/course_route.gd
: > "$E/mutation_codes.txt"
run() { # name sed-expr
  sed -i "$2" "$F"; echo "mutant $1: $(git diff --stat -- "$F" | tail -1)" >> "$E/mutation_codes.txt"
  until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/course --ignoreHeadlessMode > "$E/mutation_$1.txt" 2>&1; echo "mutant $1 unit $?" >> "$E/mutation_codes.txt"
  rmdir "$LOCK"
  sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_$1.txt" | grep -E ' FAILED|Overall Summary' >> "$E/mutation_codes.txt"
  git checkout -- "$F"
}
run skip_half_swap 's/^\tout.half_left = half_right.duplicate()$/\tout.half_left = half_left.duplicate()/'
run skip_edge_nibble_swap 's/^\t\tedges\[i\] = mirror_edge_flags(edges\[i\])$/\t\tedges[i] = edges[i]/'
git diff --quiet -- src/core/course && echo "restored: clean diff on src/core/course" >> "$E/mutation_codes.txt" || echo "NOT CLEAN" >> "$E/mutation_codes.txt"
