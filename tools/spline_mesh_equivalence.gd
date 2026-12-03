extends SceneTree
## Spline-vs-mesh equivalence (core-rebuild story 008; architecture.md Test Harness). DEBUG TOOL,
## not game code. Retired at A3 (story 065).
##
## Compares the generator-baked test mesh (tools/legacy_test_bake.gd from the extractor's JSON,
## queried through CollisionBootCheck.checked_query and the public CollisionQuery API only) with the
## frozen 2.5D TrackModel of Castle Circuit, which this tool runs directly (ADR-0001 section 9 as
## amended: tools may run the frozen game). About 100k deterministic samples (R2 low-discrepancy
## sequence, no randomness, no clock in any number):
##   - height and surface id: DECK_SAMPLES on the road decks (area-weighted per path) plus
##     ZONE_SAMPLES inside the off-road zones. Truth: TrackModel.query(p, -1, y).support (what holds
##     a kart up there) and the frozen surface (ramp rise > 0 -> trick_ramp, pad_at -> boost_pad,
##     surface_type_at -> its kind, else road). Mesh: cast_ground straight down from RAY_START over
##     the true height.
##   - wall offset: every WALL_SAMPLE_STEP m along every path, both sides. Truth per row: the frozen
##     barrier along the sweep ray (_frozen_barrier: where the frozen road's own excess turns
##     positive, where its lateral clamp stops a kart); in a wall opening, at a junction or with no own
##     barrier, the frozen stop (_frozen_stop: the kart's own clamp on whichever road TrackModel.query
##     gives it along the ray, and the zone fences in an opening). Mesh: sweep_walls from the centre line out along
##     the segment normal with a WALL_PROBE_RADIUS sphere.
## Gated rows: the held height / surface / wall rows and the three frozen-stop wall rows. A gated
## failure passes only when ALLOW_PATH lists it (sample id, jump, step-line offset, reason) and it is
## a step-position residue that still reproduces; a listed entry that no longer reproduces FAILS.
## The deck-edge band (open edge) is gated too since round 18 (B2: the zone ground is clipped by the decks).
## The other band rows and the diagnostic rows are reported, not gated. Writes the report to REPORT_PATH.
##
## Run (after the extractor):
##   godot --headless --path . -s res://tools/spline_mesh_equivalence.gd [-- --plant=no-walls|snap-wall|flare-edge|zone-lift] [--dump=FILE]
## --plant=snap-wall adds a real wall across the ray of a hint-switch snap sample (the snap rule's planted
## negative: that sample must fail).
## --plant=zone-lift adds back one frozen zone ground triangle over the deck's open edge, lifted to sit
## PLANT_LIFT m above the deck at a band point (the B2 bug, planted): band samples under it must fail.
## --dump=FILE writes every unlisted gated failure to FILE (one line each) for triage.
## Exit 0 when every gated failure is allow-listed and every allow-list entry reproduces, 1
## otherwise, 2 when an input (track, JSON, registries, allow-list) is missing or malformed.
## --plant=no-walls replaces every baked wall with one far-away triangle, samples only the walls and
## writes no report: the planted-fail check (it must exit 1 with wall misses).
## [codeblock]
## # build/legacy_tracks/castle_circuit.json must exist (tools/legacy_track_export.gd).
## # Output: production/qa/evidence/core-rebuild-story-008/equivalence_report.md
## [/codeblock]

const Bake = preload("res://tools/legacy_test_bake.gd")

const TRACK_ID: String = "castle_circuit"
const JSON_PATH: String = "res://build/legacy_tracks/castle_circuit.json"
const REPORT_PATH: String = "res://production/qa/evidence/core-rebuild-story-008/equivalence_report.md"
## The allow-list of held residues (committed data next to this tool).
const ALLOW_PATH: String = "res://tools/spline_mesh_equivalence_allow.json"
## A listed entry reproduces when its measured jump and step-line offset are each within this (m) of
## the listed values; tool constant, not tuning.
const ALLOW_MATCH: float = 0.001
## Kart used for the non-gated kart-radius wall row (VehicleStats.radius; the largest core kart).
const KART_STATS_PATH: String = "res://assets/data/core/vehicles/armored_cart.tres"
## Sample counts (about 100k height / surface samples in total, architecture.md Test Harness).
const DECK_SAMPLES: int = 90000
const ZONE_SAMPLES: int = 10000
## Most R2 candidates tried per accepted zone sample.
const ZONE_TRIES: int = 20
## R2 sequence constants (1/phi2 and 1/phi2^2, phi2 the plastic number): a deterministic
## low-discrepancy 2D sequence. Math constants, not tuning.
const R2_A1: float = 0.7548776662466927
const R2_A2: float = 0.5698402909980532
## Ground cast: from RAY_START m over the true height, RAY_START + RAY_DROP m down.
const RAY_START: float = 1.0
const RAY_DROP: float = 4.0
## Wall samples: step along each path (m), sweep height over the road surface (m), sweep radius
## (m) and how far past the true wall the sweep reaches (m).
const WALL_SAMPLE_STEP: float = 0.25
const WALL_PROBE_LIFT: float = 0.5
const WALL_PROBE_RADIUS: float = 0.001
const WALL_SWEEP_EXTRA: float = 1.0
## A frozen wall point this far (m) inside another road's corridor at its level is a junction
## (the frozen query lets the kart change road there; the bake drops that wall).
const JUNCTION_EPS: float = 0.05
## How far (m) past wall_at the frozen stop (_frozen_stop) is searched for.
const CLOSURE_REACH: float = 40.0
## Smallest step (m) of the frozen-stop clamp march, and how far (m) before a fence crossing the kart's
## zone is tested (_frozen_stop); tool constants.
const MIN_MARCH: float = 0.0005
## Local re-check of the frozen clamp around a mesh hit that the truth puts too early: span (m) each side
## and step (m); tool constants.
const RECHECK_SPAN: float = 1.0
## Hint-switch snap (owner decision 2026-11-24, option c): a first clamp that exists only under the query's
## new segment hint (the previous hint's query is not clamped there) and would move the kart more than
## SNAP_JUMP m in one tick is a frozen teleport (the hinted query leaving an opening's segments throws the
## kart about 30 m back), not a wall: no stop, no wall expected before it. Tool constant.
const SNAP_JUMP: float = 5.0
## Planted negative of the snap rule (--plant=snap-wall): main sample (along m, side +1) and distance (m)
## of the planted wall; a snap sample of round 13.
const PLANT_SNAP_ALONG: float = 106.5
const PLANT_SNAP_AT: float = 15.0
## Planted negative of the flare zone (--plant=flare-edge): the wall is moved this far (m) into the road on
## the ray of the main +1 sample just before the first opening flare zone.
const PLANT_INTO_ROAD: float = 1.0
## Samples back from the first zone sample to the planted one (the sample right before the zone, main 25.00,
## is a listed frozen step and fails anyway).
const PLANT_EDGE_BACK: int = 2
## Planted negative of the zone clip (--plant=zone-lift, round 18): the frozen ground triangle of zone
## PLANT_LIFT_ZONE that holds the deck point at main along PLANT_LIFT_ALONG, side +1, PLANT_LIFT_IN m inside
## the reach (in the open-edge band), is added back lifted to sit PLANT_LIFT m above the deck there.
const PLANT_LIFT_ZONE: String = "tourney_turf"
const PLANT_LIFT_ALONG: float = 101.6
const PLANT_LIFT_IN: float = 0.1
const PLANT_LIFT: float = 0.1
const RECHECK_STEP: float = 0.01
const FENCE_SIDE: float = 0.01
## Piece length (m) of the frozen-stop rows' piecewise sweep (_piecewise_sweep).
const SWEEP_PIECE: float = 1.0
## TOLERANCES (story 008 sets them; rationale in the report):
## height |mesh - spline| (m), wall offset |mesh - spline| (m), and the surface-boundary band (m)
## inside which a surface id may differ.
const HEIGHT_TOL: float = 0.05
const WALL_TOL: float = 0.05
const SURFACE_BAND: float = 0.25
## Height band (m) around height steps of the frozen model (a ramp's edges, a deck edge over a
## drop), where a sample's side of the step can differ.
const HEIGHT_BAND: float = 0.25
## Frozen wall truth: march step (m) and bisection steps along the sweep ray to where the frozen
## road's own excess (TrackModel.Path.nearest, query window) turns positive.
const WALL_MARCH: float = 0.25
const WALL_BISECT: int = 16
## The held rows of the first report (2026-11-22, before the bake fixes), for the before/after
## table: [row, samples, out of tolerance, misses, max].
const BASELINE: Array = [
	["height: held", 98120, 146, 1, 0.2212], ["surface: held", 97033, 1, 0, 1.0], ["wall: held", 9234, 146, 10, 0.5147],
]
## Gate-time search: ticks scanned for a time when every gate is down and idle.
const SIM_DT: float = 1.0 / 60.0
const GATE_SCAN_TICKS: int = 3600
## Case-by-case analysis of a failure: the frozen value is probed CASE_PROBE m each side of the
## sample (4 directions for a height, along the road for a wall). A jump above the row's tolerance
## inside that distance makes the failure a step-position residue (the sample sits within
## CASE_PROBE of a frozen step line; the step line is then bisected STEP_BISECT times for its
## offset). Otherwise the frozen value is smooth there and the failure is a bake error.
const CASE_PROBE: float = 0.01
const STEP_BISECT: int = 20
## Width (m) of the window around the located step line across which a step must change the frozen value
## by more than the row tolerance (a steep ramp does not); tool constant, not tuning.
const STEP_WIDTH: float = 0.0002
## A mesh triangle is the leaf under a hit when the hit lies within this (m) of it; tool constant.
const LEAF_MATCH: float = 0.001
## Worst samples listed per row, and unlisted gated failures listed in the gate section.
const WORST_LISTED: int = 10
## Row names (the gated closure rows and the diagnostic rows are story 008 round 10).
const ROW_H: String = "height: held"
const ROW_S: String = "surface: held"
const ROW_W: String = "wall: held"
const ROW_OPEN: String = "wall: wall opening (truth: frozen stop)"
const ROW_JUNCTION: String = "wall: junction (truth: frozen stop)"
const ROW_NO_BARRIER: String = "wall: no own barrier (truth: frozen stop)"
const ROW_BAND: String = "height: deck-edge band (open edge)"
const ROW_FLARE: String = "wall: opening flare zone (mesh differs on purpose)"
const ROW_KART: String = "wall: kart-radius sweep (diagnostic)"
const ROW_WALL_AT: String = "wall: mesh vs wall_at at the sample (diagnostic)"


