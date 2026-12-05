#!/bin/bash
# Story 039 dev run: parse the changed scripts and run tests/unit/pipeline, inside the lock. Usage: dev_run.sh <out>
L=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock
G=C:/Godot/Godot_v4.8-beta3_win64_console.exe
out=$1; cd /c/writechoice/Claude-Code-Game-Studios
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'rmdir $L' EXIT
{ for f in src/pipeline/track_package.gd src/pipeline/track_baker.gd src/pipeline/track_post_import.gd tests/unit/pipeline/track_bake_test.gd; do $G --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://$f 2>&1 | grep -E '^ok:|rror'; done
$G --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/pipeline --ignoreHeadlessMode --continue; echo "exit $?"; } 2>&1 | sed 's/\x1b\[[0-9;]*m//g' > $out
