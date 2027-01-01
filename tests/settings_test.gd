extends SceneTree
# Settings: defaults, saved and clamped, steering by sensitivity and tilt, the two volumes, the arrows hidden by tilt.
#   godot --headless --fixed-fps 60 --path . --script res://tests/settings_test.gd     (writes settings.cfg: use a temporary XDG_DATA_HOME)
const Settings := preload("res://scripts/settings.gd")
const Car := preload("res://scripts/car.gd")

var ok := true

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _all() -> Array:
	return [Settings.tilt(), Settings.sensitivity(), Settings.engine_volume(), Settings.effects_volume(), Settings.show_fps(), Settings.vibration(), Settings.traction(), Settings.sim(), Settings.manual()]

func _file(values: Dictionary) -> void:
	var c := ConfigFile.new()
	for k: String in values:
		c.set_value("settings", k, values[k])
	c.save(Settings.FILE)
	Settings.load_file()

func _down(deg: float, lean := 0.0) -> Vector3: # gravity on a phone turned deg to the left, its top leaning back
	return Vector3(-sin(deg_to_rad(deg)), -cos(deg_to_rad(deg)) * cos(lean), -cos(deg_to_rad(deg)) * sin(lean)) * 9.8

func _steps(n: int) -> void:
	for i in n:
		await physics_frame

