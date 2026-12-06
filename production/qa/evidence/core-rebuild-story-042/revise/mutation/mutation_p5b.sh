#!/usr/bin/env bash
# Story 042 revise, mutant P5b: P5 (gates reversed) dies in the CourseBuilder (no course, "FAIL parse"), so it never
# reaches compare.gates' basis check. P5b turns every gate by 2 degrees about the up axis (Blender z): the builder
# accepts it, and compare.gates must FAIL on the basis angle (limit 0.10 deg). Same flow as mutation.sh producer().
cd "$(dirname "$0")/../../../../../.." || exit 2
M=production/qa/evidence/core-rebuild-story-042/revise/mutation
G=${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}
B=${BLENDER:-"C:/Program Files/Blender Foundation/Blender 5.3/blender.exe"}
MU=build/legacy_tracks/mutants
L2B=tools/blender/legacy_to_blend.py
BK=build/legacy_tracks/mutation_backup/p5b_legacy_to_blend.py
lock() { [ -z "$LOCK" ] || until mkdir "$LOCK" 2>/dev/null; do sleep 5; done; }
unlock() { [ -z "$LOCK" ] || rmdir "$LOCK"; }
mkdir -p "$MU" "$(dirname "$BK")"; cp $L2B $BK
lock
sed -i 's/        b.empty("gate_%03d" % int(g\["index"\]), kk, matrix_of(g\["pose"\]))/        b.empty("gate_%03d" % int(g["index"]), kk, matrix_of(g["pose"]) @ Matrix.Rotation(0.03490658503988659, 4, "Z"))/' $L2B
cmp -s $L2B $BK && echo "P5b NOT APPLIED" >> "$M/results.txt"
"$B" --background --factory-startup --python-exit-code 1 --python $L2B -- --save-blend "$MU/castle_circuit.blend" > "$M/p5b_l2b.txt" 2>&1
cp $BK $L2B; cmp -s $L2B $BK || echo "RESTORE FAILED $L2B" >> "$M/results.txt"
"$B" --background --factory-startup --python-exit-code 1 "$MU/castle_circuit.blend" --python tools/blender/export_track.py -- --out "$MU/castle_circuit.glb" > "$M/p5b_export.txt" 2>&1
"$G" --headless --path . -s res://tools/legacy_blend_compare.gd -- --settings=waived --glb=res://$MU/castle_circuit.glb > "$M/p5b.txt" 2>&1; rc=$?
unlock
f=$(grep -oE "^FAIL [a-z_.]+" "$M/p5b.txt" | awk '{print $2}' | sort -u | paste -sd' ' -)
echo "p5b gates turned 2 deg about up (legacy_to_blend.py) | named killer compare.gates | compare exit $rc | FAIL lines: ${f:-NONE (survived)}" >> "$M/results.txt"
echo "p5 note: reversed gates are killed earlier, by the CourseBuilder refusing the course (p5.txt: FAIL parse ... built no CourseData), compare exit 1" >> "$M/results.txt"
tail -2 "$M/results.txt"
