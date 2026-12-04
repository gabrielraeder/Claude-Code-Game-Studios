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
##
## Structure: build() only sequences the checks and assembles the CourseData. Each check is one private _check_*
## method that returns its line and writes what it derives into the per-call BuildState, which the later checks
## and _assemble() read.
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
## Check: every gate has kk_index >= 0 and unique, group >= 0, finite width and height > 0, and a finite pose
## whose basis is invertible, conformal and not mirrored (ADR-0004 section 3; GDD 3.1.1; ADR-0001 section 2).
const CHECK_GATE_FIELDS: StringName = &"gate_fields"
## Check: every next link, authored or default, names an existing gate, not the gate itself, and not twice
## (ADR-0004 section 13).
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
## How many offenders a message names before "and N more"; the key walk also keeps at most MAX_LISTED + 1
## distinct key sequences per gate (enough to tell PASS from FAIL). A report format value, not tuning.
const MAX_LISTED: int = 5

const _PASS: CourseCheckLine.Verdict = CourseCheckLine.Verdict.PASS
const _NA: CourseCheckLine.Verdict = CourseCheckLine.Verdict.NOT_ASSESSED
const _FAIL: CourseCheckLine.Verdict = CourseCheckLine.Verdict.FAIL


## What one build() call's checks share: the inputs, the sorted gates and respawns, and what each check derives
## for the later checks and for _assemble(). Made per call; nothing survives it.
class BuildState extends RefCounted:
	## The authoring being baked.
	var authoring: CourseAuthoring = null
	## The settings passed in (may be null).
	var settings: CourseBuildSettings = null
	## settings is non-null and CourseBuildSettings.validate() is empty.
	var settings_ok: bool = false
	## The gates sorted by kk_index; equal indices keep their authored order; null entries last.
	var gates: Array[CourseAuthoring.Gate] = []
	## Null gate entries seen by gate_fields.
	var null_gates: int = 0
	## Every kk_index is >= 0 and unique.
	var index_ok: bool = false
	## Every gate pose is finite with an invertible basis (its origin is usable).
	var poses_ok: bool = false
	## gate_fields passed.
	var fields_ok: bool = false
	## Per gate: next-link gate positions, in authored order (complete only when links_ok).
	var links: Array[PackedInt32Array] = []
	## next_links passed.
	var links_ok: bool = false
	## The respawns sorted by kk_index; equal indices keep their authored order; null entries last.
	var respawns: Array[CourseAuthoring.Respawn] = []
	## No respawn entry is null, every respawn kk_index is >= 0 and unique, every pose is finite.
	var respawn_map_ok: bool = false
	## Per gate: respawn position (named or default), -1 while unresolved.
	var gate_respawn: PackedInt32Array = PackedInt32Array()
	## Per gate: group id.
	var group_ids: PackedInt32Array = PackedInt32Array()
	## Per gate: 1 when a key gate, else 0.
	var gate_key: PackedInt32Array = PackedInt32Array()
	## Key group ids (groups other than 0 with a key gate), sorted.
	var key_groups: PackedInt32Array = PackedInt32Array()
	## Per gate: the lifted pose.
	var xform: Array[Transform3D] = []
	## Per gate: half width and half height (m).
	var half: PackedVector2Array = PackedVector2Array()
	## Length (m) of the main polyline.
	var lap_length: float = 0.0
	## Per gate: lap-reference distance (m); filled only when respawn_default is assessed.
	var gate_s: PackedFloat32Array = PackedFloat32Array()


