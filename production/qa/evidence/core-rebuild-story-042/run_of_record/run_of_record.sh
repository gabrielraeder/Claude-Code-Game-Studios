#!/usr/bin/env bash
# Story 042 run of record: blend source -> .blend -> export + import -> compare (waived, shipped) -> audit (+ planted
# copy). Writes every output beside this script; tests/integration/pipeline/castle_bootstrap_test.gd reads them.
# Godot steps run inside the shared Godot lock (LOCK, the story agents' lock directory; unset = no lock).
# Usage: bash production/qa/evidence/core-rebuild-story-042/run_of_record/run_of_record.sh
cd "$(dirname "$0")/../../../../.." || exit 2
OUT=production/qa/evidence/core-rebuild-story-042/run_of_record
G=${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}
B=${BLENDER:-"C:/Program Files/Blender Foundation/Blender 5.3/blender.exe"}
SCRATCH=${SCRATCH:-build/legacy_tracks}  # gitignored and .gdignore-d (Godot would import a .blend elsewhere)
lock() { [ -z "$LOCK" ] || until mkdir "$LOCK" 2>/dev/null; do sleep 5; done; }
unlock() { [ -z "$LOCK" ] || rmdir "$LOCK"; }
rc_of() { echo "$1 $2" >> "$OUT/exit_codes.txt"; }
stamp() { echo "# stamp blend=$(sha256sum art_src/tracks/castle_circuit.blend | cut -d' ' -f1) glb=$(sha256sum assets/tracks/core/castle_circuit/castle_circuit.glb | cut -d' ' -f1)"; }
mkdir -p "$SCRATCH"; : > "$OUT/exit_codes.txt"
echo "# run_of_record $(date '+%Y-%m-%d %H:%M:%S') HEAD $(git rev-parse HEAD)" > "$OUT/run_info.txt"
git status --short src tests tools native art_src assets/tracks >> "$OUT/run_info.txt"
lock
"$G" --headless --path . -s res://tools/legacy_blend_source.gd > "$OUT/blend_source.txt" 2>&1; rc_of blend_source $?
unlock
"$B" --background --factory-startup --python-exit-code 1 --python tools/blender/legacy_to_blend.py > "$OUT/legacy_to_blend.txt" 2>&1; rc_of legacy_to_blend $?
lock
bash tools/track_build.sh castle_circuit > "$SCRATCH/track_build.body" 2>&1; rc=$?; rc_of track_build $rc
{ stamp; cat "$SCRATCH/track_build.body"; } > "$OUT/track_build.txt"
cp .godot/track_build/castle_circuit.import.log "$OUT/castle_circuit.import.log"
for s in waived shipped; do
	"$G" --headless --path . -s res://tools/legacy_blend_compare.gd -- --settings=$s > "$OUT/compare_$s.txt" 2>&1; rc_of compare_$s $?
done
unlock
"$B" --background --factory-startup art_src/tracks/castle_circuit.blend --python-exit-code 1 --python tools/blender/legacy_blend_audit.py -- --track castle_circuit > "$OUT/audit.txt" 2>&1; rc_of audit $?

"$B" --background --factory-startup art_src/tracks/castle_circuit.blend --python-expr "import bpy; bpy.data.objects['track']['kk_planted'] = 'res://src/legacy/planted.gd'; bpy.ops.wm.save_as_mainfile(filepath=r'$SCRATCH/castle_circuit_planted.blend', compress=True, copy=True)" > "$OUT/planted_save.txt" 2>&1; rc_of planted_save $?
"$B" --background --factory-startup "$SCRATCH/castle_circuit_planted.blend" --python-exit-code 1 --python tools/blender/legacy_blend_audit.py -- --track castle_circuit > "$OUT/audit_planted.txt" 2>&1; rc_of audit_planted $?
echo "RUN_OF_RECORD DONE"; cat "$OUT/exit_codes.txt"
