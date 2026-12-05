#!/usr/bin/env bash
# Story 038: the real story-037 fixtures through the real preset tool and --import, in a scratch project
# built from the repo's HEAD files (never under assets/). Usage: run_fixture_import.sh <name> <evidence dir>
# Takes the Godot lock for the Godot steps. Records HEAD and a clean-tree check first.
# Phases: (1) first import; (2) a plain second --import, which does not re-run the checks (review E1);
# (3) a forced reimport (delete each track's .md5 and .godot/editor/filesystem_cache10, ADR-0005 section 4),
# which must print exactly one RESULT line per track.
L=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock
O=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s038
G=C:/Godot/Godot_v4.8-beta3_win64_console.exe
R=/c/writechoice/Claude-Code-Game-Studios
N=${1:?name}; E=${2:?evidence dir}
P=$O/proj_$N
IDS="asymmetric_track far_vertex mover_track failing_unknown_surface wrong_folder"
[ -e "$P" ] && { echo "$P exists; use a new name"; exit 2; }
mkdir -p "$E"
{ echo "HEAD $(git -C $R rev-parse HEAD)"
  git -C $R diff --quiet HEAD -- src/pipeline tools/core_greps.sh tools/native_negative_checks.sh tests/unit/pipeline tests/integration/pipeline && echo "clean-tree src/pipeline core_greps native_negative tests/unit/pipeline tests/integration/pipeline: CLEAN" || echo "clean-tree: DIRTY"
  echo "git status --short src/pipeline tools tests (other stories' files may show):"; git -C $R status --short src/pipeline tools tests
  sha256sum $R/src/pipeline/track_checks.gd $R/src/pipeline/track_post_import.gd; } > $E/head.txt
mkdir -p $P/src/pipeline $P/src/core/course $P/src/core/collision $P/src/data $P/assets/data/core $P/tools
printf 'config_version=5\n\n[application]\n\nconfig/name="s038 import scratch"\nconfig/features=PackedStringArray("4.8")\n\n[filesystem]\n\nimport/blender/enabled=false\n' > $P/project.godot
for f in track_checks.gd track_post_import.gd track_schema.gd track_schema.json track_import_limits.gd; do git -C $R show HEAD:src/pipeline/$f > $P/src/pipeline/$f; done
for f in src/core/course/course_build_settings.gd src/core/collision/wall_attr.gd src/core/collision/wall_attr_set.gd src/data/surface_set.gd src/data/surface_type.gd assets/data/core/surface_set.tres assets/data/core/wall_attr_set.tres assets/data/core/track_import_limits.tres tools/track_import_preset.gd; do git -C $R show HEAD:$f > $P/$f; done
for id in asymmetric_track far_vertex mover_track failing_unknown_surface; do mkdir -p $P/tracks/$id; cp $R/tests/integration/pipeline/fixtures/$id.glb $P/tracks/$id/$id.glb; done
mkdir -p $P/tracks/wrong_folder; cp $R/tests/integration/pipeline/fixtures/asymmetric_track.glb $P/tracks/wrong_folder/wrong_folder.glb
sha256sum $P/src/pipeline/track_checks.gd >> $E/head.txt
(cd $P && find . -type f -not -path './.godot/*' | sort) > $E/files_before.txt
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'rmdir $L' EXIT
for id in $IDS; do $G --headless --path $P -s res://tools/track_import_preset.gd -- --track=$id --root=res://tracks 2>&1 | grep TRACK_PRESET; done > $E/preset.txt
$G --headless --path $P --import > $E/import_1_first.txt 2>&1; echo "import rc=$?" >> $E/import_1_first.txt
(cd $P && find . -type f -not -path './.godot/*' | sort) > $E/files_after.txt
ls $P/.godot/imported > $E/imported_after_first.txt
{ for id in $IDS; do scn=$(grep '^path=' $P/tracks/$id/$id.glb.import | sed 's/^path="res:\/\///; s/"$//'); [ -f "$P/$scn" ] && s=exists || s=MISSING; echo "$id .import path=$scn -> $s"; done; } > $E/import_remap_after_first.txt
$G --headless --path $P --import > $E/import_2_plain.txt 2>&1; echo "import rc=$?" >> $E/import_2_plain.txt
for id in $IDS; do h=$(printf '%s' "res://tracks/$id/$id.glb" | md5sum | cut -d' ' -f1); f="$P/.godot/imported/$id.glb-$h.md5"; if [ -f "$f" ]; then rm "$f"; echo "deleted $id.glb-$h.md5"; else echo "NOT FOUND $f"; fi; done > $E/force.txt
if [ -f $P/.godot/editor/filesystem_cache10 ]; then rm $P/.godot/editor/filesystem_cache10; echo "deleted .godot/editor/filesystem_cache10" >> $E/force.txt; else echo "NOT FOUND filesystem_cache10" >> $E/force.txt; fi
$G --headless --path $P --import > $E/import_3_forced.txt 2>&1; echo "import rc=$?" >> $E/import_3_forced.txt
{ echo "TRACK_IMPORT RESULT lines: first $(grep -c '^TRACK_IMPORT RESULT' $E/import_1_first.txt), plain second $(grep -c '^TRACK_IMPORT RESULT' $E/import_2_plain.txt), forced $(grep -c '^TRACK_IMPORT RESULT' $E/import_3_forced.txt) (tracks: 5)"
  grep '^TRACK_IMPORT RESULT\|^TRACK_IMPORT FAIL' $E/import_3_forced.txt; } > $E/summary.txt
