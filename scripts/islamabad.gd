extends Node3D
# ISLAMABAD, a region of its own: the great mosque, Faisal Avenue and the sectors beside it, and the mountain road over Daman-e-Koh
# up to Pir Sohawa. Streets, houses and hills lie where they are in the world; tools/make_islamabad.py makes them from open map
# data. main.gd's _trk is the mountain road; the streets are found by rescue(). No traffic, no gates.

const Gfx := preload("res://scripts/gfx.gd")
const Data := preload("res://scripts/islamabad_data.gd")
const Land := preload("res://scripts/land.gd")
const Kit := preload("res://scripts/city_kit.gd")
const Walls := preload("res://scripts/city_walls.gd")
const Roadside := preload("res://scripts/roadside.gd")
const CREDIT := "Map data © OpenStreetMap contributors" # the licence of the data asks for it: world_map.gd shows it
const SKY := {}
const AIR := {fog_density = 0.00035}
const HALF := Data.HALF
const RAIL := HALF + 1.4  # m from the middle of the mountain road to the face of its rail
const LOT := 300.0        # m: what is drawn as one piece
const RUN := 20           # points of a road that go into one piece
const STOREY := 3.3       # as in the shader of the walls
const START := [Vector3(-745, 0, 6790), Vector2(-0.52, -0.85)] # on Faisal Avenue, towards the mosque
const MOSQUE_AT := Vector2(-1208, 6192)
const MOSQUE_FACE := Vector2(0.968, -0.25)
const PAINTS := [Color(0.86, 0.84, 0.78), Color(0.80, 0.76, 0.66), Color(0.74, 0.72, 0.68), Color(0.88, 0.87, 0.84), Color(0.70, 0.60, 0.48), Color(0.62, 0.36, 0.27), Color(0.78, 0.70, 0.58)]
const WOODS: Array[Color] = [Color(0.15, 0.33, 0.09), Color(0.21, 0.40, 0.10), Color(0.12, 0.27, 0.09), Color(0.27, 0.42, 0.12)]
const UNIFORMS := """
uniform sampler2D mask : filter_linear, repeat_disable; // r lawns, g woods, b built up
uniform vec4 box; // of the mask: its corner, and 1 / size
"""
const ZONES := """
	vec3 use = texture(mask, (wp.xz + (big.rb - 0.5) * 14.0 - box.xy) * box.zw).rgb;
	float rocky = 0.0;
	float snowy = 0.0;
	float tilled = 0.0;
	float steppe = 0.6 * (1.0 - use.r) * (1.0 - use.g);
	float sand = 0.0;
"""
const COLOURS := """	col = mix(col, vec3(0.27, 0.235, 0.18) * mix(0.75, 1.2, mid.g), use.b * 0.75 * (1.0 - use.r));
	col = mix(col, vec3(0.095, 0.175, 0.04) * mix(0.8, 1.15, mid.g), use.r * 0.7);
	col = mix(col, vec3(0.040, 0.072, 0.022) * mix(0.45, 1.6, mix(big.g, mid.g, 0.6)), use.g * (1.0 - 0.8 * steep) * 0.92); // crowns of trees too far to be drawn
	ALBEDO = col;"""
const LINES := """	float x = abs(UV.x);
	float aa = fwidth(UV.x) + 0.01;
	float paint = (1.0 - smoothstep(0.07, 0.07 + aa, abs(x - UV2.x + 0.3))) * step(4.0, UV2.x);
	paint = max(paint, (1.0 - smoothstep(0.07, 0.07 + aa, x)) * step(mod(UV.y, 9.0), 3.0) * step(3.5, UV2.x));
	col = mix(col, vec3(0.62), paint * (1.0 - smoothstep(0.3, 0.7, UV2.y)) * mix(0.6, 0.95, d.g));
	ALBEDO = col;"""

var map_lines: Array[PackedVector2Array] = [] # for the minimap and the map of the world
var land: Land
var _main: Node
var _all: PackedFloat32Array
var _held := PackedByteArray() # per point of the mountain road: is there a rail?
var _streets: Array[PackedVector3Array] = []
var _bounds: Array[Rect2] = [] # of each street
var _geo := {} # [name, piece] -> Geo
var _front: ShaderMaterial

