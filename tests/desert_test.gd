extends SceneTree
# The desert: road under the wheels and the sand below it, what is drawn is what is solid, nothing in the way, a canyon rail
# that holds, sand that grips less, a way back from the map's edge, the pond and the heights, its own weather, and a lap.
#   godot --headless --fixed-fps 60 --path . --script res://tests/desert_test.gd        -- land | walls | lost | weather | town | streets | lap [car] runs one part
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
	for p in ["land", "walls", "lost", "weather", "town", "streets", "lap"]:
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
		var p := Vector3(rng.randf_range(-1490, 1490), 0, rng.randf_range(-1490, 1490))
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
	var edge := Vector3(0, 0, 1450)
	edge.y = land.ground(edge) + 0.5
	await _back_on_road("beyond the edge: back on the road", edge, 260)
	var r: Rect2 = land.Data.POND
	var deep := Vector3(r.get_center().x, 0, r.get_center().y)
	deep.y = land.ground(deep) + 0.5
	_check("the pond is deep in the middle", deep.y < land.Data.WATER - 1.0, "%.1f m" % (land.Data.WATER - deep.y + 0.5))
	await _back_on_road("in the pond: back on the road", deep, 260)
	await _back_on_road("under the ground: back on the road", Vector3(200, land.ground(Vector3(200, 0, 300)) - 9.0, 300), 30)
	# on the sand it may stay, and the nearest road follows it across the map
	var free := Vector3(-150, 0, 560)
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
func _town() -> void:
	var bad := []
	var shut := []
	var box := BoxShape3D.new()
	box.size = Vector3(4.4, 2.6, 3.0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.exclude = [car.get_rid()]
	var spots := 0
	for l: PackedVector3Array in land.town._lines:
		for i in l.size() - 1:
			var dir := (l[i + 1] - l[i]).normalized()
			var side := dir.cross(Vector3.UP)
			for t: float in [0.0, 0.33, 0.66]:
				var p := l[i].lerp(l[i + 1], t)
				var wide := 4.2 if land.town._lines.find(l) < 3 else 2.8
				for o: float in [-wide, 0.0, wide]:
					var hit := _down(p + side * o, 3.0, 3.0)
					var nm := "nothing" if hit.is_empty() else str(hit.collider.get_parent().name)
					spots += 1
					if not (nm.begins_with("Road") or nm.begins_with("Shoulder")) or land.ground(p + side * o) > hit.position.y - 0.03 or absf(hit.position.y - p.y) > 0.45:
						bad.append([nm, (p + side * o).snappedf(0.1), hit.get("position", Vector3.ZERO).y - p.y])
				var c := Vector2(p.x, p.z).distance_to(Vector2(-600, 90)) # the old tree stands in the middle of the square
				q.transform = Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.z)), p + Vector3.UP * 1.9)
				for hit in main.get_world_3d().direct_space_state.intersect_shape(q, 4):
					if c > 9.0:
						shut.append([str(hit.collider.name), p.snappedf(0.1)])
	_check("a floor in every street", bad.is_empty() and spots > 1000, "%d of %d spots wrong %s" % [bad.size(), spots, str(bad.slice(0, 5))])
	_check("no house, wall or tree in a street", shut.is_empty(), "%d %s" % [shut.size(), str(shut.slice(0, 6))])
	for v: float in [12.0, 33.0]: # straight at the front of a shop
		var from: Vector3 = land.town._lines[0][-14]
		var f: Vector3 = (land.town._lines[0][-13] - from).normalized()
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
	var yard := Vector3(-650, 0, 215) # behind the houses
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
	var l: Array = land.town._lines
	for way: Array in [["ring road to the fort", l[0], l[2]], ["ring road to the square from the south", l[1]], ["lanes", l[3]], ["lanes", l[4]]]:
		var path := PackedVector3Array()
		for i in range(1, way.size()):
			if i == 2: # round the tree
				for a: float in [0.55, 1.1, 1.65, 2.2, 2.6]:
					path.append(Vector3(-600 - 15.0 * cos(a), path[-1].y, 90 + 15.0 * sin(a)))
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
				if p.distance_to(Vector3(-600, 9, 90)) > 30.0:
					worst = maxf(worst, land.town._find(p)[0])
			was = car.linear_velocity
		_check(way[0], at >= path.size() - 2 and worst < 3.6 and kick < 40.0, "%.0f s, at most %.1f m from the middle, hardest kick %.0f m/s2, reached %d of %d" % [t / 60.0, worst, kick, at, path.size()])
	car.steer_override = 0.0
	car.throttle_override = 0.0
	car.brake_override = 0.0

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
