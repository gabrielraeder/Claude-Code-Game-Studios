#!/usr/bin/env bash
# Story 042 run of record, the whole sequence in one run (review fix 2026-12-11):
#   1. blend source (Godot) -> 2. legacy_to_blend.py saves art_src/tracks/castle_circuit.blend ->
#   3. export_track.py --out exports THAT freshly saved .blend to build/legacy_tracks/castle_circuit_resave.glb
#      (resave_export.txt: resave_blend=<sha256 of the saved .blend>, resave_glb=<sha256 of its export>; AC1) ->
#   4. git restore art_src/tracks/castle_circuit.blend (Blender saves are not byte-deterministic, so the re-save is never
#      kept) and remove Blender's backup art_src/tracks/castle_circuit.blend1 (that exact path only, when it exists) ->
#   5. track_build on the restored .blend -> 6. compare accepted, shipped, waived -> 7. audit -> 8. negative controls:
#      a planted .blend copy, a planted package copy (src/legacy appended) and a copy whose header is not RSRC, all in
#      build/legacy_tracks/, never in the repository tree.
# Writes every output beside this script, run_info.txt and exit_codes.txt included;
# tests/integration/pipeline/castle_bootstrap_test.gd reads them.
# Godot steps run inside the shared Godot lock (LOCK, the story agents' lock directory; unset = no lock).
# Usage: [LOCK=<dir>] bash production/qa/evidence/core-rebuild-story-042/run_of_record/run_of_record.sh
cd "$(dirname "$0")/../../../../.." || exit 2
OUT=production/qa/evidence/core-rebuild-story-042/run_of_record
G=${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}
B=${BLENDER:-"C:/Program Files/Blender Foundation/Blender 5.3/blender.exe"}
SCRATCH=${SCRATCH:-build/legacy_tracks}  # gitignored and .gdignore-d (Godot would import a .blend elsewhere)
BLEND=art_src/tracks/castle_circuit.blend
BLEND_BACKUP=art_src/tracks/castle_circuit.blend1
PKG=assets/tracks/core/castle_circuit/castle_circuit.track.res
lock() { [ -z "$LOCK" ] || until mkdir "$LOCK" 2>/dev/null; do sleep 5; done; }
unlock() { [ -z "$LOCK" ] || rmdir "$LOCK"; }
rc_of() { echo "$1 $2" >> "$OUT/exit_codes.txt"; }
sha() { if [ -f "$1" ]; then sha256sum "$1" | cut -c1-64; else echo missing; fi; }
# inputs: one sha256 over "<LF sha256> <path>" lines of every importer / builder / producer / checker input, sorted by
# path; the same as tools/legacy_blend_compare.gd inputs_sha256() (INPUT_GLOBS), which the suite recomputes (stale evidence).
inputs_sha() {
	{ ls src/pipeline/*.gd src/core/course/*.gd; printf '%s\n' src/pipeline/track_schema.json assets/data/core/track_import_limits.tres \
		assets/data/core/course_build_settings.tres assets/data/core/legacy_track_waivers.tres tools/track_check_mesh.gd \
		tools/blender/common.py tools/blender/export_track.py tools/blender/track_schema.py \
		tools/blender/legacy_to_blend.py tools/legacy_blend_source.gd tools/legacy_test_bake.gd tools/parity/course_equivalence.json \
		tools/track_build.sh; } | LC_ALL=C sort | while read -r p; do printf '%s %s\n' "$(tr -d '\r' < "$p" | sha256sum | cut -c1-64)" "$p"; done \
		| sha256sum | cut -c1-64
}
stamp() { echo "# stamp blend=$(sha $BLEND) glb=$(sha assets/tracks/core/castle_circuit/castle_circuit.glb) inputs=$(inputs_sha)"; }
mkdir -p "$SCRATCH"; : > "$OUT/exit_codes.txt"
{ echo "# run_of_record $(date '+%Y-%m-%d %H:%M:%S') HEAD $(git rev-parse HEAD) (whole sequence, one run)"
  echo "# git status before:"; git status --short src tests tools native art_src assets/tracks; } > "$OUT/run_info.txt"
lock
"$G" --headless --path . -s res://tools/legacy_blend_source.gd > "$OUT/blend_source.txt" 2>&1; rc_of blend_source $?
unlock
"$B" --background --factory-startup --python-exit-code 1 --python tools/blender/legacy_to_blend.py > "$OUT/legacy_to_blend.txt" 2>&1; rc_of legacy_to_blend $?
# 3. the freshly saved .blend, exported before any restore (export_track.py never saves the .blend).
RESAVE_GLB=$SCRATCH/castle_circuit_resave.glb
{ echo "# resave_export: tools/blender/export_track.py --out $RESAVE_GLB on the .blend legacy_to_blend.py just saved"
  echo "resave_blend=$(sha $BLEND)"; } > "$OUT/resave_export.txt"
"$B" --background --factory-startup --python-exit-code 1 "$BLEND" --python tools/blender/export_track.py -- --out "$RESAVE_GLB" \
	>> "$OUT/resave_export.txt" 2>&1; rc=$?; rc_of resave_export $rc
if [ $rc -eq 0 ]; then echo "resave_glb=$(sha "$RESAVE_GLB")" >> "$OUT/resave_export.txt"; else echo "resave_glb=missing" >> "$OUT/resave_export.txt"; fi
# 4. drop the re-save: the committed .blend back, Blender's backup removed (exact path, only when it exists).
git restore -- "$BLEND"; rc_of restore_blend $?
if [ -f "$BLEND_BACKUP" ]; then rm "$BLEND_BACKUP"; rc_of remove_blend1 $?; else rc_of remove_blend1 absent; fi
echo "# after restore: blend $(sha $BLEND), $BLEND_BACKUP $([ -e "$BLEND_BACKUP" ] && echo present || echo absent)" >> "$OUT/run_info.txt"
lock
bash tools/track_build.sh castle_circuit > "$SCRATCH/track_build.body" 2>&1; rc=$?; rc_of track_build $rc
{ stamp; cat "$SCRATCH/track_build.body"; } > "$OUT/track_build.txt"
cp .godot/track_build/castle_circuit.import.log "$OUT/castle_circuit.import.log"
for s in accepted shipped waived; do
	"$G" --headless --path . -s res://tools/legacy_blend_compare.gd -- --settings=$s > "$OUT/compare_$s.txt" 2>&1; rc_of compare_$s $?
done
unlock
"$B" --background --factory-startup "$BLEND" --python-exit-code 1 --python tools/blender/legacy_blend_audit.py -- --track castle_circuit > "$OUT/audit.txt" 2>&1; rc_of audit $?

"$B" --background --factory-startup "$BLEND" --python-expr "import bpy; bpy.data.objects['track']['kk_planted'] = 'res://src/legacy/planted.gd'; bpy.ops.wm.save_as_mainfile(filepath=r'$SCRATCH/castle_circuit_planted.blend', compress=True, copy=True)" > "$OUT/planted_save.txt" 2>&1; rc_of planted_save $?
# Negative controls: the planted package copy ends with a src/legacy path; the RSCC copy is the package with a
# compressed resource's magic, which the audit cannot scan.
cp "$PKG" "$SCRATCH/castle_circuit_planted.track.res" && printf '%s' 'res://src/legacy/planted.gd' >> "$SCRATCH/castle_circuit_planted.track.res"
rc_of planted_package $?
{ printf 'RSCC'; tail -c +5 "$PKG"; } > "$SCRATCH/castle_circuit_rscc.track.res"; rc_of rscc_package $?
"$B" --background --factory-startup "$SCRATCH/castle_circuit_planted.blend" --python-exit-code 1 --python tools/blender/legacy_blend_audit.py -- --track castle_circuit \
	--package="$SCRATCH/castle_circuit_planted.track.res" > "$OUT/audit_planted.txt" 2>&1; rc_of audit_planted $?
"$B" --background --factory-startup "$BLEND" --python-exit-code 1 --python tools/blender/legacy_blend_audit.py -- --track castle_circuit \
	--package="$SCRATCH/castle_circuit_rscc.track.res" > "$OUT/audit_rscc.txt" 2>&1; rc_of audit_rscc $?
{ echo "# git status after:"; git status --short src tests tools native art_src assets/tracks
  echo "# $BLEND_BACKUP $([ -e "$BLEND_BACKUP" ] && echo present || echo absent)"; } >> "$OUT/run_info.txt"
echo "RUN_OF_RECORD DONE"; cat "$OUT/exit_codes.txt"
