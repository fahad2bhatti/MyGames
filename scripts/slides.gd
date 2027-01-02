extends "res://scripts/desert_props.gd"
# Landslides on the mountain half of LONG DRIVE: one lane under debris, rocks that fall as one comes near, and closed roads
# that a bulldozer and its crew clear while one waits (shut()); models: models/road_works.py. way_traffic.gd takes turns round them. Test: tests/slides_test.gd

const HILL := 30.0 # m from the middle of the road: the ground beside it is level for some 12 m
const WORK := 50.0 # s the crew needs
const VERGE := Vector3.DOWN * 0.16 # it slopes away from the asphalt
const Folk := preload("res://scripts/desert_folk.gd")
const WEIGHT := { # as in desert_props.gd: none of them stops a car
	Cone = {r = 0.17, h = 0.72, mass = 3.0, hold = 15.0},
	Barrier = {r = 0.5, h = 1.2, mass = 32.0, hold = 150.0},
}
const LOOK := """shader_type spatial;
uniform float roll;
varying flat float lamp;
void vertex() {
	float mine = float(INSTANCE_ID) * 1.7;
	if (UV.y > 0.75) { // the arm with the flag, from the shoulder
		float a = 0.32 * sin(TIME * 2.6 + mine);
		vec2 p = VERTEX.xy - vec2(0.2, 1.39);
		VERTEX.xy = vec2(0.2, 1.39) + mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * p;
	} else if (UV.y > 0.25) { // who digs bends from the hip
		float a = 0.16 - 0.24 * sin(TIME * 2.1 + mine);
		vec2 p = VERTEX.yz - vec2(0.98, 0.0);
		VERTEX.yz = vec2(0.98, 0.0) + mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * p;
	}
	if (UV2.y > 0.5) { // each shoe of a track moves on to where the next one was
		VERTEX.yz += vec2(sin(UV2.x * TAU), cos(UV2.x * TAU)) * fract(roll / 0.17) * 0.17;
	}
	lamp = UV.x * step(0.5, fract(TIME * 1.2 + mine * 0.3));
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.65;
	SPECULAR = 0.35;
	EMISSION = COLOR.rgb * lamp * 2.5;
}
"""

var land: Node3D
var list: Array = []
var _rocks: Array[Dictionary] = []
var _approach := {}
var _drop: Dictionary = {}
var _cool := 0.0
var _job_line := ""
var _crew_labels := []
var _loaders: Array[Dictionary] = []
var _sound: AudioStreamPlayer3D
var _rock_meshes: Array[Mesh] = []
var _crew := []
var _folk: Folk

static func plan(land: Node) -> Array:
	if not land.long or land.place < "l22":
		return []
	var out := []
	var rng := RandomNumberGenerator.new()
	rng.seed = abs(land.place.hash()) ^ 88421
	var next_at: int = land._open[0] + 80 + rng.randi_range(0, 500)
	var naran_start := roundi((269400.0 - land._shift) / 3.0) if land.place == "l32" else -1
	var i: int = next_at
	while i < land._open[1] - 60:
		if i % 240 == 0:
			Gfx.rest()
		if naran_start >= 0 and abs(i - naran_start) < 55:
			i += 24
			continue
		var chosen := 0.0
		var rise := 7.0
		for side: float in [-1.0, 1.0]:
			var p: Vector3 = land.on(i, side * HILL)
			var road: Vector3 = land.on(i, 0.0)
			var delta: float = land.ground(p) - road.y
			if delta > rise:
				rise = delta
				chosen = side
		if chosen != 0.0 and not _blocked(land, i, chosen):
			var span := rng.randi_range(900, 1500)
			var from := i
			var to: int = mini(from + rng.randi_range(6, 12), land._open[1] - 30)
			var hillside: bool = to - from >= 6
			for j in range(from, to + 1, 3):
				var p: Vector3 = land.on(j, chosen * HILL)
				var road: Vector3 = land.on(j, 0.0)
				if land.ground(p) - road.y < 5.0:
					hillside = false
					break
			if hillside:
				var closed: bool = (land.place == "l32" and out.is_empty()) or rng.randi() % 4 == 0
				out.append({from = from, to = to, side = chosen, falls = rng.randf() < 0.5, closed = closed})
				next_at = from + span
				i = next_at
				continue
		i += 24
	if naran_start >= 0 and not out.is_empty():
		var closest := 0
		for k in range(1, out.size()):
			if abs(out[k].from - naran_start) < abs(out[closest].from - naran_start):
				closest = k
		out[closest].closed = true
	return some(out, land.drive, land.place) if land.drive else out

