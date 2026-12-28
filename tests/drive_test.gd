extends SceneTree
# Physics drive test: an autopilot drives the real map and checks the car physics.
#   godot --headless --path . --script res://tests/drive_test.gd -- open      (or: circuit)
# The map comes from the argument (it is written to user://map.cfg first, as the pause menu does).
# Prints numbers for each check and PASS/FAIL at the end.

var main: Node
var car: RigidBody3D
var results := []
var ok := true

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var map_name: String = args[0] if args.size() > 0 else "circuit"
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", "open" if map_name == "open" else "circuit")
	cfg.save("user://map.cfg")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()

func _check(name: String, good: bool, info: String) -> void:
	print(("  ok   " if good else "  FAIL ") + name + ": " + info)
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await physics_frame

func _reset(i: int, v: float) -> void:
	main._put_car(i, 0.0, 0.0, v)
	car.throttle_override = 0.0
	car.brake_override = 0.0
	car.steer_override = 0.0
	await _frames(90) # dropped from 0.75 m: let it land and settle

func _run() -> void:
	await process_frame
	if main.get("story") != null: # story card pauses the game: not wanted in a test
		main.story.queue_free()
		main.story = null
	paused = false
	car = main.car
	print("map: ", "open world" if main.open_world else "circuit", "  physics ticks/s: ", Engine.physics_ticks_per_second)
	await _frames(60)
	await _target_test()
	await _straight_line_tests()
	await _touch_swerve()
	await _autopilot(75.0 if main.open_world else 60.0)
	await _rest_test()
	if main.open_world:
		await _world_edges_test()
	print("PASS" if ok else "FAIL")
	quit()

const F1 := [2.2, 290.0]
const TARGETS := { # car -> 0-100 s, top km/h (docs/GAME_PLAN.md step 1.3); within 10 %
	"RED ARROW": F1, "BLUE BOLT": F1, "SOLAR": F1,
	"STREET COUPE": [4.0, 220.0],
	"JDM DRIFT": [3.6, 230.0],
	"MUSCLE GT": [3.2, 250.0],
	"WRC RALLY": [3.4, 210.0],
	"SAPPHIRE": [2.8, 270.0],
	"RETRO GT": [3.6, 245.0],
	"SHAHEEN V12": [2.6, 400.0],
	"SULTAN W16": [2.4, 298.0],
	"SEHRA 4X4": [4.6, 176.0],
	"BAGOLA BUGGY": [3.4, 190.0],
	"SARDAR V8": [4.6, 205.0],
	"FAULAD 4X4": [4.2, 225.0],
	"NAWAB S": [3.9, 250.0],
	"BADSHAH V12": [4.0, 260.0],
	"SHAHANSHAH GT": [3.1, 285.0],
	"TOOFAN": [2.9, 300.0],
	"NAFEES GT": [2.7, 320.0],
	"BAAZ R": [2.4, 345.0],
	"SHIKRA F6": [2.6, 330.0],
}

# Measured on a flat asphalt pad high above the map, so hills and bends don't matter.
func _target_test() -> void:
	if not TARGETS.has(car.spec.name):
		return
	var guard: Callable = car.guard
	car.guard = Callable() # the pad is nowhere near the road
	var road := Node3D.new()
	road.name = "Road" # car.gd reads the surface from the parent's name
	main.add_child(road)
	var pad := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(400, 2, 8000)
	pad.position.y = 999.0
	pad.add_child(cs)
	road.add_child(pad)
	car.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 1000.5, -3900))
	car.linear_velocity = Vector3.ZERO
	await _frames(90)
	car.throttle_override = 1.0
	var t100 := -1.0
	for f in 40 * 60:
		main._off_t = 0.0 # far from the road on purpose
		main._cp_t = 60.0
		await physics_frame
		if t100 < 0.0 and car.linear_velocity.length() * 3.6 >= 100.0:
			t100 = (f + 1) / 60.0
	var top := car.linear_velocity.length() * 3.6
	car.throttle_override = 0.0
	if car.spec.drift > 0.0:
		await _drift_test()
	await _brake_test()
	await _reverse_test()
	road.queue_free()
	car.guard = guard
	var want: Array = TARGETS[car.spec.name]
	_check("0-100 on the flat vs target %.1f s" % want[0], absf(t100 / want[0] - 1.0) < 0.1, "%.2f s" % t100)
	if car.spec.name == "WRC RALLY":
		var other := 0.0 # best cornering grip on gravel among the other cars
		for i in car.CARS.size():
			var o: Dictionary = car.spec_of(i)
			if o.name != car.spec.name:
				other = maxf(other, o.grip_front * o.gravel_grip)
		var mine: float = car.spec.grip_front * car.spec.gravel_grip
		_check("best car on gravel", mine > other * 1.2, "grip %.2f, next best %.2f" % [mine, other])
	_check("top speed vs target %.0f km/h" % want[1], absf(top / want[1] - 1.0) < 0.1, "%.0f km/h" % top)

