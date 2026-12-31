extends SceneTree
# The desert: road under the wheels and the sand below it, what is drawn is what is solid, nothing in the way, a canyon rail
# that holds, sand that grips less, a way back from the map's edge, the pond and the heights, its own weather, and a lap.
#   godot --headless --fixed-fps 60 --path . --script res://tests/desert_test.gd        -- land | walls | lost | weather | storm | tracks | town | streets | folk | things | body | lap [car] runs one part
var main: Node
var car: RigidBody3D
var land: Node3D
var ok := true

func _initialize() -> void:
	var part := OS.get_cmdline_user_args()
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", "desert")
	cfg.save("user://map.cfg")
	cfg = ConfigFile.new()
	cfg.set_value("car", "i", int(part[1]) if part.size() > 1 else 4)
	cfg.save("user://car.cfg")
	cfg = ConfigFile.new()
	cfg.set_value("weather", "name", "RAIN") # left behind by another map
	cfg.save("user://weather.cfg")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()

func _check(name: String, good: bool, info: String) -> void:
	print(("  ok   " if good else "  FAIL ") + name + ": " + info)
	ok = ok and good

func _run() -> void:
	await process_frame
	paused = false
	car = main.car
	land = main.desert
	main.roam = true
	main._restart()
	for i in 30:
		await physics_frame
	var part := OS.get_cmdline_user_args()
	for p in ["land", "walls", "lost", "weather", "storm", "tracks", "town", "streets", "folk", "things", "body", "lap"]:
		if part.is_empty() or p in part:
			await call("_" + p)
	var cfg := ConfigFile.new() # the tests after this one expect the valley
	cfg.set_value("map", "name", "open")
	cfg.save("user://map.cfg")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://weather.cfg"))
	cfg = ConfigFile.new()
	cfg.set_value("car", "i", 0)
	cfg.save("user://car.cfg")
	print("PASS" if ok else "FAIL")
	quit()

func _point(i: float, off: float) -> Vector3:
	var n: int = main._trk.size()
	var a := posmod(int(floorf(i)), n)
	var b := (a + 1) % n
	var f: Vector2 = main._tangent(a)
	var c: Vector2 = main._trk[a].lerp(main._trk[b], i - floorf(i)) + Vector2(f.y, -f.x) * off
	return Vector3(c.x, lerpf(main._trk_y[a], main._trk_y[b], i - floorf(i)), c.y)

func _world(line: PackedVector3Array) -> PackedVector3Array: # the desert's scripts count from its own middle
	return Transform3D(Basis.IDENTITY, land.AT) * line

func _down(p: Vector3, up: float, low: float) -> Dictionary:
	return main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0.013, up, 0.017), p + Vector3(0.013, -low, 0.017), 0xffffffff, [car.get_rid()]))

