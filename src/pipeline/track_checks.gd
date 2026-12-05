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
## NOT_ASSESSED (a missing input) refuses the file like a FAIL (ADR-0005 section 5). A non-finite number
## (NaN, inf) in a transform, a vertex or a key fails closed: it FAILs, it never passes a comparison.
## Every printed message has its control characters escaped, so no scene text can forge a line.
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
## The verdicts that carry message lines, worst first.
const RANKED: PackedStringArray = [FAIL, NOT_ASSESSED, WARN]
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
## Result key of a check whose printed lines are already formatted (summarize prints them as they are).
const LINES: String = "lines"
## Most lines printed per verdict per check; the rest are counted in one "... and N more" line.
const MAX_LINES: int = 20
## I8: how many down-facing triangle centres the FAIL line lists (ADR-0005 I8).
const FIRST_CENTRES: int = 5
## kk_keys: numbers per record, t,px,py,pz,qx,qy,qz,qw (ADR-0005 section 2, Movers). Format, not tuning.
const KEY_RECORD_SIZE: int = 8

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
## (every check's lines, then exactly one RESULT line, last), refused: bool (any FAIL or NOT_ASSESSED),
## verdicts: Dictionary id -> verdict, counts: Dictionary verdict -> number of messages}. Pure.
static func run(root: Node, ctx: Dictionary) -> Dictionary:
	var results: Dictionary = {
		"I1": check_i1_origin(root, ctx), "I2": check_i2_schema(root, ctx), "I3": check_i3_fields(root, ctx),
		"I4": check_i4_bounds(root, ctx), "I5": check_i5_ids_known(root, ctx),
		"I6": check_i6_collision_transforms(root, ctx), "I7": check_i7_pose_empties(root, ctx),
		"I8": check_i8_ground_winding(root, ctx),
	}
	return summarize(results, CHECKS)


## The report of [param results] (id -> check result) in the order of [param order] (id -> name; story 039
## passes I1-I16): every check's lines, then exactly one RESULT line, last. Returns {lines, refused,
## verdicts, counts} as run() describes. A result carrying LINES prints those lines instead of formatted
## ones (I15 prints one line per CourseBuilder line); its messages still count. Pure.
static func summarize(results: Dictionary, order: Dictionary) -> Dictionary:
	var lines: PackedStringArray = PackedStringArray()
	var verdicts: Dictionary = {}
	var counts: Dictionary = {FAIL: 0, NOT_ASSESSED: 0, WARN: 0}
	for id: String in order:
		var r: Dictionary = results[id]
		verdicts[id] = verdict(r)
		lines.append_array(r[LINES] if r.has(LINES) else format_lines(id, r, order[id]))
		for v: String in RANKED:
			counts[v] += (r[v] as PackedStringArray).size()
	var refused: bool = counts[FAIL] > 0 or counts[NOT_ASSESSED] > 0
	lines.append(result_line(counts))
	return {"lines": lines, "refused": refused, "verdicts": verdicts, "counts": counts}


## The one "TRACK_IMPORT RESULT PASS|FAIL <n> fail, <n> not assessed, <n> warn" line of [param counts]
## (verdict -> number of messages, as summarize() gives them): FAIL when any FAIL or NOT_ASSESSED is counted.
## track_post_import.gd rebuilds it from the counts when the package does not save. Pure.
static func result_line(counts: Dictionary) -> String:
	var refused: bool = int(counts.get(FAIL, 0)) > 0 or int(counts.get(NOT_ASSESSED, 0)) > 0
	return "%s RESULT %s %d fail, %d not assessed, %d warn" % [PREFIX, FAIL if refused else PASS,
			int(counts.get(FAIL, 0)), int(counts.get(NOT_ASSESSED, 0)), int(counts.get(WARN, 0))]


## The verdict of one check result: the worst verdict that has a line (RANKED order), else PASS.
static func verdict(r: Dictionary) -> String:
	for v: String in RANKED:
		if not (r[v] as PackedStringArray).is_empty():
			return v
	return PASS


