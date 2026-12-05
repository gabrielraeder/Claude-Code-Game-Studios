#!/usr/bin/env bash
# Story 048 revise: mutation pass on the revise rules (each mutant names its intended killer; the 4 story suites with
# gdUnit --continue), then gates on the restored tree: import, parse, core greps, story suites + full tests/unit (a
# test file of another story that does not parse is left out and named), and
# CHECKS="core_greps native_negative" PORT=24690 tools/regression.sh. Holds the shared Godot lock for the whole run.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-048
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
BAK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/bak048r"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
A=src/networking/host_aggregator.gd; L=src/networking/net_link.gd; M=src/networking/net_metrics.gd
FILES="$A $L $M"
mkdir -p "$BAK"; for f in $FILES; do cp "$f" "$BAK/$(basename "$f").bak"; done
restore() { for f in $FILES; do cp "$BAK/$(basename "$f").bak" "$f"; done; }
SUITES="-a res://tests/unit/networking/host_aggregation_test.gd -a res://tests/unit/networking/net_link_parts_test.gd -a res://tests/unit/networking/frozen_flag_test.gd -a res://tests/integration/networking/net_link_handshake_test.gd"
fails_of() { sed 's/\x1b\[[0-9;]*m//g' "$1" | grep -E '> test_.* FAILED' | sed 's/.*> \(test_[a-z0-9_]*\) FAILED.*/\1/' | sort -u | tr '\n' ' '; }
gd() { "$G" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd "$@" --continue --ignoreHeadlessMode; }
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
R="$E/revise_mutation.txt"; : > "$R"
"$G" --headless --path . --import > "$E/revise_mutation_import.txt" 2>&1; echo "import $?" >> "$R"
gd $SUITES > "$E/revise_mutation_unmutated.txt" 2>&1; echo "unmutated exit $? failed: $(fails_of "$E/revise_mutation_unmutated.txt")" >> "$R"
run() { # name target file old new
  if ! python "$E/mutate.py" "$3" "$4" "$5"; then echo "$1 MUTATION NOT APPLIED" >> "$R"; restore; return; fi
  gd $SUITES > "$E/revise_mutation_$1.txt" 2>&1; code=$?
  f=$(fails_of "$E/revise_mutation_$1.txt")
  if echo " $f " | grep -q " $2 "; then hit=KILLED_BY_TARGET; elif [ "$code" != 0 ]; then hit=KILLED_OTHER; else hit=SURVIVED; fi
  echo "$1 exit $code $hit target=$2 failed: $f" >> "$R"
  restore
}
RS=test_a_new_race_and_a_new_session_start_metrics_from_zero
RZ=test_reset_starts_from_zero_totals
EW=test_start_race_warns_when_race_epoch_lead_is_short_for_the_measured_rtt
PL=test_a_client_leaving_is_forgotten_by_metrics_and_its_slots_go_stale
OC=test_the_owner_cache_follows_the_slot_table_after_refresh_owners
G1=test_with_two_clients_a_bump_reaches_only_its_victim_and_other_events_everyone_but_the_sender
run reset_not_in_start_race $RS $L '\tmetrics.reset()\n\taggregator.start_race(config)\n' '\taggregator.start_race(config)\n'
run reset_not_in_open $RS $L '\t\tmetrics = NetMetrics.new(config, SIM_DT, log_line)\n\tmetrics.reset()\n' '\t\tmetrics = NetMetrics.new(config, SIM_DT, log_line)\n'
run reset_keeps_bytes $RZ $M '\tbytes_out = 0\n\tbytes_in = 0\n\t_has_rtt = false\n' '\t_has_rtt = false\n'
run reset_keeps_anomalies $RZ $M '\t_anomaly_total.clear()\n' ''
run reset_keeps_rtt_max $RZ $M '\trtt_max = 0.0\n\tclock_err = 0.0\n' '\tclock_err = 0.0\n'
run reset_keeps_rtt_smoothing $RZ $M '\t_has_rtt = false\n\t_late_avg.clear()\n' '\t_late_avg.clear()\n'
run epoch_check_never $EW $L '\tif not _config.race_epoch_lead_valid(metrics.rtt_max):\n' '\tif false:\n'
run epoch_check_always $EW $L '\tif not _config.race_epoch_lead_valid(metrics.rtt_max):\n' '\tif true:\n'
run epoch_check_after_reset $EW $L '\tif not _config.race_epoch_lead_valid(metrics.rtt_max):\n\t\t_log(' '\tmetrics.reset()\n\tif not _config.race_epoch_lead_valid(metrics.rtt_max):\n\t\t_log('
run drop_peer_not_called $PL $L '\taggregator.drop_peer(id)\n' ''
run drop_peer_noop test_a_departed_peers_held_record_is_not_forwarded_on_the_next_send_tick $A '\t\t\t_has_held[s] = 0\n\t\t\tdropped += 1\n' '\t\t\tdropped += 1\n'
run refresh_ignores_rows $OC $A '\t\t\t_owner_by_slot[row.slot] = row.owner_peer\n' '\t\t\tpass\n'
run start_race_no_refresh $OC $A '\trace_config = config\n\trefresh_owners()\n' '\trace_config = config\n'
run event_back_to_sender $G1 $L '\t\t\tif p != from:\n\t\t\t\tsend_event(bytes, p)\n' '\t\t\tsend_event(bytes, p)\n'
run bump_to_sender_not_route $G1 $L '\telse:\n\t\tsend_event(bytes, route)\n' '\telse:\n\t\tsend_event(bytes, from)\n'
run item_hazard_skew_removed test_item_and_hazard_hits_farther_than_max_tick_skew_are_dropped $A '\t\tNetEventCodec.Kind.ITEM_HIT, NetEventCodec.Kind.HAZARD_HIT:\n\t\t\tif _tick_skewed(_event.tick, target_tick):\n' '\t\tNetEventCodec.Kind.ITEM_HIT, NetEventCodec.Kind.HAZARD_HIT:\n\t\t\tif false:\n'
run bad_record_breaks test_a_non_finite_record_is_skipped_and_the_next_owned_record_is_held $A '\t\t\t_metrics.note_anomaly(BAD_RECORD, now)\n\t\t\tcontinue\n' '\t\t\t_metrics.note_anomaly(BAD_RECORD, now)\n\t\t\tbreak\n'
run live_peer_not_added test_v10_client_and_v10_host_pass_the_handshake $L '\tif not _live_peers.has(id):\n\t\t_live_peers.append(id)\n' ''
run live_peer_not_removed $PL $L '\tif at >= 0:\n\t\t_live_peers.remove_at(at)\n' ''
for f in $FILES; do if cmp -s "$f" "$BAK/$(basename "$f").bak"; then echo "restored: $f identical" >> "$R"; else echo "restored: $f NOT IDENTICAL" >> "$R"; fi; done
echo "mutation finished" >> "$R"
S="$E/revise_gates.txt"; : > "$S"
"$G" --headless --path . --import > "$E/revise_final_import.txt" 2>&1; echo "import $?" >> "$S"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://src/networking/handshake_codec.gd \
  res://src/networking/fake_net_queue.gd res://src/networking/host_aggregator.gd res://src/networking/net_link.gd \
  res://src/networking/net_metrics.gd res://src/networking/snapshot_codec.gd res://src/networking/net_kart_record.gd \
  res://src/networking/remote_kart_view.gd res://src/data/net_config.gd \
  res://tests/unit/networking/host_aggregation_test.gd res://tests/unit/networking/net_link_parts_test.gd \
  res://tests/unit/networking/frozen_flag_test.gd res://tests/integration/networking/net_link_handshake_test.gd \
  > "$E/revise_final_parse.txt" 2>&1; echo "parse $?" >> "$S"
