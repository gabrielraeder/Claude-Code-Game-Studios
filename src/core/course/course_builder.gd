@tool
class_name CourseBuilder
extends RefCounted
## Bakes a CourseData from a neutral CourseAuthoring (ADR-0004 sections 3, 9, 13 and 14; design/gdd/course-data.md
## 3.1.1-3.1.4). Import time only: ADR-0005's post-import script runs it at every import as check I15, and no
## run-time code calls it (ADR-0007 section 1). Pure: no file I/O, no state between calls, deterministic (gates
## and respawns sorted by kk_index, links in authored order). It never references TrackImportLimits or any
## src/pipeline/ class: the pipeline loads CourseBuildSettings and passes it in (ADR-0004 section 14).
##
## Story 029 bakes the gates: the lift, the next links (default: the next kk_index, the last wrapping to the
## first) and the derived previous links, the key flags and key groups, gate_s and lap_length from the main
## polyline, and the per-gate respawn (default: the nearest respawn behind the gate). Every check emits one
## CourseCheckLine, in CHECK_ORDER; a check whose input is missing is NOT_ASSESSED, never PASS. Story 030 adds
## routes, spans, and the structure, respawn and grid invariants.
## [codeblock]
## var result: CourseBuildResult = CourseBuilder.new().build(authoring, query, settings)
## if result.ok():
##     ResourceSaver.save(result.course, path)  # the pipeline saves; the builder never does
## [/codeblock]

## Bumped on any change to the builder's output (ADR-0004 section 14; ADR-0005 bake_key).
const BUILDER_VERSION: int = 1

## Check: a CourseAuthoring was passed.
const CHECK_INPUT_AUTHORING: StringName = &"input_authoring"
## Check: a CollisionQuery was passed (story 030's route and pose checks cast against it).
const CHECK_INPUT_QUERY: StringName = &"input_query"
## Check: CourseBuildSettings was passed and CourseBuildSettings.validate() is empty.
const CHECK_INPUT_SETTINGS: StringName = &"input_settings"
## Check: every gate has kk_index >= 0 and unique, group >= 0, finite width and height > 0, a finite pose with
## an invertible basis (ADR-0004 section 3; GDD 3.1.1).
const CHECK_GATE_FIELDS: StringName = &"gate_fields"
## Check: every kk_next names an existing gate, not the gate itself, and not twice (ADR-0004 section 13).
const CHECK_NEXT_LINKS: StringName = &"next_links"
## Check: respawn kk_index values are unique and >= 0, and every kk_respawn names one (ADR-0004 section 14).
const CHECK_RESPAWN_LINKS: StringName = &"respawn_links"
## Check: groups are non-decreasing along every next link, except into group 0 (ADR-0004 sections 3, 13).
const CHECK_GROUP_ORDER: StringName = &"group_order"
## Check: the key flag agrees across every group (ADR-0004 sections 3, 13; GDD E7).
const CHECK_KEY_AGREEMENT: StringName = &"key_agreement"
## Check: every lap path, from a group-0 gate along next links back to group 0, crosses each key group exactly
## once (ADR-0004 sections 3, 13; GDD AC3, E5).
const CHECK_KEY_COVERAGE: StringName = &"key_coverage"
## Check: the gate sector rule, every corner of b in front of a's plane and every corner of a behind b's
## plane, within CourseBuildSettings.gate_sector_tolerance_m (ADR-0004 sections 3, 13).
const CHECK_GATE_SECTORS: StringName = &"gate_sectors"
## Check: every gate without kk_respawn has a respawn behind it, largest respawn s <= gate_s (ADR-0004 section 9).
const CHECK_RESPAWN_DEFAULT: StringName = &"respawn_default"
## Every line build() emits, in order: one line per id, always.
const CHECK_ORDER: Array[StringName] = [
	CHECK_INPUT_AUTHORING, CHECK_INPUT_QUERY, CHECK_INPUT_SETTINGS, CHECK_GATE_FIELDS, CHECK_NEXT_LINKS,
	CHECK_RESPAWN_LINKS, CHECK_GROUP_ORDER, CHECK_KEY_AGREEMENT, CHECK_KEY_COVERAGE, CHECK_GATE_SECTORS,
	CHECK_RESPAWN_DEFAULT,
]
## How many offenders a message names before "and N more". A report format value, not tuning.
const MAX_LISTED: int = 5

