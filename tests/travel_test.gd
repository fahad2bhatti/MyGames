extends SceneTree
# One world: city -> tunnel -> northern road and back, the far end of the northern road -> desert and back, in one scene. The
# next region is built while the car drives: a toll bar holds it until then. Nothing may jump at a border, and there is ground
# everywhere. In a delivery the city's northern gate is shut.
#   godot --headless --fixed-fps 60 --path . --script res://tests/travel_test.gd        -- north | desert | home | ahead runs one part
const SLOW := 33.0 # ms: a longer frame can be felt
var ok := true
var main: Node
var car: RigidBody3D
var scene: Node

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _begin(map: String, page := "") -> void: # as if one of the cards of FREE DRIVE had been chosen
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", map)
	cfg.save("user://map.cfg")
	var menu := load("res://scripts/menu.gd")
	menu.page = page
	menu.mode = ""
	change_scene_to_file("res://scenes/main.tscn")
	for i in 10:
		await process_frame
	main = current_scene
	scene = main
	car = main.car

func _run() -> void:
	var part := OS.get_cmdline_user_args()
	if part.is_empty() or "north" in part:
		await _north()
	if part.is_empty() or "desert" in part:
		await _desert()
	if part.is_empty() or "home" in part:
		await _home()
	if part.is_empty() or "ahead" in part:
		await _ahead()
	print("PASS" if ok else "FAIL")
	quit()

func _built(nm: String) -> bool: # waits for it while the car stands; the longest frame meanwhile
	var last := Time.get_ticks_usec()
	var from := Time.get_ticks_msec()
	var worst := 0.0
	while not main.regions.built.has(nm) and Time.get_ticks_msec() - from < 90000:
		await process_frame
		worst = maxf(worst, (Time.get_ticks_usec() - last) / 1000.0)
		last = Time.get_ticks_usec()
	_check(main.regions.built.has(nm) and worst < SLOW, "%s built in %.1f s, longest frame %.0f ms, longest slice of nodes %.0f ms" % [nm, (Time.get_ticks_msec() - from) / 1000.0, worst, main.regions.slowest])
	return main.regions.built.has(nm)

# Drives along path at up to `speed` m/s and watches: ground under the car, no jump of place, speed, camera, sky or haze, no
# frame that can be felt, and always the same scene.
func _drive(what: String, path: PackedVector3Array, speed: float) -> void:
	var way := (path[1] - path[0]).normalized()
	main._set_car(path[0] - Vector3.UP * 0.4, Vector2(way.x, way.z).normalized(), speed * 0.7, way.y)
	main._cam_ready = false
	for i in 5:
		await physics_frame
	var at := 0
	var t := 0
	var hole := 0
	var kick := 0.0
	var jump := 0.0
	var eye := 0.0
	var air := 0.0
	var longest := 0.0
	var worst := 0.0
	var worst_at := ""
	var was := car.global_position
	var v0 := car.linear_velocity
	var cam0: Vector3 = main.cam.global_position - was
	var sky0: Array = _air()
	var region: String = main.map_name
	var seen := [region]
	var last := Time.get_ticks_usec()
	while at < path.size() - 1 and t < 60 * 60 and current_scene == scene:
		t += 1
		await physics_frame
		await process_frame
		var now := Time.get_ticks_usec()
		if (now - last) / 1000.0 > worst:
			worst = (now - last) / 1000.0
			worst_at = "%s, z %.0f" % [main.map_name, car.global_position.z]
		last = now
		var p := car.global_position
		var v := car.linear_velocity
		if main.map_name != seen[-1]:
			seen.append(main.map_name)
		while at < path.size() - 1 and Vector2(path[at].x - p.x, path[at].z - p.z).length() < 5.0 + v.length() * 0.35:
			at += 1
		var aim := path[at] - p
		var turn: float = car.global_basis.z.signed_angle_to(Vector3(aim.x, 0, aim.z), Vector3.UP)
		car.steer_override = clampf(2.0 * sin(turn) / maxf(Vector2(aim.x, aim.z).length(), 1.0) * car._wheelbase / maxf(car.steer_lock, 0.001), -1.0, 1.0)
		car.throttle_override = 1.0 if v.length() < speed else 0.0
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.5, p + Vector3.DOWN * 3.0, 0xffffffff, [car.get_rid()])
		hole += int(car.get_world_3d().direct_space_state.intersect_ray(q).is_empty())
		if t > 30:
			jump = maxf(jump, p.distance_to(was) - maxf(v.length(), v0.length()) / 60.0)
			kick = maxf(kick, (v - v0).length() * 60.0)
			eye = maxf(eye, (main.cam.global_position - p).distance_to(cam0))
			var sky := _air()
			for i in sky.size():
				air = maxf(air, absf(sky[i] - sky0[i]))
			sky0 = sky
		else:
			sky0 = _air()
		cam0 = main.cam.global_position - p
		was = p
		v0 = v
	car.throttle_override = 0.0
	car.steer_override = 0.0
	_check(at >= path.size() - 1 and current_scene == scene, "%s: %s in %.0f s, the same scene" % [what, " -> ".join(seen), t / 60.0])
	_check(seen.size() == 2, "   one border crossed")
	_check(hole == 0 and jump < 0.05 and kick < 40.0, "   ground everywhere (%d holes), no jump (%.3f m), hardest kick %.0f m/s2" % [hole, jump, kick])
	_check(eye < 0.6 and air < 0.03, "   camera (%.2f m a frame), light and haze (%.3f) change slowly" % [eye, air])
	_check(worst < SLOW, "   longest frame %.0f ms (%s)" % [worst, worst_at])

