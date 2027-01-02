extends SceneTree
# Traffic from Islamabad to Passu (scripts/way_traffic.gd): every lane lies on asphalt and leads on, nobody touches anybody, runs into
# a parked player or gets stuck, the motorway is fast and the mountains are slow, it goes on through the tunnel into the next
# place, and the nearest ones are heard.
#   godot --headless --fixed-fps 60 --path . --script res://tests/way_traffic_test.gd -- islamabad     (or motorway, murree ...)
#   ... -- l34 hogs          (how often an oncoming car takes the middle)
#   ... -- murree cross      (the tunnel to the next place)
#   ... -- l32 slide         (taking turns round a landslide)
#   ... -- l32 slide 7       (the same, as drive number 7 has it: road works)
#   ... -- motorway toll     (between the booths, under bars that lift)
var main: Node
var car: RigidBody3D
var land: Node3D
var traffic: Node3D
var ok := true
var part := OS.get_cmdline_user_args()
var place := part[0] if part else "motorway"
var motor := place in ["motorway", "hasan", "attock"]

func _initialize() -> void:
	if place.begins_with("l") and place.length() == 3:
		load("res://scripts/long.gd").long = true
		load("res://scripts/long.gd").drive = int(part[2]) if part.size() > 2 else 0
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", place)
	cfg.save("user://map.cfg")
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
	for i in 30:
		await physics_frame
	var from := Time.get_ticks_msec()
	main.set_traffic(3) # full roads: the hardest for them
	traffic = main.get_node("WayTraffic")
	traffic._rng.seed = int(OS.get_environment("SEED")) if OS.has_environment("SEED") else 7
	print("       made in %d ms, %d lanes" % [Time.get_ticks_msec() - from, traffic.lanes.size()])
	if "cross" in part:
		await _cross()
	elif "toll" in part:
		await _toll()
	elif "hogs" in part:
		await _hog_count()
	elif "slide" in part: # at a landslide with one lane open, and at one that the crew is still clearing
		for closed: bool in [false, true]:
			for s: Dictionary in land.slides.list:
				if s.closed == closed:
					if closed: # it opens after 10 s, and those who waited go on
						land.slides._crew[land.slides.list.find(s)].time = 40.0
					await _flow("%s%s" % ["road works" if s.has("work") else "a landslide", ", road closed" if closed else ""], land.on(s.from - 8, land.half[s.from - 8] + 3.0, 1.5))
					break
	else:
		_lanes()
		if place == "islamabad":
			await _flow("Faisal Avenue", _beside(land.START[0]))
			await _flow("the streets of F-7", _beside(Vector3(150, 0, 6300)))
			await _flow("the mountain road", land.point(700, 7.0, 0.5))
			await _lights()
		else:
			for share: float in [0.3, 0.7]:
				var i := int(land.half.size() * share)
				await _flow("point %d of %s" % [i, place], land.on(i, land.half[i] + 3.0, 1.5))
			await _stand()
		if place == "motorway":
			await _levels()
	main.set_traffic(0)
	_check(not main.has_node("WayTraffic"), "TRAFFIC: OFF takes it away")
	main.Gfx.set_traffic(2)
	var cfg := ConfigFile.new() # the tests after this one expect the valley
	cfg.set_value("map", "name", "open")
	cfg.save("user://map.cfg")
	print("PASS" if ok else "FAIL")
	quit()