func _land() -> void:
	var n: int = main._trk.size()
	var bad := []
	var spots := 0
	for k in n * 2:
		for o: float in [0.0, 3.0, -3.0, 5.8, -5.8, 7.0, -7.0]:
			var p := _point(k * 0.5, o)
			var hit := _down(p, 5.0, 5.0)
			var nm := "nothing" if hit.is_empty() else str(hit.collider.get_parent().name)
			spots += 1
			if not (nm.begins_with("Road" if absf(o) < 6.0 else "Shoulder") or absf(o) > 6.0 and nm.begins_with("RoadTown")) or absf(hit.position.y - p.y) > 0.12 or land.ground(p) > p.y - 0.1:
				bad.append([nm, k * 0.5, o])
	_check("asphalt, then gravel, the sand below both", bad.is_empty(), "%d of %d spots wrong %s" % [bad.size(), spots, str(bad.slice(0, 4))])
	# nothing solid over the road up to 5 m, and none of the things on it
	bad = []
	var box := BoxShape3D.new()
	box.size = Vector3(17.0, 4.0, 6.0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.exclude = [car.get_rid()]
	for i in n:
		var f: Vector2 = main._tangent(i)
		q.transform = Transform3D(Basis(Vector3.UP, atan2(f.x, f.y)), _point(i, 0.0) + Vector3.UP * 3.4)
		for hit in main.get_world_3d().direct_space_state.intersect_shape(q, 8):
			bad.append([str(hit.collider.name), i])
	_check("nothing stands on the road", bad.is_empty(), str(bad.slice(0, 4)))
	# the drawn sand and the solid sand
	bad = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for k in 3000:
		var p: Vector3 = Vector3(rng.randf_range(-1490, 1490), 0, rng.randf_range(-1490, 1490)) + land.AT
		p.y = land.ground(p + Vector3(0.013, 0, 0.017)) # where _down looks
		var hit := _down(p, 1.0, 1.0)
		if hit.is_empty() or (hit.position.y < p.y - 0.05):
			bad.append([p.snappedf(1.0), hit.get("position", Vector3.ZERO).y])
	_check("solid ground everywhere", bad.is_empty(), "%d of 3000 %s" % [bad.size(), str(bad.slice(0, 4))])
	var steep := 0.0
	var tight := INF
	for i in n:
		steep = maxf(steep, absf(main._slope(i)))
		tight = minf(tight, main._trk[i].distance_to(main._trk[(i + 1) % n]) / maxf(absf(main._tangent(i).angle_to(main._tangent((i + 1) % n))), 1e-5))
	_check("the road can be driven", steep < 0.12 and tight > 35.0, "steepest %.1f %%, tightest bend %.0f m" % [steep * 100.0, tight])

func _walls() -> void:
	var worst := 0.0
	var count := 0
	for i in range(0, main._trk.size(), 23):
		if land._rail[i] <= 0.0 or land._rail[i] > 11.5:
			continue
		for side: float in [1.0, -1.0]:
			main._put_car(i, 0.0, side * deg_to_rad(28.0), 40.0)
			count += 1
			car.throttle_override = 1.0
			for k in 100:
				await physics_frame
				worst = maxf(worst, absf(main._radial_off(car.global_position)))
			car.throttle_override = 0.0
	_check("the canyon holds the car at 144 km/h", worst < 11.6 and count > 12, "%d tries, furthest %.1f m from the middle, rock from 12.4" % [count, worst])
	# grip: the same bend of the wheel on sand and on asphalt
	var turned := []
	for off: float in [-3.0, 60.0]:
		main._put_car(80, off, 0.0, 0.0)
		car.global_position.y = land.ground(car.global_position) + 0.8
		for k in 30:
			await physics_frame
		car.linear_velocity = car.global_basis.z * 22.0
		car.throttle_override = 0.4
		for k in 40:
			await physics_frame
		turned.append(car._grip)
	car.throttle_override = 0.0
	_check("sand grips less than the road", turned[0] > 0.99 and turned[1] < 0.75, "%s" % str(turned))

func _back_on_road(what: String, at: Vector3, frames: int) -> void:
	main._set_car(at, Vector2(1, 0), 0.0)
	await physics_frame
	await physics_frame
	var off0: float = absf(main._radial_off(car.global_position))
	for k in frames:
		await physics_frame
	var off: float = absf(main._radial_off(car.global_position))
	_check(what, off < 8.0 and absf(car.global_position.y - _point(main._nearest(car.global_position).x, 0.0).y) < 2.0, "%.0f m from the road, then %.1f" % [off0, off])

func _lost() -> void:
	var edge: Vector3 = Vector3(0, 0, 1450) + land.AT
	edge.y = land.ground(edge) + 0.5
	await _back_on_road("beyond the edge: back on the road", edge, 260)
	var r: Rect2 = land.Data.POND
	var deep: Vector3 = Vector3(r.get_center().x, 0, r.get_center().y) + land.AT
	deep.y = land.ground(deep) + 0.5
	_check("the pond is deep in the middle", deep.y < land.Data.WATER - 1.0, "%.1f m" % (land.Data.WATER - deep.y + 0.5))
	await _back_on_road("in the pond: back on the road", deep, 260)
	var under: Vector3 = Vector3(200, 0, 300) + land.AT
	await _back_on_road("under the ground: back on the road", under + Vector3.UP * (land.ground(under) - 9.0), 30)
	# on the sand it may stay, and the nearest road follows it across the map
	var free: Vector3 = Vector3(-150, 0, 560) + land.AT
	free.y = land.ground(free) + 0.5
	main._set_car(free, Vector2(1, 0), 0.0)
	for k in 300:
		await physics_frame
	_check("the sand is free to drive on", car.global_position.distance_to(free) < 5.0 and not main._off_label.visible, "moved %.1f m" % car.global_position.distance_to(free))
	for to: Vector3 in [_point(500, 40.0), _point(1000, 40.0), _point(100, 40.0)]:
		to.y = land.ground(to) + 0.5
		main._set_car(to, Vector2(1, 0), 0.0)
		for k in 30:
			await physics_frame
		var got: float = absf(main._radial_off(car.global_position))
		_check("knows the nearest road", got < 48.0, "%.0f m" % got)
	# the rail inside the canyon is not there for a car above it
	var i: int = land._rail.find(11.0)
	var top := _point(i + 40, 40.0)
	top.y = land.ground(top) + 0.6
	_check("no rail up on the rock", top.y > main._trk_y[i + 40] + 15.0 and is_inf(land.guard(top)[2]), "%.0f m above the road" % (top.y - main._trk_y[i + 40]))
	main._set_car(top, Vector2(1, 0), 0.0)
	for k in 20:
		await physics_frame
	main._respawn()
	for k in 30:
		await physics_frame
	_check("RESET CAR from up there", absf(main._radial_off(car.global_position)) < 6.0 and absf(car.global_position.y - main._trk_y[main._hint]) < 2.0, "%.1f m from the middle" % main._radial_off(car.global_position))

func _weather() -> void:
	var w: Node = main.weather
	_check("rain saved by another map opens clear here", w.mode == "CLEAR", w.mode)
	var seen := []
	for k in 3:
		w.next()
		seen.append(w.mode)
		for j in 5:
			await process_frame
		var grains: Node3D = land.get_meta(&"grains")
		_check(w.mode, not w._rain.visible and grains.visible == (w.mode == "STORM") and w._lamp.visible == (w.mode != "CLEAR"), "headlights %s, flying sand %s" % [w._lamp.visible, grains.visible])
	_check("its own weather", seen == ["STORM", "NIGHT", "CLEAR"], str(seen))

# The town: floor under the wheels in every street, nothing solid in the way, walls that hold, a way back to the street.
func _wait(frames: int, hour: float) -> void: # with the clock held
	for i in frames:
		main.hour = hour
		await process_frame

# The storm that comes by itself: none before, all of it over the car, none after, and then the sky, the haze and the lamps of before.
func _storm() -> void:
	var w: Node = main.weather
	var env: Environment = main._env
	w.apply("CLEAR")
	main._put_car(0, -3.0, 0.0, 0.0)
	car.brake_override = 1.0
	await _wait(90, 11.9)
	var was := [env.fog_density, env.fog_sky_affect, w._lamp.visible, w._look.is_empty()]
	_check("noon, clear", land.storm_at(car.global_position) == 0.0 and w._look.is_empty() and not w._lamp.visible, "fog %.5f" % env.fog_density)
	var begin := INF
	var end := 0.0
	var h := 12.0
	while h < 20.0:
		main.hour = h
		if land.storm_at(car.global_position) > 0.99:
			begin = minf(begin, h)
			end = h
		h += 0.02
	_check("it passes over", end - begin > 0.8 and end - begin < 1.6, "full from %.1f to %.1f o'clock: %.0f s" % [begin, end, (end - begin) * 60.0])
	await _wait(10, begin - 0.6)
	_check("its front is seen coming", land._walls[0].visible and w._look.is_empty(), "%.0f m away" % absf(land._walls[0].position.x + land.AT.x - car.global_position.x))
	await _wait(150, (begin + end) * 0.5)
	_check("inside", land._storm > 0.99 and w._lamp.visible and land.get_meta(&"grains").visible and main.sfx.storm == 1.0 and env.fog_density > 0.01, "fog %.4f, mode still %s" % [env.fog_density, w.mode])
	await _wait(150, 16.6)
	_check("as before", [env.fog_density, env.fog_sky_affect, w._lamp.visible, w._look.is_empty()] == was and land._storm == 0.0 and main.sfx.storm == 0.0 and not land.get_meta(&"grains").visible, "%s, before %s" % [[env.fog_density, env.fog_sky_affect, w._lamp.visible, w._look.is_empty()], was])
	for held: float in [10.0, 0.5]: # net_drive.gd: where the friends' clock stands still
		await _wait(3, held)
		var worst := 0.0
		for x in range(-1500, 1501, 100):
			worst = maxf(worst, land.storm_at(land.AT + Vector3(x, 0, 0)))
		_check("none at %.1f o'clock" % held, worst == 0.0 and not land._walls[0].visible, "%.2f" % worst)
	car.brake_override = 0.0

# Every wheel presses its track into the sand, not into the road, and a storm fills all but the last of it.
func _tracks() -> void:
	if land.tracks == null:
		_check("tracks", false, "this test needs GRAPHICS HIGH")
		return
	main.weather.apply("CLEAR")
	main.hour = 10.0
	main._put_car(70, 0.0, 0.0, 0.0)
	car.throttle_override = 1.0
	for i in 60:
		await physics_frame
	var on_road: int = land._pressed
	main._put_car(70, 30.0, 0.0, 0.0)
	for i in 240:
		await physics_frame
	var wheels: int = car._hub_y.size()
	var gone := Vector2(car.global_position.x, car.global_position.z).distance_to(Vector2(_point(70, 30.0).x, _point(70, 30.0).z))
	var n: int = land._pressed - on_road
	_check("tracks", on_road == 0 and n > gone * wheels / 0.9 and n < gone * wheels / 0.45, "%d pieces on the road, %d on %.0f m of sand with %d wheels" % [on_road, n, gone, wheels])
	main.weather.apply("STORM")
	for i in 300:
		await process_frame
	_check("the storm fills them", land._pressed - land._buried <= 160 and land._pressed > 160, "%d left of %d" % [land._pressed - land._buried, land._pressed])
	main.weather.apply("CLEAR")
	car.throttle_override = 0.0

func _town() -> void:
	var bad := []
	var shut := []
	var box := BoxShape3D.new()
	box.size = Vector3(4.4, 2.6, 3.0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.exclude = [car.get_rid()]
	var spots := 0
	for line: PackedVector3Array in land.town._lines:
		var l := _world(line)
		for i in l.size() - 1:
			var dir := (l[i + 1] - l[i]).normalized()
			var side := dir.cross(Vector3.UP)
			for t: float in [0.0, 0.33, 0.66]:
				var p := l[i].lerp(l[i + 1], t)
				var wide := 4.2 if land.town._lines.find(line) < 3 else 2.8
				for o: float in [-wide, 0.0, wide]:
					var hit := _down(p + side * o, 3.0, 3.0)
					var nm := "nothing" if hit.is_empty() else str(hit.collider.get_parent().name)
					spots += 1
					if not (nm.begins_with("Road") or nm.begins_with("Shoulder")) or land.ground(p + side * o) > hit.position.y - 0.03 or absf(hit.position.y - p.y) > 0.45:
						bad.append([nm, (p + side * o).snappedf(0.1), hit.get("position", Vector3.ZERO).y - p.y])
				var c := Vector2(p.x - land.AT.x, p.z - land.AT.z).distance_to(Vector2(-600, 90)) # the old tree stands in the middle of the square
				q.transform = Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.z)), p + Vector3.UP * 1.9)
				for hit in main.get_world_3d().direct_space_state.intersect_shape(q, 4):
					if c > 9.0:
						shut.append([str(hit.collider.name), p.snappedf(0.1)])
	_check("a floor in every street", bad.is_empty() and spots > 1000, "%d of %d spots wrong %s" % [bad.size(), spots, str(bad.slice(0, 5))])
	_check("no house, wall or tree in a street", shut.is_empty(), "%d %s" % [shut.size(), str(shut.slice(0, 6))])
	for v: float in [12.0, 33.0]: # straight at the front of a shop
		var from: Vector3 = land.town._lines[0][-14] + land.AT
		var f: Vector3 = (land.town._lines[0][-13] + land.AT - from).normalized()
		main._set_car(from + Vector3.UP * 0.3, Vector2(f.x, f.z).rotated(0.9), v)
		car.throttle_override = 1.0
		var far := 0.0
		var high := 0.0
		for k in 150:
			await physics_frame
			far = maxf(far, land.town._find(car.global_position)[0])
			high = maxf(high, car.global_position.y - from.y)
		car.throttle_override = 0.0
		_check("a shop stops the car at %d km/h" % roundi(v * 3.6), far < 9.0 and high < 1.5, "%.1f m from the middle of the street, %.1f m up" % [far, high])
	var yard: Vector3 = Vector3(-650, 0, 215) + land.AT # behind the houses
	yard.y = land.ground(yard) + 0.6
	main._set_car(yard, Vector2(1, 0), 0.0)
	for k in 30:
		await physics_frame
	main._respawn()
	for k in 30:
		await physics_frame
	_check("RESET CAR in the town: onto its street", land.town._find(car.global_position)[0] < 1.0 and car.global_position.distance_to(yard) < 60.0, "%.0f m away" % car.global_position.distance_to(yard))
	main._set_car(_point(300, 30.0) + Vector3.UP, Vector2(1, 0), 0.0)
	for k in 14:
		await physics_frame
	main._respawn()
	for k in 30:
		await physics_frame
	_check("RESET CAR elsewhere: onto the ring road", absf(main._radial_off(car.global_position)) < 6.0, "%.1f m" % main._radial_off(car.global_position))