func _air() -> Array:
	var w: Node = main.weather
	var top: Variant = w._sky.get_shader_parameter("top_col")
	if top == null:
		top = w.FAIR.top
	return [main._sun.light_energy, main._sun.rotation_degrees.x / 60.0, main._sun.light_color.b, main._env.fog_light_color.r, main._env.fog_light_color.b, main._env.fog_density * 100.0, main._env.fog_sky_affect,
		main._env.ambient_light_energy, main._env.ambient_light_sky_contribution, top.r, top.b]

func _lane(points: Array, off: float) -> PackedVector3Array: # off m to the right of a line
	var out := PackedVector3Array()
	for i in points.size():
		var d: Vector3 = points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]
		out.append(points[i] + Vector3(-d.z, 0, d.x).normalized() * off + Vector3.UP * 0.4)
	return out

func _held(what: String, from: Vector3, way: Vector2, z: float, says: String) -> void: # at a toll bar that is still down
	main._set_car(from, way, 30.0)
	car.throttle_override = 1.0
	for i in 300:
		await physics_frame
	car.throttle_override = 0.0
	var left := (car.global_position.z - z) * signf(from.z - z)
	_check(left > 1.0 and left < 40.0 and car.linear_velocity.length() < 3.0, "%s: held %.1f m before the bar" % [what, left])
	_check(main.lap_label.is_visible_in_tree() and main.lap_label.text == says + " IS LOADING...", "   and told why: %s" % main.lap_label.text)

func _tunnel(back: bool) -> PackedVector3Array:
	var line := [Vector3(main.city.north_mouth().x if main.city else main.borders._lines[0][0].x, 40.0, -3885.0)] + Array(main.borders._lines[0])
	var r: PackedFloat32Array = main.borders.Data.road()
	for i in range(1, 110):
		line.append(Vector3(r[3 * i], r[3 * i + 2], r[3 * i + 1]))
	if back:
		line.reverse()
	return _lane(line, 5.0)

func _sand(back: bool) -> PackedVector3Array:
	var r: PackedFloat32Array = main.borders.Data.road()
	var line := []
	for i in range(r.size() / 3 - 80, r.size() / 3 - 1):
		line.append(Vector3(r[3 * i], r[3 * i + 2], r[3 * i + 1]))
	line.append_array(Array(main.borders._lines[1]).slice(0, -6))
	if back:
		line.reverse()
	return _lane(line, 3.0)

func _reset(what: String, at: Vector3, face: Vector2) -> void:
	main._set_car(at, face, 0.0)
	main._respawn()
	for i in 40:
		await physics_frame
	var f := Vector2(car.global_basis.z.x, car.global_basis.z.z)
	_check(main.borders.on(car.global_position) >= 0 and car.global_position.distance_to(at) < 25.0 and f.dot(face) > 0.8 and car._grip > 0.95 and not main._off_label.visible, "RESET CAR %s: on the road again, %.0f m away" % [what, car.global_position.distance_to(at)])

func _north() -> void:
	await _begin("open")
	_check(main.city != null and main.roam and not main.regions.built.has("north"), "free drive in the city")
	var l: PackedVector3Array = main.borders._lines[0]
	await _held("tunnel, the northern road is not built yet", l[50] + Vector3(5, 0, 0), Vector2(0, -1), main.borders.BORDER[0], "NORTHERN ROAD")
	if not await _built("north"):
		return
	await create_timer(4.0).timeout # the bar goes up
	await _drive("through the tunnel at 100 km/h", _tunnel(false), 28.0)
	_check(main.north != null and main.city == null and main.weather.mode == "CLIMB", "on the northern road, its weather")
	await _reset("in the tunnel", l[l.size() - 20] + Vector3(-4, 0.5, 0), Vector2(0, 1))
	main._restart()
	_check(absf(main._nearest(car.global_position).x - main.north.START) < 2.0, "RESTART on the northern road: outside its tunnel")
	await _drive("back at 200 km/h", _tunnel(true), 55.0)
	_check(main.city != null and main.north == null and main.city.where(car.global_position).x == main.city.TOWN, "back in the city")
	main._restart()
	_check(car.global_position.distance_to(main.city.start()[0]) < 3.0, "RESTART in the city: at the garage")
	main.roam = false # as in a delivery
	var m: Vector2 = main.city.north_mouth()
	main._set_car(Vector3(m.x + 6.0, main.city.Y, m.y + 45.0), Vector2(0, -1), 15.0)
	car.throttle_override = 1.0
	for i in 300:
		await physics_frame
	car.throttle_override = 0.0
	_check(car.global_position.z > m.y - 2.0 and main.map_name == "open", "shut in a delivery: the car stands %.1f m before it" % (car.global_position.z - m.y))

