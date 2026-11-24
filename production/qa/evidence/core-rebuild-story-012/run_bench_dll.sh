#!/usr/bin/env bash
# Waits for a quiet machine, swaps the release-flag DLL in, runs the first-slice bench 3 times, always restores.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-012
while tasklist 2>/dev/null | grep -qi "Godot_v4\|scons"; do ping -n 6 127.0.0.1 >/dev/null; done
bash tools/build_native.sh --bench > $E/runs/bench-swap.txt 2>&1 || { echo "swap failed"; cat $E/runs/bench-swap.txt; exit 1; }
bash tools/bench_first_slice.sh $E/runs bench-dll 3 > $E/runs/bench-dll-console.txt 2>&1
bash tools/build_native.sh --restore > $E/runs/bench-restore.txt 2>&1
bash tools/build_native.sh --check >> $E/runs/bench-restore.txt 2>&1
echo finished
