#!/usr/bin/env bash
# Story 047 review-revise mutation pass: 29 mutants (the first pass's 14, updated for NetConfig-read fields, and 15
# for the revise gaps) of src/networking/net_metrics.gd, src/networking/clock_sync.gd (from_config),
# src/data/net_config.gd and assets/data/core/net_config.tres, with net_metrics_test.gd run alone with gdUnit --continue
# (every test runs, so the whole kill list is seen). First the class cache import and the parse of the changed scripts,
# then the suite unmutated. Each mutant names the test written to kill it; the line says whether that test is among the
# failures. Every mutated file is restored from its copy after each mutant and compared with it at the end.
# Results in revise_mutation.txt, logs in revise_mutation_<name>.txt. A mutant whose log has more "Assertion failed"
# lines than the unmutated run is marked via_debug_assert.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-047
TEST=res://tests/unit/networking/net_metrics_test.gd
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
BAKDIR="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/netfu/bak047r"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
FILES="src/networking/net_metrics.gd src/networking/clock_sync.gd src/data/net_config.gd assets/data/core/net_config.tres"
mkdir -p "$BAKDIR"
for f in $FILES; do cp "$f" "$BAKDIR/$(basename "$f").bak"; done
restore() { for f in $FILES; do cp "$BAKDIR/$(basename "$f").bak" "$f"; done; }
mutate() { # file, old, new (exact, unique; \t \r \n escapes); line endings kept
  python - "$1" "$2" "$3" <<'PY'
import sys
p, old, new = sys.argv[1], sys.argv[2].encode().decode('unicode_escape'), sys.argv[3].encode().decode('unicode_escape')
s = open(p, encoding='utf-8', newline='').read()
assert s.count(old) == 1, old
open(p, 'w', encoding='utf-8', newline='').write(s.replace(old, new))
PY
}
fails_of() { sed 's/\x1b\[[0-9;]*m//g' "$1" | grep -E '> test_.* FAILED' | sed 's/.*> \(test_[a-z0-9_]*\) FAILED.*/\1/' | tr '\n' ' '; }
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_mutation.txt"; : > "$E/revise_parse.txt"
"$G" --headless --path . --import > "$E/revise_import.txt" 2>&1; echo "import $?" >> "$E/revise_mutation.txt"
for f in res://src/networking/net_metrics.gd res://src/networking/clock_sync.gd res://src/data/net_config.gd \
    res://src/networking/remote_kart_view.gd res://tests/unit/networking/net_metrics_test.gd \
    res://tests/unit/networking/clock_sync_test.gd res://tests/unit/networking/remote_kart_view_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "$f" >> "$E/revise_parse.txt" 2>&1
  echo "parse $f $?" >> "$E/revise_mutation.txt"