## Error statistics of one report row.
class Row:
	extends RefCounted
	var name: String = ""
	## Gated: its failures count against the exit code unless allow-listed.
	var gated: bool = true
	var tol: float = 0.0
	var errors: PackedFloat32Array = PackedFloat32Array()
	var fails: int = 0
	var misses: int = 0
	var worst: Array = []  # [error, text], largest finite errors (or mismatches)
	var missed: PackedStringArray = PackedStringArray()  # first misses
	## Every failure: [sample id, text, signed error].
	var fail_list: Array = []
	## Probe data of the case analysis, by text: ["height", p, y_ref, hit] or ["wall", road, along, side, hit].
	var cases: Dictionary = {}
	## Closure rows: samples whose mesh has no wall within the tolerance of the road's own frozen barrier.
	var own_absent: int = 0
	var own_checked: int = 0

	func add(err: float, where: String, id: String = "", case_data: Array = []) -> void:
		var failed: bool = not is_finite(err) or absf(err) > tol
		if failed:
			fail_list.append([id, where, err])
			if not case_data.is_empty():
				cases[where] = case_data
		if not is_finite(err):
			misses += 1
			fails += 1
			if missed.size() < WORST_LISTED:
				missed.append(where)
			return
		var e: float = absf(err)
		errors.append(e)
		if e > tol:
			fails += 1
		_keep(e, where)

	func add_match(ok: bool, where: String, id: String = "") -> void:
		errors.append(0.0 if ok else 1.0)
		if not ok:
			fails += 1
			fail_list.append([id, where, 1.0])
			if worst.size() < WORST_LISTED:
				worst.append([1.0, where])

	func _keep(e: float, where: String) -> void:
		if worst.size() < WORST_LISTED or e > worst[worst.size() - 1][0]:
			worst.append([e, where])
			worst.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
			if worst.size() > WORST_LISTED:
				worst.resize(WORST_LISTED)

	func count() -> int:
		return errors.size() + misses

	func pct(q: float) -> float:
		if errors.is_empty():
			return 0.0
		var s: PackedFloat32Array = errors.duplicate()
		s.sort()
		return s[clampi(int(ceil(q * float(s.size()))) - 1, 0, s.size() - 1)]

	func mean() -> float:
		if errors.is_empty():
			return 0.0
		var t: float = 0.0
		for e in errors:
			t += e
		return t / float(errors.size())


var _model: TrackModel
var _surfaces: SurfaceSet
var _query: CollisionQuery
var _baked: Bake.BakeResult
var _roads: Array[TrackModel.Path] = []
var _kart_radius: float = 0.0
var _cursor: QueryCursor = QueryCursor.new()
var _ghit: GroundHit = GroundHit.new()
var _whit: WallHit = WallHit.new()
var _t_eval: float = 0.0
var _boundary_polys: Array[PackedVector2Array] = []
var _boundary_rects: Array[Rect2] = []
var _gate_spans: Array[Vector3] = []  # (path, from, to) of the drawbridge-style gate decks
var _case_memo: Dictionary = {}
## Kind of the last _frozen_stop result: "clamp", "fence", "hazard", "snap" or "none".
var _stop_kind: String = "none"
## Samples whose frozen stop is a hint-switch snap, per row name.
var _snaps: Dictionary = {}
## Opening flare zone samples: [id, frozen stop, mesh stop] (round 17).
var _flare_samples: Array = []
## Sample id of the planted check.
var _plant_id: String = ""
## XZ outline of the planted zone-lift triangle.
var _plant_tri: PackedVector2Array = PackedVector2Array()


func _initialize() -> void:
	quit(_run())


func _run() -> int:
	var plant: String = ""
	var dump: String = ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--plant="):
			plant = arg.substr(8)
		elif arg.begins_with("--dump="):
			dump = arg.substr(7)
	var data: TrackData = TrackLibrary.load_track(TRACK_ID)
	var doc: Dictionary = Bake.load_doc(JSON_PATH)
	_surfaces = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var allow: Dictionary = _load_allow()
	var kart: VehicleStats = load(KART_STATS_PATH) as VehicleStats
	if data == null or doc.is_empty() or _surfaces == null or walls == null or allow.has("_error") or kart == null:
		print("MISSING input: track %s, JSON %s (run tools/legacy_track_export.gd), core registries, %s (%s), %s" % [
				TRACK_ID, JSON_PATH, ALLOW_PATH, allow.get("_error", "ok"), KART_STATS_PATH])
		return 2
	_kart_radius = kart.radius
	_model = TrackModel.new(data)
	_roads = [_model.main]
	_roads.append_array(_model.branches)
	var hazards: HazardManager = HazardManager.new()
	hazards.setup(_model)
	_t_eval = _gate_time(hazards)
	hazards.free()
	_baked = Bake.bake_doc(doc, _surfaces, walls)
	if not _baked.problem.is_empty():
		print("FAIL bake: %s" % _baked.problem)
		return 1
	if plant == "no-walls":
		# Planted fail: every wall shape keeps one triangle far outside the track (the layout stays valid).
		var far: Vector3 = Vector3(1.0e4, -100.0, 1.0e4)
		var planted: Array[PackedVector3Array] = []
		for f in _baked.data.wall_faces:
			planted.append(PackedVector3Array([far, far + Vector3.RIGHT, far + Vector3.BACK]))
		_baked.data.wall_faces = planted
	elif plant == "zone-lift":
		pass
	elif plant == "snap-wall" or plant == "flare-edge":
		# Planted negatives: a real wall across the ray of a snap sample (snap-wall), or a wall 1 m into the
		# road on the ray of the sample just outside an opening flare zone (flare-edge).
		pass
	elif not plant.is_empty():
		print("unknown --plant=%s (no-walls, snap-wall, flare-edge or zone-lift)" % plant)
		return 2
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(_baked.data, _surfaces, walls, Bake.PROBE_MAX_DROP)
	if not checked.problem.is_empty():
		print("FAIL checked_query: %s" % checked.problem)
		return 1
	_query = checked.query
	if plant == "zone-lift":
		_query.dispose()
		var lifted: String = _plant_zone_lift(doc)
		if not lifted.begins_with("ok"):
			print("FAIL plant zone-lift: %s" % lifted)
			return 2
		print("PLANTED zone-lift: %s" % lifted)
		checked = CollisionBootCheck.checked_query(_baked.data, _surfaces, walls, Bake.PROBE_MAX_DROP)
		if not checked.problem.is_empty():
			print("FAIL checked_query (planted): %s" % checked.problem)
			return 1
		_query = checked.query
	if plant == "snap-wall" or plant == "flare-edge":
		_query.dispose()
		var p_along: float = PLANT_SNAP_ALONG
		var p_at: float = PLANT_SNAP_AT
		if plant == "flare-edge":
			p_along = _flare_edge_along()
			var wte: Dictionary = _wall_truth(_model.main, p_along, 1)
			p_at = float(wte["truth"]) - PLANT_INTO_ROAD
			_plant_id = "wall|-1|%.2f|+1" % p_along
		else:
			_plant_id = "wall|-1|%.2f|+1" % PLANT_SNAP_ALONG
		var wt0: Dictionary = _wall_truth(_model.main, p_along, 1)
		var pc: Vector2 = (wt0["c"] as Vector2) + (wt0["dir"] as Vector2) * p_at
		var tv: Vector2 = Vector2(-(wt0["dir"] as Vector2).y, (wt0["dir"] as Vector2).x)
		var y0: float = float(wt0["yc"])
		var a0: Vector3 = Vector3(pc.x - tv.x, y0 - 1.0, pc.y - tv.y)
		var a1: Vector3 = Vector3(pc.x + tv.x, y0 - 1.0, pc.y + tv.y)
		var b0: Vector3 = Vector3(pc.x - tv.x, y0 + 3.0, pc.y - tv.y)
		var b1: Vector3 = Vector3(pc.x + tv.x, y0 + 3.0, pc.y + tv.y)
		var faces0: PackedVector3Array = _baked.data.wall_faces[0]
		# Both windings: the planted quad blocks from either side.
		faces0.append_array(PackedVector3Array([a0, b0, a1, a1, b0, b1, a0, a1, b0, a1, b1, b0]))
		var planted_faces: Array[PackedVector3Array] = _baked.data.wall_faces.duplicate()
		planted_faces[0] = faces0
		_baked.data.wall_faces = planted_faces
		checked = CollisionBootCheck.checked_query(_baked.data, _surfaces, walls, Bake.PROBE_MAX_DROP)
		if not checked.problem.is_empty():
			print("FAIL checked_query (planted): %s" % checked.problem)
			return 1
		_query = checked.query
	_build_boundaries()
	var rows: Dictionary = {}
	for spec in [
		[ROW_H, true, HEIGHT_TOL], ["height: ramp-edge band", false, HEIGHT_TOL],
		[ROW_BAND, true, HEIGHT_TOL], ["height: drawbridge deck (mover)", false, HEIGHT_TOL],
		[ROW_S, true, 0.0], ["surface: boundary band", false, 0.0], ["surface: drawbridge deck (mover)", false, 0.0],
		[ROW_W, true, WALL_TOL], [ROW_OPEN, true, WALL_TOL], [ROW_JUNCTION, true, WALL_TOL], [ROW_NO_BARRIER, true, WALL_TOL],
		[ROW_FLARE, false, WALL_TOL], [ROW_KART, false, WALL_TOL], [ROW_WALL_AT, false, WALL_TOL],
	]:
		var r: Row = Row.new()
		r.name = spec[0]
		r.gated = spec[1]
		r.tol = spec[2]
		rows[r.name] = r
	var by_source: Dictionary = {}
	var n_deck: int = 0
	var n_zone: int = 0
	if plant.is_empty() or plant == "zone-lift":
		n_deck = _deck_samples(rows, by_source)
		n_zone = _zone_samples(rows, by_source)
	var n_wall: int = 0 if plant == "zone-lift" else _wall_samples(rows)
	var gate: Dictionary = _gate(rows, allow)
	if not dump.is_empty():
		# Every unlisted gated failure, one per line (row | text), for offline triage.
		var df: FileAccess = FileAccess.open(dump, FileAccess.WRITE)
		if df != null:
			for u in gate["unlisted"]:
				df.store_line("%s | %s" % [(u[0] as Row).name, u[2]])
			df.close()
	var text: String = _report(rows, by_source, n_deck, n_zone, n_wall, gate, allow)
	_query.dispose()
	if not plant.is_empty():
		print("PLANTED %s: %s, no report written" % [plant, "height / surface rows only" if plant == "zone-lift" else "wall rows only"])
		for name in ([ROW_H, ROW_BAND, ROW_S] if plant == "zone-lift" else [ROW_W, ROW_OPEN, ROW_JUNCTION, ROW_NO_BARRIER]):
			var r: Row = rows[name]
			print("  %s: %d samples, %d out of tolerance, %d misses" % [name, r.count(), r.fails, r.misses])
		if plant == "zone-lift":
			# The verdict: band-row failures under the planted triangle (the wall rows are not sampled, so the
			# wall allow-list entry shows as stale and the exit is 1 in any case).
			var under: int = 0
			for u in gate["unlisted"]:
				if (u[0] as Row).name == ROW_BAND and Geometry2D.is_point_in_polygon(_sample_xz(str(u[2])), _plant_tri):
					under += 1
					print("  under the planted triangle: %s" % u[2])
			print("PLANTED zone-lift: %d unlisted band-row failures under the planted triangle -> the plant fails: %s" % [under, under > 0])
		if plant == "snap-wall" or plant == "flare-edge":
			var failed: bool = false
			for u in gate["unlisted"]:
				if str(u[1]) == _plant_id:
					failed = true
			print("PLANTED %s: planted wall on the ray of sample %s (outside every flare zone: %s) -> that sample fails: %s" % [plant, _plant_id,
					not _in_flare_zone(_model.main, int(_model.main.seg_t_at(float(_plant_id.split("|")[2])).x), 1), failed])
		print("GATE: %d unlisted gated failures, %d stale allow-list entries -> exit %d" % [
				(gate["unlisted"] as Array).size(), (gate["stale"] as Array).size(), int(gate["exit"])])
		return int(gate["exit"])
	print(text)
	var f: FileAccess = FileAccess.open(ProjectSettings.globalize_path(REPORT_PATH), FileAccess.WRITE)
	if f == null:
		print("FAIL cannot write %s" % REPORT_PATH)
		return 1
	f.store_string(text)
	f.close()
	return int(gate["exit"])


