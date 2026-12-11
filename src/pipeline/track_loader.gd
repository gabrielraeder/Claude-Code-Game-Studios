@tool
class_name TrackLoader
extends RefCounted
## Loads a baked TrackPackage for a race (ADR-0005 section 6 "TrackLoader.load_track"; ADR-0001 section 7):
## refuses a track that is not imported, stale or of another schema with a named reason, applies the mirror
## once at load through TrackCollisionData.mirrored() and CourseData.mirrored() (the cached package is never
## modified), and builds the CollisionQuery only through CollisionBootCheck.checked_query, so the ADR-0002 load
## check runs at every track load. Core-rebuild story 040.
##
## Refusals (each fills LoadedTrack.problem and returns an Error, never crashes):
## [br]- out is null: ERR_INVALID_PARAMETER (there is nothing to fill);
## [br]- the track id is not lowercase letters, digits and _ (the rule of tools/track_build.sh, so the id names
##   one folder under the tracks root): ERR_INVALID_PARAMETER;
## [br]- the pinned physics and tick settings are wrong (CollisionBootCheck.settings_error): ERR_UNCONFIGURED;
## [br]- not imported: no <id>.track.res (ResourceLoader.exists, which follows an exported build's remaps; it is
##   also true while the package is still cached), or (editor and tool runs) no <id>.glb.import or the imported
##   scene it remaps to is missing (a refused first import leaves such a dangling .glb.import, story 038 F1):
##   ERR_FILE_NOT_FOUND, "re-import <glb>";
## [br]- the package does not load or is not a TrackPackage: ERR_CANT_OPEN, "re-import <glb>";
## [br]- a wrong schema, track id, course or collision format version, or no collision, course or visual
##   scene: ERR_INVALID_DATA, "re-import <glb>";
## [br]- stale (editor and tool runs only, OS.has_feature("editor"): exported builds do not ship the .glb): the
##   current .glb's SHA-256 differs from source_sha256, or the bake_key recomputed from the current inputs
##   differs: ERR_INVALID_DATA, "re-import <glb>";
## [br]- the collision load check fails: ERR_INVALID_DATA.
##
## The package is read through the resource cache (CACHE_MODE_REUSE: every holder shares one instance, which
## nobody modifies). In editor and tool runs, a cached instance that is stale against the current .glb and bake
## inputs (a re-import in this process while the earlier package is still held) is not used: the file is read
## again with CACHE_MODE_IGNORE, never CACHE_MODE_REPLACE, which would update the shared instance in place.
##
## Main thread only (the query). Allocates: load time only.
## [codeblock]
## var track: LoadedTrack = LoadedTrack.new()
## if TrackLoader.new().load_track(&"castle", race_config.mirror, track) != OK:
##     push_error(track.problem)
## [/codeblock]

const _Package = preload("res://src/pipeline/track_package.gd")
const _Loaded = preload("res://src/pipeline/loaded_track.gd")
const _Baker = preload("res://src/pipeline/track_baker.gd")
const _Schema = preload("res://src/pipeline/track_schema.gd")
const _Limits = preload("res://src/pipeline/track_import_limits.gd")
const _BootCheck = preload("res://src/core/collision/collision_boot_check.gd")
const _CollisionData = preload("res://src/core/collision/track_collision_data.gd")
const _CourseData = preload("res://src/core/course/course_data.gd")

## Folder of the new core's tracks: <root>/<id>/<id>.glb and <id>.track.res (ADR-0005 section 1).
const TRACKS_ROOT: String = "res://assets/tracks/core"
## The post-import script whose key_texts() reads the bake_key text inputs. Loaded by path, and only in
## editor and tool runs: its base class (EditorScenePostImport) is not registered in exported builds.
const POST_IMPORT_PATH: String = "res://src/pipeline/track_post_import.gd"
## The extension of a track source file.
const GLB_EXTENSION: String = ".glb"
## The suffix of the importer's sidecar file of a source file.
const IMPORT_SUFFIX: String = ".import"

var _root: String = TRACKS_ROOT
var _surfaces: SurfaceSet = null
var _walls: WallAttrSet = null
var _limits: _Limits = null
var _check_source: bool = true


## [param root]: the tracks folder. [param surfaces], [param walls], [param limits]: the registries and the
## import limits the load check uses; null loads the core instance (SurfaceSet.CORE_PATH,
## WallAttrSet.CORE_PATH, TrackImportLimits.CORE_PATH) at each load. The source checks (stale and imported
## scene) run when OS.has_feature("editor").
## [codeblock]
## var loader: TrackLoader = TrackLoader.new()                       # the shipped tracks and registries
## var test_loader: TrackLoader = TrackLoader.new("user://scratch")  # tests: another folder
## [/codeblock]
func _init(root: String = TRACKS_ROOT, surfaces: SurfaceSet = null, walls: WallAttrSet = null, limits: _Limits = null) -> void:
	_root = root
	_surfaces = surfaces
	_walls = walls
	_limits = limits
	_check_source = OS.has_feature("editor")