## The printed lines of check [param id]: "TRACK_IMPORT <verdict> <id> <name>: <reason>", at most MAX_LINES
## per verdict plus a count of the rest; one PASS line when the check has no other line. Every message is
## passed through printable(), so a line never holds a line break. [param check_name] defaults to CHECKS[id].
static func format_lines(id: String, r: Dictionary, check_name: String = "") -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var head: String = "%s %%s %s %s: %%s" % [PREFIX, id, check_name if not check_name.is_empty() else str(CHECKS.get(id, id))]
	for v: String in RANKED:
		var msgs: PackedStringArray = r[v]
		for i: int in mini(msgs.size(), MAX_LINES):
			out.append(head % [v, printable(msgs[i])])
		if msgs.size() > MAX_LINES:
			out.append(head % [v, "... and %d more" % (msgs.size() - MAX_LINES)])
	if out.is_empty():
		out.append(head % [PASS, printable(r[PASS])])
	return out


## [param text] with every control character (code < 32 or 127) escaped: "\n" and "\r" as backslash-n and
## backslash-r, the rest as "\xNN". Scene text (node names, kk_* strings) reaches the messages; a raw line
## break there could forge a "TRACK_IMPORT RESULT" line (story 038 review L4).
static func printable(text: String) -> String:
	var out: String = ""
	for i: int in text.length():
		var c: int = text.unicode_at(i)
		if c == 10:
			out += "\\n"
		elif c == 13:
			out += "\\r"
		elif c < 32 or c == 127:
			out += "\\x%02x" % c
		else:
			out += text[i]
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
			r[FAIL].append("%s has %s %s (must be one of %s)" % [node_name(root, n), KEY_LAYER, str(layer), ", ".join(PackedStringArray(layers))])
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
	var folder: String = str(ctx.get(CTX_SOURCE, "")).get_base_dir().get_file()
	var tracks: Array[Node] = course_nodes_of_type(root, TYPE_TRACK)
	if tracks.is_empty():
		return _na(r, "no %s empty (%s = %s) to read %s and %s from" % [TYPE_TRACK, KEY_TYPE, TYPE_TRACK, KEY_SCHEMA, KEY_TRACK_ID])
	for t: Node in tracks:
		_schema_version_problem(r, node_name(root, t), extras_of(t).get(KEY_SCHEMA), expected)
		_track_id_problem(r, node_name(root, t), extras_of(t).get(KEY_TRACK_ID), folder)
	r[PASS] = "%s %d, %s '%s' equals the folder" % [KEY_SCHEMA, expected, KEY_TRACK_ID, folder]
	return r


static func _schema_version_problem(r: Dictionary, name: String, s: Variant, expected: int) -> void:
	if not is_number(s) or not is_finite(float(s)):
		r[NOT_ASSESSED].append("%s %s is %s, not a number (I3 names it)" % [name, KEY_SCHEMA, str(s)])
	elif float(s) > float(expected):
		r[FAIL].append("%s %s %s is newer than the importer's SCHEMA %d: update the game's importer" % [name, KEY_SCHEMA, str(s), expected])
	elif float(s) < float(expected):
		r[FAIL].append("%s %s %s is older than the importer's SCHEMA %d (the importer is newer): re-export with tools/blender/export_track.py" % [name, KEY_SCHEMA, str(s), expected])


static func _track_id_problem(r: Dictionary, name: String, id: Variant, folder: String) -> void:
	if not (id is String):
		r[NOT_ASSESSED].append("%s %s is %s, not a string (I3 names it)" % [name, KEY_TRACK_ID, str(id)])
	elif folder.is_empty():
		r[NOT_ASSESSED].append("no source file path, so the folder %s must equal is unknown" % KEY_TRACK_ID)
	elif id != folder:
		r[FAIL].append("%s %s '%s' differs from its folder name '%s' (the file is <root>/<id>/<id>.glb)" % [name, KEY_TRACK_ID, id, folder])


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
	var course: Array[Node] = []
	for n: Node in nodes_of(root):
		var e: Dictionary = extras_of(n)
		if e.get(KEY_LAYER) == LAYER_COURSE:
			course.append(n)
		elif e.has(KEY_LAYER):
			_non_course_key_problems(r, node_name(root, n), e)
	if course.is_empty():
		return _na(r, "no %s node to check" % LAYER_COURSE)
	for n: Node in course:
		_node_field_problems(r, node_name(root, n), extras_of(n), schema, tol)
	_route_problems(r, _collect_routes(r, root, course, schema))
	r[PASS] = "%d %s nodes match the schema" % [course.size(), LAYER_COURSE]
	return r


