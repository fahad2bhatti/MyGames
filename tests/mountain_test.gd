extends SceneTree
# The road over FALCON PASS and the trail to the peak: asphalt or dirt under every wheel and the ground below it, no step at the
# junctions, no gaps in the land beside them and all of the map in sight, nothing in the lanes but the barrier at the north end, rails and banks that hold, a reset that puts the car back in
# its lane, a parked car that stays on the steepest slope, and an autopilot that drives over the top in both directions and,
# coming from the city, up the trail to the peak and back.
#   godot --headless --fixed-fps 60 --path . --script res://tests/mountain_test.gd        -- rest | walls | north | south | trail runs one part
const Tracks := preload("res://scripts/net_tracks.gd")
var main: Node
var car: RigidBody3D
var city: Node3D
var hill: Node3D
var hw
var up # the link from the valley road to the foot of the pass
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
	up = city.links[1]
	main.roam = true
	main._restart()
	for i in 30:
		await physics_frame
	var part := OS.get_cmdline_user_args()
	if part.is_empty() or "rest" in part:
		await _surface()
		_junctions()
		_lanes()
		await _rescue()
		await _slope()
	if part.is_empty() or "walls" in part:
		await _walls()
	if part.is_empty() or "north" in part: # from behind the barrier down to the valley
		await _tour(1.0)
	if part.is_empty() or "south" in part: # from the valley to the city
		await _tour(-1.0)
	if part.is_empty() or "trail" in part:
		await _trail()
	print("PASS" if ok else "FAIL")
	quit()

func _down(p: Vector3, up: float, low: float) -> Dictionary:
	return main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0.013, up, 0.017), p + Vector3(0.013, -low, 0.017), 0xffffffff, [car.get_rid()]))

func _surface() -> void:
	var bad := []
	var n := 0
	for line in 2:
		var s: float = 9.0 if line == 0 else hill.TRAIL + 9.0
		while s < (hill.length - 9.0 if line == 0 else hill.peak_s + hill.ROUND - 0.2):
			for side in 2:
				var w: float = hill._wide(s, side)
				for o: float in [0.0, 2.5, w - 0.3, w + (0.8 if line == 0 else 0.4)]:
					var p: Vector3 = hill.point(s, o * (1.0 - 2.0 * side))
					var hit := _down(p, 30.0, 5.0)
					var nm := "nothing" if hit.is_empty() else str(hit.collider.get_parent().name)
					n += 1
					if line == 0 and (hill._end(s) < 30.0 and o > w or absf(s - hill.fork) < hill.TSIDE and side == 1 and o > 3.0): # the highway's own shoulder, or the trail, is there too
						continue
					if not nm.begins_with("ShoulderTrail" if line == 1 else ("RoadPass" if o < w else "ShoulderPass")) or absf(hit.position.y - p.y) > 0.1 or hill.ground(Vector2(p.x, p.z)) > p.y - 0.15:
						bad.append([nm, snappedf(s, 0.1), snappedf(o, 0.1), hit.get("position", Vector3.ZERO).y - p.y, hill.ground(Vector2(p.x, p.z)) - p.y])
			s += 2.0
	_check("asphalt or dirt everywhere, the ground below it", bad.is_empty(), "%d of %d spots wrong %s" % [bad.size(), n, str(bad.slice(0, 4))])
	bad = []
	var s := 8.0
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
			if hit and (hit.collider.is_in_group("solid") or hit.collider.get_parent() != main and hit.collider.get_parent() != hill): # a rock, a tree, the highway
				continue
			if absf(y - hill.ground(q)) > 1.0: # the coarse ground shows a little at the outer corners of the fine tiles
				bad.append([q.snappedf(1.0), y, hill.ground(q), str(hit.collider.name) if hit else "nothing", hill.close(q)])
	_check("no holes in the ground", bad.is_empty(), "%d of 3000 %s" % [bad.size(), str(bad.slice(0, 4))])
	# the ground is cut away beside the road, and the tops of the walls are drawn over that: no gap between the two
	bad = []
	var tops := hill.find_children("PassWalls*", "MeshInstance3D", true, false)
	for mi: MeshInstance3D in tops:
		mi.create_trimesh_collision() # only for this look
	await physics_frame
	await physics_frame
	for line in 2:
		for at: float in hill._rows[line]:
			for o: float in [4.0, 8.0, 12.0, 15.0, -4.0, -8.0, -12.0, -15.0]:
				var p: Vector3 = hill.point(at, o + signf(o) * hill._rail(at, 0 if o > 0.0 else 1))
				p.y = hill.ground(_flat(p), true)
				if hill._end(at) > 45.0 and _flat(p).distance_to(hill.horn) > 20.0:
					var hit := _down(p, 30.0, 30.0)
					if hit.is_empty() or hit.position.y < p.y - 1.2:
						bad.append([snappedf(at, 1.0), o, snappedf(hit.get("position", Vector3.ZERO).y - p.y, 0.1)])
	for mi in tops:
		mi.get_child(-1).free()
	_check("no gaps behind the walls", bad.is_empty() and tops.size() > 20, "%d in %d pieces %s" % [bad.size(), tops.size(), str(bad.slice(0, 4))])
	# from up there one sees it all: no land, lake or road is switched off by its distance
	bad = []
	for mi: MeshInstance3D in main.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = mi.global_transform * mi.get_aabb()
		if mi.visibility_range_end > 0.0 and maxf(box.size.x, box.size.z) > 600.0:
			for p: Vector3 in hill.pts:
				if p.y > 300.0 and box.get_center().distance_to(p) + 10.0 > mi.visibility_range_end:
					bad.append([mi.name, p.snappedf(1.0)])
					break
	_check("the whole map is in sight from the heights", bad.is_empty(), str(bad.slice(0, 4)))

