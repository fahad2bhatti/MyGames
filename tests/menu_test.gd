extends SceneTree
# Menu flow: start -> menu -> drive -> menu -> story, and the back button.  godot --headless --path . --script res://tests/menu_test.gd

var ok := true

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	root.size = Vector2i(1280, 720)
	change_scene_to_file("res://scenes/main.tscn") # the real launch path: main is the current scene
	await _frames(5)
	var main := current_scene
	var menu = main.menu
	_check(menu != null and menu.page == "start" and paused and main.story == null, "launch shows the start screen, game paused")
	_check(root.gui_get_focus_owner() == menu._start_btn, "START has focus")
	menu._start_btn.pressed.emit()
	await _frames(3)
	_check(menu.page == "menu" and root.gui_get_focus_owner() == menu._story_btn, "START opens the menu, story focused")
	var screen := Rect2(Vector2.ZERO, Vector2(root.size))
	for size in [Vector2i(1280, 720), Vector2i(1600, 720)]:
		root.size = size
		screen.size = Vector2(size)
		await _frames(3)
		var out := 0
		for c: Control in menu._menu.find_children("*", "Button", true, false) + menu._menu.find_children("*", "ProgressBar", true, false):
			if not screen.encloses(c.get_global_rect()):
				out += 1
		_check(out == 0, "menu fits %s" % size)
	for i in main.Car.CARS.size():
		main.Car.set_pick(i)
		menu._refresh()
		_check(menu._stats[1][0].text.get_slice(" ", 0).to_int() <= 5, "%s: %s, grip %s" % [menu._car_name.text, menu._stats[0][0].text, menu._stats[1][0].text])
	main.Car.set_pick(0)
	menu._free_btn.pressed.emit()
	await _frames(3)
	_check(menu.page == "" and not paused and main.story == null, "free drive: running, no story")
	menu._back()
	_check(paused and main._pause_ui.visible, "back while driving pauses")
	menu._back()
	_check(not paused, "back again resumes")
	menu.open("menu")
	menu._story_btn.pressed.emit()
	await _frames(3)
	_check(main.story != null and main.story.chapter == 0 and paused, "story: chapter 1 card")
	menu._back()
	_check(menu.page == "menu", "back on the story card returns to the menu")
	menu._back()
	_check(menu.page == "start", "back on the menu returns to start")
	print("PASS" if ok else "FAIL")
	quit()
