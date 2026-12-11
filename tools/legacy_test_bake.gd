extends SceneTree
## Generator-baked test mesh (core-rebuild story 008; ADR-0004 section 15 consumer 1, collision
## half). DEBUG TOOL, not game code. Retired at A3 (story 065).
##
## Turns the neutral JSON of tools/legacy_track_export.gd into a TrackCollisionData: ground
## triangles with core surface ids, one wall shape per core wall attribute, and MoverDefs. It reads
## only that JSON and the core registries; it never loads the frozen game. Every number below is a
## named bake constant (tuning-values.md allows that in tools/).
##
## Run (after the extractor):
##   godot --headless --path . -s res://tools/legacy_test_bake.gd -- [--in=DIR] [--tracks=a,b]
## For each track: bakes, builds the query through CollisionBootCheck.checked_query (the only
## construction path; it runs the story-006 load checks), does the same for the mirrored data,
## disposes both and prints PASS / FAIL lines. Then the course half (story 034, at the end of this
## file): authors a CourseAuthoring from the same JSON, has CourseBuilder bake it against the query and
## prints every check line as COURSE <verdict> <check> <message>; a FAIL or NOT_ASSESSED line fails the
## track. --course-out=DIR also saves the CourseData as DIR/<track>_course.res. Exit 0 when every
## track passes, else 1.
## From code (tests, tools/spline_mesh_equivalence.gd), the static API:
## [codeblock]
## const Bake = preload("res://tools/legacy_test_bake.gd")
## var doc: Dictionary = Bake.load_doc("res://build/legacy_tracks/castle_circuit.json")
## var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
## var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
## var baked: Bake.BakeResult = Bake.bake_doc(doc, surfaces, walls)
## assert(baked.problem.is_empty(), baked.problem)
## var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data,
##         surfaces, walls, Bake.PROBE_MAX_DROP)
## # ... queries ...
## checked.query.dispose()
## [/codeblock]
##
## Model (how the frozen 2.5D track becomes triangles):
##   - Road decks: every path's samples become cross-sections (mitre vectors, lerped between), edges
##     fitted to the frozen reach, EDGE_SKIRT more under a wall, cut into base cells of at most
##     ALONG_STEP x LAT_STEP m. Each vertex sits at the frozen support height there: the height of
##     the road the frozen hint-free query gives the point to when that road's deck holds it
##     (_frozen_prefers), else the road's own height from the cell's own segment (so the
##     inside-of-turn step at a mitre line is kept). No cell is ever removed: where decks overlap,
##     both cover the overlap with the same frozen heights, so their union has no hole by
##     construction. Cells are refined conformingly (per-edge caches: neighbours share every edge
##     vertex) and a leaf with two owners is split on the bisected ownership chord into two polygons
##     that share the chord, each at its owner's height (a frozen step is a fold, not a gap). The
##     deck under a drawbridge gate is left out: the gate's deck is a mover.
##   - Surface ids on the deck: each deck triangle is clipped exactly (Geometry2D) against the boost
##     pads (boost_pad) and then the surface zones in data order (the zone's kind), at the
##     triangle's level; the rest is road.
##   - Ramps: a wedge (trick_ramp) on top of the deck, RAMP_LIFT above it at its foot, rising to the
##     lip, with a lip face and side faces.
##   - Off-road zones: their own triangles at the frozen zone heights, minus the road decks at the
##     zone's level (round 18: the frozen query gives a point on a deck the deck's height, not the zone's).
##   - Floor: one quad at TrackData.ground_y under everything (road id: the neutral "no surface").
##   - Walls: each path side at the frozen barrier (_barrier: where the frozen lateral clamp
##     stops a kart, which also closes turns tighter than the offset), from WALL_BELOW under the edge to
##     WALL_HEIGHT over it (down to the floor where the wall stands past an open edge), facing the
##     road. In a wall opening the road wall is absent at its normal offset and stands at the opening's
##     widened offset instead (the frozen clamp there; the zone fences hold the kart inside it), and where it
##     lies inside another road's corridor at the same level (the frozen query lets the kart change
##     road there). Zone fence edges are walls too, facing into the zone, except on a road deck or in
##     a branch corridor. A road's wall attribute is the core attribute whose scrape_drag_mult is
##     nearest to its frozen wall_drag_mult.
##   - Movers (ids 1.. in data order), keys = the frozen pose at every sim tick: drawbridge deck
##     (solid box about the hinge), portcullis (solid box grille, lifted lift_height when open),
##     barrel and burst (non-solid cylinders), cart (box, solid when the frozen solid_body is).

## JSON format this bake reads (tools/legacy_track_export.gd).
const FORMAT_NAME: String = "dogworks-legacy-track"
const FORMAT_VERSION: int = 1
const DEFAULT_IN: String = "res://build/legacy_tracks"
const DEFAULT_TRACKS: PackedStringArray = ["castle_circuit", "dungeon_depths"]
## Largest base deck cell along and across the road (m). The frozen deck height inside one segment
## is y(t) + clamp(lateral) x tan(bank(t)) on a straight centre-line segment: affine across a
## cross-section, so wide base cells are exact there; the conforming refinement (_deck_tri) splits
## them only where the surface bends (corner fans, bank twist) or steps (mitre lines, ownership).
const ALONG_STEP: float = 1.5
const LAT_STEP: float = 2.5
## Largest ramp-wedge cell along the ramp (m).
const RAMP_STEP: float = 0.5
## Height of a ramp wedge's foot over the deck (m), so the wedge never sits coplanar with it.
const RAMP_LIFT: float = 0.005
## Wall extent over and under the road edge (m). Below the 3 m level separation of the generator
## tracks, so the walls of a lower road never reach a deck above it.
const WALL_HEIGHT: float = 2.0
const WALL_BELOW: float = 0.5
## Largest wall or fence piece (m); each piece is kept or dropped as a whole.
const WALL_STEP: float = 0.25
## A wall piece is "inside" another corridor when it is this far (m) inside its wall; a wall lying
## on another road's wall line is kept.
const JUNCTION_EPS: float = 0.05
## A wall counts as standing past an open edge when it is this far (m) past the deck edge.
const OPEN_EPS: float = 0.01
## Floor margin past every wall (m).
const FLOOR_MARGIN: float = 20.0
## Segments searched each side of the hint for a deck vertex's nearest centre-line point.
const NEAREST_WINDOW: int = 6
## Segments per bounding box of the exact whole-path nearest search (BakePath.nearest); speed only.
const NEAREST_CHUNK: int = 16
## Smallest cos(half turn) a mitre is scaled by (caps the mitre at 2x on a turn past 120 degrees);
## geometry, not tuning.
const MIN_MITRE_COS: float = 0.5
## Load-probe point: this high (m) over the main road's start, cast PROBE_MAX_DROP m down
## (ADR-0005 TrackImportLimits.probe_max_drop_m does not exist yet).
const PROBE_LIFT: float = 2.0
## How far (m) a deck runs on past a walled frozen edge, under its wall (the wall stands WALL_BELOW
## into the ground there, so the skirt is closed off). Not at open edges, where the drop is exact.
const EDGE_SKIRT: float = 0.03
## Bisection steps that find where a deck triangle edge crosses the frozen road-ownership line
## (about 0.1 mm on a 16 cm leaf edge).
const CUT_ITERATIONS: int = 12
## Barrier search (_barrier) along a cross-section: march step (m), bisection steps, and how far (m)
## past the nominal offset it looks.
const ROOT_MARCH: float = 0.1
const ROOT_BISECT: int = 24
const ROOT_SPAN: float = 2.0
## Largest march step of _barrier as a fraction of the remaining negative excess; geometry, not tuning.
const ROOT_SAFE: float = 0.5
## Two heights of one boundary vertex closer than this (m) are the same frozen value (float noise):
## the vertex is shared bit for bit. Farther apart, the frozen surface steps there (two feet) and the
## deck keeps both. Geometry, not tuning.
const STEP_EPS: float = 0.0001
## How far (m) a step vertex reaches into the neighbouring segment's cells (see _boundary_row).
const STEP_OVERLAP: float = 0.002
## Unexpected open deck edges listed in the bake notes.
const EDGES_LISTED: int = 10
## Step-vertex cast check: start height over the upper side (m) and the height tolerance (m).
const STEP_CAST_START: float = 0.5
const STEP_CAST_EPS: float = 0.001
## Conforming deck refinement (_deck_tri): an edge is split at its midpoint while the frozen support
## height at its 1/4, 1/2 or 3/4 point is more than REFINE_TOL (m) off the edge's chord, and a cell gets a centroid vertex
## while its centroid is that far off its plane, up to REFINE_DEPTH levels (2.5 m -> 16 cm). The
## decision and the midpoint vertex are cached per edge, so both cells of an edge agree.
const REFINE_TOL: float = 0.005
const REFINE_DEPTH: int = 4
## Deeper levels (16 cm -> 4 cm) for splits inside one owner only: an edge whose two ends and midpoint
## have the same owner, or a centroid whose cell has one owner, is still split while the frozen height
## bends more than REFINE_TOL (steep tight turns). Ownership cuts stay at REFINE_DEPTH leaves.
const REFINE_DEPTH_SMOOTH: int = 6
## Adaptive wall pieces (_wall_refine): a piece is halved while the frozen barrier at its 1/4, 1/2 or 3/4 cross-section is
## more than WALL_REFINE_TOL (m) off its chord, up to WALL_REFINE_DEPTH levels (0.25 m -> 1.6 cm).
const WALL_REFINE_TOL: float = 0.005
const WALL_REFINE_DEPTH: int = 4
## Deck edge fans (_edge_fan, round 11): along each outer deck chord between two rows, the frozen deck
## edge (_barrier) is sampled where it is more than DECK_EDGE_TOL (m) off the chord at a 1/4, 1/2 or 3/4
## point (halving up to DECK_EDGE_DEPTH levels, 1.5 m -> 9 cm), and the bulge between the chord and the
## frozen edge is filled by a fan polygon that overlaps the cell by STEP_OVERLAP, so the deck reaches the
## frozen edge (the wall line on a walled edge) at tight turns. Interior cells are not touched.
const DECK_EDGE_TOL: float = 0.005
## Opening flares (rounds 15-17): a segment at an opening whose wall offset changes by more than FLARE_DW
## (m) across it, or whose neighbour's does, is an opening's flared end. Its wall is the frozen wall offset
## blended along the segment (_flare_point) in FLARE_PIECES pieces; the frozen clamp there depends on the
## query's hint history (a frozen artefact, not copied: owner decision 2026-11-24).
const FLARE_DW: float = 5.0
const FLARE_PIECES: int = 4
const DECK_EDGE_DEPTH: int = 4
## Round 18: past REFINE_DEPTH, an edge whose middle belongs to a third road (both ends to others) is
## still split while it is at least OWNER_SPLIT_MIN (m) long. Shorter edges, and centroid splits past
## REFINE_DEPTH, are not: their pieces get so small that the cut slivers leave sub-millimetre holes (the
## seam check found them). Geometry, not tuning.
const OWNER_SPLIT_MIN: float = 0.25
## ... and only where the third road's height at the middle is more than OWNER_SPLIT_STEP (m) off the
## edge (a real step, like the drawbridge deck over main's open edge at main 171.8; a 2.5 cm step is left
## to the leaf's cut, whose deep split left a sub-millimetre hole at Castle (84.90, 143.65)).
const OWNER_SPLIT_STEP: float = 0.05
## Seam check (seam_cast_report): probes at each two-owner leaf's chord middle and SEAM_CHECK_OFF (m)
## inside the leaf from each cut point; a probe falls through when the cast misses or lands more than
## SEAM_CHECK_TOL (m) under the lower side (a fall-through lands a deck thickness or more lower).
const SEAM_CHECK_OFF: float = 0.002
const SEAM_CHECK_TOL: float = 0.02
const PROBE_MAX_DROP: float = 4.0
## ADR-0005 I12 collision triangle budget (ground + wall triangles): WARN above, FAIL above.
const TRI_WARN: int = 120000
const TRI_FAIL: int = 160000
## A clipped piece's vertex this close (m) to a corner of its triangle is that corner exactly, so the
## Clipper coordinate rounding never moves a shared deck vertex; geometry, not tuning.
const CLIP_SNAP: float = 0.0001
## Owner code of this road's own other leg (a far part of the same path that the frozen hint-free
## query's nearest centre-line point lands on, e.g. where main passes beside itself); not tuning.
const OTHER_LEG: int = -3
## A cut point stays at least this far (m) from its edge's ends (at most a quarter of the edge), so
## an ownership line passing within float noise of a vertex never makes sliver polygons; geometry.
const CUT_END_GAP: float = 0.001
## Final-mesh check tag of a fold chord: each polygon's own edge, seen once in XZ; not tuning.
const FOLD_TAG: int = -2
## Edge key = lower vertex id x EDGE_KEY_STRIDE + higher id (ids stay below it per deck); not tuning.
const EDGE_KEY_STRIDE: int = 4194304
## Smallest grille half thickness (m) of a portcullis box.
const MIN_GRILLE_HALF: float = 0.1
## Area tolerance (m^2) of the clip bookkeeping; geometry, not tuning.
const AREA_EPS: float = 0.0001
## Relative area mismatch of a clip (Clipper rounds coordinates) above which the clip is taken to
## have made a hole; geometry, not tuning.
const CLIP_AREA_REL: float = 0.01
## Zone ground clipping (round 18, B2): a zone ground piece that would enclose a deck cell (a hole)
## is halved through the cell's centre and each half clipped again, at most ZONE_HOLE_DEPTH times;
## geometry, not tuning. The deck outline used for the clip is moved STEP_OVERLAP inward (plus
## EDGE_SKIRT on a walled edge), so the zone ground and the deck overlap by that sliver instead of
## meeting on a zero-width line a ray can slip through.
const ZONE_HOLE_DEPTH: int = 4
## Footprint sweep (footprint_report, story 008 round 10): an independent dense lattice over every
## deck's frozen footprint, FOOT_ALONG m between cross-sections and at most FOOT_LAT m across,
## FOOT_EDGE_IN m inside the frozen deck edges (found by marching FOOT_EDGE_MARCH m out from the
## centre line, then FOOT_EDGE_BISECT bisections). Each point is cast down from FOOT_CAST_START m over
## its own road's height there (per level: a deck above it is never seen); a hit more than
## FOOT_FALL_TOL m under the lowest frozen candidate height (or on the floor) is a fall-through.
const FOOT_ALONG: float = 0.5
const FOOT_LAT: float = 0.25
const FOOT_EDGE_IN: float = 0.01
const FOOT_EDGE_MARCH: float = 0.25
const FOOT_EDGE_BISECT: int = 14
const FOOT_CAST_START: float = 0.5
const FOOT_FALL_TOL: float = 0.25
## A ground hit within this (m) of ground_y is the floor; geometry, not tuning.
const FLOOR_HIT_EPS: float = 0.0001
## Wall-chord closure probe (wall_closure_report): at every unclipped wall chord's middle and at
## every joint with the previous chord, a WALL_CLOSURE_RADIUS sphere swept along the chord normal from
## WALL_CLOSURE_IN m inside to WALL_CLOSURE_OUT m outside, WALL_CLOSURE_LIFT m over the road there.
## It must stop no more than WALL_CLOSURE_TOL m past the chord line.
const WALL_CLOSURE_IN: float = 0.1
const WALL_CLOSURE_OUT: float = 0.1
const WALL_CLOSURE_LIFT: float = 0.5
const WALL_CLOSURE_RADIUS: float = 0.001
const WALL_CLOSURE_TOL: float = 0.001
## R2 sequence constant (1/plastic number): the lateral phase of each footprint cross-section; math.
const R2_A1: float = 0.7548776662466927
## Core surface kinds of the pads, ramps and the plain deck, and core wall attribute of fences.
const KIND_ROAD: StringName = &"road"
const KIND_PAD: StringName = &"boost_pad"
const KIND_RAMP: StringName = &"trick_ramp"
const WALL_STANDARD: StringName = &"standard"


## Result of bake_doc(): the data (null when [member problem] is set), notes on what was approximated
## and counts.
class BakeResult:
	extends RefCounted
	var data: TrackCollisionData = null
	var problem: String = ""
	var notes: PackedStringArray = PackedStringArray()
	var stats: Dictionary = {}
	## Frozen-step vertices of the decks as (lower, upper) pairs at one XZ (step_cast_problem()).
	var step_points: PackedVector3Array = PackedVector3Array()
	## Seam probes (seam_cast_problem()) at and beside every ownership cut point: x, one side's frozen
	## height, z; and per probe the other side's frozen height (seam_alt).
	var seam_points: PackedVector3Array = PackedVector3Array()
	var seam_alt: PackedFloat32Array = PackedFloat32Array()
	## The paths, gate-deck spans (path index -> PackedVector2Array), level separation and floor
	## height of the bake, for footprint_report().
	var paths: Array[BakePath] = []
	var gate_spans: Dictionary = {}
	var sep: float = 0.0
	var ground_y: float = 0.0
	## Unclipped wall chords as (x, road height, z) pairs, their outward XZ direction, and per chord 1
	## when it starts exactly where the previous chord on its side ends (a joint), for wall_closure_report().
	var wall_chords: PackedVector3Array = PackedVector3Array()
	var wall_chord_out: PackedVector2Array = PackedVector2Array()
	var wall_chord_joint: PackedByteArray = PackedByteArray()
	## Opening-flare wall chords as XZ point pairs (round 17 parity check).
	var flare_chords: PackedVector2Array = PackedVector2Array()


## One path (centre line) of the JSON, with the frozen per-sample arrays and the frozen
## interpolation (TrackModel.Path).
class BakePath:
	extends RefCounted
	var index: int = -1
	var id: String = ""
	var closed: bool = false
	var curb: float = 0.0
	var length: float = 0.0
	var wall_drag_mult: float = 1.0
	var points: PackedVector2Array = PackedVector2Array()
	var y: PackedFloat32Array = PackedFloat32Array()
	var bank: PackedFloat32Array = PackedFloat32Array()
	var half: PackedFloat32Array = PackedFloat32Array()
	var wall_pos: PackedFloat32Array = PackedFloat32Array()
	var wall_neg: PackedFloat32Array = PackedFloat32Array()
	var opening: PackedByteArray = PackedByteArray()
	var cumulative: PackedFloat32Array = PackedFloat32Array()
	var vtx_normal: PackedVector2Array = PackedVector2Array()
	## Frozen query window (TrackData.query_window): segments searched each side for the barrier.
	var window: int = 14
	var bounds: Rect2 = Rect2()
	## Bounding boxes of NEAREST_CHUNK consecutive segments (the exact whole-path nearest search).
	var chunks: Array[Rect2] = []

	func seg_count() -> int:
		return points.size() if closed else points.size() - 1

	func nxt(i: int) -> int:
		return (i + 1) % points.size()

	## lerpf that returns the end values exactly at f = 0 and f = 1, so the two segments either side
	## of a sample compute bit-identical values there.
	static func lx(a: float, b: float, f: float) -> float:
		if f <= 0.0:
			return a
		if f >= 1.0:
			return b
		return lerpf(a, b, f)

	func center(seg: int, f: float) -> Vector2:
		if f <= 0.0:
			return points[seg]
		if f >= 1.0:
			return points[nxt(seg)]
		return points[seg].lerp(points[nxt(seg)], f)

	## Lateral offset direction at (seg, f), scaled so that offset lat lands lat m from the segment's
	## line: the lerp of the two mitre vectors (unit bisector / cos(half turn)). On the inside of a
	## turn this is exactly where the frozen offsets of the two segments meet; on the outside it
	## covers the frozen corner fan.
	func normal(seg: int, f: float) -> Vector2:
		if f <= 0.0:
			return vtx_normal[seg]
		if f >= 1.0:
			return vtx_normal[nxt(seg)]
		return vtx_normal[seg].lerp(vtx_normal[nxt(seg)], f)

	func reach(seg: int, f: float) -> float:
		return lx(half[seg], half[nxt(seg)], f) + curb

	## Frozen surface height (TrackModel.Path.surface_y) at segment [param seg], fraction [param f].
	func height(seg: int, f: float, lat: float) -> float:
		var r: float = reach(seg, f)
		return lx(y[seg], y[nxt(seg)], f) + clampf(lat, -r, r) * tan(lx(bank[seg], bank[nxt(seg)], f))

	func centre_height(seg: int, f: float) -> float:
		return lx(y[seg], y[nxt(seg)], f)

	func wall(seg: int, f: float, side: int) -> float:
		var arr: PackedFloat32Array = wall_pos if side >= 0 else wall_neg
		return lx(arr[seg], arr[nxt(seg)], f)

	func along_of(seg: int, f: float) -> float:
		return cumulative[seg] + (cumulative[seg + 1] - cumulative[seg]) * f

	## Segment (x) and fraction (y) at [param along] m (wraps when closed, clamps when open).
	func seg_t_at(along: float) -> Vector2:
		var sv: float = fposmod(along, length) if closed else clampf(along, 0.0, length)
		var lo: int = 0
		var hi: int = seg_count() - 1
		while lo < hi:
			var mid: int = (lo + hi + 1) >> 1
			if cumulative[mid] <= sv:
				lo = mid
			else:
				hi = mid - 1
		var seg_len: float = cumulative[lo + 1] - cumulative[lo]
		return Vector2(lo, (sv - cumulative[lo]) / seg_len if seg_len > 0.0 else 0.0)

	## Nearest centre-line point to [param p]: [seg, t, distance, side (+1 normal side, -1 other)].
	## Searches [param window] segments each side of [param hint] (a closed path), or the whole path
	## (then skipping the segments within NEAREST_WINDOW of [param exclude] when it is >= 0). Only a
	## point strictly nearer than [param max_dist] counts (seg -1 when there is none).
	## when [param window] < 0. Segments whose centre-line height there is outside [y_lo, y_hi] are
	## skipped; seg is -1 when none is left.
	func nearest(p: Vector2, hint: int, window: int, y_lo: float = -INF, y_hi: float = INF, exclude: int = -1, max_dist: float = INF) -> PackedFloat32Array:
		var count: int = seg_count()
		var whole: bool = window < 0 or window * 2 + 1 >= count
		var best_i: int = -1
		var best_t: float = 0.0
		# Only a point strictly nearer than max_dist is looked for (the search prunes with it).
		var best_d: float = max_dist * max_dist if is_finite(max_dist) else INF
		if whole:
			# Exact branch and bound over NEAREST_CHUNK-segment boxes, in index order: a box whose
			# distance is not below the best so far cannot hold a strictly nearer segment.
			for ci in chunks.size():
				var r: Rect2 = chunks[ci]
				var dx: float = maxf(maxf(r.position.x - p.x, p.x - r.end.x), 0.0)
				var dy: float = maxf(maxf(r.position.y - p.y, p.y - r.end.y), 0.0)
				if dx * dx + dy * dy >= best_d:
					continue
				for i in range(ci * NEAREST_CHUNK, mini((ci + 1) * NEAREST_CHUNK, count)):
					if exclude >= 0:
						var dseg: int = absi(i - exclude)
						if closed:
							dseg = mini(dseg, count - dseg)
						if dseg <= NEAREST_WINDOW:
							continue
					var a: Vector2 = points[i]
					var ab: Vector2 = points[nxt(i)] - a
					var l2: float = ab.length_squared()
					var t: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0) if l2 > 0.0 else 0.0
					var d: float = p.distance_squared_to(a + ab * t)
					if d >= best_d:
						continue
					var yc: float = centre_height(i, t)
					if yc < y_lo or yc > y_hi:
						continue
					best_d = d
					best_i = i
					best_t = t
		else:
			for o in range(-window, window + 1):
				var i: int = hint + o
				if closed:
					i = posmod(i, count)
				elif i < 0 or i >= count:
					continue
				var a: Vector2 = points[i]
				var ab: Vector2 = points[nxt(i)] - a
				var l2: float = ab.length_squared()
				var t: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0) if l2 > 0.0 else 0.0
				var d: float = p.distance_squared_to(a + ab * t)
				if d >= best_d:
					continue
				var yc: float = centre_height(i, t)
				if yc < y_lo or yc > y_hi:
					continue
				best_d = d
				best_i = i
				best_t = t
		if best_i < 0:
			return PackedFloat32Array([-1.0, 0.0, INF, 1.0])
		var a2: Vector2 = points[best_i]
		var ab2: Vector2 = points[nxt(best_i)] - a2
		var side: float = 1.0 if (p - (a2 + ab2 * best_t)).dot(Vector2(-ab2.y, ab2.x)) >= 0.0 else -1.0
		return PackedFloat32Array([float(best_i), best_t, sqrt(best_d), side])

	## Clamped projection of [param p] onto segment [param seg] alone: [t, distance, side]. Inside
	## the cells of a segment (between its two mitre lines) this is the frozen nearest point, also on
	## the inside of a turn, where the frozen surface steps at the mitre line (two feet).
	func project(seg: int, p: Vector2) -> PackedFloat32Array:
		var a: Vector2 = points[seg]
		var ab: Vector2 = points[nxt(seg)] - a
		var l2: float = ab.length_squared()
		var t: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0) if l2 > 0.0 else 0.0
		var foot: Vector2 = a if t <= 0.0 else (points[nxt(seg)] if t >= 1.0 else a + ab * t)
		var side: float = 1.0 if (p - foot).dot(Vector2(-ab.y, ab.x)) >= 0.0 else -1.0
		return PackedFloat32Array([t, p.distance_to(foot), side])

	## How far [param p] is past this road's wall (negative = inside its corridor), counting only
	## segments at the level [y_lo, y_hi]; INF when none is.
	func excess(p: Vector2, y_lo: float, y_hi: float) -> float:
		if not bounds.has_point(p):
			return INF
		var h: PackedFloat32Array = nearest(p, -1, -1, y_lo, y_hi)
		if h[0] < 0.0:
			return INF
		return h[2] - wall(int(h[0]), h[1], int(h[3]))

	## How far [param p] is past this road's deck edge (negative = on the deck), at the level.
	func deck_excess(p: Vector2, y_lo: float, y_hi: float) -> float:
		if not bounds.has_point(p):
			return INF
		var h: PackedFloat32Array = nearest(p, -1, -1, y_lo, y_hi)
		if h[0] < 0.0:
			return INF
		return h[2] - reach(int(h[0]), h[1])