## The allow-list: sample id -> entry {id, row, jump, step_offset, reason}. {"_error": text} when the
## file is missing or malformed (an entry without every field is malformed).
static func _load_allow() -> Dictionary:
	var path: String = ProjectSettings.globalize_path(ALLOW_PATH)
	if not FileAccess.file_exists(path):
		return {"_error": "missing"}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary) or not (parsed as Dictionary).has("entries") or not (parsed["entries"] is Array):
		return {"_error": "not an object with an 'entries' array"}
	var out: Dictionary = {}
	for e in parsed["entries"]:
		if not (e is Dictionary):
			return {"_error": "an entry is not an object"}
		for key in ["id", "row", "jump", "step_offset", "reason"]:
			if not (e as Dictionary).has(key):
				return {"_error": "entry %s has no '%s'" % [e.get("id", "?"), key]}
		if str(e["reason"]).strip_edges().is_empty():
			return {"_error": "entry %s has an empty reason" % e["id"]}
		out[str(e["id"])] = e
	return out


## --plant=zone-lift: adds the frozen ground triangle of zone PLANT_LIFT_ZONE holding the band point (main,
## PLANT_LIFT_ALONG, side +1, PLANT_LIFT_IN inside the reach) back to the baked ground, lifted so it sits
## PLANT_LIFT above the frozen deck there. Returns "ok ..." with what was planted, or the problem.
func _plant_zone_lift(doc: Dictionary) -> String:
	var road: TrackModel.Path = _model.main
	var seg: int = road.segment_at(PLANT_LIFT_ALONG)
	var t: float = (PLANT_LIFT_ALONG - road.cumulative[seg]) / (road.cumulative[seg + 1] - road.cumulative[seg])
	var a: Vector2 = road.points[seg]
	var b: Vector2 = road.points[(seg + 1) % road.points.size()]
	var tan2: Vector2 = (b - a).normalized()
	var reach: float = road.half_at(seg, t) + road.curb
	var p: Vector2 = a.lerp(b, t) + Vector2(-tan2.y, tan2.x) * (reach - PLANT_LIFT_IN)
	var q: TrackModel.Query = _model.query(p, -1)
	if not q.on_deck:
		return "band point (%.2f, %.2f) is not on the deck" % [p.x, p.y]
	for z in doc["zones"]:
		if str(z["id"]) != PLANT_LIFT_ZONE:
			continue
		var sid: int = _surfaces.type_of(StringName(str(z["kind"]))).id
		var r: Bake.Region = Bake._zone_region(z, sid)
		for k in range(0, r.triangles.size(), 3):
			var tri: PackedVector2Array = PackedVector2Array([r.polygon[r.triangles[k]], r.polygon[r.triangles[k + 1]], r.polygon[r.triangles[k + 2]]])
			if not Geometry2D.point_is_inside_triangle(p, tri[0], tri[1], tri[2]):
				continue
			var lift: float = q.support + PLANT_LIFT - Bake._zone_height(r, p)
			var v: Array[Vector3] = []
			for e in 3:
				var h: float = r.vertex_heights[r.triangles[k + e]] if not r.vertex_heights.is_empty() else r.flat_height
				v.append(Vector3(tri[e].x, h + lift, tri[e].y))
			var faces: PackedVector3Array = _baked.data.ground_faces
			Bake._facing_tri(faces, v[0], v[1], v[2], Vector3.UP)
			_baked.data.ground_faces = faces
			var surf: PackedInt32Array = _baked.data.surface_of_face
			surf.append(sid)
			_baked.data.surface_of_face = surf
			_plant_tri = tri
			return "ok: zone %s triangle %s lifted %+.3f m (%.2f m over the deck at (%.2f, %.2f), main along %.2f, lateral %.2f)" % [
					PLANT_LIFT_ZONE, str(tri), lift, PLANT_LIFT, p.x, p.y, PLANT_LIFT_ALONG, q.lateral]
	return "no %s triangle holds (%.2f, %.2f)" % [PLANT_LIFT_ZONE, p.x, p.y]


## XZ of a height sample from its report text ("... at (x, z), path ...").
static func _sample_xz(text: String) -> Vector2:
	var i: int = text.find(" at (")
	if i < 0:
		return Vector2.INF
	var j: int = text.find(")", i)
	var parts: PackedStringArray = text.substr(i + 5, j - i - 5).split(",")
	return Vector2(float(parts[0]), float(parts[1]))


## First tick time at which every gate is idle and fully down (progress 0).
func _gate_time(hazards: HazardManager) -> float:
	for k in GATE_SCAN_TICKS:
		var t: float = float(k) * SIM_DT
		var down: bool = true
		for i in hazards.count():
			var m: TrackMover = hazards.mover(i)
			if m.kind == &"gate" and hazards.progress_at(m, t) > 0.0:
				down = false
		if down:
			return t
	return 0.0


func _build_boundaries() -> void:
	for i in _model.zone_polygons.size():
		_boundary_polys.append(_model.zone_polygons[i])
	for i in _model.pad_centers.size():
		var c: Vector2 = _model.pad_centers[i]
		var t: Vector2 = _model.pad_dirs[i]
		var h: Vector2 = _model.pad_halves[i]
		var n: Vector2 = Vector2(-t.y, t.x)
		_boundary_polys.append(PackedVector2Array([c - t * h.x - n * h.y, c + t * h.x - n * h.y, c + t * h.x + n * h.y, c - t * h.x + n * h.y]))
	for poly in _boundary_polys:
		var r: Rect2 = Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			r = r.expand(p)
		_boundary_rects.append(r.grow(SURFACE_BAND))
	for m in _model.data.movers:
		if m.kind == &"gate" and m.hit_effect != &"stop":
			var pi: int = TrackModel.MAIN_PATH if m.path == &"main" else _model.branch_index(m.path)
			_gate_spans.append(Vector3(pi, m.path_from, m.path_to))


## Distance (m) from [param p] to the nearest zone or pad outline (INF when none is within the band).
func _region_edge_distance(p: Vector2) -> float:
	var best: float = INF
	for i in _boundary_polys.size():
		if not _boundary_rects[i].has_point(p):
			continue
		var poly: PackedVector2Array = _boundary_polys[i]
		for k in poly.size():
			best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, poly[k], poly[(k + 1) % poly.size()])))
	return best


