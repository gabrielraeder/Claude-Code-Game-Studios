#!/usr/bin/env bash
. /c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad/td/td021/common.sh
P=after
K=native/src/kart
lock
cp "$W/new/kart_body.cpp" "$W/new/kart_body.h" $K/
bash tools/build_native.sh > "$W/full/build_native_$P.txt" 2>&1; rc=$?; echo "build exit $rc" >> "$W/full/build_native_$P.txt"; retain build_native_$P; echo "build exit $rc"
if [ $rc != 0 ]; then
  cp "$W/orig/kart_body.cpp" "$W/orig/kart_body.h" $K/
  bash tools/build_native.sh > "$W/full/build_native_restore.txt" 2>&1; echo "restore build exit $?"
  bash tools/build_native.sh --check > "$W/full/check_restore.txt" 2>&1; echo "restore check exit $?"
  unlock; echo "ABORT build failed, sources restored"; exit 1
fi
{ git rev-parse HEAD; git status --short native; } > "$E/head_$P.txt"
bash tools/build_native.sh --check > "$E/build_native_check_$P.txt" 2>&1; echo "check exit $?" | tee -a "$E/build_native_check_$P.txt"
sha256sum addons/dogworks_core/bin/*.dll > "$E/dll_sha_$P.txt"
run_suite res://tests/integration/kart integration_kart_$P
run_suite res://tests/integration/race integration_race_$P
run_suite res://tests/unit/race unit_race_$P
run_suite res://tests/unit/kart unit_kart_$P
drive $P
run_suite res://tests/integration/collision gate_integration_collision
run_suite res://tests/unit gate_unit
bash tools/core_greps.sh 2>&1 | strip > "$E/gate_core_greps.txt"; echo "exit ${PIPESTATUS[0]}" | tee -a "$E/gate_core_greps.txt"
bash tools/native_exit_safety.sh 2>&1 | strip > "$E/gate_native_exit_safety.txt"; echo "exit ${PIPESTATUS[0]}" | tee -a "$E/gate_native_exit_safety.txt"
unlock
hashes $P
diff "$E/hashes_before.txt" "$E/hashes_after.txt" > "$E/hashes_diff.txt" 2>&1 && echo "IDENTICAL hashes_before.txt hashes_after.txt ($(wc -l < "$E/hashes_after.txt") lines)" | tee -a "$E/hashes_diff.txt"
diff "$W/full/drivehash_before.txt" "$W/full/drivehash_after.txt" > /dev/null && echo "IDENTICAL drive SIMHASH" | tee -a "$E/hashes_diff.txt"
cmp "$E/drive_norecord_before.txt" "$E/drive_norecord_after.txt" && echo "IDENTICAL drive_norecord_before.txt drive_norecord_after.txt (whole file: RUN, RESPAWN, SIMHASH)" | tee -a "$E/hashes_diff.txt"
echo done