func _touch(b: Button, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.position = b.get_global_rect().get_center()
	e.pressed = down
	Input.parse_input_event(e)
	for i in 3:
		await process_frame

func _run() -> void:
	_file({})
	_check(_all() == [false, 1.0, 1.0, 1.0, false, true, false, false, false], "defaults: %s" % [_all()])
	_file({sensitivity = 9.0, engine_volume = -3.0, effects_volume = 7.0})
	_check(_all() == [false, 1.5, 0.0, 1.0, false, true, false, false, false], "a file out of range is clamped: %s" % [_all()])
	_file({sensitivity = "x", tilt = 3})
	_check(_all() == [false, 1.0, 1.0, 1.0, false, true, false, false, false], "a damaged file gives the defaults: %s" % [_all()])
	Settings.set_sensitivity(0.1)
	Settings.set_engine_volume(2.0)
	Settings.set_effects_volume(-1.0)
	_check(_all() == [false, 0.5, 1.0, 0.0, false, true, false, false, false], "setters clamp: %s" % [_all()])
	Settings.set_tilt(true)
	Settings.set_sensitivity(1.25)
	Settings.set_engine_volume(0.75)
	Settings.set_effects_volume(0.5)
	Settings.set_show_fps(true)
	Settings.set_vibration(false)
	Settings.set_traction(true)
	Settings.set_sim(true)
	Settings.set_manual(true)
	Settings.load_file()
	_check(_all() == [true, 1.25, 0.75, 0.5, true, false, true, true, true], "all nine read again from the file: %s" % [_all()])

	_check(Car.tilt_steer(_down(0.0), 1.0) == 0.0 and Car.tilt_steer(_down(0.0, 0.9), 1.0) == 0.0 and Car.tilt_steer(Vector3.ZERO, 1.0) == 0.0, "level, leaning back and no sensor: straight")
	_check(Car.tilt_steer(_down(1.9), 1.0) == 0.0 and Car.tilt_steer(_down(-1.9), 1.0) == 0.0 and Car.tilt_steer(_down(2.5), 1.0) > 0.0 and Car.tilt_steer(_down(2.5), 1.0) < 0.03, "dead zone, and no jump at its edge")
	_check(is_equal_approx(Car.tilt_steer(_down(16.0), 1.0), 0.5) and is_equal_approx(Car.tilt_steer(_down(-16.0), 1.0), -0.5), "left is positive, right negative")
	_check(Car.tilt_steer(_down(29.0), 1.0) < 1.0 and Car.tilt_steer(_down(30.1), 1.0) == 1.0 and Car.tilt_steer(_down(-80.0), 1.0) == -1.0, "full lock at 30 degrees")
	_check(Car.tilt_steer(_down(20.1), 1.5) == 1.0 and Car.tilt_steer(_down(30.0), 0.5) < 0.6, "sooner at a higher sensitivity")

	_file({})
	root.size = Vector2i(1280, 720)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.story.queue_free()
	main.story = null
	main._hud.visible = true
	paused = false
	await _steps(10)
	var car: VehicleBody3D = main.car
	var turned := {}
	for v: float in [0.5, 1.0, 1.5]:
		Settings.set_sensitivity(v)
		car.steer_override = 0.0
		await _steps(30)
		car.steer_override = 1.0
		await _steps(4)
		turned[v] = car.steering / car.steer_lock
	_check(is_equal_approx(turned[0.5] * 2.0, turned[1.0]) and is_equal_approx(turned[1.5], turned[1.0] * 1.5) and turned[1.5] < 1.0, "the wheels turn faster with sensitivity: %s" % turned)
	Settings.set_sensitivity(1.0)
	car.steer_override = 0.0

	Input.set_gravity(_down(16.0))
	await _steps(30)
	_check(is_zero_approx(car.steering), "the tilt does nothing while it is off")
	Settings.set_tilt(true)
	await _steps(30)
	_check(is_equal_approx(car.steering, 0.5 * car.steer_lock), "half a turn of the phone steers half")
	car.steer_override = -1.0
	await _steps(30)
	_check(is_equal_approx(car.steering, -car.steer_lock), "a button wins over the tilt")
	car.steer_override = 0.0
	Input.action_press(&"ui_right")
	await _steps(30)
	_check(is_equal_approx(car.steering, -car.steer_lock), "a key wins over the tilt")
	Input.action_release(&"ui_right")
	Input.set_gravity(Vector3.ZERO)
	Input.set_accelerometer(_down(-16.0))
	await _steps(30)
	_check(is_equal_approx(car.steering, -0.5 * car.steer_lock), "a phone without a gravity sensor uses the accelerometer")
	Input.set_accelerometer(Vector3.ZERO)

	var arrows: Array = main._hud.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text in ["\u25C0", "\u25B6"])
	_check(arrows.size() == 2 and arrows.all(func(b: Button) -> bool: return not b.is_visible_in_tree()), "tilt hides the arrows")
	Settings.set_tilt(false)
	_check(arrows.all(func(b: Button) -> bool: return b.is_visible_in_tree()), "and they are back at once")
	arrows[0].position = Vector2(560, 300) # where no other button is, whatever window headless lays them out for
	await process_frame
	await _touch(arrows[0], true)
	var held: float = car.steer_override
	Settings.set_tilt(true)
	_check(held == 1.0 and car.steer_override == 0.0, "an arrow held while it is hidden lets go: %s, then %s" % [held, car.steer_override])
	Settings.set_tilt(false)
	await _touch(arrows[0], false)
	await _touch(arrows[0], true)
	_check(car.steer_override == 1.0, "and works at the next press")
	await _touch(arrows[0], false)

	var sfx: Node = main.sfx
	var wrong := []
	for players: Dictionary in [sfx._loops, sfx._shots]:
		for nm: String in players:
			var engine: bool = nm.begins_with("engine_") or nm in ["turbo", "shift", "pop", "blowoff", "starter"]
			if players[nm].bus != (&"ENGINE" if engine else &"EFFECTS" if nm in ["gate", "close", "time_up", "click", "respawn"] else &"WORLD"):
				wrong.append(nm)
	_check(wrong.is_empty() and sfx._shots.click.bus == &"EFFECTS" and sfx._shots.pop.bus == &"ENGINE", "every sound on its bus %s" % [wrong])
	var e := AudioServer.get_bus_index(&"ENGINE")
	var f := AudioServer.get_bus_index(&"EFFECTS")
	_check(AudioServer.get_bus_send(e) == &"Master" and AudioServer.get_bus_send(f) == &"Master" and AudioServer.get_bus_volume_db(e) == 0.0 and AudioServer.get_bus_volume_db(f) == 0.0, "both go into Master, at 0 dB by default")
	Settings.set_engine_volume(0.0)
	Settings.set_effects_volume(0.5)
	_check(AudioServer.get_bus_volume_linear(e) == 0.0 and is_equal_approx(AudioServer.get_bus_volume_linear(f), 0.5), "engine silent, effects half")
	var other: Node = sfx.get_script().new() # what a scene reload does
	root.add_child(other)
	other.setup(car, true)
	_check(AudioServer.bus_count == 4 and AudioServer.get_bus_volume_linear(e) == 0.0, "a reload adds no bus and keeps the volume")
	other.free()
	DirAccess.remove_absolute(Settings.FILE)
	print("PASS" if ok else "FAIL")
	quit()
