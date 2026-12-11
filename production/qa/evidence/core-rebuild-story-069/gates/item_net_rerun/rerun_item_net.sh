#!/usr/bin/env bash
# Story 069 gates: regression.sh item_net failed (1/2 clients agree on hits; host vs client1 DIFFERENT, client2 IDENTICAL).
# Re-run only that check twice, under the shared lock (port 24690), on the same source. Codes in codes.txt.
cd "$(dirname "$0")/../../../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-069/gates/item_net_rerun
LOCK=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad/godot.lock
RUNS="${RUNS:-1 2}"  # RUNS=2 resumes after a run1 that finished (the session restart of 2026-12-11 killed run2)
case " $RUNS " in *" 1 "*) : > "$E/codes.txt" ;; esac
echo "head $(git rev-parse --short HEAD) status: $(git status --short | tr '\n' ';')" >> "$E/codes.txt"
for i in $RUNS; do
	until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
	CHECKS=item_net PORT=24690 bash tools/regression.sh "$E/out/run$i" > "$E/run$i.txt" 2>&1; echo "run$i item_net exit $?" >> "$E/codes.txt"
	rmdir "$LOCK"
done
echo finished >> "$E/codes.txt"
