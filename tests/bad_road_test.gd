extends "res://tests/pak_test.gd"
# Bad road on LONG DRIVE (scripts/bad_road.gd): it joins the asphalt without a step, its holes are there and can be driven round,
# every car gets over it, and no drive has much of it.
#   godot --headless --fixed-fps 60 --path . --script res://tests/bad_road_test.gd -- plan l24    (any place from l22 to l39; odd ones have no asphalt there)
#   ... -- often l24     (how many a drive meets)
#   ... -- ride l24 13   (that car straight over it, slowly and fast)
#   ... -- shot l24 <folder> (pictures; needs a window)
const Long := preload("res://scripts/long.gd")
const Car := preload("res://scripts/car.gd")

func _initialize() -> void:
	part = PackedStringArray([part[0] if part else "plan", part[1] if part.size() > 1 else "l24", part[2] if part.size() > 2 else "13"])
	Long.long = true
	Long.drive = 0
	super()
	if part[0] == "ride":
		Car.set_pick(int(part[2]))

func _plan() -> void:
	_check(land.bad != null, "%s has a stretch of bad road" % part[1])
	if land.bad == null:
		return
	var spot: Dictionary = land.bad.spot
	var nm := "GravelRoad" if spot.dirt else "RoadBroken"
	var steps := []
	var other := {}
	var deep := 0.0
	for m in range(-30, (spot.to - spot.from) * 30 + 30): # every 10 cm along it, in both lanes
		var at: float = spot.from + m / 30.0
		var i := int(floorf(at))
		for share: float in [-0.95, -0.5, 0.03, 0.5, 0.95]:
			var p: Vector3 = land.on(i, share * land.half[i]).lerp(land.on(i + 1, share * land.half[i + 1]), at - i)
			var hit := _ray(p + Vector3(0.013, 2.0, 0.017), p + Vector3(0.013, -1.0, 0.017)) # not right on a joint, as in pak_test.gd
			if hit.is_empty():
				steps.append([at, share, "nothing"])
				continue
			var under: float = p.y - hit.position.y
			deep = maxf(deep, under)
			var on_it: String = hit.collider.get_parent().name
			if under > 0.16 or under < -0.03 or (m < -1 or m > (spot.to - spot.from) * 30 + 1 or absf(m) < 2) and absf(under) > 0.03:
				steps.append([at, share, snappedf(under, 0.001), on_it])
			if m > 2 and m < (spot.to - spot.from) * 30 - 2 and on_it != nm:
				other[on_it] = true
	_check(steps.is_empty(), "it joins the road, and nothing stands out of it %s" % [steps.slice(0, 4)])
	_check(other.is_empty(), "%s under all of it %s" % [nm, other.keys()])
	_check(deep > (0.03 if spot.dirt else 0.045), "%d holes on %d m, down to %.0f cm" % [spot.holes.size(), (spot.to - spot.from) * 3, deep * 100.0])
	var free := 0 # a way for a car 2 m wide, rows of 1 m: somewhere between the edges no hole is met
	var rows: int = (spot.to - spot.from) * 3
	for s in rows:
		var room: float = land.half[spot.from + s / 3] - 1.0
		var off := -room
		while off <= room:
			if spot.holes.all(func(h: Array) -> bool: return absf(h[0] - s) > h[2] or absf(h[1] - off) > h[2] + 1.0):
				free += 1
				break
			off += 0.2
	_check(free > rows * 0.9, "one can get round the holes on %d of %d m" % [free, rows])
	var boards: Array = land._side.find_children("*", "Label3D", true, false).filter(func(l: Node) -> bool: return "GO SLOW" in l.text)
	_check(boards.size() == 2, "a board on both sides of it")
	for s: Dictionary in land.slides.list:
		_check(s.from > spot.to + 80 or s.to < spot.from - 80, "a landslide is far from it")
	main.set_traffic(3)
	var slow := 0
	for l in main.get_node("WayTraffic").lanes:
		for q: Vector2 in l.pts:
			if q.distance_to(Vector2(land.on((spot.from + spot.to) / 2, 0.0).x, land.on((spot.from + spot.to) / 2, 0.0).z)) < 8.0:
				slow = maxi(slow, int(l.fast * 3.6)) if l.mountain else slow
				break
	_check(slow > 0 and slow < 32, "the traffic goes over it with %d km/h" % slow)
	main.set_traffic(0)

