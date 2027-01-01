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
	for b: Button in main._hud.find_children("*", "Button", true, false) + main._pause_ui.find_children("*", "Button", true, false): # not the arrows of the menu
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

func _gold(title: String) -> Array: # what the SETTINGS page shows as chosen
	var row: Dictionary = current_scene.menu.settings_menu.rows[title][1]
	return row.keys().filter(func(v): return row[v].get_theme_stylebox("normal").bg_color == current_scene.menu.AMBER)

# Presses every choice of the SETTINGS page. GRAPHICS builds the scene anew: returns the new main.
func _settings(menu: Node) -> Node:
	var Settings: GDScript = menu.SettingsMenu.Settings
	var Gfx: GDScript = menu.Gfx
	_check(not menu.settings_menu.rows.has("FRAME RATE"), "a 60 Hz screen has no FRAME RATE row")
	menu._settings_btn.pressed.emit()
	await _frames(3)
	var page: Node = menu.settings_menu
	_check(menu.page == "settings" and page.page.is_visible_in_tree() and root.gui_get_focus_owner() == page.rows["STEERING"][1][false], "SETTINGS opens its page, steering focused")
	for title: String in ["STEERING", "SENSITIVITY", "ENGINE VOLUME", "EFFECTS VOLUME", "SHOW FPS", "TRAFFIC"]:
		var row: Array = page.rows[title]
		var right := true
		for v: Variant in row[1].keys() + [row[1].keys()[1]]: # ends on the second choice
			row[1][v].pressed.emit()
			Settings.load_file() # as after closing the app
			right = right and row[0].call() == v and _gold(title) == [v]
			if title == "ENGINE VOLUME":
				right = right and page.engine.playing and is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index(page.engine.bus)), v)
		_check(right, "%s: each of %s is saved and shown" % [title, row[1].keys()])
	_check([Settings.tilt(), Settings.sensitivity(), Settings.engine_volume(), Settings.effects_volume(), Settings.show_fps()] == [true, 0.75, 0.25, 0.25, false], "every row has its own setting")
	page._shake.pressed.emit()
	Settings.load_file()
	_check(not Settings.vibration() and page._shake.text == "VIBRATION OFF", "VIBRATION switches off, and stays off")
	menu._back()
	_check(menu.page == "menu" and not page.page.visible, "back on SETTINGS returns to the menu")
	Settings.set_sensitivity(1.5)
	menu.open("settings")
	_check(_gold("SENSITIVITY") == [1.5] and _gold("STEERING") == [true] and root.gui_get_focus_owner() == page.rows["STEERING"][1][true], "opened anew it shows the values")
	page.rows["GRAPHICS"][1][null].pressed.emit()
	await _frames(2)
	_check(current_scene == menu.main and not Gfx.chosen() and _gold("GRAPHICS") == [null] and page.rows["GRAPHICS"][1][null].text == "AUTO: HIGH", "AUTO leaves it to the phone and says what it found")
	page.rows["GRAPHICS"][1][true].pressed.emit()
	await _frames(2)
	_check(current_scene == menu.main and Gfx.high() and Gfx.chosen(), "HIGH on HIGH only settles the choice")
	for high: bool in [false, true]:
		var old: int = current_scene.get_instance_id()
		page.rows["GRAPHICS"][1][high].pressed.emit()
		await _frames(8)
		menu = current_scene.menu
		page = menu.settings_menu
		_check(current_scene.get_instance_id() != old and Gfx.high() == high and _gold("GRAPHICS") == [high] and menu.page == "settings" and page.page.is_visible_in_tree() and paused, "GRAPHICS %s builds the scene anew and comes back to SETTINGS" % ("HIGH" if high else "LOW"))
	var main := current_scene
	menu.mode = ""
	menu.open("")
	for on: bool in [true, false]:
		Settings.set_show_fps(on)
		await _frames(2)
		_check(main.fps_label.is_visible_in_tree() == on, "the FPS counter is %s without a restart" % ("shown" if on else "hidden"))
	menu.open("menu")
	DirAccess.remove_absolute(Settings.FILE) # the defaults, for the tests after this one
	DirAccess.remove_absolute(Gfx.GFX_FILE)
	Settings.load_file()
	Settings.apply_volume()
	get_nodes_in_group(&"steer_button").map(func(b): b.show())
	return main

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
	for i in main.Car.garage():
		main.Car.set_pick(i)
		menu._refresh()
		_check(menu._names[0].text == main.Car.CARS[i].name and menu._stats.all(func(l): return l[1].value > 0.0 and l[1].value <= 100.0), "%s: %s, grip %s" % [menu._names[0].text, menu._stats[0][0].text, menu._stats[3][0].text])
	var seen := {}
	var next: Button = menu._menu.find_children("*", "Button", true, false).filter(func(b): return b.text == "▶")[0]
	for i in main.Car.garage().size():
		next.pressed.emit()
		seen[main.Car.pick()] = true
	_check(seen.size() == main.Car.garage().size(), "the arrows on the menu go through every car and bike")
	menu._garage_btn.pressed.emit()
	await _frames(3)
	_check(menu.page == "garage" and root.gui_get_focus_owner() == menu._garage_next, "GARAGE opens the garage")
	var view: SubViewport = menu._car_holder.get_parent()
	menu._move.custom_step(5.0) # the camera has arrived
	var cam := view.get_camera_3d()
	var at := cam.unproject_position(Vector3(0, 0.6, 0)) / Vector2(view.size)
	_check(not cam.is_position_behind(Vector3(0, 0.6, 0)) and at.distance_to(Vector2(0.5, 0.6)) < 0.2, "garage camera looks at the car, drawn at %s" % at)
	var order: Array = main.Car.garage()
	var by_kind: Array = order.map(func(i): return [main.Car.STYLES.find(main.Car.spec_of(i).style), main.Car.spec_of(i).top_kmh])
	var sorted: Array = by_kind.duplicate()
	sorted.sort()
	var every: Array = order.duplicate()
	every.sort()
	_check(every == range(main.Car.CARS.size()).filter(func(i): return main.Car.CARS[i]) and every.size() == 21 and by_kind == sorted and by_kind.all(func(k): return k[0] >= 0), "garage order: every car once, by style and then speed")
	main.Car.set_pick(6) # MUSCLE GT, the slowest of the SPORT cars: SHIKRA F6 comes next
	menu._garage_next.pressed.emit()
	_check(menu._names[1].text == "SHIKRA F6" and menu._car_holder.get_child_count() == 2, "garage picker shows %s" % menu._names[1].text)
	for tab in menu._tabs:
		menu._tabs[tab].pressed.emit()
		await _frames(3)
		var off := 0
		for c: Control in menu._garage.find_children("*", "Button", true, false):
			if not screen.encloses(c.get_global_rect()):
				off += 1
		_check(off == 0 and menu._options.get_child_count() == menu.Tuning.PARTS[tab].size(), "garage %s fits the screen" % tab)
	main.Car.set_pick(6)
	menu._tabs.engine.pressed.emit()
	var looks: int = menu._car_holder.find_children("*", "MeshInstance3D", true, false).size()
	menu._options.get_child(2).pressed.emit()
	await _frames(2)
	_check(menu._tune().engine == 2 and menu.Tuning.of(6).engine == 0 and not menu._save.disabled, "STAGE 2 is on trial, SAVE keeps it")
	menu._save.pressed.emit()
	await _frames(2)
	_check(menu.Tuning.of(6).engine == 2 and menu._save.disabled, "SAVE keeps STAGE 2")
	_check(menu._car_holder.find_children("*", "MeshInstance3D", true, false).size() == looks, "an engine upgrade adds nothing to the car")
	menu._tabs.spoiler.pressed.emit()
	menu._options.get_child(2).pressed.emit()
	await _frames(2)
	_check(menu._car_holder.find_child("Spoiler_2", true, false) != null, "a wing on trial is seen on the car")
	menu._garage_next.pressed.emit()
	main.Car.set_pick(6)
	menu._refresh()
	_check(menu._tune() == menu.Tuning.of(6) and menu.Tuning.of(6).spoiler == 0 and menu.Tuning.of(6).engine == 2, "what was not saved is gone with the next car")
	menu._tabs.engine.pressed.emit()
	menu._options.get_child(0).pressed.emit()
	menu._save.pressed.emit()
	_check(menu.Tuning.of(6) == menu.Tuning.unpack(0), "STOCK is saved again")
	menu._back()
	_check(menu.page == "menu", "back in the garage returns to the menu")
	main.Car.set_pick(0)
	menu._free_btn.pressed.emit()
	await _frames(3)
	_check(menu.page == "free" and root.gui_get_focus_owner() == menu._city_btn, "FREE DRIVE asks where")
	menu._back()
	_check(menu.page == "menu", "back on FREE DRIVE returns to the menu")
	menu._long_btn.pressed.emit()
	await _frames(3)
	_check(menu.page == "long" and root.gui_get_focus_owner() == menu._goal_btns[menu.Long.goal] and not menu._go_on.visible, "LONG DRIVE asks how far; there is nothing to go on with yet")
	menu._begin_btn.pressed.emit()
	_check(menu._begin_btn.text.contains("ABBOTTABAD") and menu._goal_text.ABBOTTABAD[0].text == "ISLAMABAD" and menu._goal_text.NARAN[1].text == "139 km", "from Abbottabad it is %s to Naran, and one can go back to Islamabad" % menu._goal_text.NARAN[1].text)
	menu._begin_in(0)
	menu._back()
	_check(menu.page == "menu", "back on LONG DRIVE returns to the menu")
	main = await _settings(menu)
	menu = main.menu
	menu.open("free")
	menu._city_btn.pressed.emit()
	await _frames(3)
	_check(menu.page == "" and not paused and main.story == null, "free drive: running, no story")
	await _frames(4)
	_check(main.cockpit != null and not main.cockpit.visible and main.cockpit._hidden.all(func(n: Node3D) -> bool: return n.layers & 1), "the inside of the car is ready before the first look, and out of sight")
	_check(main.roam and not main._gate.visible and main.city.where(main.car.global_position).x == main.city.TOWN, "free drive starts in the city, no gates")
	await _held_buttons(main)
	menu._back()
	_check(paused and main._pause_ui.visible and not main._hud.visible, "back while driving pauses")
	var cars: Button
	for b: Button in main._pause_ui.find_children("*", "Button", true, false):
		if b.text == "TRAFFIC: MEDIUM":
			cars = b
	var there := []
	for i in 4: # MEDIUM is what one starts with
		cars.pressed.emit()
		var off: bool = main.Gfx.traffic() == 0
		there.append([cars.text, 0 if off else main.get_node("ValleyTraffic").vehicles.size(), 0 if off else main.city.get_node("Traffic").vehicles.size()])
		_check(main.has_node("ValleyTraffic") != off and main.city.has_node("Traffic") != off, "%s works at once" % cars.text)
	_check(there == [["TRAFFIC: HIGH", 10, 48], ["TRAFFIC: OFF", 0, 0], ["TRAFFIC: LOW", 3, 12], ["TRAFFIC: MEDIUM", 5, 24]], "HIGH, OFF, LOW, MEDIUM: vehicles on the valley road and in the city %s" % [there])
	for old: Array in [[true, "MEDIUM"], [false, "OFF"]]: # saved by a version that knew ON and OFF
		main.Gfx._write("traffic", old[0])
		_check(main.Gfx.traffic_name() == old[1], "%s of an older version is %s" % old)
	main.Gfx.set_traffic(2)
	menu._back()
	_check(not paused and main._hud.visible, "back again resumes")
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
	_check(main.cam.global_position.distance_to(main.car.global_position) < 15.0, "the camera stands behind the car under the card")
	menu._back()
	menu._city_btn.pressed.emit()
	await _frames(3)
	_check(main.story == null and main.roam, "free drive after a delivery: back in the city")
	menu.open("menu")
	menu._net_btn.pressed.emit()
	_check(menu.page == "mp" and root.gui_get_focus_owner() == menu.net_menu.host_btn, "MULTIPLAYER opens its page")
	var finder = menu.net_menu._finder
	finder.found = {"TEST": ["127.0.0.1", 1, ["TEST", 1, "HOST", 1, true]]}
	menu.net_menu._fill_list()
	var first_button = menu.net_menu.list.get_child(-1)
	finder.found["TEST"][1] = 2
	menu.net_menu._fill_list()
	_check(first_button == menu.net_menu.list.get_child(-1), "heartbeat keeps the room button")
	finder.found["TEST"][0] = "127.0.0.2"
	menu.net_menu._fill_list()
	var new_button = menu.net_menu.list.get_child(-1)
	_check(new_button.pressed.get_connections().any(func(c): return c.callable.get_bound_arguments() == ["127.0.0.2"]), "join follows the latest host address")
	menu.net_menu.host_btn.pressed.emit()
	var room = menu.Room.current
	for s in range(2, 9):
		room.players[s] = room._player("WWWWWWWWWWWWWW", 4)
	root.size = Vector2i(1280, 720)
	screen.size = Vector2(root.size)
	await _frames(5)
	var cut := 0
	for c: Control in menu.net_menu.pages.room.find_children("*", "Button", true, false) + menu.net_menu._grid.get_children():
		if not screen.encloses(c.get_global_rect()):
			cut += 1
	_check(menu.page == "room" and cut == 0 and menu.net_menu._grid.get_child_count() == 8, "a full room fits the screen")
	var maps := [menu.net_menu._map.text]
	for i in 10:
		menu.net_menu._map_btns[1].pressed.emit()
		await _frames(2)
		maps.append(menu.net_menu._map.text)
	_check(maps == ["MAP: VALLEY", "MAP: CITY", "MAP: FALCON PEAK", "MAP: HIGHWAY", "MAP: CIRCUIT", "MAP: FALCON PASS", "MAP: CHEENAR PASS", "MAP: SHEESHA PASS", "MAP: BARFANI TOP", "MAP: DESERT", "MAP: VALLEY"], "the host picks the map %s" % str(maps))
	var sky := func(times: int) -> Array:
		var read := [menu.net_menu._sky.text]
		for i in times:
			menu.net_menu._sky_btns[1].pressed.emit()
			await _frames(2)
			read.append(menu.net_menu._sky.text)
		return read
	var skies: Array = await sky.call(4)
	_check(skies == ["SKY: DAY", "SKY: NIGHT", "SKY: RAIN", "SKY: FOG", "SKY: DAY"], "...and the sky of a race, without a clock: %s" % str(skies))
	menu.net_menu._kinds[true].pressed.emit()
	await _frames(2)
	_check(not menu.net_menu._laps.visible and room.roaming(), "FREE ROAM has no laps")
	maps = [menu.net_menu._map.text]
	for i in 14:
		menu.net_menu._map_btns[1].pressed.emit()
		await _frames(2)
		maps.append(menu.net_menu._map.text)
	_check(maps[0] == "MAP: LARKHAVEN" and maps[3] == "MAP: ISLAMABAD" and maps[12] == "MAP: HUNZA" and maps[14] == maps[0], "it can begin in fourteen places %s" % str(maps))
	skies = await sky.call(5)
	_check(skies == ["SKY: 24 HOURS", "SKY: DAY", "SKY: NIGHT", "SKY: RAIN", "SKY: FOG", "SKY: 24 HOURS"], "...under a day that goes round, or another sky: %s" % str(skies))
	menu.net_menu._kinds[false].pressed.emit()
	await _frames(2)
	_check(room.track == 0 and room.sky == "DAY", "back to a race: the clock is gone")
	var laps := [menu.net_menu._laps.text]
	for i in 4:
		menu.net_menu._laps.pressed.emit()
		await _frames(2)
		laps.append(menu.net_menu._laps.text)
	_check(menu.net_menu._laps.visible and laps == ["LAPS: 1", "LAPS: 2", "LAPS: 3", "LAPS: 5", "LAPS: 1"], "the host picks the laps %s" % str(laps))
	menu.net_menu._map_btns[1].pressed.emit()
	await _frames(2)
	_check(not menu.net_menu._laps.visible, "no laps on a road that does not come back")
	menu.net_menu._map_btns[0].pressed.emit()
	await _frames(2)
	room.hosting = false
	menu.net_menu.show_page("room") # as when a guest comes in
	menu.net_menu._map_btns[0].pressed.emit()
	await _frames(2)
	_check(room.track == 0 and not menu.net_menu._map_btns[0].visible and not menu.net_menu._sky_btns[0].visible and not menu.net_menu._kinds[true].visible and menu.net_menu._laps.visible and menu.net_menu._laps.disabled, "a guest only sees it")
	room.hosting = true
	menu._back()
	_check(menu.page == "mp" and menu.Room.current == null, "back in the room leaves it")
	menu._back()
	_check(menu.page == "menu", "back on MULTIPLAYER returns to the menu")
	menu._back()
	_check(menu.page == "start", "back on the menu returns to start")
	# there and back: the desert is a scene of its own
	menu._desert_btn.pressed.emit()
	await _frames(8)
	main = current_scene
	menu = main.menu
	_check(main.desert != null and main.city == null and menu.page == "" and not paused and main.story == null and main.roam, "DESERT loads the desert and drives")
	_check(absf(main._radial_off(main.car.global_position)) < 6.0 and not main.lap_label.visible, "on its road, no gates or score")
	_check(main._pause_ui.find_children("*", "Button", true, false).any(func(b): return b.text == "MAP: DESERT"), "the pause screen names the map")
	menu.open("free")
	_check(root.gui_get_focus_owner() == menu._desert_btn, "back at the choice, DESERT is the one in use")
	menu._north_btn.pressed.emit()
	await _frames(8)
	main = current_scene
	menu = main.menu
	_check(main.north != null and main.city == null and main.story == null and main.roam and absf(main._radial_off(main.car.global_position)) < 6.0, "NORTHERN ROAD loads the mountains and drives")
	menu.open("free")
	_check(root.gui_get_focus_owner() == menu._north_btn, "back at the choice, NORTHERN ROAD is the one in use")
	menu._isb_btn.pressed.emit()
	_check(menu.page == "pak" and root.gui_get_focus_owner() == menu._pak_btns.islamabad, "ISLAMABAD TO HUNZA asks where on that road")
	menu._pak_btns.babusar.pressed.emit()
	await _frames(8)
	main = current_scene
	menu = main.menu
	_check(main.map_name == "babusar" and main.own.title() == "BABUSAR TOP" and main.roam and not main.own.lost(main.car.global_position), "BABUSAR TOP loads and drives")
	menu.open("pak")
	_check(root.gui_get_focus_owner() == menu._pak_btns.babusar, "back at the choice, BABUSAR TOP is the one in use")
	menu._pak_btns.islamabad.pressed.emit()
	await _frames(8)
	main = current_scene
	menu = main.menu
	_check(main.map_name == "islamabad" and main.city == null and main.story == null and main.roam and not main.own.lost(main.car.global_position), "ISLAMABAD loads its streets and drives")
	menu.open("free")
	_check(root.gui_get_focus_owner() == menu._isb_btn, "back at the choice, ISLAMABAD is the one in use")
	menu.open("long")
	menu._goal_btns.HARIPUR.pressed.emit()
	await _frames(8)
	main = current_scene
	menu = main.menu
	_check(main.map_name == "islamabad" and main.roam and main.lap_label.visible and main.lap_label.text.begins_with("HARIPUR  8") and main.car.spec.calm > 1.0, "LONG DRIVE to HARIPUR begins in Islamabad: %s" % main.lap_label.text)
	menu.open("long")
	menu._begin_in(2)
	menu._goal_btns.BALAKOT.pressed.emit()
	await _frames(8)
	main = current_scene
	menu = main.menu
	_check(main.map_name == menu.Long.place_at(269400.0) and main.own.loading(main.car.global_position).begins_with("BALAKOT  7") and main.own.facing < 0.0, "from Naran down to Balakot: %s, %s" % [main.map_name, main.own.loading(main.car.global_position)])
	DirAccess.remove_absolute(menu.Long.FILE)
	await create_timer(10.5, false).timeout
	_check(absf(menu.Long.kept().get("m", 0.0) - 269400.0) < 300.0, "ten seconds on the road and the place is kept, without a pause: %s" % menu.Long.kept())
	var cfg := ConfigFile.new()
	for k: Array in [["m", 63400.0], ["way", -1], ["goal", "HARIPUR"]]:
		cfg.set_value("long", k[0], k[1])
	cfg.save(menu.Long.FILE)
	menu.open("long")
	_check(menu._go_on.visible and root.gui_get_focus_owner() == menu._go_on, "there is a drive to go on with: %s" % menu._go_on_sub.text)
	menu._go_on.pressed.emit()
	await _frames(8)
	main = current_scene
	menu = main.menu
	_check(main.map_name == menu.Long.place_at(63400.0) and main.own.loading(main.car.global_position) == "HARIPUR  25 km", "CONTINUE goes on from there: %s, %s" % [main.map_name, main.own.loading(main.car.global_position)])
	menu.open("menu")
	menu._story_btn.pressed.emit()
	await _frames(8)
	main = current_scene
	menu = main.menu
	_check(not menu.Long.long and main.car.spec.calm == 1.0, "after it the car drives as ever")
	_check(main.desert == null and main.city != null and main.story != null and main._gate.visible, "STORY after the desert: the valley with its gates")
	print("PASS" if ok else "FAIL")
	quit()