## Outside course, kk_layer is the only kk_ key.
static func _non_course_key_problems(r: Dictionary, name: String, e: Dictionary) -> void:
	for key: Variant in e:
		if str(key).begins_with("kk_") and str(key) != KEY_LAYER:
			r[FAIL].append("%s has unknown key %s (outside %s only %s is allowed)" % [name, str(key), LAYER_COURSE, KEY_LAYER])


## One course node: a known kk_type, then its keys' values and its required keys.
static func _node_field_problems(r: Dictionary, name: String, e: Dictionary, schema: Dictionary, tol: float) -> void:
	var types: Dictionary = schema["types"]
	var kk_type: Variant = e.get(KEY_TYPE)
	if not (kk_type is String) or not types.has(kk_type):
		r[FAIL].append("%s has unknown %s %s (known: %s)" % [name, KEY_TYPE, str(kk_type), ", ".join(PackedStringArray(types.keys()))])
		return
	var label: String = "%s (%s)" % [name, kk_type]
	_key_value_problems(r, label, e, _allowed_keys(schema, types[kk_type]), schema["patterns"], tol)
	for key: String in _required_keys(types[kk_type], e):
		if not e.has(key):
			r[FAIL].append("%s lacks required key %s" % [label, key])


## Key -> value type of every key a node of type [param t] may carry (the common keys and its key groups).
static func _allowed_keys(schema: Dictionary, t: Dictionary) -> Dictionary:
	var allowed: Dictionary = (schema["common_keys"] as Dictionary).duplicate()
	for group: String in _Schema.KEY_GROUPS:
		allowed.merge(t.get(group, {}))
	return allowed


## The required keys of type [param t] for a node with extras [param e], with those of its shape (the shape
## key's value, else its default).
static func _required_keys(t: Dictionary, e: Dictionary) -> PackedStringArray:
	var required: PackedStringArray = PackedStringArray((t["required"] as Dictionary).keys())
	if t.has("shape_key"):
		var shape: Variant = e.get(t["shape_key"], t.get("defaults", {}).get(t["shape_key"]))
		if shape is String and (t["required_by_shape"] as Dictionary).has(shape):
			required.append_array(PackedStringArray(t["required_by_shape"][shape]))
	return required


## Every kk_ key of [param e]: known, of its value type, and matching its schema pattern if it has one.
static func _key_value_problems(r: Dictionary, label: String, e: Dictionary, allowed: Dictionary, patterns: Dictionary, tol: float) -> void:
	for key: Variant in e:
		var k: String = str(key)
		if not k.begins_with("kk_"):
			continue
		if not allowed.has(k):
			r[FAIL].append("%s has unknown key %s" % [label, k])
			continue
		var problem: String = value_problem(e[key], str(allowed[k]), tol)
		if not problem.is_empty():
			r[FAIL].append("%s %s is %s (%s)" % [label, k, _show(e[key]), problem])
		elif patterns.has(k) and not _Schema.full_match(patterns[k], e[key]):
			r[FAIL].append("%s %s '%s' does not match %s" % [label, k, e[key], patterns[k]])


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
			return "" if _is_int_list(v) else "must be a string of comma-separated integers"
	return "has unknown value type %s" % value_type


static func _is_int_list(v: Variant) -> bool:
	if not (v is String):
		return false
	for part: String in (v as String).split(","):
		if not part.strip_edges().is_valid_int():
			return false
	return true


