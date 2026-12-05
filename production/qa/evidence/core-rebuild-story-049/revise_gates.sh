#!/usr/bin/env bash
# Story 049 revise: parse, the coexistence suite unmutated, the revise mutants (each names its killer; restored and
# compared after), then the gates: core greps, full tests/unit + tests/integration/networking (V4 logs to revise_v4/),
# and the regression (PORT=24690, new outdir) only when a probe finds UDP 24690 free and no Godot process open (a
# process this script did not start is never stopped; the gate is skipped and reported). Godot runs only inside the lock.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-049
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
BAK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s049/bak_revise"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
L=src/networking/net_link.gd
mkdir -p "$BAK"; cp "$L" "$BAK/net_link.gd.bak"
restore() { cp "$BAK/net_link.gd.bak" "$L"; }
SUITE="-a res://tests/integration/networking/net_coexistence_test.gd"
fails_of() { sed 's/\x1b\[[0-9;]*m//g' "$1" | grep -E '> test_.* FAILED' | sed 's/.*> \(test_[a-z0-9_]*\) FAILED.*/\1/' | sort -u | tr '\n' ' '; }
gd() { "$G" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd "$@" --continue --ignoreHeadlessMode; }
lock() { until mkdir "$LOCK" 2>/dev/null; do sleep 5; done; }
unlock() { rmdir "$LOCK"; }
R="$E/revise_mutation.txt"; : > "$R"; S="$E/revise_gates.txt"; : > "$S"
lock
"$G" --headless --path . --import > "$E/revise_import.txt" 2>&1; echo "import $?" >> "$S"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://src/networking/net_link.gd \
  res://src/networking/clock_sync.gd res://tests/integration/networking/net_coexistence_test.gd \
  res://tests/unit/networking/clock_sync_test.gd > "$E/revise_parse.txt" 2>&1; pc=$?; echo "parse $pc" >> "$S"
