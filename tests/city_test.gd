extends SceneTree
# The city, the highway and its tunnel: nothing stands in a lane, every wheel is on asphalt, the walls hold the car, a reset
# puts it back in a lane, posts break or stop the car, no crossing is green both ways, and an autopilot drives garage ->
# highway -> round the mountain road -> highway -> back into town, and a lap of the city (flyover, chowk, canal, bazaar).
#   godot --headless --fixed-fps 60 --path . --script res://tests/city_test.gd
var main: Node
var car: RigidBody3D
var city: Node3D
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

func _run() -> void:
	await process_frame
	main.story.free()
	paused = false
	car = main.car
	city = main.city
	main.roam = true
	main._restart()
	for i in 30:
		await physics_frame
	_check("starts in the city", city.where(car.global_position).x == city.TOWN and car._grip > 0.95, "grip %.2f" % car._grip)
	var part := OS.get_cmdline_user_args() # ground, walls, lap or tour: only that part
	if part.is_empty() or "ground" in part:
		_surface()
		_lanes()
		_lights()
		await _rescue()
		await _clock()
	if part.is_empty() or "walls" in part:
		await _posts()
		await _walls()
	if part.is_empty() or "lap" in part:
		await _lap()
	if part.is_empty() or "tour" in part:
		await _tour()
	print("PASS" if ok else "FAIL")
	quit()

# Gate race: there are no gates in town, so the clock waits there and goes on back on the valley road.
func _clock() -> void:
	main.roam = false
	main._restart()
	for town: bool in [true, false]:
		if town:
			main._set_car(Vector3(city.MID.x - 73.0, city.Y + 0.5, city.MID.y), Vector2(0, 1), 0.0)
		else:
			main._place_car_at_road_start()
		main._cp_t = 1.0
		main._cp_run = true
		main._cp_over = 0.0
		for i in 90:
			await physics_frame
		_check("gate clock " + ("waits in town" if town else "runs on the valley road"), (main._place(car.global_position) != null) == town and (main._cp_over > 0.0) != town, "%.1f s left" % main._cp_t)
	main.roam = true
	main._restart()

