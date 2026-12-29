extends SceneTree
# From Islamabad to Passu (scripts/pak.gd): asphalt all along every road, rails that hold, boards that can be read, tunnels one
# drives through into the next place, and regions that are freed once they are far behind.
#   godot --headless --fixed-fps 60 --path . --script res://tests/pak_test.gd -- road murree     (one place)
#   ... -- drive naran 1      (from one end to the other, 1 north, -1 south)
#   ... -- cross murree 1     (through the tunnel into the next place; -1 the one before)
#   ... -- free murree 1      (a place far behind goes)
const Pak := preload("res://scripts/pak.gd")
var main: Node
var car: RigidBody3D
var land: Node3D
var ok := true
var part := OS.get_cmdline_user_args()

func _initialize() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", part[1] if part.size() > 1 else "motorway")
	cfg.save("user://map.cfg")
	load("res://scripts/car.gd").set_pick(4) # STREET COUPE: the slowest, for beginners
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _run() -> void:
	await process_frame
	paused = false
	car = main.car
	land = main.own
	main.roam = true
	main._restart()
	for i in 60:
		await physics_frame
	await call("_" + (part[0] if part else "road"))
	var cfg := ConfigFile.new() # the tests after this one expect the valley
	cfg.set_value("map", "name", "open")
	cfg.save("user://map.cfg")
	load("res://scripts/car.gd").set_pick(0)
	print("PASS" if ok else "FAIL")
	quit()

func _ray(a: Vector3, b: Vector3) -> Dictionary:
	return main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 0xffffffff, [car.get_rid()]))

func _road() -> void:
	var n: int = land.half.size()
	_check(not land.lost(car.global_position) and absf(land.guard(car.global_position)[1]) < land.guard(car.global_position)[2], "a drive starts on the road")
	var bad := []
	var open := []
	for i in range(1, n - (1 if land.ends.size() == 2 else 8), 2): # Passu ends at a block
		for off: float in [-0.92, -0.5, 0.06, 0.5, 0.92]:
			var p: Vector3 = land.on(i, off * land.half[i])
			var hit := _ray(p + Vector3(0.013, 3.0, 0.017), p + Vector3(0.013, -2.0, 0.017))
			if hit.is_empty() or absf(hit.position.y - p.y) > 0.25 or not str(hit.collider.get_parent().name).begins_with("Road"):
				bad.append([i, off, hit.position.y - p.y if hit else INF, hit.collider.get_parent().name if hit else ""])
		if i % 6 == 1:
			for s: float in [1.0, -1.0]: # a car must not get out anywhere
				var hit := _ray(land.on(i, s * land.half[i] * 0.8, 1.2), land.on(i, s * (land.half[i] + 6.0), 1.2))
				if hit.is_empty():
					open.append([i, s])
	_check(bad.is_empty(), "asphalt under all %d points of the road %s" % [n, bad.slice(0, 5)])
	_check(open.is_empty(), "a wall on both sides all along %s" % [open.slice(0, 5)])
	var steep := 0.0
	for i in n - 1:
		steep = maxf(steep, absf(main._trk_y[i + 1] - main._trk_y[i]) / 3.0)
	_check(steep < 0.14, "never steeper than %.0f %%" % (steep * 100.0))
	for e: Dictionary in land.ends: # the portals look at who comes, and nothing hangs before them
		var out: Vector3 = (e.line[e.mouth] - e.line[e.mouth + 1]).normalized()
		var portal: Node3D = main.find_children("Portal*", "MeshInstance3D", true, false).filter(func(n: Node) -> bool: return n.name != &"Portal slope").reduce(func(a: Node3D, b: Node3D) -> Node3D: return a if a.global_position.distance_to(e.line[e.mouth]) < b.global_position.distance_to(e.line[e.mouth]) else b)
		_check(portal.global_position.distance_to(e.line[e.mouth]) < 2.0 and portal.global_basis.z.normalized().dot(out) > 0.95, "the tunnel to %s opens towards the road" % e.title)
	# boards: nothing between them and who comes along, and both directions have them
	var boards := land.find_children("Board*", "MeshInstance3D", true, false)
	var hidden := []
	for b: MeshInstance3D in boards:
		var face := b.global_basis.z
		var low := false # a corner of it in the hillside
		for x: float in [-0.48, 0.48]:
			var q: Vector3 = b.global_transform * Vector3(x * b.mesh.get_aabb().size.x, 0, 0.1)
			low = low or land.ground(q) > q.y + 2.0
		if low:
			hidden.append(b.global_position.round())
			continue
		var eye: Vector3 = b.global_position + Vector3.UP * 2.4 + face * 35.0
		eye.y = maxf(eye.y, b.global_position.y + 1.5)
		var hit := _ray(eye, b.global_position + Vector3.UP * 2.6 + face * 0.4)
		if hit and str(hit.collider.get_parent().name).begins_with("Road") or land.ground(b.global_position + face * 12.0) > b.global_position.y + 3.0 and b.global_position.y < land.ground(b.global_position) + 5.0:
			hidden.append(b.global_position.round())
	_check(boards.size() > 30 and hidden.size() < boards.size() * 0.05, "%d boards, hidden by the ground: %d %s" % [boards.size(), hidden.size(), hidden.slice(0, 4)])
	for way: int in [1, -1]:
		var row: Array = land.ahead(land._open[0] + 40 if way > 0 else land._open[1] - 40, way)
		print("       to the %s: %s" % ["north" if way > 0 else "south", row])
		_check(row.size() >= 1, "boards know what lies ahead")
	main.car.global_position = land.on(n / 2, land.half[n / 2] + 30.0, 4.0)
	_check(land.lost(car.global_position), "over the rail is off the track")

