@tool
extends EditorScenePostImport
## The post-import script of every track .glb (ADR-0005 section 4), named by path in the per-file import
## preset that tools/track_import_preset.gd writes (import_script/path). No class_name: it is referenced by
## path, and its editor-only base class is not registered in exported builds. Every script it uses is
## loaded by preload path, never by class_name (NV-7). Core-rebuild story 038 (checks I1-I8); story 039
## (I9-I16, the bake, the package, the strip).
##
## Thin on purpose (import_track): it deletes any existing <id>.track.res first (a build product; ADR-0005
## section 4, so a refusal after a good import leaves no stale package), loads the inputs, has the pure
## TrackBaker run every check and bake, and prints every line as "TRACK_IMPORT <verdict> <check> <name>:
## <reason>" (I15: "TRACK_IMPORT <verdict> I15.<id> <message>"), then exactly one
## "TRACK_IMPORT RESULT PASS|FAIL <n> fail, <n> not assessed, <n> warn". Success is decided only from the
## RESULT line (NV-5: a refusal exits --import with 0). On a pass it saves the package and strips the scene;
## a failed save turns the RESULT into FAIL (check "Package").
##
## On a refusal it returns null, so the importer writes no scene for this file (the engine reports "Error
## running post-import script"). Known (story 038 review F1): on a refused FIRST import the importer still
## writes <file>.glb.import naming a .scn that does not exist; tools/track_build.sh (story 040) decides from
## the RESULT line and forces the reimport.
## [codeblock]
## godot --headless --path . --import    # prints the TRACK_IMPORT lines of every reimported track
## [/codeblock]

const _Checks = preload("res://src/pipeline/track_checks.gd")
const _Schema = preload("res://src/pipeline/track_schema.gd")
const _Limits = preload("res://src/pipeline/track_import_limits.gd")
const _Bake = preload("res://src/pipeline/track_checks_bake.gd")
const _Baker = preload("res://src/pipeline/track_baker.gd")
const _Package = preload("res://src/pipeline/track_package.gd")
const _BootCheck = preload("res://src/core/collision/collision_boot_check.gd")
const _BuildSettings = preload("res://src/core/course/course_build_settings.gd")
const _VehicleStats = preload("res://src/data/vehicle_stats.gd")
const _Waivers = preload("res://src/pipeline/legacy_track_waivers.gd")

## The shipped inputs (ADR-0005 section 5; ADR-0002 registries).
const LIMITS_PATH: String = "res://assets/data/core/track_import_limits.tres"
const SURFACES_PATH: String = "res://assets/data/core/surface_set.tres"
const WALLS_PATH: String = "res://assets/data/core/wall_attr_set.tres"
const SCHEMA_PATH: String = "res://src/pipeline/track_schema.json"
## The vehicles CourseBuilder's context and I16 read (every .tres in this folder, sorted by name).
const VEHICLES_DIR: String = "res://assets/data/core/vehicles"
## The check name of a package that did not save (after the checks passed).
const SAVE_CHECK: String = "Package"


## Runs every check on [param scene], prints the lines, and on a pass saves the package and returns the
## stripped scene; null on a refusal.
func _post_import(scene: Node) -> Object:
	var source: String = get_source_file()
	var out: Dictionary = import_track(scene, source, load_context(source))
	for line: String in out["lines"]:
		print(line)
	return out["scene"]


## The import of one track, minus the printing: deletes the existing package of [param source_file], bakes
## [param scene] with [param ctx], and on a pass saves the package next to the source and strips the scene.
## Returns {lines: PackedStringArray (the RESULT line last), scene: the stripped scene, or null on a
## refusal, package_path: String}. Editor and tool time (file I/O).
static func import_track(scene: Node, source_file: String, ctx: Dictionary) -> Dictionary:
	var package_path: String = _Package.path_for(source_file)
	remove_package(package_path)
	var report: Dictionary = _Baker.new().bake(scene, ctx)
	var lines: PackedStringArray = report["lines"]
	if report["refused"]:
		return {"lines": lines, "scene": null, "package_path": package_path}
	var err: Error = ResourceSaver.save(report["package"], package_path)
	if err != OK:
		remove_package(package_path)
		# The RESULT line is rebuilt from the counts with this FAIL added, never edited as text.
		var counts: Dictionary = (report["counts"] as Dictionary).duplicate()
		counts[_Checks.FAIL] = int(counts.get(_Checks.FAIL, 0)) + 1
		lines.remove_at(lines.size() - 1)
		lines.append("%s FAIL %s: ResourceSaver.save(%s) returned %s" % [_Checks.PREFIX, SAVE_CHECK, _Checks.printable(package_path), error_string(err)])
		lines.append(_Checks.result_line(counts))
		return {"lines": lines, "scene": null, "package_path": package_path}
	strip(scene, (report["package"] as _Package).render_collision)
	return {"lines": lines, "scene": scene, "package_path": package_path}


## Deletes the package at [param path] if it exists (a build product, ADR-0005 section 4). Returns true when
## no file is left there.
static func remove_package(path: String) -> bool:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return not FileAccess.file_exists(path)