func build(main: Node) -> void:
	_main = main
	Gfx._textures()
	_all = FileAccess.get_file_as_bytes("res://assets/islamabad_map.bin").to_float32_array()
	var h := _part("HILL")
	for i in range(0, h.size(), 4):
		main._trk.append(Vector2(h[i], h[i + 1]))
		main._trk_y.append(h[i + 2])
		_held.append(int(h[i + 3]))
	_ground()
	_roads()
	_rails()
	_houses()
	_mosque()
	_trees()
	_signs()
	_all.clear()
	add_to_group(&"headlights")

func _part(nm: String) -> PackedFloat32Array:
	return _all.slice(Data.PARTS[nm][0], Data.PARTS[nm][0] + Data.PARTS[nm][1])

func set_headlights(on: bool) -> void: # called by weather.gd
	_front.set_shader_parameter("night", 1.0 if on else 0.0)

# ---------------- Pieces ----------------
func _piece(nm: String, x: float, z: float) -> Kit.Geo:
	var key := [nm, Vector2i(floori(x / LOT), floori(z / LOT))]
	if not _geo.has(key):
		_geo[key] = Kit.Geo.new()
	return _geo[key]

# group: &"" = solid as it is, null = nothing to touch
func _commit(nm: String, mat: Material, reach: float, group: Variant, shade := false) -> void:
	for key: Array in _geo.keys():
		if key[0] != nm:
			continue
		var g: Kit.Geo = _geo[key]
		var mi := MeshInstance3D.new()
		mi.name = "%s_%d_%d" % [nm, key[1].x, key[1].y] # car.gd reads the grip from it
		mi.mesh = g.mesh()
		mi.material_override = mat
		mi.visibility_range_end = reach
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shade else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		if group != null:
			Gfx.solid(mi, g.v, g.idx)
			if group:
				mi.get_child(0).add_to_group(group)
		_geo.erase(key)

# ---------------- Land ----------------
func _ground() -> void:
	land = Land.new(Data.AT, Data.SIZE, Data.CELL, FileAccess.get_file_as_bytes("res://assets/islamabad_land.bin").to_float32_array())
	land.draw(self, _earth(false), _part("SPANS"))
	land.solid(self)
	var y := _part("FAR_LAND") # the mountains around it, in pieces of 20 x 20 squares
	var s := Data.FAR_SIZE
	var near := Rect2(Data.AT, Vector2(Data.SIZE - Vector2i.ONE) * Data.CELL)
	for j in s.y - 1:
		for i in s.x - 1:
			var q := Data.FAR_AT + Vector2(i, j) * Data.FAR_CELL
			if near.has_point(q + Vector2.ONE):
				continue
			var g := _far_piece(i / 20, j / 20)
			var k := j * s.x + i
			var n := g.v.size()
			for c: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var e := k + c.y * s.x + c.x
				var u := i + c.x
				var v := j + c.y
				g.v.append(Vector3(q.x + c.x * Data.FAR_CELL, y[e], q.y + c.y * Data.FAR_CELL))
				g.n.append(Vector3(y[e - mini(u, 1)] - y[e + mini(s.x - 1 - u, 1)], 2.0 * Data.FAR_CELL, y[e - s.x * mini(v, 1)] - y[e + s.x * mini(s.y - 1 - v, 1)]).normalized())
				g.uv.append(Vector2.ZERO)
				g.uv2.append(Vector2.ZERO)
				g.col.append(Color.WHITE)
			g.idx.append_array([n, n + 1, n + 2, n, n + 2, n + 3])
	_commit("Mountains", _earth(true), 0.0, null)

func _far_piece(i: int, j: int) -> Kit.Geo:
	return _piece("Mountains", i * LOT + 1.0, j * LOT + 1.0)

func _earth(plain: bool) -> ShaderMaterial:
	var m := Land.material("islamabad", UNIFORMS, ZONES, plain)
	m.shader = Gfx._shader("islamabad earth%d%d" % [int(plain), int(Gfx.high())], m.shader.code.replace("	ALBEDO = col;", COLOURS))
	m.set_shader_parameter("mask", load("res://assets/islamabad_mask.png"))
	m.set_shader_parameter("box", Vector4(Data.AT.x, Data.AT.y, 1.0 / (Data.SIZE.x * Data.CELL), 1.0 / (Data.SIZE.y * Data.CELL)))
	return m

func ground(p: Vector3) -> float:
	return land.ground(Vector2(p.x, p.z))

# ---------------- Roads ----------------
func _left(i: int) -> Vector2:
	var t: Vector2 = (_main._trk[mini(i + 1, _main._trk.size() - 1)] - _main._trk[maxi(i - 1, 0)]).normalized()
	return Vector2(t.y, -t.x)

