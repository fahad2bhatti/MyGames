extends "res://tests/pak_test.gd"
# Landslides on LONG DRIVE (scripts/slides.gd): a lane stays free past each, a closed road is cleared while one waits, rocks fall
# in front of the car and are gone again, and nobody is put down inside one.
#   godot --headless --fixed-fps 60 --path . --script res://tests/slides_test.gd -- plan l32    (any place from l22 to l39)
#   ... -- plan l32 4    (the same, as drive number 4 has it)
#   ... -- often l32     (how many a drive meets)
#   ... -- work l32      (a closed road)
#   ... -- rocks l32     (drives past until some fall)
#   ... -- shot <folder> (pictures of l32; needs a window)
const Long := preload("res://scripts/long.gd")

func _initialize() -> void:
	var drive_no: String = part[2] if part.size() > 2 else "0"
	part = PackedStringArray(["plan", "l32", ""] if part.is_empty() else ([part[0], "l32", part[1]] if part[0] == "shot" else [part[0], part[1] if part.size() > 1 else "l32", ""]))
	Long.long = true
	Long.drive = int(drive_no)
	super()

# What of the slide a car as wide as SARDAR touches in the lane away from it (share > 0) or in the one below it
func _meets(s: Dictionary, share: float) -> Array:
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 1.2, 4.6)
	q.shape = box
	q.exclude = [car.get_rid()]
	var out := []
	for i in range(s.from - 3, s.to + 4):
		var off: float = -s.side * share * land.half[i]
		var t: Transform3D = land.slides._frame(i, off)
		q.transform = Transform3D(t.basis, t.origin + Vector3.UP * 1.1)
		for h: Dictionary in main.get_world_3d().direct_space_state.intersect_shape(q, 8):
			var nm := str(h.collider.name)
			if nm.begins_with("Slide") and not nm in out:
				out.append(nm)
	return out

func _plan() -> void:
	var list: Array = land.slides.list
	var n: int = land.half.size()
	_check(list.size() >= 1 or part[1] != "l32" or Long.drive, "%d landslides on %.1f km, %d closed" % [list.size(), n * land.STEP / 1000.0, list.filter(func(s: Dictionary) -> bool: return s.closed).size()])
	var stuck := []
	var bare := []
	for k in list.size():
		var s: Dictionary = list[k]
		if _meets(s, 0.55).is_empty() == s.closed:
			stuck.append([k, s.closed, _meets(s, 0.55)])
		if _meets(s, -0.5).is_empty():
			bare.append(k)
		for way: float in [1.0, -1.0]:
			var at: Vector3 = land._lane((s.from + s.to) / 2, way)[0]
			if at.distance_to(land.on(s.from if way > 0.0 else s.to, 0.0)) < 25.0:
				stuck.append([k, "a start in it"])
	_check(stuck.is_empty(), "the other lane is free, but where the road is closed %s" % [stuck.slice(0, 4)])
	for h: MeshInstance3D in land.slides.find_children("SlideHeap*", "MeshInstance3D", true, false):
		var up := 0.0
		for v: Vector3 in h.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]:
			up += v.y
		if up <= 0.0:
			bare.append(h.name)
	_check(bare.is_empty(), "debris lies in the near lane of each %s" % [bare])
	var boards: Array = land._side.find_children("*", "Label3D", true, false).map(func(l: Node) -> String: return l.text)
	var wait: int = boards.filter(func(t: String) -> bool: return "PLEASE WAIT" in t).size()
	var warn: int = boards.filter(func(t: String) -> bool: return "LANDSLIDE" in t).size()
	var at: Array = land._side.find_children("*", "Label3D", true, false).map(func(l: Node3D) -> Array: return [l.global_position, l.global_basis.z, l.text])
	var hidden := []
	for a: Array in at:
		for b: Array in at:
			var d: Vector3 = b[0] - a[0]
			if ("LANDSLIDE" in a[2] or "4X4" in a[2]) and a[1].dot(b[1]) > 0.7 and d.dot(a[1]) > 1.0 and d.dot(a[1]) < 25.0 and absf(d.dot(a[1].cross(Vector3.UP))) < 3.0:
				hidden.append([a[2], b[2]])
	_check(hidden.is_empty(), "no board stands before them %s" % [hidden.slice(0, 2)])
	_check(wait == 2 * list.filter(func(s: Dictionary) -> bool: return s.closed).size() and warn == 2 * list.size(), "a board on both sides of each: %d, %d of them PLEASE WAIT" % [warn, wait])

