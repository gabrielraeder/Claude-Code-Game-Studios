#!/usr/bin/env bash
# Final gates of the story 013 finish pass, under the shared lock. Results in final2_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-013
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
W() { while tasklist 2>/dev/null | grep -qi "Godot_v4\|scons"; do sleep 5; done; }
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
rm -f "$E/final2_codes.txt"
W; bash tools/build_native.sh --check > $E/final2_check.txt 2>&1; echo "check $?" >> $E/final2_codes.txt
bash tools/core_greps.sh > $E/final2_core_greps.txt 2>&1; echo "core_greps $?" >> $E/final2_codes.txt
W; bash tools/native_exit_safety.sh $E/exit_safety > $E/final2_exit_safety.txt 2>&1; echo "exit_safety $?" >> $E/final2_codes.txt
W; "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > $E/final2_unit.txt 2>&1; echo "unit $?" >> $E/final2_codes.txt
W; bash tools/regression.sh $E/regression_final2 > $E/final2_regression.txt 2>&1; echo "regression $?" >> $E/final2_codes.txt
rmdir "$LOCK"
echo finished >> $E/final2_codes.txt
