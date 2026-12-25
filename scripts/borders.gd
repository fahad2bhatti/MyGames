extends Node3D
# The ways from one region of the world into the next: the tunnel from the city's northern gate to where the northern road
# begins, and the road over the sand from its far end to the desert's ring road. main.gd and north.gd ask here first (on(),
# guard(), rescue(), road_y()): no region knows the ground between two of them. Across each way stands a toll bar, down
# until regions.gd has the next region ready. The beds of the sand road are part of the land: tools/make_north.py makes one
# half, desert.gd the other.

const Gfx := preload("res://scripts/gfx.gd")
const Data := preload("res://scripts/north_data.gd")
const City := preload("res://scripts/city.gd")
const Desert := preload("res://scripts/desert.gd")
const BORDER := [-4170.0, -24360.0]   # z where one region ends and the next begins: in the tunnel, on the sand
const BAR := 3.0          # s that a toll bar takes to go up
const TUBE := 11.0        # half width of the tunnel, like both its ends
const RAIL := 10.4        # m from the middle that the car is held in there
const MOUTH := 26.0       # m of the tunnel that belong to city.gd
const NARROW := 120.0     # m on which the sand road goes from the width of a highway to that of the ring
const WIDE := [9.0, 6.0]
const BESIDE := 24.0      # m from the middle of the sand road that still count as on it
const LAMPS := 15.0       # m from lamp to lamp

var map_lines: Array[PackedVector2Array] = [] # for the minimap
var _lines: Array[PackedVector3Array] = []    # tunnel, sand: from south to north, z always falls
var _lamp: OmniLight3D
var _bars: Array[Node3D] = []
var _shut: Array[CollisionShape3D] = []
var _mouth := 0.0         # z of the tunnel's northern end
var _tilt := 0.0          # the ring's slope where the sand road meets it, m per m to the left

func build() -> void:
	Gfx._textures()
	var r := Data.road()
	_mouth = r[3 * Data.MOUTH + 1]
	var at := func(i: int) -> Vector3: return Vector3(r[3 * i], r[3 * i + 2], r[3 * i + 1])
	var south := Vector3(City.MID.x + City.Plan.COLS[City.Plan.NORTH.x], City.Y, City.RECT.position.y)
	# straight north, then a slight bend into the direction in which the northern road begins
	var c := Curve3D.new()
	var first: Vector3 = at.call(0)
	var ahead: Vector3 = (at.call(1) - at.call(0)).normalized()
	c.bake_interval = 1.0
	c.add_point(south)
	c.add_point(Vector3(south.x, south.y, -4190.0), Vector3.ZERO, Vector3(0, 0, -80))
	c.add_point(first, ahead * -80.0)
	var line := PackedVector3Array()
	var n := roundi(c.get_baked_length() / 3.0)
	for i in n + 1:
		line.append(c.sample_baked(c.get_baked_length() * i / n))
	_lines.append(line)
	line = PackedVector3Array([at.call(r.size() / 3 - 1)])
	var o := Data.out()
	for i in o.size() / 3 - 1: # the last point is in the middle of the ring
		line.append(Vector3(o[3 * i], o[3 * i + 2], o[3 * i + 1]))
	_lines.append(line)
	var ring := preload("res://scripts/desert_data.gd").line()
	var end := Vector2(o[-3] - Desert.AT.x, o[-2] - Desert.AT.z)
	var m := 1
	for i in range(1, ring.size() / 4 - 1):
		if Vector2(ring[4 * i], ring[4 * i + 1]).distance_to(end) < Vector2(ring[4 * m], ring[4 * m + 1]).distance_to(end):
			m = i
	_tilt = (ring[4 * m + 6] - ring[4 * m - 2]) / (ring[4 * m - 4] - ring[4 * m + 4])
	for l in _lines:
		var flat := PackedVector2Array()
		for p in l:
			flat.append(Vector2(p.x, p.z))
		map_lines.append(flat)
	var asphalt := Gfx._surface_mat(Color(0.15, 0.15, 0.153), 0.22, 0.12, 0.10, 0.2, 0.80, 0.92, 0.07, false)
	_tunnel(asphalt)
	_sand(asphalt)
	for k in 2:
		_toll(k)

