extends SceneTree
# Every car, as it comes and with all upgrades, flat out along the highway both ways, must stay on its wheels: once the springs were flat the
# floor dragged on the road and threw the car into the air.
#   godot --headless --fixed-fps 60 --path . --script res://tests/highway_test.gd [-- car car ...]
const Tuning := preload("res://scripts/tuning.gd")
const ALL := {engine = 3, brakes = 3, paint = 0, spoiler = 3, rims = 3, kit = 2}
var ok := true

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", "open")
	cfg.save("user://map.cfg")
	var cars := Array(OS.get_cmdline_user_args()).map(func(a: String) -> int: return int(a))
	var Car: GDScript = load("res://scripts/car.gd")
	for i: int in (cars if cars else Car.garage()):
		if not cars and i in [1, 2]: # the same car as 0 in other colours
			continue
		Car.set_pick(i)
		for level: int in [0, 1]:
			for part: String in ALL:
				Tuning.fit(i, part, ALL[part] * level)
			var main: Node = load("res://scenes/main.tscn").instantiate()
			root.add_child(main)
			await process_frame
			main.story.free()
			paused = false
			main.roam = true
			main._restart()
			for way: float in [1.0, -1.0]:
				await _drive(main, way, level)
			main.free()
	print("PASS" if ok else "FAIL")
	quit()

func _drive(main: Node, way: float, level: int) -> void:
	var car: VehicleBody3D = main.car
	var city: Node = main.city
	var l: Object = city.links[0]
	var side := -5.0 * way
	var s: float = 60.0 if way > 0.0 else l.length - 60.0
	var d: Vector2 = city.dir_at(l, s) * way
	var dir := Vector3(d.x, 0, d.y)
	car.global_transform = Transform3D(Basis.looking_at(-dir), city.point(l, s, side) + Vector3.UP * 0.6)
	car.linear_velocity = dir * (45.0 if car.spec.top_kmh < 360.0 else 0.91 * car.spec.top_kmh / 3.6) # the highway is too short for the fastest to get there from 160 km/h
	car.angular_velocity = Vector3.ZERO
	car._prev_h = car.linear_velocity
	car._prev_p = car.global_position
	var top := 0.0
	var air := 0
	var worst := 0
	var drag := 0
	for f in 60 * 60:
		await physics_frame
		s = city.along(l, Vector2(car.global_position.x, car.global_position.z)).x
		if s < 40.0 or s > l.length - 40.0:
			break
		var speed := car.linear_velocity.length()
		var to: Vector3 = car.global_transform.affine_inverse() * city.point(l, clampf(s + way * maxf(12.0, speed * 0.35), 5.0, l.length - 5.0), side)
		car.throttle_override = 1.0
		car.steer_override = clampf(atan2(to.x, to.z) * 5.6 / maxf(to.length(), 1.0) / maxf(car.steer_lock, 0.001), -1.0, 1.0)
		top = maxf(top, speed * 3.6)
		if f < 40: # dropped onto the road
			continue
		air = 0 if car._hub_y.keys().any(func(w: VehicleWheel3D) -> bool: return w.is_in_contact()) else air + 1
		worst = maxi(worst, air)
		drag += int(PhysicsServer3D.body_get_direct_state(car.get_rid()).get_contact_count() > 0)
	var through: bool = s < 40.0 or s > l.length - 40.0
	var good: bool = through and worst <= 6 and drag <= 12 and top > 0.9 * car.spec.top_kmh
	ok = ok and good
	print("  %s %s, %s, %s: %d km/h, longest hop %.2f s, floor on the road %.2f s%s" % ["ok  " if good else "FAIL", car.spec.name, "upgraded" if level else "stock", "north" if way > 0.0 else "south", top, worst / 60.0, drag / 60.0, "" if through else ", did not get through"])
