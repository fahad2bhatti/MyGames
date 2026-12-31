extends SceneTree
# Let go of the steering on full gas and the car drives straight on and stands level: every car, stock and with the last engine,
# with the ordinary steering and with LONG DRIVE's. Its lean once took the grip off one side, and so it went on turning for ever.
# And traction control: with it on, MUSCLE GT slides less in a held bend on full gas.
#   godot --headless --fixed-fps 60 --path . --script res://tests/straight_test.gd [-- numbers]
const Car := preload("res://scripts/car.gd")
const Settings := preload("res://scripts/settings.gd")
const KMH := [60.0, 120.0, 200.0, 260.0]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var ground := Node3D.new()
	ground.name = "RoadTest" # car.gd reads the grip from the parent's name
	var floor_body := StaticBody3D.new()
	var plane := CollisionShape3D.new()
	plane.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(plane)
	ground.add_child(floor_body)
	root.add_child(ground)
	var ok := true
	for long: bool in [false, true]:
		for stage: int in [0, 3]:
			var cars := [] # [car, km/h], all at once
			for i: int in Car.garage():
				for kmh: float in KMH:
					var car: VehicleBody3D = Car.new()
					car.tune = Car.Tuning.unpack(stage)
					car.spec = Car.Tuning.tuned(Car.spec_of(i), car.tune)
					if long:
						car.spec = Car.real(car.spec)
					if kmh > car.spec.top_kmh:
						car.free()
						continue
					car.collision_layer = 0 # they drive through each other
					root.add_child(car)
					car.global_position = Vector3(cars.size() * 6.0, 0.6, 0)
					cars.append([car, kmh])
			for k in 40:
				await physics_frame
			for c: Array in cars:
				c[0].linear_velocity = Vector3(0, 0, c[1] / 3.6)
				c[0]._prev_h = c[0].linear_velocity
				c[0].throttle_override = 1.0
			for k in 30:
				await physics_frame
			for c: Array in cars:
				c[0].steer_override = 1.0
			for k in 90:
				await physics_frame
			for c: Array in cars:
				c.append(c[0].angular_velocity.y)
				c[0].steer_override = 0.0
			for k in 60:
				await physics_frame
			for c: Array in cars:
				c.append(c[0].global_basis.z)
			for k in 120:
				await physics_frame
			var bad := ""
			for c: Array in cars:
				var car: VehicleBody3D = c[0]
				var on := rad_to_deg((c[3] as Vector3).signed_angle_to(car.global_basis.z, Vector3.UP))
				var lean := rad_to_deg(asin(car.global_basis.x.y))
				var what := "%s %.0f km/h: %.2f rad/s in the bend, then %.1f deg more in 2 s, leaning %.1f" % [car.spec.name, c[1], c[2], on, lean]
				if OS.get_cmdline_user_args().has("numbers"):
					print("       ", what)
				if absf(on) > 1.0 or absf(lean) > 0.3 or c[2] < 0.1:
					bad += "\n       " + what
				car.free()
			print("  %s %d cars, engine stage %d, %s%s" % ["ok  " if bad == "" else "FAIL", cars.size(), stage, "LONG DRIVE" if long else "elsewhere", bad])
			ok = ok and bad == ""
	var slid := []
	for on: bool in [false, true]:
		Settings._traction = on
		var car: VehicleBody3D = Car.new()
		car.tune = Car.Tuning.unpack(0)
		car.spec = Car.spec_of(6)
		root.add_child(car)
		car.global_position = Vector3(0, 0.6, 0)
		for k in 40:
			await physics_frame
		car.linear_velocity = Vector3(0, 0, 25)
		car._prev_h = car.linear_velocity
		car.throttle_override = 1.0
		car.steer_override = 1.0
		var most := 0.0
		for k in 150:
			await physics_frame
			most = maxf(most, rad_to_deg(car.global_basis.z.angle_to(car.linear_velocity)))
		slid.append(most)
		slid.append(car.angular_velocity.y * car.linear_velocity.length() / 9.8)
		car.free()
	var better: bool = slid[2] < slid[0] * 0.7 and slid[3] >= slid[1] * 0.98
	print("  %s MUSCLE GT in a bend on full gas slides %.1f deg at %.2f g, with traction control %.1f deg at %.2f g" % (["ok  " if better else "FAIL"] + slid))
	ok = ok and better
	print("PASS" if ok else "FAIL")
	quit(0 if ok else 1)
