extends SceneTree
# The inside of a car and its switches: wheel, hands, pedals, windows, rain, night, sound, engine, cruise control, the driver's head, the buttons' places.
#   godot --headless --fixed-fps 60 --path . --script res://tests/cockpit_test.gd [-- cars]
# "cars": the cabin, the meters, the gear lever and the wipers of each car; without it the switches, tried in SHAHEEN.

const SHAHEEN := 9
var ok := true
var main: Node
var car: VehicleBody3D

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _secs(s: float) -> void:
	for i in roundi(s * 60.0):
		await physics_frame

func _load(pick: int, size := Vector2i(1200, 540)) -> void:
	load("res://scripts/car.gd").set_pick(pick) # the garage does it before the old scene ends too
	if main:
		main.queue_free()
		await _frames(2)
	root.size = size
	DisplayServer.window_set_size(size)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	if main.story:
		main.story.queue_free()
		main.story = null
	paused = false
	main._hud.visible = true
	car = main.car

func _button(text: String) -> Button:
	for b: Button in main._hud.find_children("*", "Button", true, false):
		if b.text.begins_with(text):
			return b
	return null

func _touch(at: Vector2, finger: int, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.position = at
	e.index = finger
	e.pressed = down
	Input.parse_input_event(e)
	await _frames(2)

func _drag(at: Vector2, by: Vector2, finger: int) -> void:
	var e := InputEventScreenDrag.new()
	e.position = at
	e.relative = by
	e.index = finger
	Input.parse_input_event(e)
	await _frames(2)

func _views() -> Array: # what the CAM button goes through
	var seen := []
	for i in 5:
		seen.append(main.CAM_MODES[main.cam_mode])
		main._hud.get_children().filter(func(c): return c is Button and c.text == main.CAM_MODES[main.cam_mode])[0].pressed.emit()
		if main.CAM_MODES[main.cam_mode] in seen:
			break
	return seen

func _run() -> void:
	var cfg := ConfigFile.new()
	var cars := "cars" in OS.get_cmdline_user_args()
	cfg.set_value("map", "name", "circuit" if cars else "open")
	cfg.save("user://map.cfg")
	if cars:
		await _every_car()
		print("PASS" if ok else "FAIL")
		quit()
		return
	await _load(SHAHEEN)
	_check(_views() == ["CHASE", "HIGH", "HOOD", "INSIDE"], "SHAHEEN has one")
	car.frozen = false
	main.cam_mode = 3
	main._show_inside(true)
	var pit: Node3D = main.cockpit
	var seen := func(n: MeshInstance3D) -> bool: return n.visible and n.layers & main.cam.cull_mask != 0
	main.city.light.turn(true) # at night it adds a layer to every part of the car
	_check(pit._hidden.size() > 5 and not pit._hidden.any(seen) and seen.call(pit._wheel), "the car's own cabin is out of the way inside, at night too")
	_check(pit._hidden.all(func(n): return n.visible and n.layers & 0xFFFFF), "...but a police camera sees the whole car")
	await _wheel_and_pedals(pit)
	await _windows(pit)
	await _switches(pit)
	await _outside(pit)
	await _head(pit)
	await _engine()
	await _cruise()
	main._show_inside(false)
	main.cam_mode = 0
	await _secs(0.5)
	_check(not AudioServer.is_bus_effect_enabled(AudioServer.get_bus_index(&"ENGINE"), 0) and AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"WORLD")) == 0.0, "outside nothing is muffled")
	_check(pit._hidden.all(seen) and not pit.visible, "and back outside")
	await _swipe()
	await _places()
	print("PASS" if ok else "FAIL")
	quit()