grep -ciE "warning" "$E/revise_final_parse.txt" | sed 's/^/parse warning lines: /' >> "$S"
bash tools/core_greps.sh > "$E/revise_final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$S"
grep '^FAIL' "$E/revise_final_core_greps.txt" >> "$S"
# Every tests/unit suite file that parses; a foreign one that does not is named and left out.
ARGS=""
for f in $(find tests/unit -name '*_test.gd' | sort); do
  if "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" > /dev/null 2>&1; then ARGS="$ARGS -a res://$f"; else echo "left out (does not parse): $f ($(git status --short -- "$f" | cut -c1-2))" >> "$S"; fi
done
gd $ARGS -a res://tests/integration/networking > "$E/revise_final_unit.txt" 2>&1; echo "unit+story_integration $?" >> "$S"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_final_unit.txt" | grep -E 'Overall Summary|Executed test' >> "$S"
echo "unit failed: $(fails_of "$E/revise_final_unit.txt")" >> "$S"
CHECKS="core_greps native_negative" PORT=24690 bash tools/regression.sh "$E/revise_regression" > "$E/revise_regression.txt" 2>&1; echo "regression $?" >> "$S"
rmdir "$LOCK"
grep -E '^(PASS|FAIL|WARN|RESULT)' "$E/revise_regression.txt" >> "$S"
echo "gates finished" >> "$S"