## A surface region a deck triangle is clipped against (a pad or a zone).
class Region:
	extends RefCounted
	var polygon: PackedVector2Array = PackedVector2Array()
	var bounds: Rect2 = Rect2()
	var surface_id: int = 0
	## Level test: pad (|h - pad_height| <= tol) or zone (TrackModel.surface_zone_at rules).
	var is_pad: bool = false
	var pad_height: float = 0.0
	var h_min: float = 0.0
	var h_max: float = 0.0
	var vertex_heights: PackedFloat32Array = PackedFloat32Array()
	var triangles: PackedInt32Array = PackedInt32Array()
	var flat_height: float = 0.0


## Ground and wall accumulators of one bake.
class Acc:
	extends RefCounted
	var ground: PackedVector3Array = PackedVector3Array()
	var surf: PackedInt32Array = PackedInt32Array()
	var walls: Dictionary = {}  # wall attr id (int) -> PackedVector3Array
	var clipped: int = 0
	var fallback: int = 0
	var walls_dropped_junction: int = 0
	var fences_dropped: int = 0
	var fences_clipped: int = 0
	var walls_clipped: int = 0
	var walls_clipped_junction: int = 0
	var edges_outer: int = 0
	var edges_end: int = 0
	var edges_step: int = 0
	var edges_bad: PackedStringArray = PackedStringArray()
	var edges_bad_count: int = 0
	## Final-mesh watertightness (_check_final): emitted deck edges without their expected partner.
	var final_edges: int = 0
	var final_bad: PackedStringArray = PackedStringArray()
	var final_bad_count: int = 0
	var final_degenerate: int = 0
	## Frozen-step vertices: pairs (lower, upper) at the same XZ, for the runner's cast check.
	var step_points: PackedVector3Array = PackedVector3Array()
	## Seam probes at the ownership cut points: x, one side's frozen height, z; and the other side's.
	var seam_points: PackedVector3Array = PackedVector3Array()
	var seam_alt: PackedFloat32Array = PackedFloat32Array()
	## Unclipped wall chords (see BakeResult.wall_chords).
	var wall_chords: PackedVector3Array = PackedVector3Array()
	var wall_chord_out: PackedVector2Array = PackedVector2Array()
	var wall_chord_joint: PackedByteArray = PackedByteArray()
	var edge_splits: int = 0
	var smooth_splits: int = 0
	## Splits past REFINE_DEPTH because an edge middle (or the centroid) belongs to another road than the
	## ends (round 18).
	var owner_splits_deep: int = 0
	var centroid_splits: int = 0
	var cut_cells: int = 0
	var cut_points: int = 0
	var fold_points: int = 0
	var three_owner_cells: int = 0
	var owner_vertices: int = 0
	var owner_gate_skips: int = 0
	var owner_samples: int = 0
	var wall_refined: int = 0
	var flare_points: int = 0
	## Flare wall chords (pairs of XZ points), for the parity check.
	var flare_chords: PackedVector2Array = PackedVector2Array()
	var edge_fans: int = 0
	var edge_fan_triangles: int = 0
	var edge_fans_failed: int = 0
	var walls_in_opening: int = 0
	var deck_triangles: int = 0
	## Deck cell outlines (round 18, B2): per base cell of every deck, its XZ outline (the two rows and
	## the edge fans' frozen edge points, the outer side moved inward, see ZONE_HOLE_DEPTH), its
	## centre-line height and its bounds. The zone ground is clipped by the cells at its level.
	var deck_cells: Array[PackedVector2Array] = []
	var deck_cell_y: PackedFloat32Array = PackedFloat32Array()
	var deck_cell_rect: Array[Rect2] = []
	var zone_tris: int = 0
	var zone_tris_clipped: int = 0
	var zone_hole_splits: int = 0
	var zone_pieces_failed: int = 0
	var zone_convex_fallback: int = 0
	var zone_rounding: int = 0
	## First failures of the zone clip (what and where), for the bake notes.
	var zone_fail_info: PackedStringArray = PackedStringArray()
	var zone_area_removed: float = 0.0


## State of one deck's bake (_bake_deck): the road, the roads that can own its points, and the
## per-edge caches that make the refinement and the ownership cuts conforming.
class DeckCtx:
	extends RefCounted
	var bp: BakePath = null
	var others: Array[BakePath] = []
	## Per other road, its gate-deck along spans: a static owner nowhere inside them (the deck is a mover).
	var other_skip: Array[PackedVector2Array] = []
	var sep: float = 0.0
	var keep_band: float = 0.0
	var switch_margin: float = 0.0
	var local: Array[Region] = []
	var level_tol: float = 0.0
	var pad_tol: float = 0.0
	var road_id: int = 0
	var acc: Acc = null
	## Vertex ids (Vector3 -> int) and positions, shared by the base grid check and the edge caches.
	var vid: Dictionary = {}
	var vpos: PackedVector3Array = PackedVector3Array()
	## Edge key -> Vector4(x, height, z, owner) of the split midpoint, or null when the edge is not split.
	var split: Dictionary = {}
	## Edge key -> Vector4(x, z, height on the lower-id end's side, height on the other side).
	var cuts: Dictionary = {}
	## Final-mesh check: XZ edge (Vector4) -> occurrences, and -> base edge key it lies on (-1 inside a cell).
	var fin_count: Dictionary = {}
	var fin_tag: Dictionary = {}


func _initialize() -> void:
	var in_dir: String = DEFAULT_IN
	var tracks: PackedStringArray = DEFAULT_TRACKS
	var course_out: String = ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--in="):
			in_dir = arg.substr(5)
		elif arg.begins_with("--tracks="):
			tracks = arg.substr(9).split(",", false)
		elif arg.begins_with("--course-out="):
			course_out = arg.substr(13)
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	if surfaces == null or walls == null:
		print("FAIL core registries do not load")
		quit(1)
		return
	var failures: int = 0
	for id in tracks:
		var doc: Dictionary = load_doc(in_dir.path_join("%s.json" % id))
		if doc.is_empty():
			print("FAIL %s: no JSON (run tools/legacy_track_export.gd first)" % id)
			failures += 1
			continue
		var t0: int = Time.get_ticks_msec()
		var baked: BakeResult = bake_doc(doc, surfaces, walls)
		if not baked.problem.is_empty():
			print("FAIL %s bake: %s" % [id, baked.problem])
			failures += 1
			continue
		var bake_s: float = float(Time.get_ticks_msec() - t0) / 1000.0
		print("BAKED %s: %s" % [id, JSON.stringify(baked.stats)])
		print("MESH HASH %s: %s" % [id, mesh_hash(baked)])
		# Opening-flare wall chords for the parity check (tool output, build/ is gitignored).
		var fc: FileAccess = FileAccess.open(ProjectSettings.globalize_path(in_dir.path_join("%s_flare_walls.csv" % id)), FileAccess.WRITE)
		if fc != null:
			fc.store_line("x0,z0,x1,z1")
			for ci in range(0, baked.flare_chords.size() - 1, 2):
				fc.store_line("%.4f,%.4f,%.4f,%.4f" % [baked.flare_chords[ci].x, baked.flare_chords[ci].y, baked.flare_chords[ci + 1].x, baked.flare_chords[ci + 1].y])
			fc.close()
		for note in baked.notes:
			print("  note: %s" % note)
		var budget: String = budget_problem(baked)
		if budget.begins_with("FAIL"):
			failures += 1
		print("%s %s" % [budget, id])
		var fin: Dictionary = baked.stats["deck_final_edges"]
		if int(fin["unexpected"]) == 0 and int(baked.stats["deck_open_edges"]["unexpected"]) == 0:
			print("PASS %s: deck watertight (base grid and all %d emitted deck edges)" % [id, int(fin["edges"])])
		else:
			print("FAIL %s: deck edges without their partner: base %d, emitted %d" % [id, int(baked.stats["deck_open_edges"]["unexpected"]), int(fin["unexpected"])])
			failures += 1
		for variant in ["normal", "mirrored"]:
			var data: TrackCollisionData = baked.data if variant == "normal" else baked.data.mirrored()
			var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(data, surfaces, walls, PROBE_MAX_DROP)
			if checked.problem.is_empty():
				print("PASS %s %s: checked_query built the query and the load checks passed" % [id, variant])
				if variant == "normal":
					var seam: Dictionary = seam_cast_report(checked.query, baked)
					if int(seam["fell"]) == 0:
						print("PASS %s: none of the %d seam probes falls through (%d hit a surface above the deck)" % [id, baked.seam_points.size(), int(seam["above"])])
					else:
						print("FAIL %s: %d of %d seam probes fell through: %s" % [id, int(seam["fell"]), baked.seam_points.size(), seam["listed"]])
						failures += 1
					var step: String = step_cast_problem(checked.query, baked)
					if step.is_empty():
						print("PASS %s: none of the %d step-vertex casts falls through the deck" % [id, baked.step_points.size() / 2])
					else:
						print("FAIL %s: %s" % [id, step])
						failures += 1
					var t1: int = Time.get_ticks_msec()
					var foot: Dictionary = footprint_report(checked.query, baked)
					if int(foot["fell"]) == 0:
						print("PASS %s: footprint sweep, none of the %d casts falls through (%d needed the candidate recast)" % [id, int(foot["casts"]), int(foot["recast"])])
					else:
						print("FAIL %s: footprint sweep, %d of %d casts fell through: %s" % [id, int(foot["fell"]), int(foot["casts"]), foot["listed"]])
						failures += 1
					var t2: int = Time.get_ticks_msec()
					var wc: Dictionary = wall_closure_report(checked.query, baked)
					if int(wc["open"]) == 0:
						print("PASS %s: wall-chord closure, none of the %d probes passes a chord by more than %.3f m (%d stopped in front, max past %.5f m)" % [id, int(wc["probes"]), WALL_CLOSURE_TOL, int(wc["in_front"]), float(wc["max_past"])])
					else:
						print("FAIL %s: wall-chord closure, %d of %d probes pass a chord by more than %.3f m: %s" % [id, int(wc["open"]), int(wc["probes"]), WALL_CLOSURE_TOL, wc["listed"]])
						failures += 1
					print("TIME %s: bake %.1f s, footprint sweep %.1f s, wall closure %.1f s" % [id, bake_s, float(t2 - t1) / 1000.0, float(Time.get_ticks_msec() - t2) / 1000.0])
					failures += print_course(id, doc, baked, checked.query, surfaces, course_out)
				checked.query.dispose()
			else:
				print("FAIL %s %s: %s" % [id, variant, checked.problem])
				failures += 1
	quit(0 if failures == 0 else 1)


## Course half of the run: builds the course of [param doc] on [param query], prints the oracle's counts and every
## builder line (COURSE <line>), saves the CourseData to [param course_out]/<id>_course.res when that is set. Returns
## 1 when the course could not be authored or a line is FAIL or NOT_ASSESSED, else 0.
static func print_course(id: String, doc: Dictionary, baked: BakeResult, query: CollisionQuery, surfaces: SurfaceSet,
		course_out: String) -> int:
	var cb: CourseBuild = build_course(doc, baked, query, surfaces, null, id)
	if not cb.problem.is_empty():
		print("FAIL %s course: %s" % [id, cb.problem])
		return 1
	print("COURSE %s: %s" % [id, JSON.stringify(cb.stats)])
	for line in cb.result.lines:
		print("COURSE %s" % line.text())
	if not cb.result.ok():
		print("FAIL %s course: a CourseBuilder line is FAIL or NOT_ASSESSED" % id)
		return 1
	print("PASS %s course: %d CourseBuilder lines, none FAIL or NOT_ASSESSED" % [id, cb.result.lines.size()])
	if not course_out.is_empty():
		var path: String = course_out.path_join("%s_course.res" % id)
		var err: Error = ResourceSaver.save(cb.result.course, path)
		print("%s %s course saved to %s (error %d)" % ["PASS" if err == OK else "FAIL", id, path, err])
		return 0 if err == OK else 1
	return 0


## ADR-0005 I12 on [param baked]: "PASS", "WARN" or "FAIL" followed by the ground + wall count
## against TRI_WARN / TRI_FAIL.
static func budget_problem(baked: BakeResult) -> String:
	var n: int = int(baked.stats["collision_triangles"])
	var verdict: String = "FAIL" if n > TRI_FAIL else ("WARN" if n > TRI_WARN else "PASS")
	return "%s I12 budget: %d collision triangles (ground %d + walls %d; WARN > %d, FAIL > %d) on" % [verdict, n,
			int(baked.stats["ground_triangles"]), n - int(baked.stats["ground_triangles"]), TRI_WARN, TRI_FAIL]


## Reads and parses the JSON at [param path] (res:// or absolute). Returns {} when it is missing
## or not a JSON object.
static func load_doc(path: String) -> Dictionary:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs_path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(abs_path))
	return parsed if parsed is Dictionary else {}


## Bakes the parsed extractor document [param doc] into a TrackCollisionData, with ids from
## [param surfaces] and [param walls] (the core registries). Never builds a query. Allocates:
## tool time only. Main thread only (Geometry2D is thread-safe, but keep tools simple).
static func bake_doc(doc: Dictionary, surfaces: SurfaceSet, walls: WallAttrSet) -> BakeResult:
	var result: BakeResult = BakeResult.new()
	if surfaces == null or walls == null:
		result.problem = "no core SurfaceSet / WallAttrSet"
		return result
	if str(doc.get("format", "")) != FORMAT_NAME or int(doc.get("version", -1)) != FORMAT_VERSION:
		result.problem = "not a %s v%d document (format %s, version %s)" % [FORMAT_NAME, FORMAT_VERSION, doc.get("format"), doc.get("version")]
		return result
	for key in ["paths", "ramps", "pads", "zones", "movers", "ground_y", "level_separation", "surface_height_tolerance", "pad_height_tolerance", "deck_thickness"]:
		if not doc.has(key):
			result.problem = "document has no '%s'" % key
			return result
	var road_id: int = _surface_id(surfaces, KIND_ROAD)
	var pad_id: int = _surface_id(surfaces, KIND_PAD)
	var ramp_id: int = _surface_id(surfaces, KIND_RAMP)
	var standard: WallAttr = walls.attr_of(WALL_STANDARD)
	if road_id < 0 or pad_id < 0 or ramp_id < 0 or standard == null:
		result.problem = "core registries lack road / boost_pad / trick_ramp / standard"
		return result
	var paths: Array[BakePath] = []
	for pd in doc["paths"]:
		var bp: BakePath = _path_from(pd)
		if bp != null:
			bp.window = int(doc.get("query_window", bp.window))
		if bp == null:
			result.problem = "path %s is malformed" % str((pd as Dictionary).get("id", "?"))
			return result
		paths.append(bp)
	if paths.is_empty() or paths[0].index != -1 or not paths[0].closed:
		result.problem = "the first path must be the closed main loop (index -1)"
		return result
	var regions: Array[Region] = []
	for pad in doc["pads"]:
		regions.append(_pad_region(pad, pad_id))
	var zones: Array = doc["zones"]
	var zone_regions: Array[Region] = []
	for z in zones:
		var kind: StringName = StringName(str(z["kind"]))
		var sid: int = _surface_id(surfaces, kind)
		if sid < 0:
			result.problem = "zone %s has kind %s, not in the core SurfaceSet" % [z["id"], kind]
			return result
		var zr: Region = _zone_region(z, sid)
		regions.append(zr)
		zone_regions.append(zr)
	var level_tol: float = float(doc["surface_height_tolerance"])
	var pad_tol: float = float(doc["pad_height_tolerance"])
	var sep: float = float(doc["level_separation"])
	var ground_y: float = float(doc["ground_y"])
	var acc: Acc = Acc.new()
	var removed: Dictionary = _gate_deck_spans(doc["movers"])
	for bp in paths:
		_bake_deck(bp, removed.get(bp.index, PackedVector2Array()), regions, paths, float(doc["level_separation"]),
				float(doc.get("road_keep_band", 0.0)), float(doc.get("branch_switch_margin", 0.0)), level_tol, pad_tol, road_id, acc, removed)
	var n_deck: int = acc.surf.size()
	for rp in doc["ramps"]:
		var ri: int = int(rp["path"])
		var bp: BakePath = _path_of(paths, ri)
		if bp == null:
			result.problem = "ramp on unknown path %d" % ri
			return result
		_bake_ramp(bp, rp, ramp_id, acc)
	var n_ramp: int = acc.surf.size()
	for zi in zones.size():
		if not bool(zones[zi]["on_road"]):
			_bake_zone_ground(zone_regions[zi], acc, sep)
	var n_zone: int = acc.surf.size()
	_bake_floor(paths, ground_y, road_id, acc)
	for bp in paths:
		var attr: WallAttr = _nearest_attr(walls, bp.wall_drag_mult)
		if absf(attr.scrape_drag_mult - bp.wall_drag_mult) > AREA_EPS:
			result.notes.append("path %s wall_drag_mult %s has no exact core attribute; used %s (%s)" % [bp.id, bp.wall_drag_mult, attr.name, attr.scrape_drag_mult])
		_bake_walls(bp, paths, sep, ground_y, attr.id, acc)
	for zi in zones.size():
		if bool(zones[zi]["fence"]):
			_bake_fence(zones[zi], zone_regions[zi], paths, sep, standard.id, acc)
	var data: TrackCollisionData = TrackCollisionData.new()
	data.ground_faces = acc.ground
	data.surface_of_face = acc.surf
	var wall_faces: Array[PackedVector3Array] = []
	var wall_ids: PackedInt32Array = PackedInt32Array()
	var attr_ids: Array = acc.walls.keys()
	attr_ids.sort()
	for aid in attr_ids:
		var faces: PackedVector3Array = acc.walls[aid]
		if faces.is_empty():
			continue
		wall_faces.append(faces)
		wall_ids.append(int(aid))
	data.wall_faces = wall_faces
	data.wall_attr_ids = wall_ids
	var movers: Array[MoverDef] = []
	var mover_docs: Array = doc["movers"]
	for mi in mover_docs.size():
		var md: MoverDef = _mover_from(mover_docs[mi], mi + 1, float(doc["deck_thickness"]), road_id, standard.id)
		if md == null:
			result.problem = "mover %s (kind %s) cannot be converted" % [mover_docs[mi].get("id"), mover_docs[mi].get("kind")]
			return result
		movers.append(md)
	data.movers = movers
	var main: BakePath = paths[0]
	var c0: Vector2 = main.center(0, 0.0)
	data.probe_point = Vector3(c0.x, main.height(0, 0.0, 0.0) + PROBE_LIFT, c0.y)
	data.probe_surface_id = road_id
	var layout: String = data.layout_error()
	if not layout.is_empty():
		result.problem = "baked data layout: %s" % layout
		return result
	for e in acc.edges_bad:
		result.notes.append("open deck edge (watertightness): %s" % e)
	for e in acc.final_bad:
		result.notes.append("emitted deck edge without its partner (watertightness): %s" % e)
	if acc.three_owner_cells > 0:
		result.notes.append("%d deck leaves with three owners were emitted uncut" % acc.three_owner_cells)
	if acc.zone_pieces_failed > 0:
		result.notes.append("%d zone ground pieces were not clipped or triangulated (round 18 zone clip): %s" % [acc.zone_pieces_failed, "; ".join(acc.zone_fail_info)])
	if acc.fallback > 0:
		result.notes.append("%d deck triangles classified by centroid (a clip made a hole or a piece did not triangulate)" % acc.fallback)
	for bp in paths:
		if not is_equal_approx(_path_floor_drag(doc, bp.index), 1.0):
			result.notes.append("path %s floor_drag_mult %s is a road property with no core surface; baked as its surfaces (story 026 parity gap)" % [bp.id, _path_floor_drag(doc, bp.index)])
	var n_wall: int = 0
	for f in wall_faces:
		n_wall += int(f.size() / 3.0)
	result.stats = {
		"ground_triangles": data.ground_triangle_count(), "wall_triangles_total": n_wall,
		"collision_triangles": data.ground_triangle_count() + n_wall,
		"ground_by_part": {"decks": n_deck, "ramps": n_ramp - n_deck, "zones": n_zone - n_ramp, "floor": acc.surf.size() - n_zone},
		"clipped_triangles": acc.clipped,
		"wall_shapes": wall_ids.size(), "wall_attr_ids": Array(wall_ids),
		"wall_triangles": wall_faces.map(func(f: PackedVector3Array) -> int: return int(f.size() / 3.0)),
"wall_chords_clipped": acc.walls_clipped, "walls_clipped_junction": acc.walls_clipped_junction, "walls_dropped_junction": acc.walls_dropped_junction,
		"fence_pieces_dropped": acc.fences_dropped, "fence_pieces_clipped_at_deck": acc.fences_clipped, "wall_pieces_refined": acc.wall_refined, "flare_wall_pieces": acc.flare_points, "deck_edge_fans": acc.edge_fans, "deck_edge_fan_triangles": acc.edge_fan_triangles, "deck_edge_fans_failed": acc.edge_fans_failed,
		"wall_pieces_at_opening_offset": acc.walls_in_opening,
		"zone_ground": {"triangles": acc.zone_tris, "clipped_by_deck": acc.zone_tris_clipped, "hole_splits": acc.zone_hole_splits,
				"pieces_failed": acc.zone_pieces_failed, "convex_fallback": acc.zone_convex_fallback, "rounding_slivers": acc.zone_rounding, "area_removed_m2": snappedf(acc.zone_area_removed, 0.001), "deck_cells": acc.deck_cells.size()},
		"deck_leaf_triangles": acc.deck_triangles, "edge_splits": acc.edge_splits, "smooth_splits_past_refine_depth": acc.smooth_splits, "owner_splits_past_refine_depth": acc.owner_splits_deep, "centroid_splits": acc.centroid_splits,
		"ownership_cut_cells": acc.cut_cells, "ownership_cut_points": acc.cut_points, "fold_points": acc.fold_points, "three_owner_cells_uncut": acc.three_owner_cells,
		"vertices_given_to_owner": acc.owner_vertices, "owner_samples_given_to_other_road": acc.owner_samples,
		"seam_probes": acc.seam_points.size(),
		"deck_open_edges": {"outer": acc.edges_outer, "path_end_or_gate": acc.edges_end, "frozen_step": acc.edges_step,
				"unexpected": acc.edges_bad_count},
		"deck_final_edges": {"edges": acc.final_edges, "unexpected": acc.final_bad_count, "degenerate_under_0.1mm": acc.final_degenerate},
		"movers": movers.size(),
		"solid_movers": movers.filter(func(m: MoverDef) -> bool: return m.solid).size(),
	}
	result.step_points = acc.step_points
	result.seam_points = acc.seam_points
	result.seam_alt = acc.seam_alt
	result.paths = paths
	result.gate_spans = removed
	result.sep = sep
	result.ground_y = ground_y
	result.wall_chords = acc.wall_chords
	result.wall_chord_out = acc.wall_chord_out
	result.wall_chord_joint = acc.wall_chord_joint
	result.flare_chords = acc.flare_chords
	result.data = data
	return result


