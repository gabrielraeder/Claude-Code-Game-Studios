@tool
extends RefCounted
## The post-import checks I1-I8 of the Blender track pipeline (ADR-0005 section 5) as pure functions on an
## imported scene tree: no file I/O, no state between calls. track_post_import.gd loads the inputs (schema,
## limits, registries) and prints the lines; unit tests call the same functions on scenes built in code
## (meta "extras", ArrayMesh surfaces). Core-rebuild story 038; story 039 adds I9-I16 and the bake.
##
## Loaded by preload path, never by class_name (ADR-0005 NV-7). The kk_* schema is read only through
## TrackSchema (src/pipeline/track_schema.json): key lists, value types, patterns and enums are never
## restated here (story 038 note (c), tools/core_greps.sh). The single keys and values a rule names (the
## track empty, kk_closed of a main route, ...) are the constants below.
##
## Every check runs. Each gives one verdict, the worst of its lines: FAIL > NOT_ASSESSED > WARN > PASS.
## NOT_ASSESSED (a missing input) refuses the file like a FAIL (ADR-0005 section 5).
## [codeblock]
## const Checks = preload("res://src/pipeline/track_checks.gd")
## var ctx: Dictionary = {"schema": schema, "limits": limits, "surfaces": PackedStringArray(["road"]),
##         "walls": PackedStringArray(["standard"]), "source_file": "res://assets/tracks/core/castle/castle.glb"}
## var report: Dictionary = Checks.run(scene_root, ctx)
## for line: String in report["lines"]: print(line)   # ends with "TRACK_IMPORT RESULT PASS|FAIL ..."
## if report["refused"]: return null
## [/codeblock]
## Nodes are visited sorted by their path from the root, never in tree order. Mesh triangles come from
## surface_get_arrays() (never Mesh.get_faces(), which loses the surface), through the node's global
## transform, in index order.

const _Schema = preload("res://src/pipeline/track_schema.gd")
const _Limits = preload("res://src/pipeline/track_import_limits.gd")

## Verdicts, ranked FAIL > NOT_ASSESSED > WARN > PASS.
const PASS: String = "PASS"
const WARN: String = "WARN"
const NOT_ASSESSED: String = "NOT_ASSESSED"
const FAIL: String = "FAIL"
## Prefix of every printed line (ADR-0005 section 4).
const PREFIX: String = "TRACK_IMPORT"
## The checks of this file in run order, id -> name (ADR-0005 section 5).
const CHECKS: Dictionary = {
	"I1": "Origin", "I2": "Schema", "I3": "Fields", "I4": "Bounds",
	"I5": "Ids known", "I6": "Collision transforms", "I7": "Pose empties", "I8": "Ground winding",
}
## Context keys of run() and the check functions.
const CTX_SCHEMA: String = "schema"
const CTX_LIMITS: String = "limits"
const CTX_SURFACES: String = "surfaces"
const CTX_WALLS: String = "walls"
const CTX_SOURCE: String = "source_file"
## I4: ADR-0001 section 1's world bound (a constant, not a tunable; ADR-0005 section 5).
const WORLD_BOUND_M: float = 2000.0
## Most lines printed per verdict per check; the rest are counted in one "... and N more" line.
const MAX_LINES: int = 20
## I8: how many down-facing triangle centres the FAIL line lists (ADR-0005 I8).
const FIRST_CENTRES: int = 5

## The keys and values the rules name (each read from the scene, defined in the schema).
const KEY_LAYER: String = "kk_layer"
const KEY_TYPE: String = "kk_type"
const KEY_SCHEMA: String = "kk_schema"
const KEY_TRACK_ID: String = "kk_track_id"
const KEY_SURFACE: String = "kk_surface"
const KEY_ROUTE: String = "kk_route"
const KEY_ROUTE_KIND: String = "kk_route_kind"
const KEY_INDEX: String = "kk_index"
const KEY_CLOSED: String = "kk_closed"
const KEY_KEYS: String = "kk_keys"
const TYPE_TRACK: String = "track"
const TYPE_PROBE: String = "probe"
const TYPE_MOVER: String = "mover"
const TYPE_ROUTE_POINT: String = "route_point"
const TYPE_ROUTE_HEADER: String = "route_header"
const LAYER_GROUND: String = "ground"
const LAYER_WALLS: String = "walls"
const LAYER_COURSE: String = "course"
const ROUTE_MAIN: String = "main"
## The schema pattern of collision material names, and the prefix of each collision layer (ADR-0005 section 2).
const PATTERN_MATERIAL: String = "material"
const PREFIX_SURFACE: String = "surf_"
const PREFIX_WALL: String = "wall_"