# From exactly 100 km/h on the flat pad: on the maps' straights the car has slowed down before the test brakes, or runs downhill.
func _brake_test() -> void:
	car.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 1000.5, -3900))
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	await _frames(60)
	car.global_position.z += 20.0 # a jump, so the kick guard accepts the new speed
	car.linear_velocity = Vector3(0, 0, 100.0 / 3.6)
	await physics_frame
	var z0 := car.global_position.z
	var f := 0
	car.brake_override = 1.0
	while car.linear_velocity.length() > 0.3 and f < 360:
		main._off_t = 0.0
		main._cp_t = 60.0
		await physics_frame
		f += 1
	car.brake_override = 0.0
	var dist := car.global_position.z - z0
	_check("braking 100-0 km/h", dist > 25.0 and dist < 45.0, "%.1f m in %.2f s" % [dist, f / 60.0])

func _reverse_test() -> void:
	car.global_position.z += 20.0
	car.linear_velocity = Vector3(0, 0, 10)
	car.throttle_override = -1.0
	var stopped_drive := true
	var saw_brake := false
	var reversed := false
	for i in 360:
		main._off_t = 0.0
		main._cp_t = 60.0
		await physics_frame
		if car.brake > 0.0:
			saw_brake = true
		if car.engine_force < 0.0 and (car.brake > 0.0 or car.gear != -1 or not car._rev_on):
			stopped_drive = false
		if car.linear_velocity.z < -0.5:
			reversed = car.gear == -1 and car.engine_force < 0.0
			break
	car.throttle_override = 0.0
	_check("REV brakes before applying reverse power", saw_brake and stopped_drive and reversed,
		"braked=%s synchronized=%s reversed=%s" % [saw_brake, stopped_drive, reversed])

# A drift car must slide while the button is held, hold that angle instead of spinning, and straighten on release.
func _drift_test() -> void:
	for kmh: float in [60.0, 90.0, 110.0]:
		car.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 1000.5, -3900))
		car.linear_velocity = Vector3.ZERO
		car.angular_velocity = Vector3.ZERO
		car.steer_override = 0.0
		await _frames(60)
		car.global_position.z += 20.0 # a jump, so the kick guard accepts the new speed
		car.linear_velocity = Vector3(0, 0, kmh / 3.6)
		car.throttle_override = 1.0
		await _frames(15)
		car.steer_override = 1.0
		var most := 0.0
		for f in 180:
			main._off_t = 0.0
			main._cp_t = 60.0
			await physics_frame
			most = maxf(most, _slide_deg())
		car.steer_override = 0.0
		await _frames(60)
		var left := _slide_deg()
		_check("drift from %.0f km/h holds and recovers" % kmh, most > 12.0 and most < 45.0 and left < 5.0, "slide %.0f deg, %.1f deg 1 s after release, %.0f km/h" % [most, left, car.linear_velocity.length() * 3.6])
	car.throttle_override = 0.0

func _slide_deg() -> float:
	return rad_to_deg(car.global_transform.basis.z.angle_to(car.linear_velocity))