## Distance (m), in the road's (along, lateral) frame, from query [param q] to the outline of the
## nearest ramp on its road (INF when none).
func _ramp_edge_distance(q: TrackModel.Query) -> float:
	var best: float = INF
	for i in _model.ramp_paths.size():
		if _model.ramp_paths[i] != q.path:
			continue
		var u: float = q.along - _model.ramp_from[i]
		if q.path == TrackModel.MAIN_PATH:
			u = wrapf(u, -_model.length * 0.5, _model.length * 0.5)
		var du: float = maxf(-u, u - _model.ramp_len[i])
		var d: float
		if _model.ramp_half[i] > 0.0:
			var dl: float = absf(q.lateral - _model.ramp_lat[i]) - _model.ramp_half[i]
			d = Vector2(maxf(du, 0.0), maxf(dl, 0.0)).length() if (du > 0.0 or dl > 0.0) else -maxf(du, dl)
		else:
			d = absf(du)
		best = minf(best, absf(d))
	return best


func _in_gate_span(q: TrackModel.Query) -> bool:
	for g in _gate_spans:
		if int(g.x) == q.path and q.along >= g.y - HEIGHT_BAND and q.along <= g.z + HEIGHT_BAND:
			return true
	return false


## The frozen surface id at [param p] for a kart held at [param h] (core ids).
func _frozen_surface(p: Vector2, h: float, q: TrackModel.Query) -> int:
	if q.ramp_rise > 0.0 and q.on_deck:
		return _surfaces.type_of(Bake.KIND_RAMP).id
	if _model.pad_at(p, h) >= 0:
		return _surfaces.type_of(Bake.KIND_PAD).id
	var t: SurfaceType = _model.surface_type_at(p, h)
	if t != null:
		return _surfaces.type_of(t.kind).id
	return _surfaces.type_of(Bake.KIND_ROAD).id


## Compares one height / surface sample [param id] at [param p] (a kart at about [param y_ref]).
func _sample(p: Vector2, y_ref: float, source: String, id: String, rows: Dictionary, by_source: Dictionary) -> void:
	var q: TrackModel.Query = _model.query(p, -1, y_ref)
	var h_true: float = q.support
	var s_true: int = _frozen_surface(p, h_true, q)
	var hit: bool = _query.cast_ground(_cursor, Vector3(p.x, h_true + RAY_START, p.y), Vector3.DOWN, RAY_START + RAY_DROP, _t_eval, _ghit)
	var err: float = _ghit.point.y - h_true if hit else INF
	var where: String = "[%s] %s at (%.2f, %.2f), path %d along %.2f lateral %.2f, spline %.3f" % [id, source, p.x, p.y, q.path, q.along, q.lateral, h_true]
	var reach: float = q.half_width + _model.path_of(q.path).curb
	var gate: bool = _in_gate_span(q)
	var ramp_d: float = _ramp_edge_distance(q)
	var open_edge: bool = q.wall_offset > reach + JUNCTION_EPS and absf(q.distance - reach) < HEIGHT_BAND
	var hrow: String = ROW_H
	if gate:
		hrow = "height: drawbridge deck (mover)"
	elif ramp_d < HEIGHT_BAND:
		hrow = "height: ramp-edge band"
	elif open_edge:
		hrow = ROW_BAND
	var shown: String = "%s (signed %+.4f)" % [where, err] if is_finite(err) else where
	(rows[hrow] as Row).add(err, shown, "height|%s" % id, ["height", p, y_ref, _ghit.point if hit else Vector3.INF])
	if hrow == ROW_H:
		if not by_source.has(source):
			var r: Row = Row.new()
			r.name = source
			r.tol = HEIGHT_TOL
			by_source[source] = r
		(by_source[source] as Row).add(err, shown)
	var srow: String = ROW_S
	if gate:
		srow = "surface: drawbridge deck (mover)"
	elif minf(_region_edge_distance(p), ramp_d) < SURFACE_BAND or open_edge:
		srow = "surface: boundary band"
	var s_mesh: int = _ghit.surface_id if hit else -1
	(rows[srow] as Row).add_match(s_mesh == s_true, "%s: spline id %d, mesh id %d" % [where, s_true, s_mesh], "surface|%s" % id)


func _deck_samples(rows: Dictionary, by_source: Dictionary) -> int:
	var areas: PackedFloat64Array = PackedFloat64Array()
	var total: float = 0.0
	for road in _roads:
		var w: float = 0.0
		for i in road.half.size():
			w += 2.0 * (road.half[i] + road.curb)
		var a: float = road.length * w / float(road.half.size())
		areas.append(a)
		total += a
	var n_all: int = 0
	for ri in _roads.size():
		var road: TrackModel.Path = _roads[ri]
		var n: int = int(round(float(DECK_SAMPLES) * areas[ri] / total))
		var source: String = "deck %s" % ("main" if road.index < 0 else String(road.id))
		for k in n:
			var u: float = fposmod(0.5 + float(k) * R2_A1, 1.0)
			var v: float = fposmod(0.5 + float(k) * R2_A2, 1.0)
			var along: float = u * road.length
			var st: Vector2 = road.seg_t_at(along)
			var seg: int = int(st.x)
			var ab: Vector2 = road.points[(seg + 1) % road.points.size()] - road.points[seg]
			var nrm: Vector2 = Vector2(-ab.y, ab.x).normalized()
			var reach: float = road.half_at(seg, st.y) + road.curb
			var lat: float = (2.0 * v - 1.0) * reach
			var p: Vector2 = road.point_at(along) + nrm * lat
			_sample(p, road.surface_y(seg, st.y, lat), source, "%s#%d" % [source, k], rows, by_source)
			n_all += 1
	return n_all


func _zone_samples(rows: Dictionary, by_source: Dictionary) -> int:
	var ground: Array[int] = []
	for zi in _model.zone_polygons.size():
		if not _model.zone_types[zi].on_road:
			ground.append(zi)
	if ground.is_empty():
		return 0
	var n_all: int = 0
	@warning_ignore("integer_division")
	var per_zone: int = ZONE_SAMPLES / ground.size()
	for zi in ground:
		var b: Rect2 = _model.zone_bounds[zi]
		var poly: PackedVector2Array = _model.zone_polygons[zi]
		var got: int = 0
		var k: int = 0
		while got < per_zone and k < per_zone * ZONE_TRIES:
			var p: Vector2 = b.position + b.size * Vector2(fposmod(0.5 + float(k) * R2_A1, 1.0), fposmod(0.5 + float(k) * R2_A2, 1.0))
			k += 1
			if not Geometry2D.is_point_in_polygon(p, poly):
				continue
			var source: String = "zone %s" % _model.zone_ids[zi]
			_sample(p, _model.zone_height_at(zi, p), source, "%s#%d" % [source, k - 1], rows, by_source)
			got += 1
			n_all += 1
	return n_all


## Along (m) of the main +1 wall sample PLANT_EDGE_BACK samples before the first opening flare zone (the planted check).
func _flare_edge_along() -> float:
	var k: int = 1
	while float(k) * WALL_SAMPLE_STEP < _model.main.length:
		var along: float = float(k) * WALL_SAMPLE_STEP
		if _in_flare_zone(_model.main, int(_model.main.seg_t_at(along).x), 1):
			return along - PLANT_EDGE_BACK * WALL_SAMPLE_STEP
		k += 1
	return 0.0


## True when segment [param seg] of [param road] is in an opening flare zone on [param side] (the bake's
## _is_flare on the frozen arrays: the segment or a neighbour has the side's opening bit, and the wall
## offset changes by more than Bake.FLARE_DW across the segment or a neighbour). Round 17.
func _in_flare_zone(road: TrackModel.Path, seg: int, side: int) -> bool:
	if road.opening.is_empty():
		return false
	var n: int = road.points.size()
	var bit: int = 1 if side > 0 else 2
	var near: bool = false
	var flare: bool = false
	for d in [-1, 0, 1]:
		var s: int = posmod(seg + d, n) if road.closed else seg + d
		if s < 0 or s >= n:
			continue
		if (road.opening[s] & bit) != 0:
			near = true
		if s < n - (0 if road.closed else 1) and absf(road.wall_at(s, 1.0, side) - road.wall_at(s, 0.0, side)) > Bake.FLARE_DW:
			flare = true
	return near and flare


## The frozen wall truth of [param road] at [param along] on [param side]:
## {row, truth, w (own barrier), w_sample (wall_at), c, dir, seg, t, yc}. The row decides the truth:
##   - held: the own frozen barrier along the ray (_frozen_barrier);
##   - opening (the segment or a neighbour has the side's opening bit), no barrier (the own excess never
##     turns positive within wall_at + WALL_SWEEP_EXTRA) and junction (the own barrier lies inside
##     another corridor at the level): the frozen stop (_frozen_stop).
func _wall_truth(road: TrackModel.Path, along: float, side: int) -> Dictionary:
	var sep: float = _model.data.level_separation
	var st: Vector2 = road.seg_t_at(along)
	var seg: int = int(st.x)
	var np: int = road.points.size()
	var ab: Vector2 = road.points[(seg + 1) % np] - road.points[seg]
	var nrm: Vector2 = Vector2(-ab.y, ab.x).normalized()
	var c: Vector2 = road.point_at(along)
	var yc: float = road.height_at(seg, st.y)
	var dir: Vector2 = nrm * float(side)
	var w_sample: float = road.wall_at(seg, st.y, side)
	var w: float = _frozen_barrier(road, c, dir, seg, w_sample + WALL_SWEEP_EXTRA)
	var bit: int = 1 if side > 0 else 2
	var near_open: bool = not road.opening.is_empty() and ((road.opening[seg] & bit) != 0 or (road.opening[(seg + 1) % np] & bit) != 0
			or (road.opening[(seg - 1 + np) % np] & bit) != 0)
	var row: String = ROW_W
	var truth: float = w
	if near_open:
		row = ROW_OPEN
	elif not is_finite(w):
		row = ROW_NO_BARRIER
	elif _junction(road, c + dir * w, yc, sep):
		row = ROW_JUNCTION
	var kind: String = "clamp"
	if row != ROW_W:
		truth = _frozen_stop(c, dir, seg, yc, w_sample + CLOSURE_REACH)
		kind = _stop_kind
	return {"kind": kind, "row": row, "truth": truth, "w": w, "w_sample": w_sample, "c": c, "dir": dir, "seg": seg, "t": st.y, "yc": yc}