## Walks the gate link graph for CHECK_KEY_COVERAGE: per gate, the distinct sequences of key groups crossed from
## it to the next group-0 gate (at most MAX_LISTED + 1), each with one example path. Iterative (an explicit stack),
## so no call-depth limit applies. Made per build() call.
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

	## Sequences from gate [param root] (inclusive) to the next group-0 gate. A gate reached again while it is
	## still on the walk is a cycle: it is recorded in cycle_gate and contributes no sequence.
	func walk(root: int) -> Dictionary:
		if state[root] == 2:
			return memo[root]
		var stack: PackedInt32Array = PackedInt32Array([root])
		var next_link: PackedInt32Array = PackedInt32Array([0])
		state[root] = 1
		while not stack.is_empty():
			var top: int = stack.size() - 1
			var g: int = stack[top]
			var li: int = next_link[top]
			if li < links[g].size():
				next_link[top] = li + 1
				var nx: int = links[g][li]
				if group[nx] == CourseData.LAP_GROUP or state[nx] == 2:
					continue
				if state[nx] == 1:
					if cycle_gate < 0:
						cycle_gate = nx
					continue
				state[nx] = 1
				stack.append(nx)
				next_link.append(0)
			else:
				memo[g] = _combine(g)
				state[g] = 2
				stack.resize(top)
				next_link.resize(top)
		return memo[root]

	## The sequences of gate [param g] once every next gate is done (or on the walk: a cycle, no sequence).
	func _combine(g: int) -> Dictionary:
		var own: String = str(group[g]) if key[g] == 1 and group[g] != CourseData.LAP_GROUP else ""
		var out: Dictionary = {}
		for n in links[g]:
			if group[n] == CourseData.LAP_GROUP:
				_put(out, own, "", PackedInt32Array([g, n]))
				continue
			if state[n] != 2:
				continue
			var sub: Dictionary = memo[n]
			for seq in sub:
				var path: PackedInt32Array = PackedInt32Array([g])
				path.append_array(sub[seq])
				_put(out, own, seq, path)
		return out

	func _put(out: Dictionary, head: String, tail: String, path: PackedInt32Array) -> void:
		var seq: String = head if tail.is_empty() else (tail if head.is_empty() else head + "," + tail)
		if not out.has(seq) and out.size() <= CourseBuilder.MAX_LISTED:
			out[seq] = path


## Bakes [param authoring] (ADR-0004 section 14). [param query] is the CollisionQuery built from the track's
## TrackCollisionData; [param settings] the CourseBuildSettings the pipeline passes in. Returns every check line
## in CHECK_ORDER and, when no line is FAIL or NOT_ASSESSED, the CourseData (story 029: lap_length, the gate
## tables, key_groups and respawn_pose).
func build(authoring: CourseAuthoring, query: CollisionQuery, settings: CourseBuildSettings) -> CourseBuildResult:
	var result: CourseBuildResult = CourseBuildResult.new()
	var st: BuildState = BuildState.new()
	st.authoring = authoring
	st.settings = settings
	result.lines.append(_check_input_authoring(st))
	result.lines.append(_check_input_query(query))
	result.lines.append(_check_input_settings(st))
	if authoring == null or authoring.gates.is_empty():
		_not_assessed_from(result.lines, CHECK_GATE_FIELDS,
				"no CourseAuthoring was passed" if authoring == null else "no gate is authored")
		return result
	st.gates = _sorted_gates(authoring.gates)
	st.respawns = _sorted_respawns(authoring.respawns)
	var fields: CourseCheckLine = _check_gate_fields(st)
	result.lines.append(fields)
	if st.null_gates > 0:
		_not_assessed_from(result.lines, CHECK_NEXT_LINKS, "gate_fields failed: " + fields.message)
		return result
	result.lines.append(_check_next_links(st))
	result.lines.append(_check_respawn_links(st))
	result.lines.append(_check_group_order(st))
	result.lines.append(_check_key_agreement(st))
	result.lines.append(_check_key_coverage(st))
	result.lines.append(_check_gate_sectors(st))
	result.lines.append(_check_respawn_default(st))
	if result.ok():
		result.course = _assemble(st)
	return result


## The gate quad's pose after the lift (ADR-0004 section 3): the authored [param pose] with its origin raised by
## [param height] / 2 along its own up axis (basis.y, normalised), so the quad stands on the road. The basis is
## unchanged.
## [codeblock]
## var t: Transform3D = CourseBuilder.lifted_pose(Transform3D(Basis.IDENTITY, Vector3(2, 1, -5)), 4.0)  # origin (2, 3, -5)
## [/codeblock]
static func lifted_pose(pose: Transform3D, height: float) -> Transform3D:
	return Transform3D(pose.basis, pose.origin + pose.basis.y.normalized() * (height / 2.0))


