extends SceneTree
# Traffic in the city: nobody touches anybody or runs a red light, a car left in a lane is driven round, a crash shares out
# the speed by weight, a light knock is no reason to stay there, and nobody appears next to a respawned player. Wheels roll and
# steer, drivers blow the horn at whoever is in their way and look out for him before they pull out.
#   godot --headless --fixed-fps 60 --path . --script res://tests/city_traffic_test.gd [-- flow|crossing|crash|wheels|drivers]
const Kit := preload("res://scripts/city_kit.gd")
const Plan := preload("res://scripts/city_plan.gd")
const Signals := preload("res://scripts/city_signals.gd")
var main: Node
var car: RigidBody3D
var traffic: Node3D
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

func _put(x: float, z: float, way: Vector2, speed := 0.0) -> void:
	main._set_car(traffic.global_position + Vector3(x, 0, z), way, speed)
	car.gear = 0

func _run() -> void:
	await process_frame
	main.story.queue_free()
	main.story = null
	paused = false
	car = main.car
	main.Gfx.set_traffic(3) # this test was written for full roads
	traffic = main.city.traffic()
	main.Gfx.set_traffic(2)
	traffic._rng.seed = int(OS.get_environment("SEED")) if OS.has_environment("SEED") else 7
	var parts := OS.get_cmdline_user_args()
	if parts.is_empty() or "flow" in parts:
		await _flow("on the avenue by the chowk", 155, -307, Vector2.RIGHT, true) # on the wrong side: they come towards him
		await _flow("in a street", -218.7, -500, Vector2.UP, false)
		await _respawn()
	if parts.is_empty() or "crossing" in parts:
		await _left()
		await _knock()
	if parts.is_empty() or "crash" in parts:
		await _crash()
		await _queue()
		await _parked()
	if parts.is_empty() or "wheels" in parts:
		await _wheels()
	if parts.is_empty() or "drivers" in parts:
		await _drivers()
	print("PASS" if ok else "FAIL")
	quit()

# The player stands in a lane for 45 s.
func _flow(name: String, x: float, z: float, way: Vector2, past: bool) -> void:
	_put(x, z, way)
	await _frames(2)
	var from := {}
	var touching := 0
	var red := 0
	var across := 0
	var gone := 0.0
	var passed := 0
	for f in 2700:
		await _frames(1)
		for v in traffic.vehicles:
			if v.lane == null:
				continue
			gone += v.speed / 60.0
			var over: bool = v.lane.lit and v.s + v.half > v.lane.length # its nose is past the stop line
			if over and from.get(v) != v.lane:
				across += 1
				red += int(traffic._signals.state(v.lane.at, absf(v.lane.heading().x) > 0.5) in [Signals.RED, Signals.READY_])
				from[v] = v.lane
			elif not over:
				from.erase(v)
			var d: Vector3 = v.body.global_position - car.global_position
			passed += int(absf(d.dot(car.global_basis.z)) < v.speed / 120.0 and absf(d.dot(car.global_basis.x)) < 4.5 and absf(v.body.global_basis.z.dot(car.global_basis.z)) > 0.9 and absf(d.dot(car.global_basis.x)) > 1.5)
		if f % 5 == 0:
			for i in traffic.vehicles.size():
				for j in i:
					touching += int(_touch(traffic.vehicles[i], traffic.vehicles[j]))
	var n: int = traffic.vehicles.filter(func(v) -> bool: return v.lane != null).size()
	var kmh := gone / 45.0 / n * 3.6
	_check(name, touching == 0 and red == 0 and across > 20 and kmh > 12.0 and n > 40, "%d vehicles, %.0f km/h on average, %d touch; %d crossed at a light, %d of them at red" % [n, kmh, touching, across, red])
	if past:
		_check("they drive round the player", passed > 2 and car.linear_velocity.length() < 0.1, "%d passed in the next lane" % passed)

func _touch(v, o) -> bool:
	if v.lane == null or o.lane == null or absf(v.body.position.y - o.body.position.y) > 2.0:
		return false
	var d := Vector2(o.body.position.x - v.body.position.x, o.body.position.z - v.body.position.z)
	if d.length_squared() > 100.0:
		return false
	var z := Vector2(v.body.basis.z.x, v.body.basis.z.z)
	var p := Vector2(o.body.basis.z.x, o.body.basis.z.z)
	for n: Vector2 in [z, z.orthogonal(), p, p.orthogonal()]:
		if absf(d.dot(n)) > v.wide * 0.5 * absf(z.cross(n)) + v.half * absf(z.dot(n)) + o.wide * 0.5 * absf(p.cross(n)) + o.half * absf(p.dot(n)):
			return false
	return true

