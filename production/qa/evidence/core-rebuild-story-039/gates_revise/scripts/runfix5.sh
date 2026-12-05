#!/usr/bin/env bash
# Story 039 gates: the real story-037 fixtures plus one passing track through the real preset tool and --import
# (I1-I16, the bake and the package), in a scratch project built from HEAD (git archive of src/, assets/data/,
# tools/, addons/, project.godot and the two unit fixture scripts the passing track is made from) plus the built
# native addon binaries (not tracked). Never under assets/. Takes the Godot lock for the Godot steps; every
# helper Godot run has a timeout and ends in quit().
# runfix5 (story 039 revise): runfix4 on the regenerated story 037 fixtures (all but the failing twins pass), plus
#  (3a) pkg_check tag a: binary package uid of the .glb vs the .glb.import uid, a .tres copy and its ext_resource line;
#  (3b) a second forced reimport: every package compared byte for byte with phase 3 (cmp), pkg_check tag b,
#       and the two .tres copies diffed.
# runfix4: runfix3 plus the class cache copy, Windows-form report path and shorter helper timeouts (a -s helper can hang at engine exit after its work; each writes its result to a file first).
# Usage: runfix4.sh <name> <evidence dir>.
# Tracks: the story 037 fixtures (asymmetric_track, far_vertex, mover_track, failing_unknown_surface, and a copy
# of asymmetric_track under wrong_folder/) and test_track, the unit suites' good scene written as a .glb by
# GLTFDocument (kit/make_pass_glb.gd): the 037 fixtures fail I15, so a package needs another track.
# Phases:
#  (1) first import; expectation per track (kit/expect.py);
#  (2) a plain second --import: refused tracks have no .scn and reimport, test_track does not;
#  (3) a forced reimport (delete each .md5 and .godot/editor/filesystem_cache10, ADR-0005 section 4), with an
#      existing test_track package naming its .glb as an ext_resource; expectation per track;
#  (3p) NV-10, no import cycle: a plain --import after the forced one must not reimport test_track;
#  (3d) the dependencies each way (kit/deps_read.gd);
#  (3e) NV-10 selective export: export_filter="resources" listing only test_track's package, read back in an
#       empty project (kit/pck_read.gd);
#  (4) stale package: test_track's .glb is replaced by the failing fixture's bytes and reimported (forced): its
#      package must be gone.
L=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock
O=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s039r
G=C:/Godot/Godot_v4.8-beta3_win64_console.exe
R=/c/writechoice/Claude-Code-Game-Studios
N=${1:?name}; E=${2:?evidence dir}; mkdir -p "$E"; EW=$(cygpath -m "$E")  # Windows form for Godot arguments
P=$O/proj_$N
IDS="asymmetric_track far_vertex mover_track failing_unknown_surface wrong_folder test_track"
[ -e "$P" ] && { echo "$P exists; use a new name"; exit 2; }
mkdir -p "$E" "$P"
{ echo "HEAD $(git -C $R rev-parse HEAD)"
  echo "git status --short src tests tools native:"; git -C $R status --short src tests tools native
  git -C $R diff --quiet HEAD -- src/pipeline && echo "src/pipeline vs HEAD: CLEAN" || echo "src/pipeline vs HEAD: DIRTY"
  sha256sum $R/src/pipeline/*.gd; } > $E/head.txt
git -C $R archive HEAD src assets/data tools addons project.godot tests/unit/pipeline/track_scene_fixtures.gd tests/unit/course/course_builder_fixtures.gd | tar -x -C $P
cp -r $R/addons/dogworks_core/bin $P/addons/dogworks_core/
mkdir -p $P/.godot; cp $R/.godot/global_script_class_cache.cfg $P/.godot/  # class_name registry: the fixture scripts name TrackCollisionData and CourseAuthoring before any scan
printf '%s\n' 'res://addons/dogworks_core/dogworks_core.gdextension' > $P/.godot/extension_list.cfg
for id in asymmetric_track far_vertex mover_track failing_unknown_surface; do mkdir -p $P/tracks/$id; cp $R/tests/integration/pipeline/fixtures/$id.glb $P/tracks/$id/$id.glb; done
mkdir -p $P/tracks/wrong_folder; cp $R/tests/integration/pipeline/fixtures/asymmetric_track.glb $P/tracks/wrong_folder/wrong_folder.glb
cp $O/kit/make_pass_glb.gd $O/kit/deps_read.gd $O/kit/pkg_check.gd $P/
force() { for id in $IDS; do h=$(printf '%s' "res://tracks/$id/$id.glb" | md5sum | cut -d' ' -f1); f="$P/.godot/imported/$id.glb-$h.md5"; if [ -f "$f" ]; then rm "$f"; echo "deleted $id.glb-$h.md5"; else echo "NOT FOUND $f"; fi; done
  if [ -f $P/.godot/editor/filesystem_cache10 ]; then rm $P/.godot/editor/filesystem_cache10; echo "deleted .godot/editor/filesystem_cache10"; else echo "NOT FOUND filesystem_cache10"; fi; }
pkgs() { (cd $P && find tracks -name '*.track.res' | sort); }
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'rmdir $L' EXIT
timeout 120 $G --headless --path $P -s res://make_pass_glb.gd -- res://tracks/test_track/test_track.glb > $E/make_pass_glb.txt 2>&1; echo "make rc=$? (124 = killed by the timeout after its work; success is the file below)" >> $E/make_pass_glb.txt; ls -la $P/tracks/test_track/ >> $E/make_pass_glb.txt 2>&1
for id in $IDS; do $G --headless --path $P -s res://tools/track_import_preset.gd -- --track=$id --root=res://tracks 2>&1 | grep TRACK_PRESET; done > $E/preset.txt
timeout 900 $G --headless --path $P --import > $E/import_1_first.txt 2>&1; echo "import rc=$?" >> $E/import_1_first.txt
pkgs > $E/packages_after_first.txt
timeout 900 $G --headless --path $P --import > $E/import_2_plain.txt 2>&1; echo "import rc=$?" >> $E/import_2_plain.txt
force > $E/force.txt
timeout 900 $G --headless --path $P --import > $E/import_3_forced.txt 2>&1; echo "import rc=$?" >> $E/import_3_forced.txt
pkgs > $E/packages_after_forced.txt
cp $P/tracks/test_track/test_track.glb.import $E/test_track.glb.import.after_forced.cfg 2>/dev/null
timeout 900 $G --headless --path $P --import > $E/import_3p_plain_after_forced.txt 2>&1; echo "import rc=$?" >> $E/import_3p_plain_after_forced.txt
timeout 120 $G --headless --path $P -s res://deps_read.gd -- $IDS > $E/deps.txt 2>&1; echo "deps rc=$?" >> $E/deps.txt
mkdir -p $E/pkg_a $E/pkg_b; (cd $P && for f in $(find tracks -name '*.track.res'); do cp $f $E/pkg_a/; done)
timeout 120 $G --headless --path $P -s res://pkg_check.gd -- $EW/pkg_check_a.txt a $IDS > $E/pkg_check_a.log 2>&1; echo "pkg_check rc=$?" >> $E/pkg_check_a.log
force > $E/force_b.txt
timeout 900 $G --headless --path $P --import > $E/import_3b_forced_again.txt 2>&1; echo "import rc=$?" >> $E/import_3b_forced_again.txt
(cd $P && for f in $(find tracks -name '*.track.res'); do cp $f $E/pkg_b/; done)
timeout 120 $G --headless --path $P -s res://pkg_check.gd -- $EW/pkg_check_b.txt b $IDS > $E/pkg_check_b.log 2>&1; echo "pkg_check rc=$?" >> $E/pkg_check_b.log
cp $P/tres_out/*.tres $E/ 2>/dev/null
{ for f in $(ls $E/pkg_a); do cmp $E/pkg_a/$f $E/pkg_b/$f && echo "BINARY IDENTICAL $f" || echo "BINARY DIFFERS $f"; done
  for id in $IDS; do [ -f $E/${id}_a.tres ] || continue; if diff $E/${id}_a.tres $E/${id}_b.tres > $E/tres_diff_$id.txt; then echo "TRES IDENTICAL $id"; else echo "TRES DIFFERS $id ($(grep -c '^[<>]' $E/tres_diff_$id.txt) lines, tres_diff_$id.txt)"; fi; done; } > $E/determinism.txt 2>&1
cat > $P/export_presets.cfg <<'CFG'
[preset.0]

name="PkgOnly"
platform="Windows Desktop"
runnable=false
dedicated_server=false
custom_features=""
export_filter="resources"
export_files=PackedStringArray("res://tracks/test_track/test_track.track.res")
include_filter=""
exclude_filter=""
export_path=""

[preset.0.options]
CFG
cp $P/export_presets.cfg $E/export_presets.cfg
timeout 600 $G --headless --path $P --export-pack PkgOnly $O/pck_$N.pck > $E/export_pkgonly.txt 2>&1; echo "export rc=$? pck_exists=$([ -f $O/pck_$N.pck ] && echo yes || echo no)" >> $E/export_pkgonly.txt
mkdir -p $O/reader_$N; printf 'config_version=5\n[application]\nconfig/name="s039 reader"\n' > $O/reader_$N/project.godot; cp $O/kit/pck_read.gd $O/reader_$N/
timeout 60 $G --headless --path $O/reader_$N -s res://pck_read.gd -- $O/pck_$N.pck test_track $EW/pck_report.txt > $E/pck_read.txt 2>&1; echo "reader rc=$?" >> $E/pck_read.txt
cp $R/tests/integration/pipeline/fixtures/failing_unknown_surface.glb $P/tracks/test_track/test_track.glb
force > $E/force_stale.txt
timeout 900 $G --headless --path $P --import > $E/import_4_stale.txt 2>&1; echo "import rc=$?" >> $E/import_4_stale.txt
pkgs > $E/packages_after_stale.txt
{ for f in import_1_first import_2_plain import_3_forced import_3p_plain_after_forced import_3b_forced_again import_4_stale; do echo "$f: $(grep -c '^TRACK_IMPORT RESULT' $E/$f.txt) RESULT lines; reimported: $(sed 's/\x1b\[[0-9;]*m//g' $E/$f.txt | grep -oE 'reimport \| \w+\.glb' | sed 's/reimport | //' | tr '\n' ' ')"; done
  echo "--- make_pass_glb:"; grep -E "^MAKE_PASS_GLB|make rc|test_track.glb" $E/make_pass_glb.txt
  echo "--- expectation, first import:"; python $O/kit/expect.py $E/import_1_first.txt $IDS
  echo "--- expectation, forced reimport:"; python $O/kit/expect.py $E/import_3_forced.txt $IDS
  echo "--- forced: RESULT, FAIL and NOT_ASSESSED lines"; grep -E '^TRACK_IMPORT (RESULT|FAIL|NOT_ASSESSED)' $E/import_3_forced.txt | cut -c1-240
  echo "--- packages after first:"; cat $E/packages_after_first.txt
  echo "--- packages after forced:"; cat $E/packages_after_forced.txt
  echo "--- NV-10 dependencies (deps.txt):"; grep -E '^DEPS|deps rc' $E/deps.txt
  echo "--- determinism (two forced reimports):"; cat $E/determinism.txt
  echo "--- package ext_resource and uid:"; cat $E/pkg_check_a.txt $E/pkg_check_b.txt
  echo "--- expectation, second forced reimport:"; python $O/kit/expect.py $E/import_3b_forced_again.txt $IDS
  echo "--- NV-10 selective export:"; tail -1 $E/export_pkgonly.txt; cat $E/pck_report.txt; tail -1 $E/pck_read.txt
  echo "--- stale phase (test_track replaced by a failing file):"; grep -E '^TRACK_IMPORT (RESULT|FAIL)' $E/import_4_stale.txt | cut -c1-240
  echo "--- packages after stale:"; cat $E/packages_after_stale.txt; } > $E/summary.txt
