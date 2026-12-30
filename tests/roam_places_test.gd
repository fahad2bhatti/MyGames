extends SceneTree
# FREE ROAM in every place it can begin: eight cars on the road there, no traffic, the sky of the host. And GO TO a friend far
# along the road from Islamabad to the north, where the lands lie over each other.
#   godot --headless --fixed-fps 60 --path . --script res://tests/roam_places_test.gd -- 0 6     (from..to of the places)  |  goto

const Room := preload("res://scripts/room.gd")
const Roam := preload("res://scripts/net_roam.gd")
const Tracks := Room.Tracks
var ok := true
var main: Node
var room: Node

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _steps(n: int) -> void:
	for i in n:
		await physics_frame

func _begin(track: int, sky: String) -> void: # a drive for two, without the network
	room = Room.enter(self)
	room.set_physics_process(false)
	room.hosting = true
	room.me = 1
	for s in range(1, 9):
		room.players[s] = room._player("P%d" % s, 0)
		room.players[s].merge({racing = s < 3, loaded = true}, true)
	room.set_track(track)
	room.set_sky(sky)
	room.phase = "race"
	room.round_n = 1
	room.entered = 1
	room.go_at = Time.get_ticks_msec()
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", Tracks.map_of(track))
	cfg.save("user://map.cfg")
	var menu := load("res://scripts/menu.gd")
	menu.page = ""
	menu.mode = "net"
	change_scene_to_file("res://scenes/main.tscn")
	for i in 10:
		await process_frame
	main = current_scene

func _stands() -> String: # "" = on its wheels on a road, and at rest
	var car: VehicleBody3D = main.car
	var wheels := car.get_children().filter(func(w: Node) -> bool: return w is VehicleWheel3D and w.is_in_contact())
	var road := wheels.filter(func(w: VehicleWheel3D) -> bool: return not main._on_dirt(w)).size()
	return "" if wheels.size() == 4 and road == 4 and car.global_basis.y.y > 0.9 and car.linear_velocity.length() < 1.5 else \
		"%d wheels down, %d on the road, up %.2f, %.1f m/s at %s" % [wheels.size(), road, car.global_basis.y.y, car.linear_velocity.length(), car.global_position]

func _run() -> void:
	var a := OS.get_cmdline_user_args()
	if a[0] == "goto":
		await _go_to()
	else:
		for k in range(int(a[0]), int(a[1])):
			await _place(Tracks.ROAM + k, Tracks.SKIES[k % Tracks.SKIES.size()])
	main.menu.open("menu") # leaves the room
	print("PASS" if ok else "FAIL")
	quit()

func _place(track: int, sky: String) -> void:
	await _begin(track, sky)
	var where := "%s, %s" % [Tracks.NAMES[track], sky]
	_check(main.map_name == Tracks.map_of(track) and main.roam and main.race.get_script() == Roam and main.race.ghosts.size() == 1, "%s: a drive together" % where)
	_check(main.find_children("*Traffic", "", true, false).is_empty(), "   no traffic")
	var mode: String = {"24 HOURS": main.weather.names()[0], "DAY": main.weather.names()[0]}.get(sky, sky)
	var hour: float = {"24 HOURS": 8.0, "NIGHT": 0.5}.get(sky, 10.0)
	_check(main.weather.mode == mode and main.hour >= hour and main.hour < hour + (1.5 if sky == Tracks.CLOCK else 0.001), "   weather %s at %.2f" % [main.weather.mode, main.hour])
	_check(main.weather.dark() == (sky == "NIGHT"), "   dark only at night")
	var at := []
	var bad := ""
	for s in range(1, 9): # each phone puts its own car down
		room.me = s
		room.players[s].racing = true
		main.end_race()
		main._restart()
		main.start_race()
		await _steps(100)
		var how := _stands()
		if how:
			bad += "\n         car %d: %s" % [s, how]
		at.append(main.car.global_position)
	var gap := INF
	for i in 8:
		for j in i:
			gap = minf(gap, at[i].distance_to(at[j]))
	_check(bad == "" and gap > 6.0, "   eight cars on the road, %.1f m apart or more%s" % [gap, bad])
	room.me = 1

func _go_to() -> void:
	await _begin(Tracks.NAMES.find("ISLAMABAD", Tracks.ROAM), "DAY")
	var Places: GDScript = load("res://scripts/pak_data.gd")
	var g: Node3D = main.race.ghosts[2]
	g.set_process(false)
	g.visible = true
	for t: Array in [["hunza", 0.5, 1], ["babusar", 0.4, -1], ["babusar", 0.8, 1], ["islamabad", 0.0, 1], ["motorway", 0.5, 1]]: # place, how far along its road, which way
		var at: Vector3
		var f: Vector3
		if t[0] == "islamabad":
			var town: Array = load("res://scripts/islamabad.gd").START
			at = town[0]
			f = Vector3(town[1].x, 0, town[1].y).normalized()
		else:
			var line: PackedFloat32Array = Places.ROADS[t[0]]
			var i := int(line.size() / 2 * t[1])
			at = Vector3(line[2 * i], 0, line[2 * i + 1])
			f = Vector3(line[2 * i + 2 * t[2]] - at.x, 0, line[2 * i + 1 + 2 * t[2]] - at.z).normalized()
		g.region = Roam.CHAIN.find(t[0]) + 1
		g.global_transform = Transform3D(Basis(Vector3.UP.cross(f), Vector3.UP, f), at)
		var far: bool = not main.regions.built.has(t[0])
		var from := Time.get_ticks_msec()
		var most := 0
		main.race.go_to(2)
		await _steps(3)
		_check(not far or main.race.goal == 2 and "LOADING" in main.lap_label.text, "to %s: %s" % [t[0], main.lap_label.text if far else "is here already"])
		while main.race.goal and Time.get_ticks_msec() - from < 60000:
			most = maxi(most, main.regions.built.size() + int(main.regions._work != null))
			await process_frame
		var took := (Time.get_ticks_msec() - from) / 1000.0
		await _steps(120)
		var d := Vector2(main.car.global_position.x - at.x, main.car.global_position.z - at.z).length()
		var how := _stands()
		_check(main.map_name == t[0] and how == "" and d > 5.0 and d < 45.0 and main.car.global_basis.z.dot(f) > 0.5, "   after %.1f s in %s, %.0f m from the friend, facing %.2f %s" % [took, main.map_name, d, main.car.global_basis.z.dot(f), how])
		_check(most <= 3, "   at most %d places in the memory" % most)