func _respawn() -> void:
	var least := INF
	for i in 6:
		_put(-370.0 + 150.0 * i, -440.0, Vector2.DOWN)
		await _frames(2)
		for v in traffic.vehicles:
			least = minf(least, v.body.global_position.distance_to(car.global_position))
		await _frames(60)
	_check("nobody appears next to the player", least > 25.0, "nearest %.0f m" % least)
	main._put_car(200, -3.0, 0.0, 0.0) # in the valley
	await _frames(3)
	_check("asleep while the player is elsewhere", not traffic.visible and not traffic.vehicles[0].body.is_inside_tree() or traffic.vehicles[0].body.process_mode == Node.PROCESS_MODE_DISABLED, "")

# At the crossing of two streets: the lanes that end there and lead `way`, from the middle outwards.
func _into(way: Vector2) -> Array:
	var at := Vector2i(Plan.COLS.find(225.0), Plan.ROWS.find(0.0))
	var some: Array = traffic.lanes.filter(func(l) -> bool: return l.at == at and l.kind != "" and l.heading().dot(way) > 0.9)
	some.sort_custom(func(a, b) -> bool: return a.off < b.off)
	return some

# One more for the row: stands on lane l with its nose `back` m before the end and wants to turn that way.
func _stand(row: Array, kind: String, l, back: float, turn: int) -> Object:
	for v in traffic.vehicles:
		if v.kind == kind and not v in row:
			row.append(v)
			traffic._enter(v, Vector2(9e9, 0), 0.0, false)
			v.speed = 0.0
			v.want = 0.0
			v.cruise = 1.0
			traffic._onto(v, l, l.length - back - v.half, 0.0, 0.0)
			v.over = 0.0
			for w in l.next:
				if w.turn == turn:
					v.then = w
			traffic._place(v)
			return v
	return null

func _empty(x: float, z: float) -> void: # nobody there but the player
	_put(x, z, Vector2.RIGHT)
	await _frames(3)
	for v in traffic.vehicles:
		traffic._leave(v)
		v.hit = false
		v.body.position = Vector3(0, -2, 0)

# Those who turn left let the oncoming ones pass and still get across in the same green, though somebody waits behind them.
func _left() -> void:
	await _empty(150, 2.7)
	var row := []
	var east := _into(Vector2.RIGHT)
	var west := _into(Vector2.LEFT)
	var left := [_stand(row, "sedan", east[0], 0.5, 0), _stand(row, "van", west[0], 0.5, 0)]
	var after := [_stand(row, "car", east[0], 8.0, 1), _stand(row, "rickshaw", west[0], 8.0, 1)]
	var first := [_stand(row, "car", west[1], 0.5, 1), _stand(row, "bus", west[1], 8.0, 1), _stand(row, "van", east[1], 0.5, 1)]
	var cross = _stand(row, "truck", _into(Vector2.DOWN)[0], 0.5, 1)
	traffic._signals.clock = Signals.HALF_TURN * 2.0 - Signals.ahead(east[0].at, true) - 1.0 # green in a second
	var goal := {}
	var over := {}
	var touching := 0
	for v in row:
		goal[v] = v.then.next[0]
	for f in 60 * 40:
		await _alone(row, 1)
		for v in row:
			if v.lane == goal[v] and not over.has(v):
				over[v] = f / 60.0 - 1.0
			for o in row:
				touching += int(v != o and _touch(v, o))
		if over.size() == row.size():
			break
	var late := func(some: Array) -> float: return some.map(func(v) -> float: return over.get(v, INF)).max()
	_check("turning left", late.call(first) < minf(over.get(left[0], 0.0), over.get(left[1], 0.0)) + 1.0 and late.call(left) < 18.0 and late.call(after) < 18.0 and over.get(cross, INF) < 26.0 and touching == 0,
			"the oncoming ones are over after %.1f s, those who turn after %.1f, the ones behind them after %.1f, the cross street after %.1f; %d touch" % [late.call(first), late.call(left), late.call(after), over.get(cross, INF), touching])