# From the ring road through the west gate and the bazaar, round the square, up to the fort; then out by the south road.
func _streets() -> void:
	var l: Array = land.town._lines.map(_world)
	for way: Array in [["ring road to the fort", l[0], l[2]], ["ring road to the square from the south", l[1]], ["lanes", l[3]], ["lanes", l[4]]]:
		var path := PackedVector3Array()
		for i in range(1, way.size()):
			if i == 2: # round the tree
				for a: float in [0.55, 1.1, 1.65, 2.2, 2.6]:
					path.append(Vector3(-600 - 15.0 * cos(a) + land.AT.x, path[-1].y, 90 + 15.0 * sin(a) + land.AT.z))
			path.append_array(way[i])
		var f := path[1] - path[0]
		main._set_car(path[0] + Vector3.UP * 0.4, Vector2(f.x, f.z).normalized(), 0.0)
		var at := 0
		var t := 0
		var kick := 0.0
		var worst := 0.0
		var was := Vector3.ZERO
		while at < path.size() - 2 and t < 60 * 120:
			t += 1
			await physics_frame
			var p := car.global_position
			var v := car.linear_velocity.length()
			while at < path.size() - 2 and Vector2(path[at].x - p.x, path[at].z - p.z).length() < 5.0 + v * 0.35:
				at += 1
			var aim := path[at] - p
			var turn: float = car.global_basis.z.signed_angle_to(Vector3(aim.x, 0, aim.z), Vector3.UP)
			car.steer_override = clampf(2.0 * sin(turn) / maxf(Vector2(aim.x, aim.z).length(), 1.0) * car._wheelbase / maxf(car.steer_lock, 0.001), -1.0, 1.0)
			var want := 12.0 if way[0] != "lanes" else 8.0
			car.throttle_override = 0.6 if v < want else 0.0
			car.brake_override = 0.5 if v > want + 2.0 else 0.0
			if t > 60:
				kick = maxf(kick, Vector2(car.linear_velocity.x - was.x, car.linear_velocity.z - was.z).length() * 60.0)
				if p.distance_to(Vector3(-600, 9, 90) + land.AT) > 30.0:
					worst = maxf(worst, land.town._find(p)[0])
			was = car.linear_velocity
		_check(way[0], at >= path.size() - 2 and worst < 3.6 and kick < 40.0, "%.0f s, at most %.1f m from the middle, hardest kick %.0f m/s2, reached %d of %d" % [t / 60.0, worst, kick, at, path.size()])
	car.steer_override = 0.0
	car.throttle_override = 0.0
	car.brake_override = 0.0

