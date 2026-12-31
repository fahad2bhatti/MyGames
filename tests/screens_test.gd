extends SceneTree
# Every menu page fits old small phones, tablets and very long phones, and a resting menu draws no 3D.
#   godot --headless --path . --script res://tests/screens_test.gd

var ok := true

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _out(page: Control) -> Array:
	var screen := Rect2(Vector2(-1, -1), Vector2(root.size) + Vector2(2, 2))
	return page.find_children("*", "Control", true, false).filter(func(c): return (c is Button or c is Label) and c.is_visible_in_tree() and not screen.encloses(c.get_global_rect())).map(func(c): return c.text)

func _run() -> void:
	load("res://scripts/gfx.gd")._top = 90 # a phone with a fast screen: SETTINGS has one row more
	for size: Vector2i in [Vector2i(800, 480), Vector2i(1024, 768), Vector2i(1280, 720), Vector2i(1600, 720), Vector2i(2520, 1080)]:
		root.size = size
		change_scene_to_file("res://scenes/main.tscn")
		await _frames(5)
		var menu = current_scene.menu
		var bad := {}
		menu.Car.set_pick(17) # the longest name
		for tab in menu.TABS:
			menu._tab = tab
			menu.open("garage")
			await _frames(3)
			menu._options.get_child(1).pressed.emit() # SAVE lights up
			await _frames(2)
			bad["garage " + tab] = _out(menu._garage)
		for p in ["start", "menu", "free", "pak", "long", "mp", "settings"]:
			menu.open(p)
			await _frames(3)
			bad[p] = _out({start = menu._start, menu = menu._menu, free = menu._free, pak = menu._pak, long = menu._long, mp = menu.net_menu.pages.mp, settings = menu.settings_menu.page}[p])
		var room = menu.Room.enter(self)
		room.set_physics_process(false) # nobody to talk to
		room.hosting = true
		room.me = 1
		room.code = "WWWWW"
		room.track = 4 # a lapped one: the LAPS button is there
		for s in range(1, 9):
			room.players[s] = room._player("WWWWWWWWWWWWWW", 17)
		menu.open("room")
		await _frames(3)
		bad.room = _out(menu.net_menu.pages.room)
		room.set_track(menu.Room.Tracks.NAMES.find("PASSU CONES")) # the longest name of a place
		await _frames(3)
		bad["room, free roam"] = _out(menu.net_menu.pages.room)
		for p in bad.keys():
			if bad[p].is_empty():
				bad.erase(p)
		_check(bad.is_empty(), "%dx%d: everything on the screen %s" % [size.x, size.y, bad if bad else ""])
		menu.open("menu")
		var stage: SubViewport = menu._stage.get_child(0)
		await _frames(2)
		var drawn := stage.render_target_update_mode != SubViewport.UPDATE_DISABLED
		await create_timer(menu.STILL + 0.3).timeout
		_check(drawn and stage.render_target_update_mode == SubViewport.UPDATE_DISABLED, "the showroom is drawn on a change, then rests")
	print("PASS" if ok else "FAIL")
	quit()