func point(i: int, off: float, up := 0.0) -> Vector3: # off m to the left of the mountain road's point i
	var q: Vector2 = _main._trk[i] + _left(i) * off
	return Vector3(q.x, _main._trk_y[i] + up, q.y)

# The band along points a to b of a road, from o0 to o1 m left of its middle and as far above it. more: per point how much the
# road rises to its left, and 1 where another road crosses. UV: m from the middle, m along; UV2: half width, that 1.
func _band(g: Kit.Geo, line: PackedVector3Array, half: float, more: PackedVector2Array, a: int, b: int, step: float, o0: Vector2, o1: Vector2) -> void:
	var last := line.size() - 1
	var first := g.v.size()
	for i in range(a, b + 1):
		var t := line[mini(i + 1, last)] - line[maxi(i - 1, 0)]
		var l := Vector3(t.z, 0, -t.x).normalized()
		var how := more[i] if more else Vector2.ZERO
		var under := 0.4 * how.y if o0.y != o1.y else 0.0 # a verge must not lie on the other road
		var p := line[i] + l * o0.x + Vector3.UP * (o0.y + how.x * o0.x - under)
		var q := line[i] + l * o1.x + Vector3.UP * (o1.y + how.x * o1.x - under)
		var n := (q - p).cross(t).normalized()
		g.v.append(p); g.v.append(q)
		g.n.append(n); g.n.append(n)
		g.uv.append(Vector2(o0.x, i * step)); g.uv.append(Vector2(o1.x, i * step))
		var tag := Vector2(half, how.y)
		g.uv2.append(tag); g.uv2.append(tag)
		g.col.append(Color.WHITE); g.col.append(Color.WHITE)
	for k in range(first, g.v.size() - 2, 2):
		g.idx.append_array([k, k + 2, k + 3, k, k + 3, k + 1])

func _road(line: PackedVector3Array, half: float, more: PackedVector2Array, step: float) -> void:
	for a in range(0, line.size() - 1, RUN):
		var b := mini(a + RUN, line.size() - 1)
		var mid := line[(a + b) / 2]
		_band(_piece("Road", mid.x, mid.z), line, half, more, a, b, step, Vector2(half, 0), Vector2(-half, 0))
		var g := _piece("Shoulder", mid.x, mid.z) # falls below the asphalt at once: where another road crosses, that one lies on top
		_band(g, line, half, more, a, b, step, Vector2(half + 1.5, -0.42), Vector2(half, -0.02))
		_band(g, line, half, more, a, b, step, Vector2(-half, -0.02), Vector2(-half - 1.5, -0.42))

func _roads() -> void:
	var r := _part("ROADS")
	var at := 0
	while at < r.size():
		var half := r[at]
		var line := PackedVector3Array()
		var more := PackedVector2Array()
		var flat := PackedVector2Array()
		var n := int(r[at + 2])
		for i in n:
			var k := at + 3 + 5 * i
			line.append(Vector3(r[k], r[k + 2], r[k + 1]))
			more.append(Vector2(r[k + 3], r[k + 4]))
			if i % 2 == 0 or i == n - 1:
				flat.append(Vector2(r[k], r[k + 1]))
		at += 3 + 5 * n
		_road(line, half, more, 5.0)
		_streets.append(line)
		var box := Rect2(flat[0], Vector2.ZERO)
		for q in flat:
			box = box.expand(q)
		_bounds.append(box)
		if half > 2.7:
			map_lines.append(flat)
	var hill := PackedVector3Array()
	for i in _main._trk.size():
		hill.append(point(i, 0.0))
	_road(hill, HALF, PackedVector2Array(), 3.0)
	var asphalt := Gfx._surface_mat(Color(0.15, 0.15, 0.153), 0.22, 0.12, 0.10, 0.2, 0.80, 0.92, 0.07, false)
	asphalt.shader = Gfx._shader("islamabad road", Gfx.SURFACE_SHADER.replace("	ALBEDO = col;", LINES))
	_commit("Road", asphalt, 2600.0, &"")
	_commit("Shoulder", Gfx._surface_mat(Color(0.36, 0.32, 0.26), 0.35, 0.30, 0.18, 0.3, 0.85, 1.0, 0.35, false), 700.0, &"")
	# where the map ends: a concrete block across the road
	var body := StaticBody3D.new()
	body.name = "Blocks"
	body.add_to_group(&"solid")
	add_child(body)
	var block := BoxMesh.new()
	block.size = Vector3(1.9, 0.95, 0.6)
	block.material = StandardMaterial3D.new()
	block.material.albedo_color = Color(0.62, 0.60, 0.56)
	var bars := _part("BARS")
	var last: int = _main._trk.size() - 3
	var way: Vector2 = _main._trk[last] - _main._trk[last - 1]
	bars.append_array([_main._trk[last].x, _main._trk_y[last], _main._trk[last].y, atan2(way.x, way.y), HALF])
	var spots: Array[Transform3D] = []
	for i in range(0, bars.size(), 5):
		var t := Transform3D(Basis(Vector3.UP, bars[i + 3]), Vector3(bars[i], bars[i + 1] + 0.45, bars[i + 2]))
		var cs := CollisionShape3D.new()
		cs.shape = BoxShape3D.new()
		cs.shape.size = Vector3(bars[i + 4] * 2.0 + 1.6, 1.0, 0.6)
		cs.transform = t
		body.add_child(cs)
		var n := ceili((bars[i + 4] * 2.0 + 1.0) / 2.1)
		for k in n:
			spots.append(t * Transform3D(Basis.IDENTITY, Vector3((k - (n - 1) * 0.5) * 2.1, 0, 0)))
	_main._mm(block, spots, false).visibility_range_end = 700.0

