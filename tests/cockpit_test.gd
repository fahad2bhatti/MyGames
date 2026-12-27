extends SceneTree
# The inside of a car and its switches: wheel, pedals, windows, engine, cruise control, the driver's head, the buttons' places.
#   godot --headless --fixed-fps 60 --path . --script res://tests/cockpit_test.gd [-- cars]
# "cars": the cabin and the meters of each car; without it the switches, tried in SHAHEEN.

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
	_check(_views() == ["CHASE", "HIGH", "HOOD", "INSIDE", "FREE"], "SHAHEEN has one")
	car.frozen = false
	main.free_cam = false
	main.cam_mode = 3
	main._show_inside(true)
	var pit: Node3D = main.cockpit
	var seen := func(n: MeshInstance3D) -> bool: return n.visible and n.layers & main.cam.cull_mask != 0
	main.city.light.turn(true) # at night it adds a layer to every part of the car
	_check(pit._hidden.size() > 5 and not pit._hidden.any(seen) and seen.call(pit._wheel), "the car's own cabin is out of the way inside, at night too")
	_check(pit._hidden.all(func(n): return n.visible and n.layers & 0xFFFFF), "...but a police camera sees the whole car")
	await _wheel_and_pedals(pit)
	await _windows(pit)
	await _head(pit)
	await _engine()
	await _cruise()
	main._show_inside(false)
	_check(pit._hidden.all(seen) and not pit.visible, "and back outside")
	await _places()
	print("PASS" if ok else "FAIL")
	quit()

func _every_car() -> void: # a cabin of its own, with instruments that tell the truth
	var Car := load("res://scripts/car.gd")
	var designs := {}
	for i in Car.CARS.size():
		await _load(i)
		var bad := []
		main.km = 1234.56
		main.cam_mode = 3
		main._show_inside(true)
		var pit: Node3D = main.cockpit
		for k in 4: # the display goes on with the engine
			pit.update(0.5, 0.4, "4", 100.0, false, main.km)
		designs[pit.path(car.spec)] = true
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
		await _frames(2)
		if main._window_btn.visible == pit.told.open:
			bad.append("WINDOW button")
		for mi: MeshInstance3D in pit.find_children("Shell*", "MeshInstance3D", true, false):
			for s in mi.mesh.get_surface_count():
				if not pit._hidden.any(func(n): return range(n.mesh.get_surface_count()).any(func(k): return n.get_active_material(k) == mi.get_active_material(s))):
					bad.append("body in another paint")
		_check(pit._hidden.size() > 0 and bad.is_empty(), "%s: %s" % [car.spec.name, bad if bad else "a cabin and meters"])
	_check(designs.size() == Car.CARS.size() - 2, "%d designs: only the three F1 cars share one" % designs.size())
	await _odometer()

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

func _head(pit: Node3D) -> void:
	var free := Vector2(root.size) * Vector2(0.55, 0.6)
	await _touch(free, 0, true)
	await _drag(free, Vector2(120, 0), 0)
	_check(pit.look.x > 0.4, "a finger beside the buttons turns the head (%.0f deg)" % rad_to_deg(pit.look.x))
	await _drag(free, Vector2(5000, 5000), 0)
	_check(pit.look.x <= pit.HEAD.x and absf(pit.look.y) <= pit.HEAD.y, "...but not further than a neck goes")
	await _touch(free, 0, false)
	await _secs(1.5)
	_check(pit.look.length() < 0.02, "let go, the driver looks ahead again")
	var gas := _button("GAS").get_global_rect().get_center()
	await _touch(gas, 0, true)
	await _drag(gas, Vector2(-120, 0), 0)
	_check(pit.look.length() < 0.02 and car.throttle_override == 1.0, "the thumb on GAS does not turn it")
	await _touch(gas, 0, false)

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
	main._respawn()
	_check(car.engine_on, "RESET CAR gives a running car")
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
	car.brake_override = 1.0
	await _secs(0.1)
	car.brake_override = 0.0
	_check(car.cruise == 0.0, "the brake ends it")

func _places() -> void:
	for size: Vector2i in [Vector2i(800, 480), Vector2i(1024, 768), Vector2i(1280, 720), Vector2i(1600, 720), Vector2i(2520, 1080)]:
		await _load(SHAHEEN, size)
		main.cam_mode = 3
		main._show_inside(true)
		await _frames(3)
		var bad := []
		var all: Array = main._hud.get_children().filter(func(c): return c is Button and c.visible)
		for i in all.size():
			if all[i] in [main._engine_btn, main._cruise_btn, main._window_btn] and all[i].size.x > all[i].custom_minimum_size.x + 1.0: # its words are too long
				bad.append(all[i].text)
			if not Rect2(Vector2.ZERO, main._ui_size).grow(12.0).encloses(all[i].get_rect()):
				bad.append(all[i].text)
			for j in i:
				if all[i].get_rect().intersects(all[j].get_rect()):
					bad.append(all[i].text + " on " + all[j].text)
		_check(main._window_btn in all and bad.is_empty(), "%s: %d buttons, each in its place %s" % [main._ui_size, all.size(), bad if bad else ""])
