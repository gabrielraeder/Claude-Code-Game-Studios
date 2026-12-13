#!/usr/bin/env bash
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
OUT=$S/s070/ac2
GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
EVW=C:/writechoice/Claude-Code-Game-Studios/production/qa/evidence/core-rebuild-story-070/drive
cp $OUT/diag_edge.gd $EVW/diag_edge.gd.txt
until mkdir $S/godot.lock 2>/dev/null; do sleep 5; done
echo "lock $(date)" > $OUT/diag.status
"$GODOT" --headless --path . -s $OUT/diag_edge.gd -- --track=test_track "--origins=-0.0000089,0.5000001,22.6078949;-0.0000039,0.5000001,-86.3837738;-0.0000013,0.5000001,-84.9337769" --out=$EVW/diag-test_track.txt > $OUT/diag_tt.log 2>&1; echo "tt $?" >> $OUT/diag.status
"$GODOT" --headless --path . -s $OUT/diag_edge.gd -- --track=castle_circuit "--origins=-18.8651142,0.5000091,0.0149206;-0.7331417,0.5777220,-0.0000422;-27.2523899,0.4957141,0.0149815" --out=$EVW/diag-castle_circuit.txt > $OUT/diag_cc.log 2>&1; echo "cc $?" >> $OUT/diag.status
rmdir $S/godot.lock
echo done >> $OUT/diag.status
