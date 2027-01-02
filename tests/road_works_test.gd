extends "res://tests/pak_test.gd"
# Road works on LONG DRIVE (scripts/road_works.gd): one lane stays free and the other is closed, the bulldozer keeps to its lane,
# cones and barriers fall over, the men jump aside, and no drive has much of it.
#   godot --headless --fixed-fps 60 --path . --script res://tests/road_works_test.gd -- plan l24 7    (that place, as drive number 7 has it)
#   ... -- often l24
#   ... -- crash l24 7   (through the cones and barriers, at the men and the bulldozer)
#   ... -- shot l24 7 <folder> (pictures; needs a window)
const Long := preload("res://scripts/long.gd")
var folder := ""

func _initialize() -> void:
	folder = part[3] if part.size() > 3 else ""
	part = PackedStringArray([part[0] if part else "plan", part[1] if part.size() > 1 else "l24", part[2] if part.size() > 2 else "0"])
	Long.long = true
	Long.drive = int(part[2])
	super()

func _meets(m: float, off: float, wide := 2.0) -> Array: # what a car there touches
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = BoxShape3D.new()
	q.shape.size = Vector3(wide, 1.2, 4.6)
	q.exclude = [car.get_rid()]
	q.transform = land.slides._at(m, off).translated_local(Vector3.UP * 1.1)
	return main.get_world_3d().direct_space_state.intersect_shape(q, 8).map(func(h: Dictionary) -> String: return str(h.collider.name))

func _plan() -> void:
	var works: Node3D = land.slides
	_check(works.list.size() == 1 and works.list[0].has("work"), "%s has road works on this drive" % part[1])
	if not ok:
		return
	var s: Dictionary = works.list[0]
	var end: float = (s.to - s.from) * 3.0
	var stuck := []
	for m in range(-12, int(end) + 13, 2):
		var hit := _meets(m, -2.4, 2.6)
		if hit:
			stuck.append([m, hit])
	for t: RefCounted in works.things:
		var near: Transform3D = works._at(0.0, 0.0)
		for m in range(0, int(end) + 1):
			if works._at(m, 0.0).origin.distance_to(t.xf.origin) < near.origin.distance_to(t.xf.origin):
				near = works._at(m, 0.0)
		if (near.affine_inverse() * t.xf.origin).x * s.side < 0.2:
			stuck.append([t.kind, near.affine_inverse() * t.xf.origin])
	_check(stuck.is_empty(), "the other lane is free, for a bus too %s" % [stuck.slice(0, 4)])
	_check(works.things.filter(func(t: RefCounted) -> bool: return t.kind == "Barrier").size() == 4 and works.things.size() > 20, "%d cones and barriers on %.0f m" % [works.things.size(), end])
	var boards: Array = land._side.find_children("*", "Label3D", true, false).filter(func(l: Node) -> bool: return "ROAD WORKS" in l.text)
	_check(boards.size() == 2, "a board on both sides of it")
	_check(not land.bad or land.bad.spot.from > s.to + 80 or land.bad.spot.to < s.from - 80, "bad road is far from it")
	for way: float in [1.0, -1.0]:
		var at: Vector3 = land._lane((s.from + s.to) / 2, way)[0]
		_check(at.distance_to(works._at(0.0 if way > 0.0 else end, 0.0).origin) > 30.0, "nobody is put down in it")
	var wait: Array = land._lane(s.from - 30, 1.0)
	main._set_car(wait[0], wait[1], 0.0, wait[2])
	car.freeze = true
	var far := Vector2(INF, -INF)
	var out := 0
	var turns := 0
	var was: float = works._way
	for f in 7200: # two minutes
		await process_frame
		var p: Vector3 = works.dozer.position
		far = Vector2(minf(far.x, works._m), maxf(far.y, works._m))
		turns += int(works._way != was)
		was = works._way
		if f % 20 == 0:
			for x: float in [-1.5, 1.5]:
				for z: float in [-1.9, 2.2]:
					var q: Vector3 = works._at(works._m + z, 0.0).affine_inverse() * (works.dozer.transform * Vector3(x, 0, z))
					out += int(q.x * s.side < 0.9 or q.x * s.side > 6.0)
		if f % 600 == 0 and absf(_ray(land.to_global(p + Vector3.UP * 0.3 + works.dozer.basis.x * 1.9), land.to_global(p + Vector3.DOWN + works.dozer.basis.x * 1.9)).get("position", Vector3.INF).y - land.to_global(p).y) > 0.3:
			out += 100
	_check(turns >= 2 and far.y - far.x > 10.0, "the bulldozer goes to and fro over %.0f m, turned %d times" % [far.y - far.x, turns])
	_check(out == 0, "on the ground and in its own lane (%d)" % out)

