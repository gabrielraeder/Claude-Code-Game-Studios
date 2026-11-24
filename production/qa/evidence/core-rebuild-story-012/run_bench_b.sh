#!/usr/bin/env bash
# Phase B bench: waits for a quiet machine, swaps the bench DLL in, 3 spread runs then 3 --cluster runs, always restores.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-012
for attempt in 1 2 3 4 5 6; do
	while tasklist 2>/dev/null | grep -qi "Godot_v4\|scons"; do ping -n 6 127.0.0.1 >/dev/null; done
	bash tools/build_native.sh --bench > $E/runs2/swap.txt 2>&1 && break
	echo "swap attempt $attempt refused" >> $E/runs2/attempts.txt
	sleep 5
done
[ -e native/bin/bench.lock ] || ls addons/dogworks_core/bin/bench.lock >/dev/null 2>&1 || true
bash tools/bench_first_slice.sh $E/runs2 spread 3 > $E/runs2/spread-console.txt 2>&1
bash tools/bench_first_slice.sh $E/runs2 cluster 3 --cluster > $E/runs2/cluster-console.txt 2>&1
bash tools/build_native.sh --restore > $E/runs2/restore.txt 2>&1
bash tools/build_native.sh --check >> $E/runs2/restore.txt 2>&1
echo finished > $E/runs2/done.txt
