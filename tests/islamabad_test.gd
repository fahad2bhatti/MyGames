extends SceneTree
# ISLAMABAD: asphalt under the wheels on every street and up the mountain, nothing in the way, houses and rails that hold, the
# way back from outside, and how much there is to draw.
#   godot --headless --fixed-fps 60 --path . --script res://tests/islamabad_test.gd        -- land | walls | lost | map | up | down runs one part
var main: Node
var car: RigidBody3D
var land: Node3D
var ok := true

func _initialize() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", "islamabad")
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
	var part := OS.get_cmdline_user_args()
	for p in ["land", "walls", "lost", "map", "up", "down"]:
		if part.is_empty() or p in part:
			await call("_" + p)
	var cfg := ConfigFile.new() # the tests after this one expect the valley
	cfg.set_value("map", "name", "open")
	cfg.save("user://map.cfg")
	load("res://scripts/car.gd").set_pick(0)
	print("PASS" if ok else "FAIL")
	quit()

func _down_from(p: Vector3, up := 4.0, low := 3.0) -> Dictionary:
	return main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0.013, up, 0.017), p + Vector3(0.013, -low, 0.017), 0xffffffff, [car.get_rid()]))

func _land() -> void:
	_check(land._street(car.global_position, Vector2.ZERO)[0].distance_to(car.global_position) < 6.0 and not land.lost(car.global_position), "a drive starts on a street")
	var bad := []
	var spots := 0
	var all := FileAccess.get_file_as_bytes("res://assets/islamabad_map.bin").to_float32_array()
	var r := all.slice(land.Data.PARTS.ROADS[0], land.Data.PARTS.ROADS[0] + land.Data.PARTS.ROADS[1])
	var at := 0
	var steep := 0.0
	for line: PackedVector3Array in land._streets:
		var half: float = r[at]
		var data := at + 3
		at += 3 + 5 * line.size()
		for i in line.size() - 1:
			var t := (line[i + 1] - line[i])
			var l := Vector3(t.z, 0, -t.x).normalized()
			steep = maxf(steep, absf(t.y) / Vector2(t.x, t.z).length())
			if i < 2 or i > line.size() - 4: # the blocks where the map ends
				continue
			for share: float in [-0.85, 0.0, 0.85]:
				var p := line[i].lerp(line[i + 1], 0.3) + (l + Vector3.UP * lerpf(r[data + 5 * i + 3], r[data + 5 * i + 8], 0.3)) * share * half
				var hit := _down_from(p)
				spots += 1
				if hit.is_empty() or not str(hit.collider.get_parent().name).left(5) in ["Road_", "Shoul"] or absf(hit.position.y - p.y) > 0.12: # in a sharp bend the edge folds and the verge shows
					bad.append(["nothing" if hit.is_empty() else str(hit.collider.get_parent().name), p.snappedf(1.0), 0.0 if hit.is_empty() else snappedf(hit.position.y - p.y, 0.01)])
	_check(bad.is_empty() and steep < 0.2, "streets whole and clear: %d of %d places wrong %s, steepest %.0f %%" % [bad.size(), spots, str(bad.slice(0, 5)), steep * 100.0])
	bad = []
	for i in range(3, main._trk.size() - 6):
		for share: float in [-0.9, 0.0, 0.9]:
			var p: Vector3 = land.point(i, share * land.HALF)
			var hit := _down_from(p)
			if hit.is_empty() or not str(hit.collider.get_parent().name).begins_with("Road") or absf(hit.position.y - p.y) > 0.08:
				bad.append([i, share, "nothing" if hit.is_empty() else str(hit.collider.get_parent().name)])
	_check(bad.is_empty(), "the mountain road too: %d places wrong %s" % [bad.size(), str(bad.slice(0, 5))])
	bad = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for k in 3000: # the ground is solid everywhere
		var p := Vector3(rng.randf_range(-1590, 1590), 0, rng.randf_range(2610, 7390))
		p.y = land.ground(p + Vector3(0.013, 0, 0.017))
		var hit := _down_from(p, 1.0, 1.0)
		if hit.is_empty() or hit.position.y < p.y - 0.05:
			bad.append(p.snappedf(1.0))
	_check(bad.is_empty(), "solid ground: %d of 3000 wrong %s" % [bad.size(), str(bad.slice(0, 4))])
	bad = []
	var trees: Array = land.Data.PARTS.TREES # the ones in the town
	for i in range(0, trees[1], 6):
		var p := Vector3(all[trees[0] + i], 0, all[trees[0] + i + 1])
		var s: Vector3 = land._street(p, Vector2.ZERO)[0]
		if Vector2(s.x - p.x, s.z - p.z).length() < 4.0:
			bad.append(p.snappedf(1.0))
	_check(bad.is_empty(), "no tree on a street %s" % str(bad.slice(0, 4)))

