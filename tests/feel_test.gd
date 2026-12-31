extends SceneTree
# The feel of the car (feel.gd): the nose dives on the brakes, the tail squats on the gas, it rocks and comes to rest, a gear
# knocks, the tyres sing before they let go, the phone shakes only if the player wants it, and no car's body touches the road.
#   godot --headless --fixed-fps 60 --path . --script res://tests/feel_test.gd [-- numbers]
const Car := preload("res://scripts/car.gd")
const Feel := preload("res://scripts/feel.gd")
const Settings := preload("res://scripts/settings.gd")

var ok := true

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var ground := StaticBody3D.new()
	ground.name = "RoadTest" # car.gd reads the grip from the parent's name
	var floor_body := StaticBody3D.new()
	var plane := CollisionShape3D.new()
	plane.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(plane)
	ground.add_child(floor_body)
	root.add_child(ground)
	for i: int in Car.garage():
		if OS.get_cmdline_user_args().is_empty() or OS.get_cmdline_user_args()[0] == "numbers" or str(i) in OS.get_cmdline_user_args():
			await _drive(i)
	_check(Settings.vibration(), "vibration is on until the player turns it off")
	Settings._vibration = false
	Feel.felt = 0.0
	Feel._until = 0
	Feel.buzz(30, 1.0)
	_check(Feel.felt == 0.0, "turned off, nothing shakes")
	print("PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _drive(i: int) -> void:
	var car: VehicleBody3D = Car.new()
	car.tune = Car.Tuning.unpack(0)
	car.spec = Car.spec_of(i)
	root.add_child(car)
	car.global_position = Vector3(0, 0.6, 0)
	for k in 90:
		await physics_frame
	var spots := {} # the lowest points of the drawn body, without its wheels, one in every 10 cm
	for mi: MeshInstance3D in car.body.find_children("*", "MeshInstance3D", true, false):
		if mi.is_visible_in_tree() and not (car.front_rotor and (car.front_rotor.is_ancestor_of(mi) or car.rear_rotor.is_ancestor_of(mi) or mi in [car.front_rotor, car.rear_rotor])):
			var to: Transform3D = car.body.global_transform.affine_inverse() * mi.global_transform
			for s in mi.mesh.get_surface_count():
				for p: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
					var q := to * p
					var cell := Vector2i(roundi(q.x * 10.0), roundi(q.z * 10.0))
					if q.y < spots.get(cell, Vector3(0, 0.45, 0)).y:
						spots[cell] = q
	var clear := func() -> float:
		var low := INF
		var t: Transform3D = car.body.global_transform
		for p: Vector3 in spots.values():
			low = minf(low, (t * p).y)
		return low
	var rest: float = clear.call()
	var still: float = car.feel.pose.length()
	var dip := 0.0
	var low := INF
	car.throttle_override = 1.0
	for k in 240:
		await physics_frame
		dip = minf(dip, car.feel.pose.x)
		low = minf(low, clear.call())
	var before: float = car.feel._pose_v.x
	car.feel.shift()
	var knock: float = car.feel._pose_v.x - before
	car.steer_override = 1.0
	var sing := 0.0
	for k in 15:
		await physics_frame
	var tap: float = car.feel.strain
	for k in 60:
		await physics_frame
		sing = maxf(sing, car.feel.strain)
	car.steer_override = 0.0
	for k in 60:
		await physics_frame
	car.throttle_override = 0.0
	car.brake_override = 1.0
	var dive := 0.0
	var stop := 0
	while car.linear_velocity.length() > 0.3 and stop < 600:
		await physics_frame
		stop += 1
		dive = maxf(dive, car.feel.pose.x)
		low = minf(low, clear.call())
	var back := 0.0
	for k in 40:
		await physics_frame
		back = minf(back, car.feel.pose.x)
	for k in 200:
		await physics_frame
	var name: String = car.spec.name
	if "numbers" in OS.get_cmdline_user_args():
		print("       %s: dive %.2f squat %.2f back %.2f deg, tap %.2f held %.2f, lowest %.3f m (standing %.3f)" % [name, rad_to_deg(dive), rad_to_deg(dip), rad_to_deg(back), tap, sing, low, rest])
	_check(dive > deg_to_rad(0.4) and dip < deg_to_rad(-0.2) and back < 0.0 and knock > 0.0, "%s: down %.1f deg on the brakes, %.1f on the gas, and it rocks back" % [name, rad_to_deg(dive), rad_to_deg(-dip)])
	_check(tap < 0.75 and sing > 0.6, "%s: the tyres sing in a long hard bend (%.2f), less at a tap (%.2f)" % [name, sing, tap])
	_check(absf(car.feel.pose.x) < 0.001 and still < 0.02, "%s: at rest it stands still" % name)
	_check(low > 0.0 or low > rest - 0.02, "%s: nothing touches the road, %.0f mm left of %.0f" % [name, low * 1000.0, rest * 1000.0])
	car.free()