func _wall_samples(rows: Dictionary) -> int:
	var n_all: int = 0
	for road in _roads:
		var steps: int = int(floor(road.length / WALL_SAMPLE_STEP))
		for k in steps:
			var along: float = float(k) * WALL_SAMPLE_STEP
			var st: Vector2 = road.seg_t_at(along)
			var seg: int = int(st.x)
			if (road.points[(seg + 1) % road.points.size()] - road.points[seg]).length_squared() <= 0.0:
				continue
			for side in [1, -1]:
				var wt: Dictionary = _wall_truth(road, along, side)
				var c: Vector2 = wt["c"]
				var dir: Vector2 = wt["dir"]
				var truth: float = wt["truth"]
				var w: float = wt["w"]
				var row: String = wt["row"]
				var in_flare: bool = _in_flare_zone(road, seg, side)
				if in_flare:
					# Opening flare zone (owner decision 2026-11-24): the mesh differs on purpose; reported, not gated.
					row = ROW_FLARE
				var id: String = "wall|%d|%.2f|%+d" % [road.index, along, side]
				var where: String = "[%s] path %d along %.2f side %+d, truth %.3f, own frozen barrier %.3f (wall_at %.3f)" % [
						id, road.index, along, side, truth, w, wt["w_sample"]]
				var from: Vector3 = Vector3(c.x, road.surface_y(seg, st.y, 0.0) + WALL_PROBE_LIFT, c.y)
				var far: float = (absf(truth) if is_finite(truth) else float(wt["w_sample"]) + CLOSURE_REACH) + WALL_SWEEP_EXTRA
				var to_xz: Vector2 = c + dir * far
				var to: Vector3 = Vector3(to_xz.x, road.surface_y(seg, st.y, far * float(side)) + WALL_PROBE_LIFT, to_xz.y)
				var err: float = INF
				var hit_off: float = INF
				var hitp: Vector3 = Vector3.INF
				if row != ROW_W and row != ROW_FLARE or (in_flare and str(wt["row"]) != ROW_W):
					# Frozen-stop rows: the probe follows the queried road's height (round 12).
					hit_off = _piecewise_sweep(c, dir, seg, float(wt["yc"]), far)
					if is_finite(hit_off) and (not is_finite(truth) or truth < 0.0 or hit_off < truth - WALL_TOL):
						# The mesh stops before the frozen truth: re-check the clamp at RECHECK_STEP within
						# RECHECK_SPAN of the mesh hit (a clamp region narrower than the march step, round 13).
						var near: float = _clamp_near(c, dir, seg, float(wt["yc"]), hit_off)
						if is_finite(near):
							truth = near
							where += ", frozen clamp found at %.3f by the 1 cm re-check" % near
					if is_finite(hit_off):
						hitp = _whit.point
						if is_finite(truth):
							err = hit_off - truth
						where += ", mesh stop %.3f (piecewise sweep, attr %d mover %d)" % [hit_off, _whit.wall_attr, _whit.collider_id]
				elif _query.sweep_walls(_cursor, from, to, WALL_PROBE_RADIUS, _t_eval, _whit) and not _whit.started_inside:
					hit_off = (Vector2(_whit.point.x, _whit.point.z) - c).dot(dir)
					hitp = _whit.point
					if is_finite(truth):
						err = hit_off - truth
					where += ", mesh hit %s attr %d mover %d" % [_whit.point, _whit.wall_attr, _whit.collider_id]
				elif _whit.started_inside:
					where += ", started inside (attr %d mover %d)" % [_whit.wall_attr, _whit.collider_id]
				if is_finite(truth) and truth < 0.0:
					# A hazard (the frozen kart enters it at -truth) or a hint-switch snap (SNAP_JUMP): no stop and
					# no wall before -truth; the mesh agrees when no wall stops it before.
					err = 0.0 if not is_finite(hit_off) or hit_off >= -truth - WALL_TOL else hit_off + truth
					if str(wt["kind"]) == "snap":
						_snaps[row] = int(_snaps.get(row, 0)) + 1
						where += ", frozen hint-switch snap at %.3f (no stop, no wall expected before it)" % -truth
					else:
						where += ", frozen kart enters a hazard at %.3f (no wall expected before it)" % -truth
				if not is_finite(truth):
					# Nothing stops the frozen kart within the search: the mesh agrees when it has no wall there
					# either (a miss, or a hit past the searched distance).
					var searched: float = float(wt["w_sample"]) + CLOSURE_REACH
					if not is_finite(hit_off) or hit_off > searched:
						err = 0.0
						where += ", no frozen stop within %.1f m and no mesh wall before it" % searched
					else:
						where += ", no frozen stop within %.1f m but the mesh stops at %.3f" % [searched, hit_off]
				var r: Row = rows[row]
				r.add(err, "%s (signed %+.4f)" % [where, err] if is_finite(err) else where, id, ["wall", road.index, along, side, hitp])
				if in_flare:
					_flare_samples.append([id, truth, hit_off])
				if row != ROW_W and is_finite(w):
					r.own_checked += 1
					if not is_finite(hit_off) or absf(hit_off - w) > WALL_TOL:
						r.own_absent += 1
				if row == ROW_W:
					var wa: float = hit_off - float(wt["w_sample"]) if is_finite(hit_off) else INF
					(rows[ROW_WALL_AT] as Row).add(wa, "%s (signed %+.4f)" % [where, wa] if is_finite(wa) else where)
					var ke: float = INF
					var kwhere: String = "[%s] path %d along %.2f side %+d, own frozen barrier %.3f, r %.2f" % [id, road.index, along, side, w, _kart_radius]
					if _query.sweep_walls(_cursor, from, to, _kart_radius, _t_eval, _whit) and not _whit.started_inside:
						ke = (Vector2(_whit.point.x, _whit.point.z) - c).dot(dir) - w
						kwhere += ", contact %s" % _whit.point
					elif _whit.started_inside:
						kwhere += ", started inside"
					(rows[ROW_KART] as Row).add(ke, "%s (signed %+.4f)" % [kwhere, ke] if is_finite(ke) else kwhere)
				n_all += 1
	return n_all


## Distance (m) from centre-line point [param c] along unit [param dir] to the frozen barrier: where
## the road's own excess (nearest centre-line point within the query window, TrackModel.Path.nearest,
## minus its wall offset there) first turns positive. INF when it stays inside up to [param reach].
## This is where the frozen kart's lateral clamp stops it, also on the inside of a turn or a taper.
func _frozen_barrier(road: TrackModel.Path, c: Vector2, dir: Vector2, seg: int, reach: float) -> float:
	var window: int = _model.data.query_window
	var prev: float = 0.0
	var s: float = WALL_MARCH
	while s <= reach:
		if road.nearest(c + dir * s, seg, window).excess > 0.0:
			var lo: float = prev
			var hi: float = s
			for it in WALL_BISECT:
				var mid: float = (lo + hi) * 0.5
				if road.nearest(c + dir * mid, seg, window).excess > 0.0:
					hi = mid
				else:
					lo = mid
			return (lo + hi) * 0.5
		prev = s
		s += WALL_MARCH
	return INF


## Where the frozen kart is stopped along the ray from [param c] (unit [param dir]), searched up to
## [param far] m: kart_sim._constrain_to_track with radius 0. Marching out with TrackModel.query(p, hint,
## [param yc]), the hint carried from step to step as the kart's segment hint (starting at [param seg]),
## the stop is the first point where the queried road's |lateral| exceeds its wall_offset (bisected), or
## the first zone fence crossing (zone_escape) reached while the query there is in an opening and off the
## deck; or, at a point in an opening, off the deck and off every zone, the hazard entry (returned
## NEGATIVE: the hazard takes the kart, no wall is expected before it) or the put-back point (a ground zone
## exists at the level). INF when nothing stops the ray within [param far].
func _frozen_stop(c: Vector2, dir: Vector2, seg: int, yc: float, far: float) -> float:
	_stop_kind = "none"
	var fences: Array = _fence_crossings(c, dir, far)
	var fi: int = 0
	var hint: int = seg
	var prev: float = 0.0
	var prev_hint: int = seg
	var s: float = WALL_MARCH
	while s <= far:
		while fi < fences.size() and (fences[fi] as Vector2).x <= s:
			var fc: Vector2 = fences[fi]
			fi += 1
			if fc.x <= prev:
				continue
			var qf: TrackModel.Query = _model.query(c + dir * fc.x, hint, yc)
			# zone_escape pushes the kart off the fence edges of the zone it is IN (its zi >= 0 branch): the
			# kart's zone is tested FENCE_SIDE before the edge, at its support there.
			var before: Vector2 = c + dir * maxf(fc.x - FENCE_SIDE, 0.0)
			var qb: TrackModel.Query = _model.query(before, hint, yc)
			if qf.in_opening and not qf.on_deck and _model.surface_zone_at(before, qb.support) == int(fc.y):
				_stop_kind = "fence"
				return fc.x
		var q: TrackModel.Query = _model.query(c + dir * s, hint, yc)
		if absf(q.lateral) <= q.wall_offset and q.in_opening and not q.on_deck and _model.surface_zone_at(c + dir * s, q.support) < 0:
			# zone_escape off every zone: over a hazard the hazard takes the kart (no wall expected before
			# it: returned negative). Elsewhere it only moves the kart onto the nearest zone edge (round 12
			# trace: 0.2-0.75 m), where the fences hold it: not a stop here.
			if _model.in_hazard_area(c + dir * s):
				_stop_kind = "hazard"
				return -s
		if absf(q.lateral) > q.wall_offset:
			var qp: TrackModel.Query = _model.query(c + dir * s, prev_hint, yc)
			if absf(qp.lateral) <= qp.wall_offset and absf(q.lateral) - q.wall_offset > SNAP_JUMP:
				_stop_kind = "snap"
				return -s
			_stop_kind = "clamp"
			var lo: float = prev
			var hi: float = s
			for it in WALL_BISECT:
				var mid: float = (lo + hi) * 0.5
				var qm: TrackModel.Query = _model.query(c + dir * mid, prev_hint, yc)
				if absf(qm.lateral) > qm.wall_offset:
					hi = mid
				else:
					lo = mid
			return (lo + hi) * 0.5
		prev = s
		prev_hint = hint
		hint = q.segment
		# Never farther than half the remaining room to the wall offset, so a clamp region narrower than
		# WALL_MARCH (a notch tip: 1 cm at main 167.75, round 13) is not stepped over.
		s += clampf((q.wall_offset - absf(q.lateral)) * 0.5, MIN_MARCH, WALL_MARCH)
	return INF