func _toll() -> void:
	var more: Node3D = land._more
	_park(land.on(land._d.toll, 34.0, 1.0))
	var back: Transform3D = more.plaza.affine_inverse()
	var through := {}
	var booths := 0
	var shut := 0
	var speeds := PackedFloat32Array()
	for f in 5400:
		await physics_frame
		for v in traffic.vehicles:
			var q: Vector3 = back * v.body.global_position
			if v.lane == null or absf(q.z) > 11.0 + v.half or absf(q.y) > 5.0:
				continue
			through[v] = signf(q.x)
			speeds.append(v.speed)
			for x: float in more.LANES:
				booths += int(absf(absf(q.x) - x - 2.5) < 0.75 + v.wide * 0.5)
			for b in more.bars:
				if absf(b.x - q.x) < 2.0 and absf(q.z * b.way + more.HUT) < v.half:
					shut += int(b.arm.get_child(0).rotation.z > -1.0)
	speeds.sort()
	_check(through.size() >= 6 and through.values().has(1.0) and through.values().has(-1.0), "toll plaza: %d of them came through, in both directions" % through.size())
	_check(booths == 0 and shut == 0, "none of them through a booth (%d) or a bar that is down (%d)" % [booths, shut])
	_check(speeds.size() > 0 and speeds[speeds.size() / 2] < 6.5, "slowly: half of them under %.0f km/h, the fastest %.0f" % [speeds[speeds.size() / 2] * 3.6, speeds[-1] * 3.6])
	_check(more.bars.all(func(b: Object) -> bool: return not b.broken) and not traffic.vehicles.any(func(v: RefCounted) -> bool: return v.hit), "nothing is broken")

func _levels() -> void:
	var there := []
	for level: int in [3, 2, 1]:
		main.set_traffic(level)
		traffic = main.get_node("WayTraffic")
		var most := 0
		for f in 600:
			await physics_frame
			most = maxi(most, traffic.vehicles.filter(func(v: RefCounted) -> bool: return v.lane != null).size())
		there.append(most)
	_check(there == [22, 11, 6], "TRAFFIC HIGH, MEDIUM, LOW: %s vehicles around the player" % [there])

func _beside(p: Vector3) -> Vector3: # next to the nearest street
	var at: Array = land._street(p, Vector2.UP)
	return at[0] + Vector3(at[1].y, 0, -at[1].x) * 8.0 + Vector3.UP * 0.6

func _park(at: Vector3) -> void:
	car.freeze = true
	car.global_position = at
	car.linear_velocity = Vector3.ZERO

func _lanes() -> void:
	var off := []
	var dead := 0
	var turns: Array = traffic.lanes.map(func(l: RefCounted) -> RefCounted: return l.turn_back)
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	for l in traffic.lanes:
		dead += int(l.next.is_empty() or l.length < 0.5)
		if l in turns: # behind the bar, where the next place is not there yet
			continue
		for k in ceili(l.length / 12.0):
			var p: Vector3 = traffic._at(l, clampf(k * 12.0, 3.0 if l.head else 1.0, maxf(l.length - (3.0 if l.tail else 1.0), 1.0)))
			var hit := {}
			for aside in [Vector3.ZERO, Vector3(0.05, 0, 0.05)]: # a ray slips through the seam of two meshes
				if hit.is_empty() or hit.position.y < p.y - 0.3:
					hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(p + aside + Vector3.UP * 1.5, p + aside + Vector3.DOWN * 1.5, 0xffffffff, [car.get_rid()]))
			if hit and str(hit.collider.name).begins_with("Slide"): # a landslide on it: they take turns round it
				continue
			if hit.is_empty() or absf(hit.position.y - p.y) > 0.3:
				off.append([p.round(), hit.position.y - p.y if hit else INF, "%.0f of %.0f m%s" % [k * 12.0, l.length, " across" if l.from else ""], hit.collider.name if hit else &""])
	_check(dead == 0, "every lane leads on")
	_check(off.is_empty(), "all of them on the ground %d %s" % [off.size(), off.slice(0, 5)])

func _touch(a: RefCounted, b: RefCounted) -> bool:
	var d: Vector3 = b.body.global_position - a.body.global_position
	if absf(d.y) > 2.0 or d.length() > a.half + b.half + 2.0:
		return false
	for e: Vector3 in [a.body.global_basis.x, a.body.global_basis.z, b.body.global_basis.x, b.body.global_basis.z]:
		var reach := 0.0
		for v in [a, b]:
			reach += absf(v.body.global_basis.x.dot(e)) * v.wide * 0.5 + absf(v.body.global_basis.z.dot(e)) * v.half
		if absf(d.dot(e)) > reach - 0.05:
			return false
	return true

