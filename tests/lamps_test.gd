extends SceneTree
# The driver's lights: indicators that blink on their side and go off after the bend, tail lights that shine only where there are
# lamps, and the switch of the headlights, which the night takes back.
#   godot --headless --fixed-fps 60 --path . --script res://tests/lamps_test.gd
const Car := preload("res://scripts/car.gd")
const Lamps := preload("res://scripts/car_lamps.gd")
var ok := true

func _initialize() -> void:
	_run.call_deferred()

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	paused = false
	var car: RigidBody3D = main.car
	var lamps: Node3D = car.lamps
	var left: Button = main._signal_btns[1]
	var right: Button = main._signal_btns[-1]
	left.pressed.emit()
	var on := 0
	var blinks := 0
	for i in 240:
		var before: bool = lamps.lit
		await process_frame
		on += int(lamps.lit)
		blinks += int(lamps.lit and not before)
	_check(lamps.side == 1 and absi(on - 120) < 25 and blinks in [5, 6], "left: %d blinks in 4 s, alight %d %% of the time" % [blinks, on / 2.4])
	_check(lamps._shine[1].all(func(g: Node3D) -> bool: return g.position.x > 0.1) and lamps._shine[-1].all(func(g: Node3D) -> bool: return g.position.x < -0.1 and not g.visible), "on the left of the car only")
	right.pressed.emit()
	_check(lamps.side == -1 and lamps.lit, "the other one changes over at once")
	right.pressed.emit()
	_check(lamps.side == 0 and not lamps.lit, "and the same again switches it off")
	left.pressed.emit()
	lamps.set_process(false)
	car.angular_velocity = Vector3.ZERO
	lamps._turned = 0.3
	car.steering = 0.0
	lamps._process(0.01)
	_check(lamps.side == 1, "a change of lanes does not switch it off")
	lamps._turned = 1.2
	car.steering = 0.1
	lamps._process(0.01)
	_check(lamps.side == 1, "nor does the middle of a bend")
	car.steering = 0.0
	lamps._process(0.01)
	_check(lamps.side == 0, "but the end of it does")

	var weather: Node3D = main.weather
	weather.apply("CLEAR")
	main.hour = 12.0
	for i in 90:
		await process_frame
	_check(not weather.lights_on(), "no headlights at noon")
	main._lights_btn.pressed.emit()
	_check(weather.lights_on(), "the switch puts them on")
	main.hour = 23.0
	for i in 90:
		await process_frame
	_check(weather.lights_on(), "they are on at night")
	main._lights_btn.pressed.emit()
	_check(not weather.lights_on() and weather._need, "and can be put out, while the traffic keeps its own")
	main.hour = 12.0
	for i in 90:
		await process_frame
	_check(not weather.lights_on(), "the morning finds them off")

	for i: int in Car.garage():
		var spec: Dictionary = Car.spec_of(i)
		var c := Car.new()
		c.spec = spec
		c.freeze = true
		root.add_child(c)
		var two: bool = c.lamps._shine[1].size() > 0 and c.lamps._shine[-1].size() == c.lamps._shine[1].size()
		var tail: MeshInstance3D = c.body.find_child("Taillight*", true, false)
		var said := "%s: indicators on both sides" % spec.name
		if tail and tail.get_aabb().size.x > 0.8: # nothing may shine between two lamps
			var pic: Image = tail.mesh.get_meta(&"shine")[0].get_image()
			var mid := 0.0
			var most := 0.0
			for y in pic.get_height():
				var to: float = pic.get_height() * Lamps.PIXEL + tail.get_aabb().position.y - Lamps.SHINE - y * Lamps.PIXEL
				if tail.mesh.get_meta(&"shine")[1] == 0.0 or to < tail.mesh.get_meta(&"shine")[2]: # above it is a third brake light
					mid = maxf(mid, pic.get_pixel(pic.get_width() / 2, y).a)
				for x in pic.get_width():
					most = maxf(most, pic.get_pixel(x, y).a)
			two = two and most > 0.3 and mid < 0.12
			said += ", shine %.2f, in the middle %.2f" % [most, mid]
		_check(two, said)
		c.free()
	print("PASS" if ok else "FAIL")
	quit()
