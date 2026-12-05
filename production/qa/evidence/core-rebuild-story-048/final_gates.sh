#!/usr/bin/env bash
# Story 048: mutation pass (each mutant names the test written to kill it; the 4 story suites run with gdUnit --continue),
# then the gates on the restored tree: parse, story suites + full tests/unit, core greps, regression (PORT=24690).
# Holds the shared Godot lock for the whole run. Every mutated file is restored from its copy and compared at the end.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-048
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
BAK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/bak048"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
A=src/networking/host_aggregator.gd; C=src/networking/snapshot_codec.gd; V=src/networking/remote_kart_view.gd
L=src/networking/net_link.gd; Q=src/networking/fake_net_queue.gd; N=src/data/net_config.gd
T=assets/data/core/net_config.tres; M=src/networking/net_metrics.gd; H=src/networking/handshake_codec.gd
FILES="$A $C $V $L $Q $N $T $M $H"
mkdir -p "$BAK"; for f in $FILES; do cp "$f" "$BAK/$(basename "$f").bak"; done
restore() { for f in $FILES; do cp "$BAK/$(basename "$f").bak" "$f"; done; }
SUITES="-a res://tests/unit/networking/host_aggregation_test.gd -a res://tests/unit/networking/net_link_parts_test.gd -a res://tests/unit/networking/frozen_flag_test.gd -a res://tests/integration/networking/net_link_handshake_test.gd"
fails_of() { sed 's/\x1b\[[0-9;]*m//g' "$1" | grep -E '> test_.* FAILED' | sed 's/.*> \(test_[a-z0-9_]*\) FAILED.*/\1/' | sort -u | tr '\n' ' '; }
gd() { "$G" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd "$@" --continue --ignoreHeadlessMode; }
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
R="$E/mutation.txt"; : > "$R"
"$G" --headless --path . --import > "$E/mutation_import.txt" 2>&1; echo "import $?" >> "$R"
gd $SUITES > "$E/mutation_unmutated.txt" 2>&1; echo "unmutated exit $? failed: $(fails_of "$E/mutation_unmutated.txt")" >> "$R"
run() { # name target file old new
  if ! python "$E/mutate.py" "$3" "$4" "$5"; then echo "$1 MUTATION NOT APPLIED" >> "$R"; restore; return; fi
  gd $SUITES > "$E/mutation_$1.txt" 2>&1; code=$?
  f=$(fails_of "$E/mutation_$1.txt")
  if echo " $f " | grep -q " $2 "; then hit=KILLED_BY_TARGET; elif [ "$code" != 0 ]; then hit=KILLED_OTHER; else hit=SURVIVED; fi
  echo "$1 exit $code $hit target=$2 failed: $f" >> "$R"
  restore
}
run or_removed test_replacing_a_held_record_ors_its_events_into_the_new_one $A '\t\t_held[slot].events |= previous.events\n' '\t\tpass\n'
run record_owner_unchecked test_a_record_from_a_peer_that_does_not_own_its_slot_is_dropped_and_logged $A 'if race_config.owner_of(slot) != sender or slot >= RaceLayout.MAX_SLOTS:' 'if slot >= RaceLayout.MAX_SLOTS:'
run event_owner_unchecked test_a_bump_from_a_peer_that_does_not_own_from_slot_is_dropped_and_logged $A 'if race_config.owner_of(NetEventCodec.owner_slot(bytes)) != sender:' 'if false:'
run self_bump_allowed test_a_bump_with_from_slot_equal_to_slot_is_dropped_and_logged $A 'if _event.from_slot == _event.to_slot:' 'if false:'
run skew_inclusive test_a_record_or_bump_farther_than_max_tick_skew_from_the_target_is_dropped $A 'absi(tick - target_tick) > _cfg.max_tick_skew' 'absi(tick - target_tick) >= _cfg.max_tick_skew'
run skew_literal test_max_tick_skew_is_read_from_the_config $A 'absi(tick - target_tick) > _cfg.max_tick_skew' 'absi(tick - target_tick) > 120'
run receiver_own_slot_sent test_a_packet_for_a_client_holds_local_and_other_clients_records_never_its_own $A 'if _has_held[s] == 0 or _owner(s) == to_peer:' 'if _has_held[s] == 0:'
run forward_noop test_a_forwarded_record_is_not_merged_into_the_next_one $A 'func mark_forwarded() -> void:\n\tfor i: int in RaceLayout.MAX_SLOTS:\n\t\t_has_held[i] = 0\n' 'func mark_forwarded() -> void:\n\tpass\n'
run bump_route_sender test_an_owned_bump_goes_to_the_owner_of_to_slot $A 'var owner: int = race_config.owner_of(_event.to_slot)' 'var owner: int = sender'
run sink_push_dropped test_accepted_records_go_to_the_sink_and_dropped_ones_do_not $A '\t\tif sink != null:\n\t\t\tsink.push(_scratch)\n' ''
run frozen_not_written test_frozen_round_trips_through_flags_bit_4 $C '\tif rec.frozen:\n\t\tflags |= FLAG_FROZEN\n' ''
run frozen_not_read test_not_frozen_writes_bit_4_as_0_and_reads_false $C '\tout.frozen = (flags & FLAG_FROZEN) != 0\n' ''
run eligible_ignores_frozen test_contact_eligible_refuses_a_frozen_sampled_record $V '\tif sampled_frozen:\n\t\treturn false\n' ''
run copy_drops_frozen test_contact_eligible_refuses_a_frozen_sampled_record $V '\tdst.frozen = src.frozen\n' ''
run view_frozen_not_set test_contact_eligible_refuses_a_frozen_sampled_record $V '\tsampled_frozen = out.frozen\n' ''
run relay_true test_server_relay_is_false_on_host_and_client $L '\t_mp.server_relay = false\n\t_mp.auth_timeout' '\t_mp.server_relay = true\n\t_mp.auth_timeout'
run auth_accepts_any test_the_constant_v9_packet_is_refused_with_a_message_on_both_sides $L 'if theirs == advertised_version:\n\t\t\t_answered[id] = true' 'if true:\n\t\t\t_answered[id] = true'
run event_channel_0 test_snapshots_use_channel_1_unreliable_ordered_and_events_channel_2_reliable $L '@rpc("any_peer", "call_remote", "reliable", 2)' '@rpc("any_peer", "call_remote", "reliable", 0)'
run fake_queue_bypassed test_fake_lag_holds_an_event_until_due_and_fake_loss_drops_only_snapshots $L '\tif fake_net.has_delay():\n' '\tif false:\n'
run peer_left_no_forget test_a_client_leaving_is_forgotten_by_metrics_and_its_slots_go_stale $L '\tmetrics.forget_peer(peer)\n' ''
run slot_not_marked_stale test_a_client_leaving_is_forgotten_by_metrics_and_its_slots_go_stale $L '\t\t\tremote_set.mark_stale(s)\n' '\t\t\tpass\n'
run end_race_no_flush test_end_race_flushes_suppressed_anomalies_and_logs_the_summary $L '\tmetrics.flush_anomaly_log(_now_s())\n' ''
run queue_reliable_unordered test_fake_queue_keeps_reliable_order_per_channel_under_jitter $Q '\t\tat = maxi(at, _last_reliable_at[channel])\n' ''
run loss_hits_reliable test_fake_loss_drops_only_droppable_messages $Q 'if not droppable or loss_pct <= 0.0:' 'if loss_pct <= 0.0:'
run default_skew_changed test_new_net_config_fields_default_to_the_adr_values_and_are_valid $N '@export var max_tick_skew: int = 120' '@export var max_tick_skew: int = 100'
run tres_skew_changed test_core_tres_carries_the_new_fields_and_the_frozen_tres_does_not $T 'max_tick_skew = 120\n' 'max_tick_skew = 100\n'
run timeout_min_exclusive test_race_ready_timeout_range_is_3_to_60_inclusive $N 'race_ready_timeout < RACE_READY_TIMEOUT_MIN' 'race_ready_timeout <= RACE_READY_TIMEOUT_MIN'
run skew_max_exclusive test_max_tick_skew_range_is_30_to_600_inclusive $N 'max_tick_skew > MAX_TICK_SKEW_MAX' 'max_tick_skew >= MAX_TICK_SKEW_MAX'
run epoch_factor_dropped test_race_epoch_lead_must_cover_two_round_trips_plus_0_2_s $N 'race_epoch_lead >= RACE_EPOCH_LEAD_RTT_FACTOR * rtt_max' 'race_epoch_lead >= rtt_max'
run invalid_config_hosts test_an_invalid_config_is_refused_before_any_socket_opens $L '\tif not errors.is_empty():\n' '\tif false:\n'
run stale_not_counted test_stale_frames_are_counted_apart_from_posed_frames $M '\t\tstale_frames += 1\n' ''
run no_overhead test_bytes_are_counted_per_method_with_the_v5_datagram_overhead $M 'var n: int = payload_size + DATAGRAM_OVERHEAD\n\tbytes_out += n' 'var n: int = payload_size\n\tbytes_out += n'
run window_not_reset test_close_window_gives_one_csv_row_and_starts_a_new_window $M '\t_win_stale = 0\n' ''
run handshake_ignores_magic test_handshake_decodes_the_constant_v9_packet_as_9_and_rejects_foreign_data $H 'if data.slice(0, MAGIC.length()).get_string_from_ascii() != MAGIC:' 'if false:'
for f in $FILES; do if cmp -s "$f" "$BAK/$(basename "$f").bak"; then echo "restored: $f identical" >> "$R"; else echo "restored: $f NOT IDENTICAL" >> "$R"; fi; done
echo "mutation finished" >> "$R"
# Gates on the restored tree
S="$E/final_gates.txt"; : > "$S"
"$G" --headless --path . --import > "$E/final_import.txt" 2>&1; echo "import $?" >> "$S"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://src/networking/handshake_codec.gd \
  res://src/networking/fake_net_queue.gd res://src/networking/host_aggregator.gd res://src/networking/net_link.gd \
  res://src/networking/net_metrics.gd res://src/networking/snapshot_codec.gd res://src/networking/net_kart_record.gd \
  res://src/networking/remote_kart_view.gd res://src/data/net_config.gd \
  res://tests/unit/networking/host_aggregation_test.gd res://tests/unit/networking/net_link_parts_test.gd \
  res://tests/unit/networking/frozen_flag_test.gd res://tests/integration/networking/net_link_handshake_test.gd \
  > "$E/final_parse.txt" 2>&1; echo "parse $?" >> "$S"
bash tools/core_greps.sh > "$E/final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$S"
gd -a res://tests/unit -a res://tests/integration/networking > "$E/final_unit.txt" 2>&1; echo "unit+story_integration $?" >> "$S"
sed 's/\x1b\[[0-9;]*m//g' "$E/final_unit.txt" | grep -E 'Overall Summary|Executed test' >> "$S"
echo "unit failed: $(fails_of "$E/final_unit.txt")" >> "$S"
PORT=24690 bash tools/regression.sh "$E/final_regression" > "$E/final_regression.txt" 2>&1; rc=$?; echo "regression $rc" >> "$S"
if [ $rc != 0 ] && grep -q '^FAIL item_net' "$E/final_regression.txt" && [ "$(grep -c '^FAIL ' "$E/final_regression.txt")" = 1 ]; then
  CHECKS=item_net PORT=24690 bash tools/regression.sh "$E/final_rerun_item_net" > "$E/final_rerun_item_net.txt" 2>&1; echo "rerun item_net $?" >> "$S"
fi
rmdir "$LOCK"
grep -E '^(PASS|FAIL|WARN|RESULT)' "$E/final_regression.txt" >> "$S"
echo "gates finished" >> "$S"