func _every_car() -> void: # a cabin of its own, with instruments that tell the truth
	var Car := load("res://scripts/car.gd")
	var designs := {}
	var cars: Array = Car.garage().filter(func(i): return Car.spec_of(i).style != "BIKE") # those have bikes_test.gd
	for i: int in cars:
		await _load(i)
		var bad := []
		main.km = 1234.56
		main.cam_mode = 3
		main._show_inside(true)
		var pit: Node3D = main.cockpit
		for k in 4: # the display goes on with the engine
			pit.update(0.5, 0.4, "4", 100.0, false, main.km)
		designs[pit.path(car.spec)] = true
		var eye := Vector3(0, car.spec.eye.x, car.spec.eye.y)
		for n: MeshInstance3D in car.body.find_children("*", "MeshInstance3D", true, false):
			var to: Transform3D = n.global_transform.affine_inverse() * car.body.global_transform
			if n.mesh and not pit.is_ancestor_of(n) and n.mesh.generate_triangle_mesh().intersect_ray(to * eye, to.basis * Vector3.UP):
				bad.append("the bonnet camera is under " + n.name)
		if pit.told.has("g"):
			if absf(pit._dial.get_shader_parameter("kmh") * pit.told.top - 100.0) > 0.1:
				bad.append("the needle does not show 100 km/h")
			if pit.told.top < car.spec.top_kmh * Car.Tuning.TOP[-1]:
				bad.append("faster than its scale")
		elif pit._text.speed.text != "100":
			bad.append("speed " + pit._text.speed.text)
		if pit._text.odo.text != "01234.6 km" or not pit._text.odo.visible:
			bad.append("odometer " + pit._text.odo.text)
		if pit._panes.size() != (0 if pit.told.open else 2):
			bad.append("%d windows" % pit._panes.size())
		if _speed_hidden(pit):
			bad.append("the wheel hides the speed")
		bad += _gears(pit)
		bad += _full_lock(pit)
		pit.weather(1.0, Color.GRAY, true)
		pit.update(1.0, 0.4, "4", 100.0, false, main.km)
		var glass: Node3D = pit.find_child("Glass_Front", true, false)
		if pit._wipers.size() != (0 if pit.told.open else 2) or (glass != null and glass.visible) == pit.told.open:
			bad.append("rain on the windscreen")
		await _frames(2)
		main._more_btn.button_pressed = true
		await _frames(2)
		if main._window_btn.visible == pit.told.open:
			bad.append("WINDOW button")
		for mi: MeshInstance3D in pit.find_children("Shell*", "MeshInstance3D", true, false):
			for s in mi.mesh.get_surface_count():
				if not pit._hidden.any(func(n): return range(n.mesh.get_surface_count()).any(func(k): return n.get_active_material(k) == mi.get_active_material(s))):
					bad.append("body in another paint")
		_check(pit._hidden.size() > 0 and bad.is_empty(), "%s: %s" % [car.spec.name, bad if bad else "a cabin, meters, %s" % ("a lever" if pit._lever else "paddles")])
	_check(designs.size() == cars.size() - 2, "%d designs: only the three F1 cars share one" % designs.size())
	await _odometer()

func _speed_hidden(pit: Node3D) -> bool: # from the driver's eye, with the wheel straight: the speed panel over the road is off in here
	var at: MeshInstance3D = pit.find_child("Screen_Cluster", true, false)
	var h := at.get_aabb().size.y
	var points: Array[Vector3] = []
	if pit._text.has("speed"):
		var l: Label3D = pit._text.speed
		var box := l.get_aabb()
		for k in 9:
			points.append(l.global_transform * (box.position + box.size * Vector3(k % 3 * 0.5, (k / 3) * 0.3 + 0.2, 0.5)))
	else:
		var dial: Array = pit.told.g.filter(func(g: Array) -> bool: return g[3] == 1)[0] # right, up, radius
		for v: Vector2 in [Vector2.ZERO, Vector2(-0.6, 0), Vector2(0.6, 0), Vector2(0, 0.6)]:
			points.append(at.global_transform * (at.get_aabb().get_center() + Vector3(dial[0] + v.x * dial[2], dial[1] + v.y * dial[2], 0) * h))
	var from: Vector3 = car.global_transform * car.body.transform * pit.eye
	var wheel: MeshInstance3D = pit._wheel
	var to := wheel.global_transform.affine_inverse()
	var rim := wheel.mesh.generate_triangle_mesh()
	return points.any(func(p: Vector3) -> bool: return not rim.intersect_segment(to * from, to * (p + (from - p).normalized() * 0.01)).is_empty())