func _often() -> void:
	var all: Array = land.slides.list
	var places: Array = Long.order().filter(func(nm: String) -> bool: return nm >= "l22")
	var met := []
	var shut := []
	var spots := {}
	for drive in range(1, 401):
		var here := [0, 0]
		for nm: String in places:
			var some: Array = land.Slides.some(all, drive, nm)
			if some.size() > 1 or some != land.Slides.some(all, drive, nm):
				here[0] = 1000
			for s: Dictionary in some:
				here[0] += 1
				here[1] += int(s.closed)
				if nm == "l32":
					spots[s.from] = spots.get(s.from, 0) + 1
		met.append(here[0])
		shut.append(here[1])
	met.sort()
	shut.sort()
	_check(met[-1] <= places.size() and met[200] >= 8 and met[200] <= 15, "a drive over all %d places meets %d landslides (%d to %d)" % [places.size(), met[200], met[0], met[-1]])
	_check(shut[0] <= 1 and shut[200] >= 2 and shut[200] <= 5, "the road is closed %d times (%d to %d)" % [shut[200], shut[0], shut[-1]])
	_check(spots.size() == all.size() and spots.values().reduce(func(a: int, b: int) -> int: return a + b) < 320, "not always there, and not always at the same spot of l32 %s" % [spots])

func _closed() -> int:
	for k in land.slides.list.size():
		if land.slides.list[k].closed:
			return k
	return -1

func _work() -> void:
	var k := _closed()
	_check(k >= 0 and land.slides.shut(k), "a closed road")
	if k < 0:
		return
	var s: Dictionary = land.slides.list[k]
	var at: Array = land._lane(s.from - 30, 1.0)
	main._set_car(at[0], at[1], 0.0, at[2])
	var told := ""
	var secs := 0.0
	var past := -INF # m beyond the far end, for who does not wait but pushes on in the lane that is being cleared
	while land.slides.shut(k) and secs < 80.0:
		await physics_frame
		secs += 1.0 / 60.0
		var i := int(main._nearest(car.global_position).x)
		past = maxf(past, (i - s.to) * land.STEP)
		var go: Vector3 = car.to_local(land.on(i + 4, -s.side * land.half[i] * 0.5))
		car.steer_override = clampf(atan2(go.x, go.z) * 2.0, -1.0, 1.0)
		car.throttle_override = 1.0 if car.linear_velocity.length() < 8.0 else 0.0
		if not told:
			told = land.loading(car.global_position - land.global_position)
	_check(secs > 40.0 and secs < 60.0, "cleared after %.0f s of waiting (%s)" % [secs, told])
	car.throttle_override = 0.0
	_check(past < 0.0, "nobody gets through before that: %.0f m to go" % -past)
	_check(_meets(s, 0.55).is_empty(), "one can pass now %s" % [_meets(s, 0.55)])
	var boards: Array = land._side.find_children("*", "Label3D", true, false).filter(func(l: Node) -> bool: return "ONE LANE OPEN" in l.text)
	_check(boards.size() == 2, "its boards say ONE LANE OPEN")

func _rocks() -> void:
	var fell := 0
	var gone := true
	for s: Dictionary in land.slides.list:
		if not s.falls:
			continue
		var at: Array = land._lane(s.from - 45, 1.0)
		main._set_car(at[0], at[1], 10.0, at[2])
		car._prev_h = car.linear_velocity
		land.slides._cool = 0.0
		var most := 0
		for f in 900: # held in its lane at 10 m/s up to 40 m before it
			var i := int(main._nearest(car.global_position).x)
			var go: Array = land._lane(i, 1.0)
			if i < s.from - 16:
				car.linear_velocity = Vector3(go[1].x, 0.0, go[1].y) * 10.0 + Vector3.UP * car.linear_velocity.y
			else:
				car.linear_velocity *= Vector3(0.9, 1.0, 0.9)
			car._prev_h = car.linear_velocity * Vector3(1, 0, 1)
			await physics_frame
			most = maxi(most, land.slides.rocks().size())
		fell += int(most > 0)
		gone = gone and land.slides.rocks().is_empty() and land.find_children("SlideFallingRock*", "StaticBody3D", true, false).all(func(b: Node) -> bool: return b.collision_layer == 0)
	_check(fell > 0, "rocks fell in front of the car at %d of the slides" % fell)
	_check(gone, "and are gone after it")

func _shot() -> void:
	var k := _closed()
	var s: Dictionary = land.slides.list[k]
	main.weather.apply("CLEAR")
	for shot: Array in [["wait", s, 34, 1.0, 0.5], ["work", s, 8, 1.0, 20.0], ["open", s, 6, 1.0, 55.0], ["other", land.slides.list[int(k == 0)], 6, 1.0, 0.0]]:
		var i: int = shot[1].from - shot[2]
		main._set_car(land.on(i, -land.half[i] * 0.5), land._lane(i, 1.0)[1], 0.0, 0.0)
		land.slides._crew[k].time = maxf(land.slides._crew[k].time, shot[4])
		for f in 40:
			if paused: # the window has lost the focus
				main._set_paused(false)
			main._hud.visible = false
			main.hour = 11.0
			await process_frame
		root.get_texture().get_image().save_png("%s/slide_%s.png" % [part[2], shot[0]])
	_check(true, "pictures of slide %d" % k)
