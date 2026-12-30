extends SceneTree
# Speed limits, cameras and the police: each offence is reported once and costs nothing by itself, only being caught does;
# the police car comes, stops behind the player and touches nobody; a report runs out; outside free drive there is none of it.
#   godot --headless --fixed-fps 60 --path . --script res://tests/police_test.gd [-- rules|caught|gate|escape|crowd|fast|many|screens]
const Plan := preload("res://scripts/city_plan.gd")
const Signals := preload("res://scripts/city_signals.gd")
var main: Node
var car: RigidBody3D
var traffic: Node3D
var pol: Node3D
var ok := true
var least := INF # m between the two bodies, along the line between them

func _initialize() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", "open")
	cfg.save("user://map.cfg")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()

func _check(name: String, good: bool, info := "") -> void:
	print(("  ok   " if good else "  FAIL ") + name + ": " + info)
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await physics_frame

func _run() -> void:
	await process_frame
	main.story.free()
	main.story = null
	paused = false
	car = main.car
	main.roam = true
	main._restart()
	main.Gfx.set_traffic(3) # this test was written for full roads
	traffic = main.city.traffic()
	main.Gfx.set_traffic(2)
	traffic._rng.seed = 7
	pol = traffic.police
	await _frames(3)
	var parts := OS.get_cmdline_user_args()
	if parts.is_empty() or "crowd" in parts:
		await _crowd()
	for i in range(traffic.vehicles.size() - 1, 0, -1): # from here on nobody is in the way
		traffic._leave(traffic.vehicles[i])
		traffic.vehicles[i].body.position.y = -30.0
		traffic.vehicles[i].body.linear_velocity = Vector3.ZERO
		traffic.vehicles.remove_at(i)
	if parts.is_empty() or "rules" in parts:
		await _rules()
	if parts.is_empty() or "caught" in parts:
		await _caught()
	if parts.is_empty() or "gate" in parts:
		await _gate()
	if parts.is_empty() or "escape" in parts:
		await _escape()
	if parts.is_empty() or "fast" in parts:
		await _fast()
	if parts.is_empty() or "many" in parts:
		await _many()
	if parts.is_empty() or "screens" in parts:
		await _screens()
	print("PASS" if ok else "FAIL")
	quit()

# Along a line of points on the plan at so many km/h.
func _drive(line: Array, kmh: float, seconds := INF, round := 14.0) -> void:
	var c := Curve2D.new()
	for i in line.size():
		var a: Vector2 = line[i]
		if i > 0 and i < line.size() - 1: # an arc instead of the corner
			var u: Vector2 = (a - line[i - 1]).normalized()
			var v: Vector2 = (line[i + 1] - a).normalized()
			c.add_point(a - u * round, Vector2.ZERO, u * round * 0.55)
			c.add_point(a + v * round, -v * round * 0.55, Vector2.ZERO)
		else:
			c.add_point(a)
	c.bake_interval = 0.5
	var s := 0.0
	while s < c.get_baked_length() - 1.0 and seconds > 0.0 and not paused:
		s += kmh / 3.6 / 60.0
		seconds -= 1.0 / 60.0
		var at := c.sample_baked(s)
		var to := (c.sample_baked(s + 1.0) - at).normalized()
		main._set_car(traffic.global_position + Vector3(at.x, -0.4, at.y), to, kmh / 3.6)
		car._prev_h = car.linear_velocity # or car.gd takes it for a glitch
		await physics_frame
		_near()

func _near() -> void:
	if pol.out and not pol.nearest().unit.hit:
		least = minf(least, pol._off(pol.nearest()))

func _reset() -> void:
	pol.reset()
	main.score = 1000
	paused = false

func _go(x: float, z: float, way: Vector2) -> void: # the player stands there
	main._set_car(traffic.global_position + Vector3(x, 0, z), way, 0.0)
	car._prev_h = Vector3.ZERO
	main._cam_ready = false
	_reset()
	await _frames(20)

const UP := Vector2(0, -1)

