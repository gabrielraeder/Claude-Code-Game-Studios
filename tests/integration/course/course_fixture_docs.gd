extends RefCounted
## Shared course fixtures for the tests/integration/course suites: the stadium fixture in the extractor's JSON format
## (two 130 m straights, the line on the first, a branch off the back straight over a checkpoint), as baked by
## tools/legacy_test_bake.gd. Moved here from story 034's generator_course_equivalence_test.gd so that story 035's suite
## does not preload another suite (story 035 review LP11). Story 034's suite uses this file (coordinator decision D8 Q4).
## [codeblock]
## const Docs = preload("res://tests/integration/course/course_fixture_docs.gd")
## var doc: Dictionary = Docs.fixture_doc()
## var baked: Bake.BakeResult = Bake.bake_doc(doc, surfaces, walls)
## [/codeblock]

const Bake = preload("res://tools/legacy_test_bake.gd")

## Fixture stadium: straight length (m), bend radius (m), samples per straight and per bend; the line sits at
## LINE_SAMPLE on the first straight (x = LINE_SAMPLE x STRAIGHT / STRAIGHT_SAMPLES), so the whole grid (46 m) and the
## first 60 m are straight.
const STRAIGHT: float = 130.0
const RADIUS: float = 30.0
const STRAIGHT_SAMPLES: int = 65
const BEND_SAMPLES: int = 48
const LINE_SAMPLE: int = 30
## Road half width, curb and wall offset (m).
const HALF_WIDTH: float = 4.0
const CURB: float = 1.0
const WALL_OFFSET: float = 5.0
## Branch: leaves the back straight at x = BRANCH_FROM, rejoins at x = BRANCH_TO, bulging BRANCH_BULGE m outward,
## BRANCH_SAMPLES points; branch half width and wall offset (m).
const BRANCH_FROM: float = 110.0
const BRANCH_TO: float = 40.0
const BRANCH_BULGE: float = 16.0
const BRANCH_SAMPLES: int = 41
const BRANCH_HALF: float = 3.0
const BRANCH_WALL: float = 4.0
## Checkpoints at these fractions of the lap; the second lies on the back straight between the branch mouths, at the
## branch apex (main x about 74.5 m, branch fraction about 0.51; the mouths are x = 110 and 40), so both of its key gates,
## moved back lane_key_margin_m, are clear of the other lane's corridor (ADR-0004 v3.5 section 13, CourseBuilder
## lane_key_separation; story 034 coordinator decision D6: was 0.45, 18 m past the fork mouth, which FAILs that check).
const CHECKPOINT_FRACTIONS: Array[float] = [0.2, 0.49, 0.8]
## Frozen-format scalars of the fixture.
const GROUND_Y: float = -0.05
const LEVEL_SEPARATION: float = 3.0


## The main centre line, counter-clockwise, from the line on the first straight heading +x.
static func _main_points() -> PackedVector2Array:
	var ring: PackedVector2Array = _ring_points()
	var out: PackedVector2Array = ring.slice(LINE_SAMPLE)
	out.append_array(ring.slice(0, LINE_SAMPLE))
	return out


## The stadium from (0, 0) heading +x.
static func _ring_points() -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	for i in STRAIGHT_SAMPLES:
		out.append(Vector2(STRAIGHT * float(i) / float(STRAIGHT_SAMPLES), 0.0))
	for i in BEND_SAMPLES:
		var a: float = -PI * 0.5 + PI * float(i) / float(BEND_SAMPLES)
		out.append(Vector2(STRAIGHT, RADIUS) + Vector2(cos(a), sin(a)) * RADIUS)
	for i in STRAIGHT_SAMPLES:
		out.append(Vector2(STRAIGHT - STRAIGHT * float(i) / float(STRAIGHT_SAMPLES), 2.0 * RADIUS))
	for i in BEND_SAMPLES:
		var a: float = PI * 0.5 + PI * float(i) / float(BEND_SAMPLES)
		out.append(Vector2(0.0, RADIUS) + Vector2(cos(a), sin(a)) * RADIUS)
	return out


## The branch centre line: from (BRANCH_FROM, 2R) to (BRANCH_TO, 2R), a half sine bulge outward (+z).
static func _branch_points() -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	for i in BRANCH_SAMPLES:
		var f: float = float(i) / float(BRANCH_SAMPLES - 1)
		out.append(Vector2(lerpf(BRANCH_FROM, BRANCH_TO, f), 2.0 * RADIUS + BRANCH_BULGE * sin(PI * f)))
	return out


static func _cumulative(pts: PackedVector2Array, closed: bool) -> Array:
	var out: Array = [0.0]
	var n: int = pts.size()
	for i in (n if closed else n - 1):
		out.append(float(out[i]) + pts[i].distance_to(pts[(i + 1) % n]))
	return out


static func _path(index: int, id: String, pts: PackedVector2Array, closed: bool, half: float, wall: float, s_in: float,
		s_out: float) -> Dictionary:
	var flat: Array = []
	var ys: Array = []
	var halves: Array = []
	var walls: Array = []
	var zeros: Array = []
	for p in pts:
		flat.append_array([p.x, p.y])
		ys.append(0.0)
		halves.append(half)
		walls.append(wall)
		zeros.append(0)
	var cum: Array = _cumulative(pts, closed)
	return {"index": index, "id": id, "closed": closed, "curb": CURB, "length": cum[cum.size() - 1], "s_in": s_in, "s_out": s_out,
			"wall_drag_mult": 1.0, "floor_drag_mult": 1.0, "points": flat, "y": ys, "bank": zeros.map(func(_v: int) -> float: return 0.0),
			"half": halves, "wall_pos": walls, "wall_neg": walls, "opening": zeros, "cumulative": cum}


## Main s (m) of the back-straight point at x: the first straight, the bend's BEND_SAMPLES chords, then back along x.
static func _back_s(x: float) -> float:
	var chord: float = 2.0 * RADIUS * sin(PI / float(2 * BEND_SAMPLES))
	return STRAIGHT * (1.0 - float(LINE_SAMPLE) / float(STRAIGHT_SAMPLES)) + chord * float(BEND_SAMPLES) + (STRAIGHT - x)


## The fixture document, round-tripped through JSON text.
static func fixture_doc() -> Dictionary:
	var main: Dictionary = _path(-1, "main", _main_points(), true, HALF_WIDTH, WALL_OFFSET, 0.0, 0.0)
	var lap: float = float(main["length"])
	var cps: Array = []
	for f in CHECKPOINT_FRACTIONS:
		cps.append(lap * f)
	var doc: Dictionary = {
		"format": Bake.FORMAT_NAME, "version": Bake.FORMAT_VERSION, "track_id": "fixture_stadium", "main_length": lap,
		"ground_y": GROUND_Y, "level_separation": LEVEL_SEPARATION, "deck_thickness": 0.6, "surface_height_tolerance": 0.8,
		"pad_height_tolerance": 2.0, "road_keep_band": 1.5, "branch_switch_margin": 0.75, "query_window": 14,
		"checkpoint_s": cps,
		"paths": [main, _path(0, "bulge", _branch_points(), false, BRANCH_HALF, BRANCH_WALL, _back_s(BRANCH_FROM), _back_s(BRANCH_TO))],
		"ramps": [], "pads": [], "zones": [], "hazards": [], "movers": [],
	}
	return JSON.parse_string(JSON.stringify(doc, "", true, true)) as Dictionary
