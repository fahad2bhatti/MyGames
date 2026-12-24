extends SceneTree
# Drives the northern road, one mountain per run, from its valley to the next one: the car must get over every pass without
# falling off, being put back or sticking anywhere, and nothing may stand in the road or reach through it.
#   godot --headless --fixed-fps 60 --path . --script res://tests/north_test.gd -- 0      (or 1, 2; life: what stands beside
#   the road keeps off it, and the weather changes on the way up)
var main: Node
var car: RigidBody3D
var land: Node3D
var ok := true

func _initialize() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", "north")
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
	if OS.get_cmdline_user_args()[0] == "life":
		await _life()
		print("PASS" if ok else "FAIL")
		quit()
		return
	var part := int(OS.get_cmdline_user_args()[0])
	var feet: Array = land.Data.FEET
	var from: int = maxi(feet[part], land.ENDS + 6)
	var to: int = feet[part + 1] - (land.ENDS + 10 if part == 2 else 0)
	# nothing but the road itself on its two lanes
	var space := car.get_world_3d().direct_space_state
	var bad := 0
	var worst := 0.0
	for i in range(from, to):
		for off: float in [-4.5, -2.5, 0.0, 2.5, 4.5]:
			var p: Vector3 = land.point(i, off).lerp(land.point(i + 1, off), 0.1) # a ray right on the seam of two triangles can miss both
			var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 4.0, p + Vector3.DOWN * 2.0)
			q.exclude = [car.get_rid()]
			var hit := space.intersect_ray(q)
			var up: float = hit.position.y - p.y if hit else -9.0
			worst = maxf(worst, absf(up))
			bad += int(absf(up) > 0.06)
	_check(bad == 0, "road clear and whole: %d of %d places wrong, worst %.2f m" % [bad, (to - from) * 5, worst])
	main._put_car(from, 0.0, 0.0, 10.0)
	for i in 60:
		await physics_frame
	var at := from
	var t := 0.0
	var stuck := 0.0
	var side := 0.0
	var hits := [0]
	var kick := 0.0
	var before := car.linear_velocity
	car.rail_hit.connect(func(_p: Vector3, power: float) -> void: hits[0] += int(power > 3.0))
	while at < to - 3 and t < 900.0 and stuck < 4.0:
		await physics_frame
		t += 1.0 / 60.0
		var near: Vector2 = main._nearest(car.global_position)
		if int(near.x) < at - 60:
			break
		at = maxi(at, int(near.x))
		side = maxf(side, absf(near.y))
		var v := car.linear_velocity.length()
		stuck = stuck + 1.0 / 60.0 if v < 1.0 else 0.0
		kick = maxf(kick, (car.linear_velocity - before).length() * 60.0)
		before = car.linear_velocity
		var aim: Vector3 = land.point(mini(int(near.x) + int(clampf(v * 0.45, 7.0, 24.0) / 3.0), main._trk.size() - 1), 0.0)
		var way := aim - car.global_position
		way.y = 0.0
		var turn := car.global_basis.z.signed_angle_to(way, Vector3.UP)
		car.steer_override = clampf(atan(6.0 * sin(turn) / way.length()) / car.steer_lock, -1.0, 1.0)
		var vmax := 33.0
		for k in range(2, 40, 2): # slow down in time for the bends ahead
			var j := mini(int(near.x) + k, main._trk.size() - 5)
			var bend: float = absf((main._trk[j] - main._trk[j - 2]).angle_to(main._trk[j + 2] - main._trk[j])) / 6.0
			vmax = minf(vmax, sqrt(6.5 / maxf(bend, 0.0005) + 13.0 * maxf(k * 3.0 - 8.0, 0.0)))
		car.brake_override = clampf((v - vmax) / 5.0, 0.0, 1.0) if v > vmax + 1.0 else 0.0
		car.throttle_override = 0.0 if v > vmax else 1.0
	_check(at >= to - 3, "%s: from point %d to %d of %d in %.0f s, %.0f km/h on average" % [land.Data.NAMES[part], from, at, to, t, (at - from) * 3.0 / t * 3.6])
	_check(hits[0] == 0 and side < 5.5, "stays on the road: at most %.1f m from the middle, %d hard rail hits" % [side, hits[0]])
	_check(kick < 60.0, "no kicks: at most %.0f m/s2" % kick)
	print("PASS" if ok else "FAIL")
	quit()

func _life() -> void:
	var road := {} # 20 m squares -> road points
	for i in main._trk.size():
		var k := Vector2i((main._trk[i] / 20.0).floor())
		if not road.has(k):
			road[k] = []
		road[k].append(i)
	var total := 0
	var bad := []
	for mm: MultiMeshInstance3D in main.find_children("*", "MultiMeshInstance3D", true, false):
		var box := mm.multimesh.mesh.get_aabb()
		var mat := mm.multimesh.mesh.surface_get_material(0)
		if mat != land.life.paint and mat != land.life.leaf: # rails, mist, birds, rain
			continue
		for j in mm.multimesh.instance_count:
			var t := mm.multimesh.get_instance_transform(j)
			var q := Vector2(t.origin.x, t.origin.z)
			var wide := maxf(box.size.x, box.size.z) * 0.5 * t.basis.get_scale().x if t.origin.y < 9000.0 else 0.0
			total += 1
			var c := Vector2i((q / 20.0).floor())
			for dz in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					for i: int in road.get(c + Vector2i(dx, dz), []):
						if main._trk[i].distance_to(q) - wide < 5.2 and absf(main._trk_y[i] - t.origin.y) < 8.0:
							bad.append([i, snappedf(main._trk[i].distance_to(q) - wide, 0.1), box.size])
	_check(total > 5000 and bad.is_empty(), "%d plants, stones and boards, %d reach onto the asphalt %s" % [total, bad.size(), str(bad.slice(0, 4))])
	for w: Array in [[300, 0.0, 0.0, false], [1150, 1.0, 0.0, true], [1880, 0.0, 0.0, false], [3560, 0.0, 0.0, true], [5200, 0.0, 0.55, true], [6150, 0.0, 1.0, true]]:
		main._put_car(w[0], 0.0, 0.0, 0.0)
		for i in 4:
			await process_frame
		var rain: float = main.sfx.rain
		var snow: float = main.weather._look.get("snow", 0.0)
		_check(absf(rain - w[1]) < 0.02 and absf(snow - w[2]) < 0.02 and main.weather._lamp.visible == w[3], "weather at point %d: rain %.2f, snow %.2f, headlights %s" % [w[0], rain, snow, main.weather._lamp.visible])
	for m in ["CLEAR", "RAIN", "CLOUDS", "SNOW", "NIGHT", "CLIMB"]:
		main.weather.next()
		await process_frame
		_check(main.weather.mode == m, "the button gives " + m)
	main.weather.apply("CLIMB")
	main._put_car(3600, 0.0, 0.0, 0.0)
	await process_frame
	main._respawn()
	await physics_frame
	_check(absf(main._nearest(main.car.global_position).x - 3600.0) < 3.0, "back on the road at the same place")
