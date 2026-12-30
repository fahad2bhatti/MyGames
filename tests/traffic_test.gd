extends SceneTree
# Traffic on the valley road: it flows without touching itself, stops behind a parked player, is never under a respawned
# car, crashes stay on the road, and an autopilot that dodges it can still clear chapter 4 (10 gates).
#   godot --headless --fixed-fps 60 --path . --script res://tests/traffic_test.gd
const Traffic := preload("res://scripts/traffic.gd")
var main: Node
var car: RigidBody3D
var traffic: Node3D
var hits := 0
var ok := true

func _initialize() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", "open")
	cfg.save("user://map.cfg")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()

func _check(name: String, good: bool, info: String) -> void:
	print(("  ok   " if good else "  FAIL ") + name + ": " + info)
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		main._cp_t = 60.0
		await physics_frame

func _run() -> void:
	await process_frame
	main.story.queue_free()
	main.story = null
	paused = false
	car = main.car
	main.Gfx.set_traffic(3) # this test was written for full roads
	traffic = Traffic.new()
	main.Gfx.set_traffic(2)
	traffic._rng.seed = int(OS.get_environment("SEED")) if OS.has_environment("SEED") else 7
	main.add_child(traffic)
	car.body_entered.connect(func(b: Node) -> void: hits += int(b.get_parent() == traffic))
	await _flow()
	await _respawns()
	await _crashes()
	await _passes()
	await _gates()
	print("PASS" if ok else "FAIL")
	quit()

# The player stands in the lane for 60 s.
func _flow() -> void:
	main._put_car(200, -3.0, 0.0, 0.0)
	var gap := INF
	var fastest := 0.0
	for f in 3600:
		await _frames(1)
		for a in traffic.vehicles:
			fastest = maxf(fastest, a.speed)
			for b in traffic.vehicles:
				if a != b and a.dir == b.dir:
					gap = minf(gap, absf(traffic._ahead(a.u, b.u)) - a.half - b.half)
	var queued: int = traffic.vehicles.filter(func(v) -> bool: return v.speed < 0.5).size()
	_check("traffic keeps its distance", gap > 1.0 and fastest > 14.0, "closest %.1f m, fastest %.0f km/h" % [gap, fastest * 3.6])
	_check("traffic stops behind a parked player", hits == 0 and queued > 0, "%d hits, %d waiting" % [hits, queued])

func _respawns() -> void:
	hits = 0
	var nearest := INF
	for i in range(0, main._trk.size(), 40):
		main._put_car(i, -3.0, 0.0, 0.0)
		await _frames(3)
		for v in traffic.vehicles:
			nearest = minf(nearest, absf(traffic._ahead(i, v.u)))
	_check("respawned car has a free road", hits == 0 and nearest > 60.0, "%d hits, nearest vehicle %.0f m" % [hits, nearest])

func _crashes() -> void:
	for kind in ["truck", "rickshaw", "car"]:
		for dir in [1.0, -1.0]:
			for kmh in [80.0, 160.0, 270.0]:
				var v = traffic.vehicles.filter(func(x) -> bool: return x.kind == kind and x.dir == dir)[0]
				main._put_car(100, 0.0, 0.0, 0.0) # car.gd cancels a new speed when the car is placed within 4 m of where it was
				await _frames(1)
				main._put_car(300, -3.0 * dir, 0.0, kmh / 3.6)
				await _frames(2)
				for i in traffic.vehicles.size(): # everyone else out of the way
					traffic.vehicles[i].u = 300.0 - (100.0 + 28.0 * i) / traffic._step
				traffic._respawn(v, 400.0) # whole again after the last crash
				v.u = 300.0 + (20.0 if dir > 0.0 else 30.0) / traffic._step
				v.cruise = traffic.KINDS[kind].speed[0]
				v.speed = v.cruise
				var sunk := 0.0
				car.throttle_override = 0.3
				var top := 0.0
				var off := 0.0
				var up := 1.0
				var before := 0.0
				for f in 240:
					if not v.hit:
						before = car.linear_velocity.length()
					var near: Vector2 = main._nearest(car.global_position)
					car.steer_override = 0.0
					if not v.hit and f > 30: # landed from the drop
						_steer(near, v.off)
					await _frames(1)
					near = main._nearest(car.global_position)
					main._hint = int(v.u)
					var at: Vector2 = main._nearest(v.body.global_position)
					if absf(at.y) < main.ROAD_HALF:
						sunk = maxf(sunk, main._trk_y[int(at.x) % main._trk.size()] - v.body.global_position.y)
					main._hint = int(near.x)
					top = maxf(top, car.global_position.y - main._trk_y[int(near.x) % main._trk.size()])
					off = maxf(off, absf(near.y))
					up = minf(up, car.global_transform.basis.y.y)
				car.throttle_override = 1.0
				var from := car.global_position
				await _frames(180)
				var drove := car.global_position.distance_to(from)
				if drove < 5.0: # blocked by the wreck: reverse must get it out
					car.throttle_override = -1.0
					from = car.global_position
					await _frames(150)
					_check("reverse frees the car", car.global_position.distance_to(from) > 4.0, "%.1f m in 2.5 s" % car.global_position.distance_to(from))
				_check("%s %s at %d km/h" % [kind, "from behind" if dir > 0.0 else "head-on", kmh], v.hit and top < 2.5 and off < main.GUARD_OFF and up > 0.7 and sunk < 1.0,
					"hit %s at %d km/h, highest %.1f m, off centre %.1f m, upright %.2f, drove on %.0f m, vehicle at most %.1f m under the road" % [v.hit, before * 3.6, top, off, up, drove, sunk])
	car.throttle_override = 0.0

