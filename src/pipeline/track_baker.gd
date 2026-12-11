@tool
extends RefCounted
## The TrackBaker of ADR-0005 section 4: runs every import check (I1-I8 in track_checks.gd, I9-I16 in
## track_checks_bake.gd), parses the Course empties into a CourseAuthoring and the Ground, Walls, mover and
## probe nodes into a TrackCollisionData, has CourseBuilder build the CourseData, and on a pass assembles the
## TrackPackage. Core-rebuild story 039.
##
## Pure: no file I/O and no state between calls. Every input, the .glb bytes and the text of the bake_key
## inputs included, arrives in the context Dictionary (track_post_import.gd load_context reads them).
## Deterministic: nodes are visited sorted by their path, never in tree order; triangles in surface order,
## then index order; empties by path (CourseBuilder sorts gates and respawns by kk_index); wall shapes by
## wall-attribute id; routes by id; sub-resource ids derived from their place in the package.
## Loaded by preload path, never by class_name (ADR-0005 NV-7).
## [codeblock]
## const Baker = preload("res://src/pipeline/track_baker.gd")
## var report: Dictionary = Baker.new().bake(scene_root, ctx)
## for line: String in report["lines"]: print(line)   # the last is "TRACK_IMPORT RESULT ..."
## if not report["refused"]: ResourceSaver.save(report["package"], path)
## [/codeblock]

const _Checks = preload("res://src/pipeline/track_checks.gd")
const _Bake = preload("res://src/pipeline/track_checks_bake.gd")
const _Package = preload("res://src/pipeline/track_package.gd")
const _CollisionData = preload("res://src/core/collision/track_collision_data.gd")
const _MoverDef = preload("res://src/core/collision/mover_def.gd")
const _Authoring = preload("res://src/core/course/course_authoring.gd")
const _Builder = preload("res://src/core/course/course_builder.gd")
const _CourseData = preload("res://src/core/course/course_data.gd")
const _SurfaceSet = preload("res://src/data/surface_set.gd")
const _Route = preload("res://src/core/course/course_route.gd")
const _WallAttrSet = preload("res://src/core/collision/wall_attr_set.gd")
const _Waivers = preload("res://src/pipeline/legacy_track_waivers.gd")
const _Limits = preload("res://src/pipeline/track_import_limits.gd")
const _BuildSettings = preload("res://src/core/course/course_build_settings.gd")

## Version of this baker's output; any change to what bake() writes bumps it (part of bake_key).
const BAKER_VERSION: int = 1
## Context key: the .glb bytes (PackedByteArray), hashed into source_sha256 and bake_key.
const CTX_SOURCE_BYTES: String = "source_bytes"
## Context key: Dictionary of the bake_key text inputs, KEY_TEXTS name -> file text.
const CTX_KEY_TEXTS: String = "key_texts"
## Name of the bake_key input that holds the applied legacy waivers of the baked track (LegacyTrackWaivers
## key_text(); ADR-0004 section 14 v3.5, ADR-0005 section 6 v3.4). Framed after the vehicles, and only when
## not empty, so a track with no waiver keeps its bake_key.
const KEY_WAIVERS: String = "legacy_waivers"
## The bake_key text inputs in hash order (ADR-0005 section 6): the schema, the registry instances, the
## limits and the CourseBuildSettings instance. Their text is hashed after removing every carriage return.
const KEY_TEXTS: Array[String] = ["track_schema", "surface_set", "wall_attr_set", "track_import_limits", "course_build_settings"]
## Name prefix of the VehicleStats bake_key inputs in CTX_KEY_TEXTS: "vehicles/<file name>.tres" -> text, one
## per core VehicleStats file (I16 and CourseBuilder read them). Hashed after KEY_TEXTS, sorted by name, the
## name included, so a changed, added, removed or renamed vehicle file makes the package stale (story 039).
const KEY_VEHICLE_PREFIX: String = "vehicles/"
## Every check in print order (ADR-0005 section 5).
const ORDER: Dictionary = {
	"I1": "Origin", "I2": "Schema", "I3": "Fields", "I4": "Bounds", "I5": "Ids known",
	"I6": "Collision transforms", "I7": "Pose empties", "I8": "Ground winding",
	"I9": "Wall normals", "I10": "Required empties", "I11": "Probe", "I12": "Triangle budget",
	"I13": "Movers", "I14": "No collision nodes", "I15": "Course", "I16": "Climbable",
	"I18": "Sector coverage and metric",
}