## The lap-reference distance of [param along] on a closed main polyline of [param lap_length] whose line lies at
## [param origin_along]: fposmod of the difference, in [0, lap_length). An fposmod result that rounds up to
## lap_length itself (a difference just below 0) is the line, 0.0.
## [codeblock]
## CourseBuilder.wrap_s(10.0, 30.0, 100.0)  # 80.0
## [/codeblock]
static func wrap_s(along: float, origin_along: float, lap_length: float) -> float:
	var s: float = fposmod(along - origin_along, lap_length)
	if s >= lap_length:
		s = 0.0
	return s


# --- checks: each returns its line and writes what it derives into st ---------------------------------------

func _check_input_authoring(st: BuildState) -> CourseCheckLine:
	if st.authoring == null:
		return CourseCheckLine.make(CHECK_INPUT_AUTHORING, _NA, "no CourseAuthoring was passed")
	return CourseCheckLine.make(CHECK_INPUT_AUTHORING, _PASS, "%d gate(s), %d route(s), %d respawn(s)"
			% [st.authoring.gates.size(), st.authoring.routes.size(), st.authoring.respawns.size()])


func _check_input_query(query: CollisionQuery) -> CourseCheckLine:
	if query == null:
		return CourseCheckLine.make(CHECK_INPUT_QUERY, _NA, "no CollisionQuery was passed")
	return CourseCheckLine.make(CHECK_INPUT_QUERY, _PASS, "a CollisionQuery was passed")


func _check_input_settings(st: BuildState) -> CourseCheckLine:
	if st.settings == null:
		return CourseCheckLine.make(CHECK_INPUT_SETTINGS, _NA, "no CourseBuildSettings was passed")
	var problems: PackedStringArray = st.settings.validate()
	st.settings_ok = problems.is_empty()
	return CourseCheckLine.make(CHECK_INPUT_SETTINGS, _PASS if st.settings_ok else _FAIL,
			"valid" if st.settings_ok else "; ".join(problems))


func _check_gate_fields(st: BuildState) -> CourseCheckLine:
	var problems: PackedStringArray = PackedStringArray()
	var seen: Dictionary = {}
	st.index_ok = true
	st.poses_ok = true
	for g in st.gates:
		if g == null:
			st.null_gates += 1
			continue
		if g.index < 0 or seen.has(g.index):
			st.index_ok = false
			problems.append("gate kk_index %d is negative or not unique" % g.index)
		seen[g.index] = true
		if g.group < 0:
			problems.append("gate %d: group %d is negative" % [g.index, g.group])
		if not (is_finite(g.width) and g.width > 0.0 and is_finite(g.height) and g.height > 0.0):
			problems.append("gate %d: width %s and height %s must be finite and > 0" % [g.index, g.width, g.height])
		if not (g.pose.is_finite() and not is_zero_approx(g.pose.basis.determinant())):
			st.poses_ok = false
			problems.append("gate %d: the pose is not finite or its basis is not invertible" % g.index)
		elif not g.pose.basis.is_conformal():
			problems.append("gate %d: the basis is not conformal (its axes are not orthogonal or not of equal length)"
					% g.index)
		elif g.pose.basis.determinant() <= 0.0:
			problems.append("gate %d: the basis is mirrored (determinant <= 0)" % g.index)
	if st.null_gates > 0:
		return CourseCheckLine.make(CHECK_GATE_FIELDS, _FAIL, "%d gate entr(ies) are null" % st.null_gates)
	st.fields_ok = problems.is_empty()
	return CourseCheckLine.make(CHECK_GATE_FIELDS, _PASS if st.fields_ok else _FAIL,
			"%d gate(s)" % st.gates.size() if st.fields_ok else _listed(problems))


## Next links by position; an empty kk_next is the default, the next position, the last wrapping to the first.
func _check_next_links(st: BuildState) -> CourseCheckLine:
	if not st.index_ok:
		return CourseCheckLine.make(CHECK_NEXT_LINKS, _NA, "gate kk_index values are not unique (gate_fields)")
	var gates: Array[CourseAuthoring.Gate] = st.gates
	var n: int = gates.size()
	var pos_of: Dictionary = {}
	for i in n:
		pos_of[gates[i].index] = i
	var problems: PackedStringArray = PackedStringArray()
	for i in n:
		var out: PackedInt32Array = PackedInt32Array()
		if gates[i].next.is_empty():
			var d: int = (i + 1) % n
			if d == i:
				problems.append("gate %d: next links to itself" % gates[i].index)
			else:
				out.append(d)
		for target in gates[i].next:
			if not pos_of.has(target):
				problems.append("gate %d: next %d is not a gate" % [gates[i].index, target])
			elif target == gates[i].index:
				problems.append("gate %d: next links to itself" % target)
			else:
				var p: int = pos_of[target]
				if out.has(p):
					problems.append("gate %d: next %d is listed twice" % [gates[i].index, target])
				else:
					out.append(p)
		st.links.append(out)
	st.links_ok = problems.is_empty()
	return CourseCheckLine.make(CHECK_NEXT_LINKS, _PASS if st.links_ok else _FAIL,
			"%d link(s)" % _link_count(st.links) if st.links_ok else _listed(problems))


