extends SceneTree
# The maps joined by driving: city -> northern road -> back to the city, and the northern road -> desert. In a delivery the
# city's northern gate is shut.   godot --headless --fixed-fps 60 --path . --script res://tests/travel_test.gd
var ok := true
var main: Node

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _loaded() -> void: # wait for the drive to begin
	for i in 10:
		await process_frame
	main = current_scene

func _go(gas: float, frames: int) -> bool: # until the map changes; true if it did
	var was := current_scene
	main.car.throttle_override = gas
	for i in frames:
		await physics_frame
		if current_scene != was:
			await _loaded()
			return true
	return false

func _run() -> void:
	var menu := load("res://scripts/menu.gd")
	menu.page = "" # as if FREE DRIVE had been chosen
	menu.mode = ""
	change_scene_to_file("res://scenes/main.tscn")
	await _loaded()
	_check(main.city != null and main.roam, "free drive in the city")
	var m: Vector2 = main.city.north_mouth()
	main._set_car(Vector3(m.x + 6.0, main.city.Y, m.y + 45.0), Vector2(0, -1), 15.0)
	_check(await _go(1.0, 400) and main.north != null, "through the northern gate onto the northern road")
	var at: Vector2 = main._nearest(main.car.global_position)
	_check(absf(at.x - main.north.START) < 12.0 and at.y < -1.0 and main.car.linear_velocity.length() > 8.0, "out of the tunnel at point %.0f, %.1f m to the right, %.0f km/h" % [at.x, -at.y, main.car.linear_velocity.length() * 3.6])
	main._put_car(main.north.START, 5.0, PI, 15.0)
	_check(await _go(1.0, 500) and main.city != null, "back through the tunnel into the city")
	var p: Vector3 = main.car.global_position
	_check(Vector2(p.x, p.z).distance_to(m) < 25.0 and main.car.global_basis.z.z > 0.9 and main.city.where(p).x == main.city.TOWN, "out of the northern gate, facing the city")
	main._restart()
	_check(main.car.global_position.distance_to(p) > 100.0, "RESTART starts at the garage again")
	for k in [2, 3]: # the valley road's two gates
		var l = main.city.links[k]
		main.roam = false
		main._set_car(main.city.point(l, 30.0, -2.5), main.city.dir_at(l, 30.0), 12.0)
		var out: bool = await _go(1.0, 300)
		_check(not out and main.city.along(l, Vector2(main.car.global_position.x, main.car.global_position.z)).x < main.city.ARCH, "%s is barred in a delivery" % l.name)
		main.roam = true
		main._set_car(main.city.point(l, 30.0, -2.5), main.city.dir_at(l, 30.0), 12.0)
		_check(await _go(1.0, 400) and main.map_name == l.map, "through the gate %s" % l.name)
		main.travel("open", "")
		await _loaded()
	main.roam = false # as in a delivery
	main._set_car(Vector3(m.x + 6.0, main.city.Y, m.y + 45.0), Vector2(0, -1), 15.0)
	_check(not await _go(1.0, 300) and main.car.global_position.z > m.y - 2.0, "shut in a delivery: the car stands %.1f m before it" % (main.car.global_position.z - m.y))
	main.travel("north", "")
	await _loaded()
	main._put_car(main._trk.size() - main.north.GATE - 25, -4.0, 0.0, 25.0)
	_check(await _go(1.0, 400) and main.desert != null, "through the gate at the far end into the desert")
	print("PASS" if ok else "FAIL")
	quit()
