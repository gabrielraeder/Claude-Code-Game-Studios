extends SceneTree
## Writes the track import preset (ADR-0005 section 4) into a track's .glb.import [params] before its
## first import (NV-11: params written by a tool before the first import are honoured by --import), and
## names the keys of an existing .glb.import that differ from it (for the mesh track_check, P3).
## Core-rebuild story 036.
##
## Run:   godot --headless --path . -s res://tools/track_import_preset.gd -- --track=<track_id>
## Prints "TRACK_PRESET WRITTEN <path>" or "TRACK_PRESET FAIL <reason>". Exit 0 written, 1 refused,
## 2 bad usage. The .glb is assets/tracks/core/<id>/<id>.glb (ADR-0005 section 1).
##
## import_script/path lives in the per-file preset, never in project.godot: a project-wide scene default
## would run the track post-import script on every .glb (the dog and vehicle models too). The tool
## refuses while the post-import script is missing, so a preset never points an import at nothing.
## The write is atomic: a temporary file, then a rename over the target.

## The pinned post-import script (ADR-0005 section 4; no class_name, referenced by path).
const POST_IMPORT_PATH: String = "res://src/pipeline/track_post_import.gd"
## Folder of the new core's tracks (ADR-0005 section 1).
const TRACKS_ROOT: String = "res://assets/tracks/core"
## The importer the .glb.import must name.
const IMPORTER: String = "scene"
## The [params] the preset pins, with their values (ADR-0005 section 4, NV-3, NV-4).
const PRESET: Dictionary = {
	"import_script/path": POST_IMPORT_PATH,
	"nodes/use_name_suffixes": false,
	"nodes/use_node_type_suffixes": false,
	"meshes/force_disable_compression": true,
	"meshes/generate_lods": false,
	"meshes/create_shadow_meshes": false,
	"animation/import": false,
}


func _initialize() -> void:
	var track_id: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--track="):
			track_id = arg.trim_prefix("--track=")
		else:
			print("TRACK_PRESET FAIL unknown argument %s (usage: -- --track=<track_id>)" % arg)
			quit(2)
			return
	if not is_track_id(track_id):
		print("TRACK_PRESET FAIL track id '%s' must match ^[a-z0-9_]+$ (usage: -- --track=<track_id>)" % track_id)
		quit(2)
		return
	var problem: String = write_preset(glb_path(track_id))
	if problem.is_empty():
		print("TRACK_PRESET WRITTEN %s" % import_path(glb_path(track_id)))
		quit(0)
	else:
		print("TRACK_PRESET FAIL %s" % problem)
		quit(1)


## True when [param track_id] is a valid track id (ADR-0005 section 2, kk_track_id).
static func is_track_id(track_id: String) -> bool:
	var re: RegEx = RegEx.create_from_string("^[a-z0-9_]+$")
	return re.search(track_id) != null


## The .glb path of [param track_id].
static func glb_path(track_id: String) -> String:
	return "%s/%s/%s.glb" % [TRACKS_ROOT, track_id, track_id]


## The .import sidecar of [param glb].
static func import_path(glb: String) -> String:
	return glb + ".import"


## Sets the importer and every PRESET key of [param cfg]; other [remap] and [params] keys are kept.
static func apply(cfg: ConfigFile) -> void:
	if cfg.get_value("remap", "importer", "") != IMPORTER:
		cfg.set_value("remap", "importer", IMPORTER)
		cfg.set_value("remap", "importer_version", 1)
		cfg.set_value("remap", "type", "PackedScene")
	for key: String in PRESET:
		cfg.set_value("params", key, PRESET[key])


## One line per way [param cfg] differs from the preset (importer, then PRESET keys in order); empty when
## it matches. A missing key is a difference.
static func mismatches(cfg: ConfigFile) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var importer: Variant = cfg.get_value("remap", "importer", null)
	if importer != IMPORTER:
		out.append("remap/importer is %s, expected %s" % [str(importer), IMPORTER])
	for key: String in PRESET:
		if not cfg.has_section_key("params", key):
			out.append("params/%s is missing, expected %s" % [key, str(PRESET[key])])
			continue
		var v: Variant = cfg.get_value("params", key)
		if typeof(v) != typeof(PRESET[key]) or v != PRESET[key]:
			out.append("params/%s is %s, expected %s" % [key, str(v), str(PRESET[key])])
	return out


## Writes the preset into [param glb]'s .import (created when absent, merged when present); "" on success,
## otherwise the reason. Refuses when [param post_import] (the script the preset names; a parameter only
## for tests) does not exist, when the .glb does not exist, or when an existing .import does not parse.
static func write_preset(glb: String, post_import: String = POST_IMPORT_PATH) -> String:
	if not FileAccess.file_exists(post_import):
		return "%s does not exist; a preset naming it would make the import fail (the post-import story adds it)" % post_import
	if not FileAccess.file_exists(glb):
		return "%s does not exist (export it with tools/blender/export_track.py first)" % glb
	var target: String = import_path(glb)
	var cfg: ConfigFile = ConfigFile.new()
	if FileAccess.file_exists(target):
		var err: Error = cfg.load(target)
		if err != OK:
			return "%s does not parse (%s); fix or delete it" % [target, error_string(err)]
	apply(cfg)
	var tmp: String = target + ".tmp"
	var save_err: Error = cfg.save(tmp)
	if save_err != OK:
		return "cannot write %s (%s)" % [tmp, error_string(save_err)]
	var rename_err: Error = DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(target))
	if rename_err != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
		return "cannot rename %s over %s (%s)" % [tmp, target, error_string(rename_err)]
	return ""
