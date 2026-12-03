#!/usr/bin/env bash
# Final gates of the owner-approved fixes of 2026-12-03 (stories 013 and 010), under the shared lock. Results in close-fix-codes-2026-12-03.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-013
D=2026-12-03
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
W() { while tasklist 2>/dev/null | grep -qi "Godot_v4\|scons"; do sleep 5; done; }
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
rm -f "$E/close-fix-codes-$D.txt"
W; bash tools/build_native.sh > $E/close-fix-build-$D.txt 2>&1; echo "build $?" >> $E/close-fix-codes-$D.txt
bash tools/build_native.sh --check > $E/close-fix-check-$D.txt 2>&1; echo "check $?" >> $E/close-fix-codes-$D.txt
bash tools/core_greps.sh > $E/close-fix-core_greps-$D.txt 2>&1; echo "core_greps $?" >> $E/close-fix-codes-$D.txt
W; bash tools/native_exit_safety.sh $E/exit_safety > $E/close-fix-exit_safety-$D.txt 2>&1; echo "exit_safety $?" >> $E/close-fix-codes-$D.txt
W; "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > $E/close-fix-unit-$D.txt 2>&1; echo "unit $?" >> $E/close-fix-codes-$D.txt
W; bash tools/regression.sh $E/regression_close_fix > $E/close-fix-regression-$D.txt 2>&1; echo "regression $?" >> $E/close-fix-codes-$D.txt
rmdir "$LOCK"
echo finished >> $E/close-fix-codes-$D.txt
