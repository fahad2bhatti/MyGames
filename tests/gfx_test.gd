extends SceneTree
# A phone that cannot keep up gets the light picture by itself; others and a choice made by hand stay.  godot --headless --path . --script res://tests/gfx_test.gd

const Gfx := preload("res://scripts/gfx.gd")
var ok := true

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _drive(main: Node, fps: float) -> void:
	for i in int(20.0 * fps):
		main._watch_fps(1.0 / fps)

func _run() -> void:
	for chip in ["Mali-G52", "Mali-G52 MC2", "Mali-G57", "Adreno (TM) 610", "PowerVR Rogue GE8320"]:
		_check(Gfx.weak(chip, 5.0), chip + " starts on LOW")
	for chip in ["Mali-G710", "Mali-G78", "Mali-G715", "Mali-G510", "Adreno (TM) 740", "Adreno (TM) 660", "NVIDIA GeForce GTX 1650", ""]:
		_check(not Gfx.weak(chip, 5.0), "'%s' starts on HIGH" % chip)
	_check(Gfx.weak("Unknown", 20.0) and Gfx._loop_ms() > 0.0, "an unknown chip with a very slow processor starts on LOW")
	root.size = Vector2i(2400, 1080) # a phone; the headless window is tiny
	DirAccess.remove_absolute(Gfx.GFX_FILE)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var scale := root.scaling_3d_scale
	_check(Gfx.high() and main._sun.shadow_enabled and Engine.max_fps != 30, "starts on HIGH")
	main.car.linear_velocity = Vector3.ZERO
	_drive(main, 24.0)
	_check(Gfx.high(), "a standing car decides nothing")
	main._blur._process(0.0)
	_check(not main._blur.visible, "a standing car sees a sharp road")
	main.car.linear_velocity = Vector3(0, 0, 30)
	main._blur._process(0.0)
	_check(main._blur.visible, "at 108 km/h the road runs")
	_drive(main, 60.0)
	_drive(main, 40.0)
	_check(Gfx.high() and main._sun.shadow_enabled, "40 FPS and more: stays on HIGH")
	Gfx.set_high(true)
	_drive(main, 24.0)
	_check(Gfx.high(), "HIGH chosen by hand stays")
	DirAccess.remove_absolute(Gfx.GFX_FILE)
	main._fps_t = 0.0
	main._fps_n = 0
	_drive(main, 24.0)
	_check(not Gfx.high() and not main._sun.shadow_enabled and Engine.max_fps == 30 and root.scaling_3d_scale < scale, "24 FPS: light picture, steady 30")
	_check(not Gfx.chosen(), "...found by AUTO, not the player's choice")
	_check(main._blur == null, "...without the running road")
	Gfx.set_high(null)
	_check(Gfx.high() and not Gfx.chosen(), "AUTO chosen again starts afresh")
	main.free()
	Gfx.set_high(true)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	_check(main._sun.shadow_enabled and Engine.max_fps == 0 and root.scaling_3d_scale == scale, "back on HIGH: all of it is back")
	DirAccess.remove_absolute(Gfx.GFX_FILE)
	_check(Gfx.lines() == 1080 and is_equal_approx(Gfx.scale(Vector2i(2400, 1080)), 1.0) and Gfx.scale(Vector2i(1600, 720)) == 1.0, "AUTO starts sharp, never above the screen")
	main.car.linear_velocity = Vector3(0, 0, 30)
	main._fps_t = 0.0
	main._fps_n = 0
	for i in 15 * 40: # one decision at 40 FPS
		main._watch_fps(1.0 / 40.0)
	_check(Gfx.lines() == 900 and Gfx.high(), "40 FPS: AUTO goes one size down")
	var seen := []
	for i in 5:
		Gfx.next_resolution(1080)
		seen.append(Gfx.resolution())
	_check(seen == [480, 720, 900, 1080, 0] and Gfx.lines() == 1080, "the button goes through all sizes, back to a fresh AUTO")
	for i in 4:
		Gfx.next_resolution(720)
		seen.append(Gfx.resolution())
	_check(not 1080 in seen.slice(5), "a 720 screen is not offered 1080")
	Gfx._write("res", 1080)
	_drive(main, 40.0)
	_check(Gfx.lines() == 1080, "a size chosen by hand stays")
	_check(not Gfx.fast() and Gfx.top_rate() == 60, "no Android phone: no FRAME RATE to choose")
	Gfx._top = 90
	Gfx.set_fast(true)
	Gfx.apply(main)
	_check(Gfx.fast() and Gfx.lines() == 1080 and not main._sun.shadow_enabled and Engine.max_fps == 0, "90 FPS: no shadows, the size is AUTO's")
	_drive(main, 40.0)
	_drive(main, 40.0)
	_drive(main, 40.0)
	_check(Gfx.lines() == 720, "90 FPS: never below 720 lines")
	Gfx.set_high(false)
	Gfx.apply(main)
	_check(Engine.max_fps == 0, "90 FPS on LOW: not held at 30")
	Gfx.set_fast(false)
	Gfx.apply(main)
	_check(Engine.max_fps == 30, "NORMAL on LOW: held at 30 again")
	Gfx._top = 0
	DirAccess.remove_absolute(Gfx.GFX_FILE)
	print("PASS" if ok else "FAIL")
	quit()
