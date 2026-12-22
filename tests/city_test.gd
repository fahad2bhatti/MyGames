extends SceneTree
# The city and its link roads: nothing stands in a lane, every wheel is on asphalt, the walls hold the car, a reset puts
# it back in a lane, and an autopilot drives garage -> mountain road -> back into town by the other link.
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
	_surface()
	_lanes()
	await _rescue()
	await _walls()
	await _tour()
	print("PASS" if ok else "FAIL")
	quit()

# Looking down on every link and street: the first thing hit is the road, at road height, and the drawn grass is below it.
func _surface() -> void:
	var sp: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var grass: TriangleMesh = (main.find_child("Terrain", true, false) as MeshInstance3D).mesh.generate_triangle_mesh()
	var bad := []
	var n := 0
	var spots := []
	for l in city.links:
		var s := 7.0
		while s < l.length:
			for o: float in [-5.5, -3.0, 0.0, 3.0, 5.5]:
				spots.append(city.point(l, s, o))
			s += 3.0
	for l: PackedVector2Array in city.map_lines.slice(2):
		for q in l:
			for o: Vector2 in [Vector2(5, 5), Vector2(-5, 5), Vector2(5, -5), Vector2(-5, -5)]:
				spots.append(Vector3(q.x + o.x, city.Y, q.y + o.y))
	for p: Vector3 in spots:
		n += 1
		var hit := sp.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0.013, 60, 0.017), p + Vector3(0.013, -5, 0.017), 0xffffffff, [car.get_rid()]))
		var nm := "nothing" if hit.is_empty() else str(hit.collider.get_parent().name)
		var g := grass.intersect_ray(p + Vector3(0.013, 60, 0.017), Vector3.DOWN)
		if not nm.begins_with("Road") or absf(hit.position.y - p.y) > 0.06 or (not g.is_empty() and g.position.y > p.y - 0.05):
			bad.append([nm, p.snappedf(0.1), hit.get("position"), g.get("position")])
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
		for o: float in [-4.0, -2.0, 2.0, 4.0]:
			var s := 2.0
			while s < l.length + 8.0:
				var f: Vector2 = city.dir_at(l, minf(s, l.length))
				var p: Vector3 = city.point(l, minf(s, l.length), o) + Vector3(f.x, 0, f.y) * maxf(s - l.length, 0.0)
				q.transform = Transform3D(Basis.looking_at(Vector3(f.x, 0, f.y)), p + Vector3.UP * 1.1)
				n += 1
				for h in sp.intersect_shape(q, 4):
					bad.append([h.collider.name, p.snappedf(1.0)])
				s += 3.0
	for i in city.map_lines.size() - 2:
		var l: PackedVector2Array = city.map_lines[i + 2]
		var f := (l[-1] - l[0]).normalized()
		for o: float in [-6.3, -2.7, 2.7, 6.3]:
			for k in int(l[0].distance_to(l[-1]) / 4.0):
				var c := l[0] + f * k * 4.0 + Vector2(f.y, -f.x) * o
				q.transform = Transform3D(Basis.looking_at(Vector3(f.x, 0, f.y)), Vector3(c.x, city.Y + 1.1, c.y))
				n += 1
				for h in sp.intersect_shape(q, 4):
					bad.append([h.collider.name, c.snappedf(1.0)])
	_check("lanes are clear", bad.is_empty(), "%d places, blocked %s" % [n, str(bad.slice(0, 4))])

func _rescue() -> void:
	var bad := []
	for p: Vector3 in [Vector3(110, 41, -61), Vector3(-126, 41, 101), Vector3(35, 41, -140), Vector3(346, 41, -221), city.point(city.links[0], 25.0, 7.0), city.point(city.links[1], 200.0, -7.0)]:
		main._set_car(p, Vector2(0.6, 0.8), 0.0)
		main._respawn()
		for i in 40:
			await physics_frame
		var w: Vector3 = city.where(car.global_position)
		if car.rail_contact or car._grip < 0.95 or w.x < 0.0 or car.linear_velocity.length() > 1.0 or absf(car.global_position.y - city.road_y(w)) > 1.0:
			bad.append([p.snappedf(1.0), car.global_position.snappedf(0.1), car._grip])
	_check("RESET CAR puts it in a lane", bad.is_empty(), str(bad))
	main._set_car(Vector3(110, city.Y, -60 + 9.0), Vector2(1, 0), 0.0)
	for i in 240:
		await physics_frame
	_check("the city is not off track", main._off_t == 0.0 and city.where(car.global_position).x == city.TOWN, "%.1f s" % main._off_t)

