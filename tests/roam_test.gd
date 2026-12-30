extends SceneTree
# One phone of a FREE ROAM with three; roam_test.sh starts them. The host starts while only "far" (over the bad network) is READY,
# "late" comes in the middle, leaves and comes again. A pin, GO TO, and the host leaves.

const Room := preload("res://scripts/room.gd")
const Car := preload("res://scripts/car.gd")
var ok := true
var role := ""

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _wait(what: String, done: Callable, seconds := 25.0) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call():
		if Time.get_ticks_msec() > end:
			_check(false, "waited %d s for: %s" % [seconds, what])
			print("FAIL")
			quit(1)
			await create_timer(100.0).timeout
		await process_frame

func _initialize() -> void:
	role = OS.get_cmdline_user_args()[0]
	Engine.max_fps = 60
	_run.call_deferred()

func _friend(nm: String) -> Node3D: # his car, once we know where it is
	var race: Node = current_scene.race if current_scene else null
	if race and Room.current:
		for s in race.ghosts:
			if race.here(s) and Room.current.players[s].name == nm:
				return race.ghosts[s]
	return null

func _slot(nm: String) -> int:
	for s in Room.current.players:
		if Room.current.players[s].name == nm and not Room.current.players[s].gone:
			return s
	return 0

func _join() -> void:
	current_scene.menu.open("mp")
	var nm = current_scene.menu.net_menu
	if role == "far":
		nm.join("127.0.0.1", 24560)
	else:
		await _wait("the room in the list", func(): return nm.list.get_child_count() > 0 and nm.list.get_child(0) is Button)
		_check(not nm.list.get_child(0).disabled, "the list lets us in: " + nm.list.get_child(0).text)
		nm.list.get_child(0).pressed.emit()
	await _wait("the room page", func(): return Room.current and Room.current.me and current_scene.menu.page == "room")
	await create_timer(0.3).timeout
	nm.start_btn.pressed.emit() # READY or JOIN

func _on_road() -> void:
	await _wait("the road", func(): return current_scene and current_scene.race and Room.current and Room.current.players[Room.current.me].loaded, 60.0)

func _run() -> void:
	root.size = Vector2i(1280, 720)
	Car.set_pick({host = 0, far = 6, late = 9}[role])
	Room.set_my_name(role.to_upper())
	change_scene_to_file("res://scenes/main.tscn")
	await _wait("menu", func(): return current_scene and current_scene.menu)
	if role == "host":
		current_scene.menu._net_btn.pressed.emit()
		current_scene.menu.net_menu.host_btn.pressed.emit()
		Room.current.set_track(Room.Tracks.ROAM)
		await _wait("FAR is READY", func(): return Room.current.count() == 2 and Room.current.players[2].ready)
		await create_timer(0.3).timeout
		_check(not current_scene.menu.net_menu._laps.visible, "no laps to choose")
		current_scene.menu.net_menu.start_btn.pressed.emit()
	elif role == "far":
		await _join()
	else:
		await _wait("the start of the others", func(): return FileAccess.file_exists("user://../../../../go"), 60.0)
		await _join()
	await _on_road()
	var main := current_scene
	_check(main.roam and main.map_name == "open" and not main.city.has_node("Traffic") and not paused, "on the road in the city")
	var midnight: float = Time.get_unix_time_from_system() - main.hour * 60.0 # s, by the one clock that the three of them share here
	if role == "host":
		FileAccess.open("user://../../../../go", FileAccess.WRITE).store_string(str(midnight))
		_check(main.hour >= 8.0 and main.hour < 9.0, "the day begins at 8 (%.2f)" % main.hour)
	else:
		await _wait("the host's clock", func(): return FileAccess.get_file_as_string("user://../../../../go") != "")
		var off := midnight - float(FileAccess.get_file_as_string("user://../../../../go"))
		_check(absf(off) < 1.0 and main.weather.mode == "CLEAR", "the same hour as at the host's: %.2f, %.0f s of the game off" % [main.hour, off * 60.0])
	for nm in ["HOST", "FAR", "LATE"]:
		if nm != role.to_upper():
			await _wait("%s's car" % nm, func(): return _friend(nm) != null, 60.0)
	_check(main.race.ghosts.size() == 2 and Room.current.phase == "race", "three on the road")
	main._set_paused(true)
	_check(not paused and main._pause_ui.visible, "the pause menu does not stop it")
	main._set_paused(false)
	await _wait("everyone has loaded", func(): return Room.current.players.values().all(func(p): return p.loaded))

	if role == "host":
		main.world_map.set_pin(Vector2(815, 0)) # and drives off, far away from the others
		main._put_car(300, -3.0, 0.0, 0.0)
		await _wait("LATE has gone", func(): return _slot("LATE") == 0, 40.0)
		await create_timer(0.3).timeout
		_check(main.race.ghosts.size() == 1, "his car is gone too")
		await _wait("LATE again", func(): return _friend("LATE") != null, 60.0)
		var g := _friend("LATE")
		var from := g.global_position
		await _wait("LATE drives", func(): return _friend("LATE") and _friend("LATE").global_position.distance_to(from) > 15.0, 30.0)
		_check(true, "he is back and drives")
		await _wait("FAR beside us", func(): return _friend("FAR") and _friend("FAR").global_position.distance_to(main.car.global_position) < 40.0, 40.0)
		await create_timer(4.0).timeout
	elif role == "far":
		await _wait("the host's pin", func(): return main.world_map.pins().any(func(p): return p[0] == "HOST'S PIN" and p[1] == Vector2(815, 0)), 20.0)
		_check(true, "the host's pin is on our map")
		await _wait("the host far away", func(): return _friend("HOST").global_position.distance_to(main.car.global_position) > 1000.0, 20.0)
		main.world_map.open()
		var slot := _slot("HOST")
		main.world_map._list.get_children().filter(func(b): return "HOST" in b.text)[0].pressed.emit()
		await create_timer(1.0).timeout
		_check(main.race.goal == 0 and _friend("HOST").global_position.distance_to(main.car.global_position) < 40.0, "GO TO HOST (place %d): %.0f m from him" % [slot, _friend("HOST").global_position.distance_to(main.car.global_position)])
	else:
		main.menu.open("menu")
		_check(Room.current == null, "MAIN MENU leaves the room")
		await create_timer(1.5).timeout
		await _join()
		await _on_road()
		main = current_scene
		await _wait("both others", func(): return _friend("HOST") != null and _friend("FAR") != null, 30.0)
		await create_timer(1.0).timeout
		main.car.throttle_override = 1.0
		await create_timer(5.0).timeout
		main.car.throttle_override = 0.0
	if role != "host":
		await _wait("the end", func(): return Room.current == null or Room.current.away(), 60.0)
		await create_timer(0.3).timeout
		_check(current_scene.menu.page == "mp" and current_scene.menu.net_menu._status.text == "The host left" and current_scene.race == null, "the host leaves: back on the MULTIPLAYER page")
		current_scene.menu.open("menu")
		current_scene.menu._city_btn.pressed.emit()
		await create_timer(0.3).timeout
		await _wait("free drive", func(): return current_scene and current_scene.menu and current_scene.menu.page == "")
		_check(current_scene.race == null and current_scene.city.has_node("Traffic"), "a drive alone after it: traffic is back")
	print("PASS" if ok else "FAIL")
	if role == "host":
		current_scene.menu.open("menu")
		await create_timer(0.5).timeout
	quit()