func _rails() -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.42, 0.44, 0.46)
	steel.metallic = 0.5
	steel.roughness = 0.5
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	var line := PackedVector3Array()
	for i in _main._trk.size():
		line.append(point(i, 0.0))
	var posts: Array[Transform3D] = []
	var a := 0
	while a < line.size() - 1:
		var b := a
		while b < mini(a + RUN, line.size() - 1) and _held[b + 1] == _held[a]:
			b += 1
		if b == a: # the rail begins or ends between two points
			a += 1
			continue
		if _held[a]:
			var mid := line[(a + b) / 2]
			for side: float in [1.0, -1.0]:
				_band(_piece("Rail", mid.x, mid.z), line, HALF, PackedVector2Array(), a, b, 3.0, Vector2(RAIL * side, 0.75), Vector2(RAIL * side, 0.40))
				var up := [Vector2((RAIL + 0.5) * side, 3.0), Vector2((RAIL + 0.5) * side, -1.0)] # solid from the road's side only
				_band(_piece("Stop", mid.x, mid.z), line, HALF, PackedVector2Array(), a, b, 3.0, up[int(side < 0.0)], up[int(side > 0.0)])
				for i in range(a, b):
					posts.append(Transform3D(Basis(Vector3.UP, -_left(i).angle()), point(i, side * (RAIL + 0.09), 0.05)))
		a = b
	_commit("Rail", steel, 420.0, null)
	_commit("Stop", null, 1.0, &"rail") # only behind the rail that guard() works out
	for mi in find_children("Stop_*", "MeshInstance3D", false, false):
		mi.visible = false
	var post := BoxMesh.new()
	post.size = Vector3(0.12, 1.3, 0.14)
	post.material = steel
	for from in range(0, posts.size(), 240):
		var mm: MultiMeshInstance3D = _main._mm(post, posts.slice(from, from + 240), false)
		mm.visibility_range_end = 430.0
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# ---------------- Houses ----------------
func _houses() -> void:
	_front = ShaderMaterial.new()
	_front.shader = Gfx._shader("islamabad front", Walls.FRONT)
	_front.set_shader_parameter("detail", Gfx._detail)
	_front.set_shader_parameter("fine", 1.0 if Gfx.high() else 0.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for nm: String in ["TOWN", "AROUND"]:
		var d := _part(nm)
		var at := 0
		while at < d.size():
			var n := int(d[at + 3])
			var p := PackedVector2Array()
			for k in n:
				p.append(Vector2(d[at + 4 + 2 * k], d[at + 5 + 2 * k]))
			_house(_piece(nm, p[0].x, p[0].y), p, d[at] > 0.0, int(d[at + 1]), d[at + 2], rng)
			at += 4 + 2 * n
	_commit("TOWN", _front, 0.0, &"rail", true)
	_commit("AROUND", _front, 2200.0, null) # behind the last street: nobody gets there

func _house(g: Kit.Geo, p: PackedVector2Array, shop: bool, floors: int, y: float, rng: RandomNumberGenerator) -> void:
	var paint: Color = PAINTS[rng.randi() % PAINTS.size()]
	var no := rng.randi() % 89 + (0.25 if paint.r - paint.b > 0.3 else 0.0) # red ones are of brick
	paint *= rng.randf_range(0.92, 1.05)
	var foot := y + 0.9
	var top := foot + floors * STOREY + 0.7
	var bay := rng.randf_range(2.8, 4.2)
	var open := rng.randf_range(0.42, 0.66)
	for k in p.size():
		var a := p[k]
		var b := p[(k + 1) % p.size()]
		var l := a.distance_to(b)
		if l > 0.05:
			_wall(g, a, b, y, foot, foot + STOREY if shop else top, Walls.SHOP if shop else Walls.ROOMS, l, 3.4 if shop else bay, open, paint, no)
			if shop:
				_wall(g, a, b, foot + STOREY, foot + STOREY, top, Walls.ROOMS, l, bay, open, paint, no)
	g.paint(Color(0.50, 0.48, 0.44) * rng.randf_range(0.85, 1.1))
	g.tag = Vector2(0, no)
	var tris := Geometry2D.triangulate_polygon(p)
	for k in range(0, tris.size(), 3):
		_tri(g, p[tris[k]], p[tris[k + 1]], p[tris[k + 2]], top)
	var mid := Vector2.ZERO
	for q in p:
		mid += q / p.size()
	if tris.size() and p[0].distance_to(mid) > 6.0 and Geometry2D.is_point_in_polygon(mid, p): # the head of the stairs on the flat roof
		var u := (p[1] - p[0]).normalized() * 1.7
		var v := u.orthogonal() * 0.8
		g.paint(paint)
		g.prism(PackedVector2Array([mid - u - v, mid + u - v, mid + u + v, mid - u + v]), top, top + 2.5)

func _wall(g: Kit.Geo, a: Vector2, b: Vector2, y0: float, foot: float, y1: float, kind: int, l: float, bay: float, open: float, paint: Color, no: float) -> void:
	g.paint(Color(paint, open))
	g.ink.a = open
	g.tag = Vector2(kind + minf(l / maxf(roundf(l / bay), 1.0), 15.9) / 16.0, no)
	g.quad(Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y), Vector3(b.y - a.y, 0, a.x - b.x),
		Vector2(0, y0 - foot), Vector2(l, y0 - foot), Vector2(l, y1 - foot), Vector2(0, y1 - foot))