# Looking down on every link and street: the first thing hit is the road, at road height, and the drawn grass is below it.
func _surface() -> void:
	var sp: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var land := []
	for nm: String in ["Terrain", "NorthLand0", "NorthLand1", "NorthLand2"]:
		land.append((main.find_child(nm, true, false) as MeshInstance3D).mesh.generate_triangle_mesh())
	var bad := []
	var n := 0
	var spots := []
	for l in city.links:
		var s := 7.0
		while s < l.length:
			for o: float in ([-5.5, -3.0, 0.0, 3.0, 5.5] if s < 90.0 or s > l.length - 45.0 else [-9.7, -5.0, -1.0, 1.0, 5.0, 9.7]):
				if not l.half or absf(o) < l.half: # the short links are narrow
					spots.append(city.point(l, s, o))
			if s < 40.0: # the flare
				for o: float in [-1.0, 1.0]:
					spots.append(city.point(l, s, o * (city._wide(l, s) - 1.0)))
			s += 3.0
	for st in city.Plan.streets():
		for u in range(0, int(st.length), 4):
			for lane: float in st.spec.lanes:
				for o: float in [lane - 1.1, lane + 1.1, -lane - 1.1, -lane + 1.1]:
					spots.append(on(st.at(u, o)))
	for q: Vector2 in crossings():
		for o in 16:
			spots.append(on(q + Vector2.from_angle(o * PI / 8.0) * (5.0 if q != city.Plan.node(city.Plan.CHOWK) else 21.0)))
	for x in range(int(city.Plan.FLY_X[0]) + 1, int(city.Plan.FLY_X[3]), 2):
		for o in range(-8, 9, 4):
			spots.append(on(Vector2(x, city.Plan.FLY_Z + o), city.Plan.deck(x)))
	var paths := [] # footpaths are 13 cm higher, and where the plan has them
	for b in city.Plan.blocks():
		for q: Vector2 in city.Plan.outline(b, 1.0):
			var hit := sp.intersect_ray(PhysicsRayQueryParameters3D.create(on(q) + Vector3.UP * 7.0, on(q) + Vector3.DOWN * 3.0))
			if hit.is_empty() or absf(hit.position.y - city.Y - city.Plan.KERB) > 0.005 or str(hit.collider.get_parent().name) != "CurbBlocks":
				paths.append([q, hit.get("position")])
	_check("footpaths", paths.is_empty(), str(paths.slice(0, 3)))
	for p: Vector3 in spots:
		n += 1
		var up := 7.0 if city.in_tunnel(p) or city.hole(p) else 60.0 # under the tunnel's roof
		if p.y == city.Y and city.Plan.deck(p.x - city.MID.x) > 5.0:
			up = 4.0 # under the flyover
		var hit := sp.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0.013, up, 0.017), p + Vector3(0.013, -5, 0.017), 0xffffffff, [car.get_rid()]))
		var nm := "nothing" if hit.is_empty() else str(hit.collider.get_parent().name)
		var g := -INF
		for t: TriangleMesh in land:
			var h := t.intersect_ray(p + Vector3(0.013, up, 0.017), Vector3.DOWN)
			g = maxf(g, h.get("position", Vector3.DOWN * INF).y)
		if not nm.begins_with("Road") or absf(hit.position.y - p.y) > 0.06 or g > p.y - 0.05:
			bad.append([nm, p.snappedf(0.1), hit.get("position"), g])
	# Across the junction the ground has no step for the car to catch on.
	var steps := []
	for l in city.links:
		for o in range(-22, 23):
			var last := INF
			for k in 90:
				var s := k * 0.5
				if absf(o) > 23.5 - sqrt(maxf(256.0 - pow(clampf(24.0 - s, 0.0, 16.0), 2.0), 0.0)): # behind the corner's rail
					last = INF
					continue
				var p: Vector3 = city.point(l, s, o)
				var hit := sp.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 4.0, p + Vector3.DOWN * 4.0, 0xffffffff, [car.get_rid()]))
				var y: float = hit.position.y if hit else -INF
				if last != INF and absf(y - last) > 0.12:
					steps.append([p.snappedf(0.1), snappedf(y - last, 0.01), str(hit.collider.get_parent().name) if hit else "nothing"])
				last = y
	_check("no step in the junction", steps.is_empty(), "%d %s" % [steps.size(), str(steps.slice(0, 6))])
	_check("asphalt everywhere, grass below it", bad.is_empty(), "%d of %d spots wrong %s" % [bad.size(), n, str(bad.slice(0, 3))])

