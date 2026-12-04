#!/usr/bin/env bash
# Story 019 revise mutation sanity (review batch), under the shared lock: each mutant is built and the trick/pad suite plus the RaceSim wiring suite
# run with gdUnit --continue; the source is restored with git checkout and rebuilt at the end. Results in revise_mutation_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-019
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
mutate() { # file old new
  python - "$1" "$2" "$3" <<'PY'
import sys
p, old, new = sys.argv[1:4]
s = open(p, encoding='utf-8', newline='').read()
assert s.count(old) == 1, (p, old, s.count(old))
open(p, 'w', encoding='utf-8', newline='').write(s.replace(old, new))
PY
}
run_mutant() { # name file old new
  mutate "$2" "$3" "$4" || { echo "$1 apply_failed" >> "$E/revise_mutation_codes.txt"; return; }
  bash tools/build_native.sh > "$E/revise_mutation_$1_build.txt" 2>&1; echo "$1 build $?" >> "$E/revise_mutation_codes.txt"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive/drive_trick_pads_test.gd -a res://tests/unit/race/race_sim_drive_wiring_test.gd --ignoreHeadlessMode --continue > "$E/revise_mutation_$1_unit.txt" 2>&1
  echo "$1 unit $?" >> "$E/revise_mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation_$1_unit.txt" | grep -E ' FAILED' | sed 's/^.*> //' | sort -u | sed "s/^/$1 /" >> "$E/revise_mutation_codes.txt"
  git checkout -- "$2"
}
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_mutation_codes.txt"
echo "head $(git rev-parse --short HEAD)" >> "$E/revise_mutation_codes.txt"
R=native/src/race/race_sim.cpp
run_mutant copy_reads_slot_0 $R $'const KartBody &body = *bodies[(size_t)p_slot].ptr();
	const int64_t events' $'const KartBody &body = *bodies[0].ptr();
	const int64_t events'
run_mutant copy_skips_held_check $R "			if (slot_is_stepped(s)) {" "			if (roles[(size_t)s] != rl::ROLE_REMOTE) {"
echo "restored_diff_lines $(git diff -- native/ | wc -l)" >> "$E/revise_mutation_codes.txt"
bash tools/build_native.sh > "$E/revise_mutation_restore_build.txt" 2>&1; echo "restore build $?" >> "$E/revise_mutation_codes.txt"
bash tools/build_native.sh --check > "$E/revise_mutation_restore_check.txt" 2>&1; echo "restore check $?" >> "$E/revise_mutation_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/revise_mutation_codes.txt"
