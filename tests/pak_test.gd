extends SceneTree
# From Islamabad to Passu (scripts/pak.gd): asphalt all along every road, rails that hold, boards that can be read, tunnels one
# drives through into the next place, and regions that are freed once they are far behind.
#   godot --headless --fixed-fps 60 --path . --script res://tests/pak_test.gd -- road murree     (one place)
#   ... -- drive naran 1      (from one end to the other, 1 north, -1 south)
#   ... -- cross murree 1     (through the tunnel into the next place; -1 the one before)
#   ... -- free murree 1      (a place far behind goes)
#   ... -- toll motorway      (its bars lift for who stops, and break)
#   ... -- exit hasan         (off the motorway into the city and back onto it, from both directions)
#   ... -- rest hasan         (through the service areas)
const Pak := preload("res://scripts/pak.gd")
const SNOW := 5.0 # m/s^2 that the driver asks of snow
var main: Node
var car: RigidBody3D
var land: Node3D
var ok := true
var part := OS.get_cmdline_user_args()

func _initialize() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", part[1] if part.size() > 1 else "motorway")
	cfg.save("user://map.cfg")
	load("res://scripts/car.gd").set_pick(13) # SARDAR V8: the slowest road car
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

func _under_slide(i: int, off: float) -> bool: # LONG DRIVE: debris lies on that lane (tests/slides_test.gd looks at it) or there is no asphalt (bad_road_test.gd)
	if land.bad and i >= land.bad.spot.from and i <= land.bad.spot.to:
		return true
	return land.slides != null and land.slides.list.any(func(s: Dictionary) -> bool: return i >= s.from - 4 and i <= s.to + 4 and (s.closed or off * s.side > -0.45))

func _road() -> void:
	var n: int = land.half.size()
	_check(not land.lost(car.global_position) and absf(land.guard(car.global_position)[1]) < land.guard(car.global_position)[2], "a drive starts on the road")
	var bad := []
	var open := []
	for i in range(1, n - (8 if land._closed else 1), 2): # Passu ends at a block
		for off: float in [-0.92, -0.5, 0.06, 0.5, 0.92]:
			if _under_slide(i, off):
				continue
			var p: Vector3 = land.on(i, off * land.half[i])
			var hit := _ray(p + Vector3(0.013, 3.0, 0.017), p + Vector3(0.013, -2.0, 0.017))
			if hit.is_empty() or absf(hit.position.y - p.y) > 0.25 or not str(hit.collider.get_parent().name).begins_with("Road"):
				bad.append([i, off, hit.position.y - p.y if hit else INF, hit.collider.get_parent().name if hit else ""])
		if i % 6 == 1:
			for s: float in [1.0, -1.0]: # a car must not get out anywhere
				var beside: Vector3 = (land.on(i + 1, 0.0) - land.on(i, 0.0)) * 0.1 # not right through the joint of two pieces
				var hit := _ray(land.on(i, s * land.half[i] * 0.8, 1.2) + beside, land.on(i, s * (maxf(land._edge[int(s < 0.0)][i], land._edge[int(s < 0.0)][i + 1]) + 5.0), 1.2) + beside) # that of the ramp where one runs along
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
	var mid := n / 2
	while land._beside(land.on(mid, land.half[mid] + 30.0)): # not in a service area
		mid += 10
	main.car.global_position = land.on(mid, land.half[mid] + 30.0, 4.0)
	main._nearest(car.global_position)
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
		var limit := 70.0 if here.motor else 34.0
		for k in range(2, 40): # a bend within braking distance decides
			var a := clampi(i + k * way, 2, m - 3)
			var bend: float = absf((main._trk[a] - main._trk[a - 2]).angle_to(main._trk[a + 2] - main._trk[a])) / 6.0
			limit = minf(limit, sqrt(lerpf(8.5 if car.spec.calm == 1.0 else 5.0, SNOW, car.snow) / maxf(bend, 0.0004) + 2.0 * lerpf(5.0, SNOW, car.snow) * maxf(k * 3.0 - 8.0, 0.0)))
		var j := i + (3 + int(speed * 0.16)) * way
		var aim: Vector3 = here.on(clampi(j, 0, m - 1), -way * here.half[clampi(j, 0, m - 1)] * 0.45)
		if here.motor and here._d.toll > 0: # keep to a lane of the plaza, and pay
			if absi(j - here._d.toll) < 60:
				aim = here.on(j, -way * 13.0)
			limit = minf(limit, _pay(here._more, way, 13.0))
		var waits := false
		if here.slides: # a landslide: wait while the road is closed, then past it in the free lane
			for s: int in here.slides.list.size():
				var sl: Dictionary = here.slides.list[s]
				var before: int = (sl.from - i) if way > 0 else (i - sl.to)
				var beyond: int = (i - sl.to) if way > 0 else (sl.from - i)
				if before < 45 and beyond < 5:
					limit = minf(limit, sqrt(81.0 + 8.0 * maxf(before * 3.0 - 30.0, 0.0)))
					if before < 9:
						aim = here.on(j, -sl.side * here.half[j] * 0.55)
					if here.slides.shut(s):
						limit = minf(limit, sqrt(8.0 * maxf(before * 3.0 - 36.0, 0.0)))
						waits = limit < 1.0
		if j < 0 or j >= m: # into the next place
			var e: Dictionary = (here.ends + here.seams)[-1 if way > 0 else 0]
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
		stuck = stuck + 1 if speed < 1.0 and frames > 240 and not waits else 0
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

