extends SceneTree
# The drawn grass must never cover the drawn road on the valley map.
#   godot --headless --path . --script res://tests/ground_test.gd
func _initialize() -> void:
	var cfg := ConfigFile.new(); cfg.set_value("map","name","open"); cfg.save("user://map.cfg")
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main); _run.call_deferred(main)
func _run(main) -> void:
	await process_frame
	var road: TriangleMesh = main.find_child("Road", true, false).mesh.generate_triangle_mesh()
	var n: int = main._trk.size()
	var bad := 0; var worst := 0.0; var tot := 0; var runs := []
	for i in n:
		var t: Vector2 = main._tangent(i)
		var hit := false
		for off in [-5.5,-3.0,0.0,3.0,5.5]:
			var c: Vector2 = main._trk[i] + Vector2(t.y,-t.x)*off
			var top := Vector3(c.x, 200, c.y)
			var g := road.intersect_ray(top, Vector3.DOWN)
			if g.is_empty(): continue
			tot += 1
			var d: float = main.valley.ground(top) - g.position.y
			if d > 0.0: bad += 1; worst = maxf(worst, d); hit = true
		if hit: runs.append(i)
	print("RESULT grass above road at ", bad, "/", tot, " points, ", runs.size(), "/", n, " samples, worst ", worst, " m")
	# far away the land is drawn with every fourth point only, lowered to its neighbours (land.gd): it must not hang over a road either
	var land = main.valley.land
	var far := PackedFloat32Array()
	var size := Vector2i((land.size.x - 1) / 4 + 1, (land.size.y - 1) / 4 + 1)
	for k in size.x * size.y:
		var g := Vector2i(k % size.x, k / size.x) * 4
		var low := INF
		for d in 9:
			var c := (g + Vector2i(d % 3 - 1, d / 3 - 1)).clamp(Vector2i.ZERO, land.size - Vector2i.ONE)
			low = minf(low, land.h[c.y * land.size.x + c.x])
		far.append(low)
	var over := 0
	for p: Vector3 in Array(range(n)).map(func(i: int) -> Vector3: return main.valley.on(i, 0.0)) + Array(main.mountain.pts):
		over += int(land.height(far, size, (Vector2(p.x, p.z) - land.at) / (4.0 * land.cell)) > p.y)
	print("RESULT land seen from far above a road at ", over, " points")
	print("PASS" if bad == 0 and tot > 0 and over == 0 else "FAIL")
	quit()
