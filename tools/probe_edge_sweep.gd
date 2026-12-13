extends SceneTree
## Run-time ground probe sweep on shared deck edges (core-rebuild story 070, AC1; ADR-0005 s5 I16 v3.4, ADR-0003 s5).
## MEASUREMENT TOOL: it casts `CollisionQuery.cast_ground` exactly as `KartBody::cast_rays` does (origin `probe_lift`
## above each ground probe point along `up`, direction `-up`, `probe_lift + air_takeoff_gap + ride_snap_margin` long) and
## compares each single ray with the five-cast reference of ADR-0005 I16 (the highest of the centre cast and four casts
## `TrackImportLimits.i16_cast_offset_m` off in +x, -x, +z, -z). It changes no game file and is never called from src/.
## Observations only: it prints counts and positions, never a verdict.
##
## A probe MISSES when the reference finds ground and the single ray gets no hit, or a hit more than `max_step_up` (the
## smallest vehicle probe_lift, track_checks_bake.gd max_step_up) below the reference's highest hit. A probe where the
## reference finds no ground either is counted as NO_GROUND (off the deck), not as a miss.
##
## Positions (all deterministic, no random numbers): every sample of every route of the track's CourseData (plus SUBSTEPS - 1
## points between samples), LATERALS across the road, the heading along the route, up = +Y, both vehicles' probe points.
## Every miss names the ground triangles under it and their shared edge; each distinct miss edge then gets a GRID_HALF ulp
## grid of float32 neighbours (the same cast). On Castle Circuit the known I16 point (story 042 LP11, main sample 971) is
## cast as the builder casts it and as the kart casts it, with the story 042 41 x 41 ulp grid.
##
## Run (one process; the package must be built: tools/track_build.sh castle_circuit):
##   godot --headless --path . -s res://tools/probe_edge_sweep.gd -- --out=PATH.txt [--tracks=castle_circuit,dungeon_depths,test_track]
## Output lines: SWEEP (per track counts), MISS (each miss), WORST, EDGE_GRID, KNOWN (Castle), END.
## The pure functions (probe_origins, classify, sweep_routes, diff_probes, diff_rays, percentile) are the tested surface
## (tests/unit/collision/ground_probe_edge_miss_test.gd); `query` is duck-typed (any object with cast_ground).

const _Bake = preload("res://tools/legacy_test_bake.gd")
const _BakeChecks = preload("res://src/pipeline/track_checks_bake.gd")
const _Loader = preload("res://src/pipeline/track_loader.gd")
const _Limits = preload("res://src/pipeline/track_import_limits.gd")

## The I16 sample 971 of Castle's main route (story 042 revise diagnosis crack_run.txt, bytes 1a38a1c125d6b94093e19b42).
const KNOWN_CASTLE_P: Vector3 = Vector3(-20.1523933, 5.8073907, 77.9405746)
## Lateral offsets (m) across the road from the route centre line, left to right of the heading.
const LATERALS: PackedFloat64Array = [-3.0, -1.5, 0.0, 1.5, 3.0]
## Points per route span (1 = samples only).
const SUBSTEPS: int = 2
## Half size of the ulp grid around each distinct miss edge (2 * GRID_HALF + 1 points a side).
const GRID_HALF: int = 10
## Largest number of distinct miss edges that get a grid (the first ones in sweep order).
const GRID_EDGES_MAX: int = 64
## Half size of the story 042 grid around the known point (41 x 41).
const KNOWN_GRID_HALF: int = 20
## Spatial index cell (m) of the ground triangles (XZ).
const CELL: float = 4.0
## Static ground only: the time passed to cast_ground (no movers on the swept tracks' ground layer matter here).
const CAST_T: float = 0.0
## Classify results.
const AGREE: int = 0
const MISS: int = 1
const NO_GROUND: int = 2
const DEFAULT_TRACKS: PackedStringArray = ["castle_circuit", "dungeon_depths", "test_track"]


## One vehicle's probe geometry: {"name", "points" (PackedVector3Array, body space), "lift", "max_dist"}.
static func vehicle_spec(vname: String, stats: VehicleStats) -> Dictionary:
	return {"name": vname, "points": stats.ground_probe_points, "lift": float(stats.probe_lift),
			"max_dist": float(stats.probe_lift + stats.air_takeoff_gap + stats.ride_snap_margin)}