# No step for a wheel to catch on where the two roads meet, up to the rails.
func _junctions() -> void:
	var steps := []
	var n := 0
	for end in 2:
		for k in range(-45, 46):
			var last := INF
			for i in range(-19, 90): # from the far side of the highway into the mountain road
				var s: float = i * 0.5 if end == 0 else hill.length - i * 0.5
				if (i > 22 or end == 1) and absf(k * 0.5) > hill._rail(s, 0) - 0.3: # behind the corner's rail; the south end runs straight on into its link
					last = INF
					continue
				var p: Vector3 = hill.point(s, k * 0.5)
				var hit := _down(p, 4.0, 4.0)
				var y: float = hit.position.y if hit else -INF
				n += 1
				if last != INF and absf(y - last) > 0.12 and hill.get_node("NoEntry").position.distance_to(p) > 5.0:
					steps.append([end, p.snappedf(0.1), snappedf(y - last, 0.01), str(hit.collider.get_parent().name) if hit else "nothing"])
				last = y
	for k in range(-28, 29): # from the far lane of the road into the trail
		var last := INF
		for i in range(-10, 80):
			var s: float = hill.TRAIL + i * 0.5
			if i > 12 and absf(k * 0.5) > hill._rail(s, 0) - 0.3:
				last = INF
				continue
			var p: Vector3 = hill.point(s, k * 0.5)
			var hit := _down(p, 4.0, 4.0)
			var y: float = hit.position.y if hit else -INF
			n += 1
			if last != INF and absf(y - last) > 0.12:
				steps.append(["fork", p.snappedf(0.1), snappedf(y - last, 0.01), str(hit.collider.get_parent().name) if hit else "nothing"])
			last = y
	_check("no step in the junctions", steps.is_empty(), "%d of %d %s" % [steps.size(), n, str(steps.slice(0, 5))])

func _lanes() -> void:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = BoxShape3D.new()
	q.shape.size = Vector3(2.4, 1.2, 5.6)
	q.exclude = [car.get_rid()]
	var bad := []
	var barrier := 0
	for line in 2:
		var s: float = 2.0 if line == 0 else hill.TRAIL + 2.0
		while s < (hill.length - 2.0 if line == 0 else hill.peak_s + 12.0):
			var f: Vector2 = hill.dir_at(s)
			var slope: float = (hill.point(s + 2.0, 0.0).y - hill.point(s - 2.0, 0.0).y) / 4.0
			for o: float in [-3.2, 3.2] if line == 0 else [-2.0, 2.0]:
				q.transform = Transform3D(Basis.looking_at(Vector3(f.x, slope, f.y)), hill.point(s, o) + Vector3.UP * 1.2)
				for h in main.get_world_3d().direct_space_state.intersect_shape(q, 4):
					if h.collider.name == "NoEntry" and o < 0.0 and absf(s - 42.0) < 6.0: # closes the lane that would go up from the city's side
						barrier += 1
					else:
						bad.append([h.collider.name, snappedf(s, 1.0), o])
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
		if w.x >= 0.0 and absf(w.z) < hill._wide(w.y, 0 if w.z > 0.0 else 1) + 0.5 and y > 0.1 and y < 5.0 and not (x[0] == "PassSignBarrier" and w.z < 0.0):
			bad.append([x[0], x[1].snappedf(1.0), snappedf(w.z, 0.1)])
	_check("lanes are clear", bad.is_empty() and barrier > 0 and spots.size() > 5000, "%d things looked at, in the way %s, barrier %d" % [spots.size(), str(bad.slice(0, 4)), barrier])