# A car-sized box slides down every lane without touching anything.
func _lanes() -> void:
	var sp: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = BoxShape3D.new()
	q.shape.size = Vector3(2.4, 1.2, 5.6)
	q.exclude = [car.get_rid()]
	var bad := []
	var n := 0
	for l in city.links:
		for lane: float in ([-3.4, 3.4] if l.half else [-8.4, -5.2, -2.0, 2.0, 5.2, 8.4]):
			var s := 2.0
			while s < (l.length - 8.0 if l.half else l.length + 8.0): # behind a gate to another map the road ends at a wall
				var f: Vector2 = city.dir_at(l, minf(s, l.length))
				var o := lane * clampf(minf((s + 20.0) / 100.0, (l.length + 105.0 - s) / 110.0), 0.4, 1.0) # the road is narrower at its ends
				var p: Vector3 = city.point(l, minf(s, l.length), o) + Vector3(f.x, 0, f.y) * maxf(s - l.length, 0.0)
				q.transform = Transform3D(Basis.looking_at(Vector3(f.x, 0, f.y)), p + Vector3.UP * 1.1)
				n += 1
				for h in sp.intersect_shape(q, 4):
					bad.append([h.collider.name, p.snappedf(1.0)])
				s += 3.0
	for st in city.Plan.streets(): # on across the crossing if the street goes on there
		var lanes: Array = st.spec.lanes
		for o: float in lanes + lanes.map(func(x: float) -> float: return -x):
			for k in range(0, int(st.length + (2.0 * city.Plan.box(st.b).dot(st.dir) if goes_on(st) else 0.0)), 4):
				var c: Vector3 = on(st.at(k, o))
				q.transform = Transform3D(Basis.looking_at(Vector3(st.dir.x, 0, st.dir.y)), c + Vector3.UP * 1.1)
				n += 1
				for h in sp.intersect_shape(q, 4):
					bad.append([h.collider.get_parent().name, st.at(k, o).snappedf(1.0), st.kind])
	for r: float in [17.5, 23.0]:
		for k in 40:
			var a := Vector2.from_angle(TAU * k / 40.0)
			q.transform = Transform3D(Basis.looking_at(Vector3(-a.y, 0, a.x)), on(city.Plan.node(city.Plan.CHOWK) + a * r) + Vector3.UP * 1.1)
			for h in sp.intersect_shape(q, 4):
				bad.append([h.collider.get_parent().name, "chowk", r])
	# Nothing that is drawn hangs into a lane, up to the height of a lorry.
	for mi: MeshInstance3D in city._roads.find_children("Detail*", "MeshInstance3D", true, false):
		for p: Vector3 in mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			if in_lane(p):
				bad.append([mi.name, p.snappedf(0.1)])
	for t in city._props.things:
		for p: Vector3 in city._props._model(t.kind).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			if in_lane(t.xf * p):
				bad.append([t.kind, (t.xf * p).snappedf(0.1)])
				break
	var seen := []
	# Roofs, leaves and the like are not solid, but must not be drawn on the road either.
	for mi: MeshInstance3D in main.find_child("Terrain", true, false).get_parent().find_children("*", "MeshInstance3D", true, false):
		var nm := str(mi.name)
		if ["Road", "Edge", "Shoulder", "Skirt", "Terrain", "NorthLand"].any(func(x: String) -> bool: return nm.begins_with(x)): # the ground itself: _surface() looks at that
			continue
		seen.append(nm)
		for surf in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(surf)
			var used := {}
			for i: int in arr[Mesh.ARRAY_INDEX]:
				used[i] = true
			for i: int in used:
				var p: Vector3 = mi.global_transform * arr[Mesh.ARRAY_VERTEX][i]
				if city.links[0].box.has_point(Vector2(p.x, p.z)) and not city.in_tunnel(Vector3(p.x, 0, p.z)):
					var w: Vector3 = city.where(p)
					if w.x == 0.0 and absf(w.z) < city._wide(city.links[0], w.y) + 1.0 and p.y > city.road_y(w) - 0.3:
						bad.append([nm, p.snappedf(1.0)])
	_check("lanes are clear", bad.is_empty() and "Town" in seen, "%d places, nothing of %s in the way, blocked %s" % [n, seen, str(bad.slice(0, 4))])

# A place on the plan, at the height of the streets.
func on(q: Vector2, y := 0.0) -> Vector3:
	return Vector3(city.MID.x + q.x, city.Y + y, city.MID.y + q.y)

func crossings() -> Array:
	var out := []
	for j in city.Plan.ROWS.size():
		for i in city.Plan.COLS.size():
			if city.Plan.arms(Vector2i(i, j)).count(".") < 3:
				out.append(city.Plan.node(Vector2i(i, j)))
	return out

func goes_on(st) -> bool: # straight on over the crossing at its end into the same kind of street
	return st.b != city.Plan.CHOWK and city.Plan.arms(st.b)[1 if st.dir.x > 0.0 else 2] == st.kind

func in_lane(p: Vector3) -> bool:
	if p.y < 0.16 or p.y > 4.2:
		return false
	var near: Array = city.Plan.nearest(Vector2(p.x, p.z))
	var st = near[0]
	if st.kind == "F" and city.Plan.deck(p.x) > 0.0 and absf(p.z - city.Plan.FLY_Z) < 9.1:
		return false # the ramp itself
	return near[1] > 0.0 and near[1] < st.length and st.spec.lanes.any(func(l: float) -> bool: return absf(absf(near[2]) - l) < 1.3)

# Never two streets at once, and everybody gets a turn.
func _lights() -> void:
	var lamps = city._props.signals
	var bad := []
	var n := 0
	for j in city.Plan.ROWS.size():
		for i in city.Plan.COLS.size():
			var c := Vector2i(i, j)
			if not city.Plan.lights(c):
				continue
			n += 1
			var green := [0, 0]
			for t in 360:
				lamps.clock = t * 0.1
				var s := [lamps.state(c, false), lamps.state(c, true)]
				if s[0] != lamps.RED and s[0] != lamps.READY_ and s[1] != lamps.RED and s[1] != lamps.READY_:
					bad.append([c, t])
				for k in 2:
					green[k] += int(s[k] == lamps.GO)
			if green.min() < 100:
				bad.append([c, green])
	_check("traffic lights", bad.is_empty() and n > 40, "%d crossings, never green both ways %s" % [n, str(bad.slice(0, 4))])