## The cast origins of [param spec]'s probes for a kart at [param pos] with [param heading] and [param up], as
## KartBody::cast_rays computes them: point = pos + pose * probe_point, origin = point + up * probe_lift.
static func probe_origins(pos: Vector3, heading: Vector3, up: Vector3, spec: Dictionary) -> PackedVector3Array:
	var pose := Basis(up.cross(-heading), up, -heading)
	var out := PackedVector3Array()
	var lift: float = spec["lift"]
	for p: Vector3 in spec["points"]:
		out.append(pos + pose * p + up * lift)
	return out


## One cast at pose time [param t]; returns the hit height along [param up] or NAN on no hit.
static func cast_height(query: Object, cursor: QueryCursor, hit: GroundHit, origin: Vector3, dir: Vector3, max_dist: float, up: Vector3, t: float = CAST_T) -> float:
	if query.cast_ground(cursor, origin, dir, max_dist, t, hit):
		return float(hit.point.dot(up))
	return NAN


## [single height, reference top height, kind (AGREE / MISS / NO_GROUND)] at [param origin]. The reference is the
## highest of five casts: the centre and [param off] along +x, -x, +z, -z (ADR-0005 I16; the centre is the single ray).
## [param t]: the pose time of the casts (the driven recorder passes the tick's; movers only).
static func classify(query: Object, cursor: QueryCursor, hit: GroundHit, origin: Vector3, dir: Vector3, max_dist: float, off: float, step: float, t: float = CAST_T) -> PackedFloat64Array:
	var up: Vector3 = -dir
	var single: float = cast_height(query, cursor, hit, origin, dir, max_dist, up, t)
	var top: float = single
	for o: Vector3 in [Vector3(off, 0, 0), Vector3(-off, 0, 0), Vector3(0, 0, off), Vector3(0, 0, -off)]:
		var h: float = cast_height(query, cursor, hit, origin + o, dir, max_dist, up, t)
		if not is_nan(h) and (is_nan(top) or h > top):
			top = h
	var kind: int = AGREE
	if is_nan(top):
		kind = NO_GROUND
	elif is_nan(single) or single < top - step:
		kind = MISS
	return PackedFloat64Array([single, top, kind])


## Sweeps [param routes] (Array of PackedVector3Array; closed routes wrap) with [param specs]. Returns {"casts",
## "misses" (Array of Dictionary: route, sample, sub, lateral, vehicle, probe, origin, single, top), "no_ground"}.
static func sweep_routes(query: Object, routes: Array, closed: Array, specs: Array, off: float, step: float) -> Dictionary:
	var cursor := QueryCursor.new()
	var hit := GroundHit.new()
	var casts: int = 0
	var no_ground: int = 0
	var misses: Array = []
	for r in routes.size():
		var pos: PackedVector3Array = routes[r]
		var n: int = pos.size()
		var spans: int = n if bool(closed[r]) else n - 1
		for i in spans:
			var a: Vector3 = pos[i]
			var b: Vector3 = pos[(i + 1) % n]
			var t3: Vector3 = Vector3(b.x - a.x, 0.0, b.z - a.z)
			if t3.length_squared() < 1e-12:
				continue
			var heading: Vector3 = t3.normalized()
			var side: Vector3 = heading.cross(Vector3.UP)
			for k in SUBSTEPS:
				var c: Vector3 = a.lerp(b, float(k) / SUBSTEPS)
				for lat in LATERALS:
					var at: Vector3 = c + side * lat
					for spec: Dictionary in specs:
						var origins: PackedVector3Array = probe_origins(at, heading, Vector3.UP, spec)
						for p in origins.size():
							var res: PackedFloat64Array = classify(query, cursor, hit, origins[p], Vector3.DOWN, spec["max_dist"], off, step)
							casts += 1
							if int(res[2]) == NO_GROUND:
								no_ground += 1
							elif int(res[2]) == MISS:
								misses.append({"route": r, "sample": i, "sub": k, "lateral": lat, "vehicle": spec["name"], "probe": p,
										"origin": origins[p], "single": res[0], "top": res[1], "max_dist": spec["max_dist"]})
	return {"casts": casts, "misses": misses, "no_ground": no_ground}


