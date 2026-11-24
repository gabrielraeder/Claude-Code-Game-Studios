extends GdUnitTestSuite
## Core-rebuild story 008: tools/legacy_test_bake.gd turns the extractor's neutral JSON into
## TrackCollisionData. Runs the bake on tiny hand-made JSON fixtures (a 48-sided closed loop with
## one boost pad, one slick zone, one ramp and one barrel mover; a two-road seam; four other mover
## kinds; a wall opening; two levels over a banked loop; planted deck and wall holes), built by factories and
## round-tripped through JSON text, so no file I/O and no frozen game. The query is built only
## through CollisionBootCheck.checked_query. Retired with the bake at A3 (story 065).

const Bake = preload("res://tools/legacy_test_bake.gd")
## Story 066 guard: refuses a stale dogworks_core DLL (CollisionQuery is native since story 067).
const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

## Fixture loop: radius (m), sample count, road half width (m), curb (m), wall offset (m).
const LOOP_RADIUS: float = 30.0
const LOOP_SAMPLES: int = 48
const HALF_WIDTH: float = 4.0
const CURB: float = 1.0
const WALL_OFFSET: float = 5.0
## Sample index the pad sits on, the slick zone sits on, and the ramp starts at.
const PAD_SAMPLE: int = 12
const SLICK_SAMPLE: int = 24
const RAMP_SAMPLE: int = 36
## Pad half extents (m), slick square half size (m), ramp length and lip (m).
const PAD_HALF: Vector2 = Vector2(3.0, 1.5)
const SLICK_HALF: float = 2.0
const RAMP_LENGTH: float = 4.0
const RAMP_LIP: float = 1.0
## Barrel mover: radius, length (m), period (s).
const BARREL_RADIUS: float = 0.5
const BARREL_LENGTH: float = 1.0
const BARREL_PERIOD: float = 2.0
## Frozen-format scalars of the fixture.
const GROUND_Y: float = -0.05
const LEVEL_SEPARATION: float = 3.0
const SURFACE_TOL: float = 0.8
const PAD_TOL: float = 2.0
const DECK_THICKNESS: float = 0.6
## Casts start this high (m) and reach this far down (m).
const CAST_START: float = 2.0
const CAST_LENGTH: float = 4.0
## Offset (m) added to every cast point so it never sits on a mesh vertex.
const PROBE_NUDGE: Vector2 = Vector2(0.13, 0.07)
## Height and wall-offset tolerances (m) of the checks (the story's equivalence tolerances).
const HEIGHT_TOL: float = 0.05
const WALL_TOL: float = 0.05
## Wall sweep: height over the road (m), sphere radius (m), reach past the wall (m).
const SWEEP_LIFT: float = 0.5
const SWEEP_RADIUS: float = 0.1
const SWEEP_EXTRA: float = 1.0

var _surfaces: SurfaceSet
var _walls: WallAttrSet
var _query: CollisionQuery = null


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func before_test() -> void:
	_surfaces = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	_walls = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)


func after_test() -> void:
	if _query != null:
		_query.dispose()
		_query = null


## Loop vertex [param i] (counter-clockwise in XZ).
static func _vertex(i: int) -> Vector2:
	var a: float = TAU * float(posmod(i, LOOP_SAMPLES)) / float(LOOP_SAMPLES)
	return Vector2(cos(a), sin(a)) * LOOP_RADIUS