# Longest straight-ish stretch of the track, so acceleration and braking are measured on flat asphalt.
func _straight_start() -> int:
	var n: int = main._trk.size()
	var best := 0
	var best_len := 0
	var i := 0
	while i < n:
		var j := i
		while j < i + n and absf(main._tangent(i % n).angle_to(main._tangent(j % n))) < 0.06:
			j += 1
		if j - i > best_len:
			best_len = j - i
			best = i
		i = maxi(j, i + 1)
	return best

func _straight_line_tests() -> void:
	var s := _straight_start()
	await _reset(s, 0.0)
	# 0-100 and 0-200 km/h
	car.throttle_override = 1.0
	var t := 0.0
	var t100 := -1.0
	var t200 := -1.0
	var max_drop := 0.0
	var prev := 0.0
	while t < 16.0:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		var kmh := car.linear_velocity.length() * 3.6
		if t100 < 0.0 and kmh >= 100.0: t100 = t
		if t200 < 0.0 and kmh >= 200.0: t200 = t
		max_drop = maxf(max_drop, prev - kmh)
		prev = kmh
		var off: float = absf(main._radial_off(car.global_position))
		if off > 5.0 or kmh >= 240.0:
			break
	var top_kmh := car.linear_velocity.length() * 3.6
	_check("0-100 km/h", t100 > 2.0 and t100 < 5.0, "%.2f s" % t100)
	_check("0-200 km/h", t200 < 0.0 or t200 < 12.0, "%.2f s" % t200 if t200 > 0.0 else "straight too short")
	_check("no sudden speed loss while accelerating", max_drop < 3.0, "worst drop in one tick %.2f km/h" % max_drop)
	# braking on the road: straight, no spin (_brake_test() measures the distance)
	await _reset(s, 100.0 / 3.6)
	car.brake_override = 1.0
	var p0 := car.global_position
	var v0 := car.linear_velocity.length() * 3.6
	var h0 := Vector2(car.global_transform.basis.z.x, car.global_transform.basis.z.z) # not the road's: the drop in _reset may land a little askew
	var bt := 0.0
	var min_skid := 1.0
	while car.linear_velocity.length() > 0.3 and bt < 6.0:
		await physics_frame
		bt += 1.0 / Engine.physics_ticks_per_second
		for w in car.rear_wheels:
			min_skid = minf(min_skid, w.get_skidinfo())
	var dist := car.global_position.distance_to(p0)
	var heading_err: float = rad_to_deg(absf(Vector2(car.global_transform.basis.z.x, car.global_transform.basis.z.z).angle_to(h0)))
	_check("brakes keep the car straight", heading_err < 4.0 and bt < 6.0, "heading change %.1f deg, stopped from %.0f km/h in %.1f m" % [heading_err, v0, dist])
	car.brake_override = 0.0

# Touch buttons steer full left/right at once: a quick swerve at 140 km/h must not spin the car, and it must be
# possible to gather it up again on the road, still moving.
func _touch_swerve() -> void:
	var s := _straight_start()
	await _reset(s, 140.0 / 3.6)
	car.throttle_override = 0.5
	var max_yaw := 0.0
	var max_slip := 0.0
	var slip := 0.0
	var max_off := 0.0
	for phase in [[1.0, 15], [-1.0, 30], [1.0, 15], [0.0, 120]]:
		car.steer_override = phase[0]
		for k in phase[1]:
			if phase[0] == 0.0:
				_steer_to_road()
			await physics_frame
			max_off = maxf(max_off, absf(main._radial_off(car.global_position)))
			max_yaw = maxf(max_yaw, absf(car.angular_velocity.y))
			var v := car.linear_velocity
			if v.length() > 5.0:
				slip = rad_to_deg(absf(asin(clampf(v.normalized().dot(car.global_transform.basis.x), -1.0, 1.0))))
				max_slip = maxf(max_slip, slip)
	car.throttle_override = 0.0
	var kmh := car.linear_velocity.length() * 3.6
	_check("touch swerve at 140 km/h, no spin", max_slip < 12.0 and slip < 5.0 and car.global_transform.basis.y.y > 0.9 and kmh > 80.0 and max_off < 7.0, "max body slide %.1f deg, max yaw rate %.2f rad/s, max offset %.1f m, still %.0f km/h" % [max_slip, max_yaw, max_off, kmh])

