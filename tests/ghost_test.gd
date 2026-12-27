extends SceneTree
# Another player's car over a bad network: no jerks, no junk accepted.  godot --headless --path . --script res://tests/ghost_test.gd

const Ghost := preload("res://scripts/ghost_car.gd")
var ok := true

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _path(t: float) -> Vector3: # weaving at 60 m/s over a hill
	return Vector3(sin(t * 1.5) * 3.0, sin(t * 0.5) * 4.0, t * 60.0)

func _state(sender: Node3D, t: float) -> PackedByteArray:
	sender.linear_velocity = (_path(t + 0.01) - _path(t - 0.01)) / 0.02
	var z: Vector3 = sender.linear_velocity.normalized()
	var x := Vector3.UP.cross(z).normalized()
	sender.global_transform = Transform3D(Basis(x, z.cross(x), z), _path(t))
	return Ghost.pack(int(t * 1000.0), sender, 3)

func _drive(sender: Node3D, ghost: Node3D, live: bool) -> void:
	seed(4)
	var wire: Array = [] # [arrives at ms, bytes]
	for i in 600: # 30 s at 20 a second, 100 +-20 ms late, 2 % lost
		if randf() > 0.02:
			wire.append([i * 50.0 + 100.0 + randf_range(-20.0, 20.0), _state(sender, i * 0.05)])
	wire.sort_custom(func(a, b): return a[0] < b[0])
	var last := Vector3.INF
	var step := Vector3.INF
	var jerk := 0.0
	var turn := 0.0
	var facing := Vector3.ZERO
	var off := 0.0
	for f in 1750: # 29 s of 60 fps
		var now := f * 1000.0 / 60.0
		while not wire.is_empty() and wire[0][0] <= now:
			ghost.push(wire.pop_front()[1], int(now))
		ghost.advance(now, 1.0 / 60.0)
		var p: Vector3 = ghost.global_position
		if f > 180: # the clock has settled
			jerk = maxf(jerk, (p - last - step).length())
			turn = maxf(turn, rad_to_deg(facing.angle_to(ghost.global_basis.z)))
			off = maxf(off, p.distance_to(_path(p.z / 60.0)))
		step = p - last if last != Vector3.INF else Vector3.ZERO
		last = p
		facing = ghost.global_basis.z
	_check(jerk < 0.25, ("near us, " if live else "") + "smooth: a frame's step changes by at most %.3f m (1 m a frame)" % jerk)
	_check(turn < 1.0, "turns at most %.2f deg in a frame" % turn)
	_check(off < 0.3, "at most %.2f m off the driven line" % off)
	var late: float = 1749 / 60.0 - last.z / 60.0
	_check(late > (0.05 if live else 0.15) and late < (0.13 if live else 0.3), "drawn %.2f s late" % late)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var sender := Ghost.new() # any car.gd
	var ghost := Ghost.new()
	ghost.spec = Ghost.spec_of(6)
	root.add_child(sender)
	root.add_child(ghost)
	await process_frame
	_check(ghost.collision_layer == 0 and ghost.collision_mask == 0 and ghost.freeze, "cannot touch anything")
	_drive(sender, ghost, false)
	var close := Ghost.new()
	close.spec = Ghost.spec_of(6)
	root.add_child(close)
	close.live = true
	_drive(sender, close, true)
	close.free()
	var again := Ghost.new() # the far end of the world, and a player who comes back with a new clock
	again.spec = Ghost.spec_of(6)
	root.add_child(again)
	sender.linear_velocity = Vector3.ZERO
	sender.global_position = Vector3(-300, 10, -27200)
	_check(again.push(Ghost.pack(90000, sender, 0), 100000), "a car in the desert is seen")
	sender.global_position = Vector3(0, 10, 0)
	_check(not again.push(Ghost.pack(89000, sender, 0), 100050), "a packet that comes late is not used")
	_check(again.push(Ghost.pack(200, sender, 0), 100100), "a player who has started anew is followed")
	again.advance(100300.0, 0.016)
	_check(again.global_position.distance_to(Vector3(0, 10, 0)) < 0.1, "...and stands where he is now")
	again.free()
	_check(ghost.gate == 3, "carries the gate count")

	var good := _state(sender, 40.0)
	var nan := good.duplicate()
	nan.encode_float(4, NAN)
	var far := good.duplicate()
	far.encode_float(8, 1e30)
	_check(not ghost.push(nan, 40000) and not ghost.push(far, 40000) and not ghost.push(good.slice(0, 20), 40000) and not ghost.push(PackedByteArray(), 40000), "junk refused")
	# respawn: a jump, not a slide across the map
	var here := _state(sender, 50.0)
	var there := here.duplicate()
	there.encode_u32(0, 50050)
	there.encode_float(4, 500.0)
	ghost.push(here, 50100)
	ghost.push(there, 50150)
	var between := 0
	for ms in range(50100, 50500, 5):
		ghost.advance(ms, 0.005)
		if ghost.global_position.x > 20.0 and ghost.global_position.x < 480.0:
			between += 1
	_check(between == 0 and absf(ghost.global_position.x - 500.0) < 20.0, "a respawn jumps")
	var fast := 400.0 / 3.6 # m/s, SHAHEEN V12 towards a standing car
	_check(load("res://scripts/net_race.gd").NEAR / fast * 60.0 >= Ghost.DELAY, "the delay is gone before the fastest car gets here")
	print("PASS" if ok else "FAIL")
	quit()