# Past one vehicle at a set sideways distance: only close and fast scores, oncoming double, a crash nothing.
func _passes() -> void:
	var got := {}
	for c: Array in [["close", 1.0, 0.7, 120.0], ["oncoming", -1.0, 0.7, 120.0], ["wider", 1.0, 1.3, 120.0], ["own lane", -1.0, 3.0, 120.0], ["slow", -1.0, 0.7, 40.0], ["crash", 1.0, -1.5, 120.0]]:
		var v = traffic.vehicles.filter(func(x) -> bool: return x.kind == "car" and x.dir == c[1])[0]
		main._put_car(100, 0.0, 0.0, 0.0)
		await _frames(1)
		traffic._respawn(v, 400.0)
		var lane: float = v.off + ((v.wide + traffic.CAR_WIDE) * 0.5 + c[2]) * c[1] # towards the middle of the road
		main._put_car(200, lane, 0.0, c[3] / 3.6)
		await _frames(2)
		for i in traffic.vehicles.size():
			traffic.vehicles[i].u = 200.0 - (100.0 + 28.0 * i) / traffic._step
		v.u = 200.0 + (30.0 if c[1] > 0.0 else 60.0) / traffic._step
		v.speed = 10.0
		v.cruise = 10.0
		main.score = 0
		for f in 300:
			var near: Vector2 = main._nearest(car.global_position)
			_steer(near, v.off + ((v.wide + traffic.CAR_WIDE) * 0.5 + c[2]) * c[1] if not v.hit else lane)
			car.throttle_override = 1.0 if car.linear_velocity.length() * 3.6 < c[3] else 0.0
			await _frames(1)
			if traffic._ahead(near.x, v.u) < -12.0:
				break
		got[c[0]] = main.score
	car.throttle_override = 0.0
	_check("close passes score", got.close > 0 and got.oncoming > got.close * 1.5 and got.wider < got.close and got["own lane"] == 0 and got.slow == 0 and got.crash == 0, str(got))
	main.score = 50
	main._restart()
	_check("restart clears the score", main.score == 0, str(main.score))

func _steer(near: Vector2, lane: float) -> void:
	var v := car.linear_velocity.length()
	var look := clampf(v * 0.5, 9.0, 25.0)
	var target: Vector3 = traffic._point(near.x + look / 6.0, lane)
	var to := target - car.global_position
	to.y = 0.0
	var turn := car.global_transform.basis.z.signed_angle_to(to, Vector3.UP)
	car.steer_override = clampf(atan(6.2 * sin(turn) / to.length()) / car.steer_lock, -1.0, 1.0)

func _gates() -> void:
	main._restart()
	var r: Array = await _autopilot(func() -> bool: return main._cp_next > 10 or main._cp_over > 0.0, func() -> float: return main._cp_t)
	_check("%s clears 10 gates through traffic" % car.spec.name, main._cp_next > 10, "%d gates in %.0f s, least time left %.0f s, touched %d vehicles, score %d" % [main._cp_next - 1, r[0], r[1], hits, main.score])

# Drives until done.call(), moving to whichever lane is free and braking when none is. left_m: m to a place to stop at.
# Returns [seconds driven, least time left].
func _autopilot(done: Callable, clock_now: Callable, left_m := Callable()) -> Array:
	hits = 0
	var n: int = main._trk.size()
	var lane := -3.0
	var t := 0
	var clock := INF
	var stuck := 0
	while not done.call() and t < 60 * 260:
		t += 1
		clock = minf(clock, clock_now.call())
		var near: Vector2 = main._nearest(car.global_position)
		var v := car.linear_velocity.length()
		var room := {}
		for want: float in [-3.0, 0.0, 3.0]:
			room[want] = 400.0
			for o in traffic.vehicles:
				var ahead: float = traffic._ahead(near.x, o.u)
				if ahead > -5.0 and absf(o.off - want) < traffic.KINDS[o.kind].size.x * 0.5 + 1.5:
					room[want] = minf(room[want], maxf(ahead - 7.0, 0.0) * v / maxf(v - o.speed * o.dir, 1.0)) # distance I cover before we meet
		for want: float in room:
			if room[want] > room[lane] + 25.0:
				lane = want
		_steer(near, lane)
		var vmax := 45.0 # 160 km/h: careful, but well above the 107 km/h the clock asks for
		var j := 2
		while j * 6.0 < v * v / 18.0 + 45.0:
			var curv: float = absf(main._tangent((int(near.x) + j) % n).angle_to(main._tangent((int(near.x) + j + 3) % n))) / 18.0
			if curv > 0.0005:
				vmax = minf(vmax, sqrt(1.05 * 9.8 / curv + 16.0 * maxf(j * 6.0 - 10.0, 0.0)))
			j += 1
		if room[lane] < 200.0:
			vmax = minf(vmax, sqrt(18.0 * room[lane]) + 6.0)
		if left_m.is_valid():
			vmax = minf(vmax, sqrt(10.0 * maxf(left_m.call(), 0.0)))
		car.brake_override = clampf((v - vmax) / 6.0, 0.25, 1.0) if v > vmax + 1.0 else 0.0
		car.throttle_override = 0.0 if v > vmax + 1.0 else (1.0 if v < vmax - 1.0 else 0.3)
		stuck = stuck + 1 if v < 1.0 or stuck > 60 else 0 # a second at a standstill: back off for two, as a player would
		if stuck > 60 and stuck < 180:
			car.throttle_override = -1.0
			car.brake_override = 0.0
			car.steer_override = 0.0
		elif stuck >= 180:
			stuck = 0
		await physics_frame
	return [t / 60.0, clock]
