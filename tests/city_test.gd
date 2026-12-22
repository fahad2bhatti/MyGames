extends SceneTree
# The city, the highway and its tunnel: nothing stands in a lane, every wheel is on asphalt, the walls hold the car, a reset
# puts it back in a lane, and an autopilot drives garage -> highway -> round the mountain road -> highway -> back into town.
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
	var part := OS.get_cmdline_user_args() # "tour" or "rest" runs one half
	if not "tour" in part:
		_surface()
		_lanes()
		await _rescue()
		await _walls()
	if not "rest" in part:
		await _tour()
	print("PASS" if ok else "FAIL")
	quit()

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
				spots.append(city.point(l, s, o))
			if s < 40.0: # the flare
				for o: float in [-1.0, 1.0]:
					spots.append(city.point(l, s, o * (city._wide(l, s) - 1.0)))
			s += 3.0
	for l: PackedVector2Array in city.map_lines.slice(city.links.size()):
		for q in l:
			for o: Vector2 in [Vector2(5, 5), Vector2(-5, 5), Vector2(5, -5), Vector2(-5, -5)]:
				spots.append(Vector3(q.x + o.x, city.Y, q.y + o.y))
	for p: Vector3 in spots:
		n += 1
		var up := 7.0 if city.in_tunnel(p) or city.hole(p) else 60.0 # under the tunnel's roof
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
		for lane: float in [-8.4, -5.2, -2.0, 2.0, 5.2, 8.4]:
			var s := 2.0
			while s < l.length + 8.0:
				var f: Vector2 = city.dir_at(l, minf(s, l.length))
				var o := lane * clampf(minf((s + 20.0) / 100.0, (l.length + 105.0 - s) / 110.0), 0.4, 1.0) # the road is narrower at its ends
				var p: Vector3 = city.point(l, minf(s, l.length), o) + Vector3(f.x, 0, f.y) * maxf(s - l.length, 0.0)
				q.transform = Transform3D(Basis.looking_at(Vector3(f.x, 0, f.y)), p + Vector3.UP * 1.1)
				n += 1
				for h in sp.intersect_shape(q, 4):
					bad.append([h.collider.name, p.snappedf(1.0)])
				s += 3.0
	for l: PackedVector2Array in city.map_lines.slice(city.links.size()):
		var f := (l[-1] - l[0]).normalized()
		for o: float in [-6.3, -2.7, 2.7, 6.3]:
			for k in int(l[0].distance_to(l[-1]) / 4.0):
				var c := l[0] + f * k * 4.0 + Vector2(f.y, -f.x) * o
				q.transform = Transform3D(Basis.looking_at(Vector3(f.x, 0, f.y)), Vector3(c.x, city.Y + 1.1, c.y))
				n += 1
				for h in sp.intersect_shape(q, 4):
					bad.append([h.collider.name, c.snappedf(1.0)])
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

# x, z in the city, from its middle
func at(x: float, z: float) -> Vector3:
	return Vector3(city.MID.x + x, city.Y + 1.0, city.MID.y + z)

func _rescue() -> void:
	var bad := []
	for p: Vector3 in [at(0, -1), at(-236, 161), at(-75, -80), at(236, -161), city.point(city.links[0], 25.0, 7.0), city.point(city.links[0], 900.0, -7.0), city.point(city.links[0], 1800.0, 9.0)]:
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
			cases.append([at(-225 - 4.4, -90), Vector2(0, 1).rotated(a * sd), v])
			cases.append([at(225 + 4.4, 80), Vector2(0, 1).rotated(a * sd), v])
			for l in city.links:
				cases.append([city.point(l, 60.0, 0.0), city.dir_at(l, 60.0).rotated(a * sd), v])
				cases.append([city.point(l, 34.0, 0.0), -city.dir_at(l, 34.0).rotated(a * sd), v]) # at the junction corners
				cases.append([city.point(l, l.length - 10.0, sd), -city.dir_at(l, l.length - 10.0).rotated(a * sd * 0.6), v]) # past the gate, at the barrier's nose
				cases.append([city.point(l, 85.0, -0.5 * sd), city.dir_at(l, 85.0).rotated(a * sd * 0.2), v]) # ...and its other one
				cases.append([city.point(l, 330.0, -5.2 * sd), city.dir_at(l, 330.0).rotated(a), v * 1.15]) # barrier or rail in the open
				cases.append([city.point(l, 900.0, -5.2 * sd), city.dir_at(l, 900.0).rotated(-a), v * 1.15]) # and in the tunnel
				cases.append([city.point(l, 445.0, -5.2 * sd), city.dir_at(l, 445.0).rotated(-a * sd), v * 1.15]) # at the tunnel's front
	var bad := []
	for c: Array in cases:
		main._set_car(c[0], c[1], c[2])
		car.throttle_override = 0.6
		var why := ""
		var from: Vector3 = city.where(c[0])
		for f in 130:
			await physics_frame
			var p := car.global_position
			var w: Vector3 = city.where(p)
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
	while at < way.size() - 2 and t < 60 * 330: # 10 km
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
		var vmax := 50.0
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
	_check("%s: garage, highway, round the mountain road and back" % car.spec.name, at >= way.size() - 2 and slow == 0, "%d of %d points in %.0f s, top %.0f km/h, slow %d ticks" % [at, way.size(), t / 60.0, top * 3.6, slow])
	_check("clean drive", touched == 0 and loose.size() < 10 and kick < 3.0, "rail %d ticks, off the asphalt %d ticks %s, biggest kick %.1f m/s at %s" % [touched, loose.size(), str(loose.slice(0, 2)), kick, str(kick_at.snappedf(1.0))])
