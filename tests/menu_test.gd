extends SceneTree
# Menu flow: start -> menu -> drive -> menu -> story, and the back button.  godot --headless --path . --script res://tests/menu_test.gd

var ok := true

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _touch(b: Button, finger: int, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.position = b.get_global_rect().get_center()
	e.index = finger
	e.pressed = down
	Input.parse_input_event(e)
	await _frames(3)

# A pedal or arrow held while the game pauses, and let go on the pause screen, must work at the first press afterwards.
func _held_buttons(main: Node) -> void:
	var at := {}
	for b: Button in main.find_children("*", "Button", true, false):
		if b.text in ["GAS", "BRK", "REV", "\u25C0", "II", "RESUME"]:
			at[b.text] = b
			b.position = Vector2(150 + 180 * at.size(), 300) # headless lays them out for a 64 px window, on top of each other
	await _frames(2)
	for steering: bool in [false, true]: # the pedal is then the second finger
		for k: Array in [["GAS", "throttle_override", 1.0], ["BRK", "brake_override", 1.0], ["REV", "throttle_override", -1.0]]:
			var f := int(steering)
			if steering:
				await _touch(at["\u25C0"], 0, true)
			await _touch(at[k[0]], f, true)
			var first: float = main.car.get(k[1])
			await _touch(at["II"], f + 1, true)
			await _touch(at["II"], f + 1, false)
			var stopped := paused
			await _touch(at[k[0]], f, false)
			if steering:
				await _touch(at["\u25C0"], 0, false)
			await _touch(at["RESUME"], 0, true)
			await _touch(at["RESUME"], 0, false)
			var stuck: bool = at[k[0]].is_pressed()
			if steering:
				await _touch(at["\u25C0"], 0, true)
			await _touch(at[k[0]], f, true)
			var again: float = main.car.get(k[1])
			var turn: float = main.car.steer_override
			await _touch(at[k[0]], f, false)
			if steering:
				await _touch(at["\u25C0"], 0, false)
			_check(first == k[2] and stopped and not paused and not stuck and again == k[2] and turn == float(steering) and main.car.get(k[1]) == 0.0,
				"%s held into a pause%s works again: %s, stuck %s, then %s, steer %s" % [k[0], " while steering" if steering else "", first, stuck, again, turn])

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
	var title: Label = menu._story_title
	var need := title.get_theme_font("font").get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, title.get_theme_font_size("font_size")).x
	_check(need <= title.size.x, "story button text not cut: needs %d px of %d" % [need, title.size.x])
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
	menu._garage_btn.pressed.emit()
	await _frames(3)
	_check(menu.page == "garage" and root.gui_get_focus_owner() == menu._garage_next, "GARAGE opens the garage")
	var view: SubViewport = menu._garage_holder.get_parent()
	var cam := view.get_camera_3d()
	var at := cam.unproject_position(Vector3(0, 0.6, 0)) / Vector2(view.size)
	_check(not cam.is_position_behind(Vector3(0, 0.6, 0)) and at.distance_to(Vector2(0.5, 0.6)) < 0.2, "garage camera looks at the car, drawn at %s" % at)
	main.Car.set_pick(main.Car.CARS.size() - 2)
	menu._garage_next.pressed.emit()
	_check(menu._garage_name.text == "RETRO GT" and menu._garage_holder.get_child_count() == 1, "garage picker shows %s" % menu._garage_name.text)
	menu._back()
	_check(menu.page == "menu", "back in the garage returns to the menu")
	main.Car.set_pick(0)
	menu._free_btn.pressed.emit()
	await _frames(3)
	_check(menu.page == "" and not paused and main.story == null, "free drive: running, no story")
	_check(main.roam and not main._gate.visible and main.city.where(main.car.global_position).x == main.city.TOWN, "free drive starts in the city, no gates")
	await _held_buttons(main)
	menu._back()
	_check(paused and main._pause_ui.visible, "back while driving pauses")
	menu._back()
	_check(not paused, "back again resumes")
	menu.open("menu")
	menu._story_btn.pressed.emit()
	await _frames(3)
	_check(main.story != null and main.story.chapter == 0 and paused, "story: chapter 1 card")
	_check(not main.roam and main._gate.visible and main._nearest(main.car.global_position).x < 2.0, "story starts at the gates on the mountain road")
	menu._back()
	_check(menu.page == "menu", "back on the story card returns to the menu")
	menu._delivery_btn.pressed.emit()
	await _frames(3)
	_check(main.story.drop > 0 and paused and main.story._card != null, "delivery: job card")
	menu._back()
	menu._free_btn.pressed.emit()
	await _frames(3)
	_check(main.story == null and main.roam, "free drive after a delivery: back in the city")
	menu.open("menu")
	menu._back()
	_check(menu.page == "start", "back on the menu returns to start")
	print("PASS" if ok else "FAIL")
	quit()