# The people: nobody stands in a wall, all have ground under their feet, and nobody is ever hit, not even by a fast car.
func _folk() -> void:
	var folk: Node3D = land.folk
	var stuck := []
	var spots := []
	for p in folk.people:
		if p.way < 0:
			spots.append(p.at + land.AT)
	for w: PackedVector3Array in folk._ways:
		spots.append_array(Array(_world(w)))
	var q := PhysicsPointQueryParameters3D.new()
	q.exclude = [car.get_rid()]
	for p: Vector3 in spots:
		q.position = p + Vector3.UP * 1.3
		var hit := _down(p, 0.6, 0.6)
		var counter: bool = p.y - land.ground(p) > 0.3 # on the step of a shop or of the old tree, which the walls' boxes cover
		if not counter and (not main.get_world_3d().direct_space_state.intersect_point(q, 1).is_empty() or hit.is_empty() or absf(hit.position.y - p.y) > 0.25):
			stuck.append(p.snappedf(0.1))
	_check("people stand on the ground, not in a wall", stuck.is_empty() and folk.people.size() > 120, "%d of %d wrong %s" % [stuck.size(), spots.size(), str(stuck.slice(0, 8))])
	var l := _world(land.town._lines[0])
	var a := l[-12]
	var f := (l[-4] - a).normalized()
	for v: float in [6.0, 20.0, 45.0]:
		for i in 12: # a crowd in the middle of the street
			var p = folk.people[i]
			p.at = a - land.AT + f * (22.0 + 2.5 * i) + f.cross(Vector3.UP) * (0.5 * (i % 5) - 1.0)
			p.aside = Vector3.ZERO
		main._set_car(a + Vector3.UP * 0.3, Vector2(f.x, f.z), v)
		var hits := 0
		var past := 0.0
		for k in int(75.0 / v * 60.0):
			await physics_frame
			await process_frame
			car.linear_velocity = Vector3(f.x * v, car.linear_velocity.y, f.z * v)
			past = (car.global_position - a).dot(f)
			for p in folk.people:
				var at: Vector3 = car.global_transform.affine_inverse() * (p.at + p.aside + land.AT)
				if absf(at.x) < 1.0 and absf(at.z) < 2.4 and absf(at.y) < 2.0:
					hits += 1
			if past > 60.0:
				break
		_check("a crowd jumps out of the way at %d km/h" % roundi(v * 3.6), hits == 0 and past > 55.0, "%d touched, the car went %.0f m" % [hits, past])