## The parse keys of the Course empties (defined in the schema).
const KEY_GROUP: String = "kk_group"
const KEY_WIDTH: String = "kk_width"
const KEY_HEIGHT: String = "kk_height"
const KEY_NEXT: String = "kk_next"
const KEY_KEY: String = "kk_key"
const KEY_RESPAWN: String = "kk_respawn"
const KEY_RENDER_COLLISION: String = "kk_render_collision"
const KEY_BRANCH_TYPE: String = "kk_branch_type"
const KEY_MIN_SPEED: String = "kk_min_speed"
const KEY_MIN_BOOST: String = "kk_min_boost"
const KEY_LANES: String = "kk_lanes"
const KEY_HINT_NO_DRIFT: String = "kk_hint_no_drift"
const KEY_HINT_ITEM_HOLD: String = "kk_hint_item_hold"
const KEY_HINT_LANE_HOLD: String = "kk_hint_lane_hold"
const KEY_HINT_SPEED_CAP: String = "kk_hint_speed_cap"
const KEY_AREA: String = "kk_area"
const KEY_AREA_SHAPE: String = "kk_area_shape"
const KEY_CANNON_ID: String = "kk_cannon_id"
const KEY_HAZARD_ID: String = "kk_hazard_id"
const TYPE_RESPAWN: String = "respawn"
const LANE_LEFT: String = "left"
const LANE_RIGHT: String = "right"


## Runs every check on [param root] with [param ctx] (track_checks.gd CTX_*, track_checks_bake.gd CTX_*,
## CTX_SOURCE_BYTES, CTX_KEY_TEXTS) and bakes. Returns {lines, refused, verdicts, counts} as
## track_checks.gd summarize() gives them, plus package (the TrackPackage, null when refused). A missing
## bake_key input is a NOT_ASSESSED line of I2 (Schema: the versions and inputs of the file).
func bake(root: Node, ctx: Dictionary) -> Dictionary:
	var res: Dictionary = {
		"I1": _Checks.check_i1_origin(root, ctx), "I2": _Checks.check_i2_schema(root, ctx),
		"I3": _Checks.check_i3_fields(root, ctx), "I4": _Checks.check_i4_bounds(root, ctx),
		"I5": _Checks.check_i5_ids_known(root, ctx), "I6": _Checks.check_i6_collision_transforms(root, ctx),
		"I7": _Checks.check_i7_pose_empties(root, ctx), "I8": _Checks.check_i8_ground_winding(root, ctx),
	}
	var key_missing: String = _key_inputs_problem(ctx)
	if not key_missing.is_empty():
		res["I2"][_Checks.NOT_ASSESSED].append(key_missing)
	var slope_missing: String = _Bake.slope_limit_problem(ctx)
	if not slope_missing.is_empty():
		res["I2"][_Checks.NOT_ASSESSED].append(slope_missing)
	ctx = with_waivers(ctx, track_id_of(root), res["I2"])
	res["I14"] = _Bake.check_i14_no_collision_nodes(root)
	var authoring: _Authoring = parse_authoring(root) if _passed(res, ["I1", "I3"]).is_empty() else null
	res["I9"] = _Bake.check_i9_wall_normals(root, ctx, authoring)
	res["I10"] = _Bake.check_i10_required(root, ctx)
	res["I12"] = _Bake.check_i12_budget(root, ctx)
	res["I13"] = _Bake.check_i13_movers(root, ctx)
	var blocked: String = _passed(res, ["I1", "I3", "I5", "I6", "I13"])
	var data: _CollisionData = parse_collision(root, ctx) if blocked.is_empty() else null
	var probe: Dictionary = _Bake.check_i11_probe(ctx, data, blocked)
	res["I11"] = probe["result"]
	var query: Object = probe["query"]
	var course_blocked: String = _passed(res, ["I5", "I11"])
	var movers: Array[_MoverDef] = []
	if data != null:
		movers = data.movers
	var course: Dictionary = _Bake.check_i15_course(ctx, authoring, query, movers, course_blocked)
	res["I15"] = course["result"]
	res["I16"] = _Bake.check_i16_climbable(ctx, authoring, query, course_blocked, root, course["course"])
	res["I18"] = _Bake.check_i18_sector_metric(ctx, authoring, course["course"], course_blocked + _passed(res, ["I15"]), query)
	if query != null:
		query.dispose()
	var report: Dictionary = _Checks.summarize(res, ORDER)
	report["package"] = null if report["refused"] else _package(root, ctx, data, course["course"])
	return report


