#!/usr/bin/env bash
# Story 047 mutation pass: 14 mutants of src/networking/net_metrics.gd, src/networking/clock_sync.gd (from_config),
# src/data/net_config.gd and assets/data/core/net_config.tres, with net_metrics_test.gd run alone with gdUnit --continue
# (every test runs, so the whole kill list is seen). First the class cache import and the parse of the changed scripts,
# then the suite unmutated. Each mutant names the test written to kill it; the line says whether that test is among the
# failures. Every mutated file is restored from its copy after each mutant and compared with it at the end.
# Results in mutation.txt, logs in mutation_<name>.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-047
TEST=res://tests/unit/networking/net_metrics_test.gd
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
BAKDIR="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/netfu/bak047"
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
: > "$E/mutation.txt"; : > "$E/parse.txt"
"$G" --headless --path . --import > "$E/import.txt" 2>&1; echo "import $?" >> "$E/mutation.txt"
for f in res://src/networking/net_metrics.gd res://src/networking/clock_sync.gd res://src/data/net_config.gd \
    res://src/networking/remote_kart_view.gd res://tests/unit/networking/net_metrics_test.gd \
    res://tests/unit/networking/clock_sync_test.gd res://tests/unit/networking/remote_kart_view_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "$f" >> "$E/parse.txt" 2>&1
  echo "parse $f $?" >> "$E/mutation.txt"
done
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$TEST" --continue --ignoreHeadlessMode > "$E/suite_unmutated.txt" 2>&1
echo "unmutated exit $? failed: $(fails_of "$E/suite_unmutated.txt")" >> "$E/mutation.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/suite_unmutated.txt" | grep -E 'Executed test cases' | tail -1 >> "$E/mutation.txt"
run() { # name, target test, file, old, new
  if ! mutate "$3" "$4" "$5"; then echo "$1 MUTATION NOT APPLIED" >> "$E/mutation.txt"; restore; return; fi
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$TEST" --continue --ignoreHeadlessMode > "$E/mutation_$1.txt" 2>&1
  code=$?
  fails=$(fails_of "$E/mutation_$1.txt")
  if echo " $fails " | grep -q " $2 "; then hit=KILLED_BY_TARGET; else hit=TARGET_DID_NOT_FAIL; fi
  echo "$1 exit $code $hit target=$2 failed: $fails" >> "$E/mutation.txt"
  restore
}
M=src/networking/net_metrics.gd
C=src/networking/clock_sync.gd
N=src/data/net_config.gd
T=assets/data/core/net_config.tres
run teleport_not_skipped test_respawn_sequence_gives_no_prediction_error_sample_and_one_teleport_count $M '\t\tteleports += 1\n\t\treturn\n' '\t\tteleports += 1\n'
run teleport_not_counted test_respawn_sequence_gives_no_prediction_error_sample_and_one_teleport_count $M '\t\tteleports += 1\n' '\t\tpass\n'
run jump_threshold_inclusive test_jump_exactly_at_teleport_jump_speed_is_not_an_anomaly_and_2_pow_minus_10_past_it_is $M '> _teleport_jump_speed * dt' '>= _teleport_jump_speed * dt'
run jump_not_an_error_sample test_unflagged_30m_jump_gives_one_rate_limited_unflagged_jump_anomaly_and_an_error_sample $M '\tprediction_samples += 1\n' '\tif (b.position - a.position).length() > _teleport_jump_speed * dt:\n\t\tnote_anomaly(UNFLAGGED_JUMP, now)\n\t\treturn\n\tprediction_samples += 1\n'
run no_rate_limit test_unflagged_jump_lines_are_one_per_interval_with_the_count_since_the_last_line $M 'now - _anomaly_last_line[kind] < _anomaly_log_interval' 'false'
run rate_limit_inclusive test_unflagged_jump_lines_are_one_per_interval_with_the_count_since_the_last_line $M '< _anomaly_log_interval' '<= _anomaly_log_interval'
run view_delay_last_peer_not_max test_view_delay_is_the_maximum_over_peers_plus_one_send_interval $M 'worst = v if not any else maxf(worst, v)' 'worst = v'
run view_delay_no_deviation test_view_delay_takes_each_peers_average_plus_two_deviations $M 'LATE_DEV_MARGIN * _late_dev[peer]' '0.0 * _late_dev[peer]'
run view_delay_unclamped test_view_delay_is_clamped_to_its_bounds $M 'clampf(worst + send_interval, _cfg.view_delay_min, _cfg.view_delay_max)' 'worst + send_interval'
run from_config_window_from_min_samples test_from_config_takes_the_window_from_clock_sample_window $C 'ClockSync.new(cfg.clock_sample_window,' 'ClockSync.new(cfg.clock_min_samples,'
run from_config_deadband_and_snap_swapped test_from_config_takes_deadband_slew_rate_and_snap_threshold_from_the_config $C 'cfg.clock_deadband, cfg.clock_slew_rate, cfg.clock_snap_threshold)' 'cfg.clock_snap_threshold, cfg.clock_slew_rate, cfg.clock_deadband)'
run default_slew_rate_changed test_net_config_new_fields_default_to_the_adr_values $N '@export var clock_slew_rate: float = 0.02' '@export var clock_slew_rate: float = 0.03'
run tres_contact_value_changed test_shipped_core_tres_clock_fields_equal_the_adr_values $T 'contact_extrapolation_max = 0.1\r\n' 'contact_extrapolation_max = 0.125\r\n'
run tres_field_omitted test_core_tres_writes_every_new_field_and_the_frozen_tres_none $T 'resync_ticks = 30\r\n' ''
rmdir "$LOCK"
for f in $FILES; do
  if cmp -s "$f" "$BAKDIR/$(basename "$f").bak"; then echo "restored: $f identical to its pre-mutation copy" >> "$E/mutation.txt"; else echo "restored: $f NOT IDENTICAL" >> "$E/mutation.txt"; fi
done
echo finished >> "$E/mutation.txt"