func _pay(more: Node3D, way: int, x: float) -> float: # how fast one may come to the bar
	for b: Object in more.bars:
		if b.way == way and is_equal_approx(b.x, way * x):
			var to: float = (more.plaza.affine_inverse() * car.global_position).z * way + more.HUT
			return INF if b.up or to < 0.0 else maxf(sqrt(8.0 * maxf(to - car.spec.hull.z - 2.0, 0.0)), 1.5 if to > car.spec.hull.z + 3.0 else 0.0)
	return INF

func _toll() -> void:
	var more: Node3D = land._more
	var toll: int = land._d.toll
	_check(more.bars.size() == 10, "five lanes in each direction")
	for way: int in [1, -1]:
		main.score = 1000
		var at: Array = [land.on(toll - way * 50, -way * 13.0), land._lane(toll - way * 50, way)[1]]
		main._set_car(at[0], at[1], 0.0, 0.0)
		var said := {}
		var stop := false
		for f in 60 * 40:
			var to: Vector3 = car.global_transform.affine_inverse() * land.on(int(main._nearest(car.global_position).x) + 6 * way, -way * 13.0)
			var speed := car.linear_velocity.length()
			var limit := minf(16.0, _pay(more, way, 13.0))
			car.steer_override = clampf(atan2(to.x, to.z) * 2.2, -1.0, 1.0)
			car.throttle_override = 0.5 if speed < limit - 0.5 else 0.0
			car.brake_override = clampf((speed - limit) * 0.25, 0.0, 1.0)
			await physics_frame
			stop = stop or speed < 1.0 and f > 100
			said[more.told] = true
			if (int(main._nearest(car.global_position).x) - toll) * way > 25:
				break
		_check(stop and main.score == 980 and said.keys().any(func(t: String) -> bool: return t.begins_with("TOLL PAID")) and not more.bars.any(func(b: Object) -> bool: return b.broken),
			"way %d: the bar lifts for who stops, score 1000 -> %d, said %s" % [way, main.score, said.keys()])
		_check(more.bars.all(func(b: Object) -> bool: return not b.up), "and it is down again")
		main.score = 1000 # now without stopping
		main._set_car(land.on(toll - way * 30, -way * 8.0), at[1], 40.0, 0.0)
		car.throttle_override = 0.0
		car.brake_override = 0.0
		for f in 180:
			var to: Vector3 = car.global_transform.affine_inverse() * land.on(int(main._nearest(car.global_position).x) + 9 * way, -way * 8.0)
			car.steer_override = clampf(atan2(to.x, to.z) * 2.2, -1.0, 1.0)
			await physics_frame
		_check(main.score == 800 and more.bars.filter(func(b: Object) -> bool: return b.broken).size() == 1 and car.linear_velocity.length() > 15.0, "way %d: through it at 144 km/h: fined, score %d, still %.0f km/h" % [way, main.score, car.linear_velocity.length() * 3.6])
		main._set_car(land.on(toll + 200, -9.0), at[1], 0.0, 0.0)
		for f in 3:
			await physics_frame
		_check(not more.bars.any(func(b: Object) -> bool: return b.broken), "far away it is mended")

# Along a line of points with the wheel and the pedals; fails where the car leaves the road, turns over or stops.
func _follow(path: PackedVector3Array, most: float, what: String) -> void:
	var t := (path[1] - path[0]).normalized()
	main._set_car(path[0], Vector2(t.x, t.z), 0.0, 0.0)
	var at := 0
	var stuck := 0
	var hits := 0
	var f := 0
	while f < 60 * 400:
		f += 1
		var p := car.global_position
		while at < path.size() - 1 and Vector2(p.x - path[at + 1].x, p.z - path[at + 1].z).length() < Vector2(p.x - path[at].x, p.z - path[at].z).length() + 0.01:
			at += 1
		if at >= path.size() - 3:
			break
		var speed := car.linear_velocity.length()
		var limit := most
		for k in range(at + 1, mini(at + 30, path.size() - 2)):
			var bend := Vector2(path[k].x - path[k - 1].x, path[k].z - path[k - 1].z).angle_to(Vector2(path[k + 1].x - path[k].x, path[k + 1].z - path[k].z))
			limit = minf(limit, sqrt(6.0 / maxf(absf(bend) / 3.0, 0.0004) + 2.0 * 4.0 * maxf((k - at) * 3.0 - 6.0, 0.0)))
		var to: Vector3 = car.global_transform.affine_inverse() * path[mini(at + 2 + int(speed * 0.14), path.size() - 1)]
		car.steer_override = clampf(atan2(to.x, to.z) * 2.2, -1.0, 1.0)
		car.throttle_override = 0.6 if speed < limit - 1.0 else 0.0
		car.brake_override = clampf((speed - limit) * 0.25, 0.0, 1.0)
		await physics_frame
		hits += int(car.rail_contact)
		stuck = stuck + 1 if speed < 1.0 and f > 200 else 0
		if stuck > 240 or main._off_t > 0.5 or car.global_basis.y.y < 0.5 or absf(p.y - path[at].y) > 4.0:
			_check(false, "%s: stopped at point %d of %d, %s, %.0f km/h, off %.1f, %.1f m above" % [what, at, path.size(), p, speed * 3.6, main._off_t, p.y - path[at].y])
			return
	_check(hits < f * 0.05, "%s in %.0f s, against a rail %.1f s" % [what, f / 60.0, hits / 60.0])