const _PASS: CourseCheckLine.Verdict = CourseCheckLine.Verdict.PASS
const _NA: CourseCheckLine.Verdict = CourseCheckLine.Verdict.NOT_ASSESSED
const _FAIL: CourseCheckLine.Verdict = CourseCheckLine.Verdict.FAIL


## Walks the gate link graph for CHECK_KEY_COVERAGE: per gate, every distinct sequence of key groups crossed
## from it to the next group-0 gate, each with one example path. Built per build() call.
class KeyWalk extends RefCounted:
	## Per gate: next-link gate positions.
	var links: Array[PackedInt32Array] = []
	## Per gate: group id.
	var group: PackedInt32Array = PackedInt32Array()
	## Per gate: 1 when a key gate.
	var key: PackedInt32Array = PackedInt32Array()
	## Per gate: 0 not visited, 1 on the current walk, 2 done.
	var state: PackedInt32Array = PackedInt32Array()
	## Per gate: Dictionary sequence (String "2,4") -> example path (PackedInt32Array of positions).
	var memo: Array[Dictionary] = []
	## A gate on a link cycle that never reaches group 0, or -1.
	var cycle_gate: int = -1

	## Sequences from gate [param g] (inclusive) to the next group-0 gate.
	func walk(g: int) -> Dictionary:
		if state[g] == 2:
			return memo[g]
		if state[g] == 1:
			if cycle_gate < 0:
				cycle_gate = g
			return {}
		state[g] = 1
		var own: String = str(group[g]) if key[g] == 1 and group[g] != CourseData.LAP_GROUP else ""
		var out: Dictionary = {}
		for n in links[g]:
			if group[n] == CourseData.LAP_GROUP:
				_put(out, own, "", PackedInt32Array([g, n]))
				continue
			var sub: Dictionary = walk(n)
			for seq in sub:
				var path: PackedInt32Array = PackedInt32Array([g])
				path.append_array(sub[seq])
				_put(out, own, seq, path)
		state[g] = 2
		memo[g] = out
		return out

	func _put(out: Dictionary, head: String, tail: String, path: PackedInt32Array) -> void:
		var seq: String = head if tail.is_empty() else (tail if head.is_empty() else head + "," + tail)
		if not out.has(seq):
			out[seq] = path