func _rules() -> void:
	# The avenue x = 75 from south to north, limit 60; its right lane is at 75 + 7. Between two crossings: 100 m.
	main.roam = false
	await _go(82, 90, UP)
	await _drive([Vector2(82, 90), Vector2(82, -100)], 140)
	_check("no rules outside free drive", pol.rows.is_empty() and not pol._ui.visible)
	main.roam = true
	await _go(-300, 3, Vector2.RIGHT)
	await _drive([Vector2(-360, 3), Vector2(-240, 3)], 55)
	_check("the sign's limit is shown", pol._limit == 50 and pol._sign.text == "50" and pol._sign.visible, pol._sign.text)
	_check("a little over it is nothing", pol.rows.is_empty() and pol._fast == 0.0, str(pol.rows.keys()))
	await _go(-300, 3, Vector2.RIGHT)
	await _drive([Vector2(-360, 3), Vector2(-240, 3)], 90, 2.5)
	_check("2.5 s of speeding only fills the meter", pol.rows.is_empty() and pol._fast > 0.7 and pol._meter.visible, "%.2f" % pol._fast)
	await _drive([Vector2(-297, 3), Vector2(-240, 3)], 90)
	_check("3 s are a report, and cost nothing", pol.rows.keys() == ["speed"] and pol.total() == 200 and main.score == 1000, "%s, score %d" % [pol.rows.get("speed", [""])[0], main.score])

	for c: Array in main.city.CAMERAS:
		var l = main.city.links[0]
		for kmh: float in [125.0, 187.0, 230.0]:
			_reset()
			for d: float in [-60.0, 60.0]:
				var s: float = c[0] + d * c[1]
				if d < 0.0:
					for k in 130:
						s += kmh / 3.6 / 60.0 * c[1]
						main._set_car(main.city.point(l, s, c[2]), main.city.dir_at(l, s) * c[1], kmh / 3.6)
						car._prev_h = car.linear_velocity
						await physics_frame
						if k == 5:
							_check("camera ahead", pol._chip.visible and pol._chip_text[0].text == "SPEED CAMERA", pol._chip_text[1].text)
			_check("camera at %.0f m, %.0f km/h" % [c[0], kmh], pol.total() == (0 if kmh < 130.0 else 200 if kmh < 200.0 else 400) and main.score == 1000, "%s, fine %d if caught" % [pol.rows.get("camera", ["no flash"])[0], pol.total()])

	# Red light: north along x = 225 over the street z = 0, both kind S.
	var node := Vector2i(Plan.COLS.find(225.0), Plan.ROWS.find(0.0))
	for red: bool in [true, false]:
		await _go(228, 60, UP)
		while traffic._signals.state(node, false) != (Signals.RED if red else Signals.GO):
			await physics_frame
		await _drive([Vector2(228, 60), Vector2(228, -20)], 45)
		_check("over the light at %s" % ("red" if red else "green"), pol.rows.keys() == (["light"] if red else []), str(pol.rows.keys()))
	await _go(228, 60, UP)
	while traffic._signals.state(node, false) != Signals.RED:
		await physics_frame
	await _drive([Vector2(228, 60), Vector2(228, 8.0 + Plan.STOP + 1.3)], 30) # the nose 1 m over the line
	main._set_car(traffic.global_position + Vector3(228, -0.4, 8.0 + Plan.STOP + 1.3), UP, 0.0)
	car._prev_h = Vector3.ZERO
	await _frames(60)
	_check("stopping right behind the line is forgiven", pol.rows.is_empty(), str(pol.rows.keys()))

	await _go(-300, 3, Vector2.RIGHT)
	await _drive([Vector2(-360, 9.6), Vector2(-240, 9.6)], 40, 1.5)
	_check("the footpath: first a warning", pol.rows.is_empty() and pol._chip_text[0].text == "FOOTPATH")
	await _drive([Vector2(-343, 9.6), Vector2(-240, 9.6)], 40, 3.0)
	_check("then a report", pol.rows.keys() == ["footpath"], str(pol.rows.keys()))

	_reset()
	pol.report("light", "", 300, "")
	pol.report("light", "", 300, "")
	_check("the same offence counts once", pol.total() == 300)
	await _go(-300, 3, Vector2.RIGHT)
	pol._way.clear()
	pol.report("light", "", 300, "")
	pol.clock = 0.5
	await _frames(60)
	_check("a report runs out without a fine", pol.rows.is_empty() and main.score == 1000 and pol._note[0] == "YOU GOT AWAY", "score %d" % main.score)
	pol.report("light", "", 300, "")
	main._restart()
	_check("RESTART ends it", pol.rows.is_empty() and not pol.out)

# Round a corner, all of it with a limit of 50.
const TOUR := [Vector2(-150, 3), Vector2(227.7, 3), Vector2(227.7, -447)]

