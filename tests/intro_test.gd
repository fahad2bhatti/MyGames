extends SceneTree
# The app's opening: the credit, the car, a tap, and the start page under it. No tap gets through to the menu before that.
#   godot --headless --path . --script res://tests/intro_test.gd

var ok := true

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _tap() -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = current_scene.menu._start_btn.get_global_rect().get_center() # where it would do harm
		root.push_input(e)

func _wait(done: Callable, seconds := 30.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end:
		await process_frame
	return done.call()

func _run() -> void:
	root.size = Vector2i(1600, 720)
	_check(ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/intro.tscn", "the app opens with it")
	change_scene_to_file("res://scenes/intro.tscn")
	await process_frame
	await process_frame
	var intro := current_scene
	var id := intro.get_instance_id()
	_check(intro.credit.get_child_count() == 2, "the first start says that it takes longer")
	_check(intro.credit.modulate.a < 0.2 and intro.body.modulate.a == 0.0, "black at first")
	_check(await _wait(func(): return current_scene and current_scene != intro and current_scene.get("menu")), "the game loads behind it")
	_check(intro.credit.modulate.a == 1.0 and intro.is_inside_tree(), "...while the credit is shown")
	_tap()
	await process_frame
	_check(not intro.is_queued_for_deletion() and current_scene.menu.page == "start", "a tap too early does nothing")
	_check(await _wait(func(): return intro.tap.modulate.a > 0.5), "the car, then TAP TO START")
	_check(intro.credit.modulate.a == 0.0 and intro.body.modulate.a == 1.0 and intro.lights.modulate.a == 1.0 and intro.title.modulate.a == 1.0, "the car is fully lit, the name over it, the credit gone")
	_tap()
	_check(await _wait(func(): return not is_instance_id_valid(id), 3.0) and current_scene.menu.page == "start" and paused, "a tap opens the start page, and only that")
	_check(await _wait(func(): return current_scene.menu._env.background_energy_multiplier == 1.0, 3.0), "the lamps of the garage come on and stay on")
	_tap()
	_check(current_scene.menu.page == "menu", "START ENGINE can be tapped then")
	_check(load("res://scripts/gfx.gd")._read("started", false), "...and only the first")
	print("PASS" if ok else "FAIL")
	quit()