## The source .glb path of [param track_id]: <root>/<id>/<id>.glb.
## [codeblock]
## TrackLoader.new().glb_path(&"castle")  # "res://assets/tracks/core/castle/castle.glb"
## [/codeblock]
func glb_path(track_id: StringName) -> String:
	return _root.path_join(String(track_id)).path_join(String(track_id) + GLB_EXTENSION)


## The package path of [param track_id]: <root>/<id>/<id>.track.res.
## [codeblock]
## TrackLoader.new().package_path(&"castle")  # "res://assets/tracks/core/castle/castle.track.res"
## [/codeblock]
func package_path(track_id: StringName) -> String:
	return _Package.path_for(glb_path(track_id))


## Why [param track_id] is no track id: "" when it is non-empty lowercase letters, digits and _ (the rule of
## tools/track_build.sh), so it names one folder under the tracks root.
## [codeblock]
## TrackLoader.track_id_problem(&"../castle")  # "a track id is lowercase letters, digits and _: ../castle has ."
## [/codeblock]
static func track_id_problem(track_id: StringName) -> String:
	var id: String = String(track_id)
	if id.is_empty():
		return "a track id is lowercase letters, digits and _, and it is empty"
	for c: String in id:
		if not ((c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_"):
			return "a track id is lowercase letters, digits and _: %s has %s" % [id, c]
	return ""


## Loads the package of [param track_id] into [param out] (any earlier content of [param out] is disposed
## first), applying the mirror when [param mirrored]. Returns OK, or an Error with out.problem naming the
## reason (class doc). The cached package (out.package) is never modified: a mirrored load fills
## out.collision and out.course with new mirrored copies.
## [codeblock]
## var track: LoadedTrack = LoadedTrack.new()
## var err: Error = loader.load_track(&"castle", true, track)
## assert(err == OK, track.problem)
## [/codeblock]
func load_track(track_id: StringName, mirrored: bool, out: _Loaded) -> Error:
	if out == null:
		return ERR_INVALID_PARAMETER
	out.dispose()
	out.problem = ""
	out.track_id = track_id
	out.mirrored = mirrored
	out.source_glb = ""
	out.package_path = ""
	var id_problem: String = track_id_problem(track_id)
	if not id_problem.is_empty():
		return _refuse(out, ERR_INVALID_PARAMETER, "track %s: %s" % [track_id, id_problem])
	out.source_glb = glb_path(track_id)
	out.package_path = package_path(track_id)
	var settings_problem: String = _BootCheck.settings_error(_BootCheck.current_settings())
	if not settings_problem.is_empty():
		return _refuse(out, ERR_UNCONFIGURED, "track %s: the pinned settings are wrong: %s" % [track_id, settings_problem])
	var opened: Array = _open_package(out)
	if opened[0] != OK:
		return opened[0]
	var pkg: _Package = opened[1]
	var registries: Array = _registries()
	if registries.is_empty():
		return _refuse(out, ERR_UNCONFIGURED, "track %s: a core registry or the import limits did not load (%s, %s, %s)" % [track_id, SurfaceSet.CORE_PATH, WallAttrSet.CORE_PATH, _Limits.CORE_PATH])
	var collision: _CollisionData = pkg.collision.mirrored() if mirrored else pkg.collision
	var course: _CourseData = pkg.course.mirrored() if mirrored else pkg.course
	var checked: _BootCheck.CheckedQuery = _BootCheck.checked_query(collision, registries[0], registries[1], (registries[2] as _Limits).probe_max_drop_m)
	if checked.query == null:
		return _refuse(out, ERR_INVALID_DATA, "track %s (%s): %s" % [track_id, "mirrored" if mirrored else "not mirrored", checked.problem])
	out.package = pkg
	out.collision = collision
	out.course = course
	out.query = checked.query
	out.visual = pkg.visual_scene
	return OK


## The package of out.track_id as [OK, package], or [Error, null] with out.problem filled: the not-imported,
## package and stale refusals in the ADR-0005 section 6 order (the schema before the bake_key).
func _open_package(out: _Loaded) -> Array:
	var id: StringName = out.track_id
	var glb: String = out.source_glb
	if not ResourceLoader.exists(out.package_path):
		return [_refuse(out, ERR_FILE_NOT_FOUND, "track %s is not imported: no package %s; re-import %s" % [id, out.package_path, glb]), null]
	if _check_source:
		var scene_problem: String = imported_scene_problem(glb)
		if not scene_problem.is_empty():
			return [_refuse(out, ERR_FILE_NOT_FOUND, "track %s is not imported: %s; re-import %s" % [id, scene_problem, glb]), null]
	var pkg: _Package = ResourceLoader.load(out.package_path, "", ResourceLoader.CACHE_MODE_REUSE) as _Package
	var stale: String = stale_problem(pkg, glb) if _check_source and pkg != null else ""
	if not stale.is_empty():
		# The cached instance predates a re-import in this process: read the file itself, leaving the shared one.
		pkg = ResourceLoader.load(out.package_path, "", ResourceLoader.CACHE_MODE_IGNORE) as _Package
		stale = stale_problem(pkg, glb) if pkg != null else ""
	if pkg == null:
		return [_refuse(out, ERR_CANT_OPEN, "track %s: package %s did not load as a TrackPackage (a dependency may be missing); re-import %s" % [id, out.package_path, glb]), null]
	var data_problem: String = package_problem(pkg, id)
	if not data_problem.is_empty():
		return [_refuse(out, ERR_INVALID_DATA, "track %s: %s; re-import %s" % [id, data_problem, glb]), null]
	if not stale.is_empty():
		return [_refuse(out, ERR_INVALID_DATA, "track %s: stale package %s: %s; re-import %s" % [id, out.package_path, stale, glb]), null]
	return [OK, pkg]


## Why [param pkg] cannot be used as track [param track_id] whatever its source: "" when its schema equals the
## current track_schema.json SCHEMA, its track_id matches, it holds collision and course data and a visual
## scene, the course format_version is CourseData.FORMAT_VERSION and its collision_format_version is
## TrackCollisionData.FORMAT_VERSION (exported builds skip the bake_key, which covers both versions).
## [codeblock]
## var why: String = TrackLoader.package_problem(load(path), &"castle")  # "" or e.g. "package schema 1, current schema 2"
## [/codeblock]
static func package_problem(pkg: _Package, track_id: StringName) -> String:
	var schema: Dictionary = _Schema.load_file()
	if not (schema.get("schema") is float or schema.get("schema") is int):
		return "the schema file %s did not load, so the package schema cannot be checked" % _Schema.PATH
	var expected: int = int(schema["schema"])
	if pkg.schema != expected:
		return "package schema %d, current schema %d" % [pkg.schema, expected]
	if pkg.track_id != track_id:
		return "package track_id %s, asked for %s" % [pkg.track_id, track_id]
	if pkg.collision == null or pkg.course == null:
		return "package has no %s" % ("collision" if pkg.collision == null else "course")
	if pkg.course.format_version != _CourseData.FORMAT_VERSION:
		return "course format_version %d, current %d" % [pkg.course.format_version, _CourseData.FORMAT_VERSION]
	if pkg.collision_format_version != _CollisionData.FORMAT_VERSION:
		return "collision format_version %d, current %d" % [pkg.collision_format_version, _CollisionData.FORMAT_VERSION]
	if pkg.visual_scene == null:
		return "package has no visual scene (the imported scene did not load)"
	return ""


## Why [param pkg] is stale against [param glb] (ADR-0005 section 6, step 2): "" when the .glb exists, its
## SHA-256 equals pkg.source_sha256, and TrackBaker.bake_key over it and the current text inputs
## (track_post_import.gd key_texts()) equals pkg.bake_key. Editor and tool runs only (it reads the .glb and
## loads the post-import script).
## [codeblock]
## var stale: String = TrackLoader.stale_problem(pkg, "res://assets/tracks/core/castle/castle.glb")  # "" when current
## [/codeblock]
static func stale_problem(pkg: _Package, glb: String) -> String:
	if not FileAccess.file_exists(glb):
		return "the source %s is missing" % glb
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(glb)
	var sha: String = _Baker.sha256_hex(bytes)
	if sha != pkg.source_sha256:
		return "the .glb changed since the import (package source_sha256 %s, current %s)" % [pkg.source_sha256, sha]
	var post_import: Script = load(POST_IMPORT_PATH) as Script
	if post_import == null:
		return "the bake_key cannot be checked: %s did not load" % POST_IMPORT_PATH
	var key: String = _Baker.bake_key(bytes, post_import.call(&"key_texts_for", pkg.track_id))
	if key != pkg.bake_key:
		return "the bake inputs changed since the import (package bake_key %s, current %s: the schema, a registry, the limits, the build settings, a vehicle, the track's legacy waivers or a format version)" % [pkg.bake_key, key]
	return ""


## Why the imported scene of [param glb] is missing (ADR-0005 section 4; story 038 F1): "" when
## <glb>.import names a remap path that exists. A refused first import writes the .import but no scene.
## [codeblock]
## var missing: String = TrackLoader.imported_scene_problem("res://assets/tracks/core/castle/castle.glb")  # "" when imported
## [/codeblock]
static func imported_scene_problem(glb: String) -> String:
	var sidecar: String = glb + IMPORT_SUFFIX
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(sidecar) != OK:
		return "no %s" % sidecar
	var scene: String = String(cfg.get_value("remap", "path", ""))
	if scene.is_empty():
		return "%s names no imported scene" % sidecar
	if not FileAccess.file_exists(scene):
		return "the imported scene %s named by %s is missing (a refused import)" % [scene, sidecar]
	return ""


func _registries() -> Array:
	var surfaces: SurfaceSet = _surfaces if _surfaces != null else SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = _walls if _walls != null else WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var limits: _Limits = _limits
	if limits == null and ResourceLoader.exists(_Limits.CORE_PATH):
		limits = load(_Limits.CORE_PATH) as _Limits
	if surfaces == null or walls == null or limits == null:
		return []
	return [surfaces, walls, limits]


static func _refuse(out: _Loaded, err: Error, problem: String) -> Error:
	out.problem = problem
	return err