# Somebody is knocked in the middle of a crossing: he drives on, and until then the others do not come.
func _knock() -> void:
	await _empty(150, 2.7)
	var row := []
	var east := _into(Vector2.RIGHT)
	var cross = _stand(row, "car", _into(Vector2.DOWN)[0], 0.5, 1)
	var v = _stand(row, "van", east[1], 0.5, 1)
	var way = v.then
	traffic._leave(v)
	traffic._onto(v, way, 12.0, 0.0, 0.0)
	v.over = 0.0
	v.cruise = 0.0
	traffic._book(v, way)
	traffic._place(v)
	traffic._signals.clock = Signals.HALF_TURN * 2.0 - Signals.ahead(east[0].at, false) # the others have green
	var p: Vector3 = v.body.position
	_put(p.x - v.half - 2.75 - 0.4, p.z, Vector2.RIGHT, 1.2)
	traffic._prev_p = car.global_position
	await _alone(row, 60)
	var soft: bool = v.hit
	car.throttle_override = 0.5
	var t := 0
	while not v.hit and t < 180:
		await _alone(row, 1)
		t += 1
	car.throttle_override = 0.0
	car.brake_override = 1.0
	var gone := -1.0
	var came := -1.0
	v.cruise = 1.0
	for f in 60 * 45:
		await _alone(row, 1)
		if gone < 0.0 and not v.hit and v.way == null:
			gone = f / 60.0
		if came < 0.0 and cross.lane.kind == "":
			came = f / 60.0
	car.brake_override = 0.0
	_check("a touch does not stop anybody, a push does", not soft and t < 180, "pushed away after %.1f s" % (t / 60.0))
	_check("knocked on a crossing, he drives on", gone > 0.0 and gone < 12.0 and came > gone - 0.5 and came < 40.0, "gone after %.1f s, the cross street moves after %.1f" % [gone, came])

# An empty avenue with some vehicles standing one behind the other, the last one `room` m in front of the player.
func _line(kinds: Array, room: float, speed: float, aside := 0.0) -> Array:
	_put(255, -293, Vector2.RIGHT)
	await _frames(3)
	var lane = null
	for l in traffic.lanes:
		if l.kind == "A" and l.off == 7.0 and l.at == Vector2i(6, 3) and l.heading().x > 0.5:
			lane = l
	var row := []
	for v in traffic.vehicles:
		traffic._leave(v)
		v.hit = false
		v.body.position = Vector3(0, -2, 0)
	var x := 335.0
	for kind: String in kinds:
		for v in traffic.vehicles:
			if v.kind == kind and not v in row:
				row.append(v)
				x -= v.half
				traffic._enter(v, Vector2(9e9, 0), 0.0, false) # a clean start; there is no room so far out
				v.speed = 0.0
				v.want = 0.0
				v.cruise = 0.0
				traffic._onto(v, lane, x - lane.pts[0].x, 0.0, 0.0)
				v.over = 0.0
				traffic._place(v)
				x -= v.half + 1.8
				break
	_put(x + 1.8 - 2.75 - room, -293 + aside, Vector2.RIGHT, speed)
	traffic._prev_p = car.global_position
	return row

func _alone(row: Array, n: int) -> void: # nobody else comes by
	for i in n:
		await _frames(1)
		for v in traffic.vehicles:
			if v.lane and not v in row:
				traffic._leave(v)
				v.body.position = Vector3(0, -2, 0)

func _crash() -> void:
	for c: Array in [["rickshaw", 0.0], ["sedan", 0.0], ["sedan", 1.1], ["bus", 0.0]]:
		var row: Array = await _line([c[0]], 6.0, 100.0 / 3.6, c[1])
		var v = row[0]
		var before := 0.0
		var top := car.global_position.y
		for i in 60:
			before = car.linear_velocity.x
			await _alone(row, 1)
			if v.hit:
				break
		var after := car.linear_velocity.x
		var other: float = v.body.linear_velocity.x
		var spin := absf(v.body.angular_velocity.y)
		var push := car.mass * before
		var kept: float = car.mass * after + v.body.mass * other
		for i in 120:
			await _alone(row, 1)
			top = maxf(top, car.global_position.y)
		_check("100 km/h into a standing %s%s" % [c[0], " off centre" if c[1] else ""], v.hit and absf(kept - push) < push * 0.03 and after < before * 0.85 and other > after * 0.85 and top < traffic.global_position.y + 0.9 \
				and (spin > 0.5) == (c[1] > 0.0), "%.0f to %.0f km/h, the other to %.0f; momentum %+.1f %%, top %.2f m" % [before * 3.6, after * 3.6, other * 3.6, (kept / push - 1.0) * 100.0, top - traffic.global_position.y])
	var row: Array = await _line(["van"], 1.0, 4.0) # a light knock
	row[0].cruise = 0.9
	row[0].want = 0.0
	var knocked := false
	var back := 0
	for i in 600:
		await _alone(row, 1)
		knocked = knocked or row[0].hit
		if knocked and not row[0].hit:
			back += 1
	_check("drives on after a light knock", knocked and back > 100 and row[0].body.global_position.x > car.global_position.x + 10.0, "%.0f m ahead after 10 s" % (row[0].body.global_position.x - car.global_position.x))