# A direction from which a car can drive 14 m straight at a thing, over even ground and with nothing else in the way.
func _free_way(at: Vector3, t = null) -> Vector2:
	for k in 16:
		var d := Vector2.from_angle(k * TAU / 16.0)
		var f := Vector3(d.x, 0, d.y)
		var from := at - f * 14.0
		var free := absf(land.ground(from) - at.y) < 1.0 and absf(land.ground(from.lerp(at, 0.5)) - at.y) < 1.0
		for o in land.props.things:
			var q: Vector2 = o.at + Vector2(land.AT.x - at.x, land.AT.z - at.z)
			free = free and (o == t or t and t.kind == "Hedge" and o.kind == "Hedge" or absf(q.cross(d)) > 2.8 or q.dot(d) < -20.0 or q.dot(d) > 8.0)
		for side: float in [-1.2, 0.0, 1.2]:
			var s := f.cross(Vector3.UP) * side + Vector3.UP * 0.9
			var ray := PhysicsRayQueryParameters3D.create(from + s + Vector3.UP * (land.ground(from) - from.y), at + s + f * 5.0, 1, [car.get_rid(), land.props._posts.get_rid()])
			ray.hit_from_inside = true
			free = free and main.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
		if free:
			return d
	return Vector2.ZERO

# Lets the car run into a thing at v m/s and returns the speed left right after.
func _run_into(t, way: Vector2, v: float) -> float:
	var from: Vector3 = Vector3(t.at.x - way.x * 14.0, 0, t.at.y - way.y * 14.0) + land.AT
	from.y = land.ground(from) + 0.1
	main._set_car(from, way, v)
	for k in 240:
		await physics_frame
		if t.loose or Vector2(car.global_position.x - land.AT.x, car.global_position.z - land.AT.z).distance_to(t.at) > 20.0:
			break
	for k in 6:
		await physics_frame
	return car.linear_velocity.dot(Vector3(way.x, 0, way.y))