func _flow(where: String, at: Vector3) -> void: # 45 s beside the road
	_park(at)
	var touching := 0
	var speeds := PackedFloat32Array()
	var ways := [0, 0]
	var heard := 0
	var pitch := Vector2(INF, 0)
	var passed := {}
	var slowest := 0
	var signs := {} # vehicle -> frames in a row it has been blinking to one side
	var old := {}
	var changes := [0, 0] # of lanes, and those without a sign
	for f in 2700:
		await physics_frame
		for v in traffic.vehicles:
			if v.old and v.old != old.get(v) and v.side != 0.0:
				changes[0] += 1
				changes[1] += int(signs.get(v, 0) < 60)
			old[v] = v.old
			signs[v] = signs.get(v, 0) + 1 if traffic._blinks(v) in [2.0, 4.0] else 0
		if f % 6:
			continue
		var here: Array = traffic.vehicles.filter(func(v: RefCounted) -> bool: return v.lane != null)
		for i in here.size():
			for j in i:
				if _touch(here[i], here[j]):
					touching += 1
					if touching < 4:
						print("       touch: ", here[i].kind, " ", here[j].kind, " at ", here[i].body.global_position.round(), " speeds ", here[i].speed, " ", here[j].speed, " held ", here[i].held, " ", here[j].held)
			if here[i].body.global_position.distance_to(at) < 25.0:
				passed[here[i]] = true
			if f % 60 == 0:
				speeds.append(here[i].speed)
				ways[int(here[i].body.global_basis.z.dot(land.global_basis.z if place == "islamabad" else _along(at)) > 0.0)] += 1
				slowest = maxi(slowest, int(here[i].held))
		for a in traffic._voices:
			if a.engine.playing and a.loud > 0.5:
				heard += 1
				pitch = Vector2(minf(pitch.x, a.engine.pitch_scale), maxf(pitch.y, a.engine.pitch_scale))
	for v in traffic.vehicles:
		if v.held > 15.0:
			print("       waits %d s: %s at %s, %s, %.0f m to go, way booked %s, foes %s" % [v.held, v.kind, v.body.global_position.round(), v.lane.kind if v.lane else "none", v.lane.length - v.s if v.lane else 0.0, v.way != null,
				v.then.foes.map(func(f: RefCounted) -> Array: return [f.booked, f in v.then.oncoming, f.from.cars.size()]) if v.lane else []])
	speeds.sort()
	var many := speeds.size() / 45.0
	_check(touching == 0, "%s: nobody touches anybody (%d)" % [where, touching])
	_check(many > 8 and mini(ways[0], ways[1]) > 45 * 2, "%s: %.0f vehicles around, %.0f %% one way" % [where, many, 100.0 * ways[0] / (ways[0] + ways[1])])
	_check(passed.size() >= 4, "%s: %d of them came past" % [where, passed.size()])
	_check(changes[1] == 0 and changes[0] >= (4 if motor else 0), "%s: %d changed lanes, %d of them without a sign" % [where, changes[0], changes[1]])
	var mid := speeds[speeds.size() / 2] * 3.6
	_check(mid > (75.0 if motor else 18.0) and mid < (125.0 if motor else 65.0), "%s: half of them faster than %.0f km/h, the fastest %.0f; longest wait %d s" % [where, mid, speeds[-1] * 3.6, slowest])
	_check(heard > 200 and pitch.y > pitch.x * 1.2 and traffic._voices[0].engine.bus == &"WORLD", "%s: heard, on average %.1f of them, pitch %.2f to %.2f" % [where, heard / 450.0, pitch.x, pitch.y])