# Hits what stands at the roadside: slow, a post holds and stops the car; fast, it breaks and the car goes on; what only
# stands there always flies; a restart puts it back.
func _posts() -> void:
	var bad := []
	var said := ""
	var shines := func(t) -> float: # what the map of light says on the street under this lamp
		var q: Vector3 = t.xf * Vector3(0, 0, 4)
		return city.light.at(Vector2(q.x, q.z)).r
	city.set_headlights(true)
	for kind: String in ["lamp", "mast", "pole", "speed", "bench", "bike", "cart", "crates"]:
		var firm: bool = city._props.KINDS[kind].hold > 50e3
		var t = null
		for e in city._props.things:
			if e.kind.get_slice(" ", 0) == kind and e.shape >= 0 and _alone(e):
				t = e
				break
		if t == null:
			bad.append([kind, "none stands alone"])
			continue
		var st = city.Plan.nearest(t.at)[0]
		for kmh: float in [30.0, 125.0]:
			var out: Vector2 = (st.at(0, 0.6) - st.from) * signf(city.Plan.nearest(t.at)[2]) # a little to the street's side: the house fronts are close
			main._set_car(on(t.at - out - st.dir * (4.0 + kmh / 9.0), 0.5), st.dir, kmh / 3.6)
			for i in 90:
				await physics_frame
				if (t.at - Vector2(car.global_position.x, car.global_position.z) + city.MID).dot(st.dir) < -3.0: # past it
					break
			var v := car.linear_velocity.length() * 3.6
			var dark: bool = kind == "lamp" and t.loose != null and shines.call(t) < 0.1
			var falls := kmh > 100.0 or not firm
			var least := (90.0 if kmh > 100.0 else 19.0) * (0.7 if kind == "bike" else 1.0) # those are four, of 110 kg each
			said += "%s %.0f -> %.0f km/h%s; " % [kind, kmh, v, ", broken" if t.loose else ""]
			if falls != (t.loose != null) or (v < least if falls else v > 8.0) or car.global_basis.y.y < 0.9 or (kind in ["cart", "crates"] and t.bits.is_empty()):
				bad.append([kind, kmh, v])
			main._restart()
			for i in 3:
				await physics_frame
			if t.loose or not t.bits.is_empty() or not city._props._down.is_empty():
				bad.append([kind, "still down after a restart"])
			if kind == "lamp" and (dark != falls or shines.call(t) < 0.4):
				bad.append([kind, "its light should fall and rise with it"])
	city.set_headlights(false)
	_check("posts break or stop the car, the rest flies", bad.is_empty(), said + str(bad))

func _alone(t) -> bool: # nothing else stands where the car runs up to it
	var near: Array = city.Plan.nearest(t.at)
	var d: Vector2 = near[0].dir
	var out := Vector2(-d.y, d.x) * signf(near[2]) # to the houses
	var kind: String = t.kind.get_slice(" ", 0)
	if near[0].kind == "F" or (kind != "mast" and (near[1] < 32.0 or near[1] > near[0].length - 14.0)): # the traffic lights are on the corners
		return false
	return city._props.things.all(func(e) -> bool:
		var q: Vector2 = e.at - t.at
		return e.kind.begins_with(kind) or (e.shape < 0 and e.kind != "stop") or absf(q.dot(d) + 8.0) > 20.0 or q.dot(out) < -2.4 or q.dot(out) > 1.3)

# x, z in the city, from its middle
func at(x: float, z: float) -> Vector3:
	return Vector3(city.MID.x + x, city.Y + 1.0, city.MID.y + z)