func _check_respawn_links(st: BuildState) -> CourseCheckLine:
	var gates: Array[CourseAuthoring.Gate] = st.gates
	st.gate_respawn.resize(gates.size())
	st.gate_respawn.fill(-1)
	st.respawn_map_ok = true
	var problems: PackedStringArray = PackedStringArray()
	var rpos_of: Dictionary = {}
	for k in st.respawns.size():
		var r: CourseAuthoring.Respawn = st.respawns[k]
		if r == null or r.index < 0 or rpos_of.has(r.index) or not r.pose.is_finite():
			st.respawn_map_ok = false
			problems.append("respawn entry %d is null, or its kk_index %d is negative or not unique, or its pose is not finite"
					% [k, -1 if r == null else r.index])
			continue
		rpos_of[r.index] = k
	var named: int = 0
	for i in gates.size():
		if gates[i].respawn == CourseAuthoring.NONE:
			continue
		named += 1
		if rpos_of.has(gates[i].respawn):
			var p: int = rpos_of[gates[i].respawn]
			st.gate_respawn[i] = p
		else:
			problems.append("gate %d: kk_respawn %d is not a respawn" % [gates[i].index, gates[i].respawn])
	return CourseCheckLine.make(CHECK_RESPAWN_LINKS, _PASS if problems.is_empty() else _FAIL,
			"%d gate(s) name a respawn, %d respawn(s)" % [named, st.respawns.size()] if problems.is_empty() else _listed(problems))


func _check_group_order(st: BuildState) -> CourseCheckLine:
	if not st.links_ok:
		return CourseCheckLine.make(CHECK_GROUP_ORDER, _NA, "the next links are not usable (gate_fields / next_links)")
	var gates: Array[CourseAuthoring.Gate] = st.gates
	var problems: PackedStringArray = PackedStringArray()
	for a in gates.size():
		for b in st.links[a]:
			if gates[b].group != CourseData.LAP_GROUP and gates[b].group < gates[a].group:
				problems.append("link %d > %d goes from group %d down to group %d"
						% [gates[a].index, gates[b].index, gates[a].group, gates[b].group])
	return CourseCheckLine.make(CHECK_GROUP_ORDER, _PASS if problems.is_empty() else _FAIL,
			"groups never decrease along a link" if problems.is_empty() else _listed(problems))


func _check_key_agreement(st: BuildState) -> CourseCheckLine:
	var gates: Array[CourseAuthoring.Gate] = st.gates
	var first_of_group: Dictionary = {}
	var problems: PackedStringArray = PackedStringArray()
	for i in gates.size():
		var grp: int = gates[i].group
		if not first_of_group.has(grp):
			first_of_group[grp] = i
			continue
		var first: int = first_of_group[grp]
		if gates[first].key != gates[i].key:
			problems.append("group %d: gate %d is key %s, gate %d is key %s"
					% [grp, gates[first].index, gates[first].key, gates[i].index, gates[i].key])
	return CourseCheckLine.make(CHECK_KEY_AGREEMENT, _PASS if problems.is_empty() else _FAIL,
			"%d group(s) agree" % first_of_group.size() if problems.is_empty() else _listed(problems))


