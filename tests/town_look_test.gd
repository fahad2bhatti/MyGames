extends SceneTree
# What stands beside the streets of Islamabad and the towns on the way north (town_look.gd) leaves the roads free:
#   godot --headless --path . --script res://tests/town_look_test.gd -- islamabad|hasan|abbott|...
var main: Node
var ok := true

func _initialize() -> void:
	var part := OS.get_cmdline_user_args()
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", part[0] if part else "islamabad")
	cfg.save("user://map.cfg")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()

func _check(good: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if good else "BAD ", what])
	ok = ok and good

func _run() -> void:
	await process_frame
	var land: Node3D = main.own
	var roads = load("res://scripts/town_look.gd").new() # only to look them up
	for k in land._streets.size():
		roads.road(land._streets[k], land._wide[k] if k < land._slopes.size() or land.get("_spurs") == null else land._spurs[k - land._slopes.size()].half)
	var line := PackedVector3Array()
	for i in main._trk.size():
		line.append(Vector3(main._trk[i].x, main._trk_y[i], main._trk[i].y))
	roads.road(line, land.half if land.get("half") else land.HALF)
	for how: Array in [["Curb_*", -0.35, "footpaths"], ["TOWNWALL_*", 1.0, "garden walls"], ["BAZAAR_*", 2.0, "shops"]]: # a sharp bend folds the edge of a footpath
		var bad := []
		var count := 0
		for mi: MeshInstance3D in land.find_children(how[0], "MeshInstance3D", false, false):
			for v: Vector3 in mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				count += 1
				if count % 3:
					continue
				var near: Array = roads._near(Vector2(v.x, v.z), 3.0)
				if near and near[1] < how[1]:
					bad.append([v.snappedf(0.1), snappedf(near[1], 0.1)])
		_check(bad.size() <= count * 0.0002, "%s: %d points, %d on a road %s" % [how[2], count, bad.size(), bad.slice(0, 4)])
	var on_road := []
	var poles: Array = land._look.find_children("Poles_*", "StaticBody3D", false, false)
	var many := 0
	for body: Node in poles:
		for cs: Node3D in body.get_children():
			many += 1
			var near: Array = roads._near(Vector2(cs.position.x, cs.position.z), 3.0)
			if near and near[1] < 0.3:
				on_road.append(cs.position.round())
	_check(on_road.is_empty(), "%d lamps and poles, on a road: %s" % [many, on_road.slice(0, 4)])
	_check(land._slopes.is_empty() or many > 50, "the streets have lamps and poles")
	if land._look._lamps:
		land.set_headlights(true)
		var dark := 0
		for p: Vector3 in land._look._lamps:
			dark += int(land._look.light.at(Vector2(p.x, p.z)).r < 0.1)
		_check(dark == 0 and land._look.light._users.size() >= 4, "the light of %d lamps lies on the ground, %d are dark" % [land._look._lamps.size(), dark])
	_check(land._look.find_children("Sign *", "MeshInstance3D", false, false).size() > 0, "the shops have boards")
	roads.free()
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", "open")
	cfg.save("user://map.cfg")
	print("PASS" if ok else "FAIL")
	quit()