## The fixture document, as the extractor would write it, round-tripped through JSON text.
static func _fixture_doc() -> Dictionary:
	var points: Array = []
	var ys: Array = []
	var banks: Array = []
	var halves: Array = []
	var walls: Array = []
	var opening: Array = []
	var cumulative: Array = [0.0]
	for i in LOOP_SAMPLES:
		var v: Vector2 = _vertex(i)
		points.append_array([v.x, v.y])
		ys.append(0.0)
		banks.append(0.0)
		halves.append(HALF_WIDTH)
		walls.append(WALL_OFFSET)
		opening.append(0)
		cumulative.append(float(cumulative[i]) + v.distance_to(_vertex(i + 1)))
	var length: float = cumulative[LOOP_SAMPLES]
	var pad_c: Vector2 = _vertex(PAD_SAMPLE)
	var pad_t: Vector2 = (_vertex(PAD_SAMPLE + 1) - _vertex(PAD_SAMPLE - 1)).normalized()
	var sc: Vector2 = _vertex(SLICK_SAMPLE)
	var doc: Dictionary = {
		"format": Bake.FORMAT_NAME, "version": Bake.FORMAT_VERSION, "track_id": "fixture_loop",
		"main_length": length, "ground_y": GROUND_Y, "level_separation": LEVEL_SEPARATION,
		"deck_thickness": DECK_THICKNESS, "surface_height_tolerance": SURFACE_TOL,
		"pad_height_tolerance": PAD_TOL, "road_keep_band": 1.5, "branch_switch_margin": 0.75, "query_window": 14,
		"checkpoint_s": [],
		"paths": [{
			"index": -1, "id": "main", "closed": true, "curb": CURB, "length": length, "s_in": 0.0,
			"s_out": 0.0, "wall_drag_mult": 1.0, "floor_drag_mult": 1.0, "points": points, "y": ys,
			"bank": banks, "half": halves, "wall_pos": walls, "wall_neg": walls, "opening": opening,
			"cumulative": cumulative,
		}],
		"ramps": [{"path": -1, "from": float(cumulative[RAMP_SAMPLE]), "length": RAMP_LENGTH, "lip": RAMP_LIP,
				"lateral": 0.0, "half": 0.0}],
		"pads": [{"center": [pad_c.x, pad_c.y], "dir": [pad_t.x, pad_t.y], "half": [PAD_HALF.x, PAD_HALF.y],
				"path": -1, "height": 0.0}],
		"zones": [{"id": "slick_patch", "kind": "slick", "on_road": true,
				"polygon": [sc.x - SLICK_HALF, sc.y - SLICK_HALF, sc.x + SLICK_HALF, sc.y - SLICK_HALF,
						sc.x + SLICK_HALF, sc.y + SLICK_HALF, sc.x - SLICK_HALF, sc.y + SLICK_HALF],
				"height": 0.0, "vertex_heights": [], "triangles": [], "height_min": 0.0, "height_max": 0.0,
				"fence": false, "fence_edges": []}],
		"hazards": [],
		"movers": [{"id": "barrel_0", "kind": "barrel", "visual": "barrel", "hit_effect": "spin",
				"solid_body": false, "path": -1, "path_from": 0.0, "path_to": 2.0, "lane_offset": 0.0,
				"schedule_period": BARREL_PERIOD, "period": BARREL_PERIOD, "phase": 0.0, "traveler": true,
				"shuttle": false, "body_radius": BARREL_RADIUS, "body_length": BARREL_LENGTH,
				"key_t": [0.0, 1.0], "key_pos": [LOOP_RADIUS, 0.0, 0.0, LOOP_RADIUS, 0.0, 1.0],
				"key_progress": [1.0, 1.0], "key_tangent": [0.0, 1.0, 0.0, 1.0], "key_slope": [0.0, 0.0],
				"key_distance": [0.0, 1.0]}],
	}
	return JSON.parse_string(JSON.stringify(doc, "", true, true)) as Dictionary


func _bake() -> Bake.BakeResult:
	return Bake.bake_doc(_fixture_doc(), _surfaces, _walls)


## Casts down at [param p] moved by PROBE_NUDGE, so no cast lands exactly on a mesh vertex (at an
## exact shared vertex Jolt's face index is ambiguous; seen in story 008).
func _cast(q: CollisionQuery, p: Vector2, hit: GroundHit) -> bool:
	var at: Vector2 = p + PROBE_NUDGE
	return q.cast_ground(QueryCursor.new(), Vector3(at.x, CAST_START, at.y), Vector3.DOWN, CAST_LENGTH, 0.0, hit)


func test_fixture_bakes_with_valid_layout_and_core_ids() -> void:
	var baked: Bake.BakeResult = _bake()
	assert_str(baked.problem).is_empty()
	assert_object(baked.data).is_not_null()
	assert_str(baked.data.layout_error()).is_empty()
	assert_str(baked.data.id_error(_surfaces, _walls)).is_empty()
	assert_int(baked.data.ground_triangle_count()).is_greater(0)


func test_surface_ids_are_road_pad_slick_and_ramp() -> void:
	var baked: Bake.BakeResult = _bake()
	var ids: Array = Array(baked.data.surface_of_face)
	for kind in [&"road", &"boost_pad", &"slick", &"trick_ramp"]:
		assert_bool(ids.has(_surfaces.type_of(kind).id)).override_failure_message("no %s triangle" % kind).is_true()


func test_walls_are_one_standard_shape() -> void:
	var baked: Bake.BakeResult = _bake()
	assert_array(Array(baked.data.wall_attr_ids)).is_equal([_walls.attr_of(&"standard").id])
	assert_int(baked.data.wall_faces[0].size()).is_greater(0)


func test_barrel_becomes_a_non_solid_cylinder_mover() -> void:
	var baked: Bake.BakeResult = _bake()
	assert_int(baked.data.movers.size()).is_equal(1)
	var m: MoverDef = baked.data.movers[0]
	assert_int(m.id).is_equal(1)
	assert_bool(m.solid).is_false()
	assert_int(m.shape).is_equal(MoverDef.Shape.CYLINDER)
	assert_float(m.radius).is_equal_approx(BARREL_RADIUS, 0.0001)
	assert_int(m.key_t.size()).is_equal(2)
	assert_str(m.layout_error()).is_empty()