func _rescue() -> void:
	var bad := []
	for at: Array in [[40.0, 4.0], [900.0, -6.0], [1710.0, 6.0], [hill.Data.TOP * 3.0, -16.0], [5000.0, 3.0], [hill.length - 35.0, -5.0], [22.0, 0.0],
			[hill.TRAIL + 12.0, 1.0], [hill.TRAIL + 300.0, 3.0], [hill.TRAIL + 800.0, -3.0], [hill.peak_s - 5.0, 9.0], [hill.peak_s + 8.0, -12.0]]:
		for way: float in [1.0, -1.0]:
			main._set_car(hill.point(at[0], at[1]) + Vector3.DOWN * (2.0 if at[0] == 900.0 else 0.0), hill.dir_at(at[0]).rotated(0.7) * way, 0.0)
			main._respawn()
			for i in 45:
				await physics_frame
			var w: Vector3 = hill.where(car.global_position)
			var on_trail: bool = at[0] > hill.TRAIL
			if at[0] < 50.0: # at the closed end always out
				way = -1.0
			if w.x < 0.0 or on_trail != (w.y > hill.TRAIL) or (absf(w.z) > 0.5 if on_trail else w.z * way > -1.0 or car._grip < 0.95) or car.rail_contact or car.linear_velocity.length() > 1.0 or absf(car.global_position.y - hill.road_y(w)) > 1.0 \
					or Vector2(car.global_basis.z.x, car.global_basis.z.z).dot(hill.dir_at(w.y)) * way < 0.9:
				bad.append([at, way, w.snappedf(0.1), car._grip, car.global_position.snappedf(0.1)])
	_check("RESET CAR puts it in its lane", bad.is_empty(), str(bad.slice(0, 3)))

# On the steepest metre a parked car stays put, and every car gets away uphill.
func _slope() -> void:
	for line in 2:
		var s := 0.0
		var steep := 0.0
		for i in range(60, int(hill.length if line == 0 else hill.peak_s - hill.TRAIL) - 60):
			var at: float = i + line * hill.TRAIL
			var g: float = (hill.point(at + 1.5, 0.0).y - hill.point(at - 1.5, 0.0).y) / 3.0 # between the axles
			if absf(g) > absf(steep):
				steep = g
				s = at
		await _park(s, steep, -2.6 * signf(steep) * (1 - line))

