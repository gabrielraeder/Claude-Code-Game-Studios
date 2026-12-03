#!/usr/bin/env bash
# Story 014 gates under the shared lock: the >= mutation sanity check (scratch build, restored and rebuilt), then the final gates.
# Results in codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-014
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
SRC=native/src/kart/kart_body.cpp
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/codes.txt"
# Mutation: `angle >= threshold` -> `angle > threshold` in a scratch build; the threshold tests must fail.
sed -i 's/angle >= threshold \&\& wall_cooldown/angle > threshold \&\& wall_cooldown/' "$SRC"
grep -c "angle > threshold && wall_cooldown" "$SRC" > "$E/mutation_applied.txt"
bash tools/build_native.sh > "$E/mutation_build.txt" 2>&1; echo "mutation_build $?" >> "$E/codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/kart/kart_body_wall_response_test.gd --ignoreHeadlessMode > "$E/mutation_unit.txt" 2>&1; echo "mutation_unit $?" >> "$E/codes.txt"
git checkout -- "$SRC"
git diff --quiet -- "$SRC"; echo "restored_clean $?" >> "$E/codes.txt"
bash tools/build_native.sh > "$E/final_build.txt" 2>&1; echo "build $?" >> "$E/codes.txt"
bash tools/build_native.sh --check > "$E/final_check.txt" 2>&1; echo "check $?" >> "$E/codes.txt"
bash tools/core_greps.sh > "$E/final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/codes.txt"
bash tools/native_exit_safety.sh "$E/exit_safety" > "$E/final_exit_safety.txt" 2>&1; echo "exit_safety $?" >> "$E/codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/final_unit.txt" 2>&1; echo "unit $?" >> "$E/codes.txt"
PORT=24690 bash tools/regression.sh "$E/regression_final" > "$E/final_regression.txt" 2>&1; echo "regression $?" >> "$E/codes.txt"
rmdir "$LOCK"
echo finished >> "$E/codes.txt"