# ---------------- Questions ----------------
# Where p is on way k: [point of its line, share of the way to the next one, m to the left of the middle]
func _along(k: int, p: Vector3) -> Array:
	var l := _lines[k]
	var i := clampi(int((l[0].z - p.z) / (l[0].z - l[-1].z) * (l.size() - 1)), 0, l.size() - 2)
	while i > 0 and l[i].z < p.z:
		i -= 1
	while i < l.size() - 2 and l[i + 1].z > p.z:
		i += 1
	var a := l[i]
	var b := l[i + 1]
	return [i, clampf((a.z - p.z) / (a.z - b.z), 0.0, 1.0), Vector2(p.x - a.x, p.z - a.z).dot(_left(k, i))]

func _left(k: int, i: int) -> Vector2:
	var l := _lines[k]
	var t := l[mini(i + 1, l.size() - 1)] - l[maxi(i - 1, 0)]
	return Vector2(t.z, -t.x).normalized()

func on(p: Vector3) -> int: # 0: in the tunnel, 1: on the sand road, -1: elsewhere
	for k in 2:
		if p.z < _lines[k][0].z and p.z > _lines[k][-1].z and absf(_along(k, p)[2]) < (TUBE + 1.0 if k == 0 else BESIDE):
			return k
	return -1

func inside(p: Vector3) -> bool: # in a tunnel, also in the last bit of it, which north_stops.gd makes
	return p.z < _lines[0][0].z and p.z > _mouth and absf(p.x - _lines[0][-1].x) < 40.0

func road_y(p: Vector3) -> float:
	var k := on(p)
	var w := _along(k, p)
	return lerpf(_lines[k][w[0]].y, _lines[k][w[0] + 1].y, w[1])

func guard(p: Vector3) -> Array: # car.gd: [left, m from the centreline, m to the rail]
	var k := on(p)
	var w := _along(k, p)
	var l := _left(k, w[0])
	return [Vector3(l.x, 0, l.y), w[2], RAIL if k == 0 else INF]

func rescue(p: Vector3, face: Vector2) -> Array: # back in the right-hand lane, facing the way the car was: [place, direction, slope]
	var k := on(p)
	var i: int = _along(k, p)[0]
	var t := _lines[k][i + 1] - _lines[k][i]
	if Vector2(t.x, t.z).dot(face) < 0.0:
		t = -t
	t /= Vector2(t.x, t.z).length()
	return [_lines[k][i] + Vector3(-t.z, 0, t.x) * _half(k, i) * 0.5, Vector2(t.x, t.z), t.y]

func _half(k: int, i: int) -> float:
	return TUBE if k == 0 else lerpf(WIDE[0], WIDE[1], smoothstep(0.0, NARROW, i * 3.0))

# ---------------- Building ----------------
# A band along way k from point a to b; edge gives its two sides at a point, seen from above the left one first: [m to the left, m up].
func _band(st: SurfaceTool, k: int, a: int, b: int, edge: Callable, c := Color.WHITE) -> void:
	var rows := []
	for i in range(a, b + 1):
		var l := _left(k, i)
		var row := []
		for q: Vector2 in edge.call(i):
			row.append(_lines[k][i] + Vector3(l.x * q.x, q.y, l.y * q.x))
		rows.append(row)
	st.set_color(c)
	for i in rows.size() - 1:
		for v: Vector3 in [rows[i][0], rows[i + 1][0], rows[i + 1][1], rows[i][0], rows[i + 1][1], rows[i][1]]:
			st.add_vertex(v)

func _st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

func _mesh(nm: String, st: SurfaceTool, mat: Material, solid := &"") -> MeshInstance3D:
	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = nm # car.gd reads the grip from it
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	if solid:
		mi.create_trimesh_collision()
		if solid == &"rail":
			mi.get_child(0).add_to_group(&"rail")
	return mi