if [ $pc != 0 ]; then unlock; echo "parse failed: stopped" >> "$S"; exit 1; fi
NET_COEXISTENCE_LOG_DIR="$E/revise_mutation_logs/unmutated" gd $SUITE > "$E/revise_mutation_unmutated.txt" 2>&1; echo "unmutated exit $? failed: $(fails_of "$E/revise_mutation_unmutated.txt")" >> "$R"
run() { # name target old new
  if ! python "$E/mutate.py" "$L" "$3" "$4"; then echo "$1 MUTATION NOT APPLIED" >> "$R"; restore; return; fi
  NET_COEXISTENCE_LOG_DIR="$E/revise_mutation_logs/$1" gd $SUITE > "$E/revise_mutation_$1.txt" 2>&1; code=$?
  f=$(fails_of "$E/revise_mutation_$1.txt")
  if echo " $f " | grep -q " $2 "; then hit=KILLED_BY_TARGET; elif [ "$code" != 0 ]; then hit=KILLED_OTHER; else hit=SURVIVED; fi
  echo "$1 exit $code $hit target=$2 failed: $f" >> "$R"
  restore
}
SEAM=test_an_excluded_client_still_connected_gets_nothing_and_its_messages_are_dropped
MIS=test_a_bake_key_mismatch_at_race_start_excludes_that_client_with_a_message
KEYS=test_an_oversized_bake_key_is_dropped_and_a_non_hex_one_is_shown_as_invalid
TWO=test_the_largest_round_trip_of_two_clients_wins_in_either_order_and_a_duplicate_is_listed_once
CLK=test_a_client_whose_clock_never_syncs_sends_clock_not_synced_after_race_ready_timeout
REJ=test_a_client_that_leaves_and_joins_again_has_no_race_config_or_held_reply
run excluded_records_taken $SEAM '\tif _is_host and _from_excluded(from):\n\t\treturn\n' ''
run excluded_event_routed $SEAM '\tif _from_excluded(from):\n\t\treturn\n\tvar route: int' '\tvar route: int'
run excluded_ping_answered $SEAM '\tmetrics.record_bytes_in(M_PING, PING_PAYLOAD)\n\tif _from_excluded(from):\n\t\treturn\n' '\tmetrics.record_bytes_in(M_PING, PING_PAYLOAD)\n'
run excluded_ready_guard $SEAM '\tmetrics.record_bytes_in(M_RACE_READY, RACE_READY_PAYLOAD + bake_key.length())\n\tif _from_excluded(from):\n\t\treturn\n' '\tmetrics.record_bytes_in(M_RACE_READY, RACE_READY_PAYLOAD + bake_key.length())\n'
run excluded_still_live $SEAM '\tif at >= 0:\n\t\t_live_peers.remove_at(at)\n\t_excluded[peer] = true' '\t_excluded[peer] = true'
run refuse_seam_ignored $SEAM '\tif refuse_peer.is_valid():\n\t\trefuse_peer.call(peer)\n\telse:\n\t\t_refuse(peer)\n' '\t_refuse(peer)\n'
run refuse_before_notice $MIS '\t_rpc_now(M_RACE_EXCLUDED,' '\t_refuse(peer)\n\t_rpc_now(M_RACE_EXCLUDED,'
run bad_code_kept test_each_refusal_code_is_excluded_with_its_own_reason '\telif code < RaceConfig.ReadyCode.OK or code > RaceConfig.ReadyCode.LOAD_FAILED:\n\t\twhy = EXCLUDED_BAD_CODE\n' ''
run bake_key_cap_removed $KEYS '\tif bake_key.length() > BAKE_KEY_MAX:\n\t\tmetrics.note_anomaly(OVERSIZED_READY, _now_s())\n\t\treturn\n' ''
run bake_key_cap_inclusive $KEYS 'if bake_key.length() > BAKE_KEY_MAX:' 'if bake_key.length() >= BAKE_KEY_MAX:'
run short_key_unfiltered $KEYS '\t\tif not HEX_DIGITS.contains(key[i]):\n\t\t\treturn "invalid"\n' '\t\tpass\n'
run bad_rtt_accepted test_a_non_finite_or_negative_round_trip_counts_as_none 'var rtt: float = rtt_max if is_finite(rtt_max) and rtt_max >= 0.0 else 0.0' 'var rtt: float = rtt_max'
run rtt_last_not_max $TWO '_ready_rtt_max = maxf(_ready_rtt_max, rtt)' '_ready_rtt_max = rtt'
run rtt_log_running_max $TWO '[from, roundi(rtt * MSEC_PER_SEC)]' '[from, roundi(_ready_rtt_max * MSEC_PER_SEC)]'
run unexpected_before_race test_a_race_ready_before_any_race_is_an_anomaly_and_excludes_no_one 'if not _ready_open or not _ready_pending.has(from):' 'if _ready_open and not _ready_pending.has(from):'
run clock_not_synced_never_sent $CLK '\telif _ready_held and int(now_usec.call()) - _ready_held_since_usec >= int(_config.race_ready_timeout * USEC_PER_SEC):\n\t\t_ready_held = false\n\t\t_send_race_ready(RaceConfig.ReadyCode.CLOCK_NOT_SYNCED)\n' ''
run clock_give_up_exclusive $CLK '- _ready_held_since_usec >= int(' '- _ready_held_since_usec > int('
run close_keeps_race_config $REJ '\t_race_config = null\n\t_ready_held = false\n\t_race_excluded = false' '\t_ready_held = false\n\t_race_excluded = false'
run close_keeps_held $REJ '\t_race_config = null\n\t_ready_held = false\n\t_race_excluded = false' '\t_race_config = null\n\t_race_excluded = false'
if cmp -s "$L" "$BAK/net_link.gd.bak"; then echo "restored: $L identical" >> "$R"; else echo "restored: $L NOT IDENTICAL" >> "$R"; fi
echo "mutation finished" >> "$R"
unlock
bash tools/core_greps.sh > "$E/revise_core_greps.txt" 2>&1; echo "core_greps $?" >> "$S"
lock
NET_COEXISTENCE_LOG_DIR="$E/revise_v4" gd -a res://tests/unit -a res://tests/integration/networking > "$E/revise_unit.txt" 2>&1; echo "unit+integration_networking $?" >> "$S"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_unit.txt" | grep -E 'Overall Summary|Executed test' >> "$S"
echo "unit failed: $(fails_of "$E/revise_unit.txt")" >> "$S"
P="$E/revise_port_probe.txt"
{ echo "probe $(date -Iseconds) (inside the lock, before the regression)"; echo "-- UDP sockets on 24690:"; netstat -ano -p UDP | grep -E ':24690 ' ; echo "-- Godot processes open:";
  powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name like 'Godot%'\" | ForEach-Object { '{0} {1}' -f \$_.ProcessId, \$_.CommandLine }"; } > "$P" 2>&1
busy_port=$(netstat -ano -p UDP | grep -cE ':24690 ')
busy_godot=$(powershell -NoProfile -Command "(Get-CimInstance Win32_Process -Filter \"Name like 'Godot%'\" | Measure-Object).Count" | tr -d '\r ')
echo "probe: udp24690_sockets=$busy_port godot_processes=$busy_godot" >> "$P"
if [ "$busy_port" = 0 ] && [ "$busy_godot" = 0 ]; then
  PORT=24690 bash tools/regression.sh "$E/revise_regression" > "$E/revise_regression.txt" 2>&1; echo "regression $?" >> "$S"
  grep -E '^(PASS|FAIL|WARN|RESULT)' "$E/revise_regression.txt" >> "$S"
else
  echo "regression SKIPPED: UDP 24690 sockets=$busy_port, Godot processes open=$busy_godot (not started by this script; not stopped), see revise_port_probe.txt" >> "$S"
fi
unlock
echo "gates finished" >> "$S"