func _gears(pit: Node3D) -> Array: # 5th and reverse: a paddle or a lever moves, and no lever without the hand on it
	var bad := []
	var moved := 0.0
	for gear: String in ["5", "R"]:
		var parts: Array = pit._paddles + ([pit._lever] if pit._lever else [])
		var before := parts.map(func(n): return n.basis)
		var hand := INF
		for k in 14:
			pit.update(0.05, 0.4, gear, 130.0, false, main.km)
			var far: float = pit._hands[0].position.distance_to(pit._lever.transform * pit._at(pit.told.lever.grip)) if pit._lever else INF
			for i in parts.size():
				var turn := rad_to_deg((parts[i].basis * before[i].inverse()).get_rotation_quaternion().get_angle())
				moved = maxf(moved, turn)
				if parts[i] == pit._lever and turn > 1.0:
					hand = minf(hand, far)
		if hand != INF and hand > 0.02:
			bad.append("in %s the lever moves by itself" % gear)
		if absf(pit._hands[0].position.distance_to(pit._wheel.position) - pit.told.rim) > 0.005:
			bad.append("the hand does not come back to the wheel")
	if moved < 5.0:
		bad.append("nothing moves for a gear")
	return bad

func _full_lock(pit: Node3D) -> Array: # a round wheel slides through the hands before an arm hides the meters, any other stays in them
	var held: Vector3 = pit._wheel.basis.inverse() * (pit._hands[1].position - pit._wheel.position)
	car.steering = car.steer_lock
	for k in 40:
		pit.update(0.05, 0.4, "4", 100.0, false, main.km)
	var hand: Vector3 = pit._hands[1].position - pit._wheel.position
	var slid := rad_to_deg((pit._wheel.basis.inverse() * hand).angle_to(held))
	var up := rad_to_deg(atan2(hand.y, -hand.x))
	car.steering = 0.0
	if pit.told.get("yoke", false):
		return [] if slid < 0.5 and pit._turn <= pit.YOKE + 0.01 else ["the hand slides %.0f deg on a wheel that is not round" % slid]
	return [] if up < 65.0 else ["the arm is over the meters"]

func _odometer() -> void:
	main._put_car(200, -3.0, 0.0, 30.0)
	car.throttle_override = 0.0
	var from: float = main.km
	var last := car.global_position
	var way := 0.0
	for i in 60:
		await physics_frame
		way += car.global_position.distance_to(last)
		last = car.global_position
	_check(way > 20.0 and absf((main.km - from) * 1000.0 - way) < 1.5, "the odometer counts %.1f m on a way of %.1f m" % [(main.km - from) * 1000.0, way])
	main._set_paused(true)
	paused = false
	var pick: int = load("res://scripts/car.gd").pick()
	var stood: float = main.km
	await _load(pick)
	_check(absf(main.km - stood) < 0.01, "...and still knows it the next time (%.2f km)" % main.km)
	main.km = 777.0
	await _load(0)
	_check(load("res://scripts/tuning.gd").km(pick) == 777.0 and absf(main.km - 1234.56) < 0.1, "...each car its own (%.1f and %.1f km)" % [load("res://scripts/tuning.gd").km(pick), main.km])

func _wheel_and_pedals(pit: Node3D) -> void:
	var turned := func() -> float: return pit._turn
	for side: float in [1.0, -1.0]:
		car.steer_override = side
		await _secs(0.7)
		var hand: Vector3 = pit._hands[1].position - pit._wheel.position
		_check(turned.call() * side > 0.9 and absf(hand.length() - pit.told.rim) < 0.002 and hand.y * side > 0.05, "...the hands go with it: the right one %s by %.0f cm" % ["up" if side > 0 else "down", absf(hand.y) * 100.0])
		_check(turned.call() * side > 0.9, "steering %s turns the wheel %.0f deg" % ["left" if side > 0 else "right", rad_to_deg(turned.call())])
		var up: Vector3 = (pit._rest[pit._wheel].basis.inverse() * pit._wheel.basis) * Vector3.BACK
		_check(absf(Vector3.BACK.signed_angle_to(up, Vector3.UP) - wrapf(turned.call(), -PI, PI)) < 0.01, "...and the node really turns round its column")
	car.steer_override = 0.0
	await _secs(1.0)
	_check(absf(turned.call()) < 0.02, "let go, it comes back to the middle")
	var pad := func(p: Node3D) -> float: # how far the pad is towards the front of the car
		var box: AABB = (p as MeshInstance3D).get_aabb()
		var end := box.get_center() * 2.0
		return (p.transform * end).z
	for k: Array in [["throttle_override", pit._gas, "gas"], ["brake_override", pit._brake, "brake"]]:
		var before: float = pad.call(k[1])
		var other: Node3D = pit._brake if k[1] == pit._gas else pit._gas
		var still: float = pad.call(other)
		car.set(k[0], 1.0)
		await _secs(0.4)
		_check(pad.call(k[1]) - before > 0.02 and absf(pad.call(other) - still) < 0.001, "%s: its pedal goes down %.1f cm, the other one not" % [k[2], (pad.call(k[1]) - before) * 100.0])
		car.set(k[0], 0.0)
		await _secs(0.4)
		_check(absf(pad.call(k[1]) - before) < 0.001, "...and comes up again")

