extends SceneTree
func _init() -> void:
	var L = load("res://src/pipeline/loaded_track.gd").new()
	TrackLoader.new().load_track(&"castle_circuit", false, L)
	var c: CourseData = L.course
	var q = L.query
	var cur = QueryCursor.new()
	var gh = GroundHit.new()
	var wh = WallHit.new()
	var m: CourseRoute = c.main_route()
	for i in range(720, 776, 2):
		var left: Vector3 = m.up[i].normalized().cross(m.tangent[i].normalized()).normalized()
		var base_y := 0.0
		if q.cast_ground(cur, m.pos[i] + left * 8.0 + Vector3(0, 30, 0), Vector3.DOWN, 80.0, 0.0, gh):
			base_y = gh.get_point().y
		var line := "main %d e=%d cl=%.2f g8=%.2f:" % [i, m.edge_flags[i], m.clear_left[i], base_y]
		for dy in [0.6, 1.5, 3.0, 6.0]:
			var a: Vector3 = m.pos[i] + left * 6.0
			a.y = base_y + dy
			var b: Vector3 = m.pos[i] + left * 25.0
			b.y = base_y + dy
			if q.sweep_walls(cur, a, b, 0.5, 0.0, wh):
				var lat: float = (wh.get_point() - m.pos[i]).dot(left)
				line += " dy%.1f:hit lat=%.2f n=(%.2f,%.2f,%.2f) f=%.2f" % [dy, lat, wh.get_normal().x, wh.get_normal().y, wh.get_normal().z, wh.get_fraction()]
			else:
				line += " dy%.1f:MISS" % dy
		print(line)
	L.dispose()
	quit(0)