## Note (b): the header carriers of each route, by key presence. A route's header fields are the schema's
## route_header optional keys; a route point that carries one and is not the first point (kk_index 0) FAILs
## here. Returns route id -> {carriers: PackedStringArray, main: bool, closed: Variant (null when absent)}.
static func _collect_routes(r: Dictionary, root: Node, course: Array[Node], schema: Dictionary) -> Dictionary:
	var header_keys: PackedStringArray = PackedStringArray((schema["types"][TYPE_ROUTE_HEADER]["optional"] as Dictionary).keys())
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
		if kk_type == TYPE_ROUTE_POINT and e.get(KEY_ROUTE_KIND) == ROUTE_MAIN:
			info["main"] = true
		var present: PackedStringArray = PackedStringArray()
		for key: String in header_keys:
			if e.has(key):
				present.append(key)
		if present.is_empty():
			continue
		if kk_type == TYPE_ROUTE_POINT and not (is_number(e.get(KEY_INDEX)) and float(e[KEY_INDEX]) == 0.0):
			r[FAIL].append("%s carries route header fields %s but is not the first point of route %s (%s %s)" % [
					node_name(root, n), ", ".join(present), route, KEY_INDEX, str(e.get(KEY_INDEX))])
			continue
		info["carriers"].append(node_name(root, n))
		if e.has(KEY_CLOSED):
			info["closed"] = e[KEY_CLOSED]
	return routes


## Note (b): one header carrier per route; a main route carries kk_closed = true (absent is not closed).
static func _route_problems(r: Dictionary, routes: Dictionary) -> void:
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