# Thrown at the house fronts, hedges, link rails and junction corners.
func _walls() -> void:
	var cases := []
	for a: float in [0.2, 0.6, 1.2]:
		var v := 60.0 if a < 0.3 else (40.0 if a < 1.0 else 25.0)
		for sd: float in [-1.0, 1.0]:
			cases.append([Vector3(60, city.Y, -60 + 4.4), Vector2(1, 0).rotated(a * sd), v])
			cases.append([Vector3(24, city.Y, -60 + 1.0), Vector2(1, 0).rotated(a * sd * 0.2), v]) # the pointed end of a hedge
			cases.append([Vector3(-115 - 4.4, city.Y, -150), Vector2(0, 1).rotated(a * sd), v])
			cases.append([Vector3(335 + 4.4, city.Y, 20), Vector2(0, 1).rotated(a * sd), v])
			for l in city.links:
				cases.append([city.point(l, 60.0, 0.0), city.dir_at(l, 60.0).rotated(a * sd), v])
				cases.append([city.point(l, 34.0, 0.0), -city.dir_at(l, 34.0).rotated(a * sd), v]) # at the junction corners
				cases.append([city.point(l, l.length - 40.0, 0.0), city.dir_at(l, l.length - 40.0).rotated(a * sd * 0.6), v])
	var bad := []
	for c: Array in cases:
		main._set_car(c[0], c[1], c[2])
		car.throttle_override = 0.6
		var why := ""
		for f in 130:
			await physics_frame
			var p := car.global_position
			var w: Vector3 = city.where(p)
			var y: float = city.road_y(w) if w.x >= 0.0 else main._trk_y[int(main._nearest(p).x) % main._trk.size()]
			if p.y < y - 1.0 or p.y > y + 2.5: why = "height %.1f" % (p.y - y)
			elif car.global_basis.y.y < 0.7: why = "tipped"
			elif w.x < 0.0 and absf(main._nearest(p).y) > main.GUARD_OFF and not main.city.mouth(main._nearest(p).x, main._nearest(p).y): why = "past the ring's rail"
			elif w.x >= 0.0 and w.x < city.TOWN and w.y > city.MOUTH and absf(w.z) > city._rail_off(city.links[int(w.x)], w.y): why = "past the link's rail"
			if why != "":
				bad.append([c[0].snappedf(1.0), snappedf(c[1].angle(), 0.1), c[2], why, f, p.snappedf(0.1)])
				break
	car.throttle_override = 0.0
	_check("walls and rails hold", bad.is_empty(), "%d of %d: %s" % [bad.size(), cases.size(), str(bad.slice(0, 5))])

# ---------------- the tour ----------------
func _tour() -> void:
	main._restart()
	var way := PackedVector2Array()
	var l1 = city.links[1]
	var l0 = city.links[0]
	var right := func(p: Vector2, f: Vector2) -> Vector2: return p + Vector2(-f.y, f.x) * 3.0
	for x in range(70, 345, 5):
		way.append(Vector2(x, -60 + 3.2))
	for i in range(l1.pts.size() - 1, 2, -1):
		way.append(right.call(l1.pts[i], (l1.pts[i - 1] - l1.pts[i]).normalized()))
	var n: int = main._trk.size()
	var i := posmod(l1.ring + 3, n)
	while i != l0.ring - 2: # over the start line and round to the northern junction
		way.append(right.call(main._trk[i], main._tangent(i)))
		i = (i + 1) % n
	for k in range(3, l0.pts.size() - 1):
		way.append(right.call(l0.pts[k], (l0.pts[k + 1] - l0.pts[k]).normalized()))
	for z in range(-215, -64, 5):
		way.append(Vector2(35 - 3.2, z))
	for x in range(45, 100, 5):
		way.append(Vector2(x, -60 + 3.2))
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
	while at < way.size() - 2 and t < 60 * 200:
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
			vmax = minf(vmax, sqrt(8.0 / maxf(curv, 0.0005) + 14.0 * maxf(d - 6.0, 0.0)))
			d += way[j].distance_to(way[j + 1])
			j += 1
		car.brake_override = clampf((v - vmax) / 5.0, 0.0, 1.0) if v > vmax + 1.0 else 0.0
		car.throttle_override = 0.0 if v > vmax else 0.9
		await physics_frame
		touched += int(car.rail_contact)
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
	_check("%s: garage, mountain road, back by the other link" % car.spec.name, at >= way.size() - 2 and slow == 0, "%d of %d points in %.0f s, top %.0f km/h, slow %d ticks" % [at, way.size(), t / 60.0, top * 3.6, slow])
	_check("clean drive", touched == 0 and loose.size() < 10 and kick < 3.0, "rail %d ticks, off the asphalt %d ticks %s, biggest kick %.1f m/s at %s" % [touched, loose.size(), str(loose.slice(0, 2)), kick, str(kick_at.snappedf(1.0))])