func _park(s: float, steep: float, off: float) -> void:
	var up := signf(steep)
	main._set_car(hill.point(s, off), hill.dir_at(s) * up, 0.0, absf(steep))
	for i in 60:
		await physics_frame
	var from := car.global_position
	for i in 300:
		await physics_frame
	_check("parked on the steepest slope%s" % (" of the trail" if s > hill.TRAIL else ""), car.global_position.distance_to(from) < 0.3, "%.1f %%, moved %.2f m in 5 s" % [absf(steep) * 100.0, car.global_position.distance_to(from)])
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
				cases.append([city.point(up, up.length - 30.0, 0.0), city.dir_at(up, up.length - 30.0).rotated(a * sd), 25.0]) # where the link becomes the pass road
				cases.append([hill.Data.TOP * 3.0 + 30.0 * sd, -8.0, hill.dir_at(hill.Data.TOP * 3.0).rotated(a) * -sd, 28.0])
				var g: float = hw.gaps[0]
				cases.append([city.point(hw, g - 40.0 * sd, 5.2), city.dir_at(hw, g).rotated(-a * sd) * sd, 25.0])
	s = hill.TRAIL + 45.0
	while s < hill.peak_s + 5.0: # the trail's banks, slower, as nobody gets faster there
		for sd: float in [1.0, -1.0]:
			var hit: Array = [[0.25, 24.0], [0.6, 18.0], [1.2, 12.0]][cases.size() / 2 % 3]
			cases.append([s, 0.0, hill.dir_at(s).rotated(hit[0] * sd) * (1.0 if cases.size() % 4 < 2 else -1.0), hit[1]])
		s += 31.0
	for a in 8: # all round the turning place
		cases.append([hill.peak_s, 0.0, Vector2.from_angle(a * TAU / 8.0), 14.0])
	for way: float in [1.0, -1.0]: # at the fork: along the road and off it too early or too late, and out of the trail
		for at: float in [30.0, 22.0, 12.0]:
			for a: float in [0.2, 0.6, 1.0]:
				cases.append([hill.fork - at * way, -2.6 * way, hill.dir_at(hill.fork - at * way).rotated(a * way) * way, 20.0])
		for a: float in [0.35, 0.8]:
			cases.append([hill.TRAIL + 30.0, 0.0, -hill.dir_at(hill.TRAIL + 30.0).rotated(a * way), 16.0])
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
			var l: Vector3 = city.where(car.global_position)
			var on_up: bool = l.x == 1.0 and hill.where(car.global_position).x < 0.0
			var y: float = city.point(hw, h.x, h.y).y if on_hw else city.road_y(l) if on_up else hill.road_y(w)
			if absf(car.global_position.y - y - 0.5) > 1.6: why = "height %.1f" % (car.global_position.y - y)
			elif car.global_basis.y.y < 0.65: why = "tipped"
			elif on_up and absf(l.z) > city._rail_off(up, l.y): why = "past the link's rail"
			elif not on_hw and not on_up and (w.x < 0.0 or absf(w.z) > hill._rail(w.y, 0 if w.z > 0.0 else 1)) and not (absf(w.y - hill.fork) < hill.TSIDE + 1.0 and w.z < 0.0 and w.z > -hill.TSIDE): why = "past the rail %.1f" % w.z # in the fork the trail goes on
			if why != "":
				bad.append([p0.snappedf(1.0), snappedf(w.y, 1.0), snappedf(c[-2].angle(), 0.1), c[-1], why, f])
				break
	car.throttle_override = 0.0
	_check("rails, walls and corners hold", bad.is_empty(), "%d of %d: %s" % [bad.size(), cases.size(), str(bad.slice(0, 4))])

func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)

# From the highway into the mountain road at g (m along it): from the city (side 1), a right turn close round the corner's rail,
# or from the valley (-1), left across the other side of the highway.
func _turn_in(g: float, side: float) -> PackedVector2Array:
	var line := PackedVector2Array()
	var r := 19.6 if side > 0.0 else 14.0
	var off := 8.4 if side > 0.0 else -3.4
	var lane := 3.4 if side > 0.0 else 2.7
	for k in 20:
		line.append(_flat(city.point(hw, g + lane + side * (r + 105.0 - k * 5.0), lerpf(5.2 * side, off, smoothstep(6.0, 15.0, k)))))
	for k in range(0, 91, 10):
		line.append(_flat(city.point(hw, g + lane + side * r * (1.0 - sin(deg_to_rad(k))), off + r - r * cos(deg_to_rad(k)))))
	return line

# ...and out of it again: right to the valley (-1), or left across the highway to the city (1).
func _turn_out(g: float, side: float) -> PackedVector2Array:
	var line := PackedVector2Array()
	var r := 19.6 if side < 0.0 else 14.0
	var off := 8.4 if side < 0.0 else -3.4
	var lane := 3.4 if side < 0.0 else 2.7
	for k in range(90, -1, -10):
		line.append(_flat(city.point(hw, g - lane + side * r * (1.0 - sin(deg_to_rad(k))), off + r - r * cos(deg_to_rad(k)))))
	for k in 20:
		line.append(_flat(city.point(hw, g - lane + side * (r + 10.0 + k * 5.0), lerpf(off, -5.2 * side, smoothstep(3.0, 12.0, k)))))
	return line

# The right-hand lane of the road, or the middle of the trail, from a to b.
func _lane(a: float, b: float, off := 2.7) -> PackedVector2Array:
	var line := PackedVector2Array()
	var way := signf(b - a)
	var s := a
	while s * way < b * way:
		line.append(_flat(hill.point(s, -off * way)))
		s += 3.0 * way
	return line

# Up the link from the valley road in the right-hand lane, or down it.
func _link(way: float) -> PackedVector2Array:
	var line := PackedVector2Array()
	var s := 26.0
	while s < up.length:
		line.append(_flat(city.point(up, s, -2.7 * way)))
		s += 3.0
	if way < 0.0:
		line.reverse()
	return line

