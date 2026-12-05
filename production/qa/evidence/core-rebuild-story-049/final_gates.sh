#!/usr/bin/env bash
# Story 049: mutation pass (each mutant names the test written to kill it; the story suites run with gdUnit --continue),
# then the gates on the restored tree: import, parse, core greps, full tests/unit + tests/integration/networking (the
# coexistence logs go to v4/), regression (PORT=24690, new outdir). Holds the shared Godot lock only while Godot runs.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-049
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
BAK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s049/bak"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
L=src/networking/net_link.gd; K=src/networking/clock_sync.gd
FILES="$L $K"
mkdir -p "$BAK"; for f in $FILES; do cp "$f" "$BAK/$(basename "$f").bak"; done
restore() { for f in $FILES; do cp "$BAK/$(basename "$f").bak" "$f"; done; }
SUITES="-a res://tests/integration/networking/net_coexistence_test.gd -a res://tests/unit/networking/clock_sync_test.gd"
fails_of() { sed 's/\x1b\[[0-9;]*m//g' "$1" | grep -E '> test_.* FAILED' | sed 's/.*> \(test_[a-z0-9_]*\) FAILED.*/\1/' | sort -u | tr '\n' ' '; }
gd() { "$G" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd "$@" --continue --ignoreHeadlessMode; }
lock() { until mkdir "$LOCK" 2>/dev/null; do sleep 5; done; }
unlock() { rmdir "$LOCK"; }
R="$E/mutation.txt"; : > "$R"
lock
"$G" --headless --path . --import > "$E/mutation_import.txt" 2>&1; echo "import $?" >> "$R"
NET_COEXISTENCE_LOG_DIR="$E/mutation_logs/unmutated" gd $SUITES > "$E/mutation_unmutated.txt" 2>&1; echo "unmutated exit $? failed: $(fails_of "$E/mutation_unmutated.txt")" >> "$R"
run() { # name target file old new
  if ! python "$E/mutate.py" "$3" "$4" "$5"; then echo "$1 MUTATION NOT APPLIED" >> "$R"; restore; return; fi
  NET_COEXISTENCE_LOG_DIR="$E/mutation_logs/$1" gd $SUITES > "$E/mutation_$1.txt" 2>&1; code=$?
  f=$(fails_of "$E/mutation_$1.txt")
  if echo " $f " | grep -q " $2 "; then hit=KILLED_BY_TARGET; elif [ "$code" != 0 ]; then hit=KILLED_OTHER; else hit=SURVIVED; fi
  echo "$1 exit $code $hit target=$2 failed: $f" >> "$R"
  restore
}
MIS=test_a_bake_key_mismatch_at_race_start_excludes_that_client_with_a_message
run host_trusts_code test_a_client_reporting_ok_with_another_bake_key_is_excluded_by_the_host $L 'if code == RaceConfig.ReadyCode.OK and bake_key == rc.bake_key:' 'if code == RaceConfig.ReadyCode.OK:'
run no_exclusion_notice $MIS $L '\t_rpc_now(M_RACE_EXCLUDED, peer, [code, reason], RACE_EXCLUDED_PAYLOAD + reason.to_utf8_buffer().size())\n' ''
run excluded_not_dropped $MIS $L '\tpeer_excluded.emit(peer, code, reason)\n\t_refuse(peer)\n' '\tpeer_excluded.emit(peer, code, reason)\n'
run excluded_reports_host_lost $MIS $L 'not _handshake_failed and not _race_excluded:' 'not _handshake_failed:'
run reason_keys_swapped $MIS $L '_short_key(bake_key), _short_key(rc.bake_key)' '_short_key(rc.bake_key), _short_key(bake_key)'
run excluded_records_taken $MIS $L '\tif _is_host and _excluded.has(from):\n\t\treturn\n' ''
run timeout_inclusive test_race_ready_timeout_excludes_a_silent_client_and_not_before $L 'int(now_usec.call()) < _ready_deadline_usec' 'int(now_usec.call()) <= _ready_deadline_usec'
run timeout_literal test_race_ready_timeout_excludes_a_silent_client_and_not_before $L 'int(_config.race_ready_timeout * USEC_PER_SEC)' 'int(10.0 * USEC_PER_SEC)'
run silent_not_excluded test_race_ready_timeout_excludes_a_silent_client_and_not_before $L 'for p: int in _ready_pending.keys():' 'for p: int in []:'
RTT=test_an_ok_reply_waits_for_the_clock_and_its_round_trip_feeds_the_epoch_lead_check
run ok_not_held $RTT $L 'if code == RaceConfig.ReadyCode.OK and clock.sample_count() < _config.clock_min_samples:' 'if false:'
run rtt_not_recorded $RTT $L '\t\t\t_ready_rtt_max = maxf(_ready_rtt_max, rtt_max)\n' '\t\t\tpass\n'
run completion_no_epoch_check $RTT $L '\t_warn_epoch_lead(maxf(metrics.rtt_max, _ready_rtt_max))\n' ''
run unexpected_ready_accepted $RTT $L 'if not _ready_open or not _ready_pending.has(from):' 'if false:'
run client_accepts_v9_host test_a_new_v10_client_is_refused_by_the_frozen_v9_host_with_a_message $L '\t\tif theirs == advertised_version:\n\t\t\t_mp.complete_auth(HostAggregator.HOST_PEER)' '\t\tif true:\n\t\t\t_mp.complete_auth(HostAggregator.HOST_PEER)'
run host_accepts_v9_client test_a_frozen_v9_client_is_refused_by_the_new_v10_host_with_a_message $L 'if theirs == advertised_version:\n\t\t\t_answered[id] = true' 'if true:\n\t\t\t_answered[id] = true'
run rtt_max_first_only test_rtt_max_is_the_largest_round_trip_the_window_holds $K '\tfor i: int in _held:\n\t\tout = maxf(out, _rtt[i])' '\tfor i: int in 1:\n\t\tout = maxf(out, _rtt[i])'
for f in $FILES; do if cmp -s "$f" "$BAK/$(basename "$f").bak"; then echo "restored: $f identical" >> "$R"; else echo "restored: $f NOT IDENTICAL" >> "$R"; fi; done
echo "mutation finished" >> "$R"
# Gates on the restored tree
S="$E/final_gates.txt"; : > "$S"
"$G" --headless --path . --import > "$E/final_import.txt" 2>&1; echo "import $?" >> "$S"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://src/networking/net_link.gd \
  res://src/networking/clock_sync.gd res://tests/integration/networking/net_coexistence_test.gd \
  res://tests/unit/networking/clock_sync_test.gd > "$E/final_parse.txt" 2>&1; echo "parse $?" >> "$S"