func _tri(g: Kit.Geo, a: Vector2, b: Vector2, c: Vector2, y: float) -> void:
	if (c - a).cross(b - a) > 0.0:
		var t := b
		b = c
		c = t
	var i := g.v.size()
	for q: Vector2 in [a, b, c]:
		g.v.append(Vector3(q.x, y, q.y))
		g.n.append(Vector3.UP)
		g.uv.append(q)
		g.uv2.append(g.tag)
		g.col.append(g.top)
		g.idx.append(i)
		i += 1

func _mosque() -> void:
	var p := PackedVector2Array(Data.MOSQUE)
	var g := _piece("Terrace", p[0].x, p[0].y)
	var y := Data.MOSQUE_Y + 2.2
	for k in p.size():
		var a := p[k]
		var b := p[(k + 1) % p.size()]
		var out := Vector2(b.y - a.y, a.x - b.x) * (-1.0 if Geometry2D.is_polygon_clockwise(p) else 1.0)
		g.quad(Vector3(a.x, y - 9.0, a.y), Vector3(b.x, y - 9.0, b.y), Vector3(b.x, y, b.y), Vector3(a.x, y, a.y), Vector3(out.x, 0, out.y))
	var tris := Geometry2D.triangulate_polygon(p)
	for k in range(0, tris.size(), 3):
		_tri(g, p[tris[k]], p[tris[k + 1]], p[tris[k + 2]], y)
	_commit("Terrace", Gfx._surface_mat(Color(0.74, 0.72, 0.68), 0.3, 0.10, 0.06, 0.0, 0.5, 0.75, 0.04, true), 0.0, &"rail") # too high for a car: nobody drives on it
	var hall: Node3D = (load("res://assets/faisal_masjid.glb") as PackedScene).instantiate()
	hall.name = "Mosque"
	hall.transform = Transform3D(Basis(Vector3.UP, atan2(MOSQUE_FACE.x, MOSQUE_FACE.y)), Vector3(MOSQUE_AT.x, y, MOSQUE_AT.y))
	add_child(hall)

