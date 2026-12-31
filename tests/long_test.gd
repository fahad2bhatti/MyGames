extends "res://tests/pak_test.gd"
# LONG DRIVE (scripts/long.gd): the whole real road from Islamabad to Babusar Top. What pak_test.gd asks of its places, and that one goes
# over from one into the next at full speed without a jolt, though the world then counts from somewhere else.
#   godot --headless --fixed-fps 60 --path . --script res://tests/long_test.gd -- all     (what the tool made fits together)
#   ... -- road l05      (one place)
#   ... -- cross l05 1   (over the border into the next one, 1 north, -1 south)
#   ... -- drive l05 1 | exit l04 | rest l05 | toll l04
#   ... -- menu          (stop, go on from there)
#   ... -- car           (how the SUV drives here: 0-100, brakes, bends)
#   ... -- bend          (no car of the garage loses its tail when a steering key is held)
const Long := preload("res://scripts/long.gd")
const Car := preload("res://scripts/car.gd")

func _initialize() -> void:
	if part.is_empty() or part[0] in ["all", "menu", "car", "bend"]:
		part = PackedStringArray([part[0] if part else "all", "l16" if part and part[0] == "menu" else "l02"])
	Long.long = true
	super()

func _all() -> void:
	var all := Long.order()
	var bad := []
	for k in all.size():
		var d: Dictionary = Long.Real.PLACES[all[k]]
		if k and absf(d.along - Long.Real.PLACES[all[k - 1]].along - (Long.Real.PLACES[all[k - 1]].points - 1) * 3.0) > 0.1:
			bad.append([all[k], "begins elsewhere than the one before it ends"])
		for v: float in [d.origin.x, d.origin.y]:
			if fposmod(v, 10000.0) != 0.0:
				bad.append([all[k], "its origin breaks the pattern of the ground"])
	_check(bad.is_empty(), "%d places, one after the other %s" % [all.size(), bad])
	var last: Dictionary = Long.Real.PLACES[all[-1]]
	var length: float = last.along + (last.points - 1) * 3.0
	_check(absf(length - 332200.0) < 500.0, "%.1f km from Islamabad to Babusar Top" % (length / 1000.0)) # 342 km on the map: tight hairpins are drawn wider
	for t: Array in Long.TOWNS: # where the exits really are
		for nm: String in all:
			for e: Dictionary in Long.Real.PLACES[nm].get("exits", []):
				if e.name == t[0]:
					_check(absf(Long.Real.PLACES[nm].along + e.at * 3.0 - t[1]) < 150.0, "%s is left for at km %.1f" % [t[0], t[1] / 1000.0])
	_check(Long.place_at(0.0) == "l01" and Long.place_at(1e9) == all[-1] and Long.place_at(last.along + 1.0) == all[-1], "every kilometre has its place")