## The first frozen clamp (|lateral| > wall_offset on the hinted query, as _frozen_stop) within
## RECHECK_SPAN m of [param s_hit], marched at RECHECK_STEP m (the hint carried from the ray's start, in
## _frozen_stop's steps up to there); INF when there is none.
func _clamp_near(c: Vector2, dir: Vector2, seg: int, yc: float, s_hit: float) -> float:
	var hint: int = seg
	var s: float = 0.0
	var lo: float = maxf(s_hit - RECHECK_SPAN, 0.0)
	while s < lo:
		var q: TrackModel.Query = _model.query(c + dir * s, hint, yc)
		hint = q.segment
		s = minf(s + clampf((q.wall_offset - absf(q.lateral)) * 0.5, MIN_MARCH, WALL_MARCH), lo)
	s = lo
	while s <= s_hit + RECHECK_SPAN:
		var q: TrackModel.Query = _model.query(c + dir * s, hint, yc)
		hint = q.segment
		if absf(q.lateral) > q.wall_offset:
			return s
		s += RECHECK_STEP
	return INF


## Sweeps the mesh walls out along the ray from [param c] (unit [param dir]) up to [param far] m in
## SWEEP_PIECE m pieces, each at the surface height of the road TrackModel.query gives at the piece start
## (hinted from [param seg] as the kart is) plus WALL_PROBE_LIFT: the frozen clamp is 2.5D, so the probe
## follows the road the kart is on (a mesh wall stands at its own road's height). Returns the first hit's
## offset along the ray (INF when none) and leaves the hit in _whit; a piece that starts inside a wall
## counts as a hit at its start.
func _piecewise_sweep(c: Vector2, dir: Vector2, seg: int, yc: float, far: float) -> float:
	var hint: int = seg
	var s0: float = 0.0
	while s0 < far:
		var s1: float = minf(s0 + SWEEP_PIECE, far)
		var q: TrackModel.Query = _model.query(c + dir * s0, hint, yc)
		hint = q.segment
		var h: float = q.height + WALL_PROBE_LIFT
		var a: Vector2 = c + dir * s0
		var b: Vector2 = c + dir * s1
		if _query.sweep_walls(_cursor, Vector3(a.x, h, a.y), Vector3(b.x, h, b.y), WALL_PROBE_RADIUS, _t_eval, _whit):
			if _whit.started_inside:
				return s0
			return (Vector2(_whit.point.x, _whit.point.z) - c).dot(dir)
		s0 = s1
	return INF


## Every frozen zone fence edge (TrackModel.zone_fence_edges, what zone_escape pushes a kart off) the ray
## from [param c] (unit [param dir], up to [param far]) crosses, nearest first: Vector2(distance, zone index).
## Round 13: all of them (the first can be one the kart never meets off the deck), and no height filter
## (zone_escape uses the edges of the zone the kart is in; _frozen_stop tests that).
func _fence_crossings(c: Vector2, dir: Vector2, far: float) -> Array:
	var out: Array = []
	var b: Vector2 = c + dir * far
	for zi in _model.zone_fence_edges.size():
		var edges: PackedVector2Array = _model.zone_fence_edges[zi]
		for k in range(0, edges.size() - 1, 2):
			var x: Variant = Geometry2D.segment_intersects_segment(c, b, edges[k], edges[k + 1])
			if x != null:
				out.append(Vector2((x as Vector2).distance_to(c), zi))
	out.sort_custom(func(u: Vector2, v: Vector2) -> bool: return u.x < v.x)
	return out


func _junction(road: TrackModel.Path, wp: Vector2, y: float, sep: float) -> bool:
	for other in _roads:
		if other == road or not other.bounds.has_point(wp):
			continue
		var h: TrackModel.Hit = other.nearest_filtered(wp, y - sep, y + sep)
		if h != null and h.excess < -JUNCTION_EPS:
			return true
	return false


## Case analysis of failure [param where] of row [param r]: {jump, offset, leaf, step, text}. jump =
## the largest frozen change within CASE_PROBE m; step = jump > the row tolerance (a step-position
## residue: the sample is offset m from a frozen step line, found by bisection); leaf = the size (m)
## of the mesh triangle the probe hit (longest XZ edge of the ground triangle; the XZ chord of the
## wall triangle), -1 when unknown. Memoised.
func _case(r: Row, where: String) -> Dictionary:
	var key: String = r.name + "|" + where
	if _case_memo.has(key):
		return _case_memo[key]
	var out: Dictionary = {"jump": 0.0, "offset": -1.0, "local": 0.0, "leaf": -1.0, "step": false, "text": ""}
	if not r.cases.has(where):
		return out
	var c: Array = r.cases[where]
	if c[0] == "height":
		var p: Vector2 = c[1]
		var base: float = _model.query(p, -1, c[2]).support
		var dbest: Vector2 = Vector2.ZERO
		for d in [Vector2(CASE_PROBE, 0.0), Vector2(-CASE_PROBE, 0.0), Vector2(0.0, CASE_PROBE), Vector2(0.0, -CASE_PROBE)]:
			var j: float = absf(_model.query(p + d, -1, c[2]).support - base)
			if j > out["jump"]:
				out["jump"] = j
				dbest = d
		if out["jump"] > 0.0:
			var lo: float = 0.0
			var hi: float = 1.0
			for it in STEP_BISECT:
				var mid: float = (lo + hi) * 0.5
				if absf(_model.query(p + dbest * mid, -1, c[2]).support - base) > float(out["jump"]) * 0.5:
					hi = mid
				else:
					lo = mid
			out["offset"] = CASE_PROBE * (lo + hi) * 0.5
			var u: Vector2 = dbest / CASE_PROBE
			var at: Vector2 = p + u * float(out["offset"])
			out["local"] = absf(_model.query(at + u * STEP_WIDTH * 0.5, -1, c[2]).support - _model.query(at - u * STEP_WIDTH * 0.5, -1, c[2]).support)
		var hit: Vector3 = c[3]
		if hit.is_finite():
			out["leaf"] = _ground_leaf(hit)
	else:
		var road: TrackModel.Path = _model.path_of(c[1])
		var along: float = c[2]
		var side: int = c[3]
		# Stop distances by magnitude (round 16): a hazard or snap is returned negative as a "no wall
		# before it" sentinel, and its sign must not count as a jump.
		var base: float = absf(float(_wall_truth(road, along, side)["truth"]))
		var dbest: float = 0.0
		for da in [-CASE_PROBE, CASE_PROBE]:
			var v: float = absf(float(_wall_truth(road, along + da, side)["truth"]))
			var j: float = absf(v - base) if is_finite(v) and is_finite(base) else (0.0 if is_finite(v) == is_finite(base) else INF)
			if j > out["jump"]:
				out["jump"] = j
				dbest = da
		if out["jump"] > 0.0:
			var lo: float = 0.0
			var hi: float = 1.0
			for it in STEP_BISECT:
				var mid: float = (lo + hi) * 0.5
				var v: float = absf(float(_wall_truth(road, along + dbest * mid, side)["truth"]))
				var moved: bool = is_finite(v) != is_finite(base) or (is_finite(v) and absf(v - base) > float(out["jump"]) * 0.5)
				if moved:
					hi = mid
				else:
					lo = mid
			out["offset"] = CASE_PROBE * (lo + hi) * 0.5
			var sgn: float = signf(dbest)
			var va: float = absf(float(_wall_truth(road, along + sgn * (float(out["offset"]) + STEP_WIDTH * 0.5), side)["truth"]))
			var vb: float = absf(float(_wall_truth(road, along + sgn * (float(out["offset"]) - STEP_WIDTH * 0.5), side)["truth"]))
			out["local"] = absf(va - vb) if is_finite(va) and is_finite(vb) else (0.0 if is_finite(va) == is_finite(vb) else INF)
		var hit: Vector3 = c[4]
		if hit.is_finite():
			out["leaf"] = _wall_leaf(hit)
	# A step, not a steep ramp: the frozen value changes by more than the tolerance across STEP_WIDTH m
	# around the located line too (round 12; a linear ramp shows its offset at exactly CASE_PROBE / 2).
	out["step"] = float(out["jump"]) > r.tol and float(out["local"]) > r.tol
	out["text"] = " -> frozen jump within %.2f m: %.4f, step-line offset %s, change across %.4f m there %.4f, leaf %s -> %s" % [CASE_PROBE, out["jump"],
			("%.4f m" % out["offset"]) if out["offset"] >= 0.0 else "none", STEP_WIDTH, out["local"], ("%.3f m" % out["leaf"]) if out["leaf"] >= 0.0 else "unknown",
			"step-position residue" if out["step"] else ("steep ramp, not a step (bake error)" if float(out["jump"]) > r.tol else "bake error (frozen smooth here)")]
	_case_memo[key] = out
	return out