unlock
bash tools/core_greps.sh > "$E/final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$S"
lock
NET_COEXISTENCE_LOG_DIR="$E/v4" gd -a res://tests/unit -a res://tests/integration/networking > "$E/final_unit.txt" 2>&1; echo "unit+integration_networking $?" >> "$S"
unlock
sed 's/\x1b\[[0-9;]*m//g' "$E/final_unit.txt" | grep -E 'Overall Summary|Executed test' >> "$S"
echo "unit failed: $(fails_of "$E/final_unit.txt")" >> "$S"
lock
PORT=24690 bash tools/regression.sh "$E/final_regression" > "$E/final_regression.txt" 2>&1; rc=$?; echo "regression $rc" >> "$S"
if [ $rc != 0 ] && grep -q '^FAIL item_net' "$E/final_regression.txt" && [ "$(grep -c '^FAIL ' "$E/final_regression.txt")" = 1 ]; then
  CHECKS=item_net PORT=24690 bash tools/regression.sh "$E/final_rerun_item_net" > "$E/final_rerun_item_net.txt" 2>&1; echo "rerun item_net $?" >> "$S"
fi
unlock
grep -E '^(PASS|FAIL|WARN|RESULT)' "$E/final_regression.txt" >> "$S"
echo "gates finished" >> "$S"