# What one drive meets of all these: in two places (9 km each) of three, one slide and no more, and elsewhere the next time.
static func some(all: Array, drive: int, place: String) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([drive, place])
	if all.is_empty() or rng.randf() > 0.67:
		return []
	var one: Dictionary = all[rng.randi() % all.size()].duplicate()
	one.closed = rng.randf() < 0.3
	return [one]

static func _blocked(land: Node, i: int, side: float) -> bool:
	if i < land._open[0] + 76 or i > land._open[1] - 50 or land._beside(land.on(i, side * 10.0)):
		return true
	for b: Array in land._d.get("decks", []):
		if i >= b[0] - 56 and i <= b[1] + 56:
			return true
	for part: String in ["HOUSES", "BAZAAR"]:
		var d: PackedFloat32Array = land._part(part)
		for k in range(0, d.size(), 10):
			var q := Vector2(d[k], d[k + 1])
			var p: Vector3 = land.on(i, side * 12.0)
			if q.distance_to(Vector2(p.x, p.z)) < 45.0:
				return true
	return false

func lay(road: Node3D, spots: Array) -> void:
	land = road
	list = spots
	_main = road._main
	_rng.seed = 17
	_posts = body("SlideLoose", &"solid")
	_posts.name = "SlideLooseBody"
	_rock_meshes = [_lump(31), _lump(67), _lump(109)]
	_crew_labels.resize(list.size())
	_crew.resize(list.size())
	var closed := list.any(func(s: Dictionary) -> bool: return s.closed)
	var lib := models() if closed else {}
	var mat := _works_paint() if closed else null
	for n: int in list.size():
		var s: Dictionary = list[n]
		_heap(s, n, s.side)
		var clear_heap: MeshInstance3D
		if s.closed:
			clear_heap = _heap(s, n + 71, -s.side, true)
		_boulders(s, n)
		_stones(s, n)
		var loader: Node3D
		_crew[n] = {closed = s.closed, clear = false, clear_heap = clear_heap, loader = null, time = 0.0, step = 0}
		if s.closed:
			loader = _loader(s, n, lib, mat)
			_crew[n].loader = loader
		if s.falls:
			var r := {spot = n, bodies = []}
			var count := 1 + n % 3
			for _k in count:
				var body := StaticBody3D.new()
				body.name = "SlideFallingRock"
				body.visible = false
				body.collision_layer = 0
				var collision := CollisionShape3D.new()
				var sphere := SphereShape3D.new()
				sphere.radius = 0.72
				collision.shape = sphere
				body.add_child(collision, true)
				add_child(body, true)
				r.bodies.append(body)
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = _rock_meshes[n % _rock_meshes.size()]
			mm.instance_count = count
			var seen := MultiMeshInstance3D.new()
			seen.name = "SlideFallingRocks"
			seen.multimesh = mm
			seen.visible = false
			seen.visibility_range_end = 400.0
			seen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(seen, true)
			r.visual = seen
			r.multimesh = mm
			_rocks.append(r)
		if s.closed:
			_machine_props(s, lib, mat)
		Gfx.rest(5)