# The things: light ones fly, a cactus stops a slow car and breaks before a fast one, and all of them stand again later.
func _things() -> void:
	var first := {}
	var ways := {}
	for t in land.props.things:
		if not first.has(t.kind) and t.xf.basis.get_scale().x > 0.9:
			ways[t.kind] = _free_way(Vector3(t.at.x, t.xf.origin.y, t.at.y) + land.AT, t)
			if ways[t.kind] != Vector2.ZERO:
				first[t.kind] = t
	_check("every kind of thing can be run down", first.size() == land.props.BREAK.size(), str(first.keys()))
	for kind: String in first:
		var t = first[kind]
		var v := 20.0
		var left := await _run_into(t, ways[kind], v)
		var e: float = 0.5 * car.mass * (v * v - left * left)
		_check("%s at 72 km/h: broken, the car goes on" % kind, t.loose != null and left > 5.0 and left < 21.0, "%.0f km/h left, %.0f kJ gone" % [left * 3.6, e / 1000.0])
		if t.loose:
			for k in 90:
				await physics_frame
			var low: float = t.loose.global_position.y - land.ground(t.loose.global_position)
			_check("   and lands on the ground", low > -0.4 and low < 8.0 and t.loose.global_position.is_finite(), "%.1f m over it" % low)
	var c = first.Cactus
	var away: Vector3 = Vector3(-600, 0, 330) + land.AT
	main._set_car(away + Vector3.UP * (land.ground(away) + 0.2), Vector2(0, -1), 0.0) # away from it
	for k in 5:
		await physics_frame
	_check("the cactus stands again", c.loose == null, "")
	var slow := await _run_into(c, ways.Cactus, 5.0)
	_check("it stops a car at 18 km/h", c.loose == null and slow < 1.0, "%.0f km/h left" % (slow * 3.6))
	# goats jump aside
	var hits := 0
	var met := 0
	for g in land.props._goats:
		var at: Vector3 = g[3].at + land.AT
		var way := _free_way(at)
		if way == Vector2.ZERO or met == 8:
			continue
		met += 1
		main._set_car(Vector3(at.x - way.x * 14.0, at.y + 0.3, at.z - way.y * 14.0), way, 12.0)
		for k in 90:
			await physics_frame
			car.linear_velocity = Vector3(way.x * 12.0, car.linear_velocity.y, way.y * 12.0)
			var p: Vector3 = car.global_transform.affine_inverse() * (g[3].at + g[3].aside + land.AT)
			hits += int(absf(p.x) < 1.0 and absf(p.z) < 2.3)
	_check("goats jump out of the way", hits == 0 and met > 4, "%d goats met, %d touched" % [met, hits])