func _smooth(line: Array) -> PackedVector3Array: # corners become bends, points 3 m apart
	var c := Curve3D.new()
	for p: Vector3 in line:
		c.add_point(p)
	var even := PackedVector3Array()
	for m in range(0, int(c.get_baked_length()), 3):
		even.append(c.sample_baked(m))
	for turn in 14:
		for i in range(1, even.size() - 1):
			even[i] = (even[i - 1] + even[i] * 2.0 + even[i + 1]) / 4.0
	return even

func _beside(line: PackedVector3Array, from: int, to: int, right: float) -> Array: # its points from..to, that many m right of the way one goes
	var out := []
	var way := 1 if to > from else -1
	for i in range(from, to, way):
		out.append(line[i] - land.left_of(line, i) * right * way)
	return out

func _exit() -> void:
	var line: PackedVector3Array = land.line_of()
	for e: Dictionary in land._d.exits:
		var road: PackedVector3Array = land._spurs[0].line
		var city: PackedVector3Array = land._streets[0]
		for l: PackedVector3Array in land._streets.slice(0, land._streets.size() - land._spurs.size()): # the street that goes on from the gate
			if l.size() > 24 and minf(l[0].distance_to(e.gate), l[-1].distance_to(e.gate)) < minf(city[0].distance_to(e.gate), city[-1].distance_to(e.gate)):
				city = l
		if city[0].distance_to(e.gate) > city[-1].distance_to(e.gate):
			city = city.duplicate()
			city.reverse()
		for way: int in [1, -1]:
			var k := 1 if way < 0 else 3 # the ramps right of the road for that way: behind and before the crossroad for who goes north
			var off: PackedVector3Array = land._spurs[k + 1 if way > 0 else k].line
			var up: PackedVector3Array = land._spurs[k if way > 0 else k + 1].line
			var near: int = 66 if e.side == -way else 3 # where the ramps meet the road to the city
			var into := _beside(line, e.at - way * 190, e.at - way * 128, 11.0) + _beside(off, 30, off.size() - 2, 0.0) + _beside(road, near + 2, road.size() - 3, 2.5) + _beside(city, 2, mini(city.size() - 2, 50), 2.0)
			await _follow(_smooth(into), 26.0, "way %d: off the motorway into %s" % [way, e.name])
			_check(not land.lost(car.global_position) and land._beside(car.global_position), "that is a street of %s" % e.name)
			var rescue: Array = land.rescue(car.global_position, Vector2(0, 1))
			_check(rescue[0].distance_to(car.global_position) < 30.0, "RESET leaves the car in the city")
			var out := _beside(city, mini(city.size() - 2, 50), 2, 2.0) + _beside(road, road.size() - 3, near + 2, 2.5) + _beside(up, up.size() - 2, 30, 0.0) + _beside(line, e.at + way * 128, e.at + way * 200, 11.0)
			await _follow(_smooth(out), 26.0, "way %d: from %s back onto the motorway" % [way, e.name])
			_check(land._off(car.global_position) < land.half[main._hint], "and there it is")

func _rest() -> void:
	var line: PackedVector3Array = land.line_of()
	for k in land._d.rests.size():
		var at: int = land._d.rests[k][0]
		var way: int = -land._d.rests[k][1]
		var s: Dictionary = land._spurs[5 * land._d.exits.size() + k]
		var path := _beside(line, at - way * 170, at - way * 112, 11.0)
		for u in range(-300, 301, 6): # along the lane before the pumps
			path.append(land._more._there(u, minf(s.half[s.line.size() / 2 + u / 3], 4.2), s).origin)
		path += _beside(line, at + way * 112, at + way * 170, 11.0)
		await _follow(_smooth(path), 22.0, "through the service area %d" % k)
		for v: float in [5.0, 9.0]:
			var p: Vector3 = land._more._there(20.0, v, s).origin
			_check(not land.lost(p) and absf(land.guard(p)[1]) < land.guard(p)[2], "a car %.0f m into it is on the road" % v)
	_check(land.find_children("Food*", "MeshInstance3D", true, false).size() == land._d.rests.size(), "something to eat at each")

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
