extends SceneTree
# The drawn grass must never cover the drawn road on the valley map.
#   godot --headless --path . --script res://tests/ground_test.gd
func _initialize() -> void:
	var cfg := ConfigFile.new(); cfg.set_value("map","name","open"); cfg.save("user://map.cfg")
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main); _run.call_deferred(main)
func _run(main) -> void:
	await process_frame
	var tm: MeshInstance3D = main.find_child("Terrain", true, false)
	var a := tm.mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var tri := tm.mesh.generate_triangle_mesh()
	var road: TriangleMesh = main.find_child("Road", true, false).mesh.generate_triangle_mesh()
	var n: int = main._trk.size()
	var bad := 0; var worst := 0.0; var tot := 0; var runs := []
	for i in n:
		var t: Vector2 = main._tangent(i)
		var hit := false
		for off in [-5.5,-3.0,0.0,3.0,5.5]:
			var c: Vector2 = main._trk[i] + Vector2(t.y,-t.x)*off
			var top := Vector3(c.x, 200, c.y)
			var h := tri.intersect_ray(top, Vector3.DOWN); var g := road.intersect_ray(top, Vector3.DOWN)
			if h.is_empty() or g.is_empty(): continue
			tot += 1
			var d: float = h.position.y - g.position.y
			if d > 0.0: bad += 1; worst = maxf(worst, d); hit = true
		if hit: runs.append(i)
	print("RESULT grass above road at ", bad, "/", tot, " points, ", runs.size(), "/", n, " samples, worst ", worst, " m")
	print("PASS" if bad == 0 and tot > 0 else "FAIL")
	quit()
