extends SceneTree
var q
var cur
var gh
var wh
func _gy(p: Vector3) -> float:
	if q.cast_ground(cur, p + Vector3(0, 6, 0), Vector3.DOWN, 60.0, 0.0, gh):
		return gh.get_point().y
	return -INF
func _survey(c: CourseData, mirror: bool) -> void:
	for r in c.route_count():
		var rt: CourseRoute = c.route_at(r)
		for side in [-1, 1]:
			var runs := []
			var start := -1
			var info := ""
			for i in rt.pos.size() + 1:
				var open := false
				var drop := 0.0
				if i < rt.pos.size():
					var left: Vector3 = rt.up[i].normalized().cross(rt.tangent[i].normalized()).normalized() * (1 if side == -1 else -1)
					var h: float = rt.half_left[i] if side == -1 else rt.half_right[i]
					var edge: Vector3 = rt.pos[i] + left * maxf(h - 1.0, 0.5)
					var ey := _gy(edge)
					if ey > -INF:
						var a := edge; a.y = ey + 0.6
						var b: Vector3 = rt.pos[i] + left * (h + 8.0); b.y = ey + 0.6
						var blocked: bool = q.sweep_walls(cur, a, b, 0.5, 0.0, wh)
						var beyond: float = _gy(rt.pos[i] + left * (h + 4.0) + Vector3(0, ey - rt.pos[i].y, 0))
						drop = ey - beyond if beyond > -INF else 999.0
						open = not blocked and drop > 2.5
				if open and start < 0:
					start = i; info = "drop=%.1f" % drop
				elif not open and start >= 0:
					runs.append("%d..%d(%s)" % [start, i - 1, info]); start = -1
			print("mirror=%s route %s side %s PHYSICALLY_OPEN %s" % [mirror, rt.id, "L" if side == -1 else "R", runs])
func _init() -> void:
	for mirror in [false, true]:
		var L = load("res://src/pipeline/loaded_track.gd").new()
		TrackLoader.new().load_track(&"castle_circuit", mirror, L)
		q = L.query; cur = QueryCursor.new(); gh = GroundHit.new(); wh = WallHit.new()
		_survey(L.course, mirror)
		L.dispose()
	quit(0)