## Bakes [param authoring] (ADR-0004 section 14). [param query] is the CollisionQuery built from the track's
## TrackCollisionData; [param settings] the CourseBuildSettings the pipeline passes in. Returns every check line
## in CHECK_ORDER and, when no line is FAIL or NOT_ASSESSED, the CourseData (story 029: lap_length, the gate
## tables, key_groups and respawn_pose).
func build(authoring: CourseAuthoring, query: CollisionQuery, settings: CourseBuildSettings) -> CourseBuildResult:
	var result: CourseBuildResult = CourseBuildResult.new()
	var lines: Array[CourseCheckLine] = result.lines

	# --- inputs ---
	if authoring == null:
		_add(lines, CHECK_INPUT_AUTHORING, _NA, "no CourseAuthoring was passed")
	else:
		_add(lines, CHECK_INPUT_AUTHORING, _PASS, "%d gate(s), %d route(s), %d respawn(s)"
				% [authoring.gates.size(), authoring.routes.size(), authoring.respawns.size()])
	if query == null:
		_add(lines, CHECK_INPUT_QUERY, _NA, "no CollisionQuery was passed")
	else:
		_add(lines, CHECK_INPUT_QUERY, _PASS, "a CollisionQuery was passed")
	var settings_ok: bool = false
	if settings == null:
		_add(lines, CHECK_INPUT_SETTINGS, _NA, "no CourseBuildSettings was passed")
	else:
		var problems: PackedStringArray = settings.validate()
		settings_ok = problems.is_empty()
		_add(lines, CHECK_INPUT_SETTINGS, _PASS if settings_ok else _FAIL,
				"valid" if settings_ok else "; ".join(problems))

	if authoring == null or authoring.gates.is_empty():
		var why: String = "no CourseAuthoring was passed" if authoring == null else "no gate is authored"
		for id in CHECK_ORDER.slice(CHECK_ORDER.find(CHECK_GATE_FIELDS)):
			_add(lines, id, _NA, why)
		return result

	# --- gate fields ---
	var gates: Array[CourseAuthoring.Gate] = _sorted_gates(authoring.gates)
	var n: int = gates.size()
	var problems_g: PackedStringArray = PackedStringArray()
	var null_gates: int = 0
	var seen: Dictionary = {}
	var index_ok: bool = true
	var poses_ok: bool = true
	for g in gates:
		if g == null:
			null_gates += 1
			continue
		if g.index < 0 or seen.has(g.index):
			index_ok = false
			problems_g.append("gate kk_index %d is negative or not unique" % g.index)
		seen[g.index] = true
		if g.group < 0:
			problems_g.append("gate %d: group %d is negative" % [g.index, g.group])
		if not (is_finite(g.width) and g.width > 0.0 and is_finite(g.height) and g.height > 0.0):
			problems_g.append("gate %d: width %s and height %s must be finite and > 0" % [g.index, g.width, g.height])
		if not (g.pose.is_finite() and not is_zero_approx(g.pose.basis.determinant())):
			poses_ok = false
			problems_g.append("gate %d: the pose is not finite or its basis is not invertible" % g.index)
	if null_gates > 0:
		var why_null: String = "%d gate entr(ies) are null" % null_gates
		_add(lines, CHECK_GATE_FIELDS, _FAIL, why_null)
		for id in CHECK_ORDER.slice(CHECK_ORDER.find(CHECK_NEXT_LINKS)):
			_add(lines, id, _NA, "gate_fields failed: " + why_null)
		return result
	var fields_ok: bool = problems_g.is_empty()
	_add(lines, CHECK_GATE_FIELDS, _PASS if fields_ok else _FAIL,
			"%d gate(s)" % n if fields_ok else _listed(problems_g))

	# --- next links (default: the next position, the last wrapping to the first) ---
	var links: Array[PackedInt32Array] = []
	var links_ok: bool = false
	if not index_ok:
		_add(lines, CHECK_NEXT_LINKS, _NA, "gate kk_index values are not unique (gate_fields)")
	else:
		var pos_of: Dictionary = {}
		for i in n:
			pos_of[gates[i].index] = i
		var problems_n: PackedStringArray = PackedStringArray()
		for i in n:
			var out: PackedInt32Array = PackedInt32Array()
			if gates[i].next.is_empty():
				out.append((i + 1) % n)
			for target in gates[i].next:
				if not pos_of.has(target):
					problems_n.append("gate %d: next %d is not a gate" % [gates[i].index, target])
				elif target == gates[i].index:
					problems_n.append("gate %d: next links to itself" % target)
				elif out.has(pos_of[target]):
					problems_n.append("gate %d: next %d is listed twice" % [gates[i].index, target])
				else:
					out.append(pos_of[target])
			links.append(out)
		links_ok = problems_n.is_empty()
		_add(lines, CHECK_NEXT_LINKS, _PASS if links_ok else _FAIL,
				"%d link(s)" % _link_count(links) if links_ok else _listed(problems_n))

	# --- respawn links ---
	var respawns: Array[CourseAuthoring.Respawn] = _sorted_respawns(authoring.respawns)
	var gate_respawn: PackedInt32Array = PackedInt32Array()
	gate_respawn.resize(n)
	gate_respawn.fill(-1)
	var respawn_map_ok: bool = true
	var problems_r: PackedStringArray = PackedStringArray()
	var rpos_of: Dictionary = {}
	for k in respawns.size():
		var r: CourseAuthoring.Respawn = respawns[k]
		if r == null or r.index < 0 or rpos_of.has(r.index) or not r.pose.is_finite():
			respawn_map_ok = false
			problems_r.append("respawn entry %d is null, or its kk_index %d is negative or not unique, or its pose is not finite"
					% [k, -1 if r == null else r.index])
			continue
		rpos_of[r.index] = k
	var named: int = 0
	for i in n:
		if gates[i].respawn == CourseAuthoring.NONE:
			continue
		named += 1
		if rpos_of.has(gates[i].respawn):
			gate_respawn[i] = rpos_of[gates[i].respawn]
		else:
			problems_r.append("gate %d: kk_respawn %d is not a respawn" % [gates[i].index, gates[i].respawn])
	_add(lines, CHECK_RESPAWN_LINKS, _PASS if problems_r.is_empty() else _FAIL,
			"%d gate(s) name a respawn, %d respawn(s)" % [named, respawns.size()] if problems_r.is_empty() else _listed(problems_r))

	# --- group order ---
	if not links_ok:
		_add(lines, CHECK_GROUP_ORDER, _NA, "the next links are not usable (gate_fields / next_links)")
	else:
		var problems_o: PackedStringArray = PackedStringArray()
		for a in n:
			for b in links[a]:
				if gates[b].group != CourseData.LAP_GROUP and gates[b].group < gates[a].group:
					problems_o.append("link %d > %d goes from group %d down to group %d"
							% [gates[a].index, gates[b].index, gates[a].group, gates[b].group])
		_add(lines, CHECK_GROUP_ORDER, _PASS if problems_o.is_empty() else _FAIL,
				"groups never decrease along a link" if problems_o.is_empty() else _listed(problems_o))

	# --- key agreement ---
	var first_of_group: Dictionary = {}
	var problems_k: PackedStringArray = PackedStringArray()
	for i in n:
		var grp: int = gates[i].group
		if not first_of_group.has(grp):
			first_of_group[grp] = i
		elif gates[first_of_group[grp]].key != gates[i].key:
			problems_k.append("group %d: gate %d is key %s, gate %d is key %s" % [grp, gates[first_of_group[grp]].index,
					gates[first_of_group[grp]].key, gates[i].index, gates[i].key])
	_add(lines, CHECK_KEY_AGREEMENT, _PASS if problems_k.is_empty() else _FAIL,
			"%d group(s) agree" % first_of_group.size() if problems_k.is_empty() else _listed(problems_k))

	# --- key groups and coverage ---
	var gate_key: PackedInt32Array = PackedInt32Array()
	var group_ids: PackedInt32Array = PackedInt32Array()
	var key_set: Dictionary = {}
	for g in gates:
		gate_key.append(1 if g.key else 0)
		group_ids.append(g.group)
		if g.key and g.group != CourseData.LAP_GROUP:
			key_set[g.group] = true
	var key_groups: PackedInt32Array = PackedInt32Array(key_set.keys())
	key_groups.sort()
	var starts: PackedInt32Array = PackedInt32Array()
	for i in n:
		if gates[i].group == CourseData.LAP_GROUP:
			starts.append(i)
	if not links_ok:
		_add(lines, CHECK_KEY_COVERAGE, _NA, "the next links are not usable (gate_fields / next_links)")
	elif starts.is_empty():
		_add(lines, CHECK_KEY_COVERAGE, _NA, "no gate is in group 0, so no lap path starts")
	else:
		_add_key_coverage(lines, gates, links, group_ids, gate_key, key_groups, starts)

	# --- gate sectors ---
	var xform: Array[Transform3D] = []
	var half: PackedVector2Array = PackedVector2Array()
	for g in gates:
		xform.append(lifted_pose(g.pose, g.height))
		half.append(Vector2(g.width / 2.0, g.height / 2.0))
	if not links_ok or not fields_ok:
		_add(lines, CHECK_GATE_SECTORS, _NA, "the gates or links are not usable (gate_fields / next_links)")
	elif not settings_ok:
		_add(lines, CHECK_GATE_SECTORS, _NA, "no valid CourseBuildSettings (gate_sector_tolerance_m)")
	else:
		var tol: float = settings.gate_sector_tolerance_m
		var problems_s: PackedStringArray = PackedStringArray()
		for a in n:
			var fa: Vector3 = -xform[a].basis.z.normalized()
			for b in links[a]:
				var fb: Vector3 = -xform[b].basis.z.normalized()
				var front: float = INF
				for c in _corners(xform[b], half[b]):
					front = minf(front, (c - xform[a].origin).dot(fa))
				var back: float = -INF
				for c in _corners(xform[a], half[a]):
					back = maxf(back, (c - xform[b].origin).dot(fb))
				if front < -tol:
					problems_s.append("sector %d > %d: a corner of gate %d lies %.3f m behind gate %d's plane"
							% [gates[a].index, gates[b].index, gates[b].index, -front, gates[a].index])
				if back > tol:
					problems_s.append("sector %d > %d: a corner of gate %d lies %.3f m in front of gate %d's plane"
							% [gates[a].index, gates[b].index, gates[a].index, back, gates[b].index])
		_add(lines, CHECK_GATE_SECTORS, _PASS if problems_s.is_empty() else _FAIL,
				"%d sector(s) within %.3f m" % [_link_count(links), tol] if problems_s.is_empty() else _listed(problems_s))

	# --- gate_s, lap_length and the default respawn ---
	var main_points: PackedVector3Array = PackedVector3Array()
	for r in authoring.routes:
		if r != null and r.kind == CourseRoute.KIND_MAIN:
			main_points = r.points
			break
	var lap_length: float = _closed_length(main_points)
	var gate_s: PackedFloat32Array = PackedFloat32Array()
	var respawn_s: PackedFloat64Array = PackedFloat64Array()
	var main_ok: bool = main_points.size() >= 2 and is_finite(lap_length) and lap_length > 0.0
	if not main_ok:
		_add(lines, CHECK_RESPAWN_DEFAULT, _NA, "no main route with a finite length > 0, so gate_s is unknown")
	elif not poses_ok:
		_add(lines, CHECK_RESPAWN_DEFAULT, _NA, "a gate pose is not usable (gate_fields)")
	elif respawns.is_empty():
		_add(lines, CHECK_RESPAWN_DEFAULT, _NA, "no respawn is authored")
	elif not respawn_map_ok:
		_add(lines, CHECK_RESPAWN_DEFAULT, _NA, "the respawns are not usable (respawn_links)")
	else:
		var origin_along: float = _closed_along(main_points, gates[0].pose.origin)
		var gate_s64: PackedFloat64Array = PackedFloat64Array()
		for g in gates:
			gate_s64.append(fposmod(_closed_along(main_points, g.pose.origin) - origin_along, lap_length))
		for v in gate_s64:
			gate_s.append(v)
		for r in respawns:
			respawn_s.append(fposmod(_closed_along(main_points, r.pose.origin) - origin_along, lap_length))
		var problems_d: PackedStringArray = PackedStringArray()
		var defaulted: int = 0
		for i in n:
			if gates[i].respawn != CourseAuthoring.NONE:
				continue
			defaulted += 1
			var best: int = -1
			for k in respawn_s.size():
				if respawn_s[k] <= gate_s64[i] and (best < 0 or respawn_s[k] > respawn_s[best]):
					best = k
			gate_respawn[i] = best
			if best < 0:
				problems_d.append("gate %d (s %.3f m): no respawn has s <= the gate's s; author kk_respawn"
						% [gates[i].index, gate_s64[i]])
		_add(lines, CHECK_RESPAWN_DEFAULT, _PASS if problems_d.is_empty() else _FAIL,
				"%d gate(s) take the nearest respawn behind them" % defaulted if problems_d.is_empty() else _listed(problems_d))

	if not result.ok():
		return result
	var course: CourseData = CourseData.new()
	course.lap_length = lap_length
	course.gate_xform = xform
	course.gate_half = half
	course.gate_group = group_ids
	course.gate_s = gate_s
	course.gate_respawn = gate_respawn
	course.gate_key = gate_key
	course.key_groups = key_groups
	var next_start: PackedInt32Array = PackedInt32Array([0])
	var next_flat: PackedInt32Array = PackedInt32Array()
	var prevs: Array[PackedInt32Array] = []
	prevs.resize(n)
	for a in n:
		next_flat.append_array(links[a])
		next_start.append(next_flat.size())
		for b in links[a]:
			prevs[b].append(a)
	var prev_start: PackedInt32Array = PackedInt32Array([0])
	var prev_flat: PackedInt32Array = PackedInt32Array()
	for b in n:
		prev_flat.append_array(prevs[b])
		prev_start.append(prev_flat.size())
	course.gate_next_start = next_start
	course.gate_next = next_flat
	course.gate_prev_start = prev_start
	course.gate_prev = prev_flat
	var respawn_pose: Array[Transform3D] = []
	for r in respawns:
		respawn_pose.append(r.pose)
	course.respawn_pose = respawn_pose
	result.course = course
	return result


