extends "res://tests/long_test.gd"
# The 4x4 stand in LONG DRIVE at NARAN (l32): its board stands beside the road, its button waits for a stopped car,
# NEXT goes on to another 4x4, and taking one keeps the old number in user://stand.cfg.
#   godot --headless --fixed-fps 60 --path . --script res://tests/stand_test.gd

const STAND_FILE := "user://stand.cfg"

func _initialize() -> void:
	part = PackedStringArray(["stand", "l32"])
	Long.long = true
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", "l32")
	cfg.save("user://map.cfg")
	Car.set_pick(6) # MUSCLE GT, not a 4x4: the old number that has to be kept
	if FileAccess.file_exists(STAND_FILE):
		DirAccess.remove_absolute(STAND_FILE)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()

func _stand() -> void:
	await process_frame
	var keep := FileAccess.get_file_as_bytes(Long.FILE) if FileAccess.file_exists(Long.FILE) else PackedByteArray()
	var stand: Node3D = land.find_child("CarStand", true, false)
	_check(stand != null and stand.get_parent() == land, "a 4x4 stand stands in l32")
	if stand == null:
		return
	var named := false
	for l: Node in land._side.find_children("*", "Label3D", true, false):
		var t: String = (l as Label3D).text
		if "4X4 STAND" in t and "CHANGE CAR" in t:
			named = true
	_check(named, "its board says 4X4 STAND / CHANGE CAR")
	var btn: Button = stand.button
	var nxt: Button = stand.next_btn
	_check(btn != null and nxt != null, "the stand has its buttons")
	if btn == null or nxt == null:
		return
	car.freeze = false
	await physics_frame # or the thaw stops it again
	# driving past it: the button stays away
	var i: int = stand.road_i
	main._set_car(land.on(i, -2.0), land._lane(i, 1)[1], 12.0, 0.0)
	car._prev_h = car.linear_velocity # or car.gd undoes it as a physics glitch
	for f in 20:
		await physics_frame
	_check(car.linear_velocity.length() > 5.0 and not btn.visible, "the button is hidden while driving past (%.0f m/s)" % car.linear_velocity.length())
	# standing beside it
	main._set_car(land.on(i, -2.0), land._lane(i, 1)[1], 0.0, 0.0)
	car.freeze = true
	car.linear_velocity = Vector3.ZERO
	await process_frame
	await process_frame
	_check(btn.visible and btn.text == "TAKE SEHRA 4X4" and nxt.visible, "the button names the car when standing beside it")
	var choices: Array = stand._choices
	_check(choices.size() > 1 and Car.spec_of(choices[0]).name == "SEHRA 4X4", "SEHRA 4X4 is offered first")
	nxt.pressed.emit()
	_check(stand._choice == 1 and Car.spec_of(choices[1]).awd and Car.spec_of(choices[1]).style in ["OFF-ROAD", "SUV"], "NEXT goes on to another 4x4")
	while stand._choice != 0:
		nxt.pressed.emit()
	var before: int = Car.pick()
	btn.pressed.emit()
	var c := ConfigFile.new()
	var got: bool = c.load(STAND_FILE) == OK
	_check(got and int(c.get_value("stand", "old", -1)) == before, "taking a 4x4 keeps the old number %d" % before)
	_check(Car.spec_of(Car.pick()).awd and Car.spec_of(Car.pick()).style in ["OFF-ROAD", "SUV"] and Car.pick() == choices[0], "and picks an awd off-road 4x4")
	if FileAccess.file_exists(STAND_FILE):
		DirAccess.remove_absolute(STAND_FILE)
	if keep:
		var f := FileAccess.open(Long.FILE, FileAccess.WRITE)
		f.store_buffer(keep)
		f.close()
	elif FileAccess.file_exists(Long.FILE):
		DirAccess.remove_absolute(Long.FILE)