func test_checked_query_passes_and_casts_find_the_baked_surfaces() -> void:
	var baked: Bake.BakeResult = _bake()
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_query = checked.query
	var hit: GroundHit = GroundHit.new()
	assert_bool(_cast(_query, _vertex(PAD_SAMPLE), hit)).is_true()
	assert_int(hit.surface_id).is_equal(_surfaces.type_of(&"boost_pad").id)
	assert_bool(_cast(_query, _vertex(SLICK_SAMPLE), hit)).is_true()
	assert_int(hit.surface_id).is_equal(_surfaces.type_of(&"slick").id)
	var road_point: Vector2 = _vertex(PAD_SAMPLE + 6)
	assert_bool(_cast(_query, road_point, hit)).is_true()
	assert_int(hit.surface_id).is_equal(_surfaces.type_of(&"road").id)
	assert_float(hit.point.y).is_equal_approx(0.0, HEIGHT_TOL)
	var ramp_mid: Vector2 = _vertex(RAMP_SAMPLE).move_toward(_vertex(RAMP_SAMPLE + 1), RAMP_LENGTH * 0.5)
	assert_bool(_cast(_query, ramp_mid, hit)).is_true()
	assert_int(hit.surface_id).is_equal(_surfaces.type_of(&"trick_ramp").id)
	assert_float(hit.point.y).is_equal_approx(RAMP_LIP * 0.5, HEIGHT_TOL)


func test_wall_sweep_finds_the_wall_at_the_frozen_offset() -> void:
	var baked: Bake.BakeResult = _bake()
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_query = checked.query
	var c: Vector2 = _vertex(0)
	var out_dir: Vector2 = c.normalized()
	var to: Vector2 = c + out_dir * (WALL_OFFSET + SWEEP_EXTRA)
	var hit: WallHit = WallHit.new()
	var blocked: bool = _query.sweep_walls(QueryCursor.new(), Vector3(c.x, SWEEP_LIFT, c.y), Vector3(to.x, SWEEP_LIFT, to.y),
			SWEEP_RADIUS, 0.0, hit)
	assert_bool(blocked).is_true()
	assert_bool(hit.started_inside).is_false()
	assert_float((Vector2(hit.point.x, hit.point.z) - c).dot(out_dir)).is_equal_approx(WALL_OFFSET, WALL_TOL)
	assert_int(hit.wall_attr).is_equal(_walls.attr_of(&"standard").id)


func test_cast_exactly_on_a_shared_deck_vertex_hits_the_deck() -> void:
	# Arrange: a deck vertex shared by the two segments either side of a loop sample (pad centre and
	# a plain road sample). Story 008 found casts there falling through a sub-millimetre row crack.
	var baked: Bake.BakeResult = _bake()
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_query = checked.query
	var hit: GroundHit = GroundHit.new()
	for sample in [PAD_SAMPLE, PAD_SAMPLE + 6]:
		var p: Vector2 = _vertex(sample)
		# Act: no nudge.
		var found: bool = _query.cast_ground(QueryCursor.new(), Vector3(p.x, CAST_START, p.y), Vector3.DOWN, CAST_LENGTH, 0.0, hit)
		# Assert: the deck (height 0), not the floor at GROUND_Y.
		assert_bool(found).is_true()
		assert_float(hit.point.y).is_equal_approx(0.0, HEIGHT_TOL)
		# The surface id at an exact shared vertex is NOT asserted: there the native cast can report a
		# neighbouring triangle's face index (story 008 open item, not worked around in the bake).


func test_deck_grid_is_watertight() -> void:
	var baked: Bake.BakeResult = _bake()
	var edges: Dictionary = baked.stats["deck_open_edges"]
	assert_int(int(edges["unexpected"])).override_failure_message(str(baked.notes)).is_equal(0)
	assert_int(int(edges["outer"])).is_greater(0)


## Two-road seam fixture: an open branch running straight past the loop's start (sample 0 at
## (LOOP_RADIUS, 0)), its centre BRANCH_X out, BRANCH_Y above the loop's deck, so the two decks
## overlap in a lens and the frozen ownership steps between them (main keeps the point while it
## is keep_band inside its wall, then the branch's deck takes it: x = 33.5 on the z = 0 line).
const BRANCH_X: float = 36.0
const BRANCH_HALF_LENGTH: float = 12.0
const BRANCH_SAMPLES: int = 25
const BRANCH_HALF: float = 2.5
const BRANCH_Y: float = 0.13
## Floor of the seam fixture (m), far enough under both decks that a fall-through is unmistakable.
const SEAM_GROUND_Y: float = -1.0
## Seam casts: lines of constant z (m) across the lens, x from / to (m) in steps (m).
const SEAM_LINES_Z: Array[float] = [-3.1, -1.13, 0.0, 0.71, 2.37]
const SEAM_X_FROM: float = 31.0
const SEAM_X_TO: float = 38.0
const SEAM_X_STEP: float = 0.005
## Owner checks on z = 0 (nudged): main's deck, the branch inside main's deck, the branch alone.
const MAIN_OWNED_X: float = 32.6
const BRANCH_OWNED_XS: Array[float] = [34.4, 36.0]