func _often() -> void:
	var places: Array = Long.order().filter(func(nm: String) -> bool: return nm >= "l22")
	var all: Array = land._slid
	var met := []
	var was: String = land.place
	for drive in range(1, 201):
		Long.drive = drive
		var n := 0
		for nm: String in places:
			land.place = nm
			var some: Array = land.Slides.some(all, drive, nm)
			var spot: Dictionary = land.BadRoad.plan(land, some)
			if spot and some:
				n = 1000
			n += int(not spot.is_empty())
		met.append(n)
	land.place = was
	Long.drive = 0
	met.sort()
	_check(met[-1] <= places.size() and met[100] >= 3 and met[100] <= 6, "a drive over all %d places meets %d (%d to %d), none where there is a landslide" % [places.size(), met[100], met[0], met[-1]])

func _ride() -> void:
	var spot: Dictionary = land.bad.spot
	var knocks := [0]
	car.feel.joint.connect(func(_h: float) -> void: knocks[0] += 1)
	for kmh: float in [30.0, 70.0, 110.0]:
		var at: Array = land._lane(spot.from - 12, 1.0)
		main._set_car(at[0], at[1], kmh / 3.6, at[2])
		car._prev_h = Vector3(car.linear_velocity.x, 0, car.linear_velocity.z)
		var i: int = spot.from - 12
		var tilt := 0.0
		var air := 0
		var longest := 0
		var least := INF
		knocks[0] = 0
		for f in 60 * 40:
			i = int(main._nearest(car.global_position).x)
			if i > spot.to + 3:
				break
			var speed := car.linear_velocity.length()
			var to: Vector3 = car.to_local(land.on(i + 3 + int(speed * 0.16), -land.half[i] * 0.5))
			car.steer_override = clampf(atan2(to.x, to.z) * 2.2, -1.0, 1.0)
			car.throttle_override = 1.0 if speed < kmh / 3.6 else 0.0
			await physics_frame
			var down: bool = car._hub_y.keys().any(func(w: VehicleWheel3D) -> bool: return w.is_in_contact())
			if f > 20: # it has come down on its wheels
				tilt = maxf(tilt, rad_to_deg(car.global_basis.y.angle_to(car._ground_n)))
				air = 0 if down else air + 1
				longest = maxi(longest, air)
				least = minf(least, speed * 3.6)
		_check(i > spot.to and tilt < 15.0 and longest < 15 and least > kmh * 0.6 and main._off_t == 0.0 and knocks[0] > 0, "%s with %.0f km/h: %d knocks, leans %.0f deg, %d frames in the air, never below %.0f km/h" % [car.spec.name, kmh, knocks[0], tilt, longest, least])

func _shot() -> void:
	main.weather.apply("CLEAR")
	main.hour = 10.0
	main.roam = true
	var spot: Dictionary = land.bad.spot
	for shot: Array in [["before", spot.from - 32], ["on", spot.from + 6], ["in", (spot.from + spot.to) / 2]]:
		var at: Array = land._lane(shot[1], 1.0)
		main._set_car(at[0], at[1], 0.0, at[2])
		main._cam_ready = false
		for f in 40:
			if paused: # the window has lost the focus
				main._set_paused(false)
			main._hud.visible = false
			await process_frame
		root.get_texture().get_image().save_png(part[2].path_join("bad_%s_%s.png" % [part[1], shot[0]]))