## Longest XZ edge (m) of the ground triangle holding [param hit] (within LEAF_MATCH in height); -1 if none.
func _ground_leaf(hit: Vector3) -> float:
	var f: PackedVector3Array = _baked.data.ground_faces
	var p: Vector2 = Vector2(hit.x, hit.z)
	var best: float = -1.0
	for i in range(0, f.size() - 2, 3):
		var a: Vector2 = Vector2(f[i].x, f[i].z)
		var b: Vector2 = Vector2(f[i + 1].x, f[i + 1].z)
		var cc: Vector2 = Vector2(f[i + 2].x, f[i + 2].z)
		if p.x < minf(a.x, minf(b.x, cc.x)) - LEAF_MATCH or p.x > maxf(a.x, maxf(b.x, cc.x)) + LEAF_MATCH:
			continue
		if p.y < minf(a.y, minf(b.y, cc.y)) - LEAF_MATCH or p.y > maxf(a.y, maxf(b.y, cc.y)) + LEAF_MATCH:
			continue
		var den: float = (b - a).cross(cc - a)
		if absf(den) <= 0.0:
			continue
		var u: float = (p - a).cross(cc - a) / den
		var v: float = (b - a).cross(p - a) / den
		if u < -LEAF_MATCH or v < -LEAF_MATCH or u + v > 1.0 + LEAF_MATCH:
			continue
		var h: float = f[i].y + (f[i + 1].y - f[i].y) * u + (f[i + 2].y - f[i].y) * v
		if absf(h - hit.y) > LEAF_MATCH:
			continue
		best = maxf(best, maxf(a.distance_to(b), maxf(b.distance_to(cc), cc.distance_to(a))))
	return best


## XZ chord length (m) of the wall triangle under [param hit] (its XZ footprint within LEAF_MATCH of
## the hit, the hit inside its height range); the smallest such, -1 if none.
func _wall_leaf(hit: Vector3) -> float:
	var p: Vector2 = Vector2(hit.x, hit.z)
	var best: float = INF
	for faces in _baked.data.wall_faces:
		for i in range(0, faces.size() - 2, 3):
			var v: Array[Vector2] = [Vector2(faces[i].x, faces[i].z), Vector2(faces[i + 1].x, faces[i + 1].z), Vector2(faces[i + 2].x, faces[i + 2].z)]
			var lo_y: float = minf(faces[i].y, minf(faces[i + 1].y, faces[i + 2].y))
			var hi_y: float = maxf(faces[i].y, maxf(faces[i + 1].y, faces[i + 2].y))
			if hit.y < lo_y - LEAF_MATCH or hit.y > hi_y + LEAF_MATCH:
				continue
			var a: Vector2 = v[0]
			var b: Vector2 = v[1]
			for e in [[v[0], v[1]], [v[1], v[2]], [v[0], v[2]]]:
				if (e[0] as Vector2).distance_squared_to(e[1]) > a.distance_squared_to(b):
					a = e[0]
					b = e[1]
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) > LEAF_MATCH:
				continue
			best = minf(best, a.distance_to(b))
	return best if is_finite(best) else -1.0


## The gate over every gated row: {"unlisted": [[row, id, text, case]], "listed": [[id, row, case]],
## "stale": [[id, why]], "exit": 0 or 1}. A gated failure passes only when the allow-list holds its id
## for its row and it is a step-position residue whose jump and step-line offset match within
## ALLOW_MATCH; any listed entry that does not reproduce that way is stale.
func _gate(rows: Dictionary, allow: Dictionary) -> Dictionary:
	var unlisted: Array = []
	var seen: Dictionary = {}
	for r: Row in rows.values():
		if not r.gated:
			continue
		for f in r.fail_list:
			if allow.has(f[0]):
				seen[f[0]] = [r, f[1]]
			else:
				unlisted.append([r, f[0], f[1]])
	var listed: Array = []
	var stale: Array = []
	var ids: Array = allow.keys()
	ids.sort()
	for id in ids:
		var e: Dictionary = allow[id]
		if not seen.has(id):
			stale.append([id, "listed but no longer fails"])
			continue
		var r: Row = seen[id][0]
		var cs: Dictionary = _case(r, seen[id][1])
		if str(e["row"]) != r.name:
			stale.append([id, "listed for row '%s', fails in '%s'" % [e["row"], r.name]])
		elif not cs["step"]:
			stale.append([id, "not a step-position residue now (frozen jump %.4f <= tolerance)%s" % [cs["jump"], cs["text"]]])
		elif absf(float(cs["jump"]) - float(e["jump"])) > ALLOW_MATCH or absf(float(cs["offset"]) - float(e["step_offset"])) > ALLOW_MATCH:
			stale.append([id, "jump %.4f / offset %.4f now, listed %.4f / %.4f" % [cs["jump"], cs["offset"], float(e["jump"]), float(e["step_offset"])]])
		else:
			listed.append([id, r.name, cs, seen[id][1]])
	return {"unlisted": unlisted, "listed": listed, "stale": stale, "exit": 0 if unlisted.is_empty() and stale.is_empty() else 1}


