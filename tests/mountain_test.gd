extends SceneTree
# The road over JUNOON TOP: asphalt under every wheel and the ground below it, no step at the two junctions with the highway,
# nothing in the lanes, rails that hold, a reset that puts the car back in its lane, a parked car that stays on the steepest
# slope, and an autopilot that drives highway -> top -> highway in both directions.
#   godot --headless --fixed-fps 60 --path . --script res://tests/mountain_test.gd        -- rest | north | south runs one part
var main: Node
var car: RigidBody3D
var city: Node3D
var hill: Node3D
var hw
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
	hill = main.mountain
	hw = city.links[0]
	main.roam = true
	main._restart()
	for i in 30:
		await physics_frame
	var part := OS.get_cmdline_user_args()
	if part.is_empty() or "rest" in part:
		_surface()
		_junctions()
		_lanes()
		await _rescue()
		await _slope()
		await _walls()
	if part.is_empty() or "north" in part: # from the city
		await _tour(1.0)
	if part.is_empty() or "south" in part: # from the valley
		await _tour(-1.0)
	print("PASS" if ok else "FAIL")
	quit()

func _down(p: Vector3, up: float, low: float) -> Dictionary:
	return main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0.013, up, 0.017), p + Vector3(0.013, -low, 0.017), 0xffffffff, [car.get_rid()]))

func _surface() -> void:
	var bad := []
	var n := 0
	var s := 9.0
	while s < hill.length - 9.0:
		for side in 2:
			var w: float = hill._wide(s, side)
			for o: float in [0.0, 2.5, w - 0.3, w + 0.8]:
				var p: Vector3 = hill.point(s, o * (1.0 - 2.0 * side))
				var hit := _down(p, 30.0, 5.0)
				var nm := "nothing" if hit.is_empty() else str(hit.collider.get_parent().name)
				n += 1
				if minf(s, hill.length - s) < 30.0 and o > w: # the highway's own shoulder is there too
					continue
				if not nm.begins_with("RoadPass" if o < w else "ShoulderPass") or absf(hit.position.y - p.y) > 0.1 or hill.ground(Vector2(p.x, p.z)) > p.y - 0.15:
					bad.append([nm, snappedf(s, 0.1), snappedf(o, 0.1), hit.get("position", Vector3.ZERO).y - p.y, hill.ground(Vector2(p.x, p.z)) - p.y])
		s += 2.0
	_check("asphalt everywhere, the ground below it", bad.is_empty(), "%d of %d spots wrong %s" % [bad.size(), n, str(bad.slice(0, 4))])
	bad = []
	s = 8.0
	while s < hw.length:
		for o: float in [-11.0, -5.0, 0.0, 5.0, 11.0]:
			var p: Vector3 = city.point(hw, s, o)
			if not city.in_tunnel(p) and hill.ground(Vector2(p.x, p.z)) > p.y - 0.1:
				bad.append([snappedf(s, 1.0), o, hill.ground(Vector2(p.x, p.z)) - p.y])
		s += 4.0
	_check("the highway is above the new ground", bad.is_empty(), "%d wrong %s" % [bad.size(), str(bad.slice(0, 4))])
	# what is drawn at the foot of the mountain and what is solid is the same ground
	bad = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	for i in 3000:
		var q: Vector2 = hill.AREA.position + Vector2(rng.randf(), rng.randf()) * (hill.AREA.size - Vector2(100, 0))
		if hill._find(Vector3(q.x, 0, q.y)).x < 0.0:
			var hit := _down(Vector3(q.x, 300, q.y), 400.0, 400.0)
			var y: float = hit.position.y if hit else -INF
			if hit and hit.collider.get_parent() != main and hit.collider.get_parent() != hill: # a rock, a tree, the highway
				continue
			if absf(y - hill.ground(q)) > 1.0: # the coarse ground shows a little at the outer corners of the fine tiles
				bad.append([q.snappedf(1.0), y, hill.ground(q), str(hit.collider.name) if hit else "nothing", hill._is_fine(floori((q.x + 1000.0) / 100.0), floori((q.y + 2400.0) / 100.0))])
	_check("no holes in the ground", bad.is_empty(), "%d of 3000 %s" % [bad.size(), str(bad.slice(0, 4))])