## Driven-tick check (AC2 recorder): compares each probe's single ray with the reference at the origins the kart cast
## this tick and appends one Dictionary per MISS to [param out] (tick, slot, probe, origin, single, top).
static func diff_probes(query: Object, cursor: QueryCursor, hit: GroundHit, tick: int, slot: int, origins: PackedVector3Array, dir: Vector3, max_dist: float, off: float, step: float, out: Array) -> void:
	for p in origins.size():
		var res: PackedFloat64Array = classify(query, cursor, hit, origins[p], dir, max_dist, off, step)
		if int(res[2]) == MISS:
			out.append({"tick": tick, "slot": slot, "probe": p, "origin": origins[p], "single": res[0], "top": res[1]})


## Driven-tick check on the rays the kart itself cast (AC2). [param rays] is one ray record of the RaceSim probe-ray test seam
## (keys origins, dir, max_dist, t, hit, valid, points; the caller under tests/ reads it: tools/ never names a debug seam).
## For each probe it casts the five-cast reference at the kart's exact origin, direction, length and pose time and compares
## the kart's OWN result (a hit with a usable surface, as KartBody::measure_contact reads it) with it. It appends one
## Dictionary per probe that differs to [param out] (tick, slot, probe, kind, origin, kart, recast, top):
## - "MISS": the reference finds ground and the kart's ray has no usable hit, or one more than [param step] below (AC1 rule);
## - "DIFF": both hit and the kart's is more than [param diff_eps] below the reference (a smaller height change);
## - "RECAST": re-casting the kart's ray here gives another raw result than the kart got (the origin is not exact).
## A probe can give two entries (MISS or DIFF, and RECAST). Returns the probes checked.
static func diff_rays(query: Object, cursor: QueryCursor, hit: GroundHit, tick: int, slot: int, rays: Dictionary, off: float, step: float, diff_eps: float, out: Array) -> int:
	var origins: PackedVector3Array = rays["origins"]
	var dir: Vector3 = rays["dir"]
	var up: Vector3 = -dir
	var max_dist: float = rays["max_dist"]
	var t: float = rays["t"]
	var raw: PackedByteArray = rays["hit"]
	var valid: PackedByteArray = rays["valid"]
	var points: PackedVector3Array = rays["points"]
	# ADR-0003 v7: the hit point the kart uses (a retry's after a first-ray miss); a record without it is a pre-v7 one.
	var used: PackedVector3Array = rays.get("used", PackedVector3Array())
	for p in origins.size():
		var res: PackedFloat64Array = classify(query, cursor, hit, origins[p], dir, max_dist, off, step, t)
		var raw_h: float = float(points[p].dot(up)) if raw[p] != 0 else NAN
		var kart: float = NAN
		if valid[p] != 0:
			kart = float(used[p].dot(up)) if p < used.size() else raw_h
		var recast: float = res[0]
		var top: float = res[1]
		var entry: Dictionary = {"tick": tick, "slot": slot, "probe": p, "origin": origins[p], "kart": kart, "recast": recast, "top": top}
		if not is_nan(top):
			if is_nan(kart) or kart < top - step:
				var m: Dictionary = entry.duplicate()
				m["kind"] = "MISS"
				out.append(m)
			elif top - kart > diff_eps:
				var d: Dictionary = entry.duplicate()
				d["kind"] = "DIFF"
				out.append(d)
		if is_nan(raw_h) != is_nan(recast) or (not is_nan(raw_h) and raw_h != recast):
			var r: Dictionary = entry.duplicate()
			r["kind"] = "RECAST"
			out.append(r)
	return origins.size()


## The [param q] quantile (nearest rank) of [param v]; 0 for an empty array.
static func percentile(v: PackedInt64Array, q: float) -> int:
	if v.is_empty():
		return 0
	var s: PackedInt64Array = v.duplicate()
	s.sort()
	return s[clampi(int(ceil(q * s.size())) - 1, 0, s.size() - 1)]