func _walls() -> void:
	var worst := 0.0
	var count := 0
	for i in range(420, main._trk.size() - 60, 97): # the rail
		if land._held.slice(i, i + 60).has(0): # open where another road joins
			continue
		for side: float in [1.0, -1.0]:
			main._put_car(i, 0.0, side * deg_to_rad(28.0), 30.0)
			count += 1
			car.throttle_override = 1.0
			for k in 80:
				await physics_frame
				worst = maxf(worst, absf(main._radial_off(car.global_position)))
			if absf(main._radial_off(car.global_position)) > land.RAIL + 0.6:
				print("  over the rail at point %d, side %.0f" % [i, side])
			car.throttle_override = 0.0
	_check(worst < land.RAIL + 0.6 and count > 20, "the rail holds at 108 km/h: %d tries, furthest %.1f m, rail at %.1f" % [count, worst, land.RAIL])
	# at a house: the longest wall that has 30 m of open ground before it
	var tried := 0
	var through := 0
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	for p: Vector3 in [Vector3(-520, 0, 6700), Vector3(-230, 0, 6330), Vector3(320, 0, 6880), Vector3(620, 0, 6700), Vector3(980, 0, 6500), Vector3(-60, 0, 7000)]:
		for a in 8:
			var d := Vector3(sin(a * TAU / 8.0), 0, cos(a * TAU / 8.0))
			p.y = land.ground(p) + 1.4
			var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + d * 60.0, 0xffffffff, [car.get_rid()]))
			if hit.is_empty() or not str(hit.collider.get_parent().name).begins_with("TOWN") or p.distance_to(hit.position) < 15.0:
				continue
			tried += 1
			main._set_car(p - Vector3.UP * 1.3, Vector2(d.x, d.z), 25.0)
			for k in 150:
				await physics_frame
			through += int((car.global_position - hit.position).dot(-hit.normal) > 1.0)
	_check(tried >= 5 and through == 0, "houses hold the car at 90 km/h: %d tries, %d went in" % [tried, through])

func _lost() -> void:
	for spot: Array in [["past the last street", Vector3(1450, 0, 6000)], ["down the mountain", land.point(1200, 40.0)], ["on the map's edge", Vector3(-1580, 0, 7380)]]:
		var p: Vector3 = spot[1]
		p.y = land.ground(p) + 0.5
		main._set_car(p, Vector2(1, 0), 0.0)
		await physics_frame
		var was: bool = land.lost(car.global_position)
		for k in 420:
			await physics_frame
		var hit := _down_from(car.global_position, 0.2, 2.0)
		_check(was and not land.lost(car.global_position) and not hit.is_empty() and str(hit.collider.get_parent().name).begins_with("Road"), "%s: counted out and put back on a road" % spot[0])
	main._set_car(Vector3(-100, land.ground(Vector3(-100, 0, 6500)) + 0.5, 6500), Vector2(1, 0), 0.0)
	await physics_frame
	_check(not land.lost(car.global_position), "between the houses nobody counts")
	main._respawn()
	for k in 40:
		await physics_frame
	_check(str(_down_from(car.global_position, 0.2, 2.0).get("collider", main).get_parent().name).begins_with("Road") and car.global_basis.y.y > 0.95, "RESET CAR: on the nearest street")

func _map() -> void:
	var map: CanvasLayer = main.world_map
	map.open()
	await process_frame
	_check(map._lines.size() > 100 and map._world.has_point(Vector2(car.global_position.x, car.global_position.z)) and is_equal_approx(map._k, map._least()), "the big map shows this map alone: %d roads" % map._lines.size())
	_check(land.CREDIT.contains("OpenStreetMap"), "and names the source of its data")
	map.close()

func _up() -> void:
	await _drive(20, main._trk.size() - 12, 1)

func _down() -> void:
	await _drive(main._trk.size() - 20, 20, -1)

func _drive(from: int, to: int, dir: int) -> void: # as north_test.gd drives
	main._put_car(from, 0.0, 0.0 if dir > 0 else PI, 8.0)
	for i in 30:
		await physics_frame
	var at := from
	var t := 0.0
	var stuck := 0.0
	var side := 0.0
	var kick := 0.0
	var hits := [0]
	var before := car.linear_velocity
	car.rail_hit.connect(func(_p: Vector3, power: float) -> void: hits[0] += int(power > 3.0))
	while (to - at) * dir > 3 and t < 900.0 and stuck < 4.0:
		await physics_frame
		t += 1.0 / 60.0
		var near: Vector2 = main._nearest(car.global_position)
		if (int(near.x) - at) * dir < -60:
			break
		at = maxi(at, int(near.x)) if dir > 0 else mini(at, int(near.x))
		side = maxf(side, absf(near.y))
		var v := car.linear_velocity.length()
		stuck = stuck + 1.0 / 60.0 if v < 1.0 else 0.0
		kick = maxf(kick, (car.linear_velocity - before).length() * 60.0)
		before = car.linear_velocity
		var way: Vector3 = land.point(clampi(int(near.x) + dir * int(clampf(v * 0.45, 6.0, 24.0) / 3.0), 0, main._trk.size() - 1), 0.0) - car.global_position
		way.y = 0.0
		car.steer_override = clampf(atan(6.0 * sin(car.global_basis.z.signed_angle_to(way, Vector3.UP)) / way.length()) / car.steer_lock, -1.0, 1.0)
		var vmax := 33.0
		for k in range(2, 40, 2):
			var j := clampi(int(near.x) + k * dir, 3, main._trk.size() - 5)
			var bend: float = absf((main._trk[j] - main._trk[j - 2]).angle_to(main._trk[j + 2] - main._trk[j])) / 6.0
			vmax = minf(vmax, sqrt(6.5 / maxf(bend, 0.0005) + 13.0 * maxf(k * 3.0 - 8.0, 0.0)))
		car.brake_override = clampf((v - vmax) / 5.0, 0.0, 1.0) if v > vmax + 1.0 else 0.0
		car.throttle_override = 0.0 if v > vmax else 1.0
	_check((to - at) * dir <= 3, "from point %d to %d of %d in %.0f s, %.0f km/h on average" % [from, at, to, t, absf(at - from) * 3.0 / t * 3.6])
	_check(hits[0] == 0 and side < land.HALF + 0.6, "stays on the road: at most %.1f m from the middle, %d hard rail hits" % [side, hits[0]])
	_check(kick < 60.0, "no kicks: at most %.0f m/s2" % kick)