## Casts straight down at every seam probe of [param baked] (each two-owner leaf's chord middle,
## and its cut points SEAM_CHECK_OFF inside the leaf). Returns {"fell": count, "above": count,
## "listed": first few falls}: a fall-through is a miss or a hit more than SEAM_CHECK_TOL under the
## lower side (the step check's rule); a hit more than SEAM_CHECK_TOL over the upper side is another
## surface over the deck there (a mover at t = 0), counted in "above". Heights are the equivalence
## run's job.
static func seam_cast_report(query: CollisionQuery, baked: BakeResult) -> Dictionary:
	var cursor: QueryCursor = QueryCursor.new()
	var hit: GroundHit = GroundHit.new()
	var bad: PackedStringArray = PackedStringArray()
	var n_bad: int = 0
	var n_above: int = 0
	for k in baked.seam_points.size():
		var p: Vector3 = baked.seam_points[k]
		var alt: float = baked.seam_alt[k]
		var top: float = maxf(p.y, alt)
		var low: float = minf(p.y, alt)
		var got: bool = query.cast_ground(cursor, Vector3(p.x, top + STEP_CAST_START, p.z), Vector3.DOWN,
				STEP_CAST_START + (top - low) + SEAM_CHECK_TOL * 2.0, 0.0, hit)
		if not got or hit.point.y < low - SEAM_CHECK_TOL:
			n_bad += 1
			if bad.size() < EDGES_LISTED:
				bad.append("%s (side heights %.4f / %.4f, %s)" % [Vector2(p.x, p.z), p.y, alt, "hit %.4f" % hit.point.y if got else "no hit"])
		elif hit.point.y > top + SEAM_CHECK_TOL:
			n_above += 1
	return {"fell": n_bad, "above": n_above, "listed": ", ".join(bad)}


## seam_cast_report() as a problem string: "" when no seam probe falls through.
static func seam_cast_problem(query: CollisionQuery, baked: BakeResult) -> String:
	var r: Dictionary = seam_cast_report(query, baked)
	if int(r["fell"]) == 0:
		return ""
	return "%d of %d seam probes fell through both sides: %s" % [int(r["fell"]), baked.seam_points.size(), r["listed"]]


## Casts straight down exactly at every frozen-step vertex of [param baked] (where two segments'
## rows meet at two heights) and returns "" when no cast falls through the deck (a miss, or a hit
## below the lower side by more than STEP_CAST_EPS), else the count and the first few. The
## watertightness check of a step that a topology count cannot see. A hit above the upper side
## (another surface over the deck there) is not a fall-through; the equivalence run measures heights.
static func step_cast_problem(query: CollisionQuery, baked: BakeResult) -> String:
	var cursor: QueryCursor = QueryCursor.new()
	var hit: GroundHit = GroundHit.new()
	var bad: PackedStringArray = PackedStringArray()
	var n_bad: int = 0
	var pts: PackedVector3Array = baked.step_points
	for i in range(0, pts.size() - 1, 2):
		var lo: Vector3 = pts[i]
		var hi: Vector3 = pts[i + 1]
		var start: Vector3 = Vector3(lo.x, hi.y + STEP_CAST_START, lo.z)
		var got: bool = query.cast_ground(cursor, start, Vector3.DOWN, STEP_CAST_START + (hi.y - lo.y) + STEP_CAST_EPS, 0.0, hit)
		if not got or hit.point.y < lo.y - STEP_CAST_EPS:
			n_bad += 1
			if bad.size() < EDGES_LISTED:
				bad.append("%s (step %.4f..%.4f, %s)" % [Vector2(lo.x, lo.z), lo.y, hi.y, "hit %s" % hit.point if got else "no hit"])
	if n_bad == 0:
		return ""
	return "%d of %d step-vertex casts fell through the deck: %s" % [n_bad, pts.size() / 2, ", ".join(bad)]


## SHA-256 (hex) over the baked data: ground faces, surface ids, wall faces and attribute ids, and every
## mover's definition and keys. Two bakes of one document must print the same hash (determinism).
static func mesh_hash(baked: BakeResult) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(baked.data.ground_faces.to_byte_array())
	ctx.update(baked.data.surface_of_face.to_byte_array())
	for faces in baked.data.wall_faces:
		ctx.update(faces.to_byte_array())
	ctx.update(baked.data.wall_attr_ids.to_byte_array())
	for m in baked.data.movers:
		ctx.update(var_to_bytes([m.id, m.shape, m.solid, m.period, m.half_extents, m.radius, m.half_height, m.surface_id, m.wall_attr_id]))
		ctx.update(m.key_t.to_byte_array())
		ctx.update(m.key_pos.to_byte_array())
		ctx.update(m.key_rot.to_byte_array())
	return ctx.finish().hex_encode()


## Footprint sweep: casts down on a dense lattice over every deck's frozen footprint (see FOOT_*),
## independent of the bake's cells, cut points and seam probes. Per point the cast starts
## FOOT_CAST_START over the own road's frozen height h0 there, so only this level is seen; a miss, a
## hit more than FOOT_FALL_TOL under h0 or a floor hit goes to the recast: from over the highest
## frozen candidate (h0, the own road's other leg and every other road whose deck holds the point at
## the level) down to FOOT_FALL_TOL under the lowest. A recast that still misses, lands lower or on
## the floor is a fall-through. Gate-deck spans (movers) are skipped. Returns {"casts", "recast",
## "fell", "listed"}. Tool time only.
## [codeblock]
## var foot: Dictionary = Bake.footprint_report(checked.query, baked)
## assert(int(foot["fell"]) == 0, foot["listed"])
## [/codeblock]
static func footprint_report(query: CollisionQuery, baked: BakeResult) -> Dictionary:
	var cursor: QueryCursor = QueryCursor.new()
	var hit: GroundHit = GroundHit.new()
	var dist: PackedFloat32Array = PackedFloat32Array([0.0])
	var n: int = 0
	var recast: int = 0
	var fell: int = 0
	var listed: PackedStringArray = PackedStringArray()
	for bp in baked.paths:
		var skip: PackedVector2Array = baked.gate_spans.get(bp.index, PackedVector2Array())
		var n_x: int = int(floor(bp.length / FOOT_ALONG))
		for k in n_x:
			var st: Vector2 = bp.seg_t_at((float(k) + 0.5) * FOOT_ALONG)
			var seg: int = int(st.x)
			if _in_spans((bp.cumulative[seg] + bp.cumulative[seg + 1]) * 0.5, skip):
				continue
			var left: Vector2 = _foot_edge(bp, seg, st.y, -1)
			var right: Vector2 = _foot_edge(bp, seg, st.y, 1)
			var width: float = left.distance_to(right)
			if width <= 2.0 * FOOT_EDGE_IN:
				continue
			var n_lat: int = maxi(1, ceili((width - 2.0 * FOOT_EDGE_IN) / FOOT_LAT))
			var phase: float = fposmod(0.5 + float(k) * R2_A1, 1.0)
			for j in n_lat:
				var p: Vector2 = left.lerp(right, (FOOT_EDGE_IN + (width - 2.0 * FOOT_EDGE_IN) * (float(j) + phase) / float(n_lat)) / width)
				var h0: float = _deck_height(bp, p, seg, st.y, dist)
				n += 1
				var got: bool = query.cast_ground(cursor, Vector3(p.x, h0 + FOOT_CAST_START, p.y), Vector3.DOWN, FOOT_CAST_START + FOOT_FALL_TOL, 0.0, hit)
				if got and _foot_ok(baked, hit.point.y, h0):
					continue
				recast += 1
				var hs: Vector2 = _foot_candidates(baked, bp, p, seg, h0)
				got = query.cast_ground(cursor, Vector3(p.x, hs.y + FOOT_CAST_START, p.y), Vector3.DOWN, FOOT_CAST_START + (hs.y - hs.x) + FOOT_FALL_TOL, 0.0, hit)
				if got and _foot_ok(baked, hit.point.y, hs.x):
					continue
				fell += 1
				if listed.size() < EDGES_LISTED:
					listed.append("path %s (%.3f, %.3f) frozen %.4f..%.4f, %s" % [bp.id, p.x, p.y, hs.x, hs.y, "hit %.4f" % hit.point.y if got else "no hit"])
	return {"casts": n, "recast": recast, "fell": fell, "listed": ", ".join(listed)}


## A footprint hit at [param y] holds a deck whose lowest frozen height is [param low]: not more than
## FOOT_FALL_TOL under it, and not the floor unless the deck itself is at the floor.
static func _foot_ok(baked: BakeResult, y: float, low: float) -> bool:
	if y < low - FOOT_FALL_TOL:
		return false
	return not (absf(y - baked.ground_y) <= FLOOR_HIT_EPS and low > baked.ground_y + FLOOR_HIT_EPS * 10.0)


## The frozen deck edge of cross-section (seg, f) on [param side]: the first point out along the
## lerped mitre direction where the road's own frozen excess over its reach turns positive (marched
## FOOT_EDGE_MARCH, bisected FOOT_EDGE_BISECT times; the inner end is kept); the nominal mitre point
## when none is found.
static func _foot_edge(bp: BakePath, seg: int, f: float, side: int) -> Vector2:
	var c: Vector2 = bp.center(seg, f)
	var dir: Vector2 = bp.normal(seg, f)
	var u: Vector2 = dir.normalized() * float(side)
	var s_max: float = bp.reach(seg, f) * dir.length() + ROOT_SPAN
	var prev: float = 0.0
	var s: float = FOOT_EDGE_MARCH
	while s <= s_max:
		if _excess_at(bp, c + u * s, seg, false) > 0.0:
			var lo: float = prev
			var hi: float = s
			for it in FOOT_EDGE_BISECT:
				var mid: float = (lo + hi) * 0.5
				if _excess_at(bp, c + u * mid, seg, false) > 0.0:
					hi = mid
				else:
					lo = mid
			return c + u * lo
		prev = s
		s += FOOT_EDGE_MARCH
	return c + dir * (bp.reach(seg, f) * float(side))


## Lowest (x) and highest (y) frozen deck height at [param p]: [param h0] (the own road from its
## segment), the own road's other leg at the level, and every other road whose deck holds p there.
static func _foot_candidates(baked: BakeResult, bp: BakePath, p: Vector2, seg: int, h0: float) -> Vector2:
	var lo: float = h0
	var hi: float = h0
	for other in baked.paths:
		if other != bp and not other.bounds.has_point(p):
			continue
		var h: PackedFloat32Array = other.nearest(p, -1, -1, h0 - baked.sep, h0 + baked.sep, seg if other == bp else -1)
		if h[0] < 0.0 or h[2] > other.reach(int(h[0]), h[1]):
			continue
		var y: float = other.height(int(h[0]), h[1], h[2] * h[3])
		lo = minf(lo, y)
		hi = maxf(hi, y)
	return Vector2(lo, hi)


## Wall-chord closure probe over every unclipped wall chord of [param baked] (see WALL_CLOSURE_*): at
## the chord middle, and at its start when it is a joint with the previous chord. A probe is open when
## the sweep misses or stops more than WALL_CLOSURE_TOL past the chord line (a gap between chords, or
## a chord absent from the query); a stop more than that in front of it (another wall or a mover there,
## or a start inside one) is counted in "in_front". Returns {"probes", "open", "in_front", "max_past",
## "listed"}.
## [codeblock]
## var wc: Dictionary = Bake.wall_closure_report(checked.query, baked)
## assert(int(wc["open"]) == 0, wc["listed"])
## [/codeblock]
static func wall_closure_report(query: CollisionQuery, baked: BakeResult) -> Dictionary:
	var cursor: QueryCursor = QueryCursor.new()
	var hit: WallHit = WallHit.new()
	var n: int = 0
	var open: int = 0
	var front: int = 0
	var max_past: float = -INF
	var listed: PackedStringArray = PackedStringArray()
	for i in baked.wall_chord_out.size():
		var a3: Vector3 = baked.wall_chords[i * 2]
		var b3: Vector3 = baked.wall_chords[i * 2 + 1]
		var a: Vector2 = Vector2(a3.x, a3.z)
		var b: Vector2 = Vector2(b3.x, b3.z)
		if a.distance_to(b) <= CLIP_SNAP:
			continue
		var cn: Vector2 = Vector2(a.y - b.y, b.x - a.x).normalized()
		if cn.dot(baked.wall_chord_out[i]) < 0.0:
			cn = -cn
		for u in ([0.0, 0.5] if baked.wall_chord_joint[i] == 1 else [0.5]):
			var q: Vector2 = a.lerp(b, u)
			var y: float = lerpf(a3.y, b3.y, u) + WALL_CLOSURE_LIFT
			var from: Vector2 = q - cn * WALL_CLOSURE_IN
			var to: Vector2 = q + cn * WALL_CLOSURE_OUT
			n += 1
			var got: bool = query.sweep_walls(cursor, Vector3(from.x, y, from.y), Vector3(to.x, y, to.y), WALL_CLOSURE_RADIUS, 0.0, hit)
			if got and hit.started_inside:
				front += 1
				continue
			# Measured from the safe fraction (the sphere centre just short of contact, plus the radius): the
			# reported contact point comes from a rest query at the unsafe position, up to a radius past the surface.
			var stop: Vector2 = from.lerp(to, hit.fraction)
			var past: float = (stop - q).dot(cn) + WALL_CLOSURE_RADIUS if got else INF
			if got:
				max_past = maxf(max_past, past)
			if past > WALL_CLOSURE_TOL:
				open += 1
				if listed.size() < EDGES_LISTED:
					listed.append("(%.4f, %.4f) u %.1f %s" % [q.x, q.y, u, "past %.4f" % past if got else "no hit"])
			elif past < -WALL_CLOSURE_TOL:
				front += 1
	return {"probes": n, "open": open, "in_front": front, "max_past": max_past, "listed": ", ".join(listed)}


static func _surface_id(surfaces: SurfaceSet, kind: StringName) -> int:
	var t: SurfaceType = surfaces.type_of(kind)
	return t.id if t != null else -1


static func _nearest_attr(walls: WallAttrSet, mult: float) -> WallAttr:
	var best: WallAttr = null
	for a in walls.attrs:
		if a != null and (best == null or absf(a.scrape_drag_mult - mult) < absf(best.scrape_drag_mult - mult)):
			best = a
	return best


static func _path_floor_drag(doc: Dictionary, index: int) -> float:
	for pd in doc["paths"]:
		if int(pd["index"]) == index:
			return float(pd.get("floor_drag_mult", 1.0))
	return 1.0


static func _path_of(paths: Array[BakePath], index: int) -> BakePath:
	for bp in paths:
		if bp.index == index:
			return bp
	return null


static func _v2s(flat: Array) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	@warning_ignore("integer_division")
	out.resize(flat.size() / 2)
	for i in out.size():
		out[i] = Vector2(float(flat[i * 2]), float(flat[i * 2 + 1]))
	return out


static func _f32(a: Array) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(a.size())
	for i in a.size():
		out[i] = float(a[i])
	return out


static func _path_from(pd: Dictionary) -> BakePath:
	var bp: BakePath = BakePath.new()
	bp.index = int(pd["index"])
	bp.id = str(pd["id"])
	bp.closed = bool(pd["closed"])
	bp.curb = float(pd["curb"])
	bp.length = float(pd["length"])
	bp.wall_drag_mult = float(pd.get("wall_drag_mult", 1.0))
	bp.points = _v2s(pd["points"])
	bp.y = _f32(pd["y"])
	bp.bank = _f32(pd["bank"])
	bp.half = _f32(pd["half"])
	bp.wall_pos = _f32(pd["wall_pos"])
	bp.wall_neg = _f32(pd["wall_neg"])
	bp.cumulative = _f32(pd["cumulative"])
	var op: Array = pd.get("opening", [])
	bp.opening = PackedByteArray(op.map(func(v: Variant) -> int: return int(v)))
	var n: int = bp.points.size()
	if n < 2 or bp.y.size() != n or bp.bank.size() != n or bp.half.size() != n or bp.wall_pos.size() != n \
			or bp.wall_neg.size() != n or bp.cumulative.size() != bp.seg_count() + 1 \
			or (not bp.opening.is_empty() and bp.opening.size() != n):
		return null
	var seg_n: PackedVector2Array = PackedVector2Array()
	seg_n.resize(bp.seg_count())
	var last: Vector2 = Vector2.ZERO
	for i in bp.seg_count():
		var d: Vector2 = bp.points[bp.nxt(i)] - bp.points[i]
		if d.length_squared() > 0.0:
			last = Vector2(-d.y, d.x).normalized()
		seg_n[i] = last
	bp.vtx_normal.resize(n)
	var widest: float = 0.0
	var lo: Vector2 = bp.points[0]
	var hi: Vector2 = bp.points[0]
	for i in n:
		var a: Vector2
		var b: Vector2
		if bp.closed:
			a = seg_n[(i - 1 + n) % n]
			b = seg_n[i]
		else:
			a = seg_n[maxi(i - 1, 0)]
			b = seg_n[mini(i, n - 2)]
		var m: Vector2 = a + b
		var bis: Vector2 = m.normalized() if m.length_squared() > 0.0 else b
		bp.vtx_normal[i] = bis / maxf(bis.dot(b), MIN_MITRE_COS)
		widest = maxf(widest, maxf(bp.wall_pos[i], bp.wall_neg[i]))
		lo = Vector2(minf(lo.x, bp.points[i].x), minf(lo.y, bp.points[i].y))
		hi = Vector2(maxf(hi.x, bp.points[i].x), maxf(hi.y, bp.points[i].y))
	var pad: float = widest + 1.0
	bp.bounds = Rect2(lo - Vector2(pad, pad), hi - lo + Vector2(pad, pad) * 2.0)
	for ci in range(0, bp.seg_count(), NEAREST_CHUNK):
		var r: Rect2 = Rect2(bp.points[ci], Vector2.ZERO)
		for i in range(ci, mini(ci + NEAREST_CHUNK, bp.seg_count())):
			r = r.expand(bp.points[i]).expand(bp.points[bp.nxt(i)])
		bp.chunks.append(r)
	return bp


static func _pad_region(pad: Dictionary, pad_id: int) -> Region:
	var c: Vector2 = Vector2(float(pad["center"][0]), float(pad["center"][1]))
	var t: Vector2 = Vector2(float(pad["dir"][0]), float(pad["dir"][1]))
	var h: Vector2 = Vector2(float(pad["half"][0]), float(pad["half"][1]))
	var n: Vector2 = Vector2(-t.y, t.x)
	var r: Region = Region.new()
	r.polygon = PackedVector2Array([c - t * h.x - n * h.y, c + t * h.x - n * h.y, c + t * h.x + n * h.y, c - t * h.x + n * h.y])
	r.bounds = _rect_of(r.polygon)
	r.surface_id = pad_id
	r.is_pad = true
	r.pad_height = float(pad["height"])
	return r


static func _zone_region(z: Dictionary, sid: int) -> Region:
	var r: Region = Region.new()
	r.polygon = _v2s(z["polygon"])
	r.bounds = _rect_of(r.polygon)
	r.surface_id = sid
	r.h_min = float(z["height_min"])
	r.h_max = float(z["height_max"])
	r.flat_height = float(z["height"])
	r.vertex_heights = _f32(z["vertex_heights"])
	r.triangles = PackedInt32Array((z["triangles"] as Array).map(func(v: Variant) -> int: return int(v)))
	if r.vertex_heights.size() != r.polygon.size() or r.triangles.is_empty():
		r.vertex_heights = PackedFloat32Array()
		r.triangles = Geometry2D.triangulate_polygon(r.polygon)
	return r