func _caught() -> void:
	for a: Array in [[0, 150, false], [1, 300, false], [2, 600, false], [3, 300, false], [0, 300, true]]:
		await _go(-150, 3, Vector2.RIGHT)
		least = INF
		var t0 := Engine.get_physics_frames()
		var asked := [0]
		var watch := func() -> void:
			if pol.asked and asked[0] == 0:
				asked[0] = Engine.get_physics_frames()
		physics_frame.connect(watch)
		pol.report("light", "RED LIGHT", 300, "You drove through a red light.")
		await _drive(TOUR, 45, 45.0 if a[2] else 14.0)
		if not a[2]:
			pol._pull.pressed.emit()
		else:
			_check("not stopping doubles it", pol.fled and pol.total() == 600, "%d" % pol.total())
			car.brake_override = 1.0
		var nagged := false
		for i in 600:
			await physics_frame
			_near()
			nagged = nagged or (pol._pull.visible and car.linear_velocity.length() < 0.5)
			if paused:
				break
		_check("no PULL OVER for a car that stands", not nagged)
		physics_frame.disconnect(watch)
		car.brake_override = 0.0
		var cards: Node = pol._card
		_check("caught", paused and is_instance_valid(cards) and main.score == 1000 and not main._hud.visible, "asked after %.0f s, %.1f m between the middles, closest %.1f m" % [(asked[0] - t0) / 60.0, (pol._off(pol.nearest()) if pol.out else INF), least])
		if not is_instance_valid(cards):
			return
		_check("it never touches the player", least > 5.3 and not pol.cops.any(func(c) -> bool: return c.unit.hit), "%.1f m" % least)
		main._set_paused(true) # the phone rang
		main._set_paused(false)
		_check("RESUME leads back to the card", paused and is_instance_valid(pol._card))
		cards.find_children("*", "Button", true, false)[a[0]].pressed.emit()
		await process_frame
		_check("the fine for \"%s\"%s" % [pol.ANSWERS[a[0]][0], ", late" if a[2] else ""], main.score == 1000 - a[1], "score 1000 > %d" % main.score)
		pol._card.find_children("*", "Button", true, false)[0].pressed.emit()
		await process_frame
		await process_frame
		_check("and on it goes", not paused and main._hud.visible and pol.rows.is_empty() and car.brake_override == 0.0)
	var from: Vector3 = car.global_position - traffic.global_position
	await _drive([Vector2(from.x, from.z), Vector2(227.7, -275)], 50) # up to the next light
	_check("the police car stays behind", not pol.out and pol.rows.is_empty(), "%s" % str(pol.rows.keys()))
	pol.report("light", "", 300, "")
	main.city.get_node("Traffic").free()
	_check("TRAFFIC OFF ends it", main._hud.visible and not paused)
	main.Gfx.set_traffic(3) # this test was written for full roads
	traffic = main.city.traffic()
	main.Gfx.set_traffic(2)
	pol = traffic.police
	await _frames(3)

func _gate() -> void: # flashed on the way to the city: they wait at its gate
	_reset()
	var l = main.city.links[0]
	var s: float = main.city.CAMERAS[0][0] - 30.0
	least = INF
	var seen := false
	while s < l.length - 2.0:
		s += 140.0 / 3.6 / 60.0
		main._set_car(main.city.point(l, s, -5.4), main.city.dir_at(l, s), 140.0 / 3.6)
		car._prev_h = car.linear_velocity
		await physics_frame
		seen = seen or (pol.out and pol._gate)
		_near()
	_check("the police wait at the gate", seen and pol.rows.has("camera"), str(pol.rows.keys()))
	await _drive([Vector2(78, 145), Vector2(78, 3), Vector2(222, 3), Vector2(400, 3)], 45, 14.0)
	_check("and come after the player", pol.out and not pol._gate and pol.asked, "%.0f m behind" % (pol._off(pol.nearest()) if pol.out else INF))

