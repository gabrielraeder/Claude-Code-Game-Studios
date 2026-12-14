#!/usr/bin/env bash
. /c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad/td/td021/common.sh
lock
"$G" --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd  -a res://tests/unit/ai -a res://tests/unit/collision -a res://tests/unit/course -a res://tests/unit/data -a res://tests/unit/drive -a res://tests/unit/items -a res://tests/unit/kart -a res://tests/unit/native -a res://tests/unit/pipeline -a res://tests/unit/race --continue --ignoreHeadlessMode 2>&1 | strip > "$W/full/gate_unit_no_networking.txt"; echo "exit ${PIPESTATUS[0]}" >> "$W/full/gate_unit_no_networking.txt"; retain gate_unit_no_networking; tail -n 1 "$W/full/gate_unit_no_networking.txt"
bash tools/regression.sh "$W/regression" 2>&1 | strip > "$E/gate_regression.txt"; echo "exit ${PIPESTATUS[0]}" | tee -a "$E/gate_regression.txt"
unlock
grep -E "^(PASS|FAIL|WARN|RESULT)" "$E/gate_regression.txt"