func _queue() -> void: # the blow goes through a queue
	var row: Array = await _line(["car", "van", "sedan", "car"], 6.0, 33.3)
	await _alone(row, 60)
	var kmh := row.map(func(v) -> float: return v.body.linear_velocity.x * 3.6)
	await _alone(row, 300)
	var low: float = row.map(func(v) -> float: return v.body.position.y).min()
	_check("120 km/h into a queue of four", row.all(func(v) -> bool: return v.hit or v.held < 3.0) and low > -0.2 and car.linear_velocity.length() < 1.0, "after 1 s they do %s km/h, lowest %.2f m" % [kmh.map(func(k: float) -> int: return roundi(k)), low])
	for i in row.size():
		for j in i:
			var gap: float = row[i].body.position.distance_to(row[j].body.position)
			if gap < 2.0:
				_check("no two in the same place", false, "%.1f m" % gap)

func _parked() -> void: # one in a bay gets its share of the blow like any other, and stands there again when the player has gone
	var v = null
	for e in traffic._parked:
		var free := func(q: Vector3) -> bool: # not where the player runs up to it
			var d: Vector3 = e.home.basis.inverse() * (q - e.home.origin)
			return absf(d.x) > 2.6 or d.z > -1.0 or d.z < -20.0
		if e.kind == "sedan" and traffic._parked.all(func(o) -> bool: return free.call(o.home.origin)) and main.city._props.things.all(func(t) -> bool: return free.call(t.xf.origin)):
			v = e
			break
	var z: Vector3 = v.home.basis.z
	var from: Vector3 = v.home.origin - z * (v.half + 2.75 + 6.0)
	_put(from.x, from.z, Vector2(z.x, z.z), 70.0 / 3.6)
	var before := 0.0
	for i in 60:
		before = car.linear_velocity.dot(z)
		await _alone([], 1)
		if v.hit:
			break
	var after := car.linear_velocity.dot(z)
	var other: float = v.body.linear_velocity.dot(z)
	await _alone([], 90)
	var moved: float = v.body.position.distance_to(v.home.origin)
	_check("70 km/h into a parked sedan", v.hit and absf(car.mass * after + v.body.mass * other - car.mass * before) < car.mass * before * 0.03 and moved > 3.0 and v.body.position.y > -0.1,
			"%.0f to %.0f km/h, the other to %.0f and %.1f m on; %d stand in the city" % [before * 3.6, after * 3.6, other * 3.6, moved, traffic._parked.size()])
	_put(450, -300, Vector2.RIGHT)
	await _alone([], 20)
	_check("...and it is back in its bay later", not v.hit and v.body.freeze and v.body.transform.is_equal_approx(v.home), "")

func _wheels() -> void:
	var bad := []
	for kind: String in traffic.TOWN:
		var hubs := Array(traffic.Cars.hubs(traffic.Cars.model(kind))).filter(func(h: Vector4) -> bool: return h.y > 0.0)
		var size: Vector3 = traffic.TOWN[kind].size
		if hubs.size() < 3 or not hubs.all(func(h: Vector4) -> bool: return h.y > 0.2 and h.y < 0.5 and absf(h.x) < size.x * 0.5 and absf(h.z) < size.z * 0.5) \
				or not hubs.any(func(h: Vector4) -> bool: return h.w == 1.0) or not hubs.any(func(h: Vector4) -> bool: return h.w == 0.0):
			bad.append([kind, hubs])
	_check("every kind has its wheels", bad.is_empty(), str(bad))
	traffic._plain = 400.0 # farther away than that they stand still
	await _empty(150, 2.7)
	var row := []
	var most := {}
	for turn: int in [0, 2]: # left, right
		var some := _into(Vector2.RIGHT)
		var v = _stand(row, ["sedan", "car"][turn / 2], some[0 if turn == 0 else -1], 0.5, turn)
		traffic._signals.clock = Signals.HALF_TURN * 2.0 - Signals.ahead(v.lane.at, true) - 1.0
		var from: Vector3 = v.body.position
		var way := 0.0
		var rolled: float = v.rolled
		most[turn] = [0.0, 0.0, 0.0, 0.0]
		for f in 60 * 14:
			await _alone(row, 1)
			way += from.distance_to(v.body.position)
			from = v.body.position
			if absf(v.steer) > absf(most[turn][0]):
				most[turn][0] = v.steer
			if absf(v.tilt.x) > absf(most[turn][1]):
				most[turn][1] = v.tilt.x
			if v.lane.kind != "" and v.was and v.was.turn == turn and v.s > 20.0:
				break
		most[turn][2] = (v.rolled - rolled) / way
		v.cruise = 0.0 # and now he stops
		for f in 60 * 3:
			await _alone(row, 1)
			most[turn][3] = maxf(most[turn][3], v.tilt.y)
	_check("the front wheels turn into the bend", most[0][0] > 0.10 and most[0][0] < 0.6 and most[2][0] < -0.10 and most[2][0] > -0.6, "%.0f deg to the left, %.0f to the right" % [rad_to_deg(most[0][0]), rad_to_deg(-most[2][0])])
	_check("they roll as far as it drives", absf(most[0][2] - 1.0) < 0.03 and absf(most[2][2] - 1.0) < 0.03, "%.3f, %.3f" % [most[0][2], most[2][2]])
	_check("the body leans out of the bend and dips when he brakes", most[0][1] > 0.005 and most[2][1] < -0.005 and most[0][3] > 0.008 and most[2][3] > 0.008, "%.1f and %.1f deg, dips %.1f" % [rad_to_deg(most[0][1]), rad_to_deg(most[2][1]), rad_to_deg(most[0][3])])