# Ways to get off without a ticket that must not work.
func _escape() -> void:
	await _go(-150, 3, Vector2.RIGHT)
	pol.report("light", "RED LIGHT", 300, "")
	var x := -150.0
	while not pol.asked and x < 200.0:
		await _drive([Vector2(x, 3), Vector2(x + 6.0, 3)], 45)
		x = car.global_position.x - traffic.global_position.x
	await _drive([Vector2(x, 3), Vector2(x + 60.0, 3)], 12, pol.ASK + 2.0)
	_check("creeping on at 12 km/h is not stopping", pol.asked and pol.fled, "%.1f s left" % pol._count)

	await _go(-360, 3, Vector2.RIGHT)
	await _drive([Vector2(-360, 3), Vector2(0, 3)], 90, 3.3) # the next light is still ahead
	pol.clock = 20.0
	x = car.global_position.x - traffic.global_position.x
	await _drive([Vector2(x, 3), Vector2(0, 3)], 90, 0.7)
	_check("a report does not run out while he goes on speeding", pol.rows.has("speed") and pol.clock > pol.LAST - 1.0, "%.0f s left" % pol.clock)

	_reset() # flashed on the way in, they wait at the gate, and he turns round and is flashed on the way out
	pol.cops[0].at = 400 # from a chase before this one
	var l = main.city.links[0]
	var s: float = main.city.CAMERAS[0][0] - 30.0
	var back := false
	var left := 0.0
	while left < 15.0 and not paused:
		s += (-1.0 if back else 1.0) * 140.0 / 3.6 / 60.0
		main._set_car(main.city.point(l, s, 5.4 if back else -5.4), main.city.dir_at(l, s) * (-1.0 if back else 1.0), 140.0 / 3.6)
		car._prev_h = car.linear_velocity
		await physics_frame
		back = back or s > l.length - 90.0 # they stand 26 m before its end
		left += 1.0 / 60.0 if back and s < main.city.CAMERAS[1][0] else 0.0
	_check("they come after him from the gate as well", pol.out and not pol._gate and pol._off(pol.nearest()) < 120.0, "%.0f m behind, %.0f km/h" % [pol._off(pol.nearest()), pol.nearest().unit.speed * 3.6] if pol.out else "nobody")

# In full traffic: the same tour several times, by the clock of the report.
func _crowd() -> void:
	var got := 0
	var took := []
	for turn in 4:
		await _go(-150, 3, Vector2.RIGHT)
		await _frames(200)
		pol.report("light", "RED LIGHT", 300, "")
		least = INF
		var t := 0.0
		await _drive(TOUR if turn % 2 == 0 else [Vector2(-368, -740), Vector2(-368, -453), Vector2(222, -453)], 40, 30.0)
		main.car.brake_override = 1.0
		while t < 40.0 and not paused:
			await physics_frame
			t += 1.0 / 60.0
		main.car.brake_override = 0.0
		got += int(paused)
		took.append("%.0f s" % t if paused else "never, %s" % ("%.0f m away" % (pol._off(pol.nearest()) if pol.out else INF) if pol.out else "not out"))
	_reset()
	_check("caught in full traffic", got >= 3, "%d of 4; after stopping: %s" % [got, ", ".join(took)])

# The longest cards and everything on the HUD, on small phones, tablets and very long phones.
func _screens() -> void:
	for size: Vector2i in [Vector2i(800, 480), Vector2i(1024, 768), Vector2i(1280, 720), Vector2i(1600, 720), Vector2i(2520, 1080)]:
		root.size = size
		main._ui_size = Vector2(size)
		_reset()
		pol._put(pol.cops[0], car.global_position - car.global_basis.z * 12.0, Vector2.RIGHT) # the officer steps out of one
		pol._ui.free()
		pol._chip_text.clear()
		pol._build_hud()
		for r: Array in [["speed", "SPEEDING  188 in a 50 zone", "188 in a 50 zone."], ["camera", "SPEED CAMERA  388, limit 120", "388 on the highway."], ["light", "RED LIGHT", "You drove through a red light."],
				["footpath", "DRIVING ON THE FOOTPATH", "The footpath is for people, not for cars."], ["crash", "HIT A VEHICLE", "You hit another vehicle."]]:
			pol.report(r[0], r[1], 500, r[2], 388.0)
		pol.asked = true
		pol.fled = true
		pol._show(188.0, Vector3(9, 0, 0), main.city, 0.0)
		await process_frame
		var bad := _out(pol._ui)
		pol._caught()
		await process_frame
		await process_frame
		bad += _out(pol._card)
		pol.fled = true
		pol._ticket(pol.ANSWERS[2])
		await process_frame
		await process_frame
		bad += _out(pol._card)
		_check("%dx%d: everything on the screen" % [size.x, size.y], bad.is_empty(), ", ".join(bad))
		pol._close()
		await process_frame