## The base fixture plus the overlapping branch (and no mover), round-tripped through JSON text.
static func _seam_fixture_doc() -> Dictionary:
	var doc: Dictionary = _fixture_doc()
	doc["ground_y"] = SEAM_GROUND_Y
	doc["movers"] = []
	var points: Array = []
	var cumulative: Array = []
	var flat: Array = []
	var ys: Array = []
	var halves: Array = []
	var opening: Array = []
	var step: float = 2.0 * BRANCH_HALF_LENGTH / float(BRANCH_SAMPLES - 1)
	for i in BRANCH_SAMPLES:
		points.append_array([BRANCH_X, -BRANCH_HALF_LENGTH + step * float(i)])
		cumulative.append(step * float(i))
		flat.append(0.0)
		ys.append(BRANCH_Y)
		halves.append(BRANCH_HALF)
		opening.append(0)
	(doc["paths"] as Array).append({
		"index": 0, "id": "seam_branch", "closed": false, "curb": 0.0, "length": 2.0 * BRANCH_HALF_LENGTH,
		"s_in": 0.0, "s_out": 0.0, "wall_drag_mult": 1.0, "floor_drag_mult": 1.0, "points": points, "y": ys,
		"bank": flat, "half": halves, "wall_pos": halves, "wall_neg": halves, "opening": opening,
		"cumulative": cumulative,
	})
	return JSON.parse_string(JSON.stringify(doc, "", true, true)) as Dictionary


func test_two_road_seam_has_no_hole_and_each_side_has_its_owner_height() -> void:
	# Arrange: the two-road fixture, through the only construction path.
	var baked: Bake.BakeResult = Bake.bake_doc(_seam_fixture_doc(), _surfaces, _walls)
	assert_str(baked.problem).is_empty()
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_query = checked.query
	var hit: GroundHit = GroundHit.new()
	var cursor: QueryCursor = QueryCursor.new()
	# Act / assert 1: dense casts across the seam all land on a deck side (0 or BRANCH_Y), never the floor.
	var holes: PackedStringArray = PackedStringArray()
	for z in SEAM_LINES_Z:
		var x: float = SEAM_X_FROM
		while x <= SEAM_X_TO:
			var found: bool = _query.cast_ground(cursor, Vector3(x, CAST_START, z), Vector3.DOWN, CAST_LENGTH, 0.0, hit)
			var on_deck: bool = found and (absf(hit.point.y) <= HEIGHT_TOL or absf(hit.point.y - BRANCH_Y) <= HEIGHT_TOL)
			if not on_deck and holes.size() < 5:
				holes.append("(%.3f, %.3f) -> %s" % [x, z, str(hit.point.y) if found else "no hit"])
			x += SEAM_X_STEP
	assert_array(Array(holes)).override_failure_message("seam casts off both decks: %s" % ", ".join(holes)).is_empty()
	# Act / assert 2: away from the seam, each side has its frozen owner's height.
	assert_bool(_cast(_query, Vector2(MAIN_OWNED_X, 0.0), hit)).is_true()
	assert_float(hit.point.y).is_equal_approx(0.0, HEIGHT_TOL)
	for bx in BRANCH_OWNED_XS:
		assert_bool(_cast(_query, Vector2(bx, 0.0), hit)).is_true()
		assert_float(hit.point.y).is_equal_approx(BRANCH_Y, HEIGHT_TOL)


func test_two_road_seam_bake_checks_pass() -> void:
	# Arrange / act: bake the two-road fixture and run the bake's own checks.
	var baked: Bake.BakeResult = Bake.bake_doc(_seam_fixture_doc(), _surfaces, _walls)
	assert_str(baked.problem).is_empty()
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_query = checked.query
	# Assert: the seam was cut (it is a frozen step), every emitted deck edge has its partner, and no
	# seam probe or step cast falls through.
	assert_int(int(baked.stats["ownership_cut_points"])).is_greater(0)
	assert_int(int(baked.stats["deck_final_edges"]["unexpected"])).override_failure_message(str(baked.notes)).is_equal(0)
	assert_str(Bake.seam_cast_problem(_query, baked)).is_empty()
	assert_str(Bake.step_cast_problem(_query, baked)).is_empty()


func test_wrong_format_version_is_refused() -> void:
	var doc: Dictionary = _fixture_doc()
	doc["version"] = Bake.FORMAT_VERSION + 1
	var baked: Bake.BakeResult = Bake.bake_doc(doc, _surfaces, _walls)
	assert_str(baked.problem).contains("not a")
	assert_object(baked.data).is_null()


