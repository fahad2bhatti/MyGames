extends SceneTree
# Drives the northern road, one stretch per run (south: the highway from the city, 0 to 2: a mountain, dry: the first half of
# the long highway, far: the rest, into the gate of the desert), from where a drive starts: the car must get over every pass without
# falling off, being put back or sticking anywhere, and nothing may stand in the road or reach through it.
#   godot --headless --fixed-fps 60 --path . --script res://tests/north_test.gd -- 0 up      (or down; south, 1, 2, dry, far; stops: the petrol stations can
#   be driven onto and their rail holds; life: what stands beside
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
	if OS.get_cmdline_user_args()[0] == "stops":
		await _stops()
		print("PASS" if ok else "FAIL")
		quit()
		return
	var part := OS.get_cmdline_user_args()[0]
	var feet: Array = land.Data.FEET
	var n: int = main._trk.size()
	var from: int = {south = land.START, dry = feet[3], far = 10600}.get(part, feet[int(part)])
	var to: int = {south = feet[0], dry = 10600, far = n - land.GATE + 3}.get(part, feet[int(part) + 1])
	if "up" in OS.get_cmdline_user_args():
		to = land.Data.PASSES[int(part)] + 40
	elif "down" in OS.get_cmdline_user_args():
		from = land.Data.PASSES[int(part)]
	# nothing but the road itself on its two lanes
	var space := car.get_world_3d().direct_space_state
	var bad := 0
	var worst := 0.0
	for i in range(from, to):
		for share: float in [-0.9, -0.5, 0.0, 0.5, 0.9]:
			var off: float = share * land._half[i]
			var p: Vector3 = land.on(i, off).lerp(land.on(i + 1, off), 0.1) # a ray right on the seam of two triangles can miss both
			var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 4.0, p + Vector3.DOWN * 2.0)
			q.exclude = [car.get_rid()]
			var hit := space.intersect_ray(q)
			var up: float = hit.position.y - p.y if hit else -9.0
			worst = maxf(worst, absf(up))
			bad += int(absf(up) > 0.06)
	_check(bad == 0, "road clear and whole: %d of %d places wrong, worst %.2f m" % [bad, (to - from) * 5, worst])
	if part == "south": # where the player starts, not where the test would like to
		main._place_car_at_road_start()
		_check(absf(main._nearest(car.global_position).x - from) < 2.0 and from > land.Data.MOUTH, "a drive starts outside the tunnel, at point %.0f" % main._nearest(car.global_position).x)
	else:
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
		var vmax := 33.0 if part.is_valid_int() else 55.0
		for k in range(2, 40, 2): # slow down in time for the bends ahead
			var j := mini(int(near.x) + k, main._trk.size() - 5)
			var bend: float = absf((main._trk[j] - main._trk[j - 2]).angle_to(main._trk[j + 2] - main._trk[j])) / 6.0
			vmax = minf(vmax, sqrt(6.5 / maxf(bend, 0.0005) + 13.0 * maxf(k * 3.0 - 8.0, 0.0)))
		car.brake_override = clampf((v - vmax) / 5.0, 0.0, 1.0) if v > vmax + 1.0 else 0.0
		car.throttle_override = 0.0 if v > vmax else 1.0
	_check(at >= to - 3, "%s: from point %d to %d of %d in %.0f s, %.0f km/h on average" % [land.Data.NAMES[int(part)] if part.is_valid_int() else part, from, at, to, t, (at - from) * 3.0 / t * 3.6])
	_check(hits[0] == 0 and side < (5.5 if part.is_valid_int() else 7.5), "stays on the road: at most %.1f m from the middle, %d hard rail hits" % [side, hits[0]])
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
						if main._trk[i].distance_to(q) - wide < land._half[i] + 0.2 and absf(main._trk_y[i] - t.origin.y) < 8.0:
							bad.append([i, snappedf(main._trk[i].distance_to(q) - wide, 0.1), box.size])
	_check(total > 5000 and bad.is_empty(), "%d plants, stones and boards, %d reach onto the asphalt %s" % [total, bad.size(), str(bad.slice(0, 4))])
	var loops := 0
	var outside := 0
	for kind: String in ["AudioStreamPlayer", "AudioStreamPlayer3D"]:
		for p in land.find_children("*", kind, true, false):
			var s := p.stream as AudioStreamWAV
			if s and s.loop_mode != AudioStreamWAV.LOOP_DISABLED:
				loops += 1
				outside += int(s.loop_end >= s.data.size() / 2) # the engine plays the frame at loop_end too: outside the memory it crashed the phone
	_check(loops > 1 and outside == 0, "%d looping sounds, %d read past their end" % [loops, outside])
	for w: Array in [[300, 0.0, 0.0, false], [2410, 1.0, 0.0, true], [3140, 0.0, 0.0, false], [4820, 0.0, 0.0, true], [6460, 0.0, 0.55, true], [7410, 0.0, 1.0, true], [10200, 0.0, 0.0, false], [11900, 0.0, 0.0, false]]:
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
	main._put_car(4860, 0.0, 0.0, 0.0)
	await process_frame
	main._respawn()
	await physics_frame
	_check(absf(main._nearest(main.car.global_position).x - 4860.0) < 3.0, "back on the road at the same place")

func _stops() -> void:
	var space := car.get_world_3d().direct_space_state
	for s: Vector2i in land.Data.STATIONS:
		var bad := 0
		for i in range(s.x - 42, s.x + 42):
			for v: float in [0.3, 1.0, 1.9]:
				if v < land.edge(i, s.y) - land._half[i] - 0.5:
					var p: Vector3 = land.on(i, s.y * (land._half[i] + v)).lerp(land.on(i + 1, s.y * (land._half[i + 1] + v)), 0.1)
					var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p + Vector3.DOWN * 2.0)
					q.exclude = [car.get_rid()]
					var hit := space.intersect_ray(q)
					if not hit or absf(hit.position.y - p.y) > 0.06:
						bad += 1
						print("       point %d, %.1f m in: %s" % [i, v, hit])
		_check(bad == 0, "station at %d: level way in, %d places wrong" % [s.x, bad])
		for from: int in [s.x - 40, s.x + 40]: # along the slanted rail at either end, pushed into it
			var way := 1.0 if from < s.x else -1.0
			main._put_car(from, s.y * (land.edge(from, s.y) - 2.0), (0.0 if way > 0.0 else PI) + 0.45 * s.y * way, 25.0)
			var worst := -99.0
			for i in 120:
				await physics_frame
				var near: Vector2 = main._nearest(car.global_position)
				worst = maxf(worst, absf(near.y) - lerpf(land.edge(int(near.x), s.y), land.edge(int(near.x) + 1, s.y), fposmod(near.x, 1.0)) - (land.RAIL - land.HALF))
			_check(worst < 0.0 and absf(car.global_position.y - main._trk_y[int(main._nearest(car.global_position).x)]) < 1.5, "station at %d, rail from %d: the car's middle stays %.1f m inside it" % [s.x, from, -worst])
