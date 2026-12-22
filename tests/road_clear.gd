extends SceneTree
# The drawn grass and lake must stay under the drawn road and shoulders everywhere on the valley road, and the asphalt must
# reach both edges (the Road object once shipped shifted 1.65 m sideways and 0.25 m down).
#   godot --headless --path . --script res://tests/road_clear.gd
func _initialize() -> void:
	var cfg := ConfigFile.new(); cfg.set_value("map", "name", "open"); cfg.save("user://map.cfg")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(main)

func _hit(m: MeshInstance3D, t: TriangleMesh, x: float, z: float) -> float:
	var o := m.global_position # these meshes are only ever translated
	var r := t.intersect_segment(Vector3(x, 500, z) - o, Vector3(x, -100, z) - o)
	return r.position.y + o.y if r else -INF

func _run(main: Node) -> void:
	await process_frame
	var tm := {}
	for nm in ["Terrain", "Road", "ShoulderL", "ShoulderR", "Water"]:
		var m := main.find_child(nm, true, false) as MeshInstance3D
		tm[nm] = [m, m.mesh.generate_triangle_mesh()]
	var n := 0; var grass := 0; var gaps := 0; var worst := 0.0
	for i in main._trk.size():
		var t: Vector2 = main._tangent(i)
		for off: float in [-9.5, -8.0, -6.5, -4.8, -4.0, -2.0, 0.0, 2.0, 4.0, 4.8, 6.5, 8.0, 9.5]:
			var p: Vector2 = main._trk[i] + t * 3.0 + Vector2(t.y, -t.x) * off
			var road := _hit(tm["Road"][0], tm["Road"][1], p.x, p.y)
			if absf(off) < 5.0 and road == -INF:
				gaps += 1
			var top := maxf(road, maxf(_hit(tm["ShoulderL"][0], tm["ShoulderL"][1], p.x, p.y), _hit(tm["ShoulderR"][0], tm["ShoulderR"][1], p.x, p.y)))
			var g := maxf(_hit(tm["Terrain"][0], tm["Terrain"][1], p.x, p.y), _hit(tm["Water"][0], tm["Water"][1], p.x, p.y))
			n += 1
			if top > -INF and g > top - 0.02:
				grass += 1
				worst = maxf(worst, g - top)
				if "-v" in OS.get_cmdline_user_args(): print("  i ", i, " off ", off, " grass above by ", snappedf(g - top, 0.01))
	print("RESULT grass or water over road ", grass, "/", n, " worst ", snappedf(worst, 0.01), " m, asphalt gaps ", gaps)
	print("PASS" if grass == 0 and gaps == 0 else "FAIL")
	quit()