# ---------------- Trees and signs ----------------
func _trees() -> void:
	var trees := Roadside.Fantasy.new()
	trees.name = "Trees"
	add_child(trees)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 2:
		var d := _part(["WOODS", "TREES"][k])
		var at: Array[Transform3D] = []
		for i in range(0, d.size(), 2):
			var p := Vector3(d[i], 0, d[i + 1])
			p.y = ground(p) - 0.25
			var s := rng.randf_range(0.85, 1.35)
			at.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.2, s * rng.randf_range(1.0, 1.4), s * 1.2)), p))
		trees.grove(at, WOODS, false, 0.0, 800.0 if k == 0 else 500.0, "Wood" if k == 0 else "Tree")

func _signs() -> void:
	var side := Roadside.new()
	side.name = "Signs"
	add_child(side)
	side.begin(self, 3, Data.AT, Data.SIZE, Data.CELL)
	var n: int = _main._trk.size()
	var green := Color(0.02, 0.22, 0.10)
	side._board(24, -1.0, "DAMAN-E-KOH 3 km\nPIR SOHAWA 7 km", green)
	side._board(n / 2, -1.0, "PIR SOHAWA 4 km", green)
	side._board(n - 60, -1.0, "PIR SOHAWA", green)
	side._arrows(40, n - 20)
	for t in side._places(n - 70, n - 12, 10.0, 18.0, 3.5, 1):
		side._tea_house(t, "CHAI KHANA").visible = false

# ---------------- Questions main.gd asks ----------------
func hint(q: Vector2) -> int: # about where the mountain road is nearest
	var best := 0
	for i in range(0, _main._trk.size(), 16):
		if q.distance_squared_to(_main._trk[i]) < q.distance_squared_to(_main._trk[best]):
			best = i
	return best

func _off(p: Vector3) -> float: # m to the middle of the mountain road, also past its ends
	return Vector2(p.x, p.z).distance_to(_main._trk[int(_main._nearest(p).x)])

func guard(p: Vector3) -> Array: # car.gd: [left, m from the centreline, m to the rail]
	var near: Vector2 = _main._nearest(p)
	var last: int = _main._trk.size() - 1
	var i := mini(int(near.x), last)
	var j := mini(i + 1, last)
	var l := _left(i).lerp(_left(j), fposmod(near.x, 1.0)).normalized()
	var held := _held[i] and _held[j] and i < last and absf(near.y) < RAIL + 3.0 and absf(p.y - _main._trk_y[i]) < 6.0
	return [Vector3(l.x, 0, l.y), near.y, RAIL if held else INF]

func lost(p: Vector3) -> bool: # past the last street, or over the rail and down the mountain
	return not Data.BOX.grow(6.0).has_point(Vector2(p.x, p.z)) and _off(p) > RAIL + 7.0

func start() -> Array:
	return _street(START[0], START[1])

func rescue(p: Vector3, face: Vector2) -> Array: # [place, direction, slope] on the nearest road, facing the way the car was
	var near: Vector2 = _main._nearest(p)
	var to := _street(p, face)
	if Vector2(p.x - to[0].x, p.z - to[0].z).length() < _off(p):
		return to
	var i := clampi(int(near.x), 2, _main._trk.size() - 8) # this side of the block at its end
	var l := _left(i)
	var on := 1.0 if Vector2(-l.y, l.x).dot(face) >= 0.0 else -1.0
	return [point(i, -on * HALF * 0.5), Vector2(-l.y, l.x) * on, (_main._trk_y[i + 1] - _main._trk_y[i - 1]) / 6.0 * on]

func _street(p: Vector3, face: Vector2) -> Array:
	var best := INF
	var out := []
	for k in _streets.size():
		if not _bounds[k].grow(minf(best, 1e6)).has_point(Vector2(p.x, p.z)):
			continue
		var line := _streets[k]
		for i in range(mini(2, line.size() - 2), maxi(line.size() - 3, 1)): # not into the block at its end
			var d := Vector2(line[i].x - p.x, line[i].z - p.z).length()
			if d < best:
				best = d
				out = [line[i], line[i + 1] - line[i]]
	var way: Vector3 = out[1].normalized()
	if Vector2(way.x, way.z).dot(face) < 0.0:
		way = -way
	return [out[0], Vector2(way.x, way.z).normalized(), way.y]
