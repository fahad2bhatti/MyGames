extends SceneTree
# A map of the multiplayer race: road under the whole line, nothing on it, every place of the grid on the road, and an autopilot
# that drives it from the grid through every gate to the finish.
#   godot --headless --fixed-fps 60 --path . --script res://tests/tracks_test.gd -- 0 [laps]
#   (VALLEY; 1 CITY, 2 FALCON PEAK, 3 HIGHWAY, 4 CIRCUIT, 5 FALCON PASS, 6 CHEENAR, 7 SHEESHA, 8 BARFANI, 9 DESERT)

const Room := preload("res://scripts/room.gd")
const Tracks := preload("res://scripts/net_tracks.gd")
var ok := true
var main: Node
var car: RigidBody3D

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _down(p: Vector3) -> Dictionary:
	return main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0.013, 3.0, 0.017), p + Vector3(0.013, -4.0, 0.017), 0xffffffff, [car.get_rid()]))

func gates_at(race: Node, k: int) -> int:
	return race.gates[k]

func _set_map(name: String) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", name)
	cfg.save("user://map.cfg")

func _run() -> void:
	var track := int(OS.get_cmdline_user_args()[0])
	var laps := maxi(int(OS.get_cmdline_user_args()[1]), 1) if OS.get_cmdline_user_args().size() > 1 else 1
	_set_map(Tracks.map_of(track))
	var room := Room.enter(self)
	room.hosting = true # a room for one, without the network
	room.me = 1
	for s in range(1, 9):
		room.players[s] = room._player("P%d" % s, 0)
		room.players[s].racing = true
	room.track = track
	room.laps = laps
	room.phase = "race"
	room.set_physics_process(false)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	if main.story:
		main.story.free()
		main.story = null
	paused = false
	car = main.car
	main.start_race()
	var race = main.race
	var line: PackedVector3Array = race.line
	for i in 5:
		await physics_frame
	var length := 0.0
	var gap := 0.0
	for i in line.size() - 1:
		length += line[i].distance_to(line[i + 1])
		gap = maxf(gap, line[i].distance_to(line[i + 1]))
	var lap: int = race._track.lap
	var one := 0.0
	for i in range(Tracks.START, Tracks.START + lap):
		one += line[i].distance_to(line[i + 1])
	var good: bool = one > 1500.0 and one < 8000.0 and line.size() == Tracks.START + laps * lap + 1 if Tracks.loops(track) else length > 3000.0 and length < 5000.0 and lap == 0
	_check(good and gap < 8.0, "%s: %.0f m, a lap of %.0f m, %d gates" % [Tracks.NAMES[track], length, one, race.gates.size()])
	var bad := []
	var box := PhysicsShapeQueryParameters3D.new()
	box.shape = BoxShape3D.new()
	box.shape.size = Vector3(2.4, 1.0, 5.0)
	box.exclude = [car.get_rid()]
	for i in line.size():
		var hit := _down(line[i])
		if hit.is_empty() or absf(hit.position.y - line[i].y) > 0.25:
			bad.append(["ground", i, line[i].snappedf(0.1), hit.get("position", Vector3.ZERO).y])
		var f: Vector3 = race._along(i)
		var x := Vector3.UP.cross(f).normalized()
		box.transform = Transform3D(Basis(x, f.cross(x), f), line[i] + Vector3.UP * 1.2)
		for b in main.get_world_3d().direct_space_state.intersect_shape(box, 4):
			bad.append(["in the way", i, line[i].snappedf(0.1), b.collider.name])
	_check(bad.is_empty(), "road under the whole line and nothing on it %s" % str(bad.slice(0, 6)))
	if track == 1:
		var open := []
		var walls: Array = race._track.closed
		for w: Array in walls:
			var out := Vector3(w[1].x, 0, w[1].y)
			for side in [-0.95, -0.5, 0.0, 0.5, 0.95]:
				var from: Vector3 = w[0] + out.cross(Vector3.UP) * w[2] * side + Vector3.UP * 0.8
				var hit: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from - out * 3.0, from + out * 3.0))
				if hit.is_empty():
					open.append(from.snappedf(0.1))
			for p in line:
				var d := Vector2(p.x - w[0].x, p.z - w[0].z)
				if absf(d.dot(w[1])) < 6.0 and absf(d.cross(w[1])) < w[2] + 1.5:
					open.append(["on the route", p.snappedf(0.1)])
		_check(walls.size() > 15 and open.is_empty(), "%d walls close every other street %s" % [walls.size(), str(open.slice(0, 5))])
	bad.clear()
	for k in 8:
		race.put_car(Tracks.START - 2 - 2 * (k / 2), race._track.grid if k % 2 else -race._track.grid, 0.0)
		car.frozen = true
		var from := car.global_position
		for i in 40:
			await physics_frame
		var off := Vector2(car.global_position.x - from.x, car.global_position.z - from.z).length()
		var w := 0
		for h in car._hub_y:
			w += int(h.is_in_contact() and not main._on_dirt(h))
		if off > 0.5 or w < 4 or car.global_basis.y.y < 0.95:
			bad.append([k, off, w, car.global_basis.y.y])
	_check(bad.is_empty(), "all 8 places on the grid stand still on the road %s" % str(bad))

	room.go_at = Time.get_ticks_msec() - 1
	car.frozen = false
	for trouble: String in ["lost", "on its roof", "stuck", "thrown to nowhere"]:
		race.put_car(Tracks.START + 40, 2.0 if trouble == "stuck" else 0.0, 0.0)
		main._cp_next = 1
		car.frozen = false
		if trouble == "lost":
			car.global_position += Vector3(0, 60, 0) + 150.0 * race._along(Tracks.START + 40).cross(Vector3.UP).normalized()
		elif trouble == "on its roof":
			car.global_basis = car.global_basis.rotated(car.global_basis.z.normalized(), PI)
		elif trouble == "stuck":
			car.throttle_override = 1.0
		else:
			car.linear_velocity = Vector3(NAN, 0, 0)
		for i in 60 * 7:
			if trouble == "stuck":
				car.linear_velocity = Vector3.ZERO # something holds it
			await physics_frame
			if i > 5 and race._flat_dist(car.global_position, Tracks.START + 40) < 3.0 and car.global_basis.y.y > 0.9 and trouble != "stuck":
				break
		car.throttle_override = 0.0
		for i in 60:
			await physics_frame
		var d: float = car.global_position.distance_to(line[Tracks.START + 40])
		_check(d < (1.0 if trouble == "stuck" else 6.0) and car.global_basis.y.y > 0.9, "%s: back on the route, %.1f m from where it was" % [trouble, d])
	race.put_car(gates_at(race, 0) - 2, 0.0, 60.0) # the phone stands still for a second, the car is 60 m on
	car.global_position += line[gates_at(race, 0) + 8] - line[gates_at(race, 0) - 2] # by the road: it bends
	var before: int = main._cp_next
	await process_frame
	await process_frame
	_check(main._cp_next == before + 1, "a gate jumped over in one slow frame still counts")
	main._cp_next = 1
	main._move_gate()
	race.put_car(Tracks.START - 2, 0.0, 0.0)
	room.go_at = Time.get_ticks_msec() - 1
	car.frozen = false
	var at := 0
	var t := 0
	var stuck := 0
	var top := 0.0
	var seen := [0]
	while race._done == 0 and t < 60 * 420 * laps:
		var p := car.global_position
		for k in range(at, mini(at + 12, line.size())):
			if p.distance_squared_to(line[k]) < p.distance_squared_to(line[at]):
				at = k
		var v := car.linear_velocity.length()
		var want := 32.0
		for k in range(at, mini(at + 16, line.size() - 3)): # slow down for the bends ahead
			var a := line[k + 1] - line[k]
			var b := line[k + 3] - line[k + 2]
			var r := 12.0 / maxf(absf(Vector2(a.x, a.z).angle_to(Vector2(b.x, b.z))), 0.001)
			want = minf(want, sqrt(6.0 * r + 2.0 * 5.0 * (k - at) * 6.0))
		var aim := line[mini(at + 1 + int(v / 9.0), line.size() - 1)] - p
		if at >= line.size() - 4:
			aim = race._along(line.size() - 1)
		var f := Vector2(car.global_basis.z.x, car.global_basis.z.z)
		car.steer_override = clampf(-f.angle_to(Vector2(aim.x, aim.z)) * 4.0, -1.0, 1.0)
		car.throttle_override = 1.0 if v < want else 0.01
		car.brake_override = 1.0 if v > want + 2.0 else 0.0
		if main._cp_next != seen[-1]:
			seen.append(main._cp_next)
		top = maxf(top, v)
		stuck = stuck + 1 if v < 1.0 else 0
		if stuck > 300:
			break
		t += 1
		await physics_frame
	_check(race._done > 0, "driven to the finish in %.0f s, %.0f km/h at most; at point %d of %d %s, gate %d" % [t / 60.0, top * 3.6, at, line.size(), str(car.global_position.snappedf(0.1)), main._cp_next])
	_check(car.global_position.distance_to(line[-1]) < 12.0, "the race ends at the chequered line")
	if Tracks.loops(track):
		_check(t / 60.0 > laps * one / 40.0, "all %d laps were driven" % laps)
	main.end_race()
	Room.drop()
	_set_map("open") # the next test reads it
	print("PASS" if ok else "FAIL")
	quit()
