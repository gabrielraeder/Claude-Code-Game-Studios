#!/usr/bin/env bash
# Story 046 mutation sanity: each mutation is applied to src/networking/remote_kart_view.gd, remote_kart_view_test.gd runs
# alone, the file is restored from a copy, and the diff is checked clean. Expected: every mutation makes the suite fail.
# Results in mutation.txt (one line per mutation: exit code and failing tests), per-run logs in mutation_<name>.txt.
# Adapted from core-rebuild-story-045/mutation_run.sh.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-046
SRC=src/networking/remote_kart_view.gd
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
BAK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/remote_kart_view.gd.bak"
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
  mutate "$1" "$2" "$3" || { echo "$1 MUTATION NOT APPLIED" >> "$E/mutation.txt"; cp "$BAK" "$SRC"; return; }
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/networking/remote_kart_view_test.gd --ignoreHeadlessMode > "$E/mutation_$1.txt" 2>&1
  code=$?
  fails=$(sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_$1.txt" | grep -E '> test_.* FAILED' | sed 's/.*> \(test_[a-z0-9_]*\) FAILED.*/\1/' | tr '\n' ' ')
  echo "$1 exit $code failed: $fails" >> "$E/mutation.txt"
  cp "$BAK" "$SRC"
}
run no_extrapolation_cap 'a.velocity * minf(extrapolated_for, _max_extrapolation)' 'a.velocity * extrapolated_for'
run events_per_sample_not_per_record '\t_cursor[consumer] = reported\n' '\n'
run accept_duplicate_ticks 'rec.tick <= _newest_tick' 'rec.tick < _newest_tick'
run accept_older_ticks 'rec.tick <= _newest_tick' 'rec.tick == _newest_tick'
run lerp_across_teleport 'if _ring_teleported[ib] == 1:' 'if false:'
run first_record_not_teleport 'not _has_epoch_baseline or rec.teleport_epoch' 'rec.teleport_epoch'
run clear_keeps_epoch_baseline '\t_has_epoch_baseline = false\n\t_epoch_baseline = 0\n' '\n'
run eligibility_ignores_extrapolation 'return extrapolated_for <= _contact_extrapolation_max' 'return true'
run eligibility_ignores_stale 'state == SampleState.EMPTY or state == SampleState.STALE or' 'state == SampleState.EMPTY or'
run eligibility_at_max_inclusive_flipped 'return extrapolated_for <= _contact_extrapolation_max' 'return extrapolated_for < _contact_extrapolation_max - 0.01'
run overwritten_records_lost '\t\t\t_pending_events[c] |= rec.events\n' '\n'
run interpolate_discrete_from_b '\t_copy(a, out)\n\tif t < ta:' '\t_copy(_ring[(ia + 1) % _capacity] if ia != _newest_index() else a, out)\n\tif t < ta:'
rmdir "$LOCK"
if git diff --quiet -- "$SRC" && cmp -s "$SRC" "$BAK"; then echo "restored: clean diff" >> "$E/mutation.txt"; else echo "restored: DIFF NOT CLEAN" >> "$E/mutation.txt"; fi