## The gate quad's pose after the lift (ADR-0004 section 3): the authored [param pose] with its origin raised by
## [param height] / 2 along its own up axis (basis.y, normalised), so the quad stands on the road. The basis is
## unchanged.
## [codeblock]
## var t: Transform3D = CourseBuilder.lifted_pose(Transform3D(Basis.IDENTITY, Vector3(2, 1, -5)), 4.0)  # origin (2, 3, -5)
## [/codeblock]
static func lifted_pose(pose: Transform3D, height: float) -> Transform3D:
	return Transform3D(pose.basis, pose.origin + pose.basis.y.normalized() * (height / 2.0))


## Along (m) of the point of the closed polyline [param points] nearest to [param p] by 3D distance, measured from
## points[0]; the closing segment runs from the last point back to the first. Ties go to the lowest segment.
static func _closed_along(points: PackedVector3Array, p: Vector3) -> float:
	var best_d2: float = INF
	var best: float = 0.0
	var acc: float = 0.0
	for i in points.size():
		var a: Vector3 = points[i]
		var ab: Vector3 = points[(i + 1) % points.size()] - a
		var len2: float = ab.length_squared()
		var t: float = 0.0
		if len2 > 0.0:
			t = clampf((p - a).dot(ab) / len2, 0.0, 1.0)
		var d2: float = p.distance_squared_to(a + ab * t)
		if d2 < best_d2:
			best_d2 = d2
			best = acc + sqrt(len2) * t
		acc += sqrt(len2)
	return best