# SEHRA and BAGOLA: what hits things is as big as what is seen, and arms, springs and axles stay on their wheels.
func _body() -> void:
	var box := AABB()
	for mi: MeshInstance3D in car.body.find_children("*", "MeshInstance3D", true, false):
		if str(mi.name).begins_with("Body"):
			box = box.merge(car.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb())
	var hull := AABB()
	for cs in car.get_children():
		if cs is CollisionShape3D:
			for p: Vector3 in cs.shape.points:
				hull = hull.expand(p)
	_check("the hull is as long as the car", hull.size.z / 2.0 - box.end.z < 0.4 and hull.end.z >= box.end.z, "hull %.2f m, body ends at %.2f" % [hull.size.z / 2.0, box.end.z])
	if car._links.is_empty(): # a car without such parts
		return
	var dune: Vector3 = Vector3(-600, 0, 420) + land.AT
	main._set_car(dune + Vector3.UP * (land.ground(dune) + 0.3), Vector2(0.6, 0.8), 15.0)
	var off := 0.0
	var moved := 0.0
	for k in 200:
		await physics_frame
		await process_frame
		car._process(0.001) # this signal comes before it
		car.linear_velocity = Vector3(car.global_basis.z.x * 15.0, car.linear_velocity.y, car.global_basis.z.z * 15.0)
		for n: Node3D in car.body.find_children("Coil_*", "", true, false):
			var key := str(n.name).right(2)
			for w: VehicleWheel3D in car._hub_y:
				if key in str(w.get_child(0).name):
					var low: Vector3 = car.global_transform.affine_inverse() * n.global_transform * Vector3(0, (n as MeshInstance3D).get_aabb().end.y, 0)
					off = maxf(off, absf(low.y - w.position.y - (0.0 if "BAGOLA" in car.spec.name else -0.03)))
					moved = maxf(moved, absf(w.position.y - car._hub_y[w]))
	_check("springs stay on the wheels over the dunes", off < 0.06 and moved > 0.03, "at most %.0f mm off, the wheels moved %.0f mm" % [off * 1000.0, moved * 1000.0])