## The kk_track_id of [param root]'s track empty, or &"" without one (I10 reports that).
static func track_id_of(root: Node) -> StringName:
	var tracks: Array = _Checks.course_nodes_of_type(root, _Checks.TYPE_TRACK)
	if tracks.is_empty():
		return &""
	return StringName(str(_Checks.extras_of(tracks[0]).get(_Checks.KEY_TRACK_ID, "")))


## A copy of [param ctx] with the legacy waivers of [param track_id] applied (ADR-0004 section 14 v3.5):
## CTX_TRACK_ID set, and the build settings replaced by
## waivers.apply_settings(limits.build_settings_from(settings)), so CourseBuilder sees one CourseBuildSettings.
## A waiver file that did not load (CTX_WAIVERS present and null) is an I2 NOT_ASSESSED line in [param i2];
## each bad entry is an I2 FAIL line, and then no waiver applies. Without CTX_WAIVERS nothing applies.
static func with_waivers(ctx: Dictionary, track_id: StringName, i2: Dictionary) -> Dictionary:
	var out: Dictionary = ctx.duplicate()
	out[_Bake.CTX_TRACK_ID] = track_id
	if not ctx.has(_Bake.CTX_WAIVERS):
		return out
	var waivers: _Waivers = ctx[_Bake.CTX_WAIVERS] as _Waivers
	if waivers == null:
		i2[_Checks.NOT_ASSESSED].append("%s did not load, so the legacy waivers cannot be judged" % _Waivers.CORE_PATH)
		out.erase(_Bake.CTX_WAIVERS)
		return out
	var settings: _BuildSettings = ctx.get(_Bake.CTX_BUILD_SETTINGS) as _BuildSettings
	var limits: _Limits = ctx.get(_Checks.CTX_LIMITS) as _Limits
	var problems: PackedStringArray = waivers.problems(settings, limits)
	if not problems.is_empty():
		i2[_Checks.FAIL].append_array(problems)
		out.erase(_Bake.CTX_WAIVERS)
		return out
	if settings != null:
		var shared: _BuildSettings = limits.build_settings_from(settings) if limits != null else settings
		out[_Bake.CTX_BUILD_SETTINGS] = waivers.apply_settings(shared, track_id)
	return out


## "" when every check of [param ids] gave PASS or WARN, else why the dependent checks cannot run.
static func _passed(res: Dictionary, ids: Array) -> String:
	var failed: PackedStringArray = PackedStringArray()
	for id: String in ids:
		var v: String = _Checks.verdict(res[id])
		if v == _Checks.FAIL or v == _Checks.NOT_ASSESSED:
			failed.append(id)
	return "" if failed.is_empty() else "%s did not pass" % ", ".join(failed)


# --- bake_key and hashes --------------------------------------------------------------------------------------

## The SHA-256 (64 lowercase hex) of [param bytes].
static func sha256_hex(bytes: PackedByteArray) -> String:
	var h: HashingContext = HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(bytes)
	return h.finish().hex_encode()