func _windows(pit: Node3D) -> void:
	var tops := func() -> Array: return pit._panes.keys().map(func(p): return (p.transform * p.get_aabb()).end.y)
	var up: Array = tops.call()
	_check(up.size() == 2, "two windows")
	_button("WINDOW").pressed.emit()
	await _secs(1.7)
	var down: Array = tops.call()
	_check(range(2).all(func(i): return up[i] - down[i] > 0.15), "WINDOW: they go down %.0f cm" % ((up[0] - down[0]) * 100.0))
	_button("WINDOW").pressed.emit()
	await _secs(1.7)
	_check(range(2).all(func(i): return absf(tops.call()[i] - up[i]) < 0.001), "...and up again")

func _switches(pit: Node3D) -> void: # a hand goes to each switch, and it works as the finger touches
	main._more_btn.button_pressed = true
	await _frames(2)
	for k: Array in [["LIGHTS", "lights", func(): return main.weather.lights_on()], ["TRACTION", "traction", func(): return main.Settings.traction()], ["WIPER", "wiper", func(): return pit.wiping], ["WINDOW", "window", func(): return pit.windows_down]]:
		for turn in 2: # and back
			var was: bool = k[2].call()
			_button(k[0]).pressed.emit()
			var early: bool = k[2].call() != was
			var near := INF
			for i in 90:
				await process_frame
				for h in 2:
					if pit._points[h].visible:
						near = minf(near, (pit._points[h].transform * (pit.TIP * Vector3(1 - 2 * h, 1, 1))).distance_to(pit._place(k[1])))
			_check(not early and k[2].call() != was and near < 0.005 and pit._go == [0.0, 0.0] and pit._hands[0].visible and pit._hands[1].visible, "%s: the finger comes to %.1f mm, it switches, the hand goes back" % [k[0], near * 1000.0])
	var horn := _button("HORN")
	horn.button_down.emit()
	await _secs(0.5)
	_check(main._horn_snd.playing and pit._hands[1].position.distance_to(pit._wheel.position) < 0.05, "HORN: it sounds, the hand lies on the hub")
	horn.button_up.emit()
	await _secs(0.5)
	_check(not main._horn_snd.playing and pit._go[1] == 0.0, "...until it is let go")
	_button("TRACTION").pressed.emit()
	var grip: bool = main.Settings.traction()
	main._show_inside(false)
	_check(main.Settings.traction() != grip, "another view while the hand is on its way: it still switches")
	_button("TRACTION").pressed.emit() # still INSIDE by name
	main._show_inside(true)
	await _secs(1.0)
	_check(main.Settings.traction() == grip, "...and back")
	main._row_used -= 60000
	await _frames(2)
	_check(not main._more_btn.button_pressed, "nobody has touched the row for a while: it shuts by itself")
	_check(not main._lights_btn.visible and not main._engine_btn.visible and not main._window_btn.visible, "SWITCHES puts the row away")