# A lap by autopilot: steers for a point ahead, brakes for the bends it sees coming.
func _lap() -> void:
	main._put_car(0, 0.0, 0.0, 0.0)
	var n: int = main._trk.size()
	var u := 0.0
	var gone := 0.0
	var worst := 0.0
	var top := 0.0
	var low := INF
	var kick := 0.0
	var air := 0
	var longest := 0
	var was := car.linear_velocity
	var t := 0
	while gone < n and t < 60 * 330:
		t += 1
		await physics_frame
		var near: Vector2 = main._nearest(car.global_position)
		gone += fposmod(near.x - u + n * 0.5, n) - n * 0.5
		u = near.x
		var v := car.linear_velocity.length()
		var aim := _point(u + (8.0 + v * 0.55) / 6.0, 0.0) - car.global_position
		var want := 300.0
		for k in range(1, 34): # speed that each bend ahead allows, plus what the brakes take off on the way there
			var i := posmod(int(u) + k, n)
			var bend: float = absf(main._tangent(posmod(i - 2, n)).angle_to(main._tangent((i + 2) % n))) / 24.0
			want = minf(want, sqrt(12.0 / maxf(bend, 1e-4) + 2.0 * 7.0 * maxf(k * 6.0 - 12.0, 0.0)))
		var turn: float = car.global_basis.z.signed_angle_to(Vector3(aim.x, 0, aim.z), Vector3.UP)
		car.steer_override = clampf(2.0 * sin(turn) / maxf(Vector2(aim.x, aim.z).length(), 1.0) * car._wheelbase / maxf(car.steer_lock, 0.001), -1.0, 1.0) # the wheel angle of an arc through that point
		car.throttle_override = 1.0 if v < want else 0.0
		car.brake_override = 1.0 if v > want + 2.0 else 0.0
		worst = maxf(worst, absf(near.y))
		top = maxf(top, v * 3.6)
		low = minf(low, car.global_position.y - land.ground(car.global_position))
		var dv := Vector2(car.linear_velocity.x - was.x, car.linear_velocity.z - was.z).length() * 60.0
		if t > 60:
			kick = maxf(kick, dv)
		was = car.linear_velocity
		air = 0 if car._hub_y.keys().any(func(w): return w.is_in_contact()) else air + 1
		longest = maxi(longest, air)
	car.steer_override = 0.0
	car.throttle_override = 0.0
	car.brake_override = 0.0
	_check("a lap in the %s" % car.spec.name, gone >= n and worst < 7.3 and kick < 40.0 and low > -0.1 and longest < 45,
		"%.1f s, top %.0f km/h, at most %.1f m from the middle, hardest kick %.0f m/s2, lowest %.2f m above the sand, longest jump %.2f s" % [t / 60.0, top, worst, kick, low, longest / 60.0])