func _ahead() -> void: # FREE ROAM builds the northern road from the room's page on, and START does not throw it away
	var Room: GDScript = load("res://scripts/room.gd")
	var Regions: GDScript = load("res://scripts/regions.gd")
	for done: bool in [false, true]: # START while it is still being built, and after
		await _begin("open", "mp")
		var room: Node = Room.enter(self)
		room.set_physics_process(false)
		room.hosting = true
		room.me = 1
		room.players[1] = room._player("HOST", 0)
		room.set_track(Room.Tracks.ROAM)
		for i in 60:
			await process_frame
		var work: Object = Regions._ahead
		_check(main.menu.page == "room" and paused and work != null and work.thread.is_alive(), "the room's page has begun the northern road")
		while done and work.thread.is_alive():
			await process_frame
		room.start()
		while current_scene == null or current_scene == scene:
			await process_frame
		for i in 3:
			await process_frame
		main = current_scene
		_check(main.race != null and main.roam and main.regions._work == work and Regions._ahead == null and Regions._left.is_empty(), "START%s takes it over" % (" long after" if done else ""))
		var from := Time.get_ticks_msec()
		await _built("north")
		_check(main.borders.shut(main.borders._bars[0]).disabled and (not done or Time.get_ticks_msec() - from < 8000), "   the bar opens")
	Room.drop()
	await _begin("open")
	var begun: Object = main.regions._work
	await _begin("open")
	_check(begun != null and main.regions._work == begun, "a drive goes on with what the one before it had begun")
	await _begin("open", "menu")
	main.menu.mode = "story"
	main.menu.open("")
	paused = false # the card of the chapter holds the drive
	for i in 3:
		await process_frame
	_check(not main.roam and Regions._ahead == null and main.regions._work == null and not main.regions.built.has("north"), "a story drive lets it go")

func _desert() -> void:
	await _begin("north")
	var l: PackedVector3Array = main.borders._lines[1]
	var i := 0
	while l[i].z > main.borders.BORDER[1] + 60.0:
		i += 1
	await _held("sand, the desert is not built yet", l[i], Vector2(0, -1), main.borders.BORDER[1], "DESERT")
	if not await _built("desert"):
		return
	await create_timer(4.0).timeout
	await _drive("down into the desert at 100 km/h", _sand(false), 28.0)
	_check(main.desert != null and main.weather.mode == "CLEAR", "in the desert, its weather")
	await _reset("on the road over the sand", l[-90] + Vector3(-9, 0.5, 0), Vector2(0, 1))
	await _drive("back up at 200 km/h", _sand(true), 55.0)
	_check(main.north != null and main.desert == null, "back on the northern road")

func _home() -> void: # from the north, where the city has to be built behind the car's back
	await _begin("north")
	var l: PackedVector3Array = main.borders._lines[0]
	main.set_traffic(3) # chosen on the northern road, which has none
	await _held("tunnel, the city is not built yet", l[l.size() - 25], Vector2(0, 1), main.borders.BORDER[0], "CITY")
	if not await _built("open"):
		return
	_check(main.has_node("ValleyTraffic") and main.get_node("ValleyTraffic").vehicles.size() == 10, "with its traffic")
	await create_timer(4.0).timeout
	await _drive("into the city at 100 km/h", _tunnel(true), 28.0)
	_check(not main._gate.is_visible_in_tree(), "no checkpoint gate in free drive, though home was built from outside")
	for i in 120:
		await physics_frame
	_check(main.city != null and main.city.get_node("Traffic").vehicles.any(func(v) -> bool: return v.body.linear_velocity.length() > 2.0), "the city lives: its traffic drives")
	for level: int in [1, 0, 2]: # chosen on the northern road while home stands
		main.regions.cross("north")
		main.set_traffic(level)
		main.regions.cross("open")
		_check([main.get_node("ValleyTraffic").vehicles.size(), main.city.get_node("Traffic").vehicles.size()] == [[], [3, 12], [5, 24]][level] if level else not main.has_node("ValleyTraffic") and not main.city.has_node("Traffic"),
				"TRAFFIC: %s, chosen on the northern road, is there at home" % main.Gfx.traffic_name())
	var police: Node = main.city.get_node("Traffic").police
	main.roam = true
	police.report("light", "RED LIGHT", 300, "")
	await physics_frame
	await physics_frame
	_check(police._main == main and police._ui.is_inside_tree() and police._chip.visible, "and its police")
	police.reset()