## Ground height of zone [param r] at [param p] (TrackModel.zone_height_at).
static func _zone_height(r: Region, p: Vector2) -> float:
	if r.vertex_heights.is_empty():
		return r.flat_height
	var poly: PackedVector2Array = r.polygon
	for k in range(0, r.triangles.size(), 3):
		var a: Vector2 = poly[r.triangles[k]]
		var b: Vector2 = poly[r.triangles[k + 1]]
		var c: Vector2 = poly[r.triangles[k + 2]]
		if not Geometry2D.point_is_inside_triangle(p, a, b, c):
			continue
		var den: float = (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
		if absf(den) < AREA_EPS * AREA_EPS:
			break
		var wa: float = ((b.y - c.y) * (p.x - c.x) + (c.x - b.x) * (p.y - c.y)) / den
		var wb: float = ((c.y - a.y) * (p.x - c.x) + (a.x - c.x) * (p.y - c.y)) / den
		return wa * r.vertex_heights[r.triangles[k]] + wb * r.vertex_heights[r.triangles[k + 1]] \
				+ (1.0 - wa - wb) * r.vertex_heights[r.triangles[k + 2]]
	var best: int = 0
	var best_d: float = INF
	for i in poly.size():
		var d: float = p.distance_squared_to(poly[i])
		if d < best_d:
			best_d = d
			best = i
	return r.vertex_heights[best]


## True when a kart at height [param h] over [param p] is on region [param r]'s level.
static func _region_level(r: Region, p: Vector2, h: float, level_tol: float, pad_tol: float) -> bool:
	if r.is_pad:
		return absf(h - r.pad_height) <= pad_tol
	if h < r.h_min - level_tol or h > r.h_max + level_tol:
		return false
	return r.vertex_heights.is_empty() or absf(h - _zone_height(r, p)) <= level_tol


static func _rect_of(poly: PackedVector2Array) -> Rect2:
	var r: Rect2 = Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	return r


## Along ranges (path index -> PackedVector2Array of (from, to)) of the drawbridge-style gate decks.
static func _gate_deck_spans(movers: Array) -> Dictionary:
	var out: Dictionary = {}
	for m in movers:
		if str(m["kind"]) != "gate" or str(m["hit_effect"]) == "stop":
			continue
		var pi: int = int(m["path"])
		var spans: PackedVector2Array = out.get(pi, PackedVector2Array())
		spans.append(Vector2(float(m["path_from"]), float(m["path_to"])))
		out[pi] = spans
	return out


## Height of a deck vertex at [param p] of a cell of segment [param seg]: the frozen formula at its
## foot on that segment (TrackModel.Path.surface_y). Both cross-sections of a segment use that
## segment, so on the inside of a turn the deck steps at the mitre line exactly as the frozen
## surface does (two feet there). Writes the distance to the foot to [param out_dist][0].
## [param f] is unused (kept for the call sites).
static func _deck_height(bp: BakePath, p: Vector2, seg: int, f: float, out_dist: PackedFloat32Array) -> float:
	var h: PackedFloat32Array = bp.project(seg, p)
	out_dist[0] = h[1]
	return bp.height(seg, h[0], h[1] * h[2])


## A deck vertex at cross-section (seg, f), lateral [param lat] (ramp wedges): XZ from the lerped
## mitre cross-section, height from the frozen formula at its own nearest centre-line point.
static func _deck_vertex(bp: BakePath, seg: int, f: float, lat: float) -> Vector3:
	var p: Vector2 = bp.center(seg, f) + bp.normal(seg, f) * lat
	var dist: PackedFloat32Array = PackedFloat32Array([0.0])
	return Vector3(p.x, _deck_height(bp, p, seg, f, dist), p.y)


## The frozen barrier on side [param side] (+1 normal side) of cross-section (seg, f): searching out
## from the centre line along the cross-section, the first point where the frozen road's own excess
## turns positive. Excess is the distance to the nearest centre-line point within the frozen query
## window minus the reach there (deck edge: on_deck) or the wall offset there ([param is_wall]: the
## lateral clamp). This is where the frozen query stops a kart, also on the inside of a turn, at a
## width taper and where the offset folds back. A walled deck edge then runs EDGE_SKIRT on under the
## wall. Falls back to the mitre point when no barrier is found in reach.
static func _barrier(bp: BakePath, seg: int, f: float, side: int, is_wall: bool) -> Vector2:
	var c: Vector2 = bp.center(seg, f)
	var dir: Vector2 = bp.normal(seg, f)
	var u: Vector2 = dir.normalized() * float(side)
	var nominal: float = bp.wall(seg, f, side) if is_wall else bp.reach(seg, f)
	var s_max: float = nominal * dir.length() + ROOT_SPAN
	var found: float = -1.0
	var prev: float = 0.0
	var s_at: float = ROOT_MARCH
	while s_at <= s_max:
		var ex: float = _excess_at(bp, c + u * s_at, seg, is_wall)
		if ex > 0.0:
			var lo: float = prev
			var hi: float = s_at
			for it in ROOT_BISECT:
				var mid: float = (lo + hi) * 0.5
				if _excess_at(bp, c + u * mid, seg, is_wall) > 0.0:
					hi = mid
				else:
					lo = mid
			found = (lo + hi) * 0.5
			break
		prev = s_at
		# Adaptive march (round 11): never more than ROOT_SAFE of the remaining (negative) excess, so a
		# crossing is not stepped over while the excess changes by at most 1 / ROOT_SAFE per metre.
		s_at += maxf(ROOT_MARCH, -ex * ROOT_SAFE)
	var p: Vector2 = c + u * found if found >= 0.0 else c + dir * (nominal * float(side))
	if not is_wall and bp.wall(seg, f, side) <= bp.reach(seg, f) + OPEN_EPS:
		p += u * EDGE_SKIRT
	return p


## Frozen excess of [param p] on road [param bp]: distance to the nearest centre-line point in the
## query window around [param seg] minus the reach (or the wall offset) there.
static func _excess_at(bp: BakePath, p: Vector2, seg: int, is_wall: bool) -> float:
	var h: PackedFloat32Array = bp.nearest(p, seg, bp.window)
	if h[0] < 0.0:
		return INF
	var target: float = bp.wall(int(h[0]), h[1], int(h[3])) if is_wall else bp.reach(int(h[0]), h[1])
	return h[2] - target


## Cross-section positions: m_lat + 1 points from the left barrier to the right barrier.
static func _row_xz(bp: BakePath, seg: int, f: float, m_lat: int) -> PackedVector2Array:
	var left: Vector2 = _barrier(bp, seg, f, -1, false)
	var right: Vector2 = _barrier(bp, seg, f, 1, false)
	var xz: PackedVector2Array = PackedVector2Array()
	xz.resize(m_lat + 1)
	for j in m_lat + 1:
		xz[j] = left if j == 0 else (right if j == m_lat else left.lerp(right, float(j) / float(m_lat)))
	return xz


## Deck vertices at [param xz], heights from segment [param seg].
static func _row_vertices(bp: BakePath, seg: int, xz: PackedVector2Array) -> PackedVector3Array:
	var row: PackedVector3Array = PackedVector3Array()
	row.resize(xz.size())
	var dist: PackedFloat32Array = PackedFloat32Array([0.0])
	for j in xz.size():
		row[j] = Vector3(xz[j].x, _deck_height(bp, xz[j], seg, 0.0, dist), xz[j].y)
	return row


## Frozen support at [param p] for a vertex of road c.bp's deck in a cell of segment [param seg]
## (centre-line height [param yc]): x = the owner (-1 = this road, else an index into c.others),
## y = the height. The frozen hint-free levelled query (TrackModel.query): the best road by
## _better over this road and every other road at the level, then the main road's keep rules
## (_frozen_prefers against main). When the winner's deck holds p (and p is not on its gate-deck
## span, a mover) it owns p; else the highest deck holding p does (TrackModel._support_off_deck
## takes the highest deck under the kart). This road's own height comes from the cell's segment
## (_deck_height), every other road's from its nearest centre-line point.
static func _sample_at(c: DeckCtx, p: Vector2, seg: int, yc: float) -> Vector2:
	var dist0: PackedFloat32Array = PackedFloat32Array([0.0])
	var own_h: float = _deck_height(c.bp, p, seg, 0.0, dist0)
	var own: PackedFloat32Array = c.bp.nearest(p, seg, NEAREST_WINDOW)
	if own[0] < 0.0:
		return Vector2(-1.0, own_h)
	# Candidates: [code, road index, dist, excess, holds, height].
	var own_c: Array = [-1, c.bp.index, own[2], own[2] - c.bp.wall(int(own[0]), own[1], int(own[3])),
			own[2] <= c.bp.reach(int(own[0]), own[1]), own_h]
	var cands: Array = [own_c]
	# The frozen query takes this road's nearest centre-line point over the whole path at the level:
	# where another leg of it is nearer than the own leg, that leg is this road's hit (OTHER_LEG).
	var far: PackedFloat32Array = c.bp.nearest(p, -1, -1, yc - c.sep, yc + c.sep, seg, own[2])
	var far_used: bool = far[0] >= 0.0 and far[2] < own[2]
	if far_used:
		cands[0] = [OTHER_LEG, c.bp.index, far[2], far[2] - c.bp.wall(int(far[0]), far[1], int(far[3])),
				far[2] <= c.bp.reach(int(far[0]), far[1]), c.bp.height(int(far[0]), far[1], far[2] * far[3])]
	elif c.others.is_empty():
		return Vector2(-1.0, own_h)
	for oi in c.others.size():
		var o: BakePath = c.others[oi]
		if not o.bounds.has_point(p):
			continue
		var h: PackedFloat32Array = o.nearest(p, -1, -1, yc - c.sep, yc + c.sep)
		if h[0] < 0.0:
			continue
		var holds: bool = h[2] <= o.reach(int(h[0]), h[1]) and not _in_spans(o.along_of(int(h[0]), h[1]), c.other_skip[oi])
		cands.append([oi, o.index, h[2], h[2] - o.wall(int(h[0]), h[1], int(h[3])), holds, o.height(int(h[0]), h[1], h[2] * h[3])])
	var best: Array = cands[0]
	var main_c: Array = []
	for cd in cands:
		if int(cd[1]) == -1:
			main_c = cd
		if cd != best and _better(float(cd[2]), float(cd[3]), float(best[2]), float(best[3])):
			best = cd
	if not main_c.is_empty() and best != main_c and not _frozen_prefers(int(best[1]), float(best[2]), float(best[3]),
			-1, float(main_c[2]), float(main_c[3]), c.keep_band, c.switch_margin):
		best = main_c
	if not bool(best[4]):
		# Off the winner's deck: the highest deck holding p (this road first on a tie).
		# (The own leg's deck is there in the mesh, so it counts as a holder too.)
		var top: Array = []
		var holders: Array = cands.duplicate()
		if far_used:
			holders.append(own_c)
		for cd in holders:
			if bool(cd[4]) and (top.is_empty() or float(cd[5]) > float(top[5])):
				top = cd
		if top.is_empty():
			return Vector2(-1.0, own_h)
		best = top
	if int(best[0]) != -1:
		c.acc.owner_samples += 1
	return Vector2(float(best[0]), float(best[5]))


## TrackModel._better: inside beats outside; among inside roads the nearer centre line wins; among
## outside roads the smaller excess.
static func _better(a_dist: float, a_ex: float, b_dist: float, b_ex: float) -> bool:
	var a_in: bool = a_ex <= 0.0
	var b_in: bool = b_ex <= 0.0
	if a_in != b_in:
		return a_in
	if a_in:
		return a_dist < b_dist
	return a_ex < b_ex


## Height at [param p] of owner [param owner] (-1 = c.bp from segment [param seg], OTHER_LEG = c.bp's
## other leg there, else c.others[owner]).
static func _owner_height(c: DeckCtx, owner: int, p: Vector2, seg: int, yc: float) -> float:
	var dist: PackedFloat32Array = PackedFloat32Array([0.0])
	if owner == -1:
		return _deck_height(c.bp, p, seg, 0.0, dist)
	if owner == OTHER_LEG:
		var far: PackedFloat32Array = c.bp.nearest(p, -1, -1, yc - c.sep, yc + c.sep, seg)
		if far[0] < 0.0:
			return _deck_height(c.bp, p, seg, 0.0, dist)
		return c.bp.height(int(far[0]), far[1], far[2] * far[3])
	var o: BakePath = c.others[owner]
	var h: PackedFloat32Array = o.nearest(p, -1, -1, yc - c.sep, yc + c.sep)
	if h[0] < 0.0:
		return _deck_height(c.bp, p, seg, 0.0, dist)
	return o.height(int(h[0]), h[1], h[2] * h[3])


static func _in_spans(along: float, spans: PackedVector2Array) -> bool:
	for s in spans:
		if along >= s.x and along <= s.y:
			return true
	return false


## Deck vertices and owners at [param xz] (cells of segment [param seg], centre height [param yc]).
## Returns [PackedVector3Array, PackedInt32Array].
static func _row_samples(c: DeckCtx, seg: int, yc: float, xz: PackedVector2Array) -> Array:
	var row: PackedVector3Array = PackedVector3Array()
	var own: PackedInt32Array = PackedInt32Array()
	row.resize(xz.size())
	own.resize(xz.size())
	for j in xz.size():
		var s: Vector2 = _sample_at(c, xz[j], seg, yc)
		row[j] = Vector3(xz[j].x, s.y, xz[j].y)
		own[j] = int(s.x)
		if own[j] != -1:
			c.acc.owner_vertices += 1
	return [row, own]


## Bakes road [param bp]'s deck: base cells of the frozen cross-sections over its whole footprint
## (no cell is ever dropped, so the decks together cover every point any of them covers), each
## vertex at the frozen support height (_sample_at), refined and cut conformingly (_deck_tri).
## Where decks overlap they describe the same frozen surface, and a ray hits it on either.
static func _bake_deck(bp: BakePath, skip: PackedVector2Array, regions: Array[Region], paths: Array[BakePath],
		sep: float, keep_band: float, switch_margin: float, level_tol: float, pad_tol: float, road_id: int, acc: Acc,
		spans: Dictionary) -> void:
	var c: DeckCtx = DeckCtx.new()
	c.bp = bp
	c.sep = sep
	c.keep_band = keep_band
	c.switch_margin = switch_margin
	c.level_tol = level_tol
	c.pad_tol = pad_tol
	c.road_id = road_id
	c.acc = acc
	var max_reach: float = 0.0
	for i in bp.points.size():
		max_reach = maxf(max_reach, bp.half[i] + bp.curb)
	var m_lat: int = maxi(1, ceili(2.0 * max_reach / LAT_STEP))
	for r in regions:
		if r.bounds.intersects(bp.bounds):
			c.local.append(r)
	for other in paths:
		if other != bp and other.bounds.intersects(bp.bounds):
			c.others.append(other)
			c.other_skip.append(spans.get(other.index, PackedVector2Array()))
	# Boundary rows, shared by the two segments either side of a sample: vertex index ->
	# [xz, vertices, owners, uses]. Steps: "vi:j" for a boundary vertex where the frozen surface steps.
	var boundary: Dictionary = {}
	var steps: Dictionary = {}
	# Watertightness bookkeeping over the base cell grid (every cell, before refinement and clipping).
	var edge_count: Dictionary = {}
	var edge_meta: Dictionary = {}  # edge key -> Vector3i(code, vi, j): code 0 interior, 1 outer, 2 boundary row
	for seg in bp.seg_count():
		var mid_along: float = (bp.cumulative[seg] + bp.cumulative[seg + 1]) * 0.5
		if _in_spans(mid_along, skip):
			continue
		var k_n: int = maxi(1, ceili((bp.cumulative[seg + 1] - bp.cumulative[seg]) / ALONG_STEP))
		var fs: PackedFloat32Array = PackedFloat32Array()
		for a in k_n + 1:
			fs.append(1.0 if a == k_n else float(a) / float(k_n))
		var edge_cache: Dictionary = {}
		var b0: Array = _boundary_row(c, seg, 0.0, seg, m_lat, boundary, steps)
		var prev: PackedVector3Array = b0[0]
		var prev_o: PackedInt32Array = b0[1]
		var prev_vi: int = seg
		for a in fs.size() - 1:
			var f1: float = fs[a + 1]
			var row: PackedVector3Array
			var row_o: PackedInt32Array
			var row_vi: int = -1
			if a + 2 == fs.size():
				var b1: Array = _boundary_row(c, seg, 1.0, bp.nxt(seg), m_lat, boundary, steps)
				row = b1[0]
				row_o = b1[1]
				row_vi = bp.nxt(seg)
			else:
				var rs: Array = _row_samples(c, seg, bp.centre_height(seg, f1), _row_xz(bp, seg, f1, m_lat))
				row = rs[0]
				row_o = rs[1]
			var yc: float = bp.centre_height(seg, (fs[a] + f1) * 0.5)
			for j in m_lat:
				var k1: int = _count_edge(c, edge_count, edge_meta, prev[j], row[j], Vector3i(1 if j == 0 else 0, -1, -1))
				var k2: int = _count_edge(c, edge_count, edge_meta, row[j], prev[j + 1], Vector3i(0, -1, -1))
				var k3: int = _count_edge(c, edge_count, edge_meta, prev[j + 1], prev[j], Vector3i(2 if prev_vi >= 0 else 0, prev_vi, j))
				var k4: int = _count_edge(c, edge_count, edge_meta, prev[j + 1], row[j], Vector3i(0, -1, -1))
				var k5: int = _count_edge(c, edge_count, edge_meta, row[j], row[j + 1], Vector3i(2 if row_vi >= 0 else 0, row_vi, j))
				var k6: int = _count_edge(c, edge_count, edge_meta, row[j + 1], prev[j + 1], Vector3i(1 if j + 1 == m_lat else 0, -1, -1))
				var t1: Array[Vector3] = [prev[j], row[j], prev[j + 1]]
				_deck_tri(c, seg, yc, t1, PackedInt32Array([prev_o[j], row_o[j], prev_o[j + 1]]), PackedInt64Array([k1, k2, k3]), 0)
				var t2: Array[Vector3] = [prev[j + 1], row[j], row[j + 1]]
				_deck_tri(c, seg, yc, t2, PackedInt32Array([prev_o[j + 1], row_o[j], row_o[j + 1]]), PackedInt64Array([k4, k5, k6]), 0)
			var fan_l: PackedVector2Array = PackedVector2Array()
			var fan_lf: PackedFloat32Array = PackedFloat32Array()
			var fan_r: PackedVector2Array = PackedVector2Array()
			var fan_rf: PackedFloat32Array = PackedFloat32Array()
			_edge_fan(c, seg, yc, fs[a], f1, prev[0], row[0], -1, edge_cache, fan_l, fan_lf)
			_edge_fan(c, seg, yc, fs[a], f1, prev[m_lat], row[m_lat], 1, edge_cache, fan_r, fan_rf)
			_record_cell(bp, seg, fs[a], f1, yc, prev, row, fan_l, fan_lf, fan_r, fan_rf, acc)
			prev = row
			prev_o = row_o
			prev_vi = row_vi
	_check_edges(bp, edge_count, edge_meta, c.vpos, boundary, steps, acc)
	_check_final(c, edge_count)


## Fills the bulge between the outer deck chord [param a3] - [param b3] (rows at fa, fb of segment
## [param seg], side [param side]) and the frozen deck edge (_barrier) with a fan polygon: the chord's ends
## moved STEP_OVERLAP into the cell, then the frozen edge points where _edge_fan_fs split the chord (each at
## its frozen support height, _sample_at; a point inside the chord is put on the chord). Nothing when the
## frozen edge stays within DECK_EDGE_TOL of the chord or never leaves it. Not part of the watertight
## edge count: an overlapping skirt, like the step slivers. When a fan is made, its edge points and their
## fractions are appended to [param out_pts] / [param out_fs] (the cell outline, _record_cell).
static func _edge_fan(c: DeckCtx, seg: int, yc: float, fa: float, fb: float, a3: Vector3, b3: Vector3, side: int,
		cache: Dictionary, out_pts: PackedVector2Array, out_fs: PackedFloat32Array) -> void:
	var bp: BakePath = c.bp
	var fs: PackedFloat32Array = PackedFloat32Array()
	_edge_fan_fs(bp, seg, fa, fb, side, 0, fs, cache)
	if fs.is_empty():
		return
	var a2: Vector2 = Vector2(a3.x, a3.z)
	var b2: Vector2 = Vector2(b3.x, b3.z)
	var u: Vector2 = bp.normal(seg, (fa + fb) * 0.5).normalized() * float(side)
	var shift: Vector2 = -u * STEP_OVERLAP
	var poly: PackedVector2Array = PackedVector2Array([a2 + shift])
	var verts: Array[Vector3] = [Vector3(a3.x + shift.x, a3.y, a3.z + shift.y)]
	var outside: bool = false
	for f in fs:
		var p: Vector2 = _cached_edge(bp, seg, f, side, cache)
		var on_chord: Vector2 = a2.lerp(b2, (f - fa) / (fb - fa))
		if (p - on_chord).dot(u) > DECK_EDGE_TOL:
			outside = true
		else:
			p = on_chord
		poly.append(p)
		verts.append(Vector3(p.x, _sample_at(c, p, seg, yc).y, p.y))
	if not outside:
		return
	for i in fs.size():
		out_pts.append(poly[i + 1])
		out_fs.append(fs[i])
	poly.append(b2 + shift)
	verts.append(Vector3(b3.x + shift.x, b3.y, b3.z + shift.y))
	var idx: PackedInt32Array = Geometry2D.triangulate_polygon(poly)
	if idx.is_empty():
		c.acc.edge_fans_failed += 1
		return
	c.acc.edge_fans += 1
	for k in range(0, idx.size(), 3):
		c.acc.edge_fan_triangles += 1
		_ground_tri(verts[idx[k]], verts[idx[k + 1]], verts[idx[k + 2]], c.local, c.level_tol, c.pad_tol, c.road_id, c.acc)


## Appends, in order, the split fractions of chord interval [fa, fb] on [param side] to [param out]: the
## interval is halved while the frozen deck edge at its 1/4, 1/2 or 3/4 cross-section is more than
## DECK_EDGE_TOL off the chord between its ends (DECK_EDGE_DEPTH levels). [param cache]: Vector2(f, side)
## -> barrier point.
static func _edge_fan_fs(bp: BakePath, seg: int, fa: float, fb: float, side: int, depth: int, out: PackedFloat32Array,
		cache: Dictionary) -> void:
	if depth >= DECK_EDGE_DEPTH:
		return
	var pa: Vector2 = _cached_edge(bp, seg, fa, side, cache)
	var pb: Vector2 = _cached_edge(bp, seg, fb, side, cache)
	var off: float = 0.0
	for t in [0.25, 0.5, 0.75]:
		off = maxf(off, _cached_edge(bp, seg, lerpf(fa, fb, t), side, cache).distance_to(pa.lerp(pb, t)))
	if off <= DECK_EDGE_TOL:
		return
	var fm: float = (fa + fb) * 0.5
	_edge_fan_fs(bp, seg, fa, fm, side, depth + 1, out, cache)
	out.append(fm)
	_edge_fan_fs(bp, seg, fm, fb, side, depth + 1, out, cache)


## Records the XZ outline of the base cell between rows [param prev] (at fa) and [param row] (at fb) of
## segment [param seg] in acc.deck_cells (round 18, B2): the left row end, the left fan's edge points, the
## left and right ends of [param row], the right fan's points back, the right end of [param prev]. Every
## outer point is moved inward by _cell_inset. Neighbouring cells share their row ends, so the cells of a
## deck tile it without gaps.
static func _record_cell(bp: BakePath, seg: int, fa: float, fb: float, yc: float, prev: PackedVector3Array,
		row: PackedVector3Array, fan_l: PackedVector2Array, fan_lf: PackedFloat32Array, fan_r: PackedVector2Array,
		fan_rf: PackedFloat32Array, acc: Acc) -> void:
	var m: int = prev.size() - 1
	var poly: PackedVector2Array = PackedVector2Array()
	poly.append(_cell_inset(bp, seg, fa, -1, Vector2(prev[0].x, prev[0].z)))
	for i in fan_l.size():
		poly.append(_cell_inset(bp, seg, fan_lf[i], -1, fan_l[i]))
	poly.append(_cell_inset(bp, seg, fb, -1, Vector2(row[0].x, row[0].z)))
	poly.append(_cell_inset(bp, seg, fb, 1, Vector2(row[m].x, row[m].z)))
	for i in range(fan_r.size() - 1, -1, -1):
		poly.append(_cell_inset(bp, seg, fan_rf[i], 1, fan_r[i]))
	poly.append(_cell_inset(bp, seg, fa, 1, Vector2(prev[m].x, prev[m].z)))
	acc.deck_cells.append(poly)
	acc.deck_cell_y.append(yc)
	acc.deck_cell_rect.append(_rect_of(poly))


## Outer deck point [param p] at cross-section (seg, f), side [param side], moved inward by STEP_OVERLAP,
## plus EDGE_SKIRT on a walled edge (where _barrier ran the deck on under the wall).
static func _cell_inset(bp: BakePath, seg: int, f: float, side: int, p: Vector2) -> Vector2:
	var inset: float = STEP_OVERLAP
	if bp.wall(seg, f, side) <= bp.reach(seg, f) + OPEN_EPS:
		inset += EDGE_SKIRT
	return p - bp.normal(seg, f).normalized() * (float(side) * inset)


static func _cached_edge(bp: BakePath, seg: int, f: float, side: int, cache: Dictionary) -> Vector2:
	var key: Vector2 = Vector2(f, side)
	if not cache.has(key):
		cache[key] = _barrier(bp, seg, f, side, false)
	return cache[key]


## The boundary row at sample [param vi] seen from segment [param seg] (f = 0 or 1): positions,
## owners and the vertices are computed once and shared; a vertex this road keeps whose height from
## this segment differs from the stored one by more than STEP_EPS is a frozen step and keeps this
## segment's height. Returns [vertices, owners].
static func _boundary_row(c: DeckCtx, seg: int, f: float, vi: int, m_lat: int, boundary: Dictionary,
		steps: Dictionary) -> Array:
	var bp: BakePath = c.bp
	if not boundary.has(vi):
		var xz: PackedVector2Array = _row_xz(bp, seg, f, m_lat)
		var rs: Array = _row_samples(c, seg, bp.centre_height(seg, f), xz)
		boundary[vi] = [xz, rs[0], rs[1], 1]
		return [rs[0], rs[1]]
	var e: Array = boundary[vi]
	e[3] = int(e[3]) + 1
	var stored: PackedVector3Array = e[1]
	var owners: PackedInt32Array = e[2]
	var own: PackedVector3Array = _row_vertices(bp, seg, e[0])
	var merged: PackedVector3Array = PackedVector3Array()
	merged.resize(own.size())
	# A step vertex moves STEP_OVERLAP into the other segment's cells, so this segment's cell overlaps
	# the other's by that sliver instead of meeting it on a zero-width line a ray can slip through.
	var t2: Vector2 = (bp.points[bp.nxt(seg)] - bp.points[seg]).normalized()
	var into: Vector2 = -t2 if f <= 0.0 else t2
	for j in own.size():
		if owners[j] != -1 or absf(own[j].y - stored[j].y) <= STEP_EPS:
			# Another road's height does not depend on this road's segment: shared.
			merged[j] = stored[j]
		else:
			merged[j] = Vector3(own[j].x + into.x * STEP_OVERLAP, own[j].y, own[j].z + into.y * STEP_OVERLAP)
			steps["%d:%d" % [vi, j]] = true
			if j > 0 and j < own.size() - 1:
				# Interior step vertices (an edge vertex sits on the deck's outer boundary).
				c.acc.step_points.append(Vector3(stored[j].x, minf(own[j].y, stored[j].y), stored[j].z))
				c.acc.step_points.append(Vector3(stored[j].x, maxf(own[j].y, stored[j].y), stored[j].z))
	return [merged, owners]


## Counts base edge (a, b) and returns its key (vertex ids in c.vid).
static func _count_edge(c: DeckCtx, edge_count: Dictionary, edge_meta: Dictionary, a: Vector3, b: Vector3,
		meta: Vector3i) -> int:
	var key: int = _edge_key(c, a, b)
	edge_count[key] = int(edge_count.get(key, 0)) + 1
	if not edge_meta.has(key) or meta.x != 0:
		edge_meta[key] = meta
	return key


static func _edge_key(c: DeckCtx, a: Vector3, b: Vector3) -> int:
	var ia: int = _vertex_id(c.vid, c.vpos, a)
	var ib: int = _vertex_id(c.vid, c.vpos, b)
	return mini(ia, ib) * EDGE_KEY_STRIDE + maxi(ia, ib)


static func _vertex_id(vid: Dictionary, vpos: PackedVector3Array, v: Vector3) -> int:
	if vid.has(v):
		return vid[v]
	var id: int = vpos.size()
	vid[v] = id
	vpos.append(v)
	return id


## Watertightness of one deck's base cell grid: every edge must be shared by exactly two cells,
## except the outer edges, the rows at a path end or a gate deck, and frozen steps. Anything else
## (a crack between rows, an overlap) is counted and listed.
static func _check_edges(bp: BakePath, edge_count: Dictionary, edge_meta: Dictionary, vpos: PackedVector3Array,
		boundary: Dictionary, steps: Dictionary, acc: Acc) -> void:
	for key in edge_count:
		var n: int = edge_count[key]
		if n == 2:
			continue
		var meta: Vector3i = edge_meta[key]
		var why: String = ""
		if n > 2:
			why = "shared by %d cells" % n
		elif meta.x == 1:
			acc.edges_outer += 1
			continue
		elif meta.x == 2 and boundary.has(meta.y) and int(boundary[meta.y][3]) == 1:
			acc.edges_end += 1
			continue
		elif meta.x == 2 and (steps.has("%d:%d" % [meta.y, meta.z]) or steps.has("%d:%d" % [meta.y, meta.z + 1])):
			acc.edges_step += 1
			continue
		else:
			why = "open (crack)"
		acc.edges_bad_count += 1
		if acc.edges_bad.size() < EDGES_LISTED:
			@warning_ignore("integer_division")
			var ia: int = int(key) / EDGE_KEY_STRIDE
			var ib: int = int(key) % EDGE_KEY_STRIDE
			acc.edges_bad.append("path %s edge %s - %s %s" % [bp.id, vpos[ia], vpos[ib], why])


## Watertightness of the emitted deck (after refinement and ownership cuts, before the surface
## clip): in XZ, an edge inside a base cell must occur exactly twice, and an edge on a base edge as
## often as that base edge does (2 inside the grid, 1 on an outer, end or step edge). A T-junction
## or a cut that does not match across an edge breaks the count.
static func _check_final(c: DeckCtx, edge_count: Dictionary) -> void:
	for key in c.fin_count:
		c.acc.final_edges += 1
		var tag: int = c.fin_tag[key]
		var want: int = 1 if tag == FOLD_TAG else (2 if tag < 0 else int(edge_count.get(tag, 2)))
		var n: int = c.fin_count[key]
		if n == want:
			continue
		var k4d: Vector4 = key
		if Vector2(k4d.x, k4d.y).distance_to(Vector2(k4d.z, k4d.w)) < CLIP_SNAP:
			# Shorter than the clip snap: two cut points next to one leaf corner (reported, not a gap
			# a ray can find).
			c.acc.final_degenerate += 1
			if c.acc.final_bad.size() < EDGES_LISTED:
				c.acc.final_bad.append("path %s DEGENERATE edge (%.6f, %.6f) - (%.6f, %.6f) seen %d, want %d" % [c.bp.id, k4d.x, k4d.y, k4d.z, k4d.w, n, want])
			continue
		c.acc.final_bad_count += 1
		if c.acc.final_bad.size() < EDGES_LISTED:
			var k4: Vector4 = key
			c.acc.final_bad.append("path %s edge (%.4f, %.4f) - (%.4f, %.4f) seen %d, want %d" % [c.bp.id, k4.x, k4.y, k4.z, k4.w, n, want])


## Deck triangle [param v] of segment [param seg] with vertex owners [param o] and, per edge
## (v0v1, v1v2, v2v0), the base edge it lies on ([param tags], -1 inside a base cell). Conforming
## refinement: each edge's split decision and midpoint come from c.split (decided once, by whichever
## cell meets the edge first), so neighbours always share their edge vertices. With no edge split,
## a centroid vertex is added while the centroid is off the plane; a leaf goes to _deck_leaf.
static func _deck_tri(c: DeckCtx, seg: int, yc: float, v: Array[Vector3], o: PackedInt32Array, tags: PackedInt64Array,
		depth: int) -> void:
	var mids: Array = [null, null, null]
	var n_split: int = 0
	for i in 3:
		var a: Vector3 = v[i]
		var b: Vector3 = v[(i + 1) % 3]
		var key: int = _edge_key(c, a, b)
		var rec: Variant = null
		if c.split.has(key):
			rec = c.split[key]
		else:
			if depth < REFINE_DEPTH_SMOOTH:
				var m2: Vector2 = Vector2((a.x + b.x) * 0.5, (a.z + b.z) * 0.5)
				var s: Vector2 = _sample_at(c, m2, seg, yc)
				var om: int = int(s.x)
				var bend: bool = absf(s.y - (a.y + b.y) * 0.5) > REFINE_TOL
				var one_owner: bool = om == o[i] and om == o[(i + 1) % 3]
				# The quarter points too: the frozen height can bend near one end of a long edge (the
				# segment projection clamps at t = 0 / 1 on the inside of a tight turn).
				# Round 18: an edge whose middle belongs to a third road (both ends to others) is split down to
				# REFINE_DEPTH_SMOOTH: a straight ownership chord cannot cross another owner's region.
				var owner_mid: bool = om != o[i] and om != o[(i + 1) % 3] and (depth < REFINE_DEPTH
						or (Vector2(a.x - b.x, a.z - b.z).length() >= OWNER_SPLIT_MIN
						and absf(s.y - (a.y + b.y) * 0.5) > OWNER_SPLIT_STEP))
				var decided: bool = (depth < REFINE_DEPTH and bend) or owner_mid
				for u in ([] if decided else [0.25, 0.75]):
					var mq: Vector2 = Vector2(lerpf(a.x, b.x, u), lerpf(a.z, b.z, u))
					var sq: Vector2 = _sample_at(c, mq, seg, yc)
					bend = bend or absf(sq.y - lerpf(a.y, b.y, u)) > REFINE_TOL
					one_owner = one_owner and int(sq.x) == om
				if (depth < REFINE_DEPTH and bend) or owner_mid or (one_owner and bend):
					rec = Vector4(m2.x, s.y, m2.y, s.x)
					c.acc.edge_splits += 1
					if depth >= REFINE_DEPTH:
						if owner_mid:
							c.acc.owner_splits_deep += 1
						else:
							c.acc.smooth_splits += 1
			c.split[key] = rec
		if rec != null:
			mids[i] = rec
			n_split += 1
	if n_split == 0:
		if depth < REFINE_DEPTH_SMOOTH:
			var c2: Vector2 = Vector2((v[0].x + v[1].x + v[2].x) / 3.0, (v[0].z + v[1].z + v[2].z) / 3.0)
			var s2: Vector2 = _sample_at(c, c2, seg, yc)
			var oc: int = int(s2.x)
			var cbend: bool = absf(s2.y - (v[0].y + v[1].y + v[2].y) / 3.0) > REFINE_TOL
			var c_one: bool = oc == o[0] and oc == o[1] and oc == o[2]
			var c_other: bool = oc != o[0] and oc != o[1] and oc != o[2] and depth < REFINE_DEPTH
			if (depth < REFINE_DEPTH and cbend) or c_other or (c_one and cbend):
				c.acc.centroid_splits += 1
				var cv: Vector3 = Vector3(c2.x, s2.y, c2.y)
				for i in 3:
					var fv: Array[Vector3] = [v[i], v[(i + 1) % 3], cv]
					_deck_tri(c, seg, yc, fv, PackedInt32Array([o[i], o[(i + 1) % 3], int(s2.x)]), PackedInt64Array([tags[i], -1, -1]), depth + 1)
				return
		_deck_leaf(c, seg, yc, v, o, tags)
		return
	var mv: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	var mo: PackedInt32Array = PackedInt32Array([0, 0, 0])
	for i in 3:
		if mids[i] != null:
			var r: Vector4 = mids[i]
			mv[i] = Vector3(r.x, r.y, r.z)
			mo[i] = int(r.w)
	var kids: Array = []  # [[3 vertices], [3 owners], [3 tags]]
	if n_split == 3:
		kids.append([[v[0], mv[0], mv[2]], [o[0], mo[0], mo[2]], [tags[0], -1, tags[2]]])
		kids.append([[mv[0], v[1], mv[1]], [mo[0], o[1], mo[1]], [tags[0], tags[1], -1]])
		kids.append([[mv[2], mv[1], v[2]], [mo[2], mo[1], o[2]], [-1, tags[1], tags[2]]])
		kids.append([[mv[0], mv[1], mv[2]], [mo[0], mo[1], mo[2]], [-1, -1, -1]])
	elif n_split == 1:
		var i1: int = 0 if mids[0] != null else (1 if mids[1] != null else 2)
		var ib: int = (i1 + 1) % 3
		var ic: int = (i1 + 2) % 3
		kids.append([[v[i1], mv[i1], v[ic]], [o[i1], mo[i1], o[ic]], [tags[i1], -1, tags[ic]]])
		kids.append([[mv[i1], v[ib], v[ic]], [mo[i1], o[ib], o[ic]], [tags[i1], tags[ib], -1]])
	else:
		# Two split edges: the unsplit one is edge u = (v[u] -> v[u + 1]); name the corners so that
		# edge ab (= edge ia) and edge bc (= edge ib) are split and edge ca (= edge u) is not.
		var u: int = 0 if mids[0] == null else (1 if mids[1] == null else 2)
		var ia: int = (u + 1) % 3
		var ib2: int = (u + 2) % 3
		kids.append([[mv[ia], v[ib2], mv[ib2]], [mo[ia], o[ib2], mo[ib2]], [tags[ia], tags[ib2], -1]])
		kids.append([[v[ia], mv[ia], mv[ib2]], [o[ia], mo[ia], mo[ib2]], [tags[ia], -1, -1]])
		kids.append([[v[ia], mv[ib2], v[u]], [o[ia], mo[ib2], o[u]], [-1, tags[ib2], tags[u]]])
	for k in kids:
		var kv: Array[Vector3] = [k[0][0], k[0][1], k[0][2]]
		_deck_tri(c, seg, yc, kv, PackedInt32Array(k[1]), PackedInt64Array(k[2]), depth + 1)


## A leaf deck triangle. One owner: emitted as it is. Two owners: split on the ownership chord into
## the two owners' polygons (each at its own owner's height). Where the heights agree at a cut point
## the two polygons share it; where they differ (a frozen step, a fold) one side's cut point reaches
## STEP_OVERLAP into the other side (_cut_point), so the polygons overlap by that sliver
## instead of meeting at two vertices of one XZ, which a ray exactly there could slip between. The
## triangle stays covered in XZ either way. Three owners (three roads in one leaf): emitted uncut
## and counted. Records the leaf's seam probes (inside the leaf, so never on a deck's outer edge).
static func _deck_leaf(c: DeckCtx, seg: int, yc: float, v: Array[Vector3], o: PackedInt32Array, tags: PackedInt64Array) -> void:
	if o[0] == o[1] and o[1] == o[2]:
		_deck_poly(c, v, tags)
		return
	if o[0] != o[1] and o[1] != o[2] and o[0] != o[2]:
		c.acc.three_owner_cells += 1
		_deck_poly(c, v, tags)
		return
	c.acc.cut_cells += 1
	var cuts: Dictionary = {}  # edge index -> [point at o[i]'s height, point at o[k]'s height, fold]
	var fold: bool = false
	for i in 3:
		var k: int = (i + 1) % 3
		if o[i] != o[k]:
			cuts[i] = _cut_point(c, seg, yc, v[i], v[k], o[i], o[k])
			fold = fold or bool(cuts[i][2])
	# A chord between two shared cut points is shared by both polygons (tag -1, seen twice in XZ); a
	# chord next to a fold is each polygon's own (FOLD_TAG, seen once).
	var chord: int = FOLD_TAG if fold else -1
	var pv: Dictionary = {}  # owner -> Array of Vector3
	var pt: Dictionary = {}  # owner -> PackedInt64Array (tag of the edge leaving each vertex)
	for i in 3:
		if not pv.has(o[i]):
			pv[o[i]] = []
			pt[o[i]] = PackedInt64Array()
	for i in 3:
		var k: int = (i + 1) % 3
		(pv[o[i]] as Array).append(v[i])
		var ti: PackedInt64Array = pt[o[i]]
		ti.append(tags[i])
		if cuts.has(i):
			# Leaving side o[i]: the chord follows the cut point. Entering side o[k]: edge i follows.
			(pv[o[i]] as Array).append(cuts[i][0])
			ti.append(chord)
			(pv[o[k]] as Array).append(cuts[i][1])
			var tk: PackedInt64Array = pt[o[k]]
			tk.append(tags[i])
			pt[o[k]] = tk
		pt[o[i]] = ti
	for key in pv:
		var poly: Array[Vector3] = []
		for q in pv[key]:
			poly.append(q)
		_deck_poly(c, poly, pt[key])
	# Seam probes: the middle of side o[0]'s chord, and side o[0]'s cut points SEAM_CHECK_OFF in toward
	# the leaf's centroid, each with both owners' frozen heights at the probe itself (seam_cast_report).
	var ox: int = o[0]
	var oy: int = o[1] if o[1] != ox else o[2]
	var cen: Vector2 = Vector2((v[0].x + v[1].x + v[2].x) / 3.0, (v[0].z + v[1].z + v[2].z) / 3.0)
	var xs: Array[Vector2] = []
	for i in cuts:
		var xp: Vector3 = cuts[i][0] if o[i] == ox else cuts[i][1]
		xs.append(Vector2(xp.x, xp.z))
	var probes: Array[Vector2] = []
	if xs.size() == 2:
		probes.append((xs[0] + xs[1]) * 0.5)
	for x2 in xs:
		probes.append(x2.move_toward(cen, SEAM_CHECK_OFF))
	for sp in probes:
		c.acc.seam_points.append(Vector3(sp.x, _owner_height(c, ox, sp, seg, yc), sp.y))
		c.acc.seam_alt.append(_owner_height(c, oy, sp, seg, yc))


## Cut point of edge (a, b) whose ends have owners [param oa] and [param ob]: bisection on the frozen
## ownership, from the lower-id end, cached per edge (both cells of the edge get the same points).
## Returns [the point on oa's side, the point on ob's side, fold]. Where the two owners' heights agree
## within STEP_EPS both are one vertex; else (fold) the point of the side with the higher owner code
## sits STEP_OVERLAP (at most half the way) into the other side, so that side overlaps the other.
static func _cut_point(c: DeckCtx, seg: int, yc: float, a: Vector3, b: Vector3, oa: int, ob: int) -> Array:
	var ia: int = _vertex_id(c.vid, c.vpos, a)
	var ib: int = _vertex_id(c.vid, c.vpos, b)
	var key: int = mini(ia, ib) * EDGE_KEY_STRIDE + maxi(ia, ib)
	var lo_first: bool = ia < ib
	if not c.cuts.has(key):
		var p: Vector2 = Vector2(a.x, a.z) if lo_first else Vector2(b.x, b.z)
		var q: Vector2 = Vector2(b.x, b.z) if lo_first else Vector2(a.x, a.z)
		var op: int = oa if lo_first else ob
		var oq: int = ob if lo_first else oa
		var keep: Vector2 = p
		var drop: Vector2 = q
		for it in CUT_ITERATIONS:
			var mid: Vector2 = (keep + drop) * 0.5
			if int(_sample_at(c, mid, seg, yc).x) == op:
				keep = mid
			else:
				drop = mid
		var cp: Vector2 = (keep + drop) * 0.5
		var edge_len: float = p.distance_to(q)
		var gap: float = minf(CUT_END_GAP, edge_len * 0.25)
		cp = p.move_toward(q, clampf(p.distance_to(cp), gap, edge_len - gap))
		var hp: float = _owner_height(c, op, cp, seg, yc)
		var hq: float = _owner_height(c, oq, cp, seg, yc)
		var at_p: Vector3 = Vector3(cp.x, hp, cp.y)
		var is_fold: bool = absf(hp - hq) > STEP_EPS
		# One vertex when the heights agree; else each side at its own owner's height.
		var at_q: Vector3 = Vector3(cp.x, hq, cp.y) if is_fold else at_p
		if is_fold:
			# The side of the higher owner code reaches over: the same side at both cuts of a leaf and
			# in both cells of an edge, so the two chords never cross.
			if oq > op:
				var cq: Vector2 = cp.move_toward(p, minf(STEP_OVERLAP, cp.distance_to(p) * 0.5))
				at_q = Vector3(cq.x, _owner_height(c, oq, cq, seg, yc), cq.y)
			else:
				var cpp: Vector2 = cp.move_toward(q, minf(STEP_OVERLAP, cp.distance_to(q) * 0.5))
				at_p = Vector3(cpp.x, _owner_height(c, op, cpp, seg, yc), cpp.y)
			c.acc.fold_points += 1
		c.cuts[key] = [at_p, at_q, is_fold]
		c.acc.cut_points += 1
	var r: Array = c.cuts[key]
	return [r[0], r[1], r[2]] if lo_first else [r[1], r[0], r[2]]


## Emits deck polygon [param pv] (convex, 3 or 4 vertices; [param pt][k] = the tag of edge k ->
## k + 1) as a fan: records every edge for _check_final, then clips each triangle into its regions.
static func _deck_poly(c: DeckCtx, pv: Array[Vector3], pt: PackedInt64Array) -> void:
	var n: int = pv.size()
	for k in range(1, n - 1):
		var a: Vector3 = pv[0]
		var b: Vector3 = pv[k]
		var d: Vector3 = pv[k + 1]
		_fin_edge(c, a, b, pt[0] if k == 1 else -1)
		_fin_edge(c, b, d, pt[k])
		_fin_edge(c, d, a, pt[n - 1] if k + 1 == n - 1 else -1)
		c.acc.deck_triangles += 1
		_ground_tri(a, b, d, c.local, c.level_tol, c.pad_tol, c.road_id, c.acc)


static func _fin_edge(c: DeckCtx, a: Vector3, b: Vector3, tag: int) -> void:
	var a2: Vector2 = Vector2(a.x, a.z)
	var b2: Vector2 = Vector2(b.x, b.z)
	if a2 == b2:
		return
	var key: Vector4 = Vector4(a2.x, a2.y, b2.x, b2.y) if a2 < b2 else Vector4(b2.x, b2.y, a2.x, a2.y)
	c.fin_count[key] = int(c.fin_count.get(key, 0)) + 1
	if not c.fin_tag.has(key) or tag != -1:
		c.fin_tag[key] = tag


## True when the frozen hint-free TrackModel.query gives a point to road [param b_index] (distance
## [param b_dist] to its centre line, excess [param b_ex] past its wall) rather than road
## [param a_index]: inside beats outside, the nearer centre line wins among inside roads, and the
## main road (the query's current road without a hint) keeps the point while the kart is
## keep_band inside it or within switch_margin (TrackModel.query and _better).
static func _frozen_prefers(b_index: int, b_dist: float, b_ex: float, a_index: int, a_dist: float, a_ex: float,
		keep_band: float, switch_margin: float) -> bool:
	var b_in: bool = b_ex <= 0.0
	var a_in: bool = a_ex <= 0.0
	var b_better: bool = b_in if b_in != a_in else (b_dist < a_dist if b_in else b_ex < a_ex)
	if a_index == -1:
		# a is the current road: b must beat it and survive the keep rules.
		if not b_better:
			return false
		if a_ex <= -keep_band:
			return false
		if a_in and b_in and b_dist + switch_margin > a_dist:
			return false
		if b_ex > 0.0 and a_ex - b_ex <= switch_margin:
			return false
		return true
	if b_index == -1:
		# b is the current road: it keeps the point unless a beats it past the keep rules.
		if not (not b_better):
			return true
		if b_ex <= -keep_band:
			return true
		if b_in and a_in and a_dist + switch_margin > b_dist:
			return true
		if a_ex > 0.0 and b_ex - a_ex <= switch_margin:
			return true
		return false
	return b_better


## Emits deck triangle (a, b, c), clipped into its surface regions.
static func _ground_tri(a: Vector3, b: Vector3, c: Vector3, local: Array[Region], level_tol: float,
		pad_tol: float, road_id: int, acc: Acc) -> void:
	var a2: Vector2 = Vector2(a.x, a.z)
	var b2: Vector2 = Vector2(b.x, b.z)
	var c2: Vector2 = Vector2(c.x, c.z)
	var tri: PackedVector2Array = PackedVector2Array([a2, b2, c2])
	var tb: Rect2 = _rect_of(tri)
	var centroid: Vector2 = (a2 + b2 + c2) / 3.0
	var hc: float = (a.y + b.y + c.y) / 3.0
	var hits: Array[Region] = []
	for r in local:
		if r.bounds.intersects(tb, true) and _region_level(r, centroid, hc, level_tol, pad_tol):
			hits.append(r)
	if hits.is_empty():
		_emit_up(acc, a, b, c, road_id)
		return
	acc.clipped += 1
	var pieces: Array = []  # [PackedVector2Array, id]
	var remaining: Array[PackedVector2Array] = [tri]
	for r in hits:
		var next_rem: Array[PackedVector2Array] = []
		for poly in remaining:
			var area_in: float = 0.0
			for piece in Geometry2D.intersect_polygons(poly, r.polygon):
				pieces.append([piece, r.surface_id])
				area_in += absf(_area(piece))
			var area_out: float = 0.0
			for rest in Geometry2D.clip_polygons(poly, r.polygon):
				next_rem.append(rest)
				area_out += absf(_area(rest))
			var area_all: float = absf(_area(poly))
			if absf(area_in + area_out - area_all) > maxf(AREA_EPS, CLIP_AREA_REL * area_all):
				# A hole (region enclosed by the triangle): classify the triangle by its centroid.
				acc.fallback += 1
				_emit_up(acc, a, b, c, _centroid_id(centroid, hits, road_id))
				return
		remaining = next_rem
	for poly in remaining:
		pieces.append([poly, road_id])
	var tris: Array = []  # [PackedVector2Array, PackedInt32Array, id]
	for pc in pieces:
		var poly2: PackedVector2Array = pc[0]
		if absf(_area(poly2)) < AREA_EPS * AREA_EPS:
			continue
		var idx: PackedInt32Array = Geometry2D.triangulate_polygon(poly2)
		if idx.is_empty():
			# A piece Geometry2D cannot triangulate: classify the whole triangle by its centroid.
			acc.fallback += 1
			_emit_up(acc, a, b, c, _centroid_id(centroid, hits, road_id))
			return
		tris.append([poly2, idx, pc[1]])
	for tr in tris:
		var poly2: PackedVector2Array = tr[0]
		var idx: PackedInt32Array = tr[1]
		for k in range(0, idx.size(), 3):
			_emit_up(acc, _lift_snap(poly2[idx[k]], a, b, c), _lift_snap(poly2[idx[k + 1]], a, b, c), _lift_snap(poly2[idx[k + 2]], a, b, c), int(tr[2]))


static func _centroid_id(centroid: Vector2, hits: Array[Region], road_id: int) -> int:
	for r in hits:
		if Geometry2D.is_point_in_polygon(centroid, r.polygon):
			return r.surface_id
	return road_id


static func _area(poly: PackedVector2Array) -> float:
	var s: float = 0.0
	for i in poly.size():
		s += poly[i].cross(poly[(i + 1) % poly.size()])
	return s * 0.5


## Point [param q] (XZ) on the plane of triangle (a, b, c).
static func _lift(q: Vector2, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var v0: Vector2 = Vector2(b.x - a.x, b.z - a.z)
	var v1: Vector2 = Vector2(c.x - a.x, c.z - a.z)
	var v2: Vector2 = q - Vector2(a.x, a.z)
	var den: float = v0.cross(v1)
	if absf(den) < AREA_EPS * AREA_EPS:
		return Vector3(q.x, a.y, q.y)
	var wb: float = v2.cross(v1) / den
	var wc: float = v0.cross(v2) / den
	return Vector3(q.x, a.y + wb * (b.y - a.y) + wc * (c.y - a.y), q.y)



## _lift, except that a point within CLIP_SNAP of a corner is that corner exactly (Clipper rounds
## coordinates; a moved corner would no longer match the neighbouring triangle's vertex).
static func _lift_snap(q: Vector2, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	for v in [a, b, c]:
		if q.distance_squared_to(Vector2(v.x, v.z)) <= CLIP_SNAP * CLIP_SNAP:
			return v
	return _lift(q, a, b, c)


static func _emit_up(acc: Acc, a: Vector3, b: Vector3, c: Vector3, sid: int) -> void:
	if (b - a).cross(c - a).length_squared() < AREA_EPS * AREA_EPS:
		return
	_facing_tri(acc.ground, a, b, c, Vector3.UP)
	acc.surf.append(sid)


## Appends (a, b, c) or (a, c, b), whichever has its Godot front ((c - a) x (b - a)) along facing.
static func _facing_tri(faces: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, facing: Vector3) -> void:
	if (c - a).cross(b - a).dot(facing) > 0.0:
		faces.append(a)
		faces.append(b)
		faces.append(c)
	else:
		faces.append(a)
		faces.append(c)
		faces.append(b)


static func _bake_ramp(bp: BakePath, rp: Dictionary, ramp_id: int, acc: Acc) -> void:
	var from: float = float(rp["from"])
	var length: float = float(rp["length"])
	var lip: float = float(rp["lip"])
	var lat_c: float = float(rp["lateral"])
	var half_w: float = float(rp["half"])
	if length <= 0.0:
		return
	var k_n: int = maxi(1, ceili(length / RAMP_STEP))
	var max_w: float = 2.0 * half_w
	if half_w <= 0.0:
		for i in bp.points.size():
			max_w = maxf(max_w, 2.0 * (bp.half[i] + bp.curb))
	var m_lat: int = maxi(1, ceili(max_w / LAT_STEP))
	var tops: Array[PackedVector3Array] = []
	var bases: Array[PackedVector3Array] = []
	var fwd: Vector3 = Vector3.ZERO
	var nrm: Vector3 = Vector3.ZERO
	for k in k_n + 1:
		var u: float = length * float(k) / float(k_n)
		var st: Vector2 = bp.seg_t_at(from + u)
		var seg: int = int(st.x)
		var r: float = bp.reach(seg, st.y)
		var lo: float = lat_c - half_w if half_w > 0.0 else -r
		var hi: float = lat_c + half_w if half_w > 0.0 else r
		var top: PackedVector3Array = PackedVector3Array()
		var base: PackedVector3Array = PackedVector3Array()
		for j in m_lat + 1:
			var v: Vector3 = _deck_vertex(bp, seg, st.y, lerpf(lo, hi, float(j) / float(m_lat)))
			base.append(v + Vector3.UP * RAMP_LIFT)
			top.append(v + Vector3.UP * (RAMP_LIFT + lip * u / length))
		tops.append(top)
		bases.append(base)
		var t2: Vector2 = (bp.points[bp.nxt(seg)] - bp.points[seg]).normalized()
		fwd = Vector3(t2.x, 0.0, t2.y)
		var n2: Vector2 = bp.normal(seg, st.y).normalized()
		nrm = Vector3(n2.x, 0.0, n2.y)
	for k in k_n:
		for j in m_lat:
			_emit_up(acc, tops[k][j], tops[k + 1][j], tops[k][j + 1], ramp_id)
			_emit_up(acc, tops[k][j + 1], tops[k + 1][j], tops[k + 1][j + 1], ramp_id)
		# Side faces at the low and high lateral edge.
		_facing_quad(acc, bases[k][0], bases[k + 1][0], tops[k][0], tops[k + 1][0], -nrm, ramp_id)
		_facing_quad(acc, bases[k][m_lat], bases[k + 1][m_lat], tops[k][m_lat], tops[k + 1][m_lat], nrm, ramp_id)
	for j in m_lat:
		_facing_quad(acc, bases[k_n][j], bases[k_n][j + 1], tops[k_n][j], tops[k_n][j + 1], fwd, ramp_id)


## Ground quad (b0, b1 bottom; t0, t1 top) facing [param facing].
static func _facing_quad(acc: Acc, b0: Vector3, b1: Vector3, t0: Vector3, t1: Vector3, facing: Vector3, sid: int) -> void:
	if (t0 - b0).length_squared() < AREA_EPS * AREA_EPS and (t1 - b1).length_squared() < AREA_EPS * AREA_EPS:
		return
	for tri in [[b0, t0, b1], [b1, t0, t1]]:
		if (tri[1] - tri[0]).cross(tri[2] - tri[0]).length_squared() < AREA_EPS * AREA_EPS:
			continue
		_facing_tri(acc.ground, tri[0], tri[1], tri[2], facing)
		acc.surf.append(sid)


## Off-road zone ground: the zone's own triangles at the frozen zone heights, minus the road deck cells
## at the zone's level (cell centre-line height within [param sep] of the zone height at the cell's
## centre). Round 18 (B2): the frozen query gives a point on a road's deck that road's height
## (TrackModel._to_query: support = deck height when on_deck), never the zone's, so the zone ground must
## not cover a deck; unclipped, a zone triangle over the deck's open edge sat up to 13 cm above it.
## Each remaining piece is triangulated and lifted onto its zone triangle's plane.
static func _bake_zone_ground(r: Region, acc: Acc, sep: float) -> void:
	var cells: PackedInt32Array = PackedInt32Array()
	for i in acc.deck_cells.size():
		var cr: Rect2 = acc.deck_cell_rect[i]
		if not cr.intersects(r.bounds, true):
			continue
		if absf(acc.deck_cell_y[i] - _zone_height(r, cr.get_center())) > sep:
			continue
		cells.append(i)
	for k in range(0, r.triangles.size(), 3):
		var v: Array[Vector3] = []
		var tri: PackedVector2Array = PackedVector2Array()
		for e in 3:
			var p: Vector2 = r.polygon[r.triangles[k + e]]
			var h: float = r.vertex_heights[r.triangles[k + e]] if not r.vertex_heights.is_empty() else r.flat_height
			v.append(Vector3(p.x, h, p.y))
			tri.append(p)
		acc.zone_tris += 1
		var tb: Rect2 = _rect_of(tri)
		var pieces: Array[PackedVector2Array] = [tri]
		for ci in cells:
			if not acc.deck_cell_rect[ci].intersects(tb, true):
				continue
			var next: Array[PackedVector2Array] = []
			for pc in pieces:
				_zone_subtract(pc, acc.deck_cells[ci], 0, next, acc)
			pieces = next
		var area_tri: float = absf(_area(tri))
		var area_left: float = 0.0
		for pc in pieces:
			area_left += absf(_area(pc))
		if pieces.size() == 1 and absf(area_tri - area_left) <= AREA_EPS:
			_emit_up(acc, v[0], v[1], v[2], r.surface_id)
			continue
		acc.zone_tris_clipped += 1
		acc.zone_area_removed += area_tri - area_left
		for pc in pieces:
			if absf(_area(pc)) < AREA_EPS * AREA_EPS:
				continue
			var idx: PackedInt32Array = Geometry2D.triangulate_polygon(pc)
			if idx.is_empty():
				# Ear clipping refused the piece (collinear runs from the clip): its convex parts, fanned.
				var parts: Array[PackedVector2Array] = Geometry2D.decompose_polygon_in_convex(pc)
				var part_area: float = 0.0
				for cp in parts:
					part_area += absf(_area(cp))
				if parts.is_empty() or absf(part_area - absf(_area(pc))) > maxf(AREA_EPS, CLIP_AREA_REL * absf(_area(pc))):
					acc.zone_pieces_failed += 1
					_zone_fail(acc, "piece not triangulated (area %.4f, %d points) near %s" % [absf(_area(pc)), pc.size(), _rect_of(pc).get_center()])
					continue
				acc.zone_convex_fallback += 1
				for cp in parts:
					for t in range(1, cp.size() - 1):
						_emit_up(acc, _lift_snap(cp[0], v[0], v[1], v[2]), _lift_snap(cp[t], v[0], v[1], v[2]),
								_lift_snap(cp[t + 1], v[0], v[1], v[2]), r.surface_id)
				continue
			for t in range(0, idx.size(), 3):
				_emit_up(acc, _lift_snap(pc[idx[t]], v[0], v[1], v[2]), _lift_snap(pc[idx[t + 1]], v[0], v[1], v[2]),
						_lift_snap(pc[idx[t + 2]], v[0], v[1], v[2]), r.surface_id)


## Area centroid of [param poly] (vertex mean when the area is degenerate).
static func _centroid(poly: PackedVector2Array) -> Vector2:
	var a: float = _area(poly)
	var c: Vector2 = Vector2.ZERO
	if absf(a) < AREA_EPS * AREA_EPS:
		for p in poly:
			c += p
		return c / float(maxi(1, poly.size()))
	for i in poly.size():
		var p0: Vector2 = poly[i]
		var p1: Vector2 = poly[(i + 1) % poly.size()]
		c += (p0 + p1) * p0.cross(p1)
	return c / (6.0 * a)


static func _zone_fail(acc: Acc, text: String) -> void:
	if acc.zone_fail_info.size() < EDGES_LISTED:
		acc.zone_fail_info.append(text)


## Appends to [param out] the pieces of [param piece] outside deck cell [param cell]. A cell inside the
## piece would leave a hole (Geometry2D returns it as an extra polygon; seen as an area mismatch); the piece
## is then halved through the cell's centre (alternating axes) and each half clipped again, ZONE_HOLE_DEPTH
## times at most. Past that the mismatch is Clipper rounding on a sliver: results inside the cell are
## dropped (counted in acc.zone_pieces_failed when larger than AREA_EPS) and the rest kept.
static func _zone_subtract(piece: PackedVector2Array, cell: PackedVector2Array, depth: int,
		out: Array[PackedVector2Array], acc: Acc) -> void:
	var res: Array[PackedVector2Array] = Geometry2D.clip_polygons(piece, cell)
	if res.size() <= 1:
		out.append_array(res)
		return
	# A hole shows as an area mismatch: |piece| - |piece and cell| against the sum of the |pieces|.
	var a_in: float = 0.0
	for ip in Geometry2D.intersect_polygons(piece, cell):
		a_in += absf(_area(ip))
	var a_out: float = 0.0
	for pc in res:
		a_out += absf(_area(pc))
	var a_all: float = absf(_area(piece))
	if absf(a_all - a_in - a_out) <= maxf(AREA_EPS, CLIP_AREA_REL * a_all):
		out.append_array(res)
		return
	if depth >= ZONE_HOLE_DEPTH:
		# Still mismatched after the halvings: Clipper's coordinate rounding on a sliver, not a hole (a cell
		# cannot sit inside a piece cut through its centre). A result whose centroid lies in the cell would
		# be the hole: it is dropped; the rest is kept.
		acc.zone_rounding += 1
		for pc in res:
			if not Geometry2D.is_point_in_polygon(_centroid(pc), cell):
				out.append(pc)
			elif absf(_area(pc)) > AREA_EPS:
				acc.zone_pieces_failed += 1
				_zone_fail(acc, "hole kept out (area %.4f) near %s" % [absf(_area(pc)), _rect_of(pc).get_center()])
		return
	acc.zone_hole_splits += 1
	var ctr: Vector2 = _rect_of(cell).get_center()
	var pr: Rect2 = _rect_of(piece).grow(1.0)
	var halves: Array[PackedVector2Array] = []
	if depth % 2 == 0:
		halves.append(PackedVector2Array([pr.position, Vector2(ctr.x, pr.position.y), Vector2(ctr.x, pr.end.y), Vector2(pr.position.x, pr.end.y)]))
		halves.append(PackedVector2Array([Vector2(ctr.x, pr.position.y), Vector2(pr.end.x, pr.position.y), pr.end, Vector2(ctr.x, pr.end.y)]))
	else:
		halves.append(PackedVector2Array([pr.position, Vector2(pr.end.x, pr.position.y), Vector2(pr.end.x, ctr.y), Vector2(pr.position.x, ctr.y)]))
		halves.append(PackedVector2Array([Vector2(pr.position.x, ctr.y), Vector2(pr.end.x, ctr.y), pr.end, Vector2(pr.position.x, pr.end.y)]))
	for half in halves:
		for hp in Geometry2D.intersect_polygons(piece, half):
			_zone_subtract(hp, cell, depth + 1, out, acc)


static func _bake_floor(paths: Array[BakePath], ground_y: float, road_id: int, acc: Acc) -> void:
	var r: Rect2 = paths[0].bounds
	for bp in paths:
		r = r.merge(bp.bounds)
	r = r.grow(FLOOR_MARGIN)
	var a: Vector3 = Vector3(r.position.x, ground_y, r.position.y)
	var b: Vector3 = Vector3(r.end.x, ground_y, r.position.y)
	var c: Vector3 = Vector3(r.end.x, ground_y, r.end.y)
	var d: Vector3 = Vector3(r.position.x, ground_y, r.end.y)
	_emit_up(acc, a, b, c, road_id)
	_emit_up(acc, a, c, d, road_id)


static func _wall_faces(acc: Acc, attr_id: int) -> PackedVector3Array:
	if not acc.walls.has(attr_id):
		acc.walls[attr_id] = PackedVector3Array()
	return acc.walls[attr_id]


static func _bake_walls(bp: BakePath, paths: Array[BakePath], sep: float, ground_y: float, attr_id: int, acc: Acc) -> void:
	var faces: PackedVector3Array = _wall_faces(acc, attr_id)
	var shared: Dictionary = {}  # "vi:side" -> barrier point, shared by the two segments of a sample
	var last_end: Dictionary = {}  # side -> end point of the last unclipped chord on that side
	var prev_pt: Dictionary = {}  # side -> [end point, was a flare segment] of the previous segment
	for seg in bp.seg_count():
		var k_n: int = maxi(1, ceili((bp.cumulative[seg + 1] - bp.cumulative[seg]) / WALL_STEP))
		for side in [1, -1]:
			var flare: bool = _is_flare(bp, seg, side)
			var start: Vector2 = _flare_point(bp, seg, 0.0, side) if flare else _wall_point(bp, seg, 0.0, side, shared, seg)
			if prev_pt.has(side) and (flare or bool(prev_pt[side][1])) and (prev_pt[side][0] as Vector2).distance_to(start) > CLIP_SNAP:
				# Joint chord between a flare segment's polyline and its neighbour's first point.
				if _wall_piece(bp, paths, sep, ground_y, seg, side, 0.0, 0.0, prev_pt[side][0], start, faces, acc):
					acc.wall_chord_joint.append(0)
			if flare:
				var n_f: int = FLARE_PIECES
				var q0: Vector2 = start
				for k in n_f:
					var f1f: float = 1.0 if k + 1 == n_f else float(k + 1) / float(n_f)
					var q1: Vector2 = _flare_point(bp, seg, f1f, side)
					acc.flare_points += 1
					acc.flare_chords.append(q0)
					acc.flare_chords.append(q1)
					if _wall_piece(bp, paths, sep, ground_y, seg, side, float(k) / float(n_f), f1f, q0, q1, faces, acc):
						acc.wall_chord_joint.append(1 if k > 0 else 0)
					q0 = q1
				prev_pt[side] = [q0, true]
				last_end.erase(side)
				continue
			prev_pt[side] = [_wall_point(bp, seg, 1.0, side, shared, bp.nxt(seg)), false]
			if not bp.opening.is_empty() and (bp.opening[seg] & (1 if side > 0 else 2)) != 0:
				# Round 11: the frozen kart is still clamped at the opening's widened wall offset (the JSON
				# wall_pos / wall_neg carry it; kart_sim clamps before zone_escape), so the wall stands there.
				acc.walls_in_opening += k_n
			var p_prev: Vector2 = _wall_point(bp, seg, 0.0, side, shared, seg)
			for a in k_n:
				var f0: float = float(a) / float(k_n)
				var f1: float = float(a + 1) / float(k_n)
				var p0: Vector2 = p_prev
				var p1: Vector2 = _wall_point(bp, seg, f1, side, shared, bp.nxt(seg) if a + 1 == k_n else -1)
				p_prev = p1
				var leaves: Array = []
				_wall_refine(bp, seg, side, f0, p0, f1, p1, 0, leaves, acc)
				for lf in leaves:
					if _wall_piece(bp, paths, sep, ground_y, seg, side, lf[0], lf[2], lf[1], lf[3], faces, acc):
						acc.wall_chord_joint.append(1 if last_end.has(side) and last_end[side] == lf[1] else 0)
						last_end[side] = lf[3]
					else:
						last_end.erase(side)
	acc.walls[attr_id] = faces


## Fraction (0..1) of the way from [param a] (outside every other corridor) toward [param b] where
## the wall piece enters another road's corridor (_inside_other); bisection. Searches up to the
## middle when [param b] itself is outside (the piece dips in and out).
static func _junction_fraction(bp: BakePath, paths: Array[BakePath], a: Vector2, b: Vector2, h: float, sep: float) -> float:
	var hi: float = 1.0 if _inside_other(bp, paths, b, h, sep) else 0.5
	var lo: float = 0.0
	if not _inside_other(bp, paths, a.lerp(b, hi), h, sep):
		return hi
	for it in ROOT_BISECT:
		var mid: float = (lo + hi) * 0.5
		if _inside_other(bp, paths, a.lerp(b, mid), h, sep):
			hi = mid
		else:
			lo = mid
	return lo


## Fraction (0..0.5) of the way from [param a] (on the barrier) toward [param b] where the chord
## enters the road's corridor (frozen excess below -JUNCTION_EPS); bisection.
static func _clip_fraction(bp: BakePath, a: Vector2, b: Vector2, seg: int) -> float:
	var lo: float = 0.0
	var hi: float = 0.5
	if _excess_at(bp, a.lerp(b, hi), seg, true) >= -JUNCTION_EPS:
		return hi
	for it in ROOT_BISECT:
		var mid: float = (lo + hi) * 0.5
		if _excess_at(bp, a.lerp(b, mid), seg, true) >= -JUNCTION_EPS:
			lo = mid
		else:
			hi = mid
	return lo


## Splits wall piece (fa, pa) - (fb, pb) of segment [param seg] while the frozen barrier at its
## quarter, middle or three-quarter cross-section is more than WALL_REFINE_TOL off its chord (WALL_REFINE_DEPTH levels); appends
## [fa, pa, fb, pb] leaves to [param out].
static func _wall_refine(bp: BakePath, seg: int, side: int, fa: float, pa: Vector2, fb: float, pb: Vector2, depth: int,
		out: Array, acc: Acc) -> void:
	if depth < WALL_REFINE_DEPTH:
		var fm: float = (fa + fb) * 0.5
		var pm: Vector2 = _barrier(bp, seg, fm, side, true)
		var off: float = pm.distance_to((pa + pb) * 0.5)
		# The quarter cross-sections too: the barrier can bulge between them (a frozen notch at a
		# tapering inside turn) while the middle lies on the chord.
		for u in [0.25, 0.75]:
			off = maxf(off, _barrier(bp, seg, lerpf(fa, fb, u), side, true).distance_to(pa.lerp(pb, u)))
		if off > WALL_REFINE_TOL:
			acc.wall_refined += 1
			_wall_refine(bp, seg, side, fa, pa, fm, pm, depth + 1, out, acc)
			_wall_refine(bp, seg, side, fm, pm, fb, pb, depth + 1, out, acc)
			return
	out.append([fa, pa, fb, pb])


## Emits one wall piece p0 (cross-section f0) - p1 (f1) of segment [param seg] on [param side]:
## clipped at a junction with another road's corridor and where its chord cuts back into the road.
## Returns true when the whole chord was emitted (then recorded in acc.wall_chords).
static func _wall_piece(bp: BakePath, paths: Array[BakePath], sep: float, ground_y: float, seg: int, side: int,
		f0: float, f1: float, p0: Vector2, p1: Vector2, faces: PackedVector3Array, acc: Acc) -> bool:
	var w0: float = bp.wall(seg, f0, side)
	var w1: float = bp.wall(seg, f1, side)
	var h0: float = bp.height(seg, f0, w0 * side)
	var h1: float = bp.height(seg, f1, w1 * side)
	var mid: Vector2 = (p0 + p1) * 0.5
	var hm: float = (bp.centre_height(seg, f0) + bp.centre_height(seg, f1)) * 0.5
	var in0: bool = _inside_other(bp, paths, p0, hm, sep)
	var in1: bool = _inside_other(bp, paths, p1, hm, sep)
	var in_m: bool = _inside_other(bp, paths, mid, hm, sep)
	if in0 and in1 and in_m:
		acc.walls_dropped_junction += 1
		return false
	if in0 or in1 or in_m:
		# Partly inside another road's corridor: keep the parts outside it, so the wall
		# runs exactly up to the junction (clipped, not dropped).
		acc.walls_clipped_junction += 1
		var cw0: float = 0.0 if in0 else _junction_fraction(bp, paths, p0, p1, hm, sep)
		var cw1: float = 0.0 if in1 else _junction_fraction(bp, paths, p1, p0, hm, sep)
		var nn: Vector2 = bp.normal(seg, (f0 + f1) * 0.5).normalized() * float(-side)
		var jb0: Vector3 = Vector3(p0.x, h0 - WALL_BELOW, p0.y)
		var jb1: Vector3 = Vector3(p1.x, h1 - WALL_BELOW, p1.y)
		var jt0: Vector3 = Vector3(p0.x, h0 + WALL_HEIGHT, p0.y)
		var jt1: Vector3 = Vector3(p1.x, h1 + WALL_HEIGHT, p1.y)
		if cw0 > 0.0:
			_wall_quad(faces, jb0, jb0.lerp(jb1, cw0), jt0, jt0.lerp(jt1, cw0), Vector3(nn.x, 0.0, nn.y))
		if cw1 > 0.0:
			_wall_quad(faces, jb1.lerp(jb0, cw1), jb1, jt1.lerp(jt0, cw1), jt1, Vector3(nn.x, 0.0, nn.y))
		return false
	var open: bool = w0 > bp.reach(seg, f0) + OPEN_EPS or w1 > bp.reach(seg, f1) + OPEN_EPS
	var bot0: float = minf(h0, ground_y) - WALL_BELOW if open else h0 - WALL_BELOW
	var bot1: float = minf(h1, ground_y) - WALL_BELOW if open else h1 - WALL_BELOW
	var n2: Vector2 = bp.normal(seg, (f0 + f1) * 0.5).normalized() * float(-side)
	var b0: Vector3 = Vector3(p0.x, bot0, p0.y)
	var b1: Vector3 = Vector3(p1.x, bot1, p1.y)
	var t0: Vector3 = Vector3(p0.x, h0 + WALL_HEIGHT, p0.y)
	var t1: Vector3 = Vector3(p1.x, h1 + WALL_HEIGHT, p1.y)
	if _excess_at(bp, mid, seg, true) < -JUNCTION_EPS and not _near_opening(bp, seg, side):
		# The chord between two barrier points cuts back into the road (a corner tighter than
		# the wall offset): keep only its two ends up to where they enter the corridor. Not at an opening's
		# flared end (round 12), where the frozen barrier itself runs almost radially (the wall offset climbs
		# tens of metres per metre), so the whole chord is the frozen boundary.
		acc.walls_clipped += 1
		var u0: float = _clip_fraction(bp, p0, p1, seg)
		var u1: float = _clip_fraction(bp, p1, p0, seg)
		if u0 > 0.0:
			_wall_quad(faces, b0, b0.lerp(b1, u0), t0, t0.lerp(t1, u0), Vector3(n2.x, 0.0, n2.y))
		if u1 > 0.0:
			_wall_quad(faces, b1.lerp(b0, u1), b1, t1.lerp(t0, u1), t1, Vector3(n2.x, 0.0, n2.y))
		return false
	_wall_quad(faces, b0, b1, t0, t1, Vector3(n2.x, 0.0, n2.y))
	acc.wall_chords.append(Vector3(p0.x, h0, p0.y))
	acc.wall_chords.append(Vector3(p1.x, h1, p1.y))
	acc.wall_chord_out.append(-n2)
	return true


## True when segment [param seg] is at an opening (_near_opening) and the wall offset on [param side]
## changes by more than FLARE_DW across it or a neighbour (an opening's flared end; rounds 15-16).
static func _is_flare(bp: BakePath, seg: int, side: int) -> bool:
	if not _near_opening(bp, seg, side):
		# Round 16: only an opening's flared end (not an open-edge reach transition).
		return false
	var n: int = bp.seg_count()
	for d in [-1, 0, 1]:
		var s: int = seg + d
		if bp.closed:
			s = posmod(s, n)
		elif s < 0 or s >= n:
			continue
		if absf(bp.wall(s, 1.0, side) - bp.wall(s, 0.0, side)) > FLARE_DW:
			return true
	return false


## The flare wall point of cross-section (seg, f) on [param side] (round 17, owner decision 2026-11-24: the
## frozen game is a reference only and its hint-dependent flare clamp is not copied): the frozen wall offset
## blended along the segment (bp.wall, the per-sample offsets interpolated), out along the lerped mitre
## direction from the centre line. Depends on position only; a flare segment's end points equal its
## neighbour flare segment's, so the polyline is closed.
static func _flare_point(bp: BakePath, seg: int, f: float, side: int) -> Vector2:
	return bp.center(seg, f) + bp.normal(seg, f) * (bp.wall(seg, f, side) * float(side))


## True when segment [param seg] or a neighbour has the opening bit of [param side] (an opening or its
## flared transition).
static func _near_opening(bp: BakePath, seg: int, side: int) -> bool:
	if bp.opening.is_empty():
		return false
	var bit: int = 1 if side > 0 else 2
	var n: int = bp.opening.size()
	return (bp.opening[seg] & bit) != 0 or (bp.opening[(seg + 1) % n] & bit) != 0 or (bp.opening[(seg - 1 + n) % n] & bit) != 0


## The wall point (frozen barrier, _barrier) of cross-section (seg, f) on [param side]; at a sample
## ([param vi] >= 0) computed once and shared by both segments, so consecutive wall pieces meet.
static func _wall_point(bp: BakePath, seg: int, f: float, side: int, shared: Dictionary, vi: int) -> Vector2:
	if vi < 0:
		return _barrier(bp, seg, f, side, true)
	var key: String = "%d:%d" % [vi, side]
	if not shared.has(key):
		shared[key] = _barrier(bp, seg, f, side, true)
	return shared[key]


## True when [param p] (centre-line height [param h]) lies inside another road's corridor at its level.
static func _inside_other(bp: BakePath, paths: Array[BakePath], p: Vector2, h: float, sep: float) -> bool:
	for other in paths:
		if other == bp:
			continue
		if other.excess(p, h - sep, h + sep) < -JUNCTION_EPS:
			return true
	return false


static func _wall_quad(faces: PackedVector3Array, b0: Vector3, b1: Vector3, t0: Vector3, t1: Vector3, facing: Vector3) -> void:
	_facing_tri(faces, b0, t0, b1, facing)
	_facing_tri(faces, b1, t0, t1, facing)


static func _bake_fence(z: Dictionary, r: Region, paths: Array[BakePath], sep: float, attr_id: int, acc: Acc) -> void:
	var faces: PackedVector3Array = _wall_faces(acc, attr_id)
	var edges: PackedVector2Array = _v2s(z["fence_edges"])
	for e in range(0, edges.size() - 1, 2):
		var a: Vector2 = edges[e]
		var b: Vector2 = edges[e + 1]
		var n_piece: int = maxi(1, ceili(a.distance_to(b) / WALL_STEP))
		var d: Vector2 = (b - a).normalized()
		var n2: Vector2 = Vector2(-d.y, d.x)
		var probe: Vector2 = (a + b) * 0.5 + n2 * JUNCTION_EPS
		if not Geometry2D.is_point_in_polygon(probe, r.polygon):
			n2 = -n2
		for k in n_piece:
			var p0: Vector2 = a.lerp(b, float(k) / float(n_piece))
			var p1: Vector2 = a.lerp(b, float(k + 1) / float(n_piece))
			var mid: Vector2 = (p0 + p1) * 0.5
			var h0: float = _zone_height(r, p0)
			var h1: float = _zone_height(r, p1)
			var hm: float = (h0 + h1) * 0.5
			if _fence_drop(paths, mid, hm, sep):
				# Round 13: a piece straddling a deck edge keeps its off-deck part (the frozen fence edge
				# holds a kart in the zone right up to the deck); dropped whole only when both ends are dropped.
				var d0: bool = _fence_drop(paths, p0, hm, sep)
				var d1: bool = _fence_drop(paths, p1, hm, sep)
				if d0 == d1:
					acc.fences_dropped += 1
					continue
				var lo: float = 0.0
				var hi: float = 1.0
				for it in ROOT_BISECT:
					var u: float = (lo + hi) * 0.5
					if _fence_drop(paths, p0.lerp(p1, u), hm, sep) == d0:
						lo = u
					else:
						hi = u
				var q0: Vector2 = p0
				if d0:
					p0 = q0.lerp(p1, hi)
				else:
					p1 = q0.lerp(p1, lo)
				h0 = _zone_height(r, p0)
				h1 = _zone_height(r, p1)
				acc.fences_clipped += 1
			_wall_quad(faces, Vector3(p0.x, h0 - WALL_BELOW, p0.y), Vector3(p1.x, h1 - WALL_BELOW, p1.y),
					Vector3(p0.x, h0 + WALL_HEIGHT, p0.y), Vector3(p1.x, h1 + WALL_HEIGHT, p1.y), Vector3(n2.x, 0.0, n2.y))
	acc.walls[attr_id] = faces


## True when a fence point at [param p] (zone height [param hm]) is dropped: on a road deck at the
## level, or inside a branch corridor (_bake_fence).
static func _fence_drop(paths: Array[BakePath], p: Vector2, hm: float, sep: float) -> bool:
	for bp in paths:
		if bp.deck_excess(p, hm - sep, hm + sep) <= 0.0 or (bp.index >= 0 and bp.excess(p, hm - sep, hm + sep) < -JUNCTION_EPS):
			return true
	return false


## The MoverDef of mover doc [param m] with id [param id], or null for an unknown kind.
static func _mover_from(m: Dictionary, id: int, deck_thickness: float, road_id: int, wall_id: int) -> MoverDef:
	var md: MoverDef = MoverDef.new()
	md.id = id
	md.period = float(m["period"])
	md.surface_id = road_id
	md.wall_attr_id = wall_id
	var kind: String = str(m["kind"])
	var key_t: Array = m["key_t"]
	var pos: Array = m["key_pos"]
	var prog: Array = m["key_progress"]
	var tan_k: Array = m["key_tangent"]
	var dist: Array = m["key_distance"]
	var kt: PackedFloat32Array = PackedFloat32Array()
	var kp: PackedVector3Array = PackedVector3Array()
	var kr: PackedVector4Array = PackedVector4Array()
	for i in key_t.size():
		var p3: Vector3 = Vector3(float(pos[i * 3]), float(pos[i * 3 + 1]), float(pos[i * 3 + 2]))
		var t2: Vector2 = Vector2(float(tan_k[i * 2]), float(tan_k[i * 2 + 1]))
		var progress: float = float(prog[i])
		var basis: Basis = Basis.IDENTITY
		var centre: Vector3 = p3
		match kind:
			"gate":
				if str(m["hit_effect"]) == "stop":
					var lt: Vector2 = Vector2(float(m["line_tangent"][0]), float(m["line_tangent"][1]))
					var lp: Array = m["line_point"]
					basis = _road_basis(lt)
					md.shape = MoverDef.Shape.BOX
					md.half_extents = Vector3(float(m["line_wall_offset"]), float(m["grille_height"]) * 0.5,
							maxf((float(m["path_to"]) - float(m["path_from"])) * 0.5, MIN_GRILLE_HALF))
					centre = Vector3(float(lp[0]), float(lp[1]), float(lp[2])) \
							+ Vector3.UP * (float(m["lift_height"]) * (1.0 - progress) + float(m["grille_height"]) * 0.5)
					md.solid = true
				else:
					var ht: Vector2 = Vector2(float(m["hinge_tangent"][0]), float(m["hinge_tangent"][1]))
					var span: float = float(m["path_to"]) - float(m["path_from"])
					var theta: float = deg_to_rad(float(m["raised_angle_deg"]) * progress)
					basis = _road_basis(ht) * Basis(Vector3.RIGHT, -theta)
					md.shape = MoverDef.Shape.BOX
					md.half_extents = Vector3(float(m["deck_half_width"]), deck_thickness * 0.5, span * 0.5)
					centre = p3 + basis * Vector3(0.0, -deck_thickness * 0.5, span * 0.5)
					md.solid = true
			"barrel":
				var r: float = float(m["body_radius"])
				var tn: Vector3 = Vector3(t2.x, 0.0, t2.y)
				var lat3: Vector3 = Vector3(-t2.y, 0.0, t2.x)
				basis = Basis(tn, lat3, tn.cross(lat3)) * Basis(Vector3.UP, -float(dist[i]) / maxf(r, AREA_EPS))
				md.shape = MoverDef.Shape.CYLINDER
				md.radius = r
				md.half_height = float(m["body_length"]) * 0.5
				centre = p3 + Vector3.UP * r
				md.solid = bool(m["solid_body"])
			"burst":
				md.shape = MoverDef.Shape.CYLINDER
				md.radius = float(m["column_radius"])
				md.half_height = float(m["column_height"]) * 0.5
				centre = Vector3(p3.x, float(m["vent_height"]) + float(m["column_height"]) * (progress - 0.5), p3.z)
				md.solid = bool(m["solid_body"])
			"cart":
				basis = _road_basis(t2)
				md.shape = MoverDef.Shape.BOX
				md.half_extents = Vector3(float(m["cart_width"]) * 0.5, float(m["cart_height"]) * 0.5, float(m["cart_length"]) * 0.5)
				centre = p3 + Vector3.UP * float(m["cart_height"]) * 0.5
				md.solid = bool(m["solid_body"])
			_:
				return null
		var q: Quaternion = basis.orthonormalized().get_rotation_quaternion().normalized()
		kt.append(float(key_t[i]))
		kp.append(centre)
		kr.append(Vector4(q.x, q.y, q.z, q.w))
	md.key_t = kt
	md.key_pos = kp
	md.key_rot = kr
	return md


## Basis with local x = the road's left normal, y = up, z = x cross y (= minus the road tangent
## [param t2], XZ).
static func _road_basis(t2: Vector2) -> Basis:
	var x: Vector3 = Vector3(-t2.y, 0.0, t2.x).normalized()
	return Basis(x, Vector3.UP, x.cross(Vector3.UP))


# ---------------------------------------------------------------------------------------------------------------------
# Course half (core-rebuild story 034; ADR-0004 section 15 consumer 1): the same JSON becomes a CourseAuthoring that
# CourseBuilder bakes against the query of the collision half. Every number is a named oracle constant.
#
# Model:
#   - Gates: gate 0 at main s = 0 (the frozen line), a gate at the first main vertex at least COURSE_GATE_SPACING_M past
#     the previous one (none from the last grid row to the line, plus COURSE_GATE_MIN_GAP_M: the native loader wants every
#     grid pose in a sector that ends on the line; both tracks are straight there), and a key gate at every frozen checkpoint_s (a vertex gate nearer than COURSE_GATE_MIN_GAP_M
#     to it is dropped). Owner decision D14 (2026-12-11): a legacy track listed in the tolerance file's
#     legacy_waivers.checkpoint_s_override authors listed checkpoints at the row's s instead (data, checkpoint_doc; Dungeon:
#     checkpoint 2 on its hall fork gate, checkpoint 9 on its lava_gap merge gate, where no branch key gate is needed). Plane = the frozen mitre cross-section (forward = the mitre normal turned, up = +Y, right =
#     forward x up = the frozen +normal side). Half width = the frozen reach (half + curb) + COURSE_GATE_MARGIN_M, shrunk by COURSE_GATE_SHRINK per pass on both gates of a sector that breaks the gate
#     sector rule. Origin COURSE_GATE_DROP_M under the centre line, height = level_separation.
#   - Groups: main gate m (in s order) is group 2m (gate 0: group 0, the line); a branch gate takes 2m + 1 for the last
#     main gate m at or before its frozen s, except a branch key gate (where the branch's linear s reaches a
#     checkpoint), which shares the main key gate's group. key flags on every checkpoint group.
#   - Branches: the fork gate is the last main gate at or before s_in (next = [main next, first branch gate ...]),
#     the merge gate the first main gate at or after s_out. Branch gates from COURSE_GATE_SPACING_M in, the last at
#     least COURSE_GATE_SPACING_M / 2 before the end.
#   - Respawns: one per gate on its route's centre line (else COURSE_RESPAWN_LAT_STEP_M steps beside it), COURSE_RESPAWN_BACK_M
#     (frozen respawn_back_off) behind it, facing travel; when the footprint is not on neutral ground, is on a pad or ramp, is within the largest kart
#     radius of a hazard polygon or inside a mover's swept volume, it moves back COURSE_RESPAWN_STEP_M at a time up to
#     COURSE_RESPAWN_MAX_BACK_M, then the gate uses the main respawn with the largest frozen s at or before its own
#     (min_speed branch gates always do, GDD AC8). Gate 0's respawn is behind the line; no other main respawn is.
#   - Routes: main (closed) and each branch, 3D centre points; a branch over a speed-gated hazard gets its
#     min_cross_speed as min_speed.
#   - Grid: frozen GDD 3.4.4: slot k at L - COURSE_GRID_BEHIND_M - floor(k / 2) x COURSE_GRID_ROW_M, lateral
#     +COURSE_GRID_LATERAL_M (even, frozen +normal = right) or - (odd), on the frozen surface height.
#   - Areas: each 4-vertex hazard polygon becomes a BOX area (rectangle from its vertices, COURSE_HAZARD_HALF_HEIGHT_M
#     about its surface height); polygons with more vertices are not authored (respawns are still kept clear of them).
#   - Not in the JSON, so not authored: item boxes, cpu / item / cut routes, lanes, hints.

## Main and branch gate spacing (m). GDD 3.5.1 asks 20 m with apex gates; progress interpolates linearly between
## gates, so the oracle uses dense gates (about four frozen vertices).
const COURSE_GATE_SPACING_M: float = 5.0
## A vertex gate nearer than this (m) to a key gate is dropped.
const COURSE_GATE_MIN_GAP_M: float = 1.0
## Gate side margin (m) past the frozen reach (half + curb). GDD 3.5.1 rule 3 asks the wall-to-wall width + 2 m; the
## oracle keeps gates narrow because CourseProgress breaks sector ties by the lowest gate (main): a measured run with
## wall-based gates (wall or reach + 6 m open edge, + 1 m) put Dungeon bots in main sectors on lava_gap and rejected a
## lap (story 034 evidence, gate_width_sensitivity.md).
const COURSE_GATE_MARGIN_M: float = 1.0
## Gate origin depth (m) under the centre line, so a banked or slightly sunk kart is inside the quad.
const COURSE_GATE_DROP_M: float = 0.5
## Half-width factor per shrink pass of a sector that breaks the gate sector rule, and the pass limit.
const COURSE_GATE_SHRINK: float = 0.9
const COURSE_GATE_SHRINK_PASSES: int = 80
## Respawn: frozen respawn_back_off (m, GDD 3.4.3), retry step (m), furthest back (m); and the least main s (m) a
## non-line main respawn may have (never across the line).
const COURSE_RESPAWN_BACK_M: float = 4.0
const COURSE_RESPAWN_STEP_M: float = 1.0
const COURSE_RESPAWN_MAX_BACK_M: float = 30.0
const COURSE_RESPAWN_MIN_S: float = 0.5
## Grid (frozen GDD 3.4.4, net_config.tres): metres behind the line, row spacing, lateral offset.
const COURSE_GRID_BEHIND_M: float = 6.0
const COURSE_GRID_ROW_M: float = 8.0
const COURSE_GRID_LATERAL_M: float = 2.5
## Hazard BOX area half height (m) about the hazard's surface height.
const COURSE_HAZARD_HALF_HEIGHT_M: float = 1.5
## Lateral step (m) of the offsets tried at each respawn distance: centre first, then +-step, +-2 step ... while the kart
## radius stays inside the road half width (a mover lane can cover the centre line: Castle's barrels).
const COURSE_RESPAWN_LAT_STEP_M: float = 0.5
## Rebuilds at most this many times for native-loader respawn repairs.
const COURSE_REPAIR_PASSES: int = 20
## How many gates whose own respawn search failed are listed (with the last reason) in the stats.
const COURSE_REJECTS_LISTED: int = 12
## A branch end within this distance (m) of a main vertex replaces it instead of being inserted.
const COURSE_SNAP_M: float = 0.0001
## Builder ground cast limits mirrored by the respawn filter: step past solid movers at most this often, by this much.
const COURSE_MOVER_SKIPS: int = 8
const COURSE_SKIP_EPS: float = 0.001


## What build_course() made: the authoring, the builder's result and the oracle's own numbers.
class CourseBuild:
	extends RefCounted
	var authoring: CourseAuthoring = null
	var result: CourseBuildResult = null
	## Set when the course could not be authored (missing path or registry); result is null then.
	var problem: String = ""
	## Counts: gates, key gates, branch gates, shrunk sectors, respawns moved back / on main fallback, areas.
	var stats: Dictionary = {}
	## Per gate in kk_index order: its route id and frozen s (main s, or the branch's linear s).
	var gate_route: PackedStringArray = PackedStringArray()
	var gate_frozen_s: PackedFloat64Array = PackedFloat64Array()
	var gate_group: PackedInt32Array = PackedInt32Array()
	## The main respawns: frozen s and kk_index (for main_fallback()).
	var main_resp_s: PackedFloat64Array = PackedFloat64Array()
	var main_resp_index: PackedInt32Array = PackedInt32Array()
	## Gates moved to their main fallback because the native loader refused their own respawn (see build_course).
	var native_repairs: PackedStringArray = PackedStringArray()


## The main respawn (kk_index) a gate at frozen s [param gate_s] falls back to: the one with the largest s <= gate_s -
## COURSE_RESPAWN_BACK_M other than the line gate's (which sits behind the line); the line gate's when there is none.
static func main_fallback(main_resp_s: PackedFloat64Array, main_resp_index: PackedInt32Array, gate_s: float) -> int:
	var best: int = -1
	var best_s: float = -INF
	var top: int = -1
	for k in main_resp_s.size():
		var rs: float = main_resp_s[k]
		if rs <= gate_s - COURSE_RESPAWN_BACK_M and rs > best_s and main_resp_index[k] != 0:
			best = main_resp_index[k]
			best_s = rs
		if top < 0 or main_resp_index[k] == 0:
			top = main_resp_index[k]
	return best if best >= 0 else top


## One planned gate (course_authoring internals).
class GateSpec:
	extends RefCounted
	var bp: BakePath = null
	var along: float = 0.0
	var s: float = 0.0
	var key: bool = false
	var group: int = 0
	var index: int = 0
	var half_w: float = 0.0
	var pose: Transform3D = Transform3D.IDENTITY
	var next: PackedInt32Array = PackedInt32Array()


## The tolerance file holding the legacy waivers (also read by tools/course_equivalence.gd).
const WAIVER_PATH: String = "res://tools/parity/course_equivalence.json"


## The legacy first_corner waiver of [param track_id] in metres (core-rebuild story 034, coordinator decision 2026-12-05, for
## owner review), or -1.0 when the track is not listed. Listed tracks are the frozen legacy ones only.
static func legacy_first_corner_min_m(track_id: String) -> float:
	var waivers: Variant = load_doc(WAIVER_PATH).get("legacy_waivers", {})
	if not (waivers is Dictionary):
		return -1.0
	var per_track: Variant = (waivers as Dictionary).get("first_corner_min_m", {})
	if not (per_track is Dictionary) or not (per_track as Dictionary).has(track_id):
		return -1.0
	return float((per_track as Dictionary)[track_id])


## The shipped CourseBuildSettings, or (for a listed legacy track) a copy with its waived first_corner_min_m. Null when the
## shipped resource does not load. The shipped default (60 m) is never changed.
static func legacy_settings(track_id: String) -> CourseBuildSettings:
	var shipped: CourseBuildSettings = load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings
	var waived: float = legacy_first_corner_min_m(track_id)
	if shipped == null or waived < 0.0:
		return shipped
	var copy: CourseBuildSettings = shipped.duplicate() as CourseBuildSettings
	copy.first_corner_min_m = waived
	return copy


## Key, in the tolerance file's legacy_waivers, of the per-track checkpoint override (owner decision D14, story 034).
const CHECKPOINT_OVERRIDE_KEY: String = "checkpoint_s_override"
## A row's "frozen" s must equal the extractor's checkpoint_s within this (m): the row was measured on that data, so
## re-extracted checkpoints refuse the row instead of being silently replaced. Float32 export rounding, not tuning.
const CHECKPOINT_FROZEN_TOL_M: float = 0.001


## What checkpoint_doc() made: the doc the course half authors from, the overridden indices, or a refusal.
class CheckpointDoc:
	extends RefCounted
	## [param doc] itself when the track has no row; else a shallow copy with checkpoint_s replaced. Empty on a refusal.
	var doc: Dictionary = {}
	## The checkpoint indices the row replaced (ascending); empty when none.
	var applied: PackedInt32Array = PackedInt32Array()
	## Non-empty when the override table is malformed or its row does not fit the doc: the course must not be built.
	var problem: String = ""


## The doc the course half authors [param track_id] from (owner decision D14, core-rebuild story 034, 2026-12-11): the
## extractor's [param doc] with the track's row of [param waivers] (the tolerance file's legacy_waivers) under
## CHECKPOINT_OVERRIDE_KEY applied to checkpoint_s. The override moves only where a key gate is authored; the frozen
## track, its golden s and the JSON on disk are unchanged. A row is {"set": {index: s}, "frozen": {index: s}, "reason",
## "decision"}. The whole table is checked on every call, so a bad row refuses every build loudly: a key that is not a
## frozen legacy track (DEFAULT_TRACKS), an empty reason, an empty or non-integer or non-numeric "set", a "frozen" without
## the same indices. For [param track_id]'s row also: every index in range, its "frozen" s equal to the doc's within
## CHECKPOINT_FROZEN_TOL_M, and the new checkpoints strictly ascending inside (0, main_length). A track with no row (a
## fixture's empty id, Castle) gets [param doc] back unchanged.
static func checkpoint_doc(doc: Dictionary, track_id: String, waivers: Dictionary) -> CheckpointDoc:
	var out: CheckpointDoc = CheckpointDoc.new()
	var table_v: Variant = waivers.get(CHECKPOINT_OVERRIDE_KEY, {})
	if not (table_v is Dictionary):
		out.problem = "legacy_waivers.%s is not an object" % CHECKPOINT_OVERRIDE_KEY
		return out
	var table: Dictionary = table_v
	var rows: Dictionary = {}
	for key: String in table.keys():
		if key.begins_with("_"):
			continue
		var why: String = _checkpoint_row_problem(key, table[key])
		if not why.is_empty():
			out.problem = "legacy_waivers.%s.%s: %s" % [CHECKPOINT_OVERRIDE_KEY, key, why]
			return out
		rows[key] = table[key]
	if not rows.has(track_id):
		out.doc = doc
		return out
	var cps: Array = (doc.get("checkpoint_s", []) as Array).duplicate()
	var set_rows: Dictionary = rows[track_id]["set"]
	var frozen: Dictionary = rows[track_id]["frozen"]
	var where: String = "legacy_waivers.%s.%s" % [CHECKPOINT_OVERRIDE_KEY, track_id]
	var indices: Array = set_rows.keys().map(func(k: String) -> int: return int(k))
	indices.sort()
	for k: int in indices:
		if k < 0 or k >= cps.size():
			out.problem = "%s: index %d out of range (%d checkpoints)" % [where, k, cps.size()]
			return out
		if absf(float(frozen[str(k)]) - float(cps[k])) > CHECKPOINT_FROZEN_TOL_M:
			out.problem = "%s: frozen s %.4f of index %d is not the extracted checkpoint %.4f" % [where, float(frozen[str(k)]), k,
					float(cps[k])]
			return out
		cps[k] = float(set_rows[str(k)])
		out.applied.append(k)
	var lap: float = float(doc.get("main_length", 0.0))
	for k in cps.size():
		var s: float = float(cps[k])
		if s <= 0.0 or s >= lap or (k > 0 and s <= float(cps[k - 1])):
			out.problem = "%s: checkpoints not strictly ascending inside (0, %.3f) at index %d after the override: %s" % [where, lap,
					k, cps]
			out.applied = PackedInt32Array()
			return out
	out.doc = doc.duplicate()
	out.doc["checkpoint_s"] = cps
	return out


## Why the override row [param row] of [param track_id] is malformed (checkpoint_doc), or "".
static func _checkpoint_row_problem(track_id: String, row: Variant) -> String:
	if not DEFAULT_TRACKS.has(track_id):
		return "not a frozen legacy track (%s)" % [DEFAULT_TRACKS]
	if not (row is Dictionary):
		return "the row is not an object"
	var r: Dictionary = row
	if not (r.get("reason", null) is String) or str(r["reason"]).strip_edges().is_empty():
		return "no reason"
	var set_v: Variant = r.get("set", null)
	var frozen_v: Variant = r.get("frozen", null)
	if not (set_v is Dictionary) or (set_v as Dictionary).is_empty():
		return "no \"set\" entries"
	if not (frozen_v is Dictionary):
		return "no \"frozen\" object"
	var set_keys: Array = (set_v as Dictionary).keys()
	var frozen_keys: Array = (frozen_v as Dictionary).keys()
	set_keys.sort()
	frozen_keys.sort()
	if set_keys != frozen_keys:
		return "\"set\" indices %s and \"frozen\" indices %s differ" % [set_keys, frozen_keys]
	for k: String in set_keys:
		if not k.is_valid_int():
			return "index \"%s\" is not an integer" % k
		for v: Variant in [(set_v as Dictionary)[k], (frozen_v as Dictionary)[k]]:
			if not (v is float or v is int) or not is_finite(float(v)):
				return "index %s: %s is not a number" % [k, v]
	return ""


## Loads the vehicles (cart and bike) and the build settings, builds the context from [param surfaces] and the bake's
## movers, authors the course from [param doc] and [param baked] (respawns filtered against [param query]) and calls
## CourseBuilder. The caller prints build.result.lines; a FAIL or NOT_ASSESSED line means the course is not usable.
## [param settings_override] replaces the shipped CourseBuildSettings (tools/course_equivalence.gd --measure-despite only).
## [param track_id] names a frozen legacy track: when it is listed in the tolerance file's legacy_waivers, the shipped settings are
## copied with that track's first_corner_min_m (legacy_settings), and its legacy_waivers checkpoint override, if listed, is
## applied to the authored checkpoints (checkpoint_doc; owner decision D14): a bad override row sets problem and builds
## nothing. Empty for a fixture, which gets the shipped settings and the JSON's own checkpoints.
static func build_course(doc: Dictionary, baked: BakeResult, query: CollisionQuery, surfaces: SurfaceSet,
		settings_override: CourseBuildSettings = null, track_id: String = "") -> CourseBuild:
	var out: CourseBuild = CourseBuild.new()
	var config: KartPhysicsConfig = KartDataLoader.load_config()
	var vehicles: Array[VehicleStats] = []
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		var v: VehicleStats = KartDataLoader.load_vehicle(path, config)
		if v == null:
			out.problem = "vehicle %s does not load" % path
			return out
		vehicles.append(v)
	var settings: CourseBuildSettings = settings_override
	if settings == null:
		settings = legacy_settings(track_id)
	if settings == null:
		out.problem = "no CourseBuildSettings at %s" % CourseBuildSettings.CORE_PATH
		return out
	var waivers_v: Variant = load_doc(WAIVER_PATH).get("legacy_waivers", {})
	var cpd: CheckpointDoc = checkpoint_doc(doc, track_id, waivers_v if waivers_v is Dictionary else {})
	if not cpd.problem.is_empty():
		out.problem = cpd.problem
		push_error("legacy_test_bake: %s" % cpd.problem)
		return out
	var movers: Array[MoverDef] = []
	movers.assign(baked.data.movers)
	var ctx: CourseBuildContext = CourseBuildContext.make(surfaces, vehicles, movers)
	out.authoring = course_authoring(cpd.doc, baked, query, ctx, settings, out)
	if not cpd.applied.is_empty():
		out.stats["checkpoint_override"] = Array(cpd.applied)
	if out.authoring == null:
		return out
	out.result = CourseBuilder.new().build(out.authoring, query, settings, ctx)
	# The native loader re-checks the packed course (CourseRuntime.validate_packed). Where it refuses a gate's own
	# respawn as ahead of the gate (the builder's respawn_progress passed it: a builder / loader difference reported by
	# story 034), the gate takes its main fallback and the course is rebuilt.
	for _pass in COURSE_REPAIR_PASSES:
		if not out.result.ok():
			break
		var why: String = CourseRuntime.validate_packed(out.result.course.pack_native())
		var m: RegExMatch = RegEx.create_from_string("^packed key 'gate_respawn'[[]([0-9]+)[]]").search(why)
		if m == null:
			break
		var gi: int = int(m.get_string(1))
		var fb: int = main_fallback(out.main_resp_s, out.main_resp_index, out.gate_frozen_s[gi])
		if fb == out.authoring.gates[gi].respawn:
			break
		out.native_repairs.append("gate %d: %s; now respawn %d" % [gi, why, fb])
		out.authoring.gates[gi].respawn = fb
		out.result = CourseBuilder.new().build(out.authoring, query, settings, ctx)
	out.stats["native_repairs"] = out.native_repairs
	return out


## The CourseAuthoring of [param doc] (see the model above). [param query], [param ctx] and [param settings] (its
## ground cast limits) filter the respawns (null query: no ground filter). Fills [param out]'s stats and per-gate
## arrays; null with out.problem set on bad input.
static func course_authoring(doc: Dictionary, baked: BakeResult, query: CollisionQuery, ctx: CourseBuildContext,
		settings: CourseBuildSettings, out: CourseBuild) -> CourseAuthoring:
	var main: BakePath = _path_of(baked.paths, -1)
	if main == null or not main.closed:
		out.problem = "no closed main path in the JSON"
		return null
	var sep: float = float(doc.get("level_separation", 0.0))
	var lap: float = main.length
	var r_max: float = ctx.largest_kart_radius() if ctx != null else NAN
	var a: CourseAuthoring = CourseAuthoring.new()
	# Main gates in s order: vertex gates plus key gates at the checkpoints.
	var cps: Array = doc.get("checkpoint_s", [])
	var alongs: Array = [[0.0, false]]
	var last: float = 0.0
	@warning_ignore("integer_division")
	var grid_clear: float = COURSE_GRID_BEHIND_M + COURSE_GRID_ROW_M * float(CourseData.GRID_SLOTS / 2 - 1) + COURSE_GATE_MIN_GAP_M
	for i in range(1, main.points.size()):
		var at: float = main.cumulative[i]
		if at - last >= COURSE_GATE_SPACING_M and lap - at > grid_clear:
			var near_key: bool = false
			for c in cps:
				near_key = near_key or absf(float(c) - at) < COURSE_GATE_MIN_GAP_M
			if not near_key:
				alongs.append([at, false])
			last = at
	for c in cps:
		alongs.append([float(c), true])
	alongs.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
	var specs: Array[GateSpec] = []
	var main_specs: Array[GateSpec] = []
	for e in alongs:
		var g: GateSpec = _gate_spec(main, float(e[0]), sep)
		g.s = float(e[0])
		g.key = bool(e[1])
		g.group = 2 * main_specs.size()
		g.index = specs.size()
		specs.append(g)
		main_specs.append(g)
	var main_count: int = main_specs.size()
	for m in main_count:
		main_specs[m].next = PackedInt32Array([(m + 1) % main_count])
	# Branch gates.
	var key_gates: int = cps.size()
	var branch_gates: int = 0
	var dropped: int = 0
	var route_ids: Dictionary = {main: &"main"}
	for pd in doc.get("paths", []):
		var idx: int = int(pd["index"])
		if idx < 0:
			continue
		var bp: BakePath = _path_of(baked.paths, idx)
		if bp == null:
			out.problem = "path %d did not load" % idx
			return null
		route_ids[bp] = StringName(bp.id)
		var s_in: float = float(pd["s_in"])
		var s_out: float = float(pd["s_out"])
		var span: float = fposmod(s_out - s_in, lap)
		var b_alongs: Array = []
		last = 0.0
		for i in range(1, bp.points.size()):
			var at: float = bp.cumulative[i]
			if at - last >= COURSE_GATE_SPACING_M and bp.length - at >= COURSE_GATE_SPACING_M * 0.5:
				b_alongs.append([at, -1])
				last = at
		for k in cps.size():
			var rel: float = fposmod(float(cps[k]) - s_in, lap)
			if rel > 0.0 and rel < span:
				var at_k: float = rel / span * bp.length
				b_alongs = b_alongs.filter(func(e: Array) -> bool: return absf(float(e[0]) - at_k) >= COURSE_GATE_MIN_GAP_M)
				b_alongs.append([at_k, k])
		b_alongs.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
		if b_alongs.is_empty():
			continue
		var fork: int = _main_gate_at_or_before(main_specs, s_in)
		var merge: int = _main_gate_at_or_after(main_specs, s_out, lap)
		var first_index: int = specs.size()
		var prev_pose: Transform3D = main_specs[fork].pose
		var merge_pose: Transform3D = main_specs[merge].pose
		for e in b_alongs:
			var g: GateSpec = _gate_spec(bp, float(e[0]), sep)
			g.s = fposmod(s_in + float(e[0]) / bp.length * span, lap)
			var cp: int = int(e[1])
			# A plain branch gate whose centre is not between the previous gate's plane and the merge gate's plane (both
			# ways, COURSE_GATE_MIN_GAP_M clear) cannot keep the sector rule at any width: it is left out.
			if cp < 0 and not (_ahead_of(prev_pose, g.pose.origin) >= COURSE_GATE_MIN_GAP_M
					and _ahead_of(g.pose, prev_pose.origin) <= -COURSE_GATE_MIN_GAP_M
					and _ahead_of(merge_pose, g.pose.origin) <= -COURSE_GATE_MIN_GAP_M
					and _ahead_of(g.pose, merge_pose.origin) >= COURSE_GATE_MIN_GAP_M):
				dropped += 1
				continue
			prev_pose = g.pose
			if cp >= 0:
				var kg: GateSpec = _main_key_gate(main_specs, float(cps[cp]))
				g.group = kg.group
				g.key = true
				key_gates += 1
			else:
				g.group = 2 * _main_gate_at_or_before(main_specs, g.s) + 1
			g.index = specs.size()
			g.next = PackedInt32Array([g.index + 1])
			specs.append(g)
			branch_gates += 1
		if specs.size() == first_index:
			continue
		specs[specs.size() - 1].next = PackedInt32Array([main_specs[merge].index])
		var fn: PackedInt32Array = main_specs[fork].next
		fn.append(first_index)
		main_specs[fork].next = fn
	# Gate widths and the sector rule.
	var shrunk: int = _shrink_sectors(specs)
	# Routes.
	a.add_route(&"main", CourseRoute.KIND_MAIN, _main_route_points(main, doc, baked)).closed = true
	for pd in doc.get("paths", []):
		var idx: int = int(pd["index"])
		if idx < 0:
			continue
		var bp: BakePath = _path_of(baked.paths, idx)
		var r: CourseAuthoring.Route = a.add_route(StringName(bp.id), CourseRoute.KIND_BRANCH, _route_points(bp))
		r.min_speed = _branch_min_speed(doc, bp)
	# Respawns, one per gate (or the main fallback).
	var hazards: Array = doc.get("hazards", [])
	var hazard_tol: float = float(doc.get("surface_height_tolerance", sep))
	var main_resp_s: PackedFloat64Array = PackedFloat64Array()
	var main_resp_index: PackedInt32Array = PackedInt32Array()
	var moved_back: int = 0
	var rejected: PackedStringArray = PackedStringArray()
	var on_main: int = 0
	var resp_of: PackedInt32Array = PackedInt32Array()
	resp_of.resize(specs.size())
	resp_of.fill(CourseAuthoring.NONE)
	var gated: Dictionary = {}
	for k in a.routes.size():
		if a.routes[k].min_speed > 0.0:
			gated[a.routes[k].id] = true
	for pass_main in [true, false]:
		for g in specs:
			if (g.bp == main) != pass_main:
				continue
			if not pass_main and gated.has(route_ids[g.bp]):
				continue
			var back: float = COURSE_RESPAWN_BACK_M
			while back <= COURSE_RESPAWN_MAX_BACK_M and resp_of[g.index] == CourseAuthoring.NONE:
				var at: float = g.along - back
				if g.bp == main:
					at = fposmod(at, lap) if g.index == 0 else maxf(at, COURSE_RESPAWN_MIN_S)
				elif at < 0.0:
					break
				var why: String = ""
				var st_at: Vector2 = g.bp.seg_t_at(at)
				var lat_max: float = g.bp.lx(g.bp.half[int(st_at.x)], g.bp.half[g.bp.nxt(int(st_at.x))], st_at.y) - r_max
				var lats: PackedFloat64Array = PackedFloat64Array([0.0])
				var step_lat: float = COURSE_RESPAWN_LAT_STEP_M
				while step_lat <= lat_max:
					lats.append_array([step_lat, -step_lat])
					step_lat += COURSE_RESPAWN_LAT_STEP_M
				for lat in lats:
					var pose: Transform3D = _frame(g.bp, at, lat, 0.0)
					why = _respawn_clear(query, ctx, settings, hazards, hazard_tol, r_max, pose)
					if why.is_empty():
						a.add_respawn(pose, g.index)
						resp_of[g.index] = g.index
						if g.bp == main:
							main_resp_s.append(at)
							main_resp_index.append(g.index)
						if back > COURSE_RESPAWN_BACK_M or lat != 0.0:
							moved_back += 1
						break
				if resp_of[g.index] == CourseAuthoring.NONE and back + COURSE_RESPAWN_STEP_M > COURSE_RESPAWN_MAX_BACK_M 						and rejected.size() < COURSE_REJECTS_LISTED:
					rejected.append("gate %d (%s s %.1f): %s" % [g.index, route_ids[g.bp], g.s, why])
				back += COURSE_RESPAWN_STEP_M
	for g in specs:
		if resp_of[g.index] != CourseAuthoring.NONE:
			continue
		resp_of[g.index] = main_fallback(main_resp_s, main_resp_index, g.s)
		on_main += 1
	out.main_resp_s = main_resp_s
	out.main_resp_index = main_resp_index
	for g in specs:
		a.add_gate(g.pose, g.index, g.group, g.half_w * 2.0, sep, g.next, g.key, resp_of[g.index])
		out.gate_route.append(String(route_ids[g.bp]))
		out.gate_frozen_s.append(g.s)
		out.gate_group.append(g.group)
	# Grid.
	for slot in CourseData.GRID_SLOTS:
		@warning_ignore("integer_division")
		var at_g: float = lap - COURSE_GRID_BEHIND_M - float(slot / 2) * COURSE_GRID_ROW_M
		var lat: float = COURSE_GRID_LATERAL_M if slot % 2 == 0 else -COURSE_GRID_LATERAL_M
		var gp: CourseAuthoring.GridPose = CourseAuthoring.GridPose.new()
		gp.slot = slot
		gp.pose = _frame(main, at_g, lat, 0.0)
		a.grid.append(gp)
	# Areas: rectangular hazards.
	var areas: int = 0
	for h in hazards:
		var poly: Array = h.get("polygon", [])
		if poly.size() != 8:
			continue
		var area: CourseAuthoring.Area = _hazard_box(h)
		if area != null:
			a.areas.append(area)
			areas += 1
	out.stats = {"gates": specs.size(), "main_gates": main_count, "branch_gates": branch_gates, "key_gates": key_gates,
			"shrunk_sectors": shrunk, "branch_gates_left_out": dropped, "respawns": a.respawns.size(), "respawns_moved_back": moved_back,
			"gates_on_main_respawn": on_main, "respawn_rejections": rejected, "areas": areas, "min_half_width": _min_half(specs)}
	return a


## A gate at [param along] on [param bp]: the frozen frame there, origin COURSE_GATE_DROP_M under the centre line,
## half width the frozen reach + COURSE_GATE_MARGIN_M (see the model).
static func _gate_spec(bp: BakePath, along: float, sep: float) -> GateSpec:
	var g: GateSpec = GateSpec.new()
	g.bp = bp
	g.along = along
	g.pose = _frame(bp, along, 0.0, -COURSE_GATE_DROP_M)
	var st: Vector2 = bp.seg_t_at(along)
	var seg: int = int(st.x)
	g.half_w = bp.reach(seg, st.y) + COURSE_GATE_MARGIN_M
	assert(sep > 0.0)
	return g


## The frozen frame at [param along] on [param bp]: origin [param lat] m to the right (frozen +normal side) on the
## frozen surface (plus [param lift]), basis x = right, y = up, -z = travel along the mitre-lerped normal.
static func _frame(bp: BakePath, along: float, lat: float, lift: float) -> Transform3D:
	var st: Vector2 = bp.seg_t_at(along)
	var seg: int = int(st.x)
	var n: Vector2 = bp.normal(seg, st.y).normalized()
	var right: Vector3 = Vector3(n.x, 0.0, n.y)
	var fwd: Vector3 = Vector3(n.y, 0.0, -n.x)
	var c: Vector2 = bp.center(seg, st.y) + n * lat
	var y: float = bp.height(seg, st.y, lat) + lift
	return Transform3D(Basis(right, Vector3.UP, -fwd), Vector3(c.x, y, c.y))


## A respawn pose on [param bp]'s centre line at [param along].
static func _respawn_pose(bp: BakePath, along: float) -> Transform3D:
	return _frame(bp, along, 0.0, 0.0)


## How far [param p] lies in front of the plane of [param pose] (along its travel axis, -basis.z).
static func _ahead_of(pose: Transform3D, p: Vector3) -> float:
	return (p - pose.origin).dot(-pose.basis.z.normalized())


## The main route's points: the main centre line with every branch's first and last point inserted as a vertex (or
## replacing a vertex within COURSE_SNAP_M), so the builder's fork / merge search finds main at exactly 0 m there and
## main (route 0) wins the tie with a branch sharing the mouth (Dungeon hall_left / hall_right; else their parents
## form a cycle).
static func _main_route_points(main: BakePath, doc: Dictionary, baked: BakeResult) -> PackedVector3Array:
	var pts: PackedVector3Array = _route_points(main)
	var alongs: PackedFloat64Array = PackedFloat64Array()
	for i in main.points.size():
		alongs.append(main.cumulative[i])
	for pd in doc.get("paths", []):
		var bp: BakePath = _path_of(baked.paths, int(pd["index"]))
		if bp == null or bp.closed:
			continue
		var ends: Array = [[float(pd["s_in"]), 0], [float(pd["s_out"]), bp.points.size() - 1]]
		for e in ends:
			var at: float = fposmod(float(e[0]), main.length)
			var k: int = int(e[1])
			var v: Vector3 = Vector3(bp.points[k].x, bp.y[k], bp.points[k].y)
			var j: int = alongs.bsearch(at)
			if j < alongs.size() and absf(alongs[j] - at) <= COURSE_SNAP_M:
				pts[j] = v
			elif j > 0 and absf(alongs[j - 1] - at) <= COURSE_SNAP_M:
				pts[j - 1] = v
			else:
				pts.insert(j, v)
				alongs.insert(j, at)
	return pts


## The 3D centre points of [param bp] (frozen centre heights).
static func _route_points(bp: BakePath) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for i in bp.points.size():
		out.append(Vector3(bp.points[i].x, bp.y[i], bp.points[i].y))
	return out


## The largest min_cross_speed of a speed-gated hazard polygon holding a point of [param bp]; 0 when none.
static func _branch_min_speed(doc: Dictionary, bp: BakePath) -> float:
	var out: float = 0.0
	for h in doc.get("hazards", []):
		var v: float = float(h.get("min_cross_speed", 0.0))
		if not (v > 0.0):
			continue
		var poly: PackedVector2Array = _v2s(h["polygon"])
		for p in bp.points:
			if Geometry2D.is_point_in_polygon(p, poly):
				out = maxf(out, v)
				break
	return out


## Index (in main_specs) of the last main gate with s <= [param s] (gate 0 when none).
static func _main_gate_at_or_before(main_specs: Array[GateSpec], s: float) -> int:
	var best: int = 0
	for m in main_specs.size():
		if main_specs[m].s <= s:
			best = m
	return best


## Index (in main_specs) of the first main gate with s >= [param s], wrapping to gate 0.
static func _main_gate_at_or_after(main_specs: Array[GateSpec], s: float, lap: float) -> int:
	for m in main_specs.size():
		if main_specs[m].s >= s:
			return m
	assert(lap > 0.0)
	return 0


## The main key gate at checkpoint [param cp].
static func _main_key_gate(main_specs: Array[GateSpec], cp: float) -> GateSpec:
	for g in main_specs:
		if g.key and absf(g.s - cp) < COURSE_GATE_MIN_GAP_M:
			return g
	return main_specs[0]


## Shrinks both gates of every link that breaks the gate sector rule (builder rule, tolerance 0) by COURSE_GATE_SHRINK
## until none does or COURSE_GATE_SHRINK_PASSES; returns how many shrinks were made.
static func _shrink_sectors(specs: Array[GateSpec]) -> int:
	var shrinks: int = 0
	for _pass in COURSE_GATE_SHRINK_PASSES:
		var any: bool = false
		for g in specs:
			for b in g.next:
				var h: GateSpec = specs[b]
				if not _sector_ok(g, h):
					g.half_w *= COURSE_GATE_SHRINK
					h.half_w *= COURSE_GATE_SHRINK
					shrinks += 1
					any = true
		if not any:
			break
	return shrinks


## The builder's gate sector rule on the lateral corners (both gates are vertical with +Y up, so heights cancel).
static func _sector_ok(a: GateSpec, b: GateSpec) -> bool:
	var fa: Vector3 = -a.pose.basis.z
	var fb: Vector3 = -b.pose.basis.z
	for side in [-1.0, 1.0]:
		var cb: Vector3 = b.pose.origin + b.pose.basis.x * b.half_w * side
		if (cb - a.pose.origin).dot(fa) < 0.0:
			return false
		var ca: Vector3 = a.pose.origin + a.pose.basis.x * a.half_w * side
		if (ca - b.pose.origin).dot(fb) > 0.0:
			return false
	return true


static func _min_half(specs: Array[GateSpec]) -> float:
	var out: float = INF
	for g in specs:
		out = minf(out, g.half_w)
	return out


## The builder's respawn rules, applied before authoring: footprint (origin and four points r_max away) on neutral
## ground and on no pad or ramp; not within r_max of a hazard polygon whose surface height is within [param level_tol]
## (the frozen surface_height_tolerance) of it; outside every mover's swept volume.
## The casts use the builder's ground_cast_up_m / ground_cast_down_m. With no query, context or settings, only the
## hazard test runs.
static func _respawn_clear(query: CollisionQuery, ctx: CourseBuildContext, settings: CourseBuildSettings, hazards: Array,
		level_tol: float, r_max: float, pose: Transform3D) -> String:
	var p: Vector3 = pose.origin
	var r: float = r_max if is_finite(r_max) else 0.0
	for h in hazards:
		var sh: float = float(h.get("surface_height", 0.0))
		if absf(p.y - sh) > level_tol:
			continue
		var poly: PackedVector2Array = _v2s(h["polygon"])
		var q: Vector2 = Vector2(p.x, p.z)
		if Geometry2D.is_point_in_polygon(q, poly):
			return "inside a %s polygon" % h.get("kind", "hazard")
		for i in poly.size():
			var c: Vector2 = Geometry2D.get_closest_point_to_segment(q, poly[i], poly[(i + 1) % poly.size()])
			if c.distance_to(q) <= r:
				return "within %.2f m of a %s polygon" % [r, h.get("kind", "hazard")]
	if ctx == null or query == null or settings == null:
		return ""
	for m in ctx.movers:
		if m.sweeps_point(p, r):
			return "in mover %d's swept volume" % m.id
	var cursor: QueryCursor = QueryCursor.new()
	var hit: GroundHit = GroundHit.new()
	var right: Vector3 = pose.basis.x.normalized() * r
	var fwd: Vector3 = -pose.basis.z.normalized() * r
	for q3 in [p, p + right, p - right, p + fwd, p - fwd]:
		if not _cast_static(query, cursor, q3 + Vector3.UP * settings.ground_cast_up_m,
				settings.ground_cast_up_m + settings.ground_cast_down_m, hit):
			return "no ground under %s" % q3
		var t: SurfaceType = null
		for st in ctx.surfaces.types:
			if st != null and st.id == hit.surface_id:
				t = st
				break
		if t == null or not t.neutral or t.kind == CourseBuilder.KIND_BOOST_PAD or t.kind == CourseBuilder.KIND_TRICK_RAMP:
			return "on surface %d (%s) at %s" % [hit.surface_id, t.kind if t != null else &"unknown", q3]
	return ""


## A down cast from [param from] over [param length] m that steps past solid-mover hits (the builder's _ground).
static func _cast_static(query: CollisionQuery, cursor: QueryCursor, from: Vector3, length: float, hit: GroundHit) -> bool:
	var at: Vector3 = from
	var remaining: float = length
	for _k in COURSE_MOVER_SKIPS:
		if not query.cast_ground(cursor, at, Vector3.DOWN, remaining, 0.0, hit):
			return false
		if hit.collider_id == 0:
			return true
		var used: float = at.y - hit.point.y + COURSE_SKIP_EPS
		at = hit.point + Vector3.DOWN * COURSE_SKIP_EPS
		remaining -= used
		if remaining <= 0.0:
			return false
	return false


## A BOX hazard area from a 4-vertex hazard polygon (its first edge = the box's x axis), or null when degenerate.
static func _hazard_box(h: Dictionary) -> CourseAuthoring.Area:
	var poly: PackedVector2Array = _v2s(h["polygon"])
	var e0: Vector2 = poly[1] - poly[0]
	var e1: Vector2 = poly[3] - poly[0]
	if e0.length() <= AREA_EPS or e1.length() <= AREA_EPS:
		return null
	var c: Vector2 = (poly[0] + poly[1] + poly[2] + poly[3]) * 0.25
	var x: Vector3 = Vector3(e0.x, 0.0, e0.y).normalized()
	var z: Vector3 = x.cross(Vector3.UP)
	var area: CourseAuthoring.Area = CourseAuthoring.Area.new()
	area.shape = CourseAuthoring.AREA_SHAPE_BOX
	area.pose = Transform3D(Basis(x, Vector3.UP, z), Vector3(c.x, float(h.get("surface_height", 0.0)), c.y))
	area.half_extents = Vector3(e0.length() * 0.5, COURSE_HAZARD_HALF_HEIGHT_M, absf(e1.dot(Vector2(z.x, z.z))) * 0.5)
	var speed: float = float(h.get("min_cross_speed", 0.0))
	area.kind = &"hazard_speed_gated" if speed > 0.0 else &"hazard_static"
	area.param = speed
	return area