# way 1: from behind the barrier over the top and down to the valley road.
# way -1: up from the valley road, over the top, and left across the highway towards the city.
func _tour(way: float) -> void:
	var line := _lane(60.0, hill.length) if way > 0.0 else _link(1.0)
	line.append_array(_link(-1.0) if way > 0.0 else _lane(hill.length, 33.0))
	if way < 0.0:
		line.append_array(_turn_out(hw.gaps[0], 1.0))
	var r := await _drive(line, hill.point(60.0, 0.0).y if way > 0.0 else city.point(up, 26.0, 0.0).y, 15.0)
	_check("%s over the top %s" % [car.spec.name, "to the valley" if way > 0.0 else "to the city"], r.done and r.crest, "%s, %.0f km/h on average, highest %.0f m" % [r.how, hill.length / r.time * 3.6, r.high])
	_check("clean drive", r.touched == 0 and r.loose.size() < 10 and r.kick < 3.0 and r.air < 20, "rail %d ticks, off the asphalt %d ticks %s, over the middle line %d ticks, in the air %d, biggest kick %.1f m/s at %s" % [r.touched, r.loose.size(), str(r.loose.slice(0, 2)), r.wrong, r.air, r.kick, r.kick_at.snappedf(1.0)])

# From the city: right off the highway onto the valley road, and right again up the pass; at the fork left into the trail, round the turning place on the peak, back down
# and left to the car park. Then the fork's other two turns.
func _trail() -> void:
	var line := PackedVector2Array()
	for k in range(200, 35, -3):
		line.append(_flat(city.point(hw, k, lerpf(3.0, 5.4, smoothstep(60.0, 110.0, k)))))
	var ring := func(i: int) -> Vector2: return _flat(main._guard_point(i, up.side * 3.0)) # the right-hand lane
	Tracks._corner(line, line[-1], ring.call(hw.ring), ring.call(hw.ring + 6))
	for i in range(hw.ring + 7, up.ring - 6):
		line.append(ring.call(i))
	Tracks._corner(line, ring.call(up.ring - 6), ring.call(up.ring), _flat(city.point(up, 35.0, -2.7)))
	line.append_array(_link(1.0).slice(4))
	line.append_array(_lane(hill.length, hill.length - 250.0))
	var r := await _drive(line, city.point(hw, 200.0, 0.0).y, 15.0, 15.0)
	_check("off the highway, coming from the city", r.done and r.touched == 0 and r.kick < 3.0, "%s, rail %d ticks, biggest kick %.1f m/s" % [r.how, r.touched, r.kick])
	var t0: float = hill.TRAIL
	line = _lane(hill.fork + 120.0, hill.fork + 18.0)
	line.append_array(_lane(t0 + 14.0, hill.peak_s - 17.0, 0.0))
	var mid := _flat(hill.point(hill.peak_s, 0.0))
	var f: Vector2 = hill.dir_at(hill.peak_s)
	for q: Array in [[-10, 4], [-4, 7], [2, 7.5], [7, 4], [8, 0], [7, -4], [2, -7.5], [-4, -7], [-10, -4]]: # keeps right, round to the left
		line.append(mid + f * q[0] + Vector2(-f.y, f.x) * q[1])
	line.append_array(_lane(hill.peak_s - 17.0, t0 + 14.0, 0.0))
	line.append_array(_lane(hill.fork - 18.0, hill.Data.TOP * 3.0))
	r = await _drive(line, hill.point(hill.fork + 120.0, 0.0).y, 10.0, 15.0)
	_check("%s to the peak and back" % car.spec.name, r.done and r.high > hill.pts[-1].y, "%s, highest %.0f m" % [r.how, r.high])
	_check("clean drive on the trail", r.touched == 0 and r.kick < 3.0 and r.hop <= 15, "bank %d ticks, longest hop over the humps %d ticks, belly on the ground %d, biggest kick %.1f m/s at %s, %.0f km/h at most" % [r.touched, r.hop, r.belly, r.kick, r.kick_at.snappedf(1.0), r.fast * 3.6])
	var corner := PackedVector2Array() # round the fork's north corner, in the middle between its bank and the far side
	var round: float = hill.TSIDE - 4.1
	for a in range(0, 91, 10):
		corner.append(_flat(hill.point(t0 + hill.brink + round - (round + 4.3) * cos(deg_to_rad(a)), -hill.TSIDE + (round + 4.3) * sin(deg_to_rad(a)))))
	line = _lane(hill.fork - 90.0, hill.fork - hill.TSIDE - 3.0)
	line.append_array(corner)
	line.append_array(_lane(t0 + hill.brink + round + 3.0, t0 + 80.0, 0.0))
	r = await _drive(line, hill.point(hill.fork - 90.0, 0.0).y, 10.0, 15.0)
	_check("from the car park into the trail", r.done and r.touched == 0, r.how)
	for a in corner.size(): # the south corner is its mirror image
		corner[a] = _flat(hill.point(t0 + hill.brink + round - (round + 4.3) * cos(deg_to_rad(90 - a * 10)), hill.TSIDE - (round + 4.3) * sin(deg_to_rad(90 - a * 10))))
	line = _lane(t0 + 80.0, t0 + hill.brink + round + 3.0, 0.0)
	line.append_array(corner)
	line.append_array(_lane(hill.fork + hill.TSIDE + 3.0, hill.fork + 90.0))
	r = await _drive(line, hill.point(t0 + 80.0, 0.0).y, 10.0, 15.0)
	_check("out of the trail and down", r.done and r.touched == 0, r.how)