func _outside(pit: Node3D) -> void: # what is left of the noise, the rain and the light
	var engine := AudioServer.get_bus_index(&"ENGINE")
	var world := AudioServer.get_bus_index(&"WORLD")
	var hz := func(bus: int) -> float: return AudioServer.get_bus_effect(bus, 0).cutoff_hz if AudioServer.is_bus_effect_enabled(bus, 0) else INF
	_check(hz.call(engine) < 2000.0 and hz.call(world) < 1000.0 and AudioServer.get_bus_effect_count(AudioServer.get_bus_index(&"EFFECTS")) == 0, "closed: the engine up to %.0f Hz, the world up to %.0f, clicks as they are" % [hz.call(engine), hz.call(world)])
	pit.windows_down = true
	await _secs(1.7)
	_check(hz.call(engine) > 7000.0 and hz.call(world) > 5000.0, "windows down: %.0f and %.0f Hz" % [hz.call(engine), hz.call(world)])
	pit.windows_down = false
	var glass: Node3D = pit.find_child("Glass_Front", true, false)
	_check(not glass.visible and not pit._night_light.visible, "a clear day: no drops, no lamp")
	var parked: Basis = pit._wipers[0].basis
	main.hour = 17.4 # the clear sky's sunset: its orange must not get into the drops
	main.weather.apply("RAIN")
	var swing := 0.0
	for i in 20:
		await _secs(0.1)
		swing = maxf(swing, rad_to_deg((pit._wipers[0].basis * parked.inverse()).get_rotation_quaternion().get_angle()))
	_check(glass.visible and swing > 85.0 and pit.wiping, "RAIN: drops on the glass, the wipers swing %.0f deg" % swing)
	_button("WIPER").pressed.emit()
	await _secs(4.0)
	_check(not pit.wiping and glass.visible and pit._unwiped == 1.0, "WIPER off in the rain: the drops stay")
	_button("WIPER").pressed.emit()
	await _secs(1.0)
	var tone: Color = pit._drops[0].get_shader_parameter("tone")
	_check(tone.is_equal_approx(main._env.fog_light_color) and tone.b > tone.r, "at sunset too the drops are as grey as the rain: %s, the air %s" % [tone, main._env.fog_light_color])
	main.weather.apply("NIGHT")
	await _secs(4.0)
	_check(not glass.visible and (pit._wipers[0].basis * parked.inverse()).get_rotation_quaternion().get_angle() < 0.12, "no more rain: they lie down")
	_check(pit._night_light.visible, "NIGHT: a lamp over the dashboard")
	main.weather.apply("CLEAR")

func _head(pit: Node3D) -> void:
	var free := Vector2(root.size) * Vector2(0.55, 0.6)
	await _touch(free, 0, true)
	await _drag(free, Vector2(120, 0), 0)
	_check(pit.look.x > 0.4, "a finger beside the buttons turns the head (%.0f deg)" % rad_to_deg(pit.look.x))
	await _drag(free, Vector2(5000, 5000), 0)
	_check(pit.look.x <= pit.HEAD.x and absf(pit.look.y) <= pit.HEAD.y, "...but not further than a neck goes")
	await _touch(free, 0, false)
	main._put_car(200, -3.0, 0.0, 0.0)
	await _secs(1.5)
	_check(pit.look.x > 0.4, "let go in a car that stands, the driver goes on looking there")
	car.throttle_override = 1.0
	await _secs(1.5)
	_check(pit.look.length() < 0.02 and car.linear_velocity.length() > 3.0, "it drives off, the driver looks ahead again")
	car.throttle_override = 0.0
	main._put_car(200, -3.0, 0.0, 0.0)
	await _secs(0.5)
	var gas := _button("GAS").get_global_rect().get_center()
	await _touch(gas, 0, true)
	await _drag(gas, Vector2(-120, 0), 0)
	_check(pit.look.length() < 0.02 and car.throttle_override == 1.0, "the thumb on GAS does not turn it")
	await _touch(gas, 0, false)

