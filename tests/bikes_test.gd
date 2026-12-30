extends SceneTree
const Car = preload("res://scripts/car.gd")
var ok := true
func _initialize():
	call_deferred("run")

func run():
	var road := Node3D.new() # car.gd reads the surface from this name
	road.name = "Road"
	root.add_child(road)
	var ground := StaticBody3D.new()
	var box := CollisionShape3D.new()
	box.shape = BoxShape3D.new()
	box.shape.size = Vector3(1000, 1, 4000)
	box.position.y = -0.5
	ground.add_child(box)
	road.add_child(ground)
	for i in Car.garage():
		var spec := Car.spec_of(i)
		if spec.style != "BIKE":
			continue
		var c = Car.new()
		c.tune = Car.Tuning.unpack(0)
		c.spec = spec
		c.position.y = 0.32
		root.add_child(c)
		for j in 100:
			await physics_frame
		c.throttle_override = 1.0
		for j in 200:
			await physics_frame
		var speed: float = c.linear_velocity.length() * 3.6
		c.throttle_override = 0
		c.steer_override = 0.55
		for j in 38:
			await physics_frame
		var bank: float = c.body.rotation.z
		var yaw: float = c.global_basis.z.x
		var upright: float = c.global_basis.y.y
		c.steer_override = 1.0 # full lock at speed: a mountain bend needs what the fast cars have (3.5 g); a bike once had 2.2 and hit the rail
		for j in 45:
			await physics_frame
		var turn: float = c.angular_velocity.y * c.linear_velocity.length() / 9.8
		c.steer_override = 0.0
		c.brake_override = 1.0
		for j in 240:
			await physics_frame
		var stop: float = c.linear_velocity.length()
		var good: bool = c.front_rotor != null and c.rear_rotor != null and c.rear_wheels.size() == 2 and speed > 70 and absf(bank) > 0.05 and bank * yaw < 0 and upright > 0.9 and turn > 2.8 and stop < 1
		var dash := preload("res://scripts/bike_cockpit.gd").new()
		c.body.add_child(dash)
		dash.setup(c)
		dash.update(0.1, 0.55, "3", 106.0, false, 15.0)
		var rider := c.body.find_child("Rider*", true, false) as MeshInstance3D
		var inside := dash._mirror_surface >= 0 and dash._speed == 106 and dash._gear == "3" and (rider.layers & 1) == 0
		dash.show_inside(false)
		good = good and inside and not dash.visible and (rider.layers & 1) == 1
		print("Cockpit ", spec.name, " mirror surface=", dash._mirror_surface, " instruments=", inside)
		print(spec.name," km/h=",speed," bank=",bank," yaw=",yaw," upright=",upright," turn g=",turn," stopped=",stop, " ok=",good)
		ok = ok and good
		c.queue_free()
		await process_frame
	print("PASS" if ok else "FAIL")
	quit(0 if ok else 1)