func _lights() -> void: # 80 s beside a crossing of the avenue: two rounds of its lights
	_park(_beside(Vector3(-150, 0, 6810)))
	var on := {}  # vehicle -> lane with a light at its end
	var went := 0
	var ran := 0
	var stood := {}
	for f in 4800:
		await physics_frame
		for v in traffic.vehicles:
			var before: RefCounted = on.get(v)
			if before and v.lane and v.lane.from == before:
				went += 1
				ran += int(traffic._to_red(before) < -1.0)
			on[v] = v.lane if v.lane and v.lane.lit else null
			if on[v] and v.speed < 0.1 and traffic._to_red(v.lane) < 0.0:
				stood[v] = true
	_check(went >= 8 and ran == 0, "traffic lights: %d drove over the crossings, %d of them at red" % [went, ran])
	_check(stood.size() >= 3, "%d of them stood at a red light" % stood.size())

func _along(at: Vector3) -> Vector3:
	var t: Vector2 = main._tangent(int(main._nearest(at).x))
	return Vector3(t.x, 0, t.y)

func _stand() -> void: # the player stands in a lane, round a bend for some of them
	var i := int(land.half.size() * 0.5)
	var at: Array = land._lane(i, 1.0)
	car.freeze = false
	main._set_car(at[0], at[1], 0.0, at[2])
	car.gear = 0
	var moved := 0.0
	for f in 2400:
		await physics_frame
		if f > 120:
			moved = maxf(moved, car.linear_velocity.length())
	_check(moved < 0.5 and car.global_position.distance_to(at[0]) < 3.0, "nobody runs into a player who stands in the lane (pushed to %.2f m/s, %.1f m)" % [moved, car.global_position.distance_to(at[0])])
	_check(not traffic.vehicles.any(func(v: RefCounted) -> bool: return v.hit), "and nobody is knocked out of the lane")

func _cross() -> void: # parked in the tunnel, in front of the border
	var e: Dictionary = land.ends[-1]
	var from := Time.get_ticks_msec()
	_park(e.line[-20] + Vector3.UP * 0.5)
	while not traffic._sets.has(e.to) and Time.get_ticks_msec() - from < 100000:
		await physics_frame
	_check(traffic._sets.has(e.to), "%s and its lanes ready in %.1f s" % [e.to, (Time.get_ticks_msec() - from) / 1000.0])
	var over := {}
	var before := {}
	for f in 3000:
		await physics_frame
		for v in traffic.vehicles:
			var now: String = "" if v.lane == null else "there" if v.lane in traffic._sets.get(e.to, []) else "here" if v.lane in traffic._sets[place] else "round" if v.lane.next else ""
			if now and before.get(v, "") and before[v] != now:
				over[before[v] + " " + now] = over.get(before[v] + " " + now, 0) + 1
			before[v] = now
	_check(over.get("here there", 0) > 0 and over.get("there here", 0) > 0, "through the tunnel both ways: %s" % over)

func _hog_count() -> void: # for who drives 4 minutes at 58 km/h in the usual traffic: it was 5 of 15 before they had to rest
	main.set_traffic(2)
	traffic = main.get_node("WayTraffic")
	traffic._rng.seed = 7
	var met := {}
	var took := {}
	var i := 200.0
	for f in 60 * 240:
		i += 16.0 / 60.0 / land.STEP
		if i > land.half.size() - 200:
			i = 200.0
		var k := int(i)
		var way: Vector2 = land._lane(k, 1.0)[1]
		car.global_position = land.to_global(land.on(k, -land.half[k] * 0.5, 0.6).lerp(land.on(k + 1, -land.half[k + 1] * 0.5, 0.6), i - k))
		car.global_basis = Basis.looking_at(-Vector3(way.x, 0, way.y))
		car.linear_velocity = Vector3(way.x, 0, way.y) * 16.0
		car._prev_h = car.linear_velocity
		await physics_frame
		for h in traffic._hogs.values():
			met[h] = true
			if h.shift != 0.0:
				took[h] = true
	_check(took.size() in [1, 2], "now and then one takes the middle: %d of %d oncoming cars in 4 minutes" % [took.size(), met.size()])