func _plain(c: Color, lit := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	if lit:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m

func _paint(k: int, a: int, b: int) -> void: # the lines of the northern road
	var white := _st()
	var gold := _st()
	for side: float in [-1.0, 1.0]:
		var edge := func(i: int, off: float) -> Array: return [Vector2(off + 0.07, 0.02 + _lean(k, i) * off), Vector2(off - 0.07, 0.02 + _lean(k, i) * off)]
		_band(gold, k, a, b, func(i: int) -> Array: return edge.call(i, side * 0.13))
		_band(white, k, a, b, func(i: int) -> Array: return edge.call(i, side * (_lane(k, i) - 0.3)))
		for i in range(a, b - 1, 4): # two lanes each way where it is wide enough
			if _lane(k, i) > 8.0:
				_band(white, k, i, i + 1, func(j: int) -> Array: return edge.call(j, side * _lane(k, j) * 0.5))
	_mesh("Lines", white, _plain(Color(0.60, 0.60, 0.60)))
	_mesh("Lines", gold, _plain(Color(0.60, 0.41, 0.05)))

func _lane(k: int, i: int) -> float: # half width between the edge lines
	return WIDE[0] if k == 0 else _half(k, i)

func _lean(k: int, i: int) -> float: # the sand road's end lies on the ring's slope
	return 0.0 if k == 0 else _tilt * smoothstep(_lines[1].size() - 14.0, _lines[1].size() - 3.0, i)

func _tunnel(asphalt: Material) -> void:
	var a := roundi(MOUTH / 3.0)
	var b := _lines[0].size() - 1
	var road := _st()
	_band(road, 0, a - 1, b, func(_i: int) -> Array: return [Vector2(TUBE, 0), Vector2(-TUBE, 0)])
	_mesh("RoadTunnel", road, asphalt, &"road")
	_paint(0, a, b)
	var tube := _st()
	var wall := _st()
	var cut := func(i: int) -> float: return smoothstep(a, a + 6.0, i) # from the city's square mouth to the northern road's section
	for side: float in [-1.0, 1.0]:
		var foot := func(_i: int) -> Vector2: return Vector2(side * TUBE, -0.3)
		var shoulder := func(i: int) -> Vector2: return Vector2(side * TUBE, lerpf(6.4, 5.0, cut.call(i)))
		var crown := func(i: int) -> Vector2: return Vector2(side * 7.0, lerpf(6.4, 6.9, cut.call(i)))
		_band(tube, 0, a, b, func(i: int) -> Array: return [foot.call(i), shoulder.call(i)], Color(0.62, 0.59, 0.52))
		_band(tube, 0, a, b, func(i: int) -> Array: return [shoulder.call(i), crown.call(i)], Color(0.34, 0.34, 0.35))
		_band(wall, 0, a, b, func(_i: int) -> Array: return [Vector2(side * TUBE, -1.0), Vector2(side * TUBE, 6.0)])
	_band(tube, 0, a, b, func(i: int) -> Array: return [Vector2(-7.0, lerpf(6.4, 6.9, cut.call(i))), Vector2(7.0, lerpf(6.4, 6.9, cut.call(i)))], Color(0.34, 0.34, 0.35))
	var tm := _plain(Color.WHITE)
	tm.vertex_color_use_as_albedo = true
	tm.cull_mode = BaseMaterial3D.CULL_DISABLED
	tm.emission_enabled = true # its own lamps, day and night
	tm.emission = Color(0.30, 0.23, 0.13)
	var mi := _mesh("Tunnel", tube, tm)
	mi.layers = 2 # like the tunnel under FALCON PASS: no sun
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	_mesh("Walls", wall, null, &"rail").visible = false # behind the line that guard() gives
	var bulb := BoxMesh.new()
	bulb.size = Vector3(0.5, 0.06, 6.0)
	bulb.material = _plain(Color(1.0, 0.90, 0.68), true)
	var lamps := MultiMesh.new()
	lamps.transform_format = MultiMesh.TRANSFORM_3D
	lamps.mesh = bulb
	lamps.instance_count = (b - a - 6) / 5 * 2
	for i in lamps.instance_count:
		var k := a + 6 + i / 2 * 5
		var l := _left(0, k)
		lamps.set_instance_transform(i, Transform3D(Basis(Vector3.UP, -l.angle()), _lines[0][k] + Vector3(l.x, 0, l.y) * (4.5 if i % 2 else -4.5) + Vector3.UP * 6.8))
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = lamps
	mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mm)
	_lamp = OmniLight3D.new() # goes along with the car, as in city.gd
	_lamp.light_color = Color(1.0, 0.85, 0.6)
	_lamp.omni_range = 26.0
	_lamp.visible = false
	add_child(_lamp)