## Length (m) of the closed polyline [param points] (0 for fewer than 2 points).
static func _closed_length(points: PackedVector3Array) -> float:
	if points.size() < 2:
		return 0.0
	var total: float = 0.0
	for i in points.size():
		total += points[i].distance_to(points[(i + 1) % points.size()])
	return total


## The four corners of the quad [param xf] with half extents [param h] (x along right, y along up).
static func _corners(xf: Transform3D, h: Vector2) -> PackedVector3Array:
	var r: Vector3 = xf.basis.x.normalized() * h.x
	var u: Vector3 = xf.basis.y.normalized() * h.y
	var o: Vector3 = xf.origin
	return PackedVector3Array([o - r - u, o + r - u, o + r + u, o - r + u])


## Emits CHECK_KEY_COVERAGE: walks every lap path from each group-0 gate in [param starts] and compares the key
## groups it crosses (per gate key flag, in path order) with [param key_groups].
func _add_key_coverage(lines: Array[CourseCheckLine], gates: Array[CourseAuthoring.Gate], links: Array[PackedInt32Array],
		group_ids: PackedInt32Array, gate_key: PackedInt32Array, key_groups: PackedInt32Array, starts: PackedInt32Array) -> void:
	var walk: KeyWalk = KeyWalk.new()
	walk.links = links
	walk.group = group_ids
	walk.key = gate_key
	walk.state.resize(gates.size())
	walk.memo.resize(gates.size())
	var expected_parts: PackedStringArray = PackedStringArray()
	for k in key_groups:
		expected_parts.append(str(k))
	var expected: String = ",".join(expected_parts)
	var problems: PackedStringArray = PackedStringArray()
	var paths: int = 0
	for z in starts:
		for nx in links[z]:
			var found: Dictionary = {}
			if group_ids[nx] == CourseData.LAP_GROUP:
				found[""] = PackedInt32Array([nx])
			else:
				found = walk.walk(nx)
			for seq in found:
				paths += 1
				if seq != expected:
					var names: PackedStringArray = PackedStringArray([str(gates[z].index)])
					for p in found[seq]:
						names.append(str(gates[p].index))
					problems.append("path %s crosses key groups [%s], expected [%s]"
							% [" > ".join(names), seq.replace(",", ", "), expected.replace(",", ", ")])
	if walk.cycle_gate >= 0:
		problems.append("a link cycle through gate %d never reaches group 0" % gates[walk.cycle_gate].index)
	_add(lines, CHECK_KEY_COVERAGE, _PASS if problems.is_empty() else _FAIL,
			"every lap path (%d distinct key sequence(s)) crosses key groups [%s] once each" % [paths, expected.replace(",", ", ")]
			if problems.is_empty() else _listed(problems))