func test_bake_is_deterministic_on_every_fixture_movers_included() -> void:
	# Arrange: the base fixture (barrel), the two-road seam fixture and the four-mover fixture.
	for make in [_fixture_doc, _seam_fixture_doc, _movers_fixture_doc, _levels_fixture_doc]:
		# Act: two bakes of the same document.
		var a: Bake.BakeResult = Bake.bake_doc(make.call(), _surfaces, _walls)
		var b: Bake.BakeResult = Bake.bake_doc(make.call(), _surfaces, _walls)
		# Assert: the same bytes (faces, ids, walls, every mover's definition and keys).
		assert_str(a.problem).is_empty()
		assert_bool(a.data.ground_faces == b.data.ground_faces).is_true()
		assert_bool(a.data.surface_of_face == b.data.surface_of_face).is_true()
		assert_bool(a.data.wall_faces == b.data.wall_faces).is_true()
		assert_str(Bake.mesh_hash(a)).is_equal(Bake.mesh_hash(b))
		assert_int(a.data.movers.size()).is_equal(b.data.movers.size())


## Mover fixture (round 10): portcullis (gate, stop), drawbridge (gate, lowers), cart and burst on the
## base loop, two keys each (progress 0 then 1). Sizes in m, the drawbridge angle in degrees.
const GATE_SPAN: Vector2 = Vector2(10.0, 12.0)
const DRAWBRIDGE_SPAN: Vector2 = Vector2(40.0, 46.0)
const GRILLE_HEIGHT: float = 3.0
const LIFT_HEIGHT: float = 2.5
const RAISED_ANGLE: float = 60.0
const DECK_HALF_WIDTH: float = 3.5
const CART_SIZE: Vector3 = Vector3(1.6, 1.2, 2.4)
const BURST_RADIUS: float = 0.8
const BURST_HEIGHT: float = 2.0
const VENT_HEIGHT: float = -0.5


## The base fixture with the four movers in place of the barrel, round-tripped through JSON text.
static func _movers_fixture_doc() -> Dictionary:
	var doc: Dictionary = _fixture_doc()
	var p0: Vector2 = _vertex(4)
	var t0: Vector2 = (_vertex(5) - _vertex(3)).normalized()
	var common: Dictionary = {"path": -1, "lane_offset": 0.0, "phase": 0.0, "traveler": false, "shuttle": false,
			"key_t": [0.0, 1.0], "key_pos": [p0.x, 0.0, p0.y, p0.x, 0.0, p0.y], "key_progress": [0.0, 1.0],
			"key_tangent": [t0.x, t0.y, t0.x, t0.y], "key_slope": [0.0, 0.0], "key_distance": [0.0, 0.0],
			"schedule_period": 2.0, "period": 2.0, "solid_body": true}
	var gate: Dictionary = common.duplicate(true)
	gate.merge({"id": "portcullis_0", "kind": "gate", "visual": "portcullis", "hit_effect": "stop",
			"path_from": GATE_SPAN.x, "path_to": GATE_SPAN.y, "line_tangent": [t0.x, t0.y], "line_point": [p0.x, 0.0, p0.y],
			"line_wall_offset": WALL_OFFSET, "grille_height": GRILLE_HEIGHT, "lift_height": LIFT_HEIGHT}, true)
	var bridge: Dictionary = common.duplicate(true)
	bridge.merge({"id": "drawbridge_0", "kind": "gate", "visual": "drawbridge", "hit_effect": "fall",
			"path_from": DRAWBRIDGE_SPAN.x, "path_to": DRAWBRIDGE_SPAN.y, "hinge_tangent": [t0.x, t0.y],
			"raised_angle_deg": RAISED_ANGLE, "deck_half_width": DECK_HALF_WIDTH}, true)
	var cart: Dictionary = common.duplicate(true)
	cart.merge({"id": "cart_0", "kind": "cart", "visual": "cart", "hit_effect": "spin", "path_from": 0.0, "path_to": 0.0,
			"cart_width": CART_SIZE.x, "cart_height": CART_SIZE.y, "cart_length": CART_SIZE.z}, true)
	var burst: Dictionary = common.duplicate(true)
	burst.merge({"id": "burst_0", "kind": "burst", "visual": "burst", "hit_effect": "launch", "path_from": 0.0, "path_to": 0.0,
			"solid_body": false, "column_radius": BURST_RADIUS, "column_height": BURST_HEIGHT, "vent_height": VENT_HEIGHT}, true)
	doc["movers"] = [gate, bridge, cart, burst]
	return JSON.parse_string(JSON.stringify(doc, "", true, true)) as Dictionary


func test_portcullis_becomes_a_solid_box_lifted_by_lift_height_when_open() -> void:
	# Arrange / act
	var baked: Bake.BakeResult = Bake.bake_doc(_movers_fixture_doc(), _surfaces, _walls)
	assert_str(baked.problem).is_empty()
	var m: MoverDef = baked.data.movers[0]
	# Assert: a solid box, the grille's half height, raised LIFT_HEIGHT at progress 0 over progress 1.
	assert_int(m.shape).is_equal(MoverDef.Shape.BOX)
	assert_bool(m.solid).is_true()
	assert_float(m.half_extents.y).is_equal_approx(GRILLE_HEIGHT * 0.5, 0.0001)
	assert_float(m.key_pos[0].y - m.key_pos[1].y).is_equal_approx(LIFT_HEIGHT, 0.0001)
	assert_str(m.layout_error()).is_empty()