func _swipe() -> void: # the views from outside turn too, and the car obeys in all of them
	var free := Vector2(root.size) * Vector2(0.55, 0.6)
	main.roam = true # no gates: TIME UP puts the car back at the start
	for mode: String in ["CHASE", "HIGH", "HOOD"]:
		main.cam_mode = main.CAM_MODES.find(mode)
		main._put_car(200, -3.0, 0.0, 0.0)
		await _secs(1.0)
		var view := func() -> Basis: return car.global_basis.inverse() * main.cam.global_basis
		var place: Basis = view.call()
		if mode == "CHASE": # the car is big and sits a little under the middle, and the road shows over its roof
			var share := func(p: Vector3) -> float: return main.cam.unproject_position(p).y / root.get_visible_rect().size.y # 0: top of the screen, 1: bottom
			var middle: float = share.call(car.global_position + Vector3.UP * 0.3)
			var road: float = share.call(car.global_position + car.global_basis.z * 15.0 - Vector3.UP * 0.4)
			var roof: float = share.call(car.global_position + Vector3.UP * 0.8)
			_check(absf(main.cam.fov - main.CHASE_FOV.x) < 0.5 and middle > 0.52 and middle < 0.72 and road < roof, "CHASE: %.0f deg, the car's middle at %.2f of the screen, its roof at %.2f, the road 15 m on at %.2f" % [main.cam.fov, middle, roof, road])
		var off := func() -> float: return rad_to_deg(place.get_rotation_quaternion().angle_to(view.call().get_rotation_quaternion()))
		await _touch(free, 0, true)
		await _drag(free, Vector2(200, 0), 0)
		await _touch(free, 0, false)
		await _secs(1.5)
		var turned: float = off.call()
		car.throttle_override = 1.0
		await _secs(2.0)
		_check(turned > 50.0 and off.call() < 3.0 and car.linear_velocity.length() > 5.0, "%s: a swipe turns it %.0f deg and it stays while the car stands; with gas it drives and the view is back in its place (%.1f deg)" % [mode, turned, off.call()])
		car.throttle_override = 0.0
	main._put_car(200, -3.0, 0.0, 0.0)
	main.cam_mode = 0
	var wall := StaticBody3D.new()
	var box := CollisionShape3D.new()
	box.shape = BoxShape3D.new()
	box.shape.size = Vector3(0.5, 20, 40)
	wall.add_child(box)
	main.add_child(wall)
	wall.global_transform = Transform3D(car.global_basis, car.global_transform * Vector3(4, 0, 0))
	main._turn = Vector2(-PI / 2, 0)
	await _secs(1.0)
	var at: Vector3 = car.to_local(main.cam.global_position)
	_check(at.x > 1.5 and at.x < 3.8, "a wall 4 m beside the car: the camera stays on this side of it (%.1f m)" % at.x)
	wall.free()
	main._turn = Vector2.ZERO

func _engine() -> void:
	main._put_car(200, -3.0, 0.0, 0.0)
	await _secs(1.0)
	main._engine_btn.pressed.emit()
	car.throttle_override = 1.0
	await _secs(1.5)
	_check(not car.engine_on and car.linear_velocity.length() < 0.5 and main._rpm < 0.02, "ENGINE off: gas does nothing, revs at 0")
	main._engine_btn.pressed.emit()
	await _secs(0.4)
	_check(not car.engine_on, "the starter motor takes a moment")
	main._engine_btn.pressed.emit() # a second press meanwhile changes nothing
	await _secs(1.6)
	_check(car.engine_on and car.linear_velocity.length() > 3.0 and main._rpm > 0.26, "then it runs and pulls (%.0f km/h)" % (car.linear_velocity.length() * 3.6))
	main._engine_btn.pressed.emit()
	car.throttle_override = 0.0
	main._respawn()
	await _secs(0.5)
	car._prev_h = car.global_basis.z * 20.0
	car.linear_velocity = car._prev_h
	await physics_frame
	main._respawn() # less than 4 m away
	await _secs(0.1)
	_check(car.engine_on and absf(car.linear_velocity.dot(car.global_basis.z)) < 1.0, "RESET CAR gives a running car that stands, %.0f km/h" % (car.linear_velocity.dot(car.global_basis.z) * 3.6))
	car.throttle_override = 0.0

