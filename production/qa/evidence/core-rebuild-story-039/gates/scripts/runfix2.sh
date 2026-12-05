#!/usr/bin/env bash
# Story 039: the real story-037 fixtures through the real preset tool and --import (now I1-I16, the bake and
# the package), in a scratch project built from HEAD (git archive of src/, assets/data/, tools/, addons/ and
# project.godot) plus the built native addon binaries (not tracked). Never under assets/.
# Usage: runfix.sh <name> <evidence dir>. Takes the Godot lock for the Godot steps.
# Phases (story 039 gates add 3p, 3d and 3e for NV-10): (1) first import; (2) a plain second --import (does not re-run the checks); (3) a forced reimport
# (delete each .md5 and .godot/editor/filesystem_cache10, ADR-0005 section 4); (4) stale package: a good
# package exists, the asymmetric_track .glb is replaced by the failing fixture's bytes and reimported
# (forced): the package must be gone.
L=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock
O=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s039
G=C:/Godot/Godot_v4.8-beta3_win64_console.exe
R=/c/writechoice/Claude-Code-Game-Studios
N=${1:?name}; E=${2:?evidence dir}
P=$O/proj_$N
IDS="asymmetric_track far_vertex mover_track failing_unknown_surface wrong_folder"
[ -e "$P" ] && { echo "$P exists; use a new name"; exit 2; }
mkdir -p "$E" "$P"
{ echo "HEAD $(git -C $R rev-parse HEAD)"
  echo "git status --short src tests tools native:"; git -C $R status --short src tests tools native
  git -C $R diff --quiet HEAD -- src/pipeline && echo "src/pipeline vs HEAD: CLEAN" || echo "src/pipeline vs HEAD: DIRTY"
  sha256sum $R/src/pipeline/*.gd; } > $E/head.txt
git -C $R archive HEAD src assets/data tools addons project.godot | tar -x -C $P
cp -r $R/addons/dogworks_core/bin $P/addons/dogworks_core/
mkdir -p $P/.godot; printf '%s\n' 'res://addons/dogworks_core/dogworks_core.gdextension' > $P/.godot/extension_list.cfg
for id in asymmetric_track far_vertex mover_track failing_unknown_surface; do mkdir -p $P/tracks/$id; cp $R/tests/integration/pipeline/fixtures/$id.glb $P/tracks/$id/$id.glb; done
mkdir -p $P/tracks/wrong_folder; cp $R/tests/integration/pipeline/fixtures/asymmetric_track.glb $P/tracks/wrong_folder/wrong_folder.glb
force() { for id in $IDS; do h=$(printf '%s' "res://tracks/$id/$id.glb" | md5sum | cut -d' ' -f1); f="$P/.godot/imported/$id.glb-$h.md5"; if [ -f "$f" ]; then rm "$f"; echo "deleted $id.glb-$h.md5"; else echo "NOT FOUND $f"; fi; done
  if [ -f $P/.godot/editor/filesystem_cache10 ]; then rm $P/.godot/editor/filesystem_cache10; echo "deleted .godot/editor/filesystem_cache10"; else echo "NOT FOUND filesystem_cache10"; fi; }
pkgs() { (cd $P && find tracks -name '*.track.res' | sort); }
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'rmdir $L' EXIT
for id in $IDS; do $G --headless --path $P -s res://tools/track_import_preset.gd -- --track=$id --root=res://tracks 2>&1 | grep TRACK_PRESET; done > $E/preset.txt
$G --headless --path $P --import > $E/import_1_first.txt 2>&1; echo "import rc=$?" >> $E/import_1_first.txt
pkgs > $E/packages_after_first.txt
$G --headless --path $P --import > $E/import_2_plain.txt 2>&1; echo "import rc=$?" >> $E/import_2_plain.txt
force > $E/force.txt
$G --headless --path $P --import > $E/import_3_forced.txt 2>&1; echo "import rc=$?" >> $E/import_3_forced.txt
pkgs > $E/packages_after_forced.txt
# (3p) NV-10, no import cycle: a plain --import after the forced one (packages saved, each naming its .glb as an
# ext_resource) must reimport nothing: 0 RESULT lines.
$G --headless --path $P --import > $E/import_3p_plain_after_forced.txt 2>&1; echo "import rc=$?" >> $E/import_3p_plain_after_forced.txt
# (3d) the dependencies each way (kit/deps_read.gd).
cp $O/kit/deps_read.gd $P/; timeout 120 $G --headless --path $P -s res://deps_read.gd -- $IDS > $E/deps.txt 2>&1; echo "deps rc=$?" >> $E/deps.txt
grep -A3 "^\[res://tracks/asymmetric_track/asymmetric_track" $P/.godot/editor/filesystem_cache10 > $E/filesystem_cache_glb.txt 2>&1 || grep -n "asymmetric_track" $P/.godot/editor/filesystem_cache10 > $E/filesystem_cache_glb.txt 2>&1
# (3e) NV-10 selective export: export_filter="resources" listing only the asymmetric_track package.
cat > $P/export_presets.cfg <<'CFG'
[preset.0]

name="PkgOnly"
platform="Windows Desktop"
runnable=false
dedicated_server=false
custom_features=""
export_filter="resources"
export_files=PackedStringArray("res://tracks/asymmetric_track/asymmetric_track.track.res")
include_filter=""
exclude_filter=""
export_path=""

[preset.0.options]
CFG
cp $P/export_presets.cfg $E/export_presets.cfg
$G --headless --path $P --export-pack PkgOnly $O/pck_$N.pck > $E/export_pkgonly.txt 2>&1; echo "export rc=$? pck_exists=$([ -f $O/pck_$N.pck ] && echo yes || echo no)" >> $E/export_pkgonly.txt
mkdir -p $O/reader_$N; printf 'config_version=5
[application]
config/name="s039 reader"
' > $O/reader_$N/project.godot; cp $O/kit/pck_read.gd $O/reader_$N/
timeout 120 $G --headless --path $O/reader_$N -s res://pck_read.gd -- $O/pck_$N.pck asymmetric_track $E/pck_report.txt > $E/pck_read.txt 2>&1; echo "reader rc=$?" >> $E/pck_read.txt
cp $R/tests/integration/pipeline/fixtures/failing_unknown_surface.glb $P/tracks/asymmetric_track/asymmetric_track.glb
force > $E/force_stale.txt
$G --headless --path $P --import > $E/import_4_stale.txt 2>&1; echo "import rc=$?" >> $E/import_4_stale.txt
pkgs > $E/packages_after_stale.txt
{ for f in import_1_first import_2_plain import_3_forced import_3p_plain_after_forced import_4_stale; do echo "$f: $(grep -c '^TRACK_IMPORT RESULT' $E/$f.txt) RESULT lines"; done
  echo "--- forced: RESULT, FAIL and NOT_ASSESSED lines"; grep -E '^TRACK_IMPORT (RESULT|FAIL|NOT_ASSESSED)' $E/import_3_forced.txt
  echo "--- packages after forced:"; cat $E/packages_after_forced.txt
  echo "--- NV-10 dependencies (deps.txt):"; grep '^DEPS' $E/deps.txt
  echo "--- NV-10 selective export:"; tail -1 $E/export_pkgonly.txt; cat $E/pck_report.txt
  echo "--- stale phase (asymmetric_track replaced by a failing file):"; grep -E '^TRACK_IMPORT (RESULT|FAIL)' $E/import_4_stale.txt
  echo "--- packages after stale:"; cat $E/packages_after_stale.txt; } > $E/summary.txt
