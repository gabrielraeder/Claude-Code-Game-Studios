#!/usr/bin/env bash
# TD-058 gates after the re-record, one godot.lock hold (released by trap on every exit path).
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
O=$S/td/td058b/out
LOCK=$S/godot.lock
G=C:/Godot/Godot_v4.8-beta3_win64_console.exe
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
strip() { sed 's/\x1b\[[0-9;?]*[A-Za-z]//g; s/\x1b//g' | tr -d '\r'; }
gdunit() { "$G" --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$1" --continue --ignoreHeadlessMode; }
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
trap 'echo "lock released $(date "+%H:%M:%S")" >> "$O/gates_info.txt"; rmdir "$LOCK"' EXIT
{ echo "lock taken $(date '+%Y-%m-%d %H:%M:%S') HEAD $(git rev-parse HEAD)"; git status --short; } > "$O/gates_info.txt"
{ bash -n tools/track_build.sh; echo "bash -n tools/track_build.sh exit $?"
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/integration/pipeline/track_build_load_test.gd 2>&1 | strip
  echo "parse tests/integration/pipeline/track_build_load_test.gd exit ${PIPESTATUS[0]}"; } > "$O/gate_parse.txt" 2>&1
gdunit res://tests/integration/pipeline 2>&1 | strip > "$O/gate_pipeline.txt"; echo "exit ${PIPESTATUS[0]}" >> "$O/gate_pipeline.txt"
gdunit res://tests/unit 2>&1 | strip > "$O/gate_unit.txt"; echo "exit ${PIPESTATUS[0]}" >> "$O/gate_unit.txt"
bash tools/core_greps.sh 2>&1 | strip > "$O/gate_core_greps.txt"; echo "exit ${PIPESTATUS[0]}" >> "$O/gate_core_greps.txt"
bash tools/regression.sh "$O/regression" 2>&1 | strip > "$O/gate_regression.txt"; echo "exit ${PIPESTATUS[0]}" >> "$O/gate_regression.txt"
{ echo "gates done $(date '+%H:%M:%S')"; git status --short; } >> "$O/gates_info.txt"
