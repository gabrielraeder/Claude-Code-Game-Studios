#!/usr/bin/env bash
# Story 018 mutation sanity: each mutation of native/src/drive/drive_state.cpp is built and the story suite run with
# gdUnit --continue; the source is restored with git checkout after each, then rebuilt and checked. Results in mutation_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-018
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
F=native/src/drive/drive_state.cpp
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
# ONLY=<name> reruns one mutation and appends to the codes file. Each anchor is a single unique line (the first run's
# two-line hit_pays_the_drift anchor did not survive the shell quoting: APPLY_FAILED, so it was rerun alone).
[ -z "$ONLY" ] && : > "$E/mutation_codes.txt"
mutate() { # name old new
  [ -n "$ONLY" ] && [ "$ONLY" != "$1" ] && return
  python -c "import sys;p=sys.argv[1];s=open(p,encoding='utf-8',newline='').read();o=sys.argv[2];n=sys.argv[3];assert s.count(o)==1,o;open(p,'w',encoding='utf-8',newline='').write(s.replace(o,n))" "$F" "$2" "$3" || { echo "$1 APPLY_FAILED" >> "$E/mutation_codes.txt"; return; }
  bash tools/build_native.sh > "$E/mutation_$1_build.txt" 2>&1; echo "$1 build $?" >> "$E/mutation_codes.txt"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive/drive_hits_start_test.gd --continue --ignoreHeadlessMode > "$E/mutation_$1_unit.txt" 2>&1; echo "$1 unit $?" >> "$E/mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_$1_unit.txt" | grep -E ' FAILED |Overall Summary' | sed "s/^/$1 /" >> "$E/mutation_codes.txt"
  git checkout -- "$F"
}
# The hit ends the drift paying before its own no-pay end (anchor: hit_native's spin assignment).
mutate hit_pays_the_drift 'spin_time = vehicle.spin_time;' 'spin_time = vehicle.spin_time; if (drifting) { end_drift(true); }'
mutate stall_lets_throttle_through 'control && stall_time <= 0.0 ?' 'control ?'
mutate slowdown_has_no_floor 'speed = slowed > floor_speed ? slowed : floor_speed;' 'speed = slowed;'
mutate second_hit_restarts_spin 'if (!built || spin_time > 0.0) {' 'if (!built) {'
mutate steer_passes_while_spinning 'in.steer = control ? clamp_d' 'in.steer = true ? clamp_d'
mutate start_ignores_max_merge 'if (p_level > 0 && seconds > boost_time) {' 'if (p_level > 0) {'
echo "restored_diff_lines $(git diff -- "$F" | wc -l)" >> "$E/mutation_codes.txt"
bash tools/build_native.sh > "$E/mutation_rebuild.txt" 2>&1; echo "rebuild $?" >> "$E/mutation_codes.txt"
bash tools/build_native.sh --check > "$E/mutation_recheck.txt" 2>&1; echo "recheck $?" >> "$E/mutation_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/mutation_codes.txt"
