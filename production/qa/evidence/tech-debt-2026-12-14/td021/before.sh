#!/usr/bin/env bash
. /c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad/td/td021/common.sh
P=before
lock
{ git rev-parse HEAD; git status --short native; } > "$E/head_$P.txt"
bash tools/build_native.sh --check > "$E/build_native_check_$P.txt" 2>&1; rc=$?; echo "check exit $rc" >> "$E/build_native_check_$P.txt"
if [ $rc != 0 ]; then unlock; echo "ABORT check failed"; exit 1; fi
sha256sum addons/dogworks_core/bin/*.dll > "$E/dll_sha_$P.txt"
run_suite res://tests/integration/kart integration_kart_$P
run_suite res://tests/integration/race integration_race_$P
run_suite res://tests/unit/race unit_race_$P
run_suite res://tests/unit/kart unit_kart_$P
drive $P
unlock
hashes $P
echo done