func test_drawbridge_becomes_a_solid_deck_box_turned_by_the_raised_angle() -> void:
	# Arrange / act
	var baked: Bake.BakeResult = Bake.bake_doc(_movers_fixture_doc(), _surfaces, _walls)
	var m: MoverDef = baked.data.movers[1]
	var q0: Quaternion = Quaternion(m.key_rot[0].x, m.key_rot[0].y, m.key_rot[0].z, m.key_rot[0].w)
	var q1: Quaternion = Quaternion(m.key_rot[1].x, m.key_rot[1].y, m.key_rot[1].z, m.key_rot[1].w)
	# Assert: a solid box as wide as the deck, as long as its span, turned by the raised angle at progress 1.
	assert_int(m.shape).is_equal(MoverDef.Shape.BOX)
	assert_bool(m.solid).is_true()
	assert_float(m.half_extents.x).is_equal_approx(DECK_HALF_WIDTH, 0.0001)
	assert_float(m.half_extents.z).is_equal_approx((DRAWBRIDGE_SPAN.y - DRAWBRIDGE_SPAN.x) * 0.5, 0.0001)
	assert_float(rad_to_deg(q0.angle_to(q1))).is_equal_approx(RAISED_ANGLE, 0.01)
	# The deck under the drawbridge span is the mover's: the bake leaves it out (a path-end row each side).
	assert_int(int(baked.stats["deck_open_edges"]["path_end_or_gate"])).is_greater(0)


func test_cart_and_burst_become_their_shapes_with_their_solid_flags() -> void:
	# Arrange / act
	var baked: Bake.BakeResult = Bake.bake_doc(_movers_fixture_doc(), _surfaces, _walls)
	var cart: MoverDef = baked.data.movers[2]
	var burst: MoverDef = baked.data.movers[3]
	# Assert
	assert_int(cart.shape).is_equal(MoverDef.Shape.BOX)
	assert_bool(cart.solid).is_true()
	assert_vector(cart.half_extents).is_equal_approx(CART_SIZE * 0.5, Vector3.ONE * 0.0001)
	assert_int(burst.shape).is_equal(MoverDef.Shape.CYLINDER)
	assert_bool(burst.solid).is_false()
	assert_float(burst.radius).is_equal_approx(BURST_RADIUS, 0.0001)
	assert_float(burst.key_pos[1].y - burst.key_pos[0].y).is_equal_approx(BURST_HEIGHT, 0.0001)
	for m in baked.data.movers:
		assert_str(m.layout_error()).is_empty()


## Opening fixture: the +1 side (the loop's inside) is open on samples OPEN_FROM..OPEN_TO, its wall
## offset widened by OPEN_DEPTH m there (as the extractor writes it: TrackModel._main_walls).
const OPEN_FROM: int = 30
const OPEN_TO: int = 33
const OPEN_DEPTH: float = 3.0


func test_wall_opening_moves_the_wall_out_to_the_widened_offset() -> void:
	# Arrange: open the +1 side over a few samples, widening its wall offset as the frozen model does.
	var doc: Dictionary = _fixture_doc()
	var path: Dictionary = doc["paths"][0]
	for i in range(OPEN_FROM, OPEN_TO + 1):
		path["opening"][i] = 1
		path["wall_pos"][i] = WALL_OFFSET + OPEN_DEPTH
	var baked: Bake.BakeResult = Bake.bake_doc(doc, _surfaces, _walls)
	assert_str(baked.problem).is_empty()
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_query = checked.query
	var hit: WallHit = WallHit.new()
	var c: Vector2 = _vertex(OPEN_FROM).lerp(_vertex(OPEN_FROM + 1), 0.5)
	var inward: Vector2 = -c.normalized()
	var reach: float = WALL_OFFSET + OPEN_DEPTH + SWEEP_EXTRA
	# Act: sweep both sides from the centre line in the opening.
	var to_in: Vector2 = c + inward * reach
	var blocked_in: bool = _query.sweep_walls(QueryCursor.new(), Vector3(c.x, SWEEP_LIFT, c.y), Vector3(to_in.x, SWEEP_LIFT, to_in.y), SWEEP_RADIUS, 0.0, hit)
	var in_at: float = (Vector2(hit.point.x, hit.point.z) - c).dot(inward)
	var to_out: Vector2 = c - inward * reach
	var blocked_out: bool = _query.sweep_walls(QueryCursor.new(), Vector3(c.x, SWEEP_LIFT, c.y), Vector3(to_out.x, SWEEP_LIFT, to_out.y), SWEEP_RADIUS, 0.0, hit)
	var out_at: float = (Vector2(hit.point.x, hit.point.z) - c).dot(-inward)
	# Assert: no wall at the normal offset in the opening; the wall stands at the widened offset (the
	# frozen clamp); the other side keeps its wall at the normal offset.
	assert_int(int(baked.stats["wall_pieces_at_opening_offset"])).is_greater(0)
	assert_bool(blocked_in).is_true()
	assert_float(in_at).is_equal_approx(WALL_OFFSET + OPEN_DEPTH, WALL_TOL + SWEEP_RADIUS)
	assert_bool(blocked_out).is_true()
	assert_float(out_at).is_equal_approx(WALL_OFFSET, WALL_TOL + SWEEP_RADIUS)