## One float32 step (unit in the last place) at [param x].
static func ulp32(x: float) -> float:
	var a: float = absf(x)
	if a < 1.1754944e-38:
		return 1.4e-45
	var e: int = int(floor(log(a) / log(2.0)))
	if pow(2.0, e) > a:
		e -= 1
	elif pow(2.0, e + 1) <= a:
		e += 1
	return pow(2.0, e - 23)


static func fmt(v: Vector3) -> String:
	return "(%.7f, %.7f, %.7f)" % [v.x, v.y, v.z]


static func fmt_h(h: float) -> String:
	return "nohit" if is_nan(h) else "%.5f" % h


## XZ spatial index of the ground triangles: Dictionary Vector2i -> Array of triangle indices.
static func tri_index(faces: PackedVector3Array) -> Dictionary:
	var idx: Dictionary = {}
	for t in faces.size() / 3:
		var a: Vector3 = faces[3 * t]
		var b: Vector3 = faces[3 * t + 1]
		var c: Vector3 = faces[3 * t + 2]
		var x0: int = floori(minf(a.x, minf(b.x, c.x)) / CELL)
		var x1: int = floori(maxf(a.x, maxf(b.x, c.x)) / CELL)
		var z0: int = floori(minf(a.z, minf(b.z, c.z)) / CELL)
		var z1: int = floori(maxf(a.z, maxf(b.z, c.z)) / CELL)
		for x in range(x0, x1 + 1):
			for z in range(z0, z1 + 1):
				var key := Vector2i(x, z)
				if not idx.has(key):
					idx[key] = []
				idx[key].append(t)
	return idx


## Ground triangles whose XZ projection holds [param p] (barycentric >= -1e-4) with a plane within 1 m of [param y].
static func tris_at(faces: PackedVector3Array, idx: Dictionary, p: Vector3, y: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for t in idx.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), []):
		var a: Vector3 = faces[3 * t]
		var b: Vector3 = faces[3 * t + 1]
		var c: Vector3 = faces[3 * t + 2]
		var d: float = (float(b.z) - c.z) * (float(a.x) - c.x) + (float(c.x) - b.x) * (float(a.z) - c.z)
		if absf(d) < 1e-12:
			continue
		var l0: float = ((float(b.z) - c.z) * (float(p.x) - c.x) + (float(c.x) - b.x) * (float(p.z) - c.z)) / d
		var l1: float = ((float(c.z) - a.z) * (float(p.x) - c.x) + (float(a.x) - c.x) * (float(p.z) - c.z)) / d
		var l2: float = 1.0 - l0 - l1
		if l0 < -1e-4 or l1 < -1e-4 or l2 < -1e-4:
			continue
		var py: float = l0 * a.y + l1 * b.y + l2 * c.y
		if is_nan(y) or absf(py - y) <= 1.0:
			out.append(t)
	return out