func _drive() -> void:
	var way := int(part[2])
	await _go(way, false)

# The car drives itself; `on`: through the tunnel at the end.
func _go(way: int, on: bool) -> void:
	var n: int = land.half.size()
	var i: int = land._open[0] + 10 if way > 0 else land._open[1] - 10
	if on:
		i = land._open[1] - 60 if way > 0 else land._open[0] + 60
	var at: Array = land._lane(i, way)
	main._set_car(at[0], at[1], 0.0, at[2])
	var from := Time.get_ticks_msec()
	var frames := 0
	var top := 0.0
	var stuck := 0
	var hits := 0
	var worst := 0.0
	var began: String = main.map_name
	var last := Time.get_ticks_usec()
	while frames < 60 * 900:
		var here: Node3D = main.own
		var m: int = here.half.size()
		var near: Vector2 = main._nearest(car.global_position)
		i = int(near.x)
		var speed := car.linear_velocity.length()
		var limit := 34.0 if here.place != "motorway" else 70.0
		for k in range(2, 40): # a bend within braking distance decides
			var a := clampi(i + k * way, 2, m - 3)
			var bend: float = absf((main._trk[a] - main._trk[a - 2]).angle_to(main._trk[a + 2] - main._trk[a])) / 6.0
			limit = minf(limit, sqrt(8.5 / maxf(bend, 0.0004) + 2.0 * 5.0 * maxf(k * 3.0 - 8.0, 0.0)))
		var j := i + (3 + int(speed * 0.16)) * way
		var aim: Vector3 = here.on(clampi(j, 0, m - 1), -way * here.half[clampi(j, 0, m - 1)] * 0.45)
		if j < 0 or j >= m: # into the next place
			var e: Dictionary = here.ends[1 if way > 0 else 0]
			aim = e.line[-1] + (e.line[-1] - e.line[-2]).normalized() * 14.0
		var to: Vector3 = car.global_transform.affine_inverse() * aim
		car.steer_override = clampf(atan2(to.x, to.z) * 2.2, -1.0, 1.0)
		car.throttle_override = 1.0 if speed < limit - 1.0 else 0.0
		car.brake_override = clampf((speed - limit) * 0.25, 0.0, 1.0)
		await physics_frame
		worst = maxf(worst, (Time.get_ticks_usec() - last) / 1000.0)
		last = Time.get_ticks_usec()
		frames += 1
		top = maxf(top, speed)
		hits += int(car.rail_contact)
		stuck = stuck + 1 if speed < 1.0 and frames > 240 else 0
		if stuck > 300 or main._off_t > 0.5 or car.global_basis.y.y < 0.5:
			_check(false, "stopped at point %d of %s, %s, %.0f km/h, off %.1f, up %.1f" % [i, main.map_name, car.global_position, speed * 3.6, main._off_t, car.global_basis.y.y])
			return
		if not on and (way > 0 and i > land._open[1] - 12 or way < 0 and i < land._open[0] + 12):
			break
		if on and main.map_name != began and here != main.own:
			land = main.own
		if on and main.map_name != began and (way > 0 and i > land._open[0] + 40 or way < 0 and i < land._open[1] - 40):
			break
	_check(frames < 60 * 900 and hits < frames * 0.05, "%s%s in %.0f s, top %.0f km/h, against the rail %.1f s, now in %s, longest step %.0f ms (%.0f s of computing)" % [began, " to the north" if way > 0 else " to the south", frames / 60.0, top * 3.6, hits / 60.0,
		main.map_name, worst, (Time.get_ticks_msec() - from) / 1000.0])

func _cross() -> void:
	var way := int(part[2])
	var to: String = land.ends[1 if way > 0 else 0].to
	var here: String = main.map_name
	var at: Array = land._lane(land._open[1] - 90 if way > 0 else land._open[0] + 90, way)
	main._set_car(at[0], at[1], 0.0, at[2])
	car.freeze = true
	var from := Time.get_ticks_msec()
	while not main.regions.built.has(to) and Time.get_ticks_msec() - from < 100000:
		await physics_frame
	_check(main.regions.built.has(to), "%s built in %.1f s, longest slice %.1f ms" % [to, (Time.get_ticks_msec() - from) / 1000.0, main.regions.slowest])
	car.freeze = false
	if to == "islamabad": # its town has no road for _go(): just through the tunnel
		return
	await _go(way, true)
	_check(main.map_name == to, "through the tunnel from %s into %s" % [here, main.map_name])
	_check(main.regions._shown[here] == (1 if main.own.to_border(car.global_position, here) < 400.0 else 0), "only the tunnel of the last place is left to see")

func _free() -> void: # Murree to the far end of Nathia Gali: Murree goes
	var before: float = Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6
	await _cross()
	var full: float = Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6
	var at: Array = main.own._lane(main.own.half.size() - 300, 1.0)
	main._set_car(at[0], at[1], 0.0, at[2])
	car.freeze = true
	var worst := 0.0
	for i in 900:
		var t := Time.get_ticks_usec()
		await physics_frame
		worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
		if not main.regions.built.has("murree") and main.regions._waste.is_empty():
			break
	var after: float = Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6
	_check(not main.regions.built.has("murree") and main.regions._waste.is_empty(), "Murree is freed: %.0f MB alone, %.0f with the next, %.0f now; longest frame %.0f ms" % [before, full, after, worst])
	_check(not load("res://scripts/borders.gd").shut(main.own.ends[0].bar).disabled, "and its bar is down again")