func _blows(v) -> bool:
	return traffic._horns.any(func(h) -> bool: return h.v == v and h.box.playing)

func _drivers() -> void:
	# the player stands in a lane with no other beside it
	await _empty(150, 2.7)
	var alone: Array = traffic.lanes.filter(func(l) -> bool: return l.kind == "S" and l.beside.is_empty() and l.length > 90.0)
	if alone.is_empty():
		alone = traffic.lanes.filter(func(l) -> bool: return l.kind != "" and l.beside.is_empty() and l.length > 90.0)
	var l = alone[0]
	var row := []
	var v = _stand(row, "car", l, l.length - 25.0, 1)
	var p: Vector2 = l.point(70.0)
	_put(p.x, p.y, l.heading())
	traffic._prev_p = car.global_position
	var first := -1.0
	var count := 0
	var was := false
	for f in 60 * 25:
		await _alone(row, 1)
		if _blows(v) and not was:
			count += 1
			if first < 0.0:
				first = f / 60.0
		was = _blows(v)
	_check("he blows the horn at a player who blocks the lane", first > 3.0 and first < 15.0 and count >= 2 and count <= 8 and not v.hit, "after %.1f s, %d times in 25 s" % [first, count])
	# hit from behind: the horn, and the tyres stop it
	row = await _line(["sedan"], 6.0, 60.0 / 3.6)
	v = row[0]
	var horn := false
	var from := 0.0
	var fast := 0.0
	for f in 60 * 6:
		await _alone(row, 1)
		if v.hit and fast == 0.0:
			from = v.body.position.x
			fast = v.body.linear_velocity.x
		horn = horn or _blows(v)
	_check("hit, he blows the horn and brakes on his tyres", horn and fast > 4.0 and v.body.position.x - from > 2.0 and v.body.linear_velocity.length() < 0.3 and v.body.global_basis.y.y > 0.99, "%.0f km/h, %.1f m" % [fast * 3.6, v.body.position.x - from])
	# hit from the side: it slides, and not far
	row = await _line(["sedan"], 40.0, 0.0)
	v = row[0]
	traffic._let_go(v)
	v.body.linear_velocity = Vector3(0, 0, 6.0)
	var side: float = v.body.position.z
	await _alone(row, 60 * 3)
	side = v.body.position.z - side
	_check("pushed sideways it slides on its tyres", side > 1.2 and side < 4.5, "%.1f m at 22 km/h" % side)
	# the light is green for him, but the player comes through at red
	await _empty(150, 2.7)
	row = []
	v = _stand(row, "car", _into(Vector2.DOWN)[0], 0.5, 1)
	var east = _into(Vector2.RIGHT)[0]
	traffic._signals.clock = Signals.HALF_TURN * 2.0 - Signals.ahead(east.at, false) - 0.2 # green in a moment
	p = east.point(east.length - 50.0)
	_put(p.x, p.y, Vector2.RIGHT, 24.0)
	traffic._prev_p = car.global_position
	var over := -1.0
	var gone := -1.0
	for f in 60 * 12:
		await _alone(row, 1)
		if over < 0.0 and car.global_position.x - traffic.global_position.x > east.pts[-1].x + 15.0:
			over = f / 60.0
		if gone < 0.0 and v.lane.kind == "":
			gone = f / 60.0
	_check("he looks before he drives off, green or not", not v.hit and over > 0.0 and gone > over - 0.8 and gone < over + 6.0, "the player is over after %.1f s, he goes after %.1f" % [over, gone])
