@tool
extends EditorScenePostImport
## The post-import script of every track .glb (ADR-0005 section 4), named by path in the per-file import
## preset that tools/track_import_preset.gd writes (import_script/path). No class_name: it is referenced by
## path, and its editor-only base class is not registered in exported builds. Every script it uses is
## loaded by preload path, never by class_name (NV-7). Core-rebuild story 038 (checks I1-I8); story 039
## adds I9-I16, the bake and the package.
##
## Thin on purpose: it loads the inputs (schema, limits, registries), runs the pure checks in
## track_checks.gd and prints every line as "TRACK_IMPORT <verdict> <check> <name>: <reason>", then
## "TRACK_IMPORT RESULT PASS|FAIL <n> fail, <n> not assessed, <n> warn". Success is decided only from the
## RESULT line (NV-5: a refusal exits --import with 0).
##
## On a refusal (any FAIL or NOT_ASSESSED) it returns null, so the importer writes nothing for this file
## (the engine reports "Error running post-import script" and keeps an earlier import, NV-5); this script
## itself writes no file at all, on a pass or a refusal (no package before story 039).
## [codeblock]
## godot --headless --path . --import    # prints the TRACK_IMPORT lines of every reimported track
## [/codeblock]

const _Checks = preload("res://src/pipeline/track_checks.gd")
const _Schema = preload("res://src/pipeline/track_schema.gd")
const _Limits = preload("res://src/pipeline/track_import_limits.gd")

## The shipped inputs (ADR-0005 section 5; ADR-0002 registries).
const LIMITS_PATH: String = "res://assets/data/core/track_import_limits.tres"
const SURFACES_PATH: String = "res://assets/data/core/surface_set.tres"
const WALLS_PATH: String = "res://assets/data/core/wall_attr_set.tres"


## Runs I1-I8 on [param scene] and prints the lines. Returns the scene on a pass, null on a refusal.
func _post_import(scene: Node) -> Object:
	var report: Dictionary = _Checks.run(scene, load_context(get_source_file()))
	for line: String in report["lines"]:
		print(line)
	return null if report["refused"] else scene


## The check inputs for [param source_file] from the shipped files; a file that does not load leaves its
## entry null (or {} for the schema), and the checks that need it are NOT_ASSESSED. Editor and tool time.
static func load_context(source_file: String) -> Dictionary:
	return {
		_Checks.CTX_SCHEMA: _Schema.load_file(),
		_Checks.CTX_LIMITS: load(LIMITS_PATH) as _Limits if ResourceLoader.exists(LIMITS_PATH) else null,
		_Checks.CTX_SURFACES: registry_names(SURFACES_PATH, &"types", &"kind"),
		_Checks.CTX_WALLS: registry_names(WALLS_PATH, &"attrs", &"name"),
		_Checks.CTX_SOURCE: source_file,
	}


## The [param field] of every entry of the [param list] property of the resource at [param path]; null
## when it does not load or has no such list. Reads properties only (no registry method is called).
static func registry_names(path: String, list: StringName, field: StringName) -> Variant:
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	if res == null or not (res.get(list) is Array):
		return null
	var out: PackedStringArray = PackedStringArray()
	for entry: Variant in res.get(list):
		if entry is Object and (entry as Object).get(field) != null:
			out.append(String((entry as Object).get(field)))
	return out