done
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$TEST" --continue --ignoreHeadlessMode > "$E/revise_suite_unmutated.txt" 2>&1
echo "unmutated exit $? failed: $(fails_of "$E/revise_suite_unmutated.txt")" >> "$E/revise_mutation.txt"
# test_from_config_with_no_config_stops_at_the_assert trips one assert in every run, so the marker compares counts.
BASE_ASSERTS=$(grep -c 'Assertion failed' "$E/revise_suite_unmutated.txt")
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_suite_unmutated.txt" | grep -E 'Executed test cases' | tail -1 >> "$E/revise_mutation.txt"
run() { # name, target test, file, old, new
  if ! mutate "$3" "$4" "$5"; then echo "$1 MUTATION NOT APPLIED" >> "$E/revise_mutation.txt"; restore; return; fi
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$TEST" --continue --ignoreHeadlessMode > "$E/revise_mutation_$1.txt" 2>&1
  code=$?
  fails=$(fails_of "$E/revise_mutation_$1.txt")
  if echo " $fails " | grep -q " $2 "; then hit=KILLED_BY_TARGET; else hit=TARGET_DID_NOT_FAIL; fi
  how=""; if [ "$(grep -c 'Assertion failed' "$E/revise_mutation_$1.txt")" -gt "$BASE_ASSERTS" ]; then how=" via_debug_assert"; fi
  echo "$1 exit $code $hit$how target=$2 failed: $fails" >> "$E/revise_mutation.txt"
  restore
}
M=src/networking/net_metrics.gd
C=src/networking/clock_sync.gd
N=src/data/net_config.gd
T=assets/data/core/net_config.tres
J=test_unflagged_30m_jump_gives_one_rate_limited_unflagged_jump_anomaly_and_an_error_sample
L=test_unflagged_jump_lines_are_one_per_interval_with_the_count_since_the_last_line
F=test_from_config_takes_deadband_slew_rate_and_snap_threshold_from_the_config
K=test_jump_speed_and_log_interval_are_read_from_the_config
P=test_forget_unknown_peer_and_flush_with_nothing_pending_change_nothing
# First pass's 14, strings updated
run teleport_not_skipped test_respawn_sequence_gives_no_prediction_error_sample_and_one_teleport_count $M '\t\tteleports += 1\n\t\treturn\n' '\t\tteleports += 1\n'
run teleport_not_counted test_respawn_sequence_gives_no_prediction_error_sample_and_one_teleport_count $M '\t\tteleports += 1\n' '\t\tpass\n'
run jump_threshold_inclusive test_jump_exactly_at_teleport_jump_speed_is_not_an_anomaly_and_2_pow_minus_10_past_it_is $M '> _cfg.teleport_jump_speed * dt' '>= _cfg.teleport_jump_speed * dt'
run jump_not_an_error_sample $J $M '\tprediction_samples += 1\n' '\tif (b.position - a.position).length() > _cfg.teleport_jump_speed * dt:\n\t\tnote_anomaly(UNFLAGGED_JUMP, now)\n\t\treturn\n\tprediction_samples += 1\n'
run no_rate_limit $L $M 'now - _anomaly_last_line[kind] < _cfg.anomaly_log_interval' 'false'
run rate_limit_inclusive $L $M '< _cfg.anomaly_log_interval' '<= _cfg.anomaly_log_interval'
run view_delay_last_peer_not_max test_view_delay_is_the_maximum_over_peers_plus_one_send_interval $M 'worst = v if not any else maxf(worst, v)' 'worst = v'
run view_delay_no_deviation test_view_delay_takes_each_peers_average_plus_two_deviations $M 'LATE_DEV_MARGIN * _late_dev[peer]' '0.0 * _late_dev[peer]'
run view_delay_unclamped test_view_delay_is_clamped_to_its_bounds $M 'clampf(worst + send_interval, _cfg.view_delay_min, _cfg.view_delay_max)' 'worst + send_interval'
run from_config_window_from_min_samples test_from_config_takes_the_window_from_clock_sample_window $C 'ClockSync.new(cfg.clock_sample_window,' 'ClockSync.new(cfg.clock_min_samples,'
run from_config_deadband_and_snap_swapped $F $C 'cfg.clock_deadband, cfg.clock_slew_rate, cfg.clock_snap_threshold)' 'cfg.clock_snap_threshold, cfg.clock_slew_rate, cfg.clock_deadband)'
run default_slew_rate_changed test_net_config_new_fields_default_to_the_adr_values $N '@export var clock_slew_rate: float = 0.02' '@export var clock_slew_rate: float = 0.03'
run tres_contact_value_changed test_shipped_core_tres_clock_fields_equal_the_adr_values $T 'contact_extrapolation_max = 0.1\r\n' 'contact_extrapolation_max = 0.125\r\n'
run tres_field_omitted test_core_tres_writes_every_new_field_and_the_frozen_tres_none $T 'resync_ticks = 30\r\n' ''
# Revise: the coordinator's list (QL G1-G5, LP F1, F4, F6) and the low cases
run factory_ignores_snap $F $C 'cfg.clock_slew_rate, cfg.clock_snap_threshold)' 'cfg.clock_slew_rate, NetConfig.new().clock_snap_threshold)'
run jump_uses_err test_record_far_off_its_prediction_but_slow_is_an_error_not_an_unflagged_jump $M '(b.position - a.position).length() > _cfg.teleport_jump_speed * dt' 'err > _cfg.teleport_jump_speed * dt'
run drop_sum $J $M '\tprediction_error_sum += err\n' ''
run max_is_last $J $M 'prediction_error_max = maxf(prediction_error_max, err)' 'prediction_error_max = err'
run shared_rate_limit_time test_anomaly_kinds_are_rate_limited_separately $M 'if _anomaly_last_line.has(kind) and now - _anomaly_last_line[kind] < _cfg.anomaly_log_interval:\n\t\treturn false\n\tvar line: String = "[net-anomaly] %s count=%d" % [kind, _anomaly_unlogged[kind]]\n\t_anomaly_last_line[kind] = now\n' 'if _anomaly_last_line.has(&"shared") and now - _anomaly_last_line[&"shared"] < _cfg.anomaly_log_interval:\n\t\treturn false\n\tvar line: String = "[net-anomaly] %s count=%d" % [kind, _anomaly_unlogged[kind]]\n\t_anomaly_last_line[&"shared"] = now\n'
run guard_strict_less test_same_tick_or_missing_previous_record_records_nothing_when_not_teleported $M 'b.tick <= a.tick' 'b.tick < a.tick'
run jump_speed_literal $K $M '> _cfg.teleport_jump_speed * dt' '> 120.0 * dt'
run log_interval_literal $K $M '< _cfg.anomaly_log_interval:' '< 1.0:'
run send_hz_guard_dropped test_view_delay_with_send_hz_0_adds_no_send_interval $M '1.0 / _cfg.send_hz if _cfg.send_hz > 0.0 else 0.0' '1.0 / _cfg.send_hz'
run any_flag_dropped test_view_delay_of_a_single_peer_below_zero_is_its_own_value_not_zero $M 'worst = v if not any else maxf(worst, v)' 'worst = maxf(worst, v)'
run forget_clears_all $P $M '\t_late_avg.erase(owner_peer)\n' '\t_late_avg.clear()\n'
run flush_ignores_pending $P $M 'if _anomaly_unlogged[kind] > 0 and _maybe_log(kind, now):' 'if _maybe_log(kind, now):'
run from_config_no_null_assert test_from_config_with_no_config_stops_at_the_assert $C '\tassert(cfg != null, "ClockSync.from_config: cfg is required")\n' ''
run default_anomaly_interval_changed test_net_config_new_fields_default_to_the_adr_values $N '@export var anomaly_log_interval: float = 1.0' '@export var anomaly_log_interval: float = 2.0'
run tres_jump_speed_changed test_shipped_core_tres_clock_fields_equal_the_adr_values $T 'teleport_jump_speed = 120.0\r\n' 'teleport_jump_speed = 100.0\r\n'
rmdir "$LOCK"
for f in $FILES; do
  if cmp -s "$f" "$BAKDIR/$(basename "$f").bak"; then echo "restored: $f identical to its pre-mutation copy" >> "$E/revise_mutation.txt"; else echo "restored: $f NOT IDENTICAL" >> "$E/revise_mutation.txt"; fi
done
echo finished >> "$E/revise_mutation.txt"
