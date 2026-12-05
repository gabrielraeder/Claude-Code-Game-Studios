#!/bin/bash
# usage: run_tests.sh <outfile> <res://test path>...
L=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock
out=$1; shift
cd /c/writechoice/Claude-Code-Game-Studios
until mkdir $L 2>/dev/null; do sleep 5; done
args=""; for t in "$@"; do args="$args -a $t"; done
C:/Godot/Godot_v4.8-beta3_win64_console.exe --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd $args --ignoreHeadlessMode --continue > $out 2>&1
echo "exit $?" >> $out
rmdir $L
