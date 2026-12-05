extends SceneTree
## Writes the track import preset (ADR-0005 section 4) into a track's .glb.import [params] before its
## first import (NV-11: params written by a tool before the first import are honoured by --import), and
## names the keys of an existing .glb.import that differ from it (for the mesh track_check, P3).
## Core-rebuild story 036.
##
## Run:   godot --headless --path . -s res://tools/track_import_preset.gd -- --track=<track_id>
##            [--root=<dir>] [--post-import=<script>]
## --root (default TRACKS_ROOT) and --post-import (default POST_IMPORT_PATH) exist for the tool's tests.
## Prints "TRACK_PRESET WRITTEN <path>" or "TRACK_PRESET FAIL <reason>". Exit 0 written, 1 refused,
## 2 bad usage. The .glb is <root>/<id>/<id>.glb (ADR-0005 section 1).
##
## import_script/path lives in the per-file preset, never in project.godot: a project-wide scene default
## would run the track post-import script on every .glb (the dog and vehicle models too). Owner decision
## 2026-12-04. The tool refuses while the post-import script is missing, so a preset never points an
## import at nothing.
##
## The write goes to <path>.tmp, then DirAccess.rename_absolute moves it over the .import. That rename is
## atomic on POSIX. On Windows the engine replaces an existing target as a remove then a move (from the
## engine's Windows rename; UNVERIFIED on 4.8-beta3: only "a rename over an existing file succeeds" is
## observed, by the pipeline test), so a failure between the two can leave no .import. On a rename
## failure the .tmp is therefore kept and named in the error, never deleted.

const _Schema = preload("res://src/pipeline/track_schema.gd")

## The pinned post-import script (ADR-0005 section 4; no class_name, referenced by path).
const POST_IMPORT_PATH: String = "res://src/pipeline/track_post_import.gd"
## Folder of the new core's tracks (ADR-0005 section 1).
const TRACKS_ROOT: String = "res://assets/tracks/core"
## The importer the .glb.import must name.
const IMPORTER: String = "scene"
## The [params] the preset pins, with their values (ADR-0005 section 4, NV-3, NV-4). The last three are
## Godot defaults pinned so a changed engine default cannot rename nodes or rescale a track (owner decision
## 2026-12-05, core-rebuild story 037).
const PRESET: Dictionary = {
	"import_script/path": POST_IMPORT_PATH,
	"nodes/use_name_suffixes": false,
	"nodes/use_node_type_suffixes": false,
	"meshes/force_disable_compression": true,
	"meshes/generate_lods": false,
	"meshes/create_shadow_meshes": false,
	"animation/import": false,
	"gltf/naming_version": 2,
	"nodes/root_scale": 1.0,
	"nodes/apply_root_scale": true,
}
## Exit codes.
const EXIT_WRITTEN: int = 0
const EXIT_REFUSED: int = 1
const EXIT_USAGE: int = 2


func _initialize() -> void:
	var args: Dictionary = {"track": "", "root": TRACKS_ROOT, "post-import": POST_IMPORT_PATH}
	for arg: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = arg.trim_prefix("--").split("=", true, 1)
		if not arg.begins_with("--") or parts.size() != 2 or not args.has(parts[0]):
			_finish(EXIT_USAGE, "TRACK_PRESET FAIL unknown argument %s (usage: -- --track=<track_id>)" % arg)
			return
		args[parts[0]] = parts[1]
	if not is_track_id(args["track"]):
		_finish(EXIT_USAGE, "TRACK_PRESET FAIL track id '%s' must fully match the schema's kk_track_id pattern (usage: -- --track=<track_id>)" % args["track"])
		return
	var glb: String = glb_path(args["track"], args["root"])
	var problem: String = write_preset(glb, args["post-import"])
	if problem.is_empty():
		_finish(EXIT_WRITTEN, "TRACK_PRESET WRITTEN %s" % import_path(glb))
	else:
		_finish(EXIT_REFUSED, "TRACK_PRESET FAIL %s" % problem)


func _finish(code: int, line: String) -> void:
	print(line)
	quit(code)


## True when [param track_id] fully matches the schema's kk_track_id pattern (ADR-0005 section 2), so
## "abc\n" is refused. False when the schema cannot be read.
static func is_track_id(track_id: String) -> bool:
	var schema: Dictionary = _Schema.load_file()
	var pattern: Variant = schema.get("patterns", {}).get("kk_track_id") if schema.get("patterns") is Dictionary else null
	return pattern is String and _Schema.full_match(pattern, track_id)


## The .glb path of [param track_id] under [param root].
static func glb_path(track_id: String, root: String = TRACKS_ROOT) -> String:
	return "%s/%s/%s.glb" % [root, track_id, track_id]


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
## otherwise the reason. Refuses, writing nothing, when [param post_import] (the script the preset names)
## does not exist, when the .glb does not exist, or when an existing .import does not parse (it is left
## unchanged). On a rename failure the .tmp is kept and named (see the header).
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
		return "cannot rename %s over %s (%s); the new preset is kept in %s and %s may be missing" % [
				tmp, target, error_string(rename_err), tmp, target]
	return ""