## Derives gate_key, group_ids and key_groups, then walks every lap path from each group-0 gate and compares the
## key groups it crosses (per gate key flag, in path order) with key_groups.
func _check_key_coverage(st: BuildState) -> CourseCheckLine:
	var gates: Array[CourseAuthoring.Gate] = st.gates
	var key_set: Dictionary = {}
	var starts: PackedInt32Array = PackedInt32Array()
	for i in gates.size():
		st.gate_key.append(1 if gates[i].key else 0)
		st.group_ids.append(gates[i].group)
		if gates[i].key and gates[i].group != CourseData.LAP_GROUP:
			key_set[gates[i].group] = true
		if gates[i].group == CourseData.LAP_GROUP:
			starts.append(i)
	st.key_groups = PackedInt32Array(key_set.keys())
	st.key_groups.sort()
	if not st.links_ok:
		return CourseCheckLine.make(CHECK_KEY_COVERAGE, _NA, "the next links are not usable (gate_fields / next_links)")
	if starts.is_empty():
		return CourseCheckLine.make(CHECK_KEY_COVERAGE, _NA, "no gate is in group 0, so no lap path starts")
	var walk: KeyWalk = KeyWalk.new()
	walk.links = st.links
	walk.group = st.group_ids
	walk.key = st.gate_key
	walk.state.resize(gates.size())
	walk.memo.resize(gates.size())
	var expected_parts: PackedStringArray = PackedStringArray()
	for k in st.key_groups:
		expected_parts.append(str(k))
	var expected: String = ",".join(expected_parts)
	var problems: PackedStringArray = PackedStringArray()
	var distinct_sequences: int = 0
	for z in starts:
		for nx in st.links[z]:
			var found: Dictionary = {}
			if st.group_ids[nx] == CourseData.LAP_GROUP:
				found[""] = PackedInt32Array([nx])
			else:
				found = walk.walk(nx)
			for seq in found:
				distinct_sequences += 1
				if seq != expected:
					var names: PackedStringArray = PackedStringArray([str(gates[z].index)])
					for p in found[seq]:
						names.append(str(gates[p].index))
					problems.append("path %s crosses key groups [%s], expected [%s]"
							% [" > ".join(names), seq.replace(",", ", "), expected.replace(",", ", ")])
	if walk.cycle_gate >= 0:
		problems.append("link cycle through gate %d not passing through group 0" % gates[walk.cycle_gate].index)
	return CourseCheckLine.make(CHECK_KEY_COVERAGE, _PASS if problems.is_empty() else _FAIL,
			"every lap path (%d distinct key sequence(s)) crosses key groups [%s] once each"
			% [distinct_sequences, expected.replace(",", ", ")] if problems.is_empty() else _listed(problems))


## Lifts every gate (ADR-0004 section 3), then checks the sector rule on every link.
func _check_gate_sectors(st: BuildState) -> CourseCheckLine:
	var gates: Array[CourseAuthoring.Gate] = st.gates
	for g in gates:
		st.xform.append(lifted_pose(g.pose, g.height))
		st.half.append(Vector2(g.width / 2.0, g.height / 2.0))
	if not st.links_ok or not st.fields_ok:
		return CourseCheckLine.make(CHECK_GATE_SECTORS, _NA, "the gates or links are not usable (gate_fields / next_links)")
	if not st.settings_ok:
		return CourseCheckLine.make(CHECK_GATE_SECTORS, _NA, "no valid CourseBuildSettings (gate_sector_tolerance_m)")
	var tol: float = st.settings.gate_sector_tolerance_m
	var problems: PackedStringArray = PackedStringArray()
	for a in gates.size():
		var fa: Vector3 = -st.xform[a].basis.z.normalized()
		for b in st.links[a]:
			var fb: Vector3 = -st.xform[b].basis.z.normalized()
			var front: float = INF
			for c in _corners(st.xform[b], st.half[b]):
				front = minf(front, (c - st.xform[a].origin).dot(fa))
			var back: float = -INF
			for c in _corners(st.xform[a], st.half[a]):
				back = maxf(back, (c - st.xform[b].origin).dot(fb))
			if front < -tol:
				problems.append("sector %d > %d: a corner of gate %d lies %.3f m behind gate %d's plane"
						% [gates[a].index, gates[b].index, gates[b].index, -front, gates[a].index])
			if back > tol:
				problems.append("sector %d > %d: a corner of gate %d lies %.3f m in front of gate %d's plane"
						% [gates[a].index, gates[b].index, gates[a].index, back, gates[b].index])
	return CourseCheckLine.make(CHECK_GATE_SECTORS, _PASS if problems.is_empty() else _FAIL,
			"%d sector(s) within %.3f m" % [_link_count(st.links), tol] if problems.is_empty() else _listed(problems))


