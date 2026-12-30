extends SceneTree
# One phone of a three-phone room; net_test.sh starts them.  Roles: host, far (guest over the bad network), near (guest that vanishes).
# The races are on VALLEY, DESERT and HIGHWAY (the northern map): three different scenes.
# Race 1: "near" loses its connection for a moment, all finish. Race 2: "near" sends junk and dies, "far" is without a network for
# 6.5 s. Race 3: the host dies.

const Room := preload("res://scripts/room.gd")
const Car := preload("res://scripts/car.gd")
const TRACKS := [0, 9, 3]
const SKIES := ["NIGHT", "FOG", "RAIN"]
var ok := true
var role := ""
var pilot := false
var step := Vector3.ZERO
var last := Vector3.INF
var jerk := 0.0
var worst := ""
var watch := false

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _wait(what: String, done: Callable, seconds := 25.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call():
		if Time.get_ticks_msec() > end:
			_check(false, "waited %d s for: %s" % [seconds, what])
			print("FAIL")
			quit(1)
			await create_timer(100.0).timeout
		await process_frame
	return true

func _initialize() -> void:
	role = OS.get_cmdline_user_args()[0]
	Engine.max_fps = 60
	_run.call_deferred()

func _process(_delta: float) -> bool:
	var main := current_scene
	if main and pilot and main.race:
		var car: VehicleBody3D = main.car
		var i := int(main._nearest(car.global_position).x)
		var aim: Vector2 = main._trk[(i + 5) % main._trk.size()] - Vector2(car.global_position.x, car.global_position.z)
		var f := Vector2(car.global_basis.z.x, car.global_basis.z.z)
		car.steer_override = clampf(-f.angle_to(aim) * 4.0, -1.0, 1.0)
		car.throttle_override = 1.0 if car.linear_velocity.length() < 30.0 else 0.01
	if main and watch and main.race:
		var g: Node3D = main.race.ghosts.values()[0]
		var p := g.global_position
		if last != Vector3.INF and g.linear_velocity.length() > 5.0:
			var now := (p - last) / maxf(_delta, 0.001) # m/s as drawn
			if step != Vector3.ZERO:
				var off: float = (now - g.linear_velocity).length()
				if off > jerk:
					jerk = off
					worst = "frame %d ms, %d ms past the newest state, clock off by %d ms" % [_delta * 1000.0, g._now - g._clock - g.delay - g._buf[-1][0], g._now - Time.get_ticks_usec() / 1000.0]
			step = now
		last = p
	return false

func _through_gates() -> void:
	var main := current_scene
	pilot = false
	while main.race._done == 0:
		main.race.put_car(main.race.gates[main._cp_next - 1], 0.0, 5.0)
		await create_timer(0.15).timeout

func _to_race(n: int) -> void:
	await _wait("race %d" % n, func(): return Room.current.round_n == n and current_scene and current_scene.race and Room.current.go_at > 0)
	_check(current_scene.race.ghosts.size() == Room.current.players.size() - 1, "race %d: %d other cars" % [n, current_scene.race.ghosts.size()])
	for slot in current_scene.race.ghosts:
		var g: Node3D = current_scene.race.ghosts[slot]
		var far: bool = Room.current.players[slot].name == "FAR"
		_check((g.find_child("Spoiler_3", true, false) != null) == far and g.tune.paint == (5 if far else 0), "race %d: %s drives here with its own parts" % [n, Room.current.players[slot].name])
	_check(Room.current.track == TRACKS[n - 1] and current_scene.race.line[0].distance_to(current_scene.car.global_position) < 60.0, "race %d is on %s" % [n, Room.Tracks.NAMES[Room.current.track]])

	_check(current_scene.weather.mode == SKIES[n - 1] and current_scene.hour == (0.5 if n == 1 else 10.0), "race %d: the sky of the host, %s, and the hour stands still" % [n, current_scene.weather.mode])
	_check(Room.current.laps == 2 and current_scene.race.gates.size() == [14, 14, 7][n - 1] and current_scene.map_name == Room.Tracks.map_of(Room.current.track), "race %d: %d laps chosen, %d gates, on the %s map" % [n, Room.current.laps, current_scene.race.gates.size(), current_scene.map_name])

func _ready_up() -> void:
	await create_timer(0.3).timeout
	if role == "host":
		Room.current.set_track(TRACKS[Room.current.round_n]) # another map every race
		Room.current.set_laps(2) # HIGHWAY has none
		Room.current.set_sky(SKIES[Room.current.round_n])
		await _wait("everyone ready", Room.current.can_start)
		current_scene.menu.net_menu._process(0.0)
		current_scene.menu.net_menu.start_btn.pressed.emit()
	else:
		current_scene.menu.net_menu.start_btn.pressed.emit()

func _run() -> void:
	root.size = Vector2i(1280, 720)
	Car.set_pick({host = 0, far = 6, near = 15}[role])
	if role == "far":
		Car.Tuning.fit(6, "spoiler", 3)
		Car.Tuning.fit(6, "paint", 5)
	Room.set_my_name(role.to_upper())
	change_scene_to_file("res://scenes/main.tscn")
	await _wait("menu", func(): return current_scene and current_scene.menu)
	current_scene.menu._net_btn.pressed.emit()
	var nm = current_scene.menu.net_menu
	if role == "host":
		nm.host_btn.pressed.emit()
	else:
		await _wait("the room in the list", func(): return nm.list.get_child_count() > 0 and nm.list.get_child(0) is Button)
		_check("HOST" in nm.list.get_child(0).text, "found: " + nm.list.get_child(0).text)
		if role == "far":
			nm.join("127.0.0.1", 24560)
		else:
			nm.list.get_child(0).pressed.emit()
	await _wait("three in the room", func(): return Room.current and Room.current.players.size() == 3)
	await _wait("the room page", func(): return current_scene.menu.page == "room")
	var cars: Array = Room.current.players.values().map(func(p): return [p.name, p.car])
	_check(["HOST", 0] in cars and ["FAR", 6] in cars and ["NEAR", 15] in cars, "names and cars: %s" % str(cars))

	await _ready_up()
	await _to_race(1)
	var main := current_scene
	_check(not main.has_node("Traffic") and main.find_children("*", "", false, false).all(func(c): return c.get_script() != main.Traffic), "no traffic")
	var from: Vector3 = main.car.global_position
	main.car.throttle_override = 1.0
	await _wait("two seconds to go", func(): return main.race.since_go() > -700)
	_check(from.distance_to(main.car.global_position) < 1.5, "held until GO (moved %.2f m)" % from.distance_to(main.car.global_position))
	main._set_paused(true)
	_check(not paused and main._pause_ui.visible, "the pause menu does not stop the race")
	main._set_paused(false)
	pilot = true
	await _wait("GO + 3 s", func(): return main.race.since_go() > 3000)
	watch = role == "far"
	if role == "near":
		Room.current.net.close()
		Room.current._gone(1)
		_check(Room.current.away(), "connection lost")
		await _wait("the way back into the race", func(): return not Room.current.away() and Room.current.why == "", 5.0)
		_check(Room.current.phase == "race" and Room.current.me > 1 and main.race.since_go() > 3000, "back in the race after %d ms, same clock" % (main.race.since_go() - 3000))
	await _wait("GO + 10 s", func(): return main.race.since_go() > 10000)
	watch = false
	if role == "far":
		_check(jerk < 3.0, "the host's car is drawn at its own speed: at most %.1f m/s off at 108 km/h (%s)" % [jerk, worst])
	var g: Node3D = main.race.ghosts.values()[0]
	_check(g.visible and g.global_position.distance_to(from) > 100.0, "sees the others drive")
	if role == "far": # a push only this phone knows of, far too small to feel
		main.race.ghosts[1].given = Vector3(10.0, -4.0, 2.0)
		main.race.ghosts[1].given_at = main.race._now
	elif role == "host":
		var slot: int = Room.current.players.keys().filter(func(s): return Room.current.players[s].name == "FAR")[0]
		await _wait("the push from FAR", func(): return main.race.ghosts[slot]._taken == Vector3(10.0, -4.0, 2.0), 5.0)
		_check(true, "a crash that only the other phone saw arrives")
	await create_timer({host = 1.5, far = 0.0, near = 0.7}[role]).timeout
	await _through_gates()
	await _wait("results", func(): return Room.current.phase == "lobby" and main.race._shown)
	var res: Array = Room.current.results
	_check(res.size() == 3 and res.all(func(r): return r[2] > 10000) and res[0][1] == "FAR", "results %s" % str(res))
	main.menu.open("room")

	await _ready_up()
	await _to_race(2)
	main = current_scene
	if role == "near":
		for junk in [PackedByteArray([1]), PackedByteArray([28, 0, 0, 0, 255, 255, 255, 127]), var_to_bytes(["done", "x"]), var_to_bytes([]), var_to_bytes(["hi"]),
				var_to_bytes(["room", 1, 2, 3, 4, {}, []]), var_to_bytes(["car", 999]), var_to_bytes(["done", -5]), var_to_bytes({}), var_to_bytes(["me", 1]), var_to_bytes(["me", 1 << 40, -5, 9, 9, 2, -1, 1 << 50]), var_to_bytes(["me", "a", 0, 0, 0, 0, 0, 0])]:
			Room.current.net.send(1, junk)
		var bad := PackedByteArray()
		bad.resize(46)
		bad.fill(255)
		Room.current.net.send(1, bad)
		await _wait("GO + 1 s", func(): return main.race.since_go() > 1000)
		print("PASS" if ok else "FAIL")
		await create_timer(0.2).timeout
		OS.kill(OS.get_process_id())
	await _wait("GO + 2 s", func(): return main.race.since_go() > 2000)
	if role == "far":
		var u := PacketPeerUDP.new()
		u.connect_to_host("127.0.0.1", 24560)
		u.put_packet("DARK".to_ascii_buffer())
		await _wait("the silence to be noticed", func(): return Room.current.away(), 8.0)
		await _wait("the way back into the race", func(): return not Room.current.away() and Room.current.why == "", 9.0)
		print("  ok   no network for 6.5 s: back at GO + %d ms" % main.race.since_go())
	await _through_gates()
	await _wait("results without NEAR", func(): return Room.current.phase == "lobby", 20.0)
	res = Room.current.results
	_check(res.size() == 3 and res[2][1] == "NEAR" and res[2][2] == 0 and res[1][2] > 0 and Room.current.players.size() == 2, "a phone that vanished: %s" % str(res))
	main.menu.open("room")

	await _ready_up()
	await _to_race(3)
	if role == "host":
		await create_timer(1.0).timeout
		print("PASS" if ok else "FAIL")
		await create_timer(0.2).timeout
		OS.kill(OS.get_process_id())
	await _wait("the host to be missed", func(): return current_scene.menu.page == "mp", 16.0) # dies at GO - 3 s
	_check(Room.current == null and current_scene.menu.net_menu._status.text == "The host left" and current_scene.race == null, "host gone: back on the MULTIPLAYER page")
	current_scene.menu.open("menu")
	current_scene.menu._city_btn.pressed.emit()
	await create_timer(0.3).timeout
	await _wait("free drive", func(): return current_scene and current_scene.menu and current_scene.menu.page == "")
	_check(current_scene.race == null and current_scene.city.has_node("Traffic"), "free drive after a race: traffic is back")
	print("PASS" if ok else "FAIL")
	quit()