# A mound of earth over one lane and up the hill, or (other_lane) over the lane that the crew clears. Steep where a car meets it.
func _heap(s: Dictionary, seed_: int, side: float, other_lane := false) -> MeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_ * 131 + int(s.from)
	var mid: int = (s.from + s.to) / 2
	var rail: float = land._rail[mid]
	var across := [-0.3, 0.3, 1.3, rail * 0.55, rail - 0.8, rail - 0.1] if other_lane else [0.1, 0.8, 2.0, 4.0, rail + 0.6, 10.0, 16.0, 22.0]
	var high := [0.0, 1.0, 1.5, 1.6, 1.0, 0.0] if other_lane else [0.0, 1.0, 1.5, 1.9, 2.0, 1.6, 1.2, 0.0]
	var along := [0.0, 0.05, 0.16, 0.33, 0.5, 0.67, 0.84, 0.95, 1.0]
	var anchor: Vector3 = land.on(mid, 0.0)
	var points := PackedVector3Array()
	var indices := PackedInt32Array()
	var wide := across.size()
	for j in along.size():
		var x: float = lerpf(s.from, s.to, along[j])
		for k in wide:
			var off: float = side * (across[k] + (rng.randf_range(-0.25, 0.25) if k in range(1, wide - 1) else 0.0))
			var p: Vector3 = land.on(floori(x), off).lerp(land.on(floori(x) + 1, off), x - floorf(x))
			if across[k] > rail:
				p.y = land.ground(p)
			p.y += high[k] * [0.0, 0.75, 1.0, 1.05, 1.0, 1.1, 1.0, 0.75, 0.0][j] * rng.randf_range(0.8, 1.2) - 0.25
			points.append(p - anchor)
	for j in along.size() - 1:
		for k in wide - 1:
			var a := j * wide + k
			var b := a + wide
			indices.append_array([a, b, b + 1, a, b + 1, a + 1] if side < 0.0 else [a, b + 1, b, a, a + 1, b + 1])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for f in range(0, indices.size(), 3):
		st.set_color(Color(0.36, 0.30, 0.22) * rng.randf_range(0.8, 1.15))
		for k in 3:
			st.add_vertex(points[indices[f + k]])
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	st.set_material(mat)
	var mi := MeshInstance3D.new()
	mi.name = "SlideHeapClear" if other_lane else "SlideHeap"
	mi.mesh = st.commit()
	mi.visibility_range_end = 500.0
	mi.position = anchor
	add_child(mi, true)
	Gfx.solid(mi, points, indices)
	mi.get_child(-1).add_to_group(&"solid")
	return mi

func _boulders(s: Dictionary, seed_: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_ * 83 + int(s.from)
	var mesh: Mesh = _rock_meshes[seed_ % _rock_meshes.size()]
	var transforms: Array[Transform3D] = []
	for k in 4:
		var i: int = rng.randi_range(s.from + 1, s.to - 1)
		var off: float = s.side * rng.randf_range(1.1, 4.1)
		var p: Vector3 = land.on(i, off, 1.35) # on the heap
		var size := rng.randf_range(0.45, 0.9)
		transforms.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size * 0.55, size * 0.44, size * 0.55)), p))
		var body := StaticBody3D.new()
		body.name = "SlideBoulder"
		body.position = p
		body.collision_layer = 1
		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = size
		shape.shape = sphere
		body.add_child(shape, true)
		add_child(body, true)
		Gfx.rest()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var seen := MultiMeshInstance3D.new()
	seen.name = "SlideBoulders"
	seen.multimesh = mm
	seen.visibility_range_end = 400.0
	seen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(seen, true)

func _stones(s: Dictionary, seed_: int) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.18
	mesh.height = 0.32
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.44, 0.41, 0.36)
	mat.roughness = 1.0
	mesh.material = mat
	var at: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_ * 191 + int(s.from)
	for k in 20:
		var i: int = rng.randi_range(s.from - 3, s.to + 3)
		var off: float = s.side * rng.randf_range(-1.7, 0.2) # some lie on in the free lane
		at.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.7, 1.7)), land.on(i, off, 0.25)))
	var stones := add("SlideStone", mesh, mat, at)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = at.size()
	for i in at.size():
		mm.set_instance_transform(i, at[i])
	var seen := MultiMeshInstance3D.new()
	seen.name = "SlideStones"
	seen.multimesh = mm
	seen.visibility_range_end = 400.0
	seen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(seen, true)
	for i in stones.size():
		stones[i].draws.append([mm, i, at[i]])

