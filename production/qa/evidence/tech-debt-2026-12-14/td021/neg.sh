#!/usr/bin/env bash
. /c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad/td/td021/common.sh
lock
CHECKS="native_check native_negative" bash tools/regression.sh "$W/regression_rerun_negative" 2>&1 | strip > "$E/gate_regression_rerun_native_negative.txt"; echo "exit ${PIPESTATUS[0]}" | tee -a "$E/gate_regression_rerun_native_negative.txt"
bash tools/build_native.sh --check > "$E/build_native_check_final.txt" 2>&1; echo "check exit $?" | tee -a "$E/build_native_check_final.txt"
unlock
grep -E "^(PASS|FAIL|RESULT)" "$E/gate_regression_rerun_native_negative.txt"
grep -E "^FAIL" "$W/regression_rerun_negative/native_negative.txt"