## I4: no vertex (any layer) and no node origin beyond WORLD_BOUND_M on any axis, and none non-finite
## (ADR-0001 section 1); the collision extent (largest axis of the Ground + Walls vertex bounds) is at least
## min_extent_m (a centimetre export is caught). Positions are printed in Blender coordinates. Nothing is
## ever rescaled. NOT_ASSESSED without usable limits or without a Ground or Walls vertex.
static func check_i4_bounds(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = new_result()
	var why: String = limits_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var collision: PackedVector3Array = PackedVector3Array()
	var count: int = 0
	for n: Node in nodes_of(root):
		if not (n is Node3D):
			continue
		count += 1
		var verts: PackedVector3Array = _global_vertices(root, n)
		_node_bound_problems(r, node_name(root, n), global_xform(root, n).origin, verts)
		var layer: Variant = extras_of(n).get(KEY_LAYER)
		if layer == LAYER_GROUND or layer == LAYER_WALLS:
			collision.append_array(verts)
	var extent: float = _extent_problem(r, collision, (ctx[CTX_LIMITS] as _Limits).min_extent_m)
	r[PASS] = "%d nodes and their vertices within +-%d m; collision extent %.1f m" % [count, int(WORLD_BOUND_M), extent]
	return r


## A FAIL for a node origin, and one for its vertices, beyond the bound (or non-finite).
static func _node_bound_problems(r: Dictionary, name: String, origin: Vector3, verts: PackedVector3Array) -> void:
	if _outside(origin):
		r[FAIL].append("%s origin %s (Blender) is beyond +-%d m or not finite" % [name, _blender(origin), int(WORLD_BOUND_M)])
	var outside: int = 0
	var first: Vector3 = Vector3.ZERO
	for p: Vector3 in verts:
		if _outside(p):
			if outside == 0:
				first = p
			outside += 1
	if outside > 0:
		r[FAIL].append("%s has %d vertices beyond +-%d m or not finite, the first at %s (Blender)" % [name, outside, int(WORLD_BOUND_M), _blender(first)])


## The longest axis of the collision vertices' bounds, with a FAIL under [param min_extent] (or non-finite),
## or a NOT_ASSESSED when there is no collision vertex.
static func _extent_problem(r: Dictionary, collision: PackedVector3Array, min_extent: float) -> float:
	if collision.is_empty():
		r[NOT_ASSESSED].append("no %s or %s vertex, so the collision extent is unknown" % [LAYER_GROUND, LAYER_WALLS])
		return 0.0
	var box: AABB = AABB(collision[0], Vector3.ZERO)
	for p: Vector3 in collision:
		box = box.expand(p)
	var size: float = box.get_longest_axis_size()
	if not (size >= min_extent):
		r[FAIL].append("the collision extent is %.4f m, under min_extent_m %s (exported in centimetres?)" % [size, min_extent])
	return size


## True beyond the bound on any axis, or non-finite.
static func _outside(p: Vector3) -> bool:
	return not (absf(p.x) <= WORLD_BOUND_M and absf(p.y) <= WORLD_BOUND_M and absf(p.z) <= WORLD_BOUND_M)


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
	var checked: int = 0
	for n: Node in nodes_of(root):
		var layer: Variant = extras_of(n).get(KEY_LAYER)
		if layer == LAYER_GROUND or layer == LAYER_WALLS:
			checked += _mesh_material_problems(r, node_name(root, n), n as MeshInstance3D, layer, ctx)
		elif layer == LAYER_COURSE:
			checked += _course_id_problems(r, node_name(root, n), extras_of(n), ctx)
	if checked == 0:
		return _na(r, "no collision material and no id field to check")
	r[PASS] = "%d ids known" % checked
	return r


## Every surface material of a collision mesh node; returns how many were checked.
static func _mesh_material_problems(r: Dictionary, name: String, mi: MeshInstance3D, layer: String, ctx: Dictionary) -> int:
	if mi == null or mi.mesh == null:
		return 0
	var prefix: String = PREFIX_SURFACE if layer == LAYER_GROUND else PREFIX_WALL
	var known: PackedStringArray = ctx[CTX_SURFACES] if layer == LAYER_GROUND else ctx[CTX_WALLS]
	var pattern: String = ctx[CTX_SCHEMA]["patterns"][PATTERN_MATERIAL]
	for s: int in mi.mesh.get_surface_count():
		var problem: String = _material_problem(mi.mesh.surface_get_material(s), prefix, pattern, known)
		if not problem.is_empty():
			r[FAIL].append("%s surface %d %s" % [name, s, problem])
	return mi.mesh.get_surface_count()


## The probe surface and every enum value of a course node; returns how many were checked.
static func _course_id_problems(r: Dictionary, name: String, e: Dictionary, ctx: Dictionary) -> int:
	var checked: int = 0
	if e.get(KEY_TYPE) == TYPE_PROBE and e.get(KEY_SURFACE) is String:
		checked += 1
		if not (ctx[CTX_SURFACES] as PackedStringArray).has(e[KEY_SURFACE]):
			r[FAIL].append("%s %s '%s' is not a SurfaceSet kind" % [name, KEY_SURFACE, e[KEY_SURFACE]])
	var enums: Dictionary = ctx[CTX_SCHEMA]["enums"]
	for key: Variant in enums:
		if e.get(key) is String:
			checked += 1
			if not (enums[key] as Array).has(e[key]):
				r[FAIL].append("%s %s '%s' is not one of %s" % [name, str(key), e[key], ", ".join(PackedStringArray(enums[key]))])
	return checked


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

## I6: every Ground and Walls node's global transform is identity within identity_tol per component; a
## non-finite transform FAILs. NOT_ASSESSED without usable limits or without a Ground or Walls node.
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
		var xf: Transform3D = global_xform(root, n)
		var err: float = off_identity(xf)
		if not xf.is_finite():
			r[FAIL].append("%s (%s) transform is not finite" % [node_name(root, n), layer])
		elif not (err <= tol):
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

## I7: every course empty (mover empties included) has a global basis that is a rotation: finite, each
## column of length 1 and each pair orthogonal within pose_scale_tol, determinant positive. A mover's baked
## kk_keys bases too (read by parse_mover_keys): each key's quaternion finite and unit within pose_scale_tol
## (keys that do not parse are NOT_ASSESSED here; I13 names the format). NOT_ASSESSED without usable limits
## or without a course empty.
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


## Why [param b] is not a rotation within [param tol] (finite, column lengths 1, columns orthogonal,
## det > 0), or "". Comparisons fail closed: a NaN never passes.
static func basis_problem(b: Basis, tol: float) -> String:
	if not b.is_finite():
		return "is not finite"
	for c: int in 3:
		if not (absf(b[c].length() - 1.0) <= tol):
			return "has scale %.6f on axis %d (|s - 1| > %s; pose empties keep scale 1)" % [b[c].length(), c, tol]
	for pair: Vector2i in [Vector2i(0, 1), Vector2i(0, 2), Vector2i(1, 2)]:
		if not (absf(b[pair.x].dot(b[pair.y])) <= tol):
			return "is not orthonormal (axes %d and %d dot %.6f > %s)" % [pair.x, pair.y, b[pair.x].dot(b[pair.y]), tol]
	if not (b.determinant() > 0.0):
		return "is a reflection (determinant %.6f)" % b.determinant()
	return ""


## The records of a mover's kk_keys "t,px,py,pz,qx,qy,qz,qw;..." (Blender axes, as written by the exporter,
## ADR-0005 section 2). Returns {keys: Array of [t: float, position: Vector3, rotation: Quaternion],
## problem: String ("" when every record parses), record: int (index of the first bad record, -1 if none)}.
## The one parser of kk_keys: I7 reads the key bases with it; I13 (story 039) reads times and poses. Pure.
static func parse_mover_keys(text: String) -> Dictionary:
	var keys: Array = []
	var records: PackedStringArray = text.split(";", false)
	for i: int in records.size():
		var f: PackedFloat64Array = records[i].split_floats(",", false)
		if f.size() != KEY_RECORD_SIZE:
			return {"keys": keys, "problem": "record %d has %d numbers, not %d" % [i, f.size(), KEY_RECORD_SIZE], "record": i}
		keys.append([f[0], Vector3(f[1], f[2], f[3]), Quaternion(f[4], f[5], f[6], f[7])])
	return {"keys": keys, "problem": "", "record": -1}


## Each kk_keys record of a mover: its quaternion is finite and unit within tol (fails closed on NaN).
static func _key_basis_problems(r: Dictionary, name: String, text: String, tol: float) -> void:
	var parsed: Dictionary = parse_mover_keys(text)
	if not (parsed["problem"] as String).is_empty():
		r[NOT_ASSESSED].append("%s %s %s, so its bases are not read (I13 names the format)" % [name, KEY_KEYS, parsed["problem"]])
		return
	var keys: Array = parsed["keys"]
	for i: int in keys.size():
		var q: Quaternion = keys[i][2]
		if not q.is_finite() or not (absf(q.length() - 1.0) <= tol):
			r[FAIL].append("%s %s record %d (t = %s) quaternion length %.6f is not 1 (|q| - 1 > %s; the key basis is not a rotation)" % [name, KEY_KEYS, i, keys[i][0], q.length(), tol])
			return


# --- I8 Ground winding ----------------------------------------------------------------------------------

## I8: every ground triangle faces up (normal.y > 0, Godot's clockwise front face: normal = (c - a) x (b - a)).
## FAIL lists the count and the first FIRST_CENTRES centres in Blender coordinates. A triangle with an area
## under degenerate_area_m2 is a WARN (Jolt drops it) and is not tested for winding; a triangle with a
## non-finite vertex FAILs. A ground surface that is not triangles, or an index count that is not a
## multiple of 3, FAILs. NOT_ASSESSED without usable limits or when no ground triangle was winding-tested.
static func check_i8_ground_winding(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = new_result()
	var why: String = limits_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var tally: Dictionary = {"tested": 0, "down": 0, "degenerate": 0, "non_finite": 0, "centres": PackedStringArray()}
	var min_area: float = (ctx[CTX_LIMITS] as _Limits).degenerate_area_m2
	for n: Node in nodes_of(root):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi != null and mi.mesh != null and extras_of(n).get(KEY_LAYER) == LAYER_GROUND:
			_mesh_winding(r, tally, node_name(root, n), mi.mesh, global_xform(root, n), min_area)
	if tally["down"] > 0:
		r[FAIL].append("%d ground triangles face down or sideways (normal.y <= 0; rays from above miss them); first centres (Blender): %s" % [tally["down"], ", ".join(tally["centres"])])
	if tally["non_finite"] > 0:
		r[FAIL].append("%d ground triangles have a non-finite vertex" % tally["non_finite"])
	if tally["degenerate"] > 0:
		r[WARN].append("%d degenerate ground triangles (area < %s m^2); Jolt drops them" % [tally["degenerate"], min_area])
	if tally["tested"] == 0 and (r[FAIL] as PackedStringArray).is_empty():
		return _na(r, "no %s triangle was winding-tested (none, or all degenerate)" % LAYER_GROUND)
	r[PASS] = "%d ground triangles face up" % tally["tested"]
	return r


## Tallies the triangles of every surface of one ground mesh into [param tally].
static func _mesh_winding(r: Dictionary, tally: Dictionary, name: String, mesh: Mesh, xf: Transform3D, min_area: float) -> void:
	for s: int in mesh.get_surface_count():
		if primitive_type(mesh, s) != Mesh.PRIMITIVE_TRIANGLES:
			r[FAIL].append("%s surface %d is not triangles (primitive %d)" % [name, s, primitive_type(mesh, s)])
			continue
		var tri: PackedVector3Array = surface_triangles(mesh, s, xf)
		if tri.size() % 3 != 0:
			r[FAIL].append("%s surface %d has an index count that is not a multiple of 3" % [name, s])
			continue
		for i: int in range(0, tri.size(), 3):
			_tally_triangle(tally, tri[i], tri[i + 1], tri[i + 2], min_area)


## One triangle: non-finite, degenerate, or winding-tested (and down-facing or not).
static func _tally_triangle(tally: Dictionary, a: Vector3, b: Vector3, c: Vector3, min_area: float) -> void:
	if not (a.is_finite() and b.is_finite() and c.is_finite()):
		tally["non_finite"] += 1
		return
	var nrm: Vector3 = (c - a).cross(b - a)
	if nrm.length() * 0.5 < min_area:
		tally["degenerate"] += 1
		return
	tally["tested"] += 1
	if not (nrm.normalized().y > 0.0):
		tally["down"] += 1
		if (tally["centres"] as PackedStringArray).size() < FIRST_CENTRES:
			tally["centres"].append(_blender((a + b + c) / 3.0))


## The primitive type of surface [param s]: ArrayMesh reports it (an imported mesh is one); Mesh does not
## expose it to scripts (4.8-beta3: no surface_get_primitive_type on Mesh), and the other built-in meshes
## (PrimitiveMesh) are triangles, so any other mesh is read as triangles.
static func primitive_type(mesh: Mesh, s: int) -> int:
	if mesh is ArrayMesh:
		return (mesh as ArrayMesh).surface_get_primitive_type(s)
	return Mesh.PRIMITIVE_TRIANGLES


## The triangles of surface [param s] of [param mesh] through [param xf], three vertices each, in index
## order (sequential when the surface has no index array). surface_get_arrays only, never Mesh.get_faces.
static func surface_triangles(mesh: Mesh, s: int, xf: Transform3D) -> PackedVector3Array:
	var arrays: Array = mesh.surface_get_arrays(s)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var out: PackedVector3Array = PackedVector3Array()
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if index.is_empty():
		for v: Vector3 in verts:
			out.append(xf * v)
		return out
	for i: int in index:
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


## A Godot position in Blender coordinates, as text: Godot (x, y, z) is Blender (x, -z, y) (ADR-0005
## section 2). Used by the story 039 checks for their messages.
static func blender(p: Vector3) -> String:
	return _blender(p)


static func _blender(p: Vector3) -> String:
	return "(%.3f, %.3f, %.3f)" % [p.x, -p.z, p.y]


static func _show(v: Variant) -> String:
	return "'%s'" % v if v is String else str(v)