## The bake_key (ADR-0005 section 6): SHA-256 (64 lowercase hex) over the .glb bytes, each KEY_TEXTS text in
## that order, then every KEY_VEHICLE_PREFIX text sorted by name, then the KEY_WAIVERS text when not empty, each with every carriage return removed (a
## CRLF checkout gives the same key), and the versions
## CourseBuilder.BUILDER_VERSION, BAKER_VERSION, CourseData.FORMAT_VERSION and
## TrackCollisionData.FORMAT_VERSION. Each input is framed by its name and byte length, so no two input
## sets hash the same stream. Pure.
static func bake_key(glb: PackedByteArray, texts: Dictionary) -> String:
	var h: HashingContext = HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	_frame(h, "glb", glb)
	for name: String in KEY_TEXTS + vehicle_key_names(texts):
		_frame(h, name, str(texts.get(name, "")).replace("\r", "").to_utf8_buffer())
	var waived: String = str(texts.get(KEY_WAIVERS, "")).replace("\r", "")
	if not waived.is_empty():
		_frame(h, KEY_WAIVERS, waived.to_utf8_buffer())
	var versions: String = "%d,%d,%d,%d" % [_Builder.BUILDER_VERSION, BAKER_VERSION, _CourseData.FORMAT_VERSION, _CollisionData.FORMAT_VERSION]
	_frame(h, "versions", versions.to_utf8_buffer())
	return h.finish().hex_encode()


