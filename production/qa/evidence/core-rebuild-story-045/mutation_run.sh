#!/usr/bin/env bash
# Story 045 mutation sanity: each mutation is applied to src/networking/clock_sync.gd, clock_sync_test.gd runs alone, the
# file is restored from a copy, and the diff is checked clean. Expected: every mutation makes the suite fail.
# Results in mutation.txt (one line per mutation: exit code and failing tests), per-run logs in mutation_<name>.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-045
SRC=src/networking/clock_sync.gd
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
BAK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/clock_sync.gd.bak"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
cp "$SRC" "$BAK"
mutate() { # name, old, new (exact, unique)
  python - "$SRC" "$2" "$3" <<'PY'
import sys
p, old, new = sys.argv[1], sys.argv[2].encode().decode('unicode_escape'), sys.argv[3].encode().decode('unicode_escape')
s = open(p, encoding='utf-8').read()
assert s.count(old) == 1, old
open(p, 'w', encoding='utf-8', newline='').write(s.replace(old, new))
PY
}
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/mutation.txt"
run() { # name, old, new
  mutate "$1" "$2" "$3" || { echo "$1 MUTATION NOT APPLIED" >> "$E/mutation.txt"; return; }
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/networking/clock_sync_test.gd --ignoreHeadlessMode > "$E/mutation_$1.txt" 2>&1
  code=$?
  fails=$(sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_$1.txt" | grep -E '> test_.* FAILED' | sed 's/.*> \(test_[a-z0-9_]*\) FAILED.*/\1/' | tr '\n' ' ')
  echo "$1 exit $code failed: $fails" >> "$E/mutation.txt"
  cp "$BAK" "$SRC"
}
run average_not_min_rtt '\treturn best_offset\n' '\tvar total: float = 0.0\n\tfor k: int in _held:\n\t\ttotal += _offset[(_next - _held + k + _window) % _window]\n\treturn total / _held\n'
run no_snap 'elif size > _snap_threshold:' 'elif false:'
run slew_unclamped_can_go_backwards '_applied += clampf(err, -limit, limit)' '_applied += err'
run first_sample_slews_from_zero 'if _accepted == 1:' 'if false:'
run tie_keeps_older 'if _rtt[i] <= best_rtt:' 'if _rtt[i] < best_rtt:'
run snap_at_threshold_inclusive 'elif size > _snap_threshold:' 'elif size >= _snap_threshold:'
run no_deadband 'if size <= _deadband:' 'if false:'
run rtt_keeps_host_processing ' - (t2_host - t1_host)' ''
rmdir "$LOCK"
if git diff --quiet -- "$SRC"; then echo "restored: clean diff" >> "$E/mutation.txt"; else echo "restored: DIFF NOT CLEAN" >> "$E/mutation.txt"; fi