## The vertices shared bit for bit by triangles [param t0] and [param t1] (a welded edge has two).
static func shared_vertices(faces: PackedVector3Array, t0: int, t1: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in 3:
		for j in 3:
			if faces[3 * t0 + i] == faces[3 * t1 + j]:
				out.append(faces[3 * t0 + i])
	return out


var _lines: PackedStringArray = PackedStringArray()


func _say(s: String) -> void:
	_lines.append(s)
	print(s)


func _initialize() -> void:
	var out_path: String = ""
	var tracks: PackedStringArray = DEFAULT_TRACKS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_path = a.substr(6)
		elif a.begins_with("--tracks="):
			tracks = a.substr(9).split(",")
	var limits: _Limits = load(_Limits.CORE_PATH) as _Limits
	var off: float = limits.i16_cast_offset_m
	var specs: Array = [vehicle_spec("war_bike", KartDataLoader.load_vehicle(KartDataLoader.BIKE_PATH)),
			vehicle_spec("armored_cart", KartDataLoader.load_vehicle(KartDataLoader.CART_PATH))]
	var step: float = minf(specs[0]["lift"], specs[1]["lift"])
	_say("INFO tool=probe_edge_sweep i16_cast_offset_m=%s max_step_up=%s laterals=%s substeps=%d grid_half=%d" % [off, step, LATERALS, SUBSTEPS, GRID_HALF])
	for s: Dictionary in specs:
		_say("INFO vehicle=%s probes=%s lift=%s max_dist=%s" % [s["name"], s["points"], s["lift"], s["max_dist"]])
	var problems: int = 0
	for track in tracks:
		problems += _sweep_track(StringName(track), specs, off, step)
	_say("END problems=%d" % problems)
	if not out_path.is_empty():
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string("\n".join(_lines) + "\n")
		f.close()
	quit(1 if problems > 0 else 0)


## Loads [param track] (package, or the story-034 generator bake for dungeon_depths), sweeps it and prints its lines.
func _sweep_track(track: StringName, specs: Array, off: float, step: float) -> int:
	var query: CollisionQuery = null
	var faces := PackedVector3Array()
	var routes: Array = []
	var closed: Array = []
	if track == &"dungeon_depths":
		var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
		var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
		var doc: Dictionary = _Bake.load_doc("res://build/legacy_tracks/dungeon_depths.json")
		if doc.is_empty():
			_say("SWEEP track=%s problem=generator doc missing" % track)
			return 1
		var baked: _Bake.BakeResult = _Bake.bake_doc(doc, surfaces, walls)
		var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, surfaces, walls, _Bake.PROBE_MAX_DROP)
		query = checked.query
		faces = baked.data.ground_faces
		var cb: _Bake.CourseBuild = _Bake.build_course(doc, baked, query, surfaces, null, String(track))
		var settings: CourseBuildSettings = _Bake.legacy_settings(String(track))
		for r: CourseAuthoring.Route in cb.authoring.routes:
			var c: bool = r.closed or r.kind == &"main"
			routes.append(_BakeChecks.densify(r.points, c, settings.sample_spacing_m))
			closed.append(c)
		_say("INFO track=%s source=generator bake (build/legacy_tracks/dungeon_depths.json) routes=authoring densified at %s m" % [track, settings.sample_spacing_m])
	else:
		var lt := LoadedTrack.new()
		var err: Error = _Loader.new().load_track(track, false, lt)
		if err != OK or lt.query == null:
			_say("SWEEP track=%s problem=package did not load (error %d; build it with tools/track_build.sh %s)" % [track, err, track])
			return 1
		query = lt.query
		faces = lt.collision.ground_faces
		for i in lt.course.route_count():
			var route: CourseRoute = lt.course.route_at(i)
			routes.append(route.pos)
			closed.append(i == 0 or route == lt.course.main_route())
		_say("INFO track=%s source=package %s routes=CourseData route pos" % [track, lt.package_path])
	var total: int = 0
	for r: PackedVector3Array in routes:
		total += r.size()
	_say("INFO track=%s routes=%d samples=%d ground_triangles=%d" % [track, routes.size(), total, faces.size() / 3])
	var res: Dictionary = sweep_routes(query, routes, closed, specs, off, step)
	var misses: Array = res["misses"]
	var casts: int = res["casts"]
	_say("SWEEP track=%s casts=%d misses=%d no_ground=%d miss_rate=%.8f" % [track, casts, misses.size(), res["no_ground"],
			float(misses.size()) / maxf(1.0, float(casts - int(res["no_ground"])))])
	var idx: Dictionary = tri_index(faces)
	var worst: Dictionary = {}
	var worst_drop: float = -1.0
	var edges: Dictionary = {}
	var cursor := QueryCursor.new()
	var hit := GroundHit.new()
	for m: Dictionary in misses:
		var o: Vector3 = m["origin"]
		var tris: PackedInt32Array = tris_at(faces, idx, o, m["top"])
		var edge_text: String = "none"
		var key: String = ""
		if tris.size() >= 2:
			var sv: PackedVector3Array = shared_vertices(faces, tris[0], tris[1])
			key = "%d-%d" % [mini(tris[0], tris[1]), maxi(tris[0], tris[1])]
			edge_text = "welded" if sv.size() == 2 else "shared_vertices=%d" % sv.size()
			if sv.size() == 2:
				edge_text += " %s-%s" % [fmt(sv[0]), fmt(sv[1])]
		var drop: float = INF if is_nan(m["single"]) else float(m["top"]) - float(m["single"])
		_say("MISS track=%s route=%d sample=%d sub=%d lateral=%.1f vehicle=%s probe=%d origin=%s single=%s top=%s drop=%s tris=%s edge=%s" % [
				track, m["route"], m["sample"], m["sub"], m["lateral"], m["vehicle"], m["probe"], fmt(o), fmt_h(m["single"]),
				fmt_h(m["top"]), "nohit" if is_inf(drop) else "%.5f" % drop, tris, edge_text])
		if drop > worst_drop:
			worst_drop = drop
			worst = m.duplicate()
			worst["tris"] = tris
			worst["edge"] = edge_text
		if not key.is_empty() and not edges.has(key) and edges.size() < GRID_EDGES_MAX:
			edges[key] = m
	if not worst.is_empty():
		_say("WORST track=%s origin=%s vehicle=%s probe=%d single=%s top=%s drop=%s tris=%s edge=%s" % [track, fmt(worst["origin"]),
				worst["vehicle"], worst["probe"], fmt_h(worst["single"]), fmt_h(worst["top"]),
				"nohit" if is_inf(worst_drop) else "%.5f" % worst_drop, worst["tris"], worst["edge"]])
	for key: String in edges:
		var m: Dictionary = edges[key]
		var got: int = _grid(query, cursor, hit, m["origin"], Vector3.DOWN, m["max_dist"], off, step, GRID_HALF)
		var side: int = 2 * GRID_HALF + 1
		_say("EDGE_GRID track=%s tris=%s centre=%s grid=%dx%d ulp misses=%d of %d" % [track, key, fmt(m["origin"]), side, side, got, side * side])
	if track == &"castle_circuit":
		_known_point(query, cursor, hit, specs, off, step)
	if track == &"dungeon_depths":
		query.dispose()
	return 0