func _rescue() -> void:
	var bad := []
	for p: Vector3 in [at(0, -1), at(-75, -80), at(236, -161), at(75, -300), at(-300, -600), at(-450, -612), at(-300, -290), on(Vector2(-225, -296), 7.0), at(-300, -152), at(60, 158), at(-20, -40), at(-522, -745), city.point(city.links[0], 25.0, 7.0), city.point(city.links[0], 900.0, -7.0), city.point(city.links[0], 1800.0, 9.0)]:
		main._set_car(p, Vector2(0.6, 0.8), 0.0)
		main._respawn()
		for i in 40:
			await physics_frame
		var w: Vector3 = city.where(car.global_position)
		if car.rail_contact or car._grip < 0.95 or w.x < 0.0 or car.linear_velocity.length() > 1.0 or absf(car.global_position.y - city.road_y(w)) > 1.0:
			bad.append([p.snappedf(1.0), car.global_position.snappedf(0.1), car._grip])
	_check("RESET CAR puts it in a lane", bad.is_empty(), str(bad))
	main._set_car(at(0, 9), Vector2(1, 0), 0.0)
	for i in 240:
		await physics_frame
	_check("the city is not off track", main._off_t == 0.0 and city.where(car.global_position).x == city.TOWN, "%.1f s" % main._off_t)

# Thrown at the house fronts, hedges, link rails and junction corners.
func _walls() -> void:
	var cases := []
	for a: float in [0.2, 0.6, 1.2]:
		var v := 60.0 if a < 0.3 else (40.0 if a < 1.0 else 25.0)
		for sd: float in [-1.0, 1.0]:
			cases.append([at(-50, 4.4), Vector2(1, 0).rotated(a * sd), v])
			cases.append([at(-86, 1), Vector2(1, 0).rotated(a * sd * 0.2), v]) # the pointed end of a hedge
			cases.append([at(-225 - 4.4, -60), Vector2(0, 1).rotated(a * sd), v])
			cases.append([at(225 + 4.4, 80), Vector2(0, 1).rotated(a * sd), v])
			cases.append([at(-300 + 40 * sd, -600 + 12.8), Vector2(1, 0).rotated(a * sd), v]) # canal on one side, houses on the other
			cases.append([at(-75, -600 + 3), Vector2(1, 0).rotated(a * sd * 0.2), v]) # the end of the canal
			cases.append([at(-300, -150 + 2), Vector2(1, 0).rotated(a * sd * 0.5), v * 0.6]) # bazaar
			cases.append([on(Vector2(-225, -300 + 4 * sd), 7.0), Vector2(1, 0).rotated(a * sd), v]) # on the flyover...
			cases.append([on(Vector2(-300, -300 + 4 * sd), 4.1), Vector2(-1, 0).rotated(a * sd), v]) # ...and its ramp
			cases.append([at(-340, -300 + 11 * sd), Vector2(1, 0).rotated(-a * sd * 0.6), v]) # beside the ramp, against it
			cases.append([at(-362, -300 + 9 * sd), Vector2(1, 0).rotated(-a * sd * 0.1), v]) # where the ramp begins
			cases.append([at(75 + 4 * sd, -262), Vector2(0, -1).rotated(a * sd * 0.1), v]) # over the island at the fountain
			for l in city.links:
				cases.append([city.point(l, 60.0, 0.0), city.dir_at(l, 60.0).rotated(a * sd), v])
				cases.append([city.point(l, 34.0, 0.0), -city.dir_at(l, 34.0).rotated(a * sd), v]) # at the junction corners
				cases.append([city.point(l, l.length - 10.0, sd), -city.dir_at(l, l.length - 10.0).rotated(a * sd * 0.6), v]) # past the gate, at the barrier's nose
				cases.append([city.point(l, 85.0, -0.5 * sd), city.dir_at(l, 85.0).rotated(a * sd * 0.2), v]) # ...and its other one
				if l.half: # a short link: neither barrier nor tunnel
					continue
				cases.append([city.point(l, 330.0, -5.2 * sd), city.dir_at(l, 330.0).rotated(a), v * 1.15]) # barrier or rail in the open
				cases.append([city.point(l, 900.0, -5.2 * sd), city.dir_at(l, 900.0).rotated(-a), v * 1.15]) # and in the tunnel
				cases.append([city.point(l, 445.0, -5.2 * sd), city.dir_at(l, 445.0).rotated(-a * sd), v * 1.15]) # at the tunnel's front
	var bad := []
	main._leaving = true # the gates to other maps stay shut for this
	for c: Array in cases:
		main._set_car(c[0], c[1], c[2])
		car.throttle_override = 0.6
		var why := ""
		var from: Vector3 = city.where(c[0])
		for f in 130:
			await physics_frame
			var p := car.global_position
			var w: Vector3 = city.where(p)
			if main.mountain.where(p).x >= 0.0: # up the pass road: mountain_test.gd looks after that
				break
			var y: float = city.road_y(w) if w.x >= 0.0 else main._trk_y[int(main._nearest(p).x) % main._trk.size()]
			if p.y < y - 1.0 or p.y > y + 2.5: why = "height %.1f" % (p.y - y)
			elif car.global_basis.y.y < 0.7: why = "tipped"
			elif w.x < 0.0 and absf(main._nearest(p).y) > main.GUARD_OFF and not main.city.mouth(main._nearest(p).x, main._nearest(p).y): why = "past the ring's rail"
			elif w.x >= 0.0 and w.x < city.TOWN and w.y > city.MOUTH and absf(w.z) > city._rail_off(city.links[int(w.x)], w.y): why = "past the highway's rail"
			elif from.x == 0.0 and from.y > 300.0 and w.x == 0.0 and w.z * from.z < 0.0: why = "through the barrier"
			if why != "":
				bad.append([c[0].snappedf(1.0), snappedf(c[1].angle(), 0.1), c[2], why, f, p.snappedf(0.1)])
				break
	car.throttle_override = 0.0
	main._leaving = false
	_check("walls and rails hold", bad.is_empty(), "%d of %d: %s" % [bad.size(), cases.size(), str(bad.slice(0, 5))])

