extends SceneTree
func _init() -> void:
	var L = load("res://src/pipeline/loaded_track.gd").new()
	TrackLoader.new().load_track(&"castle_circuit", false, L)
	var c: CourseData = L.course
	var q = L.query
	var cur = QueryCursor.new()
	var hit = GroundHit.new()
	var m: CourseRoute = c.main_route()
	for i in range(726, 772, 3):
		var left: Vector3 = m.up[i].normalized().cross(m.tangent[i].normalized()).normalized()
		var line := "main %d y=%.1f hl=%.0f cl=%.2f e=%d L:" % [i, m.pos[i].y, m.half_left[i], m.clear_left[i], m.edge_flags[i]]
		for lat in [6, 8, 9, 10, 10.5, 11, 11.5, 12, 13, 15, 18, 22, 30]:
			var o: Vector3 = m.pos[i] + left * lat + Vector3(0, 30, 0)
			if q.cast_ground(cur, o, Vector3(0, -1, 0), 80.0, 0.0, hit):
				line += " %s:%.1f" % [lat, hit.get_point().y]
			else:
				line += " %s:void" % lat
		print(line)
	# around the start line, to place below
	for x in [6, 9, 11, 13]:
		var o := Vector3(x, 30, 0)
		var ys := []
		var from := o
		for k in 4:
			if q.cast_ground(cur, from, Vector3(0, -1, 0), 80.0, 0.0, hit):
				ys.append(snappedf(hit.get_point().y, 0.01)); from = hit.get_point() + Vector3(0, -0.01, 0)
			else:
				break
		print("start x=", x, " ground stack ", ys)
	L.dispose()
	quit(0)