static func _add(lines: Array[CourseCheckLine], id: StringName, v: CourseCheckLine.Verdict, msg: String) -> void:
	lines.append(CourseCheckLine.make(id, v, msg))


## The first MAX_LISTED of [param items] joined by "; ", then "and N more".
static func _listed(items: PackedStringArray) -> String:
	var shown: String = "; ".join(items.slice(0, MAX_LISTED))
	if items.size() > MAX_LISTED:
		shown += "; and %d more" % (items.size() - MAX_LISTED)
	return shown


static func _link_count(links: Array[PackedInt32Array]) -> int:
	var total: int = 0
	for l in links:
		total += l.size()
	return total


## [param gates] sorted by kk_index; equal indices keep their authored order; null entries go last.
static func _sorted_gates(gates: Array[CourseAuthoring.Gate]) -> Array[CourseAuthoring.Gate]:
	var order: Array = range(gates.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var ga: CourseAuthoring.Gate = gates[a]
		var gb: CourseAuthoring.Gate = gates[b]
		if ga == null or gb == null:
			return gb == null and (ga != null or a < b)
		return ga.index < gb.index or (ga.index == gb.index and a < b))
	var out: Array[CourseAuthoring.Gate] = []
	for i in order:
		out.append(gates[i])
	return out


## [param respawns] sorted by kk_index; equal indices keep their authored order; null entries go last.
static func _sorted_respawns(respawns: Array[CourseAuthoring.Respawn]) -> Array[CourseAuthoring.Respawn]:
	var order: Array = range(respawns.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var ra: CourseAuthoring.Respawn = respawns[a]
		var rb: CourseAuthoring.Respawn = respawns[b]
		if ra == null or rb == null:
			return rb == null and (ra != null or a < b)
		return ra.index < rb.index or (ra.index == rb.index and a < b))
	var out: Array[CourseAuthoring.Respawn] = []
	for i in order:
		out.append(respawns[i])
	return out
