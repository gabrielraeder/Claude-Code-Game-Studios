#!/usr/bin/env bash
# Story 048: class-cache import, parse of every changed script, then the story's suites and the networking unit dir with
# gdUnit --continue. Takes and releases the shared Godot lock. Usage: run_tests.sh <tag>
cd "$(dirname "$0")/../../../.." || exit 2
TAG="${1:-run}"
E=production/qa/evidence/core-rebuild-story-048
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
S="$E/${TAG}_summary.txt"; : > "$S"
"$G" --headless --path . --import > "$E/${TAG}_import.txt" 2>&1; echo "import $?" >> "$S"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://src/networking/handshake_codec.gd \
  res://src/networking/fake_net_queue.gd res://src/networking/host_aggregator.gd res://src/networking/net_link.gd \
  res://src/networking/net_metrics.gd res://src/networking/snapshot_codec.gd res://src/networking/net_kart_record.gd \
  res://src/networking/remote_kart_view.gd res://src/data/net_config.gd \
  res://tests/unit/networking/host_aggregation_test.gd res://tests/unit/networking/net_link_parts_test.gd \
  res://tests/unit/networking/frozen_flag_test.gd res://tests/integration/networking/net_link_handshake_test.gd \
  > "$E/${TAG}_parse.txt" 2>&1; echo "parse $?" >> "$S"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd \
  -a res://tests/unit/networking -a res://tests/integration/networking --continue --ignoreHeadlessMode \
  > "$E/${TAG}_suites.txt" 2>&1; echo "suites $?" >> "$S"
rmdir "$LOCK"
sed 's/\x1b\[[0-9;]*m//g' "$E/${TAG}_suites.txt" | grep -E 'FAILED|Executed test|Overall Summary|ERRORS' | head -60 >> "$S"
echo finished >> "$S"
