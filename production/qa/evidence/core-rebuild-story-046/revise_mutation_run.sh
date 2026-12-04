#!/usr/bin/env bash
# Story 046 review revise mutation re-run (QL14): each mutation is applied to remote_kart_view.gd (V) or remote_kart_set.gd
# (S), remote_kart_view_test.gd runs alone with gdUnit --continue (so every failing test is listed, not only the first),
# the file is restored from a copy, and both files are checked against git at the end (zero diff expected).
# Results in revise_mutation.txt (mutant, file, exit code, failing tests); per-run logs in revise_mutation_<name>.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-046
V=src/networking/remote_kart_view.gd
S=src/networking/remote_kart_set.gd
SP="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad"
LOCK="$SP/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
cp "$V" "$SP/rkv_view.bak"; cp "$S" "$SP/rkv_set.bak"
mutate() { # file, old, new (exact, unique)
  python - "$1" "$2" "$3" <<'PY'
import sys
p, old, new = sys.argv[1], sys.argv[2].encode().decode('unicode_escape'), sys.argv[3].encode().decode('unicode_escape')
s = open(p, encoding='utf-8', newline='').read()
assert s.count(old) == 1, old
open(p, 'w', encoding='utf-8', newline='').write(s.replace(old, new))
PY
}
restore() { cp "$SP/rkv_view.bak" "$V"; cp "$SP/rkv_set.bak" "$S"; }
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_mutation.txt"
run() { # name, V|S, old, new
  local f="$V"; [ "$2" = S ] && f="$S"
  mutate "$f" "$3" "$4" || { echo "$1 $2 MUTATION NOT APPLIED" >> "$E/revise_mutation.txt"; restore; return; }
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/networking/remote_kart_view_test.gd --continue --ignoreHeadlessMode > "$E/revise_mutation_$1.txt" 2>&1
  code=$?
  fails=$(sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation_$1.txt" | grep -E '> test_.* FAILED' | sed 's/.*> \(test_[a-z0-9_]*\) FAILED.*/\1/' | sort -u | tr '\n' ' ')
  echo "$1 $2 exit $code failed: $fails" >> "$E/revise_mutation.txt"
  restore
}
# Original set (eligibility flip now the true <= -> <)
run no_extrapolation_cap V 'a.velocity * minf(extrapolated_for, _max_extrapolation)' 'a.velocity * extrapolated_for'
run events_per_sample_not_per_record V '\t_cursor[consumer] = reported\n' '\n'
run accept_duplicate_ticks V 'rec.tick <= _newest_tick' 'rec.tick < _newest_tick'
run accept_older_ticks V 'rec.tick <= _newest_tick' 'rec.tick == _newest_tick'
run lerp_across_teleport V 'if _ring_teleported[ib] == 1:' 'if false:'
run first_record_not_teleport V 'not _has_epoch_baseline or rec.teleport_epoch' 'rec.teleport_epoch'
run clear_keeps_epoch_baseline V '\t_has_epoch_baseline = false\n\t_epoch_baseline = 0\n' '\n'
run eligibility_ignores_extrapolation V 'return extrapolated_for <= _contact_extrapolation_max' 'return true'
run eligibility_ignores_stale V 'state == SampleState.EMPTY or state == SampleState.STALE or' 'state == SampleState.EMPTY or'
run overwritten_records_lost V '\t\t\t_pending_events[c] |= rec.events\n' '\n'
run interpolate_discrete_from_b V '\t_copy(a, out)\n\tif t < ta:' '\t_copy(_ring[(ia + 1) % _capacity] if ia != _newest_index() else a, out)\n\tif t < ta:'
# QL gaps 1-10, 12, 13
run g1_fixed_half_weight V '_interpolate(a, b, (t - ta) / (float(b.tick) * _tick_dt - ta), out)' '_interpolate(a, b, 0.5, out)'
run g2_no_wrap_at_seam V 'var ib: int = (ia + 1) % _capacity' 'var ib: int = mini(ia + 1, _capacity - 1)'
run g3_eligibility_strict_less V 'return extrapolated_for <= _contact_extrapolation_max' 'return extrapolated_for < _contact_extrapolation_max'
run g4_epoch_increment_only V 'rec.teleport_epoch != _epoch_baseline' 'rec.teleport_epoch == _epoch_baseline + 1'
run g4_epoch_skip_not_teleport V 'rec.teleport_epoch != _epoch_baseline' '(rec.teleport_epoch - _epoch_baseline + 8) % 8 == 1'
run g5_pending_reported_immediately V 'float(_pending_tick[consumer]) * _tick_dt <= t' 'true'
run g6_pending_includes_reported V 'if rec.tick > _cursor[c]:' 'if true:'
run g7_extrapolated_for_sticky V '\textrapolated_for = 0.0\n\tteleported = false\n\tif consumer' '\tteleported = false\n\tif consumer'
run g8_view_accepts_negative_consumer V 'if consumer < 0 or consumer >= CONSUMER_COUNT' 'if consumer >= CONSUMER_COUNT'
run g8_set_accepts_negative_consumer S 'if consumer < 0 or consumer >= RemoteKartView.CONSUMER_COUNT' 'if consumer >= RemoteKartView.CONSUMER_COUNT'
run g9_set_accepts_oversize_rows S 'out_snaps.size() != n * RaceLayout.REMOTE_STRIDE' 'out_snaps.size() < n * RaceLayout.REMOTE_STRIDE'
run g9_set_accepts_oversize_states S 'out_state.size() != n' 'out_state.size() < n'
run g10_set_empty_row_not_zeroed S 'if state != RemoteKartView.SampleState.EMPTY:' 'if true:'
run g10_empty_keeps_out_events V '\tout.events = 0\n' '\n'
run g12_clear_keeps_pending V '\t\t_pending_tick[c] = NO_TICK\n\t\t_pending_events[c] = 0\n\t\t_pending_teleported[c] = 0\n' ''
run g13_stale_empty_reports_stale V '\tif _count == 0:\n\t\treturn SampleState.EMPTY\n' '\tif _count == 0:\n\t\treturn SampleState.STALE if _stale else SampleState.EMPTY\n'
# LP3, LP8, LP9
run lp3_last_push_not_set V '\tlast_push_teleported = is_teleport\n' '\n'
run lp8_no_rotation_check V '\tif not rec.rotation.is_finite() or not rec.rotation.is_normalized():\n\t\treturn false\n' ''
run lp9_bad_slot_still_valid S '\t\t\t_valid = false\n' '\n'
rmdir "$LOCK"
if git diff --quiet -- "$V" "$S" && cmp -s "$V" "$SP/rkv_view.bak" && cmp -s "$S" "$SP/rkv_set.bak"; then echo "restored: clean diff (both files)" >> "$E/revise_mutation.txt"; else echo "restored: DIFF NOT CLEAN" >> "$E/revise_mutation.txt"; fi