func add(kind: String, mesh: Mesh, mat: Material, at: Array[Transform3D]) -> Array[Thing]:
	_meshes[kind] = mesh
	_mats[kind] = mat
	var out: Array[Thing] = []
	for xf in at:
		var t := Thing.new()
		var scale := xf.basis.get_scale().x
		t.kind = kind
		t.spec = {far = 0.0, soft = true, r = 0.2 * scale, h = 0.28 * scale, mass = 2.0 * scale * scale * scale, hold = 15.0 * scale * scale}
		t.xf = xf
		var mid := xf * mesh.get_aabb().get_center()
		t.at = Vector2(mid.x, mid.z)
		var cell := Vector2i((t.at / CELL).floor())
		if not _cells.has(cell):
			_cells[cell] = [] as Array[Thing]
		_cells[cell].append(t)
		things.append(t)
		out.append(t)
	return out

func _lump(seed_: int) -> Mesh:
	var dirs := PackedVector3Array([
		Vector3(-1, 1.618, 0), Vector3(1, 1.618, 0), Vector3(-1, -1.618, 0), Vector3(1, -1.618, 0),
		Vector3(0, -1, 1.618), Vector3(0, 1, 1.618), Vector3(0, -1, -1.618), Vector3(0, 1, -1.618),
		Vector3(1.618, 0, -1), Vector3(1.618, 0, 1), Vector3(-1.618, 0, -1), Vector3(-1.618, 0, 1)])
	var faces := PackedInt32Array([0,11,5, 0,5,1, 0,1,7, 0,7,10, 0,10,11, 1,5,9, 5,11,4, 11,10,2, 10,7,6, 7,1,8,
		3,9,4, 3,4,2, 3,2,6, 3,6,8, 3,8,9, 4,9,5, 2,4,11, 6,2,10, 8,6,7, 9,8,1])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for d in dirs:
		var radius := rng.randf_range(0.82, 1.18)
		vertices.append(d * radius)
		normals.append(d.normalized())
		colors.append(Color(0.43, 0.40, 0.35) * rng.randf_range(0.78, 1.12))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = faces
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mesh.surface_set_material(0, mat)
	return mesh

func _loader(s: Dictionary, n: int, lib: Dictionary, mat: ShaderMaterial) -> Node3D:
	var root := _bulldozer(lib, mat, [[Vector3(3.3, 2.8, 5.2), Vector3(0, 1.4, 0.8)]]) # nobody gets past it before the lane is open
	root.name = "SlideLoader"
	root.collision_layer = 0 # until it comes
	root.visible = false
	add_child(root, true)
	_crew[n].blade = root.get_node("Blade")
	return root

func _bulldozer(lib: Dictionary, mat: ShaderMaterial, boxes: Array) -> StaticBody3D: # boxes: [size, middle]
	var root := StaticBody3D.new()
	root.add_to_group(&"solid")
	for b: Array in boxes:
		var cs := CollisionShape3D.new()
		cs.shape = BoxShape3D.new()
		cs.shape.size = b[0]
		cs.position = b[1]
		root.add_child(cs)
	var steel: ShaderMaterial = mat.duplicate() # its tracks turn
	for nm: String in ["Bulldozer", "Blade"]:
		var mi := MeshInstance3D.new()
		mi.name = nm
		mi.mesh = lib[nm]
		mi.material_override = steel
		mi.visibility_range_end = 400.0
		root.add_child(mi)
	root.get_node("Blade").position = Vector3(0, 0.5, 0.1)
	return root

static func models() -> Dictionary:
	var lib := {}
	var scene: Node = load("res://assets/road_works.glb").instantiate()
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		lib[str(mi.name)] = mi.mesh
	scene.free()
	return lib

static func _works_paint() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = Gfx._shader("road works", LOOK)
	return mat