# The autopilot: follows the line, slows down for its bends.
func _drive(line: PackedVector2Array, y0: float, v0: float, top := 36.0) -> Dictionary:
	for pass_n in 3: # round off what is left of the corners
		var soft := PackedVector2Array([line[0]])
		for k in range(1, line.size() - 1):
			soft.append((line[k - 1] + line[k] * 2.0 + line[k + 1]) * 0.25)
		soft.append(line[-1])
		line = soft
	main._set_car(Vector3(line[0].x, y0, line[0].y), (line[1] - line[0]).normalized(), v0)
	var at := 0
	var t := 0
	var slow := 0
	var r := {touched = 0, kick = 0.0, kick_at = Vector3.ZERO, loose = [], high = 0.0, crest = false, wrong = 0, air = 0, hop = 0, belly = 0, fast = 0.0}
	var hop := 0
	var pv := car.linear_velocity
	while at < line.size() - 2 and t < 60 * 700 and slow < 300 and r.touched < 600:
		t += 1
		var p := Vector2(car.global_position.x, car.global_position.z)
		while at < line.size() - 2 and p.distance_squared_to(line[at + 1]) < p.distance_squared_to(line[at]):
			at += 1
		var v := car.linear_velocity.length()
		r.high = maxf(r.high, car.global_position.y)
		r.fast = maxf(r.fast, v)
		var aim := at
		var d := 0.0
		while aim < line.size() - 1 and d < clampf(v * 0.45, 6.0, 22.0):
			d += line[aim].distance_to(line[aim + 1])
			aim += 1
		var to := Vector3(line[aim].x - p.x, 0, line[aim].y - p.y)
		var turn := car.global_basis.z.signed_angle_to(to, Vector3.UP)
		car.steer_override = clampf(atan(6.2 * sin(turn) / to.length()) / car.steer_lock, -1.0, 1.0)
		var vmax := top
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
		r.touched += int(car.rail_contact)
		if car.rail_contact and r.touched % 60 == 1:
			print("  touch %d: t %.1f point %d at %s %.0f km/h" % [r.touched, t / 60.0, at, car.global_position.snappedf(1.0), v * 3.6])
		if car._grip < 0.7 and t > 60:
			r.loose.append(car.global_position.snappedf(1.0))
		var w: Vector3 = hill.where(car.global_position)
		r.crest = r.crest or (w.x >= 0.0 and absf(w.y - hill.Data.TOP * hill.STEP) < 2.0 and absf(w.z) < hill.HALF)
		r.wrong += int(w.x >= 0.0 and w.y > 45.0 and w.y < hill.length - 45.0 and w.z * hill.dir_at(w.y).dot(Vector2(car.global_basis.z.x, car.global_basis.z.z)) > 0.0) # over the middle line
		hop = 0 if car.rear_wheels[0].is_in_contact() or car.rear_wheels[1].is_in_contact() else hop + 1
		r.air += int(hop > 0)
		if t > 60: # not the drop at the start
			r.hop = maxi(r.hop, hop)
		r.belly += int(PhysicsServer3D.body_get_direct_state(car.get_rid()).get_contact_count() > 0)
		slow += int(v < 2.0 and t > 120)
		var dv := (car.linear_velocity - pv) * Vector3(1, 0, 1)
		if dv.length() > r.kick:
			r.kick = dv.length()
			r.kick_at = car.global_position
		pv = car.linear_velocity
	car.throttle_override = 0.0
	car.brake_override = 0.0
	car.steer_override = 0.0
	r.done = at >= line.size() - 2 and slow == 0
	r.time = t / 60.0
	r.how = "%d of %d points in %.0f s, slow %d ticks" % [at, line.size(), t / 60.0, slow]
	return r