## Measures lap_length and gate_s on the main polyline (the first route of kind main), then gives every gate
## without kk_respawn the respawn with the largest s <= its gate_s (ties: the lowest respawn position).
func _check_respawn_default(st: BuildState) -> CourseCheckLine:
	var gates: Array[CourseAuthoring.Gate] = st.gates
	var main_points: PackedVector3Array = PackedVector3Array()
	for r in st.authoring.routes:
		if r != null and r.kind == CourseRoute.KIND_MAIN:
			main_points = r.points
			break
	st.lap_length = _closed_length(main_points)
	if not (main_points.size() >= 2 and is_finite(st.lap_length) and st.lap_length > 0.0):
		return CourseCheckLine.make(CHECK_RESPAWN_DEFAULT, _NA, "no main route with a finite length > 0, so gate_s is unknown")
	if not st.poses_ok:
		return CourseCheckLine.make(CHECK_RESPAWN_DEFAULT, _NA, "a gate pose is not usable (gate_fields)")
	if st.respawns.is_empty():
		return CourseCheckLine.make(CHECK_RESPAWN_DEFAULT, _NA, "no respawn is authored")
	if not st.respawn_map_ok:
		return CourseCheckLine.make(CHECK_RESPAWN_DEFAULT, _NA, "the respawns are not usable (respawn_links)")
	var origin_along: float = _closed_along(main_points, gates[0].pose.origin)
	var gate_s64: PackedFloat64Array = PackedFloat64Array()
	for g in gates:
		gate_s64.append(wrap_s(_closed_along(main_points, g.pose.origin), origin_along, st.lap_length))
	for v in gate_s64:
		st.gate_s.append(v)
	var respawn_s: PackedFloat64Array = PackedFloat64Array()
	for r in st.respawns:
		respawn_s.append(wrap_s(_closed_along(main_points, r.pose.origin), origin_along, st.lap_length))
	var problems: PackedStringArray = PackedStringArray()
	var defaulted: int = 0
	for i in gates.size():
		if gates[i].respawn != CourseAuthoring.NONE:
			continue
		defaulted += 1
		var best: int = -1
		for k in respawn_s.size():
			if respawn_s[k] <= gate_s64[i] and (best < 0 or respawn_s[k] > respawn_s[best]):
				best = k
		st.gate_respawn[i] = best
		if best < 0:
			problems.append("gate %d (s %.3f m): no respawn has s <= the gate's s; author kk_respawn"
					% [gates[i].index, gate_s64[i]])
	return CourseCheckLine.make(CHECK_RESPAWN_DEFAULT, _PASS if problems.is_empty() else _FAIL,
			"%d gate(s) take the nearest respawn behind them" % defaulted if problems.is_empty() else _listed(problems))


# --- assembly and helpers ------------------------------------------------------------------------------------

## The CourseData of a build whose every line passed: the gate tables in CSR form, key groups and respawn poses.
func _assemble(st: BuildState) -> CourseData:
	var n: int = st.gates.size()
	var course: CourseData = CourseData.new()
	course.lap_length = st.lap_length
	course.gate_xform = st.xform
	course.gate_half = st.half
	course.gate_group = st.group_ids
	course.gate_s = st.gate_s
	course.gate_respawn = st.gate_respawn
	course.gate_key = st.gate_key
	course.key_groups = st.key_groups
	var next_start: PackedInt32Array = PackedInt32Array([0])
	var next_flat: PackedInt32Array = PackedInt32Array()
	var prevs: Array[PackedInt32Array] = []
	prevs.resize(n)
	for a in n:
		next_flat.append_array(st.links[a])
		next_start.append(next_flat.size())
		for b in st.links[a]:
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
	for r in st.respawns:
		respawn_pose.append(r.pose)
	course.respawn_pose = respawn_pose
	return course


## Appends a NOT_ASSESSED line with [param why] for every id of CHECK_ORDER from [param first] on.
static func _not_assessed_from(lines: Array[CourseCheckLine], first: StringName, why: String) -> void:
	for id in CHECK_ORDER.slice(CHECK_ORDER.find(first)):
		lines.append(CourseCheckLine.make(id, _NA, why))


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