func _machine_props(s: Dictionary, lib: Dictionary, mat: ShaderMaterial) -> void:
	var end: float = (s.to - s.from) * land.STEP
	_men("Digger", lib.Digger, mat, [_by(s, -2.2, 2.3), _by(s, -2.4, 3.7), _by(s, end + 2.2, 2.9, PI)])
	_men("Flagman", lib.Flagman, mat, [_by(s, -13.0, 5.35, PI).translated(VERGE), _by(s, end + 13.0, 5.35).translated(VERGE)])
	var cones: Array[Transform3D] = []
	for m: float in [-36.0, -16.0, end + 16.0, end + 36.0]:
		for side: float in [5.1, -5.1]:
			cones.append(_by(s, m, side).translated(VERGE * 0.6))
	_breakable("Cone", Things.model("cone", null), _paint, cones)

func _many_of(nm: String, mesh: Mesh, mat: Material, at: Array[Transform3D], far: float) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = at.size()
	for i in at.size():
		mm.set_instance_transform(i, at[i])
	var seen := MultiMeshInstance3D.new()
	seen.name = nm
	seen.multimesh = mm
	seen.material_override = mat
	seen.visibility_range_end = far
	add_child(seen)
	return mm

func _breakable(kind: String, mesh: Mesh, mat: Material, at: Array[Transform3D]) -> void:
	var mm := _many_of(kind + "s", mesh, mat, at, 400.0)
	var them := add(kind, mesh, mat, at)
	for i in them.size():
		them[i].spec.merge(WEIGHT[kind], true)
		them[i].draws.append([mm, i, at[i]])

func _men(kind: String, mesh: Mesh, mat: Material, at: Array[Transform3D]) -> void:
	if _folk == null: # only for how they jump aside
		_folk = Folk.new()
		_folk._main = _main
		_folk.set_process(false)
		add_child(_folk)
	var mm := _many_of(kind + "s", mesh, mat, at, 250.0)
	herd(range(at.size()).map(func(i: int) -> Array: return [mm, i, at[i]]), _folk)

func _by(s: Dictionary, m: float, off: float, turn := 0.0) -> Transform3D: # m from where it begins, off m from the middle of the road towards its side
	var x: float = s.from + m / land.STEP
	off *= s.side
	return _frame(floori(x), off).interpolate_with(_frame(floori(x) + 1, off), x - floorf(x)).rotated_local(Vector3.UP, turn)

func _frame(i: int, off: float) -> Transform3D:
	var p: Vector3 = land.on(i, off)
	var tangent: Vector3 = land.on(i + 1, off) - land.on(i - 1, off)
	return Transform3D(Basis(Vector3.UP, atan2(tangent.x, tangent.z)), p)

func bind_board(n: int, labels: Array[Label3D]) -> void:
	_crew_labels[n] = labels
	if _crew[n].closed:
		_set_board(n)

func _set_board(n: int) -> void:
	var text := "ONE LANE OPEN\nDRIVE SLOWLY\n" if _crew[n].clear else "ROAD CLOSED\nLANDSLIDE\nPLEASE WAIT"
	for label: Label3D in _crew_labels[n]:
		label.text = text

func shut(n: int) -> bool:
	return _crew[n].closed and not _crew[n].clear

func loading() -> String:
	return _job_line

func rocks() -> Array:
	var out := []
	if _drop.is_empty() or _main == null or not is_instance_valid(_main) or _main.car == null:
		return out
	var here: Vector3 = _main.car.global_position - global_position
	if here.distance_to(land.on((_drop.spot.from + _drop.spot.to) / 2, 0.0)) > 400.0:
		return out
	var elapsed: float = _drop.elapsed
	if elapsed < 2.0 or elapsed > 8.0:
		return out
	var t := clampf((elapsed - 2.0) / 6.0, 0.0, 1.0)
	for k in _drop.count:
		out.append({at = _rock_at(_drop.spot, t, k), r = 0.72})
	return out