# No step for a wheel to catch on where the two roads meet, up to the rails.
func _junctions() -> void:
	var steps := []
	var n := 0
	for end in 2:
		for k in range(-45, 46):
			var last := INF
			for i in range(-19, 90): # from the far side of the highway into the mountain road
				var s: float = i * 0.5 if end == 0 else hill.length - i * 0.5
				if i > 22 and absf(k * 0.5) > hill._rail(s, 0) - 0.3: # behind the corner's rail
					last = INF
					continue
				var p: Vector3 = hill.point(s, k * 0.5)
				var hit := _down(p, 4.0, 4.0)
				var y: float = hit.position.y if hit else -INF
				n += 1
				if last != INF and absf(y - last) > 0.12:
					steps.append([end, p.snappedf(0.1), snappedf(y - last, 0.01), str(hit.collider.get_parent().name) if hit else "nothing"])
				last = y
	_check("no step in the junctions", steps.is_empty(), "%d of %d %s" % [steps.size(), n, str(steps.slice(0, 5))])

func _lanes() -> void:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = BoxShape3D.new()
	q.shape.size = Vector3(2.4, 1.2, 5.6)
	q.exclude = [car.get_rid()]
	var bad := []
	var s := 2.0
	while s < hill.length - 2.0:
		var f: Vector2 = hill.dir_at(s)
		var slope: float = (hill.point(s + 2.0, 0.0).y - hill.point(s - 2.0, 0.0).y) / 4.0
		for o: float in [-3.2, 3.2]:
			q.transform = Transform3D(Basis.looking_at(Vector3(f.x, slope, f.y)), hill.point(s, o) + Vector3.UP * 1.2)
			for h in main.get_world_3d().direct_space_state.intersect_shape(q, 4):
				bad.append([h.collider.name, snappedf(s, 1.0)])
		s += 3.0
	# nor is anything drawn there: rocks, walls, signs, trees
	var spots := []
	for mi: MeshInstance3D in hill.find_children("*", "MeshInstance3D", true, false):
		if ["PassWalls", "PassRails", "PassSign", "JunoonTop"].any(func(x: String) -> bool: return mi.name.begins_with(x)):
			for v: Vector3 in mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				spots.append([mi.name, v])
	for mm: MultiMeshInstance3D in main.find_children("*", "MultiMeshInstance3D", true, false):
		for i in mm.multimesh.instance_count:
			spots.append([mm.name, mm.multimesh.get_instance_transform(i).origin])
	for x: Array in spots:
		var w: Vector3 = hill._find(x[1])
		var y: float = x[1].y - hill.road_y(w) if w.x >= 0.0 else 99.0
		if w.x >= 0.0 and absf(w.z) < hill._wide(w.y, 0 if w.z > 0.0 else 1) + 0.5 and y > 0.1 and y < 5.0:
			bad.append([x[0], x[1].snappedf(1.0), snappedf(w.z, 0.1)])
	_check("lanes are clear", bad.is_empty() and spots.size() > 5000, "%d things looked at, in the way %s" % [spots.size(), str(bad.slice(0, 4))])

func _rescue() -> void:
	var bad := []
	for at: Array in [[40.0, 4.0], [900.0, -6.0], [1710.0, 6.0], [hill.Data.TOP * 3.0, -16.0], [5000.0, 3.0], [hill.length - 35.0, -5.0], [22.0, 0.0]]:
		for way: float in [1.0, -1.0]:
			main._set_car(hill.point(at[0], at[1]) + Vector3.DOWN * (2.0 if at[0] == 900.0 else 0.0), hill.dir_at(at[0]).rotated(0.7) * way, 0.0)
			main._respawn()
			for i in 45:
				await physics_frame
			var w: Vector3 = hill.where(car.global_position)
			if w.x < 0.0 or w.z * way > -1.0 or car.rail_contact or car._grip < 0.95 or car.linear_velocity.length() > 1.0 or absf(car.global_position.y - hill.road_y(w)) > 1.0 \
					or Vector2(car.global_basis.z.x, car.global_basis.z.z).dot(hill.dir_at(w.y)) * way < 0.9:
				bad.append([at, way, w.snappedf(0.1), car._grip, car.global_position.snappedf(0.1)])
	_check("RESET CAR puts it in its lane", bad.is_empty(), str(bad.slice(0, 3)))

# On the steepest metre a parked car stays put, and every car gets away uphill.
func _slope() -> void:
	var s := 0.0
	var steep := 0.0
	for i in range(20, hill.pts.size() - 20):
		var g: float = (hill.pts[i + 1].y - hill.pts[i - 1].y) / 6.0
		if absf(g) > absf(steep):
			steep = g
			s = i * 3.0
	var up := signf(steep)
	main._set_car(hill.point(s, -2.6 * up), hill.dir_at(s) * up, 0.0, absf(steep))
	for i in 60:
		await physics_frame
	var from := car.global_position
	for i in 300:
		await physics_frame
	_check("parked on the steepest slope", car.global_position.distance_to(from) < 0.3, "%.1f %%, moved %.2f m in 5 s" % [absf(steep) * 100.0, car.global_position.distance_to(from)])
	car.throttle_override = 1.0
	for i in 150:
		await physics_frame
	car.throttle_override = 0.0
	_check("gets away uphill", car.linear_velocity.length() * 3.6 > 30.0, "%s %.0f km/h after 2.5 s" % [car.spec.name, car.linear_velocity.length() * 3.6])