## Runs I1-I8 on [param root] with the inputs in [param ctx] (CTX_* keys: schema Dictionary, limits
## TrackImportLimits, surfaces and walls PackedStringArray of registered names, source_file res:// path; a
## missing or unusable input makes the checks that need it NOT_ASSESSED). Returns {lines: PackedStringArray
## (every check's lines, then the RESULT line), refused: bool (any FAIL or NOT_ASSESSED), verdicts:
## Dictionary id -> verdict, counts: Dictionary verdict -> number of lines of that verdict}. Pure.
static func run(root: Node, ctx: Dictionary) -> Dictionary:
	var results: Dictionary = {
		"I1": check_i1_origin(root, ctx), "I2": check_i2_schema(root, ctx), "I3": check_i3_fields(root, ctx),
		"I4": check_i4_bounds(root, ctx), "I5": check_i5_ids_known(root, ctx),
		"I6": check_i6_collision_transforms(root, ctx), "I7": check_i7_pose_empties(root, ctx),
		"I8": check_i8_ground_winding(root, ctx),
	}
	var lines: PackedStringArray = PackedStringArray()
	var verdicts: Dictionary = {}
	var counts: Dictionary = {FAIL: 0, NOT_ASSESSED: 0, WARN: 0}
	for id: String in CHECKS:
		var r: Dictionary = results[id]
		verdicts[id] = verdict(r)
		lines.append_array(format_lines(id, r))
		for v: String in counts:
			counts[v] += (r[v] as PackedStringArray).size()
	var refused: bool = counts[FAIL] > 0 or counts[NOT_ASSESSED] > 0
	lines.append("%s RESULT %s %d fail, %d not assessed, %d warn" % [PREFIX, FAIL if refused else PASS,
			counts[FAIL], counts[NOT_ASSESSED], counts[WARN]])
	return {"lines": lines, "refused": refused, "verdicts": verdicts, "counts": counts}


## The verdict of one check result: the worst verdict that has a line, else PASS.
static func verdict(r: Dictionary) -> String:
	for v: String in [FAIL, NOT_ASSESSED, WARN]:
		if not (r[v] as PackedStringArray).is_empty():
			return v
	return PASS