func _rock_at(s: Dictionary, t: float, k: int) -> Vector3: # down the hill, over the road and off it again
	var u := clampf(t * 1.3 - k * 0.14, 0.0, 1.0)
	var x := clampf(s.from - 9.0 + k * 2.3 + u * 1.5, 0.0, land.half.size() - 2.0)
	var off: float = s.side * lerpf(HILL, -12.0, u)
	var p: Vector3 = land.on(floori(x), off).lerp(land.on(floori(x) + 1, off), x - floorf(x))
	if absf(off) > land._rail[int(x)]:
		p.y = maxf(land.ground(p), p.y - 6.0)
	return p + Vector3.UP * (0.6 + absf(sin(u * PI * 5.0)) * 1.3)

func _process(delta: float) -> void:
	if _main == null or not is_instance_valid(_main) or _main.car == null:
		return
	var car: RigidBody3D = _main.car
	var here: Vector3 = car.global_position - global_position
	var near := false
	for s: Dictionary in list:
		if here.distance_to(land.on((s.from + s.to) / 2, 0.0)) <= 400.0:
			near = true
			break
	if not near:
		if not _drop.is_empty():
			_hide_rocks()
			_drop.clear()
		_job_line = ""
		return
	_cool = maxf(_cool - delta, 0.0)
	hop(_folk, delta)
	for j in _rocks.size():
		var spot: Dictionary = list[_rocks[j].spot]
		var distance := here.distance_to(land.on((spot.from + spot.to) / 2, 0.0))
		var key: int = _rocks[j].spot
		var was: float = _approach.get(key, INF)
		if _drop.is_empty() and _cool == 0.0 and _approach.has(key) and distance >= 60.0 and distance <= 110.0 and distance < was:
			_drop = {index = j, spot = spot, elapsed = 0.0, count = _rocks[j].bodies.size(), warned = false, hit = false}
			_cool = 40.0
		_approach[key] = distance
	if not _drop.is_empty():
		_drop.elapsed += delta
		if _drop.elapsed <= 2.0 and not _drop.warned:
			_drop.warned = true
			_main.sfx.one("thud", -16.0, 0.48, 0.4)
			_main.impact_dust.global_position = global_position + land.on(_drop.spot.from, _drop.spot.side * 10.0, 1.0)
			_main.impact_dust.restart()
		if _drop.elapsed > 8.0:
			_hide_rocks()
			_drop.clear()
	_job_line = ""
	for n in list.size():
		var c: Dictionary = _crew[n]
		if c.clear or not c.closed:
			continue
		var s: Dictionary = list[n]
		if here.distance_to(land.on((s.from + s.to) / 2, 0.0)) > 250.0:
			if c.loader.visible and _sound:
				_sound.stop()
			c.loader.visible = false
			c.loader.collision_layer = 0
			continue
		if not c.loader.visible:
			c.loader.visible = true
			c.loader.collision_layer = 1
			_start_machine_sound()
		c.time += delta
		_job_line = "ROAD CREW AT WORK  0:%02d" % maxi(0, ceili(WORK - c.time))
		_move_loader(n)
		while c.step < mini(5, int(c.time / WORK * 5.0)): # it gets lower bit by bit, also under who stands on it
			c.step += 1
			c.clear_heap.position.y -= 0.45
		if c.step == 5:
			c.clear = true
			c.clear_heap.visible = false
			(c.clear_heap.get_child(-1) as StaticBody3D).collision_layer = 0
			_set_board(n)
			_job_line = ""
			c.loader.transform = _frame((s.from + s.to) / 2, s.side * 3.0).translated(Vector3.UP * 1.5) # out of the way, on the heap
			if _sound:
				_sound.stop()

func _physics_process(delta: float) -> void:
	if _main == null or not is_instance_valid(_main) or _main.car == null:
		return
	var here: Vector3 = _main.car.global_position - global_position
	var near := false
	for s: Dictionary in list:
		if here.distance_to(land.on((s.from + s.to) / 2, 0.0)) <= 400.0:
			near = true
			break
	if not near:
		return
	super._physics_process(delta)
	if not _drop.is_empty():
		_place_rocks()

