extends SceneTree
# GRAPHICS LOW: in how many pieces the biggest map stands. Godot lists the buffers of all new MultiMeshes at once on the stack of the
# render thread, 56 bytes each; on a phone that is 1 MB. 20,650 of them closed the game on a Redmi while LONG DRIVE loaded (2027-01-01).
#   godot --headless --path . --script res://tests/pieces_test.gd
const MOST := 12000 # 0.67 MB

func _initialize() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", "islamabad")
	cfg.save("user://map.cfg")
	load("res://scripts/gfx.gd").set_high(false)
	root.add_child(load("res://scenes/main.tscn").instantiate())
	await process_frame
	var n := root.find_children("*", "MultiMeshInstance3D", true, false).size()
	var ok := n > 1000 and n < MOST
	print("  %s Islamabad on LOW: %d MultiMeshes, at most %d" % ["ok  " if ok else "FAIL", n, MOST])
	print("PASS" if ok else "FAIL")
	quit()