# Steer at a point down the middle of the road.
func _steer_to_road() -> void:
	var n: int = main._trk.size()
	var p := car.global_position
	var look := clampf(car.linear_velocity.length() * 0.7, 9.0, 45.0)
	var target: Vector2 = main._trk[(int(main._nearest(p).x) + int(look / main._trk[0].distance_to(main._trk[1])) + 1) % n]
	var fwd := Vector2(car.global_transform.basis.z.x, car.global_transform.basis.z.z).normalized()
	var to := target - Vector2(p.x, p.z)
	var delta := atan(2.0 * 3.1 * sin(fwd.angle_to(to.normalized())) / to.length())
	car.steer_override = clampf(-delta / car.steer_lock, -1.0, 1.0) # angle_to is clockwise-positive in xz; + steer = left

# Pure-pursuit autopilot round the real road: full throttle, braking for bends from the curvature ahead.
func _autopilot(seconds: float) -> void:
	await _reset(2, 0.0)
	var points := _low_points()
	var road: TriangleMesh = (main.find_child("Road", true, false) as MeshInstance3D).mesh.generate_triangle_mesh() if main.open_world else null
	var low := INF
	var n: int = main._trk.size()
	var t := 0.0
	var max_off := 0.0
	var min_up := 1.0
	var max_kmh := 0.0
	var dist := 0.0
	var prev_p := car.global_position
	var shocks := 0
	var prev_v := car.linear_velocity
	var resp := 0
	var max_jolt := 0.0
	var spacing: float = main._trk[0].distance_to(main._trk[1])
	while t < seconds:
		var p := car.global_position
		var ni: Vector2 = main._nearest(p)
		var v := car.linear_velocity.length()
		_steer_to_road()
		# speed: the slowest corner within braking distance decides
		var horizon := v * v / (2.0 * 9.0) + 15.0
		var vmax := 90.0
		var j := 2
		while j * spacing < horizon + 30.0:
			var a: Vector2 = main._tangent((int(ni.x) + j) % n)
			var b2: Vector2 = main._tangent((int(ni.x) + j + 3) % n)
			var curv := absf(a.angle_to(b2)) / (3.0 * spacing)
			if curv > 0.0005:
				var vc := sqrt(1.05 * 9.8 / curv)
				var d := j * spacing
				vmax = minf(vmax, sqrt(vc * vc + 2.0 * 8.0 * maxf(d - 10.0, 0.0)))
			j += 1
		if v > vmax + 1.0:
			car.throttle_override = 0.0
			car.brake_override = clampf((v - vmax) / 6.0, 0.25, 1.0)
		else:
			car.brake_override = 0.0
			car.throttle_override = 1.0 if v < vmax - 1.0 else 0.3
		await physics_frame
		if main.open_world:
			low = minf(low, _clearance(points, road))
		t += 1.0 / Engine.physics_ticks_per_second
		var np := car.global_position
		if np.distance_to(prev_p) > 4.0:
			resp += 1 # respawned by the game
		else:
			dist += np.distance_to(prev_p)
		prev_p = np
		var nv := car.linear_velocity
		var dvh := Vector2(prev_v.x - nv.x, prev_v.z - nv.z).length() * Engine.physics_ticks_per_second
		max_jolt = maxf(max_jolt, absf(prev_v.y - nv.y) * Engine.physics_ticks_per_second)
		if dvh > 40.0 and np.distance_to(p) < 4.0:
			shocks += 1 # > 4 g in one tick: a crash or a physics kick
			print("        kick at %.2f s: %.1f m/s^2, %.0f km/h, offset %.2f m, dv=%s, rail=%s" % [t, (prev_v - nv).length() * Engine.physics_ticks_per_second, nv.length() * 3.6, main._radial_off(np), str(nv - prev_v), car.rail_contact])
		prev_v = nv
		max_off = maxf(max_off, absf(main._radial_off(np)))
		min_up = minf(min_up, car.global_transform.basis.y.dot(Vector3.UP))
		max_kmh = maxf(max_kmh, nv.length() * 3.6)
	car.throttle_override = 0.0
	car.steer_override = 0.0
	var road_half: float = main.ROAD_HALF
	if main.open_world:
		_check("body stays above the road", low > 0.0, "lowest point %.3f m over it" % low)
	_check("autopilot stays on the road", max_off < road_half + 1.0, "max offset %.2f m (road half-width %.1f)" % [max_off, road_half])
	_check("no crashes or physics kicks", shocks == 0 and resp == 0, "%d hard kicks, %d respawns" % [shocks, resp])
	print("        biggest vertical jolt %.0f m/s^2 (kerbs, road edges, crests)" % max_jolt)
	_check("stays upright", min_up > 0.9, "min upright %.3f" % min_up)
	print("        distance %.0f m in %.0f s, average %.0f km/h, top %.0f km/h" % [dist, seconds, dist / seconds * 3.6, max_kmh])