## Misses (classify == MISS) on a (2 half + 1)^2 grid of float32 neighbours of [param o] in x and z.
static func _grid(query: Object, cursor: QueryCursor, hit: GroundHit, o: Vector3, dir: Vector3, max_dist: float, off: float, step: float, half: int) -> int:
	var ux: float = ulp32(o.x)
	var uz: float = ulp32(o.z)
	var got: int = 0
	for i in range(-half, half + 1):
		for j in range(-half, half + 1):
			var p := Vector3(o.x + i * ux, o.y, o.z + j * uz)
			if int(classify(query, cursor, hit, p, dir, max_dist, off, step)[2]) == MISS:
				got += 1
	return got


## The known Castle point: the builder's cast (ground_cast_up_m above, ground_cast_up_m + ground_cast_down_m long), the
## story 042 41 x 41 ulp grid of it, and each vehicle's kart cast at the same XZ (origin probe_lift above the point).
func _known_point(query: Object, cursor: QueryCursor, hit: GroundHit, specs: Array, off: float, step: float) -> void:
	var s: CourseBuildSettings = _Bake.legacy_settings("castle_circuit")
	var o: Vector3 = KNOWN_CASTLE_P + Vector3.UP * s.ground_cast_up_m
	var l: float = s.ground_cast_up_m + s.ground_cast_down_m
	var r: PackedFloat64Array = classify(query, cursor, hit, o, Vector3.DOWN, l, off, step)
	var side: int = 2 * KNOWN_GRID_HALF + 1
	_say("KNOWN castle_circuit main sample 971 point=%s builder_cast single=%s top=%s miss=%s grid=%dx%d misses=%d" % [fmt(KNOWN_CASTLE_P),
			fmt_h(r[0]), fmt_h(r[1]), int(r[2]) == MISS, side, side, _grid(query, cursor, hit, o, Vector3.DOWN, l, off, step, KNOWN_GRID_HALF)])
	for spec: Dictionary in specs:
		var ko: Vector3 = KNOWN_CASTLE_P + Vector3.UP * float(spec["lift"])
		var k: PackedFloat64Array = classify(query, cursor, hit, ko, Vector3.DOWN, spec["max_dist"], off, step)
		_say("KNOWN castle_circuit kart_cast vehicle=%s origin=%s single=%s top=%s miss=%s grid=%dx%d misses=%d" % [spec["name"], fmt(ko),
				fmt_h(k[0]), fmt_h(k[1]), int(k[2]) == MISS, side, side, _grid(query, cursor, hit, ko, Vector3.DOWN, spec["max_dist"], off, step, KNOWN_GRID_HALF)])