func _out(page: Node) -> Array:
	var screen := Rect2(Vector2(-1, -1), Vector2(root.size) + Vector2(2, 2))
	return page.find_children("*", "Control", true, false).filter(func(c): return (c is Button or c is Label or c is TextureRect) and c.is_visible_in_tree() and not screen.encloses(c.get_global_rect())).map(func(c): return "%s %s" % [c.text if "text" in c else "photo", c.get_global_rect()])

# Out of the city and down the highway at 250 km/h, then brakes full on: they keep up, and do not run into the player.
func _fast() -> void:
	_reset()
	var l = main.city.links[0]
	var s: float = l.length - 20.0
	var v := 14.0
	var top := 0.0
	var most := 0.0
	var gap := INF
	var line := ""
	least = INF
	main._set_car(main.city.point(l, s, 5.4), -main.city.dir_at(l, s), v)
	main._cam_ready = false
	await physics_frame
	pol.report("light", "RED LIGHT", 300, "You drove through a red light.")
	pol._wait = 0.5
	var stop := 0.0
	for i in 60 * 60:
		if s > 500.0:
			v = minf(v + (2.0 if i < 240 else 9.0) / 60.0, 70.0)
		else:
			v = maxf(v - 20.0 / 60.0, 0.0)
			stop += 1.0 / 60.0
		s -= v / 60.0
		main._set_car(main.city.point(l, s, 5.4), -main.city.dir_at(l, s), v)
		car._prev_h = car.linear_velocity
		await physics_frame
		_near()
		if paused or stop > 25.0:
			break
		if pol.out:
			var d: float = (pol._off(pol.nearest()) if pol.out else INF)
			top = maxf(top, pol.cops[0].unit.speed * 3.6)
			most = maxf(most, d)
			if s > 500.0:
				gap = d
		if i % 120 == 0:
			line += " %.0f:%.0f/%s" % [v * 3.6, pol.cops[0].unit.speed * 3.6, "%.0f m" % (pol._off(pol.nearest()) if pol.out else INF) if pol.out else "-"]
	print("  player:police km/h / gap every 2 s:", line)
	_check("the police keep up at 250 km/h outside the city", pol.out and top > 250.0 and gap < 60.0 and pol.nearest().unit.body.is_visible_in_tree(), "up to %.0f km/h, %.0f m behind when the player brakes, never more than %.0f m" % [top, gap, most])
	_check("and stop behind him", paused and least > 5.5 and not pol.cops.any(func(c) -> bool: return c.unit.hit), "after %.0f s, closest %.1f m" % [stop, least])
	if paused:
		pol._ticket(pol.ANSWERS[0])
		pol._close()

# Whoever does not stop has all three behind him; they touch neither him nor each other, and there is still one ticket.
func _many() -> void:
	for kmh: float in [45.0, 70.0]:
		await _go(-150, 3, Vector2.RIGHT)
		least = INF
		var seen := {most = 0, apart = INF, hits = 0}
		var watch := func() -> void:
			var on: Array = pol.cops.filter(func(c) -> bool: return c.out)
			seen.most = maxi(seen.most, on.size())
			for i in on.size():
				seen.hits += int(on[i].unit.hit)
				for j in i:
					seen.apart = minf(seen.apart, on[i].unit.body.global_position.distance_to(on[j].unit.body.global_position))
		physics_frame.connect(watch)
		pol.report("light", "RED LIGHT", 300, "You drove through a red light.")
		_check("one report, one car at first", pol._since == 0.0)
		await _drive(TOUR, kmh, 40.0)
		car.brake_override = 1.0
		for i in 900:
			await physics_frame
			_near()
			if paused:
				break
		physics_frame.disconnect(watch)
		car.brake_override = 0.0
		_check("three cars after a player at %.0f km/h who does not stop" % kmh, seen.most == 3 and pol.fled, "%d" % seen.most)
		_check("no touch", seen.hits == 0 and seen.apart > 5.0 and least > 5.3, "%.1f m between them, %.1f m to the player, %d hits" % [seen.apart, least, seen.hits])
		_check("caught, one ticket", paused and pol.fled, "%d for %s" % [pol.total(), str(pol.rows.keys())])
		if not paused:
			continue
		pol._ticket(pol.ANSWERS[1])
		pol._close()
		if kmh > 50.0:
			continue # the next light is too close
		var from: Vector3 = car.global_position - traffic.global_position
		await _drive([Vector2(from.x, from.z), Vector2(227.7, -275)], 50)
		_check("all of them stay behind", not pol.out and pol.rows.is_empty(), "%s" % str(pol.rows.keys()))