func _walls() -> void:
	var cases := []
	var s := 60.0
	while s < hill.length - 60.0:
		var k := cases.size()
		var hit: Array = [[0.2, 45.0], [0.6, 32.0], [1.2, 20.0]][k / 2 % 3]
		var way := 1.0 if k % 4 < 2 else -1.0
		for sd: float in [1.0, -1.0]:
			cases.append([s, 0.0, hill.dir_at(s).rotated(hit[0] * sd) * way, hit[1]])
		s += 97.0
	for e: float in [0.0, hill.length]: # out of the car park, and at the junctions' corners, out of this road and off the highway
		for a: float in [0.3, 0.7, 1.1]:
			for sd: float in [1.0, -1.0]:
				cases.append([absf(e - 45.0), 0.0, hill.dir_at(absf(e - 45.0)).rotated(a * sd) * (1.0 if e > 0.0 else -1.0), 25.0])
				cases.append([hill.Data.TOP * 3.0 + 30.0 * sd, -8.0, hill.dir_at(hill.Data.TOP * 3.0).rotated(a) * -sd, 28.0])
				var g: float = hw.gaps[0 if e > 0.0 else 1]
				cases.append([city.point(hw, g - 40.0 * sd, 5.2), city.dir_at(hw, g).rotated(-a * sd) * sd, 25.0])
	var bad := []
	for c: Array in cases:
		var p0: Vector3 = c[0] if c[0] is Vector3 else hill.point(c[0], c[1])
		main._set_car(p0, c[-2], c[-1])
		car.throttle_override = 0.5
		for f in 110:
			await physics_frame
			var why := ""
			var w: Vector3 = hill._find(car.global_position)
			var h: Vector2 = city.along(hw, Vector2(car.global_position.x, car.global_position.z))
			var on_hw: bool = absf(h.y) < city.HRAIL
			var y: float = city.point(hw, h.x, h.y).y if on_hw else hill.road_y(w)
			if absf(car.global_position.y - y - 0.5) > 1.6: why = "height %.1f" % (car.global_position.y - y)
			elif car.global_basis.y.y < 0.65: why = "tipped"
			elif not on_hw and (w.x < 0.0 or absf(w.z) > hill._rail(w.y, 0 if w.z > 0.0 else 1)): why = "past the rail %.1f" % w.z
			if why != "":
				bad.append([p0.snappedf(1.0), snappedf(w.y, 1.0), snappedf(c[-2].angle(), 0.1), c[-1], why, f])
				break
	car.throttle_override = 0.0
	_check("rails, walls and corners hold", bad.is_empty(), "%d of %d: %s" % [bad.size(), cases.size(), str(bad.slice(0, 4))])