func _move_loader(n: int) -> void: # from one end to the other, forth and back, in the lane that it clears
	var s: Dictionary = list[n]
	var c: Dictionary = _crew[n]
	var x := lerpf(s.from - 3.0, s.to - 2.0, clampf(c.time / WORK, 0.0, 1.0)) + sin(c.time * 0.7) * 0.9
	var off: float = -s.side * land.half[s.from] * 0.5
	var to := _frame(floori(x), off).interpolate_with(_frame(floori(x) + 1, off), x - floorf(x))
	var here: Vector3 = _main.car.global_position - global_position
	if here.distance_to(to.origin) > 7.0 or here.distance_to(to.origin) > here.distance_to(c.loader.position): # it does not run anybody over
		c.loader.transform = to
		c.blade.material_override.set_shader_parameter("roll", x * land.STEP)
	c.blade.rotation.x = 0.1 * cos(c.time * 0.7) - 0.1 # up when it backs
	if _sound:
		_sound.global_position = c.loader.global_position

func _start_machine_sound() -> void:
	if _sound == null:
		var loops: Dictionary = _main.sfx._loops
		var source: AudioStreamPlayer = loops.get("engine_idle", loops.get("engine_on_0", loops.get("engine_on")))
		if source == null:
			return
		_sound = AudioStreamPlayer3D.new()
		_sound.name = "SlideLoaderEngine"
		_sound.stream = source.stream
		_sound.bus = &"WORLD"
		_sound.volume_db = -19.0
		_sound.max_distance = 70.0
		add_child(_sound, true)
	_sound.play()

func _hide_rocks() -> void:
	for r: Dictionary in _rocks:
		r.visual.visible = false
		for body: StaticBody3D in r.bodies:
			body.visible = false
			body.collision_layer = 0

func _place_rocks() -> void:
	var s: Dictionary = _drop.spot
	var t := clampf((_drop.elapsed - 2.0) / 6.0, 0.0, 1.0)
	var r: Dictionary = _rocks[_drop.index]
	r.visual.visible = _drop.elapsed >= 2.0
	for k in r.bodies.size():
		var body: StaticBody3D = r.bodies[k]
		if _drop.elapsed < 2.0:
			body.visible = false
			body.collision_layer = 0
			continue
		var p := _rock_at(s, t, k)
		body.position = p
		body.visible = true
		body.collision_layer = 0
		var visual_xf := Transform3D(Basis(Vector3.UP, t * 5.0 + k).scaled(Vector3.ONE * 0.42), p)
		r.multimesh.set_instance_transform(k, visual_xf)
		if not _drop.hit and (_main.car.global_position - global_position).distance_to(p) < 2.0:
			_drop.hit = true
			_push_from_rock(_main.car, p, s)

func _push_from_rock(car: RigidBody3D, rock: Vector3, s: Dictionary) -> void:
	var here: Vector3 = car.global_position - global_position
	var away := Vector3(here.x - rock.x, 0.0, here.z - rock.z)
	if away.length_squared() < 0.01:
		away = Vector3(land._left(roundi(s.from)).x * -s.side, 0.0, land._left(roundi(s.from)).y * -s.side)
	away = away.normalized() * 4.0
	var i := clampi(roundi(s.from + (s.to - s.from) * 0.5), 1, land._rail.size() - 2)
	var left2: Vector2 = land._left(i)
	var left3 := Vector3(left2.x, 0.0, left2.y)
	var center: Vector3 = land.on(i, 0.0)
	var off := Vector2(here.x - center.x, here.z - center.z).dot(left2)
	var side_speed := away.dot(left3)
	var rail: float = land._rail[i] - 0.5
	if side_speed > 0.0:
		side_speed = minf(side_speed, maxf((rail - off) * 4.0, 0.0))
	else:
		side_speed = maxf(side_speed, -maxf((rail + off) * 4.0, 0.0))
	away += left3 * (side_speed - away.dot(left3))
	car.linear_velocity += away
	car._prev_h = Vector3(car.linear_velocity.x, 0.0, car.linear_velocity.z)