# ---------------- the tour ----------------
func _tour() -> void:
	main._restart()
	var way := PackedVector2Array()
	var l = city.links[0]
	var gate: Vector2 = l.pts[-1]
	var right := func(p: Vector2, f: Vector2, o: float) -> Vector2: return p + Vector2(-f.y, f.x) * o
	for x in range(-40, 71, 5):
		way.append(city.MID + Vector2(x, 3.2))
	for z in range(5, 160, 5):
		way.append(Vector2(gate.x - 3.2, city.MID.y + z))
	for i in range(l.pts.size() - 1, 5, -1):
		way.append(right.call(l.pts[i], (l.pts[i - 1] - l.pts[i]).normalized(), clampf(minf(i, l.pts.size() - i) * 0.25, 3.0, 5.2)))
	var n: int = main._trk.size()
	var corner := func(a: float, o: float) -> void: # round the junction's corner, a little wide
		var p: Vector3 = city.point(l, 24.0 - 22.5 * sin(a), (24.0 - 22.5 * cos(a)) * o)
		way.append(Vector2(p.x, p.z))
	for t in range(1, 5):
		corner.call(t * PI * 0.1, 1.0)
	for k in range(5, n - 4): # right round the valley
		var i: int = (l.ring + k) % n
		way.append(right.call(main._trk[i], main._tangent(i), 3.0))
	for t in range(4, 0, -1):
		corner.call(t * PI * 0.1, -1.0)
	for i in range(6, l.pts.size() - 1):
		way.append(right.call(l.pts[i], (l.pts[i + 1] - l.pts[i]).normalized(), clampf(minf(i, l.pts.size() - i) * 0.25, 3.0, 5.2)))
	for z in range(160, 20, -5):
		way.append(Vector2(gate.x + 3.2, city.MID.y + z))
	await _drive("garage, highway, round the mountain road and back", way, 330, 50.0)

# Under and over the flyover, round the chowk, up the avenue, along the canal and back through the bazaar.
func _lap() -> void:
	var way := PackedVector2Array()
	var go := func(a: Vector2, b: Vector2) -> void:
		var n := int(a.distance_to(b) / 5.0)
		for k in n:
			way.append(city.MID + a.lerp(b, float(k) / n))
	var turn := func(c: Vector2, r: float, a0: float, a1: float) -> void:
		var n := int(absf(a1 - a0) * r / 4.0)
		for k in n:
			way.append(city.MID + c + Vector2.from_angle(lerpf(a0, a1, float(k) / n)) * r)
	go.call(Vector2(-373, 130), Vector2(-373, -283)) # north through the bazaar
	turn.call(Vector2(-361, -283.5), 12.0, PI, PI * 1.5)
	go.call(Vector2(-361, -295.5), Vector2(-90, -295.5)) # over the flyover
	go.call(Vector2(-90, -294), Vector2(48, -292))
	turn.call(city.Plan.node(city.Plan.CHOWK), 21.5, PI * 0.85, -PI * 0.38) # round the chowk
	go.call(Vector2(82, -326), Vector2(82, -590))
	turn.call(Vector2(61, -591), 21.0, 0.0, -PI * 0.5)
	go.call(Vector2(62, -612), Vector2(-357, -612)) # along the canal
	turn.call(Vector2(-356.7, -591), 21.0, -PI * 0.5, -PI)
	go.call(Vector2(-377.7, -590), Vector2(-377.7, -320))
	go.call(Vector2(-377, -310), Vector2(-377, 100)) # and back south
	main._set_car(on(way[0] - city.MID, 0.5), Vector2(0, -1), 0.0)
	await _drive("a lap of the city", way, 150, 38.0)