func _often() -> void:
	var places: Array = Long.order().filter(func(nm: String) -> bool: return nm >= "l22")
	var all: Array = land._slid
	var was: String = land.place
	var met := []
	var both := 0
	for drive in range(1, 101):
		Long.drive = drive
		var n := 0
		for nm: String in places:
			land.place = nm
			if land.Slides.some(all, drive, nm).is_empty():
				n += land.RoadWorks.plan(land).size()
				both += int(land.RoadWorks.plan(land) != land.RoadWorks.plan(land))
		met.append(n)
	land.place = was
	Long.drive = 0
	met.sort()
	_check(met[50] >= 2 and met[50] <= 4 and met[-1] <= 9, "a drive over all %d places meets %d road works (%d to %d)" % [places.size(), met[50], met[0], met[-1]])
	_check(both == 0, "always the same for one drive")

func _push(m: float, off: float, speed: float, secs: float, turn := 1.0) -> void: # straight on along the works from there
	var at: Transform3D = land.slides._at(m, off)
	var z := at.basis.z * turn
	main._set_car(land.to_global(at.origin) - land.global_position + Vector3.UP * 0.1, Vector2(z.x, z.z), speed, 0.0)
	car.throttle_override = 0.3
	for f in int(secs * 60.0):
		await physics_frame

func _crash() -> void:
	var works: Node3D = land.slides
	_check(works.list[0].has("work"), "road works")
	works._m = works._span.y # out of the way
	works.dozer.transform = works._at(works._m, works.MIDDLE)
	await _push(-12.0, 3.0, 15.0, 1.8)
	var down := {}
	for t: RefCounted in works._down:
		down[t.kind] = down.get(t.kind, 0) + 1
	_check(down.get("Cone", 0) > 0 and down.get("Barrier", 0) > 0, "cones and barriers fall over %s" % [down])
	_check(car.linear_velocity.length() > 8.0 and car.global_basis.y.y > 0.9, "the car goes on, %.0f km/h" % (car.linear_velocity.length() * 3.6))
	var end: float = (works.list[0].to - works.list[0].from) * 3.0
	var least := INF
	await _push(end + 16.0, 5.3, 12.0, 0.0, -1.0) # at the man with the flag
	for f in 120:
		await physics_frame
		for g: Array in works._goats:
			var d: Vector3 = car.to_local(land.to_global(g[2].origin + g[3].aside))
			least = minf(least, maxf(absf(d.x) - car.spec.hull.x, absf(d.z) - car.spec.hull.z))
	_check(least > 0.1, "the men jump aside, %.1f m from the car" % least)
	works._way = 1.0
	var m: float = works._m
	await _push(m - 12.0, 3.15, 12.0, 3.0)
	_check((works._at(works._m, 0.0).affine_inverse() * land.to_local(car.global_position)).z < 0.0, "nobody drives through the bulldozer")

func _shot() -> void:
	var works: Node3D = land.slides
	main.weather.apply("CLEAR")
	var end: float = (works.list[0].to - works.list[0].from) * 3.0
	var cam := Camera3D.new()
	main.add_child(cam)
	for shot: Array in [["drive", -22.0, -2.4, 11.0, null, null], ["near", -6.0, -2.4, 11.0, [7.0, -3.5, 2.2], [20.0, 3.0, 0.8]], ["men", 0.0, -2.4, 15.0, [end - 27.0, -2.5, 1.8], [end - 15.0, 3.2, 0.8]],
			["flag", -25.0, -2.4, 11.0, [-12.0, 2.0, 1.7], [0.0, 3.6, 1.1]], ["night", -14.0, -2.4, 22.0, null, null]]:
		var at: Transform3D = works._at(shot[1], shot[2])
		main._set_car(at.origin, Vector2(at.basis.z.x, at.basis.z.z), 0.0, 0.0)
		cam.current = shot[4] != null
		if shot[4]:
			cam.fov = 60.0
			cam.look_at_from_position(land.to_global(works._at(shot[4][0], shot[4][1]).origin + Vector3.UP * shot[4][2]), land.to_global(works._at(shot[5][0], shot[5][1]).origin + Vector3.UP * shot[5][2]))
		else:
			main.cam.current = true
		for f in 90:
			if paused: # the window has lost the focus
				main._set_paused(false)
			main._hud.visible = false
			main.hour = shot[3]
			await process_frame
		root.get_texture().get_image().save_png("%s/road_%s.png" % [folder, shot[0]])
	_check(true, "pictures")
