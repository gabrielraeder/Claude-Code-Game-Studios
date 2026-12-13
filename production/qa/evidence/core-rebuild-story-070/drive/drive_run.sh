#!/usr/bin/env bash
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
OUT=$S/s070/ac2
GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
EV=production/qa/evidence/core-rebuild-story-070/drive
EVW=C:/writechoice/Claude-Code-Game-Studios/$EV
until mkdir $S/godot.lock 2>/dev/null; do sleep 5; done
echo "lock $(date)" > $OUT/drive.status
{ git rev-parse HEAD; git status --short native tools tests; } > $EV/head.txt
bash tools/build_native.sh --check > $EV/build_native_check.txt 2>&1; echo "check exit $?" >> $EV/build_native_check.txt
"$GODOT" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/integration/collision/ground_probe_drive_record.gd res://tools/probe_edge_sweep.gd > $OUT/drive_parse.txt 2>&1; echo "parse $?" >> $OUT/drive.status
for r in run1 run2; do
	timeout 3000 "$GODOT" --headless --path . -s res://tests/integration/collision/ground_probe_drive_record.gd -- --out=$EVW/drive-$r.txt > $OUT/drive_$r.log 2>&1; echo "$r exit $?" >> $OUT/drive.status
done
timeout 3000 "$GODOT" --headless --path . -s res://tests/integration/collision/ground_probe_drive_record.gd -- --out=$EVW/drive-norecord.txt --record=0 > $OUT/drive_norecord.log 2>&1; echo "norecord exit $?" >> $OUT/drive.status
rmdir $S/godot.lock
echo "released $(date)" >> $OUT/drive.status
{ cmp $EV/drive-run1.txt $EV/drive-run2.txt && echo "IDENTICAL drive-run1.txt drive-run2.txt"; sha256sum $EV/drive-run1.txt $EV/drive-run2.txt; } > $EV/cmp.txt 2>&1
{ grep '^SIMHASH' $EV/drive-run1.txt > $OUT/sh1.txt; grep '^SIMHASH' $EV/drive-norecord.txt > $OUT/sh0.txt; diff $OUT/sh1.txt $OUT/sh0.txt && echo "IDENTICAL SIMHASH lines: recorded run1 vs --record=0 ($(wc -l < $OUT/sh1.txt) runs)"; } > $EV/simhash_cmp.txt 2>&1
echo done >> $OUT/drive.status
