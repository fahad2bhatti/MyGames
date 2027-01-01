extends "res://tests/pak_test.gd"
# Snow on the LONG DRIVE (scripts/winter.gd): where it lies, the storm that passes by itself, and how the cars slip.
#   godot --headless --fixed-fps 60 --path . --script res://tests/winter_test.gd -- storm
#   ... -- grip      (a 4x4 stops and climbs, a fast car slides; on dry asphalt nothing has changed)
#   ... -- bend      (in a bend on snow with the gas down)
#   ... -- shot <folder>   (pictures; needs a window)
const Long := preload("res://scripts/long.gd")
const Winter := preload("res://scripts/winter.gd")
const Car := preload("res://scripts/car.gd")

func _initialize() -> void:
	part = PackedStringArray([part[0] if part else "storm", "l35", part[1] if part.size() > 1 else ""])
	Long.long = true
	super()
	if part[0] == "grip" and part[2]:
		Car.set_pick(int(part[2]))

func _storm() -> void:
	var w: Node = main.weather
	var snow: Node3D = land.winter
	_check(Winter.lies(2300.0) == 0.0 and Winter.lies(2450.0) == 0.0 and Winter.lies(2900.0) == 1.0, "none below Naran, all of it from 2770 m on")
	w.apply("CLEAR")
	car.freeze = true
	var i := int(main._nearest(car.global_position).x)
	var most := 0.0
	var least := 1.0
	var jump := 0.0
	var long := 0
	var was: float = -1.0
	for s in 1441: # a whole day, second by second, over midnight
		main.hour = fposmod(s / 60.0, 24.0)
		var now: float = snow.storm_at(i)
		most = maxf(most, now)
		least = minf(least, now)
		jump = maxf(jump, absf(now - was) if was >= 0.0 else 0.0)
		long += int(now > 0.5)
		was = now
	_check(most > 0.99 and least == 0.0 and jump < 0.16, "storms come and go without a jump (%.2f), %d s of 1440" % [jump, long])
	for want: float in [0.0, 1.0]:
		for s in 1440:
			main.hour = s / 60.0
			if snow.storm_at(i) == want:
				break
		for f in 5:
			await process_frame
		_check((w._snow.visible and w._want.fog_density > 0.008 and main.sfx.storm > 0.9) if want else (not w._snow.visible and w._want.fog_density < 0.001 and main.sfx.storm == 0.0), "storm %.0f: fog %.4f, flakes %s, wind %.1f" % [want, w._want.fog_density, w._snow.visible, main.sfx.storm])
	w.dust(0.5, "BLIZZARD")
	w.dust(0.005, "BLIZZARD")
	_check(w._look.is_empty() or w._look.has("sun"), "a breath of it leaves no half of a sky")
	for s in 1440: # its front is seen before it is here
		main.hour = s / 60.0
		if absf(Winter.CELL - snow._into(land._shift + i * land.STEP) - 1200.0) < 30.0:
			break
	for f in 3:
		await process_frame
	_check(snow._wall.visible and absf(snow._wall.global_position.distance_to(car.global_position)) > 300.0, "the front stands %.0f m away" % snow._wall.global_position.distance_to(car.global_position))

# From 60 km/h to a stop, on snow and on the same road without it.
func _stop(snowy: bool) -> float:
	var i := _flat()
	var at: Array = land._lane(i, 1.0)
	main._set_car(at[0], at[1], 60.0 / 3.6, at[2])
	land.winter.set_process(snowy)
	for f in 20:
		if not snowy:
			car.snow = 0.0
		await physics_frame
	var from := car.global_position
	var v := car.linear_velocity.length() * 3.6
	car.brake_override = 1.0
	for f in 900:
		if not snowy:
			car.snow = 0.0
		await physics_frame
		if car.linear_velocity.length() < 0.5:
			break
	car.brake_override = 0.0
	return from.distance_to(car.global_position) * pow(60.0 / v, 2.0)

func _flat() -> int: # a straight, level piece
	var best := 200
	var least := INF
	for i in range(100, land.half.size() - 200, 10):
		var a: Vector3 = land.on(i + 20, 0.0) - land.on(i, 0.0)
		var b: Vector3 = land.on(i + 40, 0.0) - land.on(i + 20, 0.0)
		var bad := a.angle_to(b) * 4.0 + absf(a.y + b.y) / 120.0
		if bad < least:
			least = bad
			best = i
	return best

