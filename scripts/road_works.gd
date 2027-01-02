extends "res://scripts/slides.gd"
# Road works on the mountain half of LONG DRIVE, in places that have no landslide on the same drive: one lane dug up behind cones
# and barriers, a bulldozer that goes to and fro in it, men who dig and men with a flag at both ends. For the traffic, the boards
# and RESET CAR it is a landslide that leaves a lane open. Models: models/road_works.py. Test: tests/road_works_test.gd

const BadRoad := preload("res://scripts/bad_road.gd")
const MIDDLE := 3.15 # m from the middle of the road to that of the closed lane's work
const BARS := 10.5   # m from either end to the barriers; the cones close the lane before them

var dozer: StaticBody3D
var _blade: MeshInstance3D
var _steel: ShaderMaterial
var _span := Vector2.ZERO # m along the works between which the bulldozer goes
var _m := 0.0             # where it is
var _way := 1.0

static func plan(land: Node, bad := {}) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([land.drive, land.place, "road works"])
	if not land.drive or rng.randf() > 0.5: # tests with drive 0 look at the landslides
		return []
	for k in 60:
		var long := rng.randi_range(20, 28)
		var from := rng.randi_range(land._open[0] + 80, maxi(land._open[1] - 80 - long, land._open[0] + 80))
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		if _blocked(land, from, side) or _blocked(land, from + long, side) or not BadRoad._free(land, from, from + long, [bad] if bad else []):
			continue
		var bend := 0.0
		for i in range(from, from + long):
			bend += absf(land._left(i).angle_to(land._left(i + 1)))
		if bend < 0.7:
			return [{from = from, to = from + long, side = side, falls = false, closed = false, work = true}]
	return []

func lay(road: Node3D, spots: Array) -> void:
	land = road
	list = spots
	_main = road._main
	_rng.seed = 23
	_crew_labels.resize(1)
	_crew = [{closed = false, clear = false}]
	var s: Dictionary = list[0]
	var end: float = (s.to - s.from) * land.STEP
	_span = Vector2(BARS + 4.5, end - 26.0)
	_m = _span.x
	_dig(end)
	var mat := _works_paint()
	var lib := models()
	Gfx.rest()
	var cones: Array[Transform3D] = []
	for m: float in [0.0, 2.25, 4.5, 6.75]: # across the lane at both ends, then along the middle of the road
		for at: float in [m, end - m]:
			cones.append(_at(at, lerpf(4.5, 0.4, m / 9.0)))
	for k in int((end - 18.0) / 4.0) + 1:
		cones.append(_at(9.0 + k * (end - 18.0) / int((end - 18.0) / 4.0), 0.4))
	_breakable("Cone", Things.model("cone", null), _paint, cones)
	var bars: Array[Transform3D] = []
	for off: float in [1.55, 3.6]:
		for at: float in [BARS, end - BARS]:
			bars.append(_at(at, off))
	_breakable("Barrier", lib.Barrier, mat, bars)
	var heap := MeshInstance3D.new()
	heap.name = "WorksHeap"
	heap.mesh = lib.Heap
	heap.material_override = mat
	heap.visibility_range_end = 400.0
	heap.transform = _at(end - 15.0, MIDDLE)
	add_child(heap)
	var shape: Array = lib.Heap.surface_get_arrays(0)
	Gfx.solid(heap, shape[Mesh.ARRAY_VERTEX], shape[Mesh.ARRAY_INDEX])
	heap.get_child(-1).add_to_group(&"solid")
	_men("Digger", lib.Digger, mat, [_at(end - 18.1, 2.5), _at(end - 18.3, 3.9), _at(end - 11.9, 2.6, PI)])
	_men("Flagman", lib.Flagman, mat, [_at(-3.0, 5.35, PI).translated(VERGE), _at(end + 3.0, 5.35).translated(VERGE)])
	dozer = _bulldozer(lib, mat, [[Vector3(2.7, 1.5, 3.7), Vector3(0, 0.8, -0.1)], [Vector3(1.7, 1.2, 1.6), Vector3(0, 2.1, -0.7)], [Vector3(2.95, 1.1, 0.4), Vector3(0, 0.6, 2.05)]])
	dozer.name = "WorksBulldozer"
	dozer.transform = _at(_m, MIDDLE)
	_blade = dozer.get_node("Blade")
	_steel = _blade.material_override
	add_child(dozer)

func _at(m: float, off: float, turn := 0.0) -> Transform3D: # m along the works, off m from the middle of the road into the closed lane
	return _by(list[0], m, off, turn)

func _dig(end: float) -> void: # no asphalt is left of the lane
	var g := Geo.new()
	var offs := [0.8, 1.3, 2.0, 2.7, 3.4, 4.1, 4.7]
	var rows := int(end - 14.0)
	for j in rows + 1:
		for k in offs.size():
			var rim: bool = j == 0 or j == rows or k == 0 or k == offs.size() - 1
			var ragged := _rng.randf_range(-0.2, 0.2)
			g.v.append(_at(7.0 + j * (end - 14.0) / rows, offs[k] + ragged).origin + Vector3.UP * (-0.02 if rim else _rng.randf_range(0.02, 0.06)))
			g.n.append(Vector3.UP)
			g.uv.append(Vector2(99.0, j))
			g.uv2.append(Vector2.ZERO)
			g.col.append(Color(_rng.randf_range(0.0, 0.45), 0.0, 0.0))
			if j < rows and k < offs.size() - 1:
				var a := j * offs.size() + k
				var b := a + offs.size()
				g.idx.append_array([a, b, b + 1, a, b + 1, a + 1] if list[0].side < 0.0 else [a, b + 1, b, a, a + 1, b + 1])
	var mi := MeshInstance3D.new()
	mi.name = "GravelWorks" # car.gd reads the grip from it
	mi.mesh = g.mesh()
	mi.material_override = BadRoad.surface(land, true)
	mi.visibility_range_end = 600.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	Gfx.solid(mi, g.v, g.idx)

func _process(delta: float) -> void:
	if _main == null or not is_instance_valid(_main) or _main.car == null:
		return
	var here: Vector3 = _main.car.global_position - global_position
	if here.distance_to(dozer.position) > 300.0:
		if _sound:
			_sound.stop()
		return
	hop(_folk, delta)
	if _sound == null or not _sound.playing:
		_start_machine_sound()
	if _sound:
		_sound.position = dozer.position
	_drive(here, delta)

func _drive(here: Vector3, delta: float) -> void: # pushes forwards with the blade down, backs with it up
	var up := 0.0 if _way > 0.0 else -0.2
	if not is_equal_approx(_blade.rotation.x, up):
		_blade.rotation.x = move_toward(_blade.rotation.x, up, delta * 0.15)
		return
	var m := clampf(_m + _way * delta * (0.9 if _way > 0.0 else 1.5), _span.x, _span.y)
	var to := _at(m, MIDDLE)
	if here.distance_to(to.origin) < 7.0 and here.distance_to(to.origin) < here.distance_to(dozer.position): # it does not run anybody over
		return
	dozer.transform = to
	_steel.set_shader_parameter("roll", m)
	_m = m
	if m == (_span.y if _way > 0.0 else _span.x):
		_way = -_way
