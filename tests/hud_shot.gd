extends "res://tests/pak_test.gd"
# Pictures of the driving screen (needs a window): ... --script res://tests/hud_shot.gd -- shot l24 <folder>
func _initialize() -> void:
	load("res://scripts/long.gd").long = true
	super()

func _shot() -> void:
	main.hour = 10.0
	for view: Array in [["chase", 0, false, false], ["open", 0, true, false], ["inside", 3, true, false], ["sim", 0, false, true]]:
		if paused: # the window has lost the focus
			main._set_paused(false)
		main.Settings.set_sim(view[3])
		main.cam_mode = view[1]
		main._show_inside(view[1] == 3)
		main._more_btn.button_pressed = view[2]
		for f in 40:
			if paused:
				main._set_paused(false)
			await process_frame
		root.get_texture().get_image().save_png(part[2].path_join("hud_%s.png" % view[0]))