func _grip() -> void:
	main.hour = 10.0
	var dry := await _stop(false)
	var snowy := await _stop(true)
	var rough: bool = car.spec.grass_grip >= 0.8
	print("  %s: 60-0 km/h in %.1f m dry, %.1f m on snow" % [car.spec.name, dry, snowy])
	_check(snowy < dry * (1.6 if rough else 3.5) and snowy > dry * (0.98 if rough else 1.05), "a 4x4 stops nearly as ever" if rough else "a fast car takes longer, but stops")
	# up the steepest piece from a standstill
	var steep := 100
	var most := 0.0
	for i in range(100, land.half.size() - 100, 5):
		var up: float = (main._trk_y[i + 20] - main._trk_y[i]) / (20.0 * land.STEP)
		if up > most:
			most = up
			steep = i
	var at: Array = land._lane(steep, 1.0)
	main._set_car(at[0], at[1], 0.0, at[2])
	for f in 30:
		await physics_frame
	var from := int(main._nearest(car.global_position).x)
	car.throttle_override = 1.0
	for f in 480:
		var to: Vector3 = car.global_transform.affine_inverse() * land.on(int(main._nearest(car.global_position).x) + 6, -land.half[steep] * 0.5)
		car.steer_override = clampf(atan2(to.x, to.z) * 1.5, -1.0, 1.0)
		car.throttle_override = 1.0 if car.linear_velocity.length() < 14.0 else 0.0
		await physics_frame
	car.throttle_override = 0.0
	car.steer_override = 0.0
	var gone := (int(main._nearest(car.global_position).x) - from) * 3
	_check(gone > 40 and car.global_basis.y.y > 0.8 and not land.lost(car.global_position), "up %.0f %% from a standstill on snow: %d m in 8 s" % [most * 100.0, gone])

func _shot() -> void:
	main._hud.visible = false
	main.weather.apply("CLEAR")
	var snow: Node3D = land.winter
	var at: Array = land._lane(_flat(), 1.0)
	main._set_car(at[0], at[1], 0.0, at[2])
	main._cam_ready = false
	var i := int(main._nearest(car.global_position).x)
	for want: Array in [["clear", -1.0], ["front", 1100.0], ["near", 350.0], ["storm", CELL_IN]]:
		for s in 1440:
			main.hour = s / 60.0
			var into: float = snow._into(land._shift + i * land.STEP)
			if want[0] == "clear" and into > 4000.0 and into < 7000.0 or want[0] == "storm" and absf(into - want[1]) < 30.0 or want[0] in ["front", "near"] and absf(Winter.CELL - into - want[1]) < 30.0:
				break
		var keep: float = main.hour
		for f in 50:
			if paused: # the window has lost the focus
				main._set_paused(false)
			main._hud.visible = false
			main.hour = keep
			await process_frame
		root.get_texture().get_image().save_png(part[2].path_join("winter_%s.png" % want[0]))
const CELL_IN := 1200.0

# In a bend on snow with the gas down, as the buttons are used: how well it holds, and that it does not spin.
func _bend() -> void:
	var field := Node3D.new()
	field.name = "RoadField"
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(4000, 4, 4000)
	body.add_child(cs)
	field.add_child(body)
	root.add_child(field)
	field.position = Vector3(0, 2000, 0)
	main.free()
	for n: int in [0, 9, 10, 11, 13, 21]:
		Car.set_pick(n)
		car = Car.new()
		car.spec = Car.real(car.spec)
		root.add_child(car)
		var told := []
		var least := INF
		var slide := 0.0
		for run: Array in [[60.0, 0.0], [60.0, 1.0], [90.0, 0.0], [90.0, 1.0]]:
			car.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 2002.5, 0))
			car.angular_velocity = Vector3.ZERO
			car.linear_velocity = Vector3(0, 0, run[0] / 3.6)
			var g := 0.0
			for k in 160:
				car.snow = 1.0
				car.throttle_override = 0.2 if k < 60 else run[1]
				car.steer_override = 1.0 if k > 60 else 0.0001
				var was := Vector2(car.linear_velocity.x, car.linear_velocity.z)
				await physics_frame
				var now := Vector2(car.linear_velocity.x, car.linear_velocity.z)
				if k > 100:
					g += absf(was.angle_to(now)) * now.length() * 60.0 / 9.8 / 59.0
					slide = maxf(slide, rad_to_deg(car.global_basis.z.angle_to(car.linear_velocity)))
			told.append("%.2f" % g)
			least = minf(least, g)
		_check(least > 0.5 and slide < 30.0, "%s: %s g at 60 and 90 km/h without and with gas, slides %.0f deg" % [car.spec.name, told, slide])
		car.free()