func _drive(what: String, way: PackedVector2Array, limit: int, fastest: float) -> void:
	for pass_n in 3: # round off the corners
		var soft := PackedVector2Array([way[0]])
		for k in range(1, way.size() - 1):
			soft.append((way[k - 1] + way[k] * 2.0 + way[k + 1]) * 0.25)
		soft.append(way[-1])
		way = soft
	var at := 0
	var t := 0
	var touched := 0
	var kick := 0.0
	var kick_at := Vector3.ZERO
	var loose := []
	var slow := 0
	var top := 0.0
	var pv := car.linear_velocity
	while at < way.size() - 2 and t < 60 * limit:
		t += 1
		var p := Vector2(car.global_position.x, car.global_position.z)
		while at < way.size() - 2 and p.distance_squared_to(way[at + 1]) < p.distance_squared_to(way[at]):
			at += 1
		var v := car.linear_velocity.length()
		top = maxf(top, v)
		var aim := at
		var d := 0.0
		while aim < way.size() - 1 and d < clampf(v * 0.45, 6.0, 22.0):
			d += way[aim].distance_to(way[aim + 1])
			aim += 1
		var to := Vector3(way[aim].x - p.x, 0, way[aim].y - p.y)
		var turn := car.global_basis.z.signed_angle_to(to, Vector3.UP)
		car.steer_override = clampf(atan(6.2 * sin(turn) / to.length()) / car.steer_lock, -1.0, 1.0)
		var vmax := fastest
		var j := at + 1
		d = 0.0
		while j < way.size() - 3 and d < v * v / 14.0 + 30.0:
			var a := (way[j + 1] - way[j - 1]).angle_to(way[mini(j + 3, way.size() - 1)] - way[j + 1])
			var curv := absf(a) / maxf(way[j].distance_to(way[j + 2]), 1.0)
			vmax = minf(vmax, sqrt(5.0 / maxf(curv, 0.0005) + 14.0 * maxf(d - 6.0, 0.0)))
			d += way[j].distance_to(way[j + 1])
			j += 1
		car.brake_override = clampf((v - vmax) / 5.0, 0.0, 1.0) if v > vmax + 1.0 else 0.0
		car.throttle_override = 0.0 if v > vmax else 0.9
		await physics_frame
		touched += int(car.rail_contact)
		if car.rail_contact and touched % 60 == 1:
			print("  touch %d: t %.1f point %d at %s %.0f km/h" % [touched, t / 60.0, at, car.global_position.snappedf(1.0), v * 3.6])
		if car._grip < 0.7 and t > 60: # it is set down from a small height
			loose.append(car.global_position.snappedf(1.0))
		slow += int(v < 2.0 and t > 120)
		var dv := (car.linear_velocity - pv) * Vector3(1, 0, 1)
		if dv.length() > kick:
			kick = dv.length()
			kick_at = car.global_position
		pv = car.linear_velocity
	car.throttle_override = 0.0
	car.brake_override = 1.0
	_check("%s: %s" % [car.spec.name, what], at >= way.size() - 2 and slow == 0, "%d of %d points in %.0f s, top %.0f km/h, slow %d ticks" % [at, way.size(), t / 60.0, top * 3.6, slow])
	_check("clean drive: " + what, touched == 0 and loose.size() < 10 and kick < 3.0, "rail %d ticks, off the asphalt %d ticks %s, biggest kick %.1f m/s at %s" % [touched, loose.size(), str(loose.slice(0, 2)), kick, str(kick_at.snappedf(1.0))])
