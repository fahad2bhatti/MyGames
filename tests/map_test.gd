extends SceneTree
# The map of the whole world: opening, the view, pins; and GO TO a friend, who is a car made by hand here.
#   godot --headless --fixed-fps 60 --path . --script res://tests/map_test.gd        -- open | desert | goto runs one part

const Room := preload("res://scripts/room.gd")
var ok := true
var main: Node
var map: CanvasLayer

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _initialize() -> void:
	_run.call_deferred()

func _begin(region: String, mode: String) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", region)
	cfg.save("user://map.cfg")
	var menu := load("res://scripts/menu.gd")
	menu.page = ""
	menu.mode = mode
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(10)
	main = current_scene
	map = main.world_map

func _mouse(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	root.push_input(e)

func _move(from: Vector2, to: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	e.position = to
	e.global_position = to
	e.relative = to - from
	root.push_input(e)

func _finger(i: int, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = at
	e.pressed = down
	root.push_input(e)

func _slide(i: int, at: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i
	e.position = at
	root.push_input(e)

func _tap(at: Vector2) -> void:
	_mouse(at, true)
	_mouse(at, false)

func _near(a: Vector2, b: Vector2, m: float) -> bool:
	return a.distance_to(b) < m

func _run() -> void:
	root.size = Vector2i(1600, 720)
	var part := OS.get_cmdline_user_args()
	for region in ["open", "desert"]:
		if part.is_empty() or region in part:
			await _begin(region, "")
			await _look_at_it(region)
	if part.is_empty() or "goto" in part:
		await _go_to()
	print("PASS" if ok else "FAIL")
	quit()

func _look_at_it(region: String) -> void:
	_check(not map.visible and not paused and map.pin == Vector2.INF, "%s: the drive begins without a map" % region)
	main.car.throttle_override = 1.0
	_tap(main.map_ctl.global_position + main.map_ctl.size * 0.5)
	await _frames(2)
	_check(map.visible and paused and not main._hud.visible and main.car.throttle_override == 0.0, "a tap on the minimap opens the map, the drive stands still")
	var screen: Rect2 = map._free
	var out := 0
	var n := 0
	for l: Array in map._lines:
		for p: Vector2 in l[0]:
			n += 1
			if not screen.has_point(map.to_map(Vector2(-p.y, p.x))):
				out += 1
	_check(n > 4000 and out == 0, "all of the world's roads are on it: %d points, %d outside" % [n, out])
	var there := true
	for r: Array in [[Vector2(815, 0), 5.0], [Vector2(-300, -3150), 100.0], [Vector2(-212, -9370), 15.0], [Vector2(-60, -24500), 300.0], [Vector2(-314, -24991), 30.0]]:
		there = there and _near(map._snap(r[0]), r[0], r[1])
	_check(there, "valley, city, northern road, sand road and desert are where they belong")
	var q := Vector2(-212.3, -9369.5)
	_check(_near(map.to_world(map.to_map(q)), q, 0.5) and map.to_map(Vector2(0, -20000)).x < map.to_map(Vector2(0, 0)).x and map.to_map(Vector2(500, 0)).y < map.to_map(Vector2(0, 0)).y, "north is on the left, east at the top")

	_tap(map.to_map(q) + Vector2(3, 6))
	_check(map.pin != Vector2.INF and _near(map.pin, map._snap(map.pin), 0.5) and _near(map.pin, q, 200.0), "a tap sets the pin, on the road: %s" % map.pin)
	await _frames(2)
	_check(map._unpin.visible and map.dots().size() == 1, "...and the minimap has it")
	var pin: Vector2 = map.pin
	var car := Vector2(main.car.global_position.x, main.car.global_position.z)
	for i in 4:
		map.zoom(2.0)
	_check(_near(map.to_map(car), screen.get_center(), 2.0), "+ comes closer to the car")
	var was: Vector2 = map.to_world(screen.get_center())
	var c := screen.get_center()
	_mouse(c, true)
	_move(c, c + Vector2(40, 0))
	_move(c + Vector2(40, 0), c + Vector2(100, 30))
	_mouse(c + Vector2(100, 30), false)
	_check(_near(map.to_map(was), c + Vector2(100, 30), 3.0) and map.pin == pin, "a drag moves the map with the finger and sets no pin")
	var held: Vector2 = map.to_world(c)
	var k: float = map._k
	_mouse(c - Vector2(100, 0), true) # as a phone sends it: the first finger is a mouse too
	_finger(0, c - Vector2(100, 0), true)
	_finger(1, c + Vector2(100, 0), true)
	_slide(0, c - Vector2(150, 0))
	_slide(1, c + Vector2(150, 0))
	_mouse(c - Vector2(150, 0), false)
	_finger(0, c, false)
	_finger(1, c, false)
	_check(is_equal_approx(map._k, k * 1.5) and _near(map.to_map(held), c, 3.0) and map.pin == pin, "two fingers zoom where they are, and set no pin")
	for i in 12:
		map.zoom(2.0)
	_check(map._k <= map.ZOOM, "no closer than that")
	for i in 20:
		map.zoom(0.5)
	_check(is_equal_approx(map._k, map._least()) and map._centre == map.WORLD.get_center(), "and out again to the whole world")
	map._unpin.pressed.emit()
	await _frames(2)
	_check(map.pin == Vector2.INF and not map._unpin.visible, "REMOVE PIN")

	main.menu._back()
	_check(not map.visible and not paused and main._hud.visible and not main._pause_ui.visible, "Android's back button closes the map only")
	map.open()
	main._notification(MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(not map.visible and paused and main._pause_ui.visible, "the app is left with the map open: the pause menu")
	main._set_paused(false)
	_check(not paused and main._hud.visible, "RESUME drives on")
	map.set_pin(car + Vector2(60, 0))
	await _frames(3)
	_check(map.pin != Vector2.INF, "a pin 60 m away stays")
	main.car.global_position += Vector3(30, 0, 0)
	await _frames(3)
	_check(map.pin == Vector2.INF, "...30 m away the car is there")

func _room() -> Node: # a drive together, without a network
	var room := Room.enter(self)
	room.set_physics_process(false)
	room.hosting = true
	room.me = 1
	for s in range(1, 9):
		room.players[s] = room._player("WWWWWWWWWWWW", 4)
		room.players[s].merge({racing = s < 3, loaded = true}, true)
	room.track = Room.Tracks.ROAM
	room.phase = "race"
	room.round_n = 1
	room.entered = 1
	return room

func _go_to() -> void:
	var room := _room()
	root.size = Vector2i(1024, 768) # a tablet has the least room beside the list
	await _begin("open", "net")
	_check(main.race != null and main.roam and not main.city.has_node("Traffic") and main.race.ghosts.size() == 1, "FREE ROAM: a friend, no traffic")
	_check(main.car.global_position.distance_to(main.city.start()[0]) < 3.0, "it starts in the city")
	map.open()
	_check(map.visible and not paused and map._list.get_child_count() == 0, "the map does not stop the others; nobody to go to yet")
	map.close()
	var g: Node3D = main.race.ghosts[2]
	g.set_process(false)
	g.visible = true
	for s in range(3, 9):
		room.players[s].racing = true
	await _frames(2)
	for s in main.race.ghosts:
		main.race.ghosts[s].visible = true
		main.race.ghosts[s].set_process(false)
	map.set_pin(Vector2(-300, -9000))
	map.open()
	await _frames(3)
	var screen := Rect2(Vector2.ZERO, Vector2(root.size)).grow(1.0)
	var buttons := map.find_children("*", "Button", true, false).filter(func(b): return b.is_visible_in_tree())
	buttons += map.find_children("*", "Label", true, false)
	var hits := 0
	for a in buttons:
		for b in buttons:
			if a != b and a.get_global_rect().intersects(b.get_global_rect()):
				hits += 1
				print("    %s %s over %s %s" % [a.text, a.get_global_rect(), b.text, b.get_global_rect()])
	_check(map._list.get_child_count() == 7 and buttons.all(func(b): return screen.encloses(b.get_global_rect())) and hits == 0, "seven friends and everything else fit the screen (%d things, %d over each other)" % [buttons.size(), hits])
	_check(room.players[1].pin == Vector2i(-300, -9000), "the room gets the pin")
	room.players[2].pin = Vector2i(10, 20)
	_check(map.pins().size() == 2 and map.pins()[1][1] == Vector2(10, 20) and map.dots().size() == 9, "a friend's pin is there too")
	map.close()
	for s in range(3, 9):
		room.players[s].racing = false
	await _frames(2)
	_check(main.race.ghosts.size() == 1, "who leaves is gone from the road")

	var city: Array = main.city.start()
	var ring: Vector2 = main._trk[300]
	var up: Vector3 = main.mountain.point(3000.0, 2.4)
	var road: PackedFloat32Array = load("res://scripts/north_data.gd").road()
	var at := func(i: int) -> Vector3: return Vector3(road[3 * i], road[3 * i + 2], road[3 * i + 1])
	var sand: PackedFloat32Array = load("res://scripts/desert_data.gd").line()
	var from := Vector3(sand[4 * 400] - 30, sand[4 * 400 + 2], sand[4 * 400 + 1] - 25860)
	var to := Vector3(sand[4 * 401] - 30, sand[4 * 401 + 2], sand[4 * 401 + 1] - 25860)
	for t: Array in [
			["in the city", city[0] + Vector3(60, 0.6, 0), Vector3(1, 0, 0), "open", true],
			["on the ring road, against its direction", Vector3(ring.x, main._trk_y[300] + 0.6, ring.y), -Vector3(main._tangent(300).x, 0, main._tangent(300).y), "open", true],
			["on FALCON PASS", up + Vector3.UP * 0.6, Vector3(main.mountain.dir_at(3000.0).x, 0, main.mountain.dir_at(3000.0).y), "open", true],
			["in the desert, which is not built yet", from + Vector3.UP * 0.6, to - from, "desert", true],
			["on a northern pass", at.call(2300) + Vector3.UP * 0.6, at.call(2301) - at.call(2300), "north", true],
			["on a northern bend, coming down", at.call(4700) + Vector3.UP * 0.6, at.call(4699) - at.call(4700), "north", true],
			["back in the city", city[0] + Vector3(60, 0.6, 0), Vector3(1, 0, 0), "open", true]]:
		var f: Vector3 = Vector3(t[2].x, 0, t[2].z).normalized()
		g.global_transform = Transform3D(Basis(Vector3.UP.cross(f), Vector3.UP, f), t[1])
		var region := Regions_of(t[1])
		var wait: bool = not main.regions.built.has(region)
		map.open()
		await _frames(1)
		map._list.get_child(0).pressed.emit()
		await _frames(3)
		if wait:
			_check(main.race.goal == 2 and "LOADING" in main.lap_label.text, "%s: %s" % [t[0], main.lap_label.text])
			var end := Time.get_ticks_msec() + 120000
			while main.race.goal and Time.get_ticks_msec() < end:
				await process_frame
		for i in 120:
			await physics_frame
		var car: VehicleBody3D = main.car
		var wheels := car.get_children().filter(func(w): return w is VehicleWheel3D and w.is_in_contact()).size()
		var d := car.global_position.distance_to(t[1])
		_check(main.map_name == t[3] and d > 5.0 and d < 60.0 and wheels == 4 and car.global_basis.y.y > 0.9 and car.global_basis.z.dot(f) > 0.5 and car.linear_velocity.length() < 1.5,
			"%s: %.0f m from the friend, %d wheels on the road, facing %.2f, region %s" % [t[0], d, wheels, car.global_basis.z.dot(f), main.map_name])

	main.race.goal = 2
	room.players[2].gone = true
	await _frames(3)
	_check(main.race.goal == 0 and main.race.ghosts.is_empty(), "a friend who leaves is not waited for")
	Room.drop()

func Regions_of(p: Vector3) -> String:
	return load("res://scripts/regions.gd").of(p)
