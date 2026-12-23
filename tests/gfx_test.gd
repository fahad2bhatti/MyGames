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
	DirAccess.remove_absolute(Gfx.GFX_FILE)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var scale := root.scaling_3d_scale
	_check(Gfx.high() and main._sun.shadow_enabled and Engine.max_fps != 30, "starts on HIGH")
	main.car.linear_velocity = Vector3.ZERO
	_drive(main, 24.0)
	_check(Gfx.high(), "a standing car decides nothing")
	main.car.linear_velocity = Vector3(0, 0, 30)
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
	main.free()
	Gfx.set_high(true)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	_check(main._sun.shadow_enabled and Engine.max_fps == 0 and root.scaling_3d_scale == scale, "back on HIGH: all of it is back")
	print("PASS" if ok else "FAIL")
	quit()