## The KEY_VEHICLE_PREFIX names of [param texts], sorted.
static func vehicle_key_names(texts: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for name: Variant in texts.keys():
		if name is String and (name as String).begins_with(KEY_VEHICLE_PREFIX):
			out.append(name)
	out.sort()
	return out


## [param texts] plus the KEY_WAIVERS text of [param track_id] from [param waivers] (null: none). Pure.
static func key_texts_with_waivers(texts: Dictionary, waivers: _Waivers, track_id: StringName) -> Dictionary:
	var out: Dictionary = texts.duplicate()
	out[KEY_WAIVERS] = waivers.key_text(track_id) if waivers != null else ""
	return out


static func _frame(h: HashingContext, name: String, bytes: PackedByteArray) -> void:
	h.update(("%s:%d:" % [name, bytes.size()]).to_utf8_buffer())
	h.update(bytes)


## Why a bake_key input is missing from [param ctx], or "".
static func _key_inputs_problem(ctx: Dictionary) -> String:
	if not (ctx.get(CTX_SOURCE_BYTES) is PackedByteArray) or (ctx[CTX_SOURCE_BYTES] as PackedByteArray).is_empty():
		return "the .glb bytes did not load, so source_sha256 and bake_key cannot be computed"
	var texts: Variant = ctx.get(CTX_KEY_TEXTS)
	for name: String in KEY_TEXTS:
		if not (texts is Dictionary) or not ((texts as Dictionary).get(name) is String) or (texts[name] as String).is_empty():
			return "bake_key input %s did not load" % name
	var vehicles: Array[String] = vehicle_key_names(texts)
	if vehicles.is_empty():
		return "no VehicleStats bake_key input (%s*.tres) loaded" % KEY_VEHICLE_PREFIX
	for name: String in vehicles:
		if not ((texts as Dictionary)[name] is String) or ((texts as Dictionary)[name] as String).is_empty():
			return "bake_key input %s did not load" % name
	return ""


# --- parse: CourseAuthoring ---------------------------------------------------------------------------------------

## The CourseAuthoring of the Course empties under [param root] (ADR-0005 section 2, Course Data seam):
## poses are the nodes' Godot transforms; nothing is derived here (CourseBuilder does it). Run only after I1
## and I3 passed (values have their schema types). Routes are sorted by id, their points by kk_index.
static func parse_authoring(root: Node) -> _Authoring:
	var a: _Authoring = _Authoring.new()
	for n: Node in _Checks.course_nodes_of_type(root, _Bake.TYPE_CHECKPOINT):
		var e: Dictionary = _Checks.extras_of(n)
		a.add_gate(_Checks.global_xform(root, n), _int(e, _Checks.KEY_INDEX), _int(e, KEY_GROUP), float(e[KEY_WIDTH]),
				float(e[KEY_HEIGHT]), _int_list(e.get(KEY_NEXT, "")), bool(e.get(KEY_KEY, false)),
				_int(e, KEY_RESPAWN) if e.has(KEY_RESPAWN) else _Authoring.NONE)
	for n: Node in _Checks.course_nodes_of_type(root, TYPE_RESPAWN):
		a.add_respawn(_Checks.global_xform(root, n), _int(_Checks.extras_of(n), _Checks.KEY_INDEX))
	for n: Node in _Checks.course_nodes_of_type(root, _Bake.TYPE_GRID):
		var g: _Authoring.GridPose = _Authoring.GridPose.new()
		g.pose = _Checks.global_xform(root, n)
		g.slot = _int(_Checks.extras_of(n), _Bake.KEY_SLOT)
		a.grid.append(g)
	for n: Node in _Checks.course_nodes_of_type(root, _Bake.TYPE_ITEM_BOX):
		var b: _Authoring.ItemBox = _Authoring.ItemBox.new()
		b.pose = _Checks.global_xform(root, n)
		b.index = _int(_Checks.extras_of(n), _Checks.KEY_INDEX)
		a.item_boxes.append(b)
	_parse_routes(root, a)
	for n: Node in _Checks.course_nodes_of_type(root, _Bake.TYPE_AREA):
		a.areas.append(_area(_Checks.extras_of(n), _Checks.global_xform(root, n)))
	return a


static func _parse_routes(root: Node, a: _Authoring) -> void:
	var points: Dictionary = {}
	var headers: Dictionary = {}
	for n: Node in _Checks.course_nodes_of_type(root, _Checks.TYPE_ROUTE_POINT):
		var e: Dictionary = _Checks.extras_of(n)
		if not points.has(e[_Checks.KEY_ROUTE]):
			points[e[_Checks.KEY_ROUTE]] = []
		(points[e[_Checks.KEY_ROUTE]] as Array).append([_int(e, _Checks.KEY_INDEX), _Checks.global_xform(root, n).origin, e])
		if _int(e, _Checks.KEY_INDEX) == 0:
			headers[e[_Checks.KEY_ROUTE]] = e
	for n: Node in _Checks.course_nodes_of_type(root, _Checks.TYPE_ROUTE_HEADER):
		var e: Dictionary = _Checks.extras_of(n)
		var merged: Dictionary = (headers.get(e[_Checks.KEY_ROUTE], {}) as Dictionary).duplicate()
		merged.merge(e, true)
		headers[e[_Checks.KEY_ROUTE]] = merged
	var ids: Array = points.keys()
	ids.sort()
	for id: Variant in ids:
		var list: Array = points[id]
		list.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
		var poly: PackedVector3Array = PackedVector3Array()
		for p: Array in list:
			poly.append(p[1])
		var h: Dictionary = headers.get(id, {})
		# The kind is read from the route's first point (lowest kk_index). I3 guarantees kk_route_kind on every
		# route_point (a required key of the schema), so it is present; I3 does not check that the points of one
		# route agree on it (story 039 report).
		var route: _Authoring.Route = a.add_route(StringName(id), StringName(list[0][2][_Checks.KEY_ROUTE_KIND]), poly)
		route.closed = bool(h.get(_Checks.KEY_CLOSED, false))
		route.branch_type = StringName(str(h.get(KEY_BRANCH_TYPE, "")))
		route.min_speed = float(h.get(KEY_MIN_SPEED, 0.0))
		route.min_boost = float(h.get(KEY_MIN_BOOST, 0.0))
		route.lanes = _int(h, KEY_LANES) if h.has(KEY_LANES) else 0
		_route_hints(route, list)


## Per-point hints (CourseRoute.HINT_* bits and speed caps); left empty when no point carries one.
static func _route_hints(route: _Authoring.Route, list: Array) -> void:
	var flags: PackedInt32Array = PackedInt32Array()
	var caps: PackedFloat32Array = PackedFloat32Array()
	var any: bool = false
	for p: Array in list:
		var e: Dictionary = p[2]
		var f: int = 0
		if e.get(KEY_HINT_NO_DRIFT, false):
			f |= _Route.HINT_NO_DRIFT
		if e.get(KEY_HINT_ITEM_HOLD, false):
			f |= _Route.HINT_ITEM_HOLD
		if e.get(KEY_HINT_LANE_HOLD) == LANE_LEFT:
			f |= _Route.HINT_LANE_HOLD_LEFT
		if e.get(KEY_HINT_LANE_HOLD) == LANE_RIGHT:
			f |= _Route.HINT_LANE_HOLD_RIGHT
		var cap: float = float(e.get(KEY_HINT_SPEED_CAP, 0.0))
		any = any or f != 0 or cap != 0.0
		flags.append(f)
		caps.append(cap)
	if any:
		route.hint_flags = flags
		route.speed_cap = caps


## One area (ADR-0004 section 14): box half extents from the Blender full size (sx, sy, sz) -> (sx/2, sz/2,
## sy/2); cylinder radius and half height kk_height / 2; the kind parameter and reference by kind.
static func _area(e: Dictionary, pose: Transform3D) -> _Authoring.Area:
	var area: _Authoring.Area = _Authoring.Area.new()
	area.pose = pose
	area.kind = StringName(str(e.get(KEY_AREA, "")))
	if e.get(KEY_AREA_SHAPE, _Bake.SHAPE_BOX) == _Bake.SHAPE_CYLINDER:
		area.shape = _Authoring.AREA_SHAPE_CYLINDER
		area.radius = float(e.get(_Bake.KEY_RADIUS, 0.0))
		area.half_height = float(e.get(KEY_HEIGHT, 0.0)) * 0.5
	else:
		area.shape = _Authoring.AREA_SHAPE_BOX
		area.half_extents = Vector3(float(e.get(_Bake.KEY_SIZE_X, 0.0)), float(e.get(_Bake.KEY_SIZE_Z, 0.0)), float(e.get(_Bake.KEY_SIZE_Y, 0.0))) * 0.5
	area.param = float(e.get(KEY_MIN_SPEED, 0.0))
	area.ref = _int(e, KEY_CANNON_ID) if e.has(KEY_CANNON_ID) else (_int(e, KEY_HAZARD_ID) if e.has(KEY_HAZARD_ID) else 0)
	return area


# --- parse: TrackCollisionData --------------------------------------------------------------------------------

## The TrackCollisionData of [param root] (ADR-0002, ADR-0005 section 4): ground triangles of every Ground
## node (by path), surface by surface, in index order, each with the SurfaceSet id of its surf_<kind>
## material; wall triangles merged per wall_<name> material into one shape per attribute, ordered by
## wall-attribute id; the movers (by path) converted from kk_keys; the probe point and its surface id. Run only
## after I1, I3, I5, I6 and I13 passed; null without both registry instances.
static func parse_collision(root: Node, ctx: Dictionary) -> _CollisionData:
	var surfaces: _SurfaceSet = ctx.get(_Bake.CTX_SURFACE_SET) as _SurfaceSet
	var walls: _WallAttrSet = ctx.get(_Bake.CTX_WALL_SET) as _WallAttrSet
	if surfaces == null or walls == null:
		return null
	var data: _CollisionData = _CollisionData.new()
	var ground: PackedVector3Array = PackedVector3Array()
	var surface_of: PackedInt32Array = PackedInt32Array()
	var by_attr: Dictionary = {}
	for n: Node in _Checks.nodes_of(root):
		var mi: MeshInstance3D = n as MeshInstance3D
		var layer: Variant = _Checks.extras_of(n).get(_Checks.KEY_LAYER)
		if mi == null or mi.mesh == null or (layer != _Checks.LAYER_GROUND and layer != _Checks.LAYER_WALLS):
			continue
		var xf: Transform3D = _Checks.global_xform(root, n)
		for s: int in mi.mesh.get_surface_count():
			var tri: PackedVector3Array = _Checks.surface_triangles(mi.mesh, s, xf)
			var mat: String = mi.mesh.surface_get_material(s).resource_name
			if layer == _Checks.LAYER_GROUND:
				var id: int = surfaces.type_of(StringName(mat.trim_prefix(_Checks.PREFIX_SURFACE))).id
				ground.append_array(tri)
				@warning_ignore("integer_division")
				for _t: int in tri.size() / 3:
					surface_of.append(id)
			else:
				var attr: int = walls.attr_of(StringName(mat.trim_prefix(_Checks.PREFIX_WALL))).id
				if not by_attr.has(attr):
					by_attr[attr] = PackedVector3Array()
				by_attr[attr].append_array(tri)
	data.ground_faces = ground
	data.surface_of_face = surface_of
	var attr_ids: Array = by_attr.keys()
	attr_ids.sort()
	var shapes: Array[PackedVector3Array] = []
	var ids: PackedInt32Array = PackedInt32Array()
	for attr: int in attr_ids:
		shapes.append(by_attr[attr])
		ids.append(attr)
	data.wall_faces = shapes
	data.wall_attr_ids = ids
	var movers: Array[_MoverDef] = []
	var solid_default: bool = bool(ctx[_Checks.CTX_SCHEMA]["types"][_Checks.TYPE_MOVER]["defaults"][_Bake.KEY_SOLID])
	for n: Node in _Checks.course_nodes_of_type(root, _Checks.TYPE_MOVER):
		movers.append(_Bake.mover_def(_Checks.extras_of(n), solid_default))
	data.movers = movers
	var probes: Array[Node] = _Checks.course_nodes_of_type(root, _Checks.TYPE_PROBE)
	if not probes.is_empty():
		data.probe_point = _Checks.global_xform(root, probes[0]).origin
		var kind: String = str(_Checks.extras_of(probes[0]).get(_Checks.KEY_SURFACE, ""))
		data.probe_surface_id = surfaces.type_of(StringName(kind)).id if surfaces.type_of(StringName(kind)) != null else -1
	return data


# --- package --------------------------------------------------------------------------------------------------

## The TrackPackage of a passing bake, with every sub-resource's resource_scene_unique_id derived from its
## place in the package (ADR-0005 section 4: fresh bakes are byte-identical).
static func _package(root: Node, ctx: Dictionary, data: _CollisionData, course: _CourseData) -> _Package:
	var pkg: _Package = _Package.new()
	var track: Dictionary = _Checks.extras_of(_Checks.course_nodes_of_type(root, _Checks.TYPE_TRACK)[0])
	pkg.schema = _int(track, _Checks.KEY_SCHEMA)
	pkg.track_id = StringName(str(track[_Checks.KEY_TRACK_ID]))
	pkg.source_glb = str(ctx.get(_Checks.CTX_SOURCE, ""))
	pkg.visual_scene = _Package.visual_reference(pkg.source_glb)
	pkg.source_sha256 = sha256_hex(ctx[CTX_SOURCE_BYTES])
	pkg.bake_key = bake_key(ctx[CTX_SOURCE_BYTES], key_texts_with_waivers(ctx[CTX_KEY_TEXTS], ctx.get(_Bake.CTX_WAIVERS) as _Waivers, pkg.track_id))
	pkg.render_collision = bool(track.get(KEY_RENDER_COLLISION, false))
	pkg.collision = data
	pkg.collision_format_version = _CollisionData.FORMAT_VERSION
	pkg.course = course
	pkg.stats = {
		_Package.STAT_GROUND_TRIS: data.ground_triangle_count(),
		_Package.STAT_WALL_TRIS: _Bake.layer_triangles(root, _Checks.LAYER_WALLS),
		_Package.STAT_VISUAL_TRIS: _Bake.layer_triangles(root, _Bake.LAYER_VISUAL),
	}
	pkg.resource_scene_unique_id = "package"
	data.resource_scene_unique_id = "collision"
	for i: int in data.movers.size():
		data.movers[i].resource_scene_unique_id = "mover_%d" % i
	course.resource_scene_unique_id = "course"
	for i: int in course.routes.size():
		course.routes[i].resource_scene_unique_id = "course_route_%d" % i
	return pkg


# --- helpers --------------------------------------------------------------------------------------------------

static func _int(e: Dictionary, key: String) -> int:
	return int(round(float(e[key])))


static func _int_list(text: Variant) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	if text is String and not (text as String).strip_edges().is_empty():
		for part: String in (text as String).split(","):
			out.append(part.strip_edges().to_int())
	return out