## Summed XZ area (m^2) and area-weighted XZ centroid of the ground triangles with surface [param sid].
static func _surface_area(data: TrackCollisionData, sid: int) -> Vector3:
	var area: float = 0.0
	var cen: Vector2 = Vector2.ZERO
	for t in data.surface_of_face.size():
		if data.surface_of_face[t] != sid:
			continue
		var a: Vector2 = Vector2(data.ground_faces[t * 3].x, data.ground_faces[t * 3].z)
		var b: Vector2 = Vector2(data.ground_faces[t * 3 + 1].x, data.ground_faces[t * 3 + 1].z)
		var c: Vector2 = Vector2(data.ground_faces[t * 3 + 2].x, data.ground_faces[t * 3 + 2].z)
		var ar: float = absf((b - a).cross(c - a)) * 0.5
		area += ar
		cen += (a + b + c) / 3.0 * ar
	return Vector3(area, cen.x / area, cen.y / area) if area > 0.0 else Vector3.ZERO


func test_pad_and_slick_surfaces_cover_their_outlines_where_they_are() -> void:
	# Arrange / act
	var baked: Bake.BakeResult = _bake()
	var pad: Vector3 = _surface_area(baked.data, _surfaces.type_of(&"boost_pad").id)
	var slick: Vector3 = _surface_area(baked.data, _surfaces.type_of(&"slick").id)
	# Assert: the clipped areas match the outlines within 1 %, centred on them within 5 cm.
	var pad_area: float = 4.0 * PAD_HALF.x * PAD_HALF.y
	assert_float(pad.x).is_equal_approx(pad_area, pad_area * 0.01)
	assert_vector(Vector2(pad.y, pad.z)).is_equal_approx(_vertex(PAD_SAMPLE), Vector2.ONE * 0.05)
	var slick_area: float = 4.0 * SLICK_HALF * SLICK_HALF
	assert_float(slick.x).is_equal_approx(slick_area, slick_area * 0.01)
	assert_vector(Vector2(slick.y, slick.z)).is_equal_approx(_vertex(SLICK_SAMPLE), Vector2.ONE * 0.05)


## Levels fixture: a straight branch crossing over the loop at sample 0, LEVEL_UP above it (more than
## the level separation, so the two are separate levels), and the loop banked BANK_DEG.
const LEVEL_UP: float = 3.4
const BANK_DEG: float = 8.0
## Lateral (m) of the ramp-on-bank probe, on the +1 side.
const RAMP_PROBE_LAT: float = 2.0


static func _levels_fixture_doc() -> Dictionary:
	var doc: Dictionary = _seam_fixture_doc()
	var branch: Dictionary = (doc["paths"] as Array)[1]
	var pts: Array = branch["points"]
	for i in range(0, pts.size(), 2):
		pts[i] = LOOP_RADIUS
	var ys: Array = branch["y"]
	for i in ys.size():
		ys[i] = LEVEL_UP
	branch["id"] = "over_branch"
	var banks: Array = doc["paths"][0]["bank"]
	for i in banks.size():
		banks[i] = deg_to_rad(BANK_DEG)
	return JSON.parse_string(JSON.stringify(doc, "", true, true)) as Dictionary


func test_two_levels_each_hold_a_cast_from_just_above_them() -> void:
	# Arrange: the crossing (the upper branch over the loop's deck at sample 0).
	var baked: Bake.BakeResult = Bake.bake_doc(_levels_fixture_doc(), _surfaces, _walls)
	assert_str(baked.problem).is_empty()
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_query = checked.query
	var hit: GroundHit = GroundHit.new()
	var p: Vector2 = Vector2(LOOP_RADIUS, 0.0) + PROBE_NUDGE
	var lower: float = PROBE_NUDGE.x * -tan(deg_to_rad(BANK_DEG))
	# Act / assert: from over the top level the branch; from between the levels the banked loop deck.
	assert_bool(_query.cast_ground(QueryCursor.new(), Vector3(p.x, LEVEL_UP + CAST_START, p.y), Vector3.DOWN, CAST_LENGTH, 0.0, hit)).is_true()
	assert_float(hit.point.y).is_equal_approx(LEVEL_UP, HEIGHT_TOL)
	assert_bool(_query.cast_ground(QueryCursor.new(), Vector3(p.x, LEVEL_UP - 1.0, p.y), Vector3.DOWN, CAST_LENGTH, 0.0, hit)).is_true()
	assert_float(hit.point.y).is_equal_approx(lower, HEIGHT_TOL)