## Strips a passing scene (ADR-0005 section 4 step 4): removes the Ground and Walls nodes (unless
## [param render_collision]) and every Course node except the movers (a removed node's children move to its
## parent, keeping their transform); a mover keeps only kk_mover_id as meta "kk_mover_id"; "extras" meta is
## removed from every node.
static func strip(scene: Node, render_collision: bool) -> void:
	for n: Node in _Checks.nodes_of(scene):
		var e: Dictionary = _Checks.extras_of(n)
		var layer: Variant = e.get(_Checks.KEY_LAYER)
		if n.has_meta("extras"):
			n.remove_meta("extras")
		if layer == _Checks.LAYER_COURSE and e.get(_Checks.KEY_TYPE) == _Checks.TYPE_MOVER:
			n.set_meta(_Bake.KEY_MOVER_ID, int(round(float(e.get(_Bake.KEY_MOVER_ID, 0)))))
		elif layer == _Checks.LAYER_COURSE or (not render_collision and (layer == _Checks.LAYER_GROUND or layer == _Checks.LAYER_WALLS)):
			_remove_keeping_children(n)


static func _remove_keeping_children(n: Node) -> void:
	var parent: Node = n.get_parent()
	for child: Node in n.get_children():
		n.remove_child(child)
		if child is Node3D and n is Node3D:
			(child as Node3D).transform = (n as Node3D).transform * (child as Node3D).transform
		parent.add_child(child)
		child.owner = n.owner
	parent.remove_child(n)
	n.free()


## The check and bake inputs for [param source_file] from the shipped files (the .glb bytes and the bake_key
## texts included); a file that does not load leaves its entry null, empty or {} , and the checks that need
## it are NOT_ASSESSED. Editor and tool time.
static func load_context(source_file: String) -> Dictionary:
	return {
		_Checks.CTX_SCHEMA: _Schema.load_file(),
		_Checks.CTX_LIMITS: load(LIMITS_PATH) as _Limits if ResourceLoader.exists(LIMITS_PATH) else null,
		_Checks.CTX_SURFACES: registry_names(SURFACES_PATH, &"types", &"kind"),
		_Checks.CTX_WALLS: registry_names(WALLS_PATH, &"attrs", &"name"),
		_Checks.CTX_SOURCE: source_file,
		_Bake.CTX_SURFACE_SET: load(SURFACES_PATH) if ResourceLoader.exists(SURFACES_PATH) else null,
		_Bake.CTX_WALL_SET: load(WALLS_PATH) if ResourceLoader.exists(WALLS_PATH) else null,
		_Bake.CTX_BUILD_SETTINGS: load(_BuildSettings.CORE_PATH) if ResourceLoader.exists(_BuildSettings.CORE_PATH) else null,
		_Bake.CTX_VEHICLES: load_vehicles(),
		_Bake.CTX_WAIVERS: load(_Waivers.CORE_PATH) as _Waivers if ResourceLoader.exists(_Waivers.CORE_PATH) else null,
		_Bake.CTX_PHYSICS: _BootCheck.current_settings(),
		_Baker.CTX_SOURCE_BYTES: FileAccess.get_file_as_bytes(source_file) if FileAccess.file_exists(source_file) else PackedByteArray(),
		_Baker.CTX_KEY_TEXTS: key_texts(),
	}


## The text of every bake_key input, read as files; "" for one that does not read: the TrackBaker.KEY_TEXTS
## files, plus "vehicles/<file name>" for every .tres of VEHICLES_DIR (the files load_vehicles reads).
static func key_texts() -> Dictionary:
	var paths: Array[String] = [SCHEMA_PATH, SURFACES_PATH, WALLS_PATH, LIMITS_PATH, _BuildSettings.CORE_PATH]
	var out: Dictionary = {}
	for i: int in paths.size():
		out[_Baker.KEY_TEXTS[i]] = FileAccess.get_file_as_string(paths[i]) if FileAccess.file_exists(paths[i]) else ""
	for f: String in vehicle_files():
		out[_Baker.KEY_VEHICLE_PREFIX + f] = FileAccess.get_file_as_string(VEHICLES_DIR.path_join(f))
	return out


## The bake_key texts of the package of [param track_id]: key_texts() plus its applied legacy waivers
## (TrackBaker.KEY_WAIVERS; "" when the waiver file does not load or holds no entry for it). Tool time.
static func key_texts_for(track_id: StringName) -> Dictionary:
	var waivers: _Waivers = load(_Waivers.CORE_PATH) as _Waivers if ResourceLoader.exists(_Waivers.CORE_PATH) else null
	return _Baker.key_texts_with_waivers(key_texts(), waivers, track_id)


## The .tres file names of VEHICLES_DIR, sorted (the bake_key inputs and the vehicles the checks read).
static func vehicle_files() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for f: String in DirAccess.get_files_at(VEHICLES_DIR):
		if f.get_extension() == "tres":
			out.append(f)
	out.sort()
	return out


## Every VehicleStats .tres of VEHICLES_DIR, sorted by file name.
static func load_vehicles() -> Array:
	var out: Array = []
	for f: String in vehicle_files():
		var v: _VehicleStats = load(VEHICLES_DIR.path_join(f)) as _VehicleStats
		if v != null:
			out.append(v)
	return out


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