# Parked on the spawn with no input: must not creep or bounce.
func _rest_test() -> void:
	main._place_car_at_road_start()
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	await _frames(120)
	var p0 := car.global_position
	await _frames(180)
	var creep := car.global_position.distance_to(p0)
	_check("parked car stays still", creep < 0.05 and car.linear_velocity.length() < 0.05, "moved %.3f m in 3 s (%s)" % [creep, str(car.global_position - p0)])

# Houses must stop the car, and a car that sinks into the lake must be put back on the road.
func _world_edges_test() -> void:
	var town := main.find_child("Town", true, false) as MeshInstance3D
	var arr := town.mesh.surface_get_arrays(0) # surface 0 = walls
	var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var tried := 0
	var through := 0
	for t in range(0, ix.size(), 3):
		var n: Vector3 = arr[Mesh.ARRAY_NORMAL][ix[t]]
		if absf(n.y) > 0.1:
			continue
		var mid: Vector3 = (arr[Mesh.ARRAY_VERTEX][ix[t]] + arr[Mesh.ARRAY_VERTEX][ix[t + 1]] + arr[Mesh.ARRAY_VERTEX][ix[t + 2]]) / 3.0
		var q := PhysicsRayQueryParameters3D.create(mid + n * 0.5, mid - n * 0.5)
		tried += 1
		through += int(car.get_world_3d().direct_space_state.intersect_ray(q).is_empty())
	_check("houses are solid", tried > 100 and through == 0, "%d of %d wall faces let a ray through" % [through, tried])
	car.global_position = Vector3(-900, 39.0, 190)
	car.linear_velocity = Vector3.ZERO
	await _frames(90)
	_check("lake puts the car back on the road", absf(main._radial_off(car.global_position)) < 6.0, "offset %.1f m" % absf(main._radial_off(car.global_position)))

# The lowest visible body points (wheels left out) of the nose and the tail, in the body's space.
func _low_points() -> Array:
	var cells := {}
	for mi: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		var p: Node = mi
		while p != car and not p is VehicleWheel3D:
			p = p.get_parent()
		if p != car or not mi.visible or mi.mesh is QuadMesh:
			continue
		var x: Transform3D = car.body.global_transform.affine_inverse() * mi.global_transform
		for s in mi.mesh.get_surface_count():
			for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				var q := x * v
				var k := Vector2i(roundi(q.x * 4.0), roundi(q.z * 4.0))
				if absf(q.z) > 1.0 and (not cells.has(k) or cells[k].y > q.y):
					cells[k] = q
	var out := []
	for tail in [true, false]:
		var end: Array = cells.values().filter(func(q: Vector3) -> bool: return (q.z < 0.0) == tail)
		end.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.y < b.y)
		out.append_array(end.slice(0, 10))
	return out

func _clearance(points: Array, road: TriangleMesh) -> float:
	var low := INF
	for p: Vector3 in points:
		var g: Vector3 = car.body.global_transform * p
		var h := road.intersect_segment(g + Vector3.UP * 3.0, g + Vector3.DOWN * 3.0)
		if not h.is_empty():
			low = minf(low, g.y - h.position.y)
	return low
