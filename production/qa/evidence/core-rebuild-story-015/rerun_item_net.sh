#!/usr/bin/env bash
# Story 015: the final regression's item_net check failed (1/2 clients agree on hits). The legacy multiplayer game it runs does
# not load dogworks_core's KartBody (the only code this story changed), and the check has failed before on unrelated commits.
# Re-run that check alone, under the shared lock, on the same source (port 24690). Results in rerun_item_net_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-015
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/rerun_item_net_codes.txt"
echo "head $(git rev-parse --short HEAD) native_diff_lines $(git diff -- native/ | wc -l)" >> "$E/rerun_item_net_codes.txt"
CHECKS=item_net PORT=24690 bash tools/regression.sh "$E/rerun_item_net" > "$E/rerun_item_net.txt" 2>&1; echo "item_net $?" >> "$E/rerun_item_net_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/rerun_item_net_codes.txt"