# way 1: down the highway from the city, right into the mountain road, over the top, right again onto the highway to the valley.
# way -1: up from the valley, left across the highway, over the top, and left across it towards the city.
func _tour(way: float) -> void:
	var line := PackedVector2Array()
	var add := func(p: Vector3) -> void: line.append(Vector2(p.x, p.z))
	var first: float = hw.gaps[1 if way > 0.0 else 0]
	var last: float = hw.gaps[0 if way > 0.0 else 1]
	# to the right close round the corner's rail, to the left across the other side of the highway
	var r := 19.6 if way > 0.0 else 14.0
	var off := 8.4 if way > 0.0 else -3.4
	var lane := 3.4 if way > 0.0 else 2.7
	for k in 20:
		add.call(city.point(hw, first + (lane + r + 105.0 - k * 5.0) * way if way > 0.0 else first + lane - r - 105.0 + k * 5.0, lerpf(5.2 * way, off, smoothstep(6.0, 15.0, k))))
	for k in range(0, 91, 10):
		var a := deg_to_rad(k)
		add.call(city.point(hw, first + (lane + r - r * sin(a) if way > 0.0 else lane - r + r * sin(a)), off + r - r * cos(a)))
	var n: int = hill.pts.size()
	for j in range(11, n - 11):
		var i := j if way > 0.0 else n - 1 - j
		add.call(hill.point(i * 3.0, -lerpf(lane, 2.7, smoothstep(30.0, 60.0, minf(j, n - 1 - j) * 3.0)) * way))
	for k in range(90, -1, -10):
		var a := deg_to_rad(k)
		add.call(city.point(hw, last - (lane + r - r * sin(a) if way > 0.0 else lane - r + r * sin(a)), off + r - r * cos(a)))
	for k in 20:
		add.call(city.point(hw, last - (lane + r + 10.0 + k * 5.0) if way > 0.0 else last - lane + r + 10.0 + k * 5.0, lerpf(off, 5.2 * way, smoothstep(3.0, 12.0, k))))
	for pass_n in 3: # round off what is left of the corners
		var soft := PackedVector2Array([line[0]])
		for k in range(1, line.size() - 1):
			soft.append((line[k - 1] + line[k] * 2.0 + line[k + 1]) * 0.25)
		soft.append(line[-1])
		line = soft
	var d0 := (line[1] - line[0]).normalized()
	main._set_car(Vector3(line[0].x, city.point(hw, first + 120.0 * way, 0.0).y, line[0].y), d0, 15.0)
	var at := 0
	var t := 0
	var touched := 0
	var kick := 0.0
	var kick_at := Vector3.ZERO
	var loose := []
	var slow := 0
	var high := 0.0
	var crest := false
	var wrong := 0
	var air := 0
	var pv := car.linear_velocity
	while at < line.size() - 2 and t < 60 * 700 and slow < 300 and touched < 600:
		t += 1
		var p := Vector2(car.global_position.x, car.global_position.z)
		while at < line.size() - 2 and p.distance_squared_to(line[at + 1]) < p.distance_squared_to(line[at]):
			at += 1
		var v := car.linear_velocity.length()
		high = maxf(high, car.global_position.y)
		var aim := at
		var d := 0.0
		while aim < line.size() - 1 and d < clampf(v * 0.45, 6.0, 22.0):
			d += line[aim].distance_to(line[aim + 1])
			aim += 1
		var to := Vector3(line[aim].x - p.x, 0, line[aim].y - p.y)
		var turn := car.global_basis.z.signed_angle_to(to, Vector3.UP)
		car.steer_override = clampf(atan(6.2 * sin(turn) / to.length()) / car.steer_lock, -1.0, 1.0)
		var vmax := 36.0
		var j := at + 1
		d = 0.0
		while j < line.size() - 5 and d < v * v / 10.0 + 25.0:
			var a := (line[j + 1] - line[j - 1]).angle_to(line[j + 4] - line[j + 2])
			var curv := absf(a) / maxf(line[j].distance_to(line[j + 3]), 1.0)
			vmax = minf(vmax, sqrt(5.0 / maxf(curv, 0.0005) + 10.0 * maxf(d - 6.0, 0.0)))
			d += line[j].distance_to(line[j + 1])
			j += 1
		car.brake_override = clampf((v - vmax) / 5.0, 0.0, 1.0) if v > vmax + 0.5 else 0.0
		car.throttle_override = 0.0 if v > vmax else 0.9
		await physics_frame
		touched += int(car.rail_contact)
		if car.rail_contact and touched % 60 == 1:
			print("  touch %d: t %.1f point %d at %s %.0f km/h" % [touched, t / 60.0, at, car.global_position.snappedf(1.0), v * 3.6])
		if car._grip < 0.7 and t > 60:
			loose.append(car.global_position.snappedf(1.0))
		var w: Vector3 = hill.where(car.global_position)
		crest = crest or (w.x >= 0.0 and absf(w.y - hill.Data.TOP * hill.STEP) < 2.0 and absf(w.z) < hill.HALF)
		wrong += int(w.x >= 0.0 and w.y > 45.0 and w.y < hill.length - 45.0 and w.z * way > 0.0) # over the middle line
		air += int(not (car.rear_wheels[0].is_in_contact() or car.rear_wheels[1].is_in_contact()))
		slow += int(v < 2.0 and t > 120)
		var dv := (car.linear_velocity - pv) * Vector3(1, 0, 1)
		if dv.length() > kick:
			kick = dv.length()
			kick_at = car.global_position
		pv = car.linear_velocity
	car.throttle_override = 0.0
	car.brake_override = 0.0
	car.steer_override = 0.0
	_check("%s over the top %s" % [car.spec.name, "from the city" if way > 0.0 else "from the valley"], at >= line.size() - 2 and slow == 0 and crest, "%d of %d points in %.0f s, %.0f km/h on average, highest %.0f m, slow %d ticks" % [at, line.size(), t / 60.0, hill.length / (t / 60.0) * 3.6, high, slow])
	_check("clean drive", touched == 0 and loose.size() < 10 and kick < 3.0 and air < 20, "rail %d ticks, off the asphalt %d ticks %s, over the middle line %d ticks, in the air %d, biggest kick %.1f m/s at %s" % [touched, loose.size(), str(loose.slice(0, 2)), wrong, air, kick, kick_at.snappedf(1.0)])