func light(p: Vector3) -> void: # every frame, by regions.gd
	_lamp.visible = inside(p)
	if _lamp.visible:
		_lamp.global_position = p + Vector3.UP * 5.0
		_lamp.light_energy = 1.7 - 0.6 * cos((_lines[0][0].z - p.z) / LAMPS * TAU)

func _sand(asphalt: Material) -> void:
	var b := _lines[1].size() - 1
	var road := _st()
	_band(road, 1, 0, b, func(i: int) -> Array: return [Vector2(_half(1, i), _lean(1, i) * _half(1, i)), Vector2(-_half(1, i), -_lean(1, i) * _half(1, i))])
	_mesh("RoadSand", road, asphalt, &"road")
	_paint(1, 0, b - 2)
	var side := _st()
	for s: float in [-1.0, 1.0]:
		var rim := func(i: int) -> Vector2: return Vector2(s * _half(1, i), s * _lean(1, i) * _half(1, i))
		var out := func(i: int) -> Vector2: return rim.call(i) + Vector2(s * 3.0, -0.6)
		_band(side, 1, 0, b, func(i: int) -> Array: return [out.call(i), rim.call(i)] if s > 0.0 else [rim.call(i), out.call(i)])
	_mesh("ShoulderSand", side, Gfx._surface_mat(Color(0.40, 0.27, 0.15), 0.35, 0.35, 0.18, 0.45, 0.85, 1.0, 0.45, false), &"road")

# ---------------- Toll bars ----------------
func _toll(k: int) -> void:
	var w := _along(k, Vector3(_lines[k][0].x, 0, BORDER[k]))
	var i: int = w[0]
	var l := _left(k, i)
	var half: float = RAIL if k == 0 else _half(k, i) + 2.0
	var stand := Node3D.new()
	stand.transform = Transform3D(Basis(Vector3(l.x, 0, l.y), Vector3.UP, Vector3(l.x, 0, l.y).cross(Vector3.UP)), _lines[k][i])
	add_child(stand)
	var box := func(to: Node3D, at: Vector3, size: Vector3, c: Color) -> void:
		var mi := MeshInstance3D.new()
		mi.mesh = BoxMesh.new()
		mi.mesh.size = size
		mi.material_override = _plain(c, true) if k == 0 else _plain(c)
		mi.position = at
		to.add_child(mi)
	for s: float in [-1.0, 1.0]:
		box.call(stand, Vector3(s * half, 0.7, 0), Vector3(0.5, 1.4, 0.5), Color(0.62, 0.45, 0.05))
		var bar := Node3D.new() # one from either side
		bar.position = Vector3(s * half, 1.1, 0)
		stand.add_child(bar)
		for j in 6:
			box.call(bar, Vector3(-s * (j + 0.5) * half / 6.0, 0, 0), Vector3(half / 6.0, 0.22, 0.12), Color(0.62, 0.05, 0.03) if j % 2 == 0 else Color(0.75, 0.75, 0.72))
	var body := StaticBody3D.new()
	body.add_to_group(&"solid")
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(2.0 * half, 7.0, 0.6) if k == 0 else Vector3(120.0, 80.0, 0.6) # nor round it over the sand
	body.add_child(cs)
	stand.add_child(body)
	_bars.append(stand)
	_shut.append(cs)

func open(k: int) -> void:
	if _shut[k].disabled:
		return
	_shut[k].disabled = true
	var up := create_tween().set_parallel()
	for j in [1, 3]: # after their posts, see _toll()
		up.tween_property(_bars[k].get_child(j), "rotation:z", (2 - j) * deg_to_rad(82.0), BAR).set_trans(Tween.TRANS_SINE)
