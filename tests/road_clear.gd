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
	for nm in ["Road", "ShoulderL", "ShoulderR", "Water"]:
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
			var g := maxf(main.valley.ground(Vector3(p.x, 0, p.y)), _hit(tm["Water"][0], tm["Water"][1], p.x, p.y))
			n += 1
			if top > -INF and g > top - 0.02:
				grass += 1
				worst = maxf(worst, g - top)
				if "-v" in OS.get_cmdline_user_args(): print("  i ", i, " off ", off, " grass above by ", snappedf(g - top, 0.01))
	print("RESULT grass or water over road ", grass, "/", n, " worst ", snappedf(worst, 0.01), " m, asphalt gaps ", gaps)
	# fantasy trees stand behind every rail and out of the water
	var trees := 0; var bad := 0
	var hw = main.city.links[0]
	for f in main.find_children("*", "Node3D", true, false).filter(func(m: Node) -> bool: return m.get_script() == preload("res://scripts/fantasy_trees.gd")):
		for p: Vector3 in f.stems:
			var q := Vector2(p.x, p.z)
			var near: float = main.valley.off(q)
			var s: Vector2 = main.city.along(hw, q)
			var w: Vector3 = main.mountain._find(Vector3(q.x, 0, q.y))
			trees += 1
			if near < 11.0 or s.x > 0.0 and s.x < hw.length and absf(s.y) < main.city._rail_off(hw, s.x) + main.city._bay(hw, s.x, signf(s.y)) + 2.0 or w.x >= 0.0 and w.y > 0.0 and absf(w.z) < main.mountain._rail(w.y, 0 if w.z > 0.0 else 1) + 5.0 or p.y < preload("res://scripts/gfx.gd").WATER_Y - 0.5 and preload("res://scripts/gfx.gd").LAKE.grow(40.0).has_point(q):
				bad += 1
				print("  tree in the way at ", p, " ring ", near, " highway ", s, " pass ", w)
	print("RESULT ", trees, " fantasy trees, in the way ", bad)
	# from the highway onto the petrol station: one solid ground without a step
	await physics_frame
	await physics_frame
	var step := 0.0; var holes := 0
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	for along: float in [-20.0, -12.0, 0.0, 12.0, 20.0]:
		var last := INF
		for k in 72:
			var p: Vector3 = main.city.point(hw, main.city.PUMPS + along, -5.0 - k * 0.25)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.5, p + Vector3.DOWN * 3.0))
			if hit.is_empty():
				holes += 1
			else:
				if last < INF:
					step = maxf(step, absf(hit.position.y - last))
				last = hit.position.y
	print("RESULT forecourt: highest step ", snappedf(step, 0.001), " m in 25 cm, holes ", holes)
	print("PASS" if grass == 0 and gaps == 0 and trees > 300 and bad == 0 and step < 0.05 and holes == 0 else "FAIL")
	quit()
