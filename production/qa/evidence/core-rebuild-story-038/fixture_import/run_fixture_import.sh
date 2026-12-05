#!/usr/bin/env bash
# Story 038: real fixtures through the real preset tool and --import in a scratch project.
L=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock
O=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s038
P=$O/proj_${1:-a}
G=C:/Godot/Godot_v4.8-beta3_win64_console.exe
R=/c/writechoice/Claude-Code-Game-Studios
[ -e "$P" ] && { echo "$P exists; use a new name"; exit 2; }
mkdir -p $P/src/pipeline $P/src/core/course $P/src/core/collision $P/src/data $P/assets/data/core $P/tools
printf 'config_version=5\n\n[application]\n\nconfig/name="s038 import scratch"\nconfig/features=PackedStringArray("4.8")\n\n[filesystem]\n\nimport/blender/enabled=false\n' > $P/project.godot
for f in track_checks.gd track_post_import.gd track_schema.gd track_schema.json track_import_limits.gd; do cp $R/src/pipeline/$f $P/src/pipeline/; done
cp $R/src/core/course/course_build_settings.gd $P/src/core/course/
cp $R/src/core/collision/wall_attr.gd $R/src/core/collision/wall_attr_set.gd $P/src/core/collision/
cp $R/src/data/surface_set.gd $R/src/data/surface_type.gd $P/src/data/
cp $R/assets/data/core/surface_set.tres $R/assets/data/core/wall_attr_set.tres $R/assets/data/core/track_import_limits.tres $P/assets/data/core/
cp $R/tools/track_import_preset.gd $P/tools/
for id in asymmetric_track far_vertex mover_track failing_unknown_surface; do mkdir -p $P/tracks/$id; cp $R/tests/integration/pipeline/fixtures/$id.glb $P/tracks/$id/$id.glb; done
mkdir -p $P/tracks/wrong_folder; cp $R/tests/integration/pipeline/fixtures/asymmetric_track.glb $P/tracks/wrong_folder/wrong_folder.glb
(cd $P && find . -type f -not -path './.godot/*' | sort) > $O/files_before_${1:-a}.txt
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'rmdir $L' EXIT
for id in asymmetric_track far_vertex mover_track failing_unknown_surface wrong_folder; do
  $G --headless --path $P -s res://tools/track_import_preset.gd -- --track=$id --root=res://tracks 2>&1 | grep TRACK_PRESET
done > $O/preset_${1:-a}.txt
$G --headless --path $P --import > $O/import_${1:-a}.txt 2>&1; echo "import rc=$?" >> $O/import_${1:-a}.txt
(cd $P && find . -type f -not -path './.godot/*' | sort) > $O/files_after_${1:-a}.txt
ls $P/.godot/imported > $O/imported_${1:-a}.txt 2>&1
