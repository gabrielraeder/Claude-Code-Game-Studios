#!/usr/bin/env bash
# Story 045 review-revise mutation run: 10 mutants of src/networking/clock_sync.gd, clock_sync_test.gd run alone with
# gdUnit --continue (every test runs, so the whole kill list is seen). Each mutant names the test written to kill it;
# the line says whether that test is among the failures. The source is restored from a copy after each mutant and the
# diff is checked clean at the end. Results in revise_mutation.txt, logs in revise_mutation_<name>.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-045
SRC=src/networking/clock_sync.gd
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
BAK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/clock_sync.gd.revise.bak"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
cp "$SRC" "$BAK"
mutate() { # old, new (exact, unique; \t and \n escapes)
  python - "$SRC" "$1" "$2" <<'PY'
import sys
p, old, new = sys.argv[1], sys.argv[2].encode().decode('unicode_escape'), sys.argv[3].encode().decode('unicode_escape')
s = open(p, encoding='utf-8').read()
assert s.count(old) == 1, old
open(p, 'w', encoding='utf-8', newline='').write(s.replace(old, new))
PY
}
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_mutation.txt"
run() { # name, target test, old, new
  if ! mutate "$3" "$4"; then echo "$1 MUTATION NOT APPLIED" >> "$E/revise_mutation.txt"; cp "$BAK" "$SRC"; return; fi
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/networking/clock_sync_test.gd --continue --ignoreHeadlessMode > "$E/revise_mutation_$1.txt" 2>&1
  code=$?
  fails=$(sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation_$1.txt" | grep -E '> test_.* FAILED' | sed 's/.*> \(test_[a-z0-9_]*\) FAILED.*/\1/' | tr '\n' ' ')
  if echo " $fails " | grep -q " $2 "; then hit=KILLED_BY_TARGET; else hit=TARGET_DID_NOT_FAIL; fi
  echo "$1 exit $code $hit target=$2 failed: $fails" >> "$E/revise_mutation.txt"
  cp "$BAK" "$SRC"
}
run average_not_min_rtt test_min_rtt_filter_takes_the_least_queued_sample_not_the_average '\treturn best_offset\n' '\tvar total: float = 0.0\n\tfor k: int in _held:\n\t\ttotal += _offset[(_next - _held + k + _window) % _window]\n\treturn total / _held\n'
run no_snap test_seeded_link_half_second_step_snaps_once_within_a_window_span 'elif size > _snap_threshold:' 'elif false:'
run slew_unclamped_can_go_backwards test_race_time_never_decreases_under_slew_over_a_long_seeded_run '_applied += clampf(err, -limit, limit)' '_applied += err'
run first_sample_slews_from_zero test_first_sample_sets_the_offset_exactly 'if _accepted == 1:' 'if false:'
run tie_keeps_older test_equal_rtt_prefers_the_newer_sample 'if _rtt[i] <= best_rtt:' 'if _rtt[i] < best_rtt:'
run snap_at_threshold_inclusive test_error_exactly_at_the_snap_threshold_slews_and_just_past_it_snaps 'elif size > _snap_threshold:' 'elif size >= _snap_threshold:'
run no_deadband test_error_at_the_deadband_is_left_alone_and_just_past_it_slews 'if size <= _deadband:' 'if false:'
run rtt_keeps_host_processing test_min_rtt_choice_ignores_host_processing_time ' - (t2_host - t1_host)' ''
run walk_from_slot_zero test_equal_rtt_after_wrap_prefers_the_newer_sample 'var i: int = (_next - _held + _window) % _window' 'var i: int = 0'
run drop_t2_finite_check test_impossible_samples_are_refused_and_change_nothing 'not is_finite(t1_host) or not is_finite(t2_host) or' 'not is_finite(t1_host) or'
rmdir "$LOCK"
if git diff --quiet -- "$SRC"; then echo "restored: clean diff (git diff HEAD -- $SRC empty)" >> "$E/revise_mutation.txt"; else echo "restored: DIFF NOT CLEAN" >> "$E/revise_mutation.txt"; fi