## The printed lines of check [param id]: "TRACK_IMPORT <verdict> <id> <name>: <reason>", at most MAX_LINES
## per verdict plus a count of the rest; one PASS line when the check has no other line.
static func format_lines(id: String, r: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var head: String = "%s %%s %s %s: %%s" % [PREFIX, id, CHECKS[id]]
	for v: String in [FAIL, NOT_ASSESSED, WARN]:
		var msgs: PackedStringArray = r[v]
		for i: int in mini(msgs.size(), MAX_LINES):
			out.append(head % [v, msgs[i]])
		if msgs.size() > MAX_LINES:
			out.append(head % [v, "... and %d more" % (msgs.size() - MAX_LINES)])
	if out.is_empty():
		out.append(head % [PASS, r[PASS]])
	return out


# --- I1 Origin ------------------------------------------------------------------------------------------

## I1: every node under the root carries a kk_layer that is one of the schema's layers and agrees with its
## contents: ground and walls nodes are meshes, course nodes are plain empties (Node3D), visual nodes are
## Node3D. NOT_ASSESSED without a usable schema or with no node under the root.
static func check_i1_origin(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = new_result()
	var why: String = schema_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var layers: Array = ctx[CTX_SCHEMA]["layers"]
	var nodes: Array[Node] = nodes_of(root)
	if nodes.is_empty():
		return _na(r, "the scene has no node under its root")
	for n: Node in nodes:
		var e: Variant = n.get_meta("extras") if n.has_meta("extras") else null
		if not (e is Dictionary) or not (e as Dictionary).has(KEY_LAYER):
			r[FAIL].append("%s has no %s (not exported by tools/blender/export_track.py)" % [node_name(root, n), KEY_LAYER])
			continue
		var layer: Variant = e[KEY_LAYER]
		if not (layer is String) or not layers.has(layer):
			r[FAIL].append("%s has %s %s (must be one of %s)" % [node_name(root, n), KEY_LAYER, str(layer), ", ".join(layers)])
			continue
		var problem: String = _content_problem(n, layer)
		if not problem.is_empty():
			r[FAIL].append("%s has %s %s but %s" % [node_name(root, n), KEY_LAYER, layer, problem])
	r[PASS] = "%d nodes carry a %s that matches their contents" % [nodes.size(), KEY_LAYER]
	return r


## Why node [param n] cannot be in [param layer], or "".
static func _content_problem(n: Node, layer: String) -> String:
	if layer == LAYER_GROUND or layer == LAYER_WALLS:
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null:
			return "is a %s without a mesh (must be a mesh)" % n.get_class()
		return ""
	if layer == LAYER_COURSE:
		if n.get_class() != "Node3D":
			return "is a %s (must be an empty)" % n.get_class()
		return ""
	if not (n is Node3D):
		return "is a %s (must be a Node3D)" % n.get_class()
	return ""


# --- I2 Schema ------------------------------------------------------------------------------------------

## I2: each track empty's kk_schema equals the schema's SCHEMA (the message names the newer side) and its
## kk_track_id equals the folder of the source file (<root>/<id>/<id>.glb, ADR-0005 section 1).
## NOT_ASSESSED without a usable schema, without a track empty, without a numeric kk_schema or string
## kk_track_id (I3 names them), or without a source file path.
static func check_i2_schema(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = new_result()
	var why: String = schema_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var expected: int = int(ctx[CTX_SCHEMA]["schema"])
	var source: String = str(ctx.get(CTX_SOURCE, ""))
	var folder: String = source.get_base_dir().get_file()
	var tracks: Array[Node] = course_nodes_of_type(root, TYPE_TRACK)
	if tracks.is_empty():
		return _na(r, "no %s empty (%s = %s) to read %s and %s from" % [TYPE_TRACK, KEY_TYPE, TYPE_TRACK, KEY_SCHEMA, KEY_TRACK_ID])
	for t: Node in tracks:
		var e: Dictionary = extras_of(t)
		var name: String = node_name(root, t)
		var s: Variant = e.get(KEY_SCHEMA)
		if not is_number(s) or not is_finite(float(s)):
			r[NOT_ASSESSED].append("%s %s is %s, not a number (I3 names it)" % [name, KEY_SCHEMA, str(s)])
		elif float(s) > float(expected):
			r[FAIL].append("%s %s %s is newer than the importer's SCHEMA %d: update the game's importer" % [name, KEY_SCHEMA, str(s), expected])
		elif float(s) < float(expected):
			r[FAIL].append("%s %s %s is older than the importer's SCHEMA %d (the importer is newer): re-export with tools/blender/export_track.py" % [name, KEY_SCHEMA, str(s), expected])
		var id: Variant = e.get(KEY_TRACK_ID)
		if not (id is String):
			r[NOT_ASSESSED].append("%s %s is %s, not a string (I3 names it)" % [name, KEY_TRACK_ID, str(id)])
		elif folder.is_empty():
			r[NOT_ASSESSED].append("no source file path, so the folder %s must equal is unknown" % KEY_TRACK_ID)
		elif id != folder:
			r[FAIL].append("%s %s '%s' differs from its folder name '%s' (the file is <root>/<id>/<id>.glb)" % [name, KEY_TRACK_ID, id, folder])
	r[PASS] = "%s %d, %s '%s' equals the folder" % [KEY_SCHEMA, expected, KEY_TRACK_ID, folder]
	return r


# --- I3 Fields ------------------------------------------------------------------------------------------

## I3: every kk_* rule of the schema (ADR-0005 section 2): a course node has a known kk_type; every kk_ key
## is known for its node (only kk_layer outside course); required keys and the required keys of its shape
## are present; every value has its value type (an int integral within int_integral_tol); every value with
## a schema pattern matches it whole. Routes (story 038 note (b), key presence, never defaults): header
## fields sit on a route's first point or on one route_header, never on both, on two headers or on a later
## point; a main route is closed (kk_closed present and true). NOT_ASSESSED without a usable schema or
## limits, or with no course node.
static func check_i3_fields(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = new_result()
	var why: String = schema_problem(ctx) + limits_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var schema: Dictionary = ctx[CTX_SCHEMA]
	var tol: float = (ctx[CTX_LIMITS] as _Limits).int_integral_tol
	var common: Dictionary = schema["common_keys"]
	var course: Array[Node] = []
	for n: Node in nodes_of(root):
		var e: Dictionary = extras_of(n)
		if e.get(KEY_LAYER) == LAYER_COURSE:
			course.append(n)
		elif e.has(KEY_LAYER):
			for key: Variant in e:
				if str(key).begins_with("kk_") and str(key) != KEY_LAYER:
					r[FAIL].append("%s has unknown key %s (outside %s only %s is allowed)" % [node_name(root, n), str(key), LAYER_COURSE, KEY_LAYER])
	if course.is_empty():
		return _na(r, "no %s node to check" % LAYER_COURSE)
	for n: Node in course:
		_node_field_problems(r, node_name(root, n), extras_of(n), schema, common, tol)
	_route_problems(r, root, course, schema)
	r[PASS] = "%d %s nodes match the schema" % [course.size(), LAYER_COURSE]
	return r


static func _node_field_problems(r: Dictionary, name: String, e: Dictionary, schema: Dictionary, common: Dictionary, tol: float) -> void:
	var types: Dictionary = schema["types"]
	var kk_type: Variant = e.get(KEY_TYPE)
	if not (kk_type is String) or not types.has(kk_type):
		r[FAIL].append("%s has unknown %s %s (known: %s)" % [name, KEY_TYPE, str(kk_type), ", ".join(types.keys())])
		return
	var t: Dictionary = types[kk_type]
	var allowed: Dictionary = common.duplicate()
	for group: String in _Schema.KEY_GROUPS:
		allowed.merge(t.get(group, {}))
	for key: Variant in e:
		var k: String = str(key)
		if not k.begins_with("kk_"):
			continue
		if not allowed.has(k):
			r[FAIL].append("%s (%s) has unknown key %s" % [name, kk_type, k])
			continue
		var problem: String = value_problem(e[key], str(allowed[k]), tol)
		if not problem.is_empty():
			r[FAIL].append("%s (%s) %s is %s (%s)" % [name, kk_type, k, _show(e[key]), problem])
		elif schema["patterns"].has(k) and not _Schema.full_match(schema["patterns"][k], e[key]):
			r[FAIL].append("%s (%s) %s '%s' does not match %s" % [name, kk_type, k, e[key], schema["patterns"][k]])
	var required: Array = (t["required"] as Dictionary).keys()
	if t.has("shape_key"):
		var shape: Variant = e.get(t["shape_key"], t.get("defaults", {}).get(t["shape_key"]))
		if shape is String and (t["required_by_shape"] as Dictionary).has(shape):
			required.append_array(t["required_by_shape"][shape])
	for key: Variant in required:
		if not e.has(key):
			r[FAIL].append("%s (%s) lacks required key %s" % [name, kk_type, str(key)])


## Why [param v] does not have schema value type [param value_type] (int within [param tol]), or "".
static func value_problem(v: Variant, value_type: String, tol: float) -> String:
	match value_type:
		"bool":
			return "" if v is bool else "must be a bool"
		"float":
			return "" if is_number(v) and is_finite(float(v)) else "must be a finite number"
		"int":
			if not is_number(v) or not is_finite(float(v)):
				return "must be an integer"
			return "" if absf(float(v) - roundf(float(v))) <= tol else "must be an integer (off by more than %s)" % tol
		"string":
			return "" if v is String else "must be a string"
		"int_list":
			if not (v is String):
				return "must be a string of comma-separated integers"
			for part: String in (v as String).split(","):
				if not part.strip_edges().is_valid_int():
					return "must be a string of comma-separated integers"
			return ""
	return "has unknown value type %s" % value_type


## Note (b): header fields by key presence. A route's header fields are the schema's route_header optional
## keys; they may sit on its first point (kk_index 0) or on one route_header, never on both, on two
## headers, or on a later point. A main route must carry kk_closed = true (an absent key is not closed).
static func _route_problems(r: Dictionary, root: Node, course: Array[Node], schema: Dictionary) -> void:
	var header_keys: Array = (schema["types"][TYPE_ROUTE_HEADER]["optional"] as Dictionary).keys()
	var routes: Dictionary = {}
	for n: Node in course:
		var e: Dictionary = extras_of(n)
		var kk_type: Variant = e.get(KEY_TYPE)
		var route: Variant = e.get(KEY_ROUTE)
		if not (route is String) or (kk_type != TYPE_ROUTE_POINT and kk_type != TYPE_ROUTE_HEADER):
			continue
		if not routes.has(route):
			routes[route] = {"carriers": PackedStringArray(), "main": false, "closed": null}
		var info: Dictionary = routes[route]
		var present: PackedStringArray = PackedStringArray()
		for key: Variant in header_keys:
			if e.has(key):
				present.append(str(key))
		if kk_type == TYPE_ROUTE_POINT and e.get(KEY_ROUTE_KIND) == ROUTE_MAIN:
			info["main"] = true
		if present.is_empty():
			continue
		if kk_type == TYPE_ROUTE_POINT and not (is_number(e.get(KEY_INDEX)) and float(e[KEY_INDEX]) == 0.0):
			r[FAIL].append("%s carries route header fields %s but is not the first point of route %s (%s %s)" % [
					node_name(root, n), ", ".join(present), route, KEY_INDEX, str(e.get(KEY_INDEX))])
			continue
		info["carriers"].append(node_name(root, n))
		if e.has(KEY_CLOSED):
			info["closed"] = e[KEY_CLOSED]
	for route: Variant in routes:
		var info: Dictionary = routes[route]
		var carriers: PackedStringArray = info["carriers"]
		if carriers.size() > 1:
			r[FAIL].append("route %s has header fields on more than one node: %s (one place only: its first point or a %s)" % [
					route, ", ".join(carriers), TYPE_ROUTE_HEADER])
		if info["main"] and not (info["closed"] is bool and info["closed"]):
			r[FAIL].append("route %s is a %s route without %s = true (%s; a main route must be closed)" % [
					route, ROUTE_MAIN, KEY_CLOSED, "absent" if info["closed"] == null else "it is %s" % str(info["closed"])])


# --- I4 Bounds ------------------------------------------------------------------------------------------

## I4: no vertex (any layer) and no node origin beyond WORLD_BOUND_M on any axis (ADR-0001 section 1), and
## the collision extent (largest axis of the Ground + Walls vertex bounds) is at least min_extent_m (a
## centimetre export is caught). Positions are printed in Blender coordinates. Nothing is ever rescaled.
## NOT_ASSESSED without usable limits or without a Ground or Walls vertex.
static func check_i4_bounds(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = new_result()
	var why: String = limits_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var min_extent: float = (ctx[CTX_LIMITS] as _Limits).min_extent_m
	var box: AABB = AABB()
	var has_box: bool = false
	var count: int = 0
	for n: Node in nodes_of(root):
		if not (n is Node3D):
			continue
		var xf: Transform3D = global_xform(root, n)
		count += 1
		if _outside(xf.origin):
			r[FAIL].append("%s origin %s (Blender) is beyond +-%d m" % [node_name(root, n), _blender(xf.origin), int(WORLD_BOUND_M)])
		var verts: PackedVector3Array = _global_vertices(root, n)
		var outside: int = 0
		var first: Vector3 = Vector3.ZERO
		for p: Vector3 in verts:
			if _outside(p):
				if outside == 0:
					first = p
				outside += 1
		if outside > 0:
			r[FAIL].append("%s has %d vertices beyond +-%d m, the first at %s (Blender)" % [node_name(root, n), outside, int(WORLD_BOUND_M), _blender(first)])
		var layer: Variant = extras_of(n).get(KEY_LAYER)
		if (layer == LAYER_GROUND or layer == LAYER_WALLS) and not verts.is_empty():
			var b: AABB = AABB(verts[0], Vector3.ZERO)
			for p: Vector3 in verts:
				b = b.expand(p)
			box = b if not has_box else box.merge(b)
			has_box = true
	if not has_box:
		r[NOT_ASSESSED].append("no %s or %s vertex, so the collision extent is unknown" % [LAYER_GROUND, LAYER_WALLS])
	elif box.get_longest_axis_size() < min_extent:
		r[FAIL].append("the collision extent is %.4f m, under min_extent_m %s (exported in centimetres?)" % [box.get_longest_axis_size(), min_extent])
	r[PASS] = "%d nodes and their vertices within +-%d m; collision extent %.1f m" % [count, int(WORLD_BOUND_M), box.get_longest_axis_size()]
	return r


static func _outside(p: Vector3) -> bool:
	return absf(p.x) > WORLD_BOUND_M or absf(p.y) > WORLD_BOUND_M or absf(p.z) > WORLD_BOUND_M or not p.is_finite()


# --- I5 Ids known ---------------------------------------------------------------------------------------

## I5: every Ground surface material is surf_<name> and every Walls one wall_<name> (whole match of the
## schema's material pattern, no Blender .NNN suffix, the right prefix for the layer) with <name> in the
## SurfaceSet / WallAttrSet; the probe's kk_surface is a registered surface; every value of a key the schema
## gives an enum is one of it. NOT_ASSESSED without a usable schema, without either registry, or with
## nothing to check.
static func check_i5_ids_known(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = new_result()
	var why: String = schema_problem(ctx) + registry_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var schema: Dictionary = ctx[CTX_SCHEMA]
	var surfaces: PackedStringArray = ctx[CTX_SURFACES]
	var walls: PackedStringArray = ctx[CTX_WALLS]
	var pattern: String = schema["patterns"][PATTERN_MATERIAL]
	var checked: int = 0
	for n: Node in nodes_of(root):
		var e: Dictionary = extras_of(n)
		var layer: Variant = e.get(KEY_LAYER)
		var mi: MeshInstance3D = n as MeshInstance3D
		if (layer == LAYER_GROUND or layer == LAYER_WALLS) and mi != null and mi.mesh != null:
			var prefix: String = PREFIX_SURFACE if layer == LAYER_GROUND else PREFIX_WALL
			var known: PackedStringArray = surfaces if layer == LAYER_GROUND else walls
			for s: int in mi.mesh.get_surface_count():
				checked += 1
				var problem: String = _material_problem(mi.mesh.surface_get_material(s), prefix, pattern, known)
				if not problem.is_empty():
					r[FAIL].append("%s surface %d %s" % [node_name(root, n), s, problem])
		if layer != LAYER_COURSE:
			continue
		if e.get(KEY_TYPE) == TYPE_PROBE and e.get(KEY_SURFACE) is String:
			checked += 1
			if not surfaces.has(e[KEY_SURFACE]):
				r[FAIL].append("%s %s '%s' is not a SurfaceSet kind" % [node_name(root, n), KEY_SURFACE, e[KEY_SURFACE]])
		for key: Variant in schema["enums"]:
			if e.get(key) is String:
				checked += 1
				if not (schema["enums"][key] as Array).has(e[key]):
					r[FAIL].append("%s %s '%s' is not one of %s" % [node_name(root, n), str(key), e[key], ", ".join(schema["enums"][key])])
	if checked == 0:
		return _na(r, "no collision material and no id field to check")
	r[PASS] = "%d ids known" % checked
	return r


## Why [param mat] cannot be a collision material with [param prefix], or "".
static func _material_problem(mat: Material, prefix: String, pattern: String, known: PackedStringArray) -> String:
	if mat == null:
		return "has no material (needs %s<name>)" % prefix
	var m: String = mat.resource_name
	if not _Schema.full_match(pattern, m):
		return "material '%s' does not match %s (a Blender .NNN suffix fails)" % [m, pattern]
	if not m.begins_with(prefix):
		return "material '%s' is in the wrong layer (this layer takes %s<name>)" % [m, prefix]
	if not known.has(m.trim_prefix(prefix)):
		return "material '%s': '%s' is not registered (%s)" % [m, m.trim_prefix(prefix),
				"SurfaceSet" if prefix == PREFIX_SURFACE else "WallAttrSet"]
	return ""


# --- I6 Collision transforms ----------------------------------------------------------------------------

## I6: every Ground and Walls node's global transform is identity within identity_tol per component.
## NOT_ASSESSED without usable limits or without a Ground or Walls node.
static func check_i6_collision_transforms(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = new_result()
	var why: String = limits_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var tol: float = (ctx[CTX_LIMITS] as _Limits).identity_tol
	var count: int = 0
	for n: Node in nodes_of(root):
		var layer: Variant = extras_of(n).get(KEY_LAYER)
		if not (n is Node3D) or (layer != LAYER_GROUND and layer != LAYER_WALLS):
			continue
		count += 1
		var err: float = off_identity(global_xform(root, n))
		if err > tol:
			r[FAIL].append("%s (%s) transform is off identity by %s > %s (apply all transforms in Blender)" % [node_name(root, n), layer, err, tol])
	if count == 0:
		return _na(r, "no %s or %s node" % [LAYER_GROUND, LAYER_WALLS])
	r[PASS] = "%d collision nodes at identity" % count
	return r


## The largest per-component difference of [param t] from identity (basis and origin).
static func off_identity(t: Transform3D) -> float:
	var err: float = 0.0
	for c: int in 3:
		var d: Vector3 = t.basis[c] - Basis.IDENTITY[c]
		err = maxf(err, maxf(absf(d.x), maxf(absf(d.y), absf(d.z))))
	return maxf(err, maxf(absf(t.origin.x), maxf(absf(t.origin.y), absf(t.origin.z))))


# --- I7 Pose empties ------------------------------------------------------------------------------------

## I7: every course empty (mover empties included) has a global basis that is a rotation: each column of
## length 1 and each pair orthogonal within pose_scale_tol, determinant positive. A mover's baked kk_keys
## bases too: each key's quaternion is unit within pose_scale_tol (a key that does not parse is
## NOT_ASSESSED here; I13 names its format). NOT_ASSESSED without usable limits or without a course empty.
static func check_i7_pose_empties(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = new_result()
	var why: String = limits_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var tol: float = (ctx[CTX_LIMITS] as _Limits).pose_scale_tol
	var count: int = 0
	for n: Node in nodes_of(root):
		var e: Dictionary = extras_of(n)
		if e.get(KEY_LAYER) != LAYER_COURSE or n.get_class() != "Node3D":
			continue
		count += 1
		var problem: String = basis_problem(global_xform(root, n).basis, tol)
		if not problem.is_empty():
			r[FAIL].append("%s basis %s" % [node_name(root, n), problem])
		if e.get(KEY_TYPE) == TYPE_MOVER and e.get(KEY_KEYS) is String:
			_key_basis_problems(r, node_name(root, n), e[KEY_KEYS], tol)
	if count == 0:
		return _na(r, "no %s empty" % LAYER_COURSE)
	r[PASS] = "%d pose empties are rotations with scale 1" % count
	return r


## Why [param b] is not a rotation within [param tol] (column lengths 1, columns orthogonal, det > 0), or "".
static func basis_problem(b: Basis, tol: float) -> String:
	for c: int in 3:
		if absf(b[c].length() - 1.0) > tol:
			return "has scale %.6f on axis %d (|s - 1| > %s; pose empties keep scale 1)" % [b[c].length(), c, tol]
	for pair: Vector2i in [Vector2i(0, 1), Vector2i(0, 2), Vector2i(1, 2)]:
		if absf(b[pair.x].dot(b[pair.y])) > tol:
			return "is not orthonormal (axes %d and %d dot %.6f > %s)" % [pair.x, pair.y, b[pair.x].dot(b[pair.y]), tol]
	if b.determinant() <= 0.0:
		return "is a reflection (determinant %.6f)" % b.determinant()
	return ""


## Each kk_keys record "t,px,py,pz,qx,qy,qz,qw" of a mover: its quaternion is unit within tol.
static func _key_basis_problems(r: Dictionary, name: String, keys: String, tol: float) -> void:
	var records: PackedStringArray = keys.split(";", false)
	for i: int in records.size():
		var f: PackedFloat64Array = records[i].split_floats(",", false)
		if f.size() != 8:
			r[NOT_ASSESSED].append("%s %s record %d has %d numbers, not 8, so its basis is not read (I13 names the format)" % [name, KEY_KEYS, i, f.size()])
			return
		var q: Quaternion = Quaternion(f[4], f[5], f[6], f[7])
		if absf(q.length() - 1.0) > tol:
			r[FAIL].append("%s %s record %d (t = %s) quaternion length %.6f is not 1 (|q| - 1 > %s; the key basis is not a rotation)" % [name, KEY_KEYS, i, f[0], q.length(), tol])
			return


# --- I8 Ground winding ----------------------------------------------------------------------------------

## I8: every ground triangle faces up (normal.y > 0, Godot's clockwise front face: normal = (c - a) x (b - a)).
## FAIL lists the count and the first FIRST_CENTRES centres in Blender coordinates. A triangle with an area
## under degenerate_area_m2 is a WARN (Jolt drops it) and is not tested for winding. A ground surface that
## is not triangles, or an index count that is not a multiple of 3, FAILs. NOT_ASSESSED without usable
## limits or without a ground triangle.
static func check_i8_ground_winding(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = new_result()
	var why: String = limits_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var min_area: float = (ctx[CTX_LIMITS] as _Limits).degenerate_area_m2
	var tris: int = 0
	var down: int = 0
	var degenerate: int = 0
	var centres: PackedStringArray = PackedStringArray()
	for n: Node in nodes_of(root):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null or extras_of(n).get(KEY_LAYER) != LAYER_GROUND:
			continue
		var xf: Transform3D = global_xform(root, n)
		for s: int in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				r[FAIL].append("%s surface %d is not triangles (primitive %d)" % [node_name(root, n), s, mi.mesh.surface_get_primitive_type(s)])
				continue
			var tri: PackedVector3Array = surface_triangles(mi.mesh, s, xf)
			if tri.size() % 3 != 0:
				r[FAIL].append("%s surface %d has an index count that is not a multiple of 3" % [node_name(root, n), s])
				continue
			for i: int in range(0, tri.size(), 3):
				tris += 1
				var nrm: Vector3 = (tri[i + 2] - tri[i]).cross(tri[i + 1] - tri[i])
				if nrm.length() * 0.5 < min_area:
					degenerate += 1
				elif nrm.normalized().y <= 0.0:
					down += 1
					if centres.size() < FIRST_CENTRES:
						centres.append(_blender((tri[i] + tri[i + 1] + tri[i + 2]) / 3.0))
	if down > 0:
		r[FAIL].append("%d ground triangles face down or sideways (normal.y <= 0; rays from above miss them); first centres (Blender): %s" % [down, ", ".join(centres)])
	if degenerate > 0:
		r[WARN].append("%d degenerate ground triangles (area < %s m^2); Jolt drops them" % [degenerate, min_area])
	if tris == 0 and r[FAIL].is_empty():
		return _na(r, "no %s triangle" % LAYER_GROUND)
	r[PASS] = "%d ground triangles face up" % tris
	return r


## The triangles of surface [param s] of [param mesh] through [param xf], three vertices each, in index
## order (sequential when the surface has no index array). surface_get_arrays only, never get_faces().
static func surface_triangles(mesh: Mesh, s: int, xf: Transform3D) -> PackedVector3Array:
	var arrays: Array = mesh.surface_get_arrays(s)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var out: PackedVector3Array = PackedVector3Array()
	if arrays[Mesh.ARRAY_INDEX] == null or (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
		for v: Vector3 in verts:
			out.append(xf * v)
		return out
	for i: int in arrays[Mesh.ARRAY_INDEX]:
		out.append(xf * verts[i])
	return out


# --- inputs and helpers -----------------------------------------------------------------------------------

## A result with no line: verdict -> PackedStringArray of messages, PASS -> its observation.
static func new_result() -> Dictionary:
	return {FAIL: PackedStringArray(), NOT_ASSESSED: PackedStringArray(), WARN: PackedStringArray(), PASS: ""}


static func _na(r: Dictionary, why: String) -> Dictionary:
	r[NOT_ASSESSED].append(why)
	return r


## Why the context's schema is unusable, or "".
static func schema_problem(ctx: Dictionary) -> String:
	var schema: Variant = ctx.get(CTX_SCHEMA)
	if not (schema is Dictionary) or (schema as Dictionary).is_empty():
		return "no schema (src/pipeline/track_schema.json did not load)"
	var problems: PackedStringArray = _Schema.problems(schema)
	if not problems.is_empty():
		return "the schema is unusable: %s" % problems[0]
	return ""


## Why the context's limits are unusable, or "".
static func limits_problem(ctx: Dictionary) -> String:
	var limits: _Limits = ctx.get(CTX_LIMITS) as _Limits
	if limits == null:
		return "no TrackImportLimits (assets/data/core/track_import_limits.tres did not load)"
	var problems: PackedStringArray = limits.validate()
	if not problems.is_empty():
		return "the limits are unusable: %s" % problems[0]
	return ""


## Why the context's registries are unusable, or "".
static func registry_problem(ctx: Dictionary) -> String:
	for key: String in [CTX_SURFACES, CTX_WALLS]:
		var names: Variant = ctx.get(key)
		if not (names is PackedStringArray) or (names as PackedStringArray).is_empty():
			return "no %s registry names (the SurfaceSet or WallAttrSet did not load)" % key
	return ""


## Every node under [param root] (root excluded, owned or not), sorted by its path from the root.
static func nodes_of(root: Node) -> Array[Node]:
	var out: Array[Node] = []
	if root == null:
		return out
	out.assign(root.find_children("*", "", true, false))
	out.sort_custom(func(a: Node, b: Node) -> bool: return String(root.get_path_to(a)) < String(root.get_path_to(b)))
	return out


## The course nodes of kk_type [param kk_type], sorted by path.
static func course_nodes_of_type(root: Node, kk_type: String) -> Array[Node]:
	var out: Array[Node] = []
	for n: Node in nodes_of(root):
		var e: Dictionary = extras_of(n)
		if e.get(KEY_LAYER) == LAYER_COURSE and e.get(KEY_TYPE) == kk_type:
			out.append(n)
	return out


## The glTF extras of [param n] (meta "extras"); {} when absent or not a Dictionary.
static func extras_of(n: Node) -> Dictionary:
	var e: Variant = n.get_meta("extras") if n.has_meta("extras") else null
	return e if e is Dictionary else {}


## The node's path from the root, for messages.
static func node_name(root: Node, n: Node) -> String:
	return String(root.get_path_to(n))


## The transform of [param n] relative to the world of [param root] (root's own transform included).
static func global_xform(root: Node, n: Node) -> Transform3D:
	var t: Transform3D = Transform3D.IDENTITY
	var cur: Node = n
	while cur != null:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		if cur == root:
			break
		cur = cur.get_parent()
	return t


## The global vertex positions of a mesh node's surfaces; empty for other nodes.
static func _global_vertices(root: Node, n: Node) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var mi: MeshInstance3D = n as MeshInstance3D
	if mi == null or mi.mesh == null:
		return out
	var xf: Transform3D = global_xform(root, n)
	for s: int in mi.mesh.get_surface_count():
		for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			out.append(xf * v)
	return out


## True for an int or float that is not a bool.
static func is_number(v: Variant) -> bool:
	return (v is float or v is int) and not (v is bool)


## A Godot position in Blender coordinates: Godot (x, y, z) is Blender (x, -z, y) (ADR-0005 section 2).
static func _blender(p: Vector3) -> String:
	return "(%.3f, %.3f, %.3f)" % [p.x, -p.z, p.y]


static func _show(v: Variant) -> String:
	return "'%s'" % v if v is String else str(v)