func _cross() -> void:
	var way := int(part[2])
	var here: String = main.map_name
	var to: String = (land.ends + land.seams)[-1 if way > 0 else 0].to
	var at: Array = land._lane(land._open[1] - 90 if way > 0 else land._open[0] + 90, way)
	main._set_car(at[0], at[1], 0.0, at[2])
	car.freeze = true
	var from := Time.get_ticks_msec()
	while not main.regions.built.has(to) and Time.get_ticks_msec() - from < 100000:
		await physics_frame
	_check(main.regions.built.has(to), "%s built in %.1f s, longest slice %.1f ms" % [to, (Time.get_ticks_msec() - from) / 1000.0, main.regions.slowest])
	if to == "islamabad":
		_lamps()
		return
	car.freeze = false
	# the ground of both places at the border: the same, and both solid
	var next: Node3D = main.regions.built[to].own
	var apart: Vector3 = next.origin - land.origin
	var off := 0.0
	var edges := 0
	var side: float = land.Land.TILE * land.land.cell
	var n: Vector2i = (land._d.SIZE - Vector2i.ONE) / land.Land.TILE
	for j in n.y:
		for i in n.x:
			var mid: Vector2 = land.land.at + (Vector2(i, j) + Vector2(0.5, 0.5)) * side
			for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				if land._mine(mid) and next._mine(mid + d * side - Vector2(apart.x, apart.z)):
					edges += 1
					for k in range(-10, 11):
						var q := mid + (d + d.orthogonal() * k * 0.0999) * side * 0.5
						off = maxf(off, absf(land.land.ground(q) - next.land.ground(q - Vector2(apart.x, apart.z))))
	_check(edges > 2 and off < 0.05, "the same ground along the %d edges between them, off by %.2f m" % [edges, off])
	var bare := 0 # nobody's, up to 300 m from the road, or drawn twice
	for k in range(-30, 31):
		for m in range(-120, 121, 8):
			var p: Vector3 = land.on(land.half.size() - 1 if way > 0 else 0, k * 10.0) + (land.seams[-1 if way > 0 else 0].line[1] - land.seams[-1 if way > 0 else 0].line[0]).normalized() * m
			bare += int(land._mine(Vector2(p.x, p.z)) == next._mine(Vector2(p.x - apart.x, p.z - apart.z)))
	_check(bare == 0, "no hole between them, and nothing twice %d" % bare)
	# what the driver feels: no step in the way it goes, no jolt
	var was := {p = Vector3.INF, v = Vector3.ZERO, cam = Vector3.ZERO, map = here}
	var worst := {step = 0.0, jolt = 0.0, cam = 0.0, count = 0, steps = 0}
	var watch := func() -> void:
		var p: Vector3 = car.global_position + main.own.origin
		var v := car.linear_velocity
		var cam: Vector3 = main.cam.global_position - car.global_position
		if was.p != Vector3.INF and absi(worst.steps - worst.count) < 1000000:
			var near: bool = main.own.to_border(car.global_position, to if main.map_name == here else here) < 60.0
			if near:
				worst.steps += 1
				worst.step = maxf(worst.step, (p - was.p - v / 60.0).length())
				worst.jolt = maxf(worst.jolt, (v - was.v).length() * 60.0)
				worst.cam = maxf(worst.cam, (cam - was.cam).length())
		worst.count += int(main.map_name != was.map)
		was.p = p
		was.v = v
		was.cam = cam
		was.map = main.map_name
	physics_frame.connect(watch)
	await _go(way, true)
	physics_frame.disconnect(watch)
	_check(main.map_name == to and worst.count == 1, "over the border from %s into %s, once" % [here, main.map_name])
	_check(worst.steps > 5 and worst.step < 0.25 and worst.jolt < 30.0 and worst.cam < 0.15, "nothing to feel there: step %.2f m, %.1f m/s2, camera %.2f m, in %d steps" % [worst.step, worst.jolt, worst.cam, worst.steps])
	_check(main.regions._shown[here] == 3, "the last place is still there to look back at")
	_lamps()
	_check(absf(car.global_position.length()) < 16000.0, "the car is %.1f km from 0" % (car.global_position.length() / 1000.0))

func _lamps() -> void:
	for nm: String in main.regions.built:
		var light: Node3D = main.regions.built[nm].own._look.light
		if light:
			var off: Vector3 = light._users[0].get_shader_parameter("lamps_from") - light.global_position - Vector3(light.area.position.x, 0, light.area.position.y)
			_check(off.length() < 0.1, "the light of the street lamps of %s lies under them, off by %.1f m" % [nm, off.length()])

func _menu() -> void:
	var keep := FileAccess.get_file_as_bytes(Long.FILE)
	DirAccess.remove_absolute(Long.FILE)
	_check(Long.kept().is_empty(), "nothing to go on with before the first drive")
	Long.goal = "HARIPUR"
	for way: int in [1, -1]:
		var i: int = land._open[0] + 700
		var at: Array = land._lane(i, way)
		main._set_car(at[0], at[1], 0.0, at[2])
		await physics_frame
		land.keep()
		var was := Long.kept()
		_check(was.goal == "HARIPUR" and was.way == way and absf(was.m - land._shift - i * 3.0) < 10.0 and Long.place_at(was.m) == main.map_name, "kept: %s" % was)
		main._restart()
		await physics_frame
		_check(car.global_position.distance_to(at[0]) < 8.0 and car.global_basis.z.dot(Vector3(at[1].x, 0, at[1].y)) > 0.95, "and there it goes on, %.1f m away" % car.global_position.distance_to(at[0]))
	var f := FileAccess.open(Long.FILE, FileAccess.WRITE)
	f.store_string("[long]\nm=\"x\"\ngoal=7\n")
	f.close()
	_check(Long.kept().is_empty(), "a broken file is no way to go on")
	Long.goal = "ABBOTTABAD"
	print("       the line on the screen: ", land.loading(car.global_position), " | ", land.loading(land.on(roundi((Long.town("ABBOTTABAD") - land._shift) / 3.0), 0.0)))
	if keep:
		f = FileAccess.open(Long.FILE, FileAccess.WRITE)
		f.store_buffer(keep)
	else:
		DirAccess.remove_absolute(Long.FILE)