func test_ramp_on_a_banked_deck_rises_over_the_banked_surface() -> void:
	# Arrange
	var baked: Bake.BakeResult = Bake.bake_doc(_levels_fixture_doc(), _surfaces, _walls)
	assert_str(baked.problem).is_empty()
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_query = checked.query
	var a: Vector2 = _vertex(RAMP_SAMPLE)
	var ab: Vector2 = _vertex(RAMP_SAMPLE + 1) - a
	var n: Vector2 = Vector2(-ab.y, ab.x).normalized()
	var p: Vector2 = a + ab.normalized() * (RAMP_LENGTH * 0.5) + n * RAMP_PROBE_LAT
	var hit: GroundHit = GroundHit.new()
	# Act
	var found: bool = _query.cast_ground(QueryCursor.new(), Vector3(p.x, CAST_START + RAMP_LIP, p.y), Vector3.DOWN, CAST_LENGTH + RAMP_LIP, 0.0, hit)
	# Assert: the banked deck height there plus half the lip, on trick_ramp.
	assert_bool(found).is_true()
	assert_int(hit.surface_id).is_equal(_surfaces.type_of(&"trick_ramp").id)
	assert_float(hit.point.y).is_equal_approx(RAMP_PROBE_LAT * tan(deg_to_rad(BANK_DEG)) + RAMP_LIP * 0.5, HEIGHT_TOL)


func test_footprint_sweep_and_wall_closure_pass_on_every_fixture() -> void:
	for make in [_fixture_doc, _seam_fixture_doc, _levels_fixture_doc]:
		# Arrange
		var baked: Bake.BakeResult = Bake.bake_doc(make.call(), _surfaces, _walls)
		var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
		assert_str(checked.problem).is_empty()
		# Act
		var foot: Dictionary = Bake.footprint_report(checked.query, baked)
		var wc: Dictionary = Bake.wall_closure_report(checked.query, baked)
		checked.query.dispose()
		# Assert
		assert_int(int(foot["casts"])).is_greater(1000)
		assert_int(int(foot["fell"])).override_failure_message(str(foot["listed"])).is_equal(0)
		assert_int(int(wc["probes"])).is_greater(100)
		assert_int(int(wc["open"])).override_failure_message(str(wc["listed"])).is_equal(0)


## Planted holes: the deck (wall) triangles whose XZ centroid is within DECK_HOLE_RADIUS (WALL_HOLE_RADIUS) m of the
## hole centre are removed (the flat fixture's deck cells are up to 1.5 x 2.5 m; wall chords 0.25 m).
const DECK_HOLE_RADIUS: float = 1.5
const WALL_HOLE_RADIUS: float = 0.6


func test_footprint_sweep_finds_a_removed_deck_patch() -> void:
	# Arrange: remove the deck triangles around a plain road point (the floor is under it).
	var baked: Bake.BakeResult = _bake()
	var hole: Vector2 = _vertex(PAD_SAMPLE + 6)
	var faces: PackedVector3Array = PackedVector3Array()
	var ids: PackedInt32Array = PackedInt32Array()
	for t in baked.data.surface_of_face.size():
		var cen: Vector3 = (baked.data.ground_faces[t * 3] + baked.data.ground_faces[t * 3 + 1] + baked.data.ground_faces[t * 3 + 2]) / 3.0
		if Vector2(cen.x, cen.z).distance_to(hole) < DECK_HOLE_RADIUS:
			continue
		faces.append_array(baked.data.ground_faces.slice(t * 3, t * 3 + 3))
		ids.append(baked.data.surface_of_face[t])
	assert_int(ids.size()).is_less(baked.data.surface_of_face.size())
	baked.data.ground_faces = faces
	baked.data.surface_of_face = ids
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_query = checked.query
	# Act
	var foot: Dictionary = Bake.footprint_report(_query, baked)
	# Assert
	assert_int(int(foot["fell"])).is_greater(0)


func test_wall_closure_finds_a_removed_wall_piece() -> void:
	# Arrange: remove the wall triangles around the outer wall at one sample.
	var baked: Bake.BakeResult = _bake()
	var hole: Vector2 = _vertex(PAD_SAMPLE + 6) * ((LOOP_RADIUS + WALL_OFFSET) / LOOP_RADIUS)
	var kept: Array[PackedVector3Array] = []
	var removed: int = 0
	for faces in baked.data.wall_faces:
		var out: PackedVector3Array = PackedVector3Array()
		for t in range(0, faces.size(), 3):
			var cen: Vector3 = (faces[t] + faces[t + 1] + faces[t + 2]) / 3.0
			if Vector2(cen.x, cen.z).distance_to(hole) < WALL_HOLE_RADIUS:
				removed += 1
				continue
			out.append_array(faces.slice(t, t + 3))
		kept.append(out)
	assert_int(removed).is_greater(0)
	baked.data.wall_faces = kept
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_query = checked.query
	# Act
	var wc: Dictionary = Bake.wall_closure_report(_query, baked)
	# Assert
	assert_int(int(wc["open"])).is_greater(0)