func _report(rows: Dictionary, by_source: Dictionary, n_deck: int, n_zone: int, n_wall: int, gate: Dictionary, allow: Dictionary) -> String:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("# Spline-vs-mesh equivalence: %s (core-rebuild story 008)" % TRACK_ID)
	lines.append("")
	lines.append("Generated by `tools/spline_mesh_equivalence.gd` (headless, deterministic: R2 sample sequence, no clock).")
	lines.append("Spline = the frozen `TrackModel` run live. Mesh = `tools/legacy_test_bake.gd` from `%s`, queried through" % JSON_PATH.trim_prefix("res://"))
	lines.append("`CollisionBootCheck.checked_query` and the public `cast_ground` / `sweep_walls` API at t = %.4f s (every gate down)." % _t_eval)
	lines.append("")
	lines.append("Samples: %d deck + %d zone = %d height / surface samples; %d wall samples (every %.2f m, both sides, every path)." % [n_deck, n_zone, n_deck + n_zone, n_wall, WALL_SAMPLE_STEP])
	lines.append("Bake: %s" % JSON.stringify(_baked.stats))
	for note in _baked.notes:
		lines.append("Bake note: %s" % note)
	lines.append("")
	lines.append("## Tolerances (set by this story)")
	lines.append("")
	lines.append("- Height: |mesh - spline| <= %.3f m on every held sample. The bake puts every deck vertex exactly on the frozen surface, so the only error is the planar triangle between vertices <= %.1f m apart against the frozen bank and corner fans; %.0f cm is under a tenth of the kart's suspension travel and far under the 3 m level separation." % [HEIGHT_TOL, Bake.ALONG_STEP, HEIGHT_TOL * 100.0])
	lines.append("- Surface id: must match on every held sample, i.e. every sample farther than %.2f m from a zone, pad or ramp outline. The bake clips deck triangles exactly to zone and pad outlines, so only the cross-section interpolation (lerped mitred normals vs the frozen perpendicular projection) and the ramp wedge cells can move an outline; %.2f m is a quarter of a kart width." % [SURFACE_BAND, SURFACE_BAND])
	lines.append("- Wall offset: |mesh - truth| <= %.3f m on every sample of the four gated wall rows. The mesh wall vertices sit on the frozen offset; the chord between mitred vertices <= %.2f m apart deviates by w(1 - cos) of the half turn per sample." % [WALL_TOL, Bake.WALL_STEP])
	lines.append("- Wall probe: a %.3f m sphere for the gated rows. It measures the wall offset along the sweep ray, not kart contact: a sphere touches a wall that runs nearly along the ray (a steep taper, or the side of a frozen notch) with its side, up to r / sin(angle) early (0.1 m: about 0.32 m at 17 degrees on the drawbridge; 0.01 m: 0.254 m at main 763.25, where a notch wall runs 8 mm from the ray), which is the probe, not the mesh. Kart contact is the non-gated kart-radius row (r = %.2f m, `%s`)." % [WALL_PROBE_RADIUS, _kart_radius, KART_STATS_PATH.trim_prefix("res://")])
	lines.append("- Not held (band rows, reported only): samples within %.2f m of a ramp edge (a frozen height step), and the drawbridge deck (a rigid mover box in the mesh by design, a road-following deck in the frozen game)." % HEIGHT_BAND)
	lines.append("- **%s** (gated at the height tolerance since round 18): samples within %.2f m of a deck edge over an open drop. Round 18 (B2) fixed its cause: the off-road zone ground was baked unclipped, so where a zone polygon overlaps a deck at its open edge (main 97-104, tourney_turf) the zone's large planar triangles sat up to 0.13 m above the deck, while the frozen query gives a point on the deck the deck's height. The bake now clips the zone ground by the deck cells at its level (planted check `--plant=zone-lift`: one such triangle put back 0.10 m over the deck must fail)." % [ROW_BAND, HEIGHT_BAND])
	lines.append("")
	lines.append("### Wall rows: the frozen truth of each row and why")
	lines.append("")
	lines.append("- **%s**: the own frozen barrier along the ray (where the frozen lateral clamp stops the kart)." % ROW_W)
	lines.append("- **Frozen stop** (the truth of the next three rows, round 11): kart_sim._constrain_to_track clamps the kart at |lateral| > wall_offset - radius on whichever road TrackModel.query gives it (in an opening the extractor's wall_offset is the widened one), and, in an opening off the deck, zone_escape holds it at the zone fence edges. The tool marches that query out along the ray (radius 0, the kart's segment hint carried along) to the first clamp, or to the first fence crossing in an opening off the deck. Traced by hand in round 11 (diag11.gd) at main 167.75 / 168.0 side -1, main 175.0 side -1 and main 25.0 side +1: the query hands the kart to the drawbridge or holds it at the opening's widened offset, as the march does.")
	lines.append("- Frozen stop in an opening off the deck and off every zone (zone_escape): over a hazard (the moat) the hazard takes the kart, so no wall is expected before the hazard entry (a mesh miss, or a hit at or past it, agrees); elsewhere zone_escape only moves the kart onto the nearest zone edge (0.2-0.75 m in the round 12 trace), where the fences hold it, so that is not a stop. Traced in rounds 11-12 (diag11b.gd, diag12.gd) at drawbridge 22.0 / 50.0 side +1, main 230.0 / 199.5 / 1090.5 / 1121.0 side -1 and main 25.0 / 106.5 side +1.")
	lines.append("- **Opening flare zone: the mesh differs on purpose** (owner decision 2026-11-24, round 17). The owner decided that the old game is a reference only and that frozen artefacts are not copied. At an opening's flared end the frozen clamp depends on the query's segment-hint history (the kart's per-tick positions), not on position, so it is an artefact: the bake builds a clean wall there (the frozen wall offset blended along the segment) and the samples on those flare segments (the segment or a neighbour at an opening, wall offset changing by more than %.1f m) are reported in their own row, not gated. Every other tolerance and gate is unchanged; planted check `--plant=flare-edge` (a wall 1 m into the road just outside a zone must fail)." % Bake.FLARE_DW)
	lines.append("- **Hint-switch snap** (owner decision 2026-11-24, option c): at an opening's flared end the frozen kart can run on until the hinted query leaves the opening's segments, where the clamp throws it about 30 m back in one tick. A first clamp that exists only under the new hint and would move the kart more than %.1f m is that teleport, not a wall: no stop and no wall is expected before it (a mesh miss, or a hit at or past it, agrees; a mesh wall before it fails: planted check `--plant=snap-wall`). Not allow-listed: a named rule. Snap samples per row: %s." % [SNAP_JUMP, JSON.stringify(_snaps)])
	lines.append("- Frozen-stop rows are swept piecewise (%.1f m pieces, each at the queried road's surface height + %.1f m): the frozen clamp is 2.5D, and a ray that crosses onto a road at another height (secret_passage at y 8 onto main, whose far wall is lower) must follow that road's height to meet its wall." % [SWEEP_PIECE, WALL_PROBE_LIFT])
	lines.append("- **%s** (gated): the segment or a neighbour has the side's opening bit. The bake keeps the road wall at the opening's widened offset (the frozen clamp) and bakes the zone fences." % ROW_OPEN)
	lines.append("- **%s** (gated): the own barrier lies more than %.2f m inside another road's corridor at the level, so the frozen query can hand the kart to that road; the bake drops the own wall there." % [ROW_JUNCTION, JUNCTION_EPS])
	lines.append("- **%s** (gated): the own frozen excess never turns positive within wall_at + %.1f m along the ray (the ray runs along the road)." % [ROW_NO_BARRIER, WALL_SWEEP_EXTRA])
	lines.append("- **%s** (diagnostic): held-row samples swept with the kart radius; contact point against the own frozen barrier. Shows the side-contact effect, not gated." % ROW_KART)
	lines.append("- **%s** (diagnostic): the held-row mesh hit against wall_at at the sample (the nominal offset), which differs from the barrier along the ray on turn insides and tapers; not gated." % ROW_WALL_AT)
	lines.append("")
	lines.append("## Results")
	lines.append("")
	lines.append("| Row | Gated | Samples | Out of tolerance | Misses | Max | p99 | p99.9 | Mean |")
	lines.append("|---|---|---|---|---|---|---|---|---|")
	for r: Row in rows.values():
		lines.append("| %s | %s | %d | %d | %d | %.4f | %.4f | %.4f | %.5f |" % [r.name, "yes" if r.gated else "no", r.count(), r.fails, r.misses, r.pct(1.0), r.pct(0.99), r.pct(0.999), r.mean()])
	lines.append("")
	lines.append("Frozen-stop rows against the own frozen barrier (no mesh wall within %.2f m of it; the old 'misses'):" % WALL_TOL)
	for name in [ROW_OPEN, ROW_JUNCTION, ROW_NO_BARRIER]:
		var r: Row = rows[name]
		lines.append("- %s: %d of %d samples with a finite own barrier have no mesh wall there." % [name, r.own_absent, r.own_checked])
	lines.append("")
	lines.append("### Before / after the bake fixes (held rows)")
	lines.append("")
	lines.append("Before = the first report (2026-11-22). Row changes since: the walled deck-edge band is gone (those samples are held now), and the wall truth is the frozen barrier along the ray instead of wall_at at the sample.")
	lines.append("")
	lines.append("| Row | Before: samples | Before: out | Before: misses | Before: max | After: samples | After: out | After: misses | After: max |")
	lines.append("|---|---|---|---|---|---|---|---|---|")
	for b in BASELINE:
		var r: Row = rows[b[0]]
		lines.append("| %s | %d | %d | %d | %.4f | %d | %d | %d | %.4f |" % [b[0], b[1], b[2], b[3], b[4], r.count(), r.fails, r.misses, r.pct(1.0)])
	lines.append("")
	lines.append("### Opening flare zone samples (not gated: the mesh differs on purpose)")
	lines.append("")
	var fz_lo: Dictionary = {}
	for fs in _flare_samples:
		var parts: PackedStringArray = str(fs[0]).split("|")
		var key: String = "path %s side %s" % [parts[1], parts[3]]
		var al: float = float(parts[2])
		if not fz_lo.has(key):
			fz_lo[key] = []
		(fz_lo[key] as Array).append(al)
	lines.append("Extent (along, m): %s. %d samples." % [JSON.stringify(fz_lo), _flare_samples.size()])
	lines.append("")
	lines.append("| Sample | Frozen stop (m; negative = hazard or snap, no wall before it) | Mesh stop (m) | Reason |")
	lines.append("|---|---|---|---|")
	for fs in _flare_samples:
		lines.append("| %s | %s | %s | opening flare: frozen clamp depends on the hint history (artefact); mesh wall = frozen offset blended along the segment |" % [fs[0], "%.3f" % fs[1] if is_finite(float(fs[1])) else "none", "%.3f" % fs[2] if is_finite(float(fs[2])) else "none"])
	lines.append("")
	lines.append("## Gate (allow-list `%s`)" % ALLOW_PATH.trim_prefix("res://"))
	lines.append("")
	lines.append("A gated failure passes only when it is listed (sample id, row, jump, step-line offset, reason) and is a step-position residue whose jump and offset match within %.3f m. Case analysis: the frozen value probed %.2f m each side; a jump above the row tolerance is a step-position residue (the sample sits within that distance of a frozen step line, so a planar mesh leaf straddling the line takes one side's value), otherwise a bake error." % [ALLOW_MATCH, CASE_PROBE])
	lines.append("")
	var unlisted: Array = gate["unlisted"]
	lines.append("- Allow-list entries: %d; reproduced: %d; stale: %d. Unlisted gated failures: %d." % [allow.size(), (gate["listed"] as Array).size(), (gate["stale"] as Array).size(), unlisted.size()])
	for l in gate["listed"]:
		lines.append("  - listed, reproduced: `%s` (%s): %s%s" % [l[0], l[1], l[3], l[2]["text"]])
	for s in gate["stale"]:
		lines.append("  - STALE: `%s`: %s" % [s[0], s[1]])
	for k in mini(unlisted.size(), WORST_LISTED * 3):
		var u: Array = unlisted[k]
		var cs: Dictionary = _case(u[0], u[2])
		lines.append("  - UNLISTED (%s): %s%s" % [(u[0] as Row).name, u[2], cs["text"]])
		if cs["step"]:
			lines.append("    - entry: `{\"id\": \"%s\", \"row\": \"%s\", \"jump\": %.4f, \"step_offset\": %.4f, \"reason\": \"...\"}`" % [u[1], (u[0] as Row).name, cs["jump"], cs["offset"]])
	if unlisted.size() > WORST_LISTED * 3:
		lines.append("  - ... %d more unlisted" % (unlisted.size() - WORST_LISTED * 3))
	lines.append("")
	lines.append("Surface rows: error 1 = id mismatch, so Max 1 means at least one mismatch and Mean is the mismatch rate.")
	lines.append("")
	lines.append("### Held height samples by source")
	lines.append("")
	lines.append("| Source | Samples | Out of tolerance | Misses | Max | p99 | Mean |")
	lines.append("|---|---|---|---|---|---|---|")
	var keys: Array = by_source.keys()
	keys.sort()
	for key in keys:
		var r: Row = by_source[key]
		lines.append("| %s | %d | %d | %d | %.4f | %.4f | %.5f |" % [r.name, r.count(), r.fails, r.misses, r.pct(1.0), r.pct(0.99), r.mean()])
	lines.append("")
	lines.append("### Worst samples per row")
	lines.append("")
	lines.append("Out-of-tolerance entries of the height and gated wall rows carry the case analysis (frozen jump, step-line offset, leaf size).")
	lines.append("")
	for r: Row in rows.values():
		if r.worst.is_empty() and r.missed.is_empty():
			continue
		lines.append("- **%s**" % r.name)
		for w in r.worst:
			var text: String = ""
			if w[0] > r.tol and r.cases.has(w[1]):
				text = _case(r, w[1])["text"]
			lines.append("  - %.4f: %s%s" % [w[0], w[1], text])
		for m in r.missed:
			lines.append("  - miss: %s" % m)
	lines.append("")
	lines.append("## Observation")
	lines.append("")
	lines.append("Gate: %d unlisted gated failures, %d stale allow-list entries, %d allow-listed residues reproduced -> exit %d." % [unlisted.size(), (gate["stale"] as Array).size(), (gate["listed"] as Array).size(), int(gate["exit"])])
	return "\n".join(lines) + "\n"