func _car() -> void: # SARDAR V8, on the level straight of l02
	main.close_pass(60)
	var lit: float = main._close_label.modulate.a
	for k in 120:
		await process_frame
	_check(lit > 1.0 and main._close_label.modulate.a == 0.0, "CLOSE! comes and goes: %.1f, then %.1f" % [lit, main._close_label.modulate.a])
	var put := func(kmh: float) -> void:
		main._set_car(land.on(900, -7.0), land._lane(900, 1.0)[1], kmh / 3.6, 0.0)
		car._prev_h = Vector3(car.linear_velocity.x, 0, car.linear_velocity.z)
	var hold := func() -> void:
		var to: Vector3 = car.global_transform.affine_inverse() * land.on(int(main._nearest(car.global_position).x) + 12, -7.0)
		car.steer_override = clampf(atan2(to.x, to.z), -1.0, 1.0)
	put.call(0.0)
	car.throttle_override = 1.0
	var f := 0
	while car.linear_velocity.length() < 100.0 / 3.6 and f < 1200:
		await physics_frame
		hold.call()
		f += 1
	_check(f > 60 * 8 and f < 60 * 10, "0-100 km/h in %.1f s" % (f / 60.0))
	for push: Array in [[1.0, 1, 4, 0.7, 1.0], [0.0, 5, 6, 0.3, 0.55]]: # the gearbox: pressed on it stays low, let go the engine calms down
		for k in 240:
			if k % 60 == 0:
				put.call(100.0)
			car.throttle_override = push[0]
			await physics_frame
		var n: int = main._gear_n(car.linear_velocity.length() * 3.6)
		_check(n >= push[1] and n <= push[2] and main._rpm > push[3] and main._rpm < push[4], "gas %.0f at 100 km/h: gear %d, engine at %.2f" % [push[0], n, main._rpm])
	put.call(100.0)
	car.throttle_override = 0.0
	car.brake_override = 1.0
	var from := car.global_position
	f = 0
	while car.linear_velocity.length() > 0.5 and f < 600:
		await physics_frame
		hold.call()
		f += 1
	_check(from.distance_to(car.global_position) > 36.0 and from.distance_to(car.global_position) < 50.0, "it stops from there within %.0f m" % from.distance_to(car.global_position))
	car.brake_override = 0.0
	put.call(100.0)
	car.throttle_override = 0.3
	for k in 20: # it has to stand on its wheels first
		await physics_frame
		hold.call()
	var g := 0.0
	var lean := 0.0
	var soon := 0.0
	for k in 42:
		car.steer_override = 1.0
		await physics_frame
		g = maxf(g, car.angular_velocity.y * car.linear_velocity.length() / 9.8)
		lean = maxf(lean, rad_to_deg(absf(asin(car.global_basis.x.y))))
		if k == 6:
			soon = g
	_check(g > 1.15 and g < 1.45 and soon < 0.7 * g, "%.2f g in a bend, %.2f after a tenth of a second" % [g, soon])
	_check(lean > 4.0 and lean < 6.5, "it leans %.1f deg" % lean)

func _bend() -> void: # on a wide flat field of asphalt over the road, or the rail would end every bend
	var field := Node3D.new()
	field.name = "RoadField"
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(4000, 4, 4000)
	field.add_child(body)
	body.add_child(cs)
	root.add_child(field)
	field.position = Vector3(0, 2000, 0)
	main.free()
	for i: int in Car.garage():
		Car.set_pick(i)
		car = Car.new()
		car.spec = Car.real(car.spec) # before it is added, as main.gd does
		root.add_child(car)
		var spec: Dictionary = car.spec
		var worst := [0.0, 0.0]
		for kmh: float in [100.0, 150.0, 200.0]:
			if kmh > spec.top_kmh - 10.0:
				continue
			for gas: float in [0.5, 1.0]:
				car.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 2002.5, 0))
				car.angular_velocity = Vector3.ZERO
				car.linear_velocity = Vector3(0, 0, kmh / 3.6)
				car.throttle_override = 0.3
				for k in 160: # 2 s with the key held, after it has settled on its wheels
					car.steer_override = 1.0 if k > 40 else 0.0001
					if k == 40:
						car.throttle_override = gas
					await physics_frame
					if k > 40:
						var slide := rad_to_deg(car.global_basis.z.angle_to(car.linear_velocity))
						worst[0] = maxf(worst[0], slide)
						if k > 150:
							worst[1] = maxf(worst[1], slide)
		_check(worst[0] < 30.0 and worst[1] < 10.0, "%s slides at most %.0f deg in a bend, %.0f at its end" % [spec.name, worst[0], worst[1]])
		car.free()