func _cruise() -> void:
	var fwd := func() -> float: return car.linear_velocity.dot(car.global_basis.z)
	main._put_car(200, -3.0, 0.0, 5.0)
	await _secs(0.1)
	main._cruise_btn.pressed.emit()
	_check(car.cruise == 0.0, "CRUISE does not switch on at walking speed")
	var steep := 0
	for i in range(20, main._trk.size() - 20): # the steepest way down that is nearly straight
		if absf(main._tangent(i).angle_to(main._tangent(i + 8))) < 0.06 and main._slope(i + 4) < main._slope(steep + 4):
			steep = i
	var flat := 20
	for i in range(20, main._trk.size() - 40):
		if absf(main._tangent(i).angle_to(main._tangent(i + 20))) < absf(main._tangent(flat).angle_to(main._tangent(flat + 20))):
			flat = i
	for k: Array in [[flat, 30.0, 2.5, "on the straight"], [steep, 12.0, 2.5, "downhill, %.0f %%" % (main._slope(steep + 4) * -100.0)]]:
		main._put_car(k[0], -3.0, 0.0, k[1])
		await _secs(0.3)
		main._cruise_btn.pressed.emit()
		var set_to: float = car.cruise
		var off := 0.0 # m/s: at most, over a crest of the road the car is in the air for a moment
		var sum := 0.0
		for i in roundi(k[2] * 60.0):
			await physics_frame
			off = maxf(off, absf(fwd.call() - set_to))
			sum += absf(fwd.call() - set_to) / roundi(k[2] * 60.0)
		_check(set_to > 8.0 and car.cruise == set_to and sum * 3.6 < 1.0 and off * 3.6 < 4.0, "%s it holds %.0f km/h, %.1f off on average and at most %.1f" % [k[3], set_to * 3.6, sum * 3.6, off * 3.6])
		_check(car.foot == Vector2.ZERO, "...with no foot on a pedal")
	main._put_car(flat, -3.0, 0.0, 12.0)
	car.cruise = 0.0
	await _secs(0.3)
	_check(not main._faster_btns[10].visible and not main._faster_btns[-10].visible, "+10 and -10 are away while CRUISE is off")
	main._cruise_btn.pressed.emit()
	var from: float = car.cruise
	for i in 5: # faster than the car can follow
		main._faster_btns[10].pressed.emit()
	await _secs(3.0)
	_check(main._faster_btns[10].visible and absf(car.cruise - from - 50.0 / 3.6) < 0.01 and absf(fwd.call() - car.cruise) < 1.0, "+10 five times: from %.0f to %.0f km/h, and it drives %.0f" % [from * 3.6, car.cruise * 3.6, fwd.call() * 3.6])
	main._put_car(flat, -3.0, 0.0, 26.0)
	main._faster_btns[-10].pressed.emit()
	_check(car.cruise == 0.0, "put elsewhere the car has no cruise control, and -10 does not start it")
	car.cruise = from + 50.0 / 3.6
	main._faster_btns[-10].pressed.emit()
	main._faster_btns[-10].pressed.emit()
	await _secs(3.0)
	_check(absf(car.cruise - from - 30.0 / 3.6) < 0.01 and absf(fwd.call() - car.cruise) < 1.0, "-10 twice: %.0f km/h, and it drives %.0f" % [car.cruise * 3.6, fwd.call() * 3.6])
	for i in 60:
		main._faster_btns[-10].pressed.emit()
	_check(car.cruise == car.CRUISE_MIN, "it goes no lower than %.0f" % (car.cruise * 3.6))
	for i in 60:
		main._faster_btns[10].pressed.emit()
	_check(is_equal_approx(car.cruise, car.spec.top_kmh / 3.6), "and no higher than the car's top speed")
	car.brake_override = 1.0
	await _secs(0.1)
	car.brake_override = 0.0
	_check(car.cruise == 0.0, "the brake ends it")

func _places() -> void:
	for size: Vector2i in [Vector2i(800, 480), Vector2i(1024, 768), Vector2i(1280, 720), Vector2i(1600, 720), Vector2i(2520, 1080)]:
		await _load(SHAHEEN, size)
		main.cam_mode = 3
		main._show_inside(true)
		car.cruise = 20.0 # with its +10 and -10
		main._more_btn.button_pressed = true
		await _frames(3)
		var bad := []
		var all: Array = main._hud.get_children().filter(func(c): return c is Button and c.visible)
		for i in all.size():
			if all[i] in [main._engine_btn, main._cruise_btn, main._window_btn, main._traction_btn] and all[i].size.x > all[i].custom_minimum_size.x + 1.0: # its words are too long
				bad.append(all[i].text)
			if not Rect2(Vector2.ZERO, main._ui_size).grow(12.0).encloses(all[i].get_rect()):
				bad.append(all[i].text)
			if all[i].text in ["GAS", "BRK", "REV"] and all[i].get_rect().end.x > main._ui_size.x * 0.95: # the hand lies on the edge there, and Android cancels the thumb with it
				bad.append(all[i].text + " at the edge")
			for j in i:
				if all[i].get_rect().intersects(all[j].get_rect()):
					bad.append(all[i].text + " on " + all[j].text)
		_check(main._window_btn in all and main._wiper_btn in all and main._faster_btns[10] in all and bad.is_empty(), "%s: %d buttons, each in its place %s" % [main._ui_size, all.size(), bad if bad else ""])
