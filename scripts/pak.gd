extends "res://scripts/islamabad.gd"
# The way north from Islamabad: the motorway, Murree, Nathia Gali, Abbottabad, Naran, Babusar Top, Hunza (Attabad Lake) and Passu.
# Each is a region of its own (regions.gd builds and frees them on the way), made of the real road, hills, rivers and houses by
# tools/make_pak.py; one tunnel leads from each into the next. main.gd's _trk is the whole road, from border to border, with
# rails all along. What the boards say about distances is counted along these roads.

const Places := preload("res://scripts/pak_data.gd")
const ORDER := ["motorway", "murree", "nathia", "abbott", "naran", "babusar", "hunza", "passu"] # from south to north
const NUMBER := {motorway = "M-1", murree = "S-5", nathia = "S-5", abbott = "N-35", naran = "N-15", babusar = "N-15", hunza = "N-35", passu = "N-35"} # of the road
const REF := 4.8           # m: half the road that roadside.gd is made for
const MEDIAN := 13.5       # half width from which on a barrier divides the road
const YELLOW := Color(0.80, 0.52, 0.02)
const PINES: Array[Color] = [Color(0.22, 0.32, 0.18), Color(0.26, 0.36, 0.18), Color(0.19, 0.29, 0.20), Color(0.31, 0.38, 0.19)]
const GOLDEN: Array[Color] = [Color(0.86, 0.62, 0.10), Color(0.72, 0.62, 0.12), Color(0.45, 0.52, 0.12), Color(0.92, 0.52, 0.08)] # poplars in autumn
const TIN := [Color(0.42, 0.09, 0.07), Color(0.10, 0.30, 0.17), Color(0.13, 0.24, 0.42), Color(0.50, 0.50, 0.50), Color(0.36, 0.17, 0.10)]
const STONES := [Color(0.62, 0.55, 0.46), Color(0.70, 0.64, 0.55), Color(0.55, 0.50, 0.44)]
const WATER := {naran = [Color(0.03, 0.17, 0.17), Color(0.20, 0.42, 0.40)], babusar = [Color(0.04, 0.17, 0.22), Color(0.18, 0.38, 0.44)],
	hunza = [Color(0.01, 0.27, 0.34), Color(0.10, 0.52, 0.56)], passu = [Color(0.17, 0.24, 0.26), Color(0.34, 0.41, 0.42)]} # Attabad is turquoise, the river carries silt
const LOOK := """
uniform sampler2D mask : filter_linear, repeat_disable; // r fields, g woods, b built up, a by the water
uniform vec4 box; // of the mask: its corner, and 1 / size
uniform vec4 look; // rocky, dry, wood on the mountains around, fields there
uniform float snow; // height of its line
"""
const WHERE := """
	vec2 on = (wp.xz + (big.rb - 0.5) * 14.0 - box.xy) * box.zw;
	float here = step(0.0, min(on.x, on.y)) * step(max(on.x, on.y), 1.0); // the mask ends where the mountains around begin
	vec4 use = texture(mask, on) * here;
	float rocky = look.x;
	float snowy = smoothstep(snow - 90.0, snow + 160.0, wp.y + (big.b - 0.5) * 260.0);
	float tilled = mix(look.w * step(0.9, look.w), use.r, here);
	float steppe = look.y * (1.0 - use.g);
	float sand = 0.0;
	float wooded = mix(smoothstep(1.02 - look.z, 1.16 - look.z, big.g + 0.25) * step(0.01, look.z) * (1.0 - snowy), use.g, here);
"""
const GROWN := """	col = mix(col, vec3(0.27, 0.235, 0.18) * mix(0.75, 1.2, mid.g), use.b * 0.7);
	col = mix(col, vec3(0.36, 0.35, 0.33) * mix(0.6, 1.25, mid.g), use.a * (1.0 - steep) * 0.85); // gravel
	col = mix(col, mix(vec3(0.026, 0.050, 0.022), vec3(0.095, 0.080, 0.042), near * 0.75) * mix(0.45, 1.6, mix(big.g, mid.g, 0.6)), wooded * (1.0 - 0.7 * steep) * 0.92); // crowns of trees too far to be drawn; close by the needles under them
	ALBEDO = col;"""

static var _spots := [] # [name, m along the way from Islamabad for who goes north, the same for who goes south, is it a place and not a part of one]

var place := ""
var half := PackedFloat32Array()  # of the road, per point
var _rail := PackedFloat32Array() # m from the middle to the face of the rail, or the wall in a tunnel
var _open: Array[int] = []        # first and last point outside the tunnels
var _shift := 0.0 # m along the way from Islamabad to this place's first point

func build(main: Node) -> void:
	_begin(main)
	place = main.map_name
	_d = Places.PLACES[place]
	AIR = {fog_density = 0.00013}
	_all = FileAccess.get_file_as_bytes("res://assets/pak_%s.bin" % place).decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).to_float32_array()
	var h := _part("HILL")
	var line := PackedVector3Array()
	for i in range(0, h.size(), 4):
		main._trk.append(Vector2(h[i], h[i + 1]))
		main._trk_y.append(h[i + 2])
		line.append(Vector3(h[i], h[i + 2], h[i + 1]))
		half.append(h[i + 3])
	var last := line.size() - 1
	var no := ORDER.find(place)
	_open = [_d.mouths[0], _d.mouths[1] if _d.mouths[1] > 0 else last]
	var back := line.slice(0, _open[0] + 1)
	back.reverse()
	ends.append({to = ORDER[no - 1] if no else "islamabad", title = Places.PLACES[ORDER[no - 1]].title if no else "ISLAMABAD", line = back, mouth = 0})
	if _open[1] < last:
		ends.append({to = ORDER[no + 1], title = Places.PLACES[ORDER[no + 1]].title, line = line.slice(_open[1]), mouth = 0})
	for i in line.size():
		var out := mini(i - _open[0], _open[1] - i) if _open[1] < last else i - _open[0] # points from the nearer mouth
		_rail.append(lerpf(TUBE - 0.6, half[i] + 1.4, clampf(out / 8.0, 0.0, 1.0)))
	for nm in ORDER.slice(0, no):
		_shift += (Places.PLACES[nm].points - 1) * STEP
	_ground(_part("LAND"))
	_road_north(line)
	_side = Roadside.new()
	_side.name = "Beside"
	add_child(_side)
	_side.begin(self, 3 + no, _d.AT, _d.SIZE, _d.CELL)
	_houses()
	_water()
	_boards()
	_trees()
	_all.clear()
	add_to_group(&"headlights")

func _earth(plain: bool) -> ShaderMaterial:
	var m := Land.material("pak", LOOK, WHERE, plain)
	m.shader = Gfx._shader("pak earth%d%d" % [int(plain), int(Gfx.high())], m.shader.code.replace("	ALBEDO = col;", GROWN))
	m.set_shader_parameter("mask", load("res://assets/pak_%s.png" % place))
	m.set_shader_parameter("box", _mask_box())
	m.set_shader_parameter("look", _d.look)
	m.set_shader_parameter("snow", _d.snow)
	return m

# ---------------- Road ----------------
func point(i: int, off: float, up := 0.0) -> Vector3: # for what stands beside the road: further out where that is wider
	return on(i, off + signf(off) * (half[clampi(i, 0, half.size() - 1)] - REF) if absf(off) > 3.0 else off, up)

func on(i: int, off: float, up := 0.0) -> Vector3:
	return super.point(clampi(i, 0, half.size() - 1), off, up)

func _road_north(line: PackedVector3Array) -> void:
	_wide_road(line.slice(_open[0], _open[1] + 1), half.slice(_open[0], _open[1] + 1))
	var asphalt := _asphalt()
	_commit("Road", asphalt, 2600.0, &"")
	_commit("Shoulder", _gravel(), 700.0, &"")
	for e: Dictionary in ends:
		_tunnel(e, asphalt)
	# rails on both sides, and on the motorway a concrete barrier in the middle
	var steel := _steel()
	var posts: Array[Transform3D] = []
	for a in range(_open[0], _open[1], RUN):
		var b := mini(a + RUN, _open[1])
		var mid := line[(a + b) / 2]
		for s: float in [1.0, -1.0]:
			_ribbon(_piece("Rail", mid.x, mid.z), line, _rail, a, b, Vector3(s, 0, 0.75), Vector3(s, 0, 0.40))
			var up := [Vector3(s, s * 0.5, 3.0), Vector3(s, s * 0.5, -1.0)] # solid from the road's side only
			_ribbon(_piece("Stop", mid.x, mid.z), line, _rail, a, b, up[int(s < 0.0)], up[int(s > 0.0)])
			for i in range(a, b):
				posts.append(Transform3D(Basis(Vector3.UP, -_left(i).angle()), on(i, s * (_rail[i] + 0.09), 0.05)))
	var from := _open[0]
	while from < _open[1]:
		if half[from] <= MEDIAN:
			from += 1
			continue
		var to := from
		while to < _open[1] and to - from < RUN and half[to + 1] > MEDIAN:
			to += 1
		if to == from:
			break
		var mid := line[(from + to) / 2]
		for s: float in [1.0, -1.0]:
			var up := [Vector3(0, s * 0.12, 0.95), Vector3(0, s * 0.36, -0.1)]
			_ribbon(_piece("Median", mid.x, mid.z), line, half, from, to, up[int(s > 0.0)], up[int(s < 0.0)])
			up = [Vector3(0, s * 0.3, 3.0), Vector3(0, s * 0.3, -0.5)]
			_ribbon(_piece("Stop", mid.x, mid.z), line, half, from, to, up[int(s > 0.0)], up[int(s < 0.0)])
		_ribbon(_piece("Median", mid.x, mid.z), line, half, from, to, Vector3(0, 0.12, 0.95), Vector3(0, -0.12, 0.95))
		from = to
	_commit("Rail", steel, 420.0, null)
	_commit("Median", Gfx._surface_mat(Color(0.55, 0.54, 0.51), 0.4, 0.15, 0.10, 0.0, 0.8, 1.0, 0.1, true), 900.0, null)
	_commit("Stop", null, 1.0, &"rail") # only behind the rail that guard() works out
	for mi in find_children("Stop_*", "MeshInstance3D", false, false):
		mi.visible = false
	var post := BoxMesh.new()
	post.size = Vector3(0.12, 1.3, 0.14)
	post.material = steel
	for k in range(0, posts.size(), 240):
		var mm: MultiMeshInstance3D = _main._mm(post, posts.slice(k, k + 240), false)
		mm.visibility_range_end = 260.0
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ends.size() == 1: # the way over the border is closed
		var i := _open[1] - 3
		var way := _left(i).orthogonal()
		_blocks(PackedFloat32Array([_main._trk[i].x, _main._trk_y[i], _main._trk[i].y, atan2(way.x, way.y), half[i]]))

func guard(p: Vector3) -> Array:
	var near: Vector2 = _main._nearest(p)
	var last := half.size() - 1
	var i := mini(int(near.x), last)
	var j := mini(i + 1, last)
	var f := fposmod(near.x, 1.0)
	var l := _left(i).lerp(_left(j), f).normalized()
	var wall := lerpf(_rail[i], _rail[j], f)
	if i == last or absf(near.y) > wall + 3.0 or absf(p.y - _main._trk_y[i]) > 6.0 or next(p):
		return [Vector3(l.x, 0, l.y), near.y, INF]
	if minf(half[i], half[j]) > MEDIAN: # between the barrier and the rail
		var mid := (wall + 0.3) * 0.5
		return [Vector3(l.x, 0, l.y), near.y - signf(near.y) * mid, wall - mid]
	return [Vector3(l.x, 0, l.y), near.y, wall]

func lost(p: Vector3) -> bool: # over the rail
	return _off(p) > _rail[_main._hint] + 7.0 and not next(p)

func title() -> String:
	return _d.title

func start() -> Array:
	return _lane(_open[0] + 26, 1.0)

func rescue(p: Vector3, face: Vector2) -> Array:
	var i := clampi(int(_main._nearest(p).x), 2, half.size() - (8 if ends.size() == 1 else 3)) # this side of the block at its end
	var l := _left(i)
	return _lane(i, 1.0 if Vector2(-l.y, l.x).dot(face) >= 0.0 else -1.0)

func _lane(i: int, way: float) -> Array: # in the right-hand lane
	var l := _left(i)
	return [on(i, -way * half[i] * 0.5), Vector2(-l.y, l.x) * way, (_main._trk_y[i + 1] - _main._trk_y[i - 1]) / (2.0 * STEP) * way]

# ---------------- Houses and water ----------------
func _houses() -> void: # behind the rails: nobody touches them
	_front = ShaderMaterial.new()
	_front.shader = Gfx._shader("islamabad front", Walls.FRONT)
	_front.set_shader_parameter("detail", Gfx._detail)
	_front.set_shader_parameter("fine", 1.0 if Gfx.high() else 0.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var d := _part("HOUSES") # x, z, the way of its front, half its size, foot, floor, storeys, kind: 0 flat roof, 1 tin roof, 2 of stone, 3 shop
	for k in range(0, d.size(), 10):
		var mid := Vector2(d[k], d[k + 1])
		var u := Vector2(d[k + 2], d[k + 3]) * d[k + 4]
		var v := Vector2(-d[k + 3], d[k + 2]) * d[k + 5]
		var p := PackedVector2Array([mid - u - v, mid + u - v, mid + u + v, mid - u + v])
		var kind := int(d[k + 9])
		var g := _piece("Houses", mid.x, mid.y)
		var paint: Color = (STONES if kind == 2 else PAINTS)[rng.randi() % (STONES if kind == 2 else PAINTS).size()] * rng.randf_range(0.9, 1.06)
		var no := rng.randi() % 89 + (0.25 if kind == 2 or paint.r - paint.b > 0.3 else 0.0)
		var foot := d[k + 7]
		var top := foot + d[k + 8] * STOREY + (0.2 if kind == 1 else 0.6)
		var bay := rng.randf_range(2.8, 4.0)
		var open := rng.randf_range(0.30, 0.45) if kind == 2 else rng.randf_range(0.42, 0.66)
		for e in 4:
			var a := p[e]
			var b := p[(e + 1) % 4]
			var l := a.distance_to(b)
			_wall(g, a, b, d[k + 6], foot, foot + STOREY if kind == 3 else top, Walls.SHOP if kind == 3 else Walls.ROOMS, l, 3.4 if kind == 3 else bay, open, paint, no)
			if kind == 3 and d[k + 8] > 1.0:
				_wall(g, a, b, foot + STOREY, foot + STOREY, top, Walls.ROOMS, l, bay, open, paint, no)
		if kind == 1:
			_pitched(g, p, top, TIN[rng.randi() % TIN.size()] * rng.randf_range(0.8, 1.15), paint, no)
		else:
			g.paint(Color(0.50, 0.48, 0.44) * rng.randf_range(0.85, 1.1) if kind != 2 else Color(0.47, 0.40, 0.31))
			g.tag = Vector2(0, no)
			_tri(g, p[0], p[1], p[2], top)
			_tri(g, p[0], p[2], p[3], top)
		if k % 200 == 0:
			Gfx.rest()
	_commit("Houses", _front, 1500.0, null, true)

func _pitched(g: Kit.Geo, p: PackedVector2Array, y: float, tin: Color, paint: Color, no: float) -> void: # the ridge runs along the longer side
	if p[0].distance_to(p[1]) < p[1].distance_to(p[2]):
		p = PackedVector2Array([p[1], p[2], p[3], p[0]])
	var out := (p[2] - p[1]).normalized() * 0.7 # eaves
	var along := (p[1] - p[0]).normalized() * 0.6
	var high := p[1].distance_to(p[2]) * 0.36
	var r := [(p[0] + p[3]) * 0.5, (p[1] + p[2]) * 0.5]
	g.tag = Vector2(0, no)
	g.paint(tin)
	for s: float in [1.0, -1.0]:
		var a := (p[3] if s > 0.0 else p[0]) + out * s - along
		var b := (p[2] if s > 0.0 else p[1]) + out * s + along
		var n := out.normalized() * s
		var low := y - high * 0.7 / (p[1].distance_to(p[2]) * 0.5)
		g.quad(Vector3(a.x, low, a.y), Vector3(b.x, low, b.y), Vector3(r[1].x + along.x, y + high, r[1].y + along.y), Vector3(r[0].x - along.x, y + high, r[0].y - along.y),
			Vector3(n.x * 0.36, 0.9, n.y * 0.36))
	g.paint(paint)
	for e in 2: # the gables
		var a := p[0] if e == 0 else p[1]
		var b := p[3] if e == 0 else p[2]
		var top := Vector3(r[e].x, y + high, r[e].y)
		var n := along.normalized() * (-1.0 if e == 0 else 1.0)
		g.quad(Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), top, top, Vector3(n.x, 0, n.y))

func _water() -> void:
	var d := _part("WATER") # squares of 20 m: column, row, the water's height at the four corners
	if d.is_empty():
		return
	var size: float = _d.CELL * 4.0
	for k in range(0, d.size(), 6):
		var at: Vector2 = _d.AT + Vector2(d[k], d[k + 1]) * size
		var g := _piece("Water", at.x, at.y)
		var n := g.v.size()
		for c in 4:
			var q := at + Vector2([0, 1, 1, 0][c], [0, 0, 1, 1][c]) * size
			g.v.append(Vector3(q.x, d[k + 2 + c], q.y))
			g.n.append(Vector3.UP)
			g.uv.append(Vector2.ZERO)
			g.uv2.append(Vector2.ZERO)
			g.col.append(Color.WHITE)
		g.idx.append_array([n, n + 1, n + 2, n, n + 2, n + 3])
	var m: ShaderMaterial = Gfx._water_mat().duplicate()
	m.set_shader_parameter("deep", WATER[place][0])
	m.set_shader_parameter("shallow", WATER[place][1])
	_commit("Water", m, 0.0, null)

# ---------------- Trees and rocks ----------------
func _spread(nm: String, rng: RandomNumberGenerator, wide: Vector2, tall: Vector2) -> Array[Transform3D]:
	var d := _part(nm)
	var out: Array[Transform3D] = []
	for i in range(0, d.size(), 2):
		var q := Vector2(d[i], d[i + 1])
		if not _side._free(q): # a board stands here
			continue
		var s := rng.randf_range(wide.x, wide.y)
		out.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(tall.x, tall.y), s)), Vector3(q.x, land.ground(q) - 0.25, q.y)))
		if i % 256 == 0:
			Gfx.rest()
	return out

func _trees() -> void:
	var trees := Roadside.Fantasy.new()
	trees.name = "Trees"
	add_child(trees)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var broad: bool = place in ["motorway", "abbott"]
	if broad:
		trees.grove(_spread("WOODS", rng, Vector2(1.0, 1.6), Vector2(1.0, 1.35)), WOODS, false, 0.0, 800.0, "Wood")
		trees.grove(_spread("DEEP", rng, Vector2(1.1, 1.7), Vector2(1.0, 1.35)), WOODS, false, 0.0, 800.0, "Wood")
		trees.grove(_spread("LONE", rng, Vector2(0.9, 1.5), Vector2(1.0, 1.35)), WOODS, false, 0.0, 500.0, "Tree")
	else:
		trees.grove(_spread("WOODS", rng, Vector2(0.75, 1.3), Vector2(0.9, 1.25)), PINES, false, 0.0, 900.0, "Pine")
		trees.grove(_spread("DEEP", rng, Vector2(0.85, 1.35), Vector2(0.9, 1.25)), PINES, false, 0.0, 900.0, "PineFar")
		trees.grove(_spread("LONE", rng, Vector2(0.55, 0.8), Vector2(2.0, 2.8)), GOLDEN, false, 0.0, 500.0, "Tree")
	var rocks := _spread("ROCKS", rng, Vector2(0.5, 2.6), Vector2(0.6, 1.0))
	if rocks:
		_side._many(_side._stone(8, Color(0.33, 0.29, 0.25), Color(0.40, 0.35, 0.29)), rocks, 420.0, [], false)

# ---------------- Boards ----------------
static func spots() -> Array:
	if _spots.is_empty():
		_spots.append(["ISLAMABAD", 0.0, 0.0, true])
		var m := 0.0
		for nm: String in ORDER:
			var d: Dictionary = Places.PLACES[nm]
			if nm == "hunza": # a whole valley: it begins at the tunnel
				_spots.append([d.title, m + d.mouths[0] * STEP, m + d.mouths[1] * STEP, true])
			for k: Array in d.marks:
				_spots.append([k[1], m + k[0] * STEP, m + k[0] * STEP, k[1] in [d.title, "PASSU"]])
			m += (d.points - 1) * STEP
	return _spots

static func far(m: float) -> String:
	return "%d km" % roundi(m / 1000.0) if m > 950.0 else "%d m" % (roundi(m / 50.0) * 50)

# What lies ahead of point i for who drives `way` (1 north, -1 south): the next name, the next place, and where the road goes to in the end.
func ahead(i: int, way: int) -> Array:
	var here := _shift + i * STEP
	var all := []
	for s: Array in spots():
		var m: float = (s[1] - here if way > 0 else here - s[2])
		if m > 180.0:
			all.append([s[0], m, s[3]])
	all.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	var out := all.slice(0, 1)
	for s: Array in all.slice(1):
		if s[2] and (out.size() < 2 or s[0] in ["HUNZA", "ISLAMABAD"]):
			out.append(s)
	return out.map(func(s: Array) -> Array: return [s[0], far(s[1])])

func height(i: int) -> int: # m above the sea
	return roundi((_main._trk_y[i] + _d.sea) / 10.0) * 10

func _facing(i: int, off: float, up: float, way: int) -> Transform3D: # +z towards who comes driving `way`
	var l := _left(i)
	return Transform3D(Basis(Vector3.UP, atan2(l.y * way, -l.x * way)), on(i, off, up))

func _clear_view(i: int, way: int) -> int: # of the next 24 points the one that is seen best from the road before it
	var best := i
	var least := INF
	for k in range(0, 25, 4):
		var j := clampi(i + k * way, _open[0] + 6, _open[1] - 6)
		var a := on(j, 0.0) - on(j - 14 * way, 0.0)
		var b := on(j - 14 * way, 0.0) - on(j - 28 * way, 0.0)
		var side := on(j, -way * (_rail[j] + 6.0))
		var bend := a.angle_to(b) + k * 0.004 + 0.08 * maxf(ground(side) - side.y - 1.0, 0.0) # and not in a steep bank
		if bend < least:
			least = bend
			best = j
	return best

# A board right of the road for who drives `way`, where the bends hide it least; see islamabad.gd's sign_at().
func board(i: int, way: int, rows: Array, back: Color, arrow := 0, ink := Color.WHITE) -> void:
	if rows.is_empty():
		return
	i = _clear_view(i, way)
	var big := 1.6 if place == "motorway" else 1.2
	var wide := sign_size(rows, arrow, big).x
	var t := _facing(i, -way * (_rail[i] + 0.9 + wide * 0.5), 0.0, way)
	var bank := -INF # the highest ground under it
	for x: float in [-0.5, 0.0, 0.5]:
		bank = maxf(bank, ground(t * Vector3(x * wide, 0, 0.5)))
	t.origin.y = clampf(bank - 1.45, t.origin.y - 2.5, t.origin.y + 3.0)
	for k in range(2, 26, 2):
		var q := on(i - k * way, -way * (_rail[i] + 3.5))
		_side._block(Vector2(q.x, q.z), 6.0)
	sign_at(t, rows, back, arrow, ink, big)

# A frame over the road (on the motorway over the lanes of one direction): `front` is read by who drives `way`, `behind` by who comes the other way.
func arch(i: int, way: int, front: Array, behind: Array, back: Color) -> void:
	var split := half[i] > MEDIAN
	var a := 0.0 if split else -(_rail[i] + 0.9)
	var b := _rail[i] + 0.9
	var t := _facing(i, 0.0, 0.0, way) # +x is right for who reads it
	var mid := (a + b) * 0.5
	var grey := Color(0.36, 0.38, 0.40)
	var parts := []
	for x: float in [a, b]:
		parts.append([_side._box(0.42, 10.0, 0.42), _side._at(x, 3.0, 0), grey])
	for y: float in [6.1, 7.9]:
		parts.append([_side._box(b - a, 0.24, 0.3), _side._at(mid, y, 0), grey])
	var size := Vector2((b - a) * 0.86, 2.3)
	for s: float in [1.0, -1.0]:
		var rows := front if s > 0.0 else behind
		if rows.is_empty():
			continue
		var f := t * _side._at(mid, 7.1, 0.24 * s, Vector3(0, 0.0 if s > 0.0 else PI, 0))
		var plate := []
		_plate(plate, Vector3.ZERO, size, back, Color.WHITE)
		var room := size.x - 0.9
		if split: # an arrow over every lane
			room -= 1.6
			_arrow(plate, Vector3(size.x * 0.5 - 1.1, 0.0, 0.05), 1.1, 0.0, Color.WHITE)
		_side._one(_side._baked(plate), f, 520.0).name = "Board"
		var longest := 1
		for r: Array in rows:
			longest = maxi(longest, r[0].length() + (r[1].length() + 2 if r[1] else 0))
		var step := minf(2.0 / rows.size(), room / (longest * 0.48))
		if rows[0][1]:
			_rows(f * _side._at(0, 0, 0.05), rows, -size.x * 0.5 + 0.45, -size.x * 0.5 + 0.45 + room, step, Color.WHITE, 520.0)
		else:
			for k in rows.size():
				_side._words(f * _side._at(0, ((rows.size() - 1) * 0.5 - k) * step * 1.05, 0.02), rows[k][0], Vector2(size.x - 0.6, step), Color.WHITE, back, 520.0)
	_side._one(_side._baked(parts), t, 700.0)

func _boards() -> void:
	var green := place == "motorway"
	var title: String = _d.title
	for way: int in [1, -1]:
		var a := _open[0] if way > 0 else _open[1]
		var b := _open[1] if way > 0 else _open[0]
		if way < 0 and ends.size() == 1:
			a -= 12
		# out of the tunnel: where this is; the back of it says where that tunnel leads to
		var behind := ahead(a, -way).slice(0, 2) if ends.size() == 2 or way > 0 else []
		if half[a + 26 * way] > MEDIAN:
			behind = []
		arch(a + 22 * way, way, [["MOTORWAY  M-1" if green else "WELCOME TO " + title, ""], ["%s   %d m ABOVE THE SEA" % [NUMBER[place], height(a + 22 * way)], ""]], behind, BLUE)
		# all along: what lies ahead
		var i := a + 90 * way
		while (b - i) * way > 130 and ahead(i, way):
			if green:
				arch(i, way, ahead(i, way), [], GREEN)
				if (b - i) * way > 420:
					board(i + 190 * way, way, [["SPEED LIMIT", "120"], ["KEEP RIGHT", ""]], BLUE)
					board(i + 370 * way, way, ahead(i + 370 * way, way).slice(0, 2), GREEN, 1)
			else:
				board(i, way, ahead(i, way), GREEN, 1)
			i += (560 if green else 330) * way
		for k: Array in _d.marks:
			if (k[0] - a) * way > 170:
				board(k[0] - 125 * way, way, [[k[1], far(375.0)]], GREEN, 1)
			if (k[0] - a) * way > 40 and (b - k[0]) * way > 40:
				board(k[0] - 8 * way, way, [[k[1], ""], ["%d m" % (4173 if k[1] == "BABUSAR TOP" else height(k[0])), ""]], BLUE)
		if ends.size() == 2 or way < 0:
			var to: Dictionary = ends[1 if way > 0 else 0]
			board(b - 105 * way, way, [["TUNNEL", "300 m"], ["TO " + to.title, ""]], YELLOW, 1, Color(0.03, 0.03, 0.03))
			board(b - 48 * way, way, [["HEADLIGHTS ON", ""]], BLUE)
		else:
			board(b - 100 * way, way, [["KHUNJERAB PASS", ""], ["ROAD CLOSED", "300 m"]], Color(0.55, 0.03, 0.02))
	_bends()
	_side._arrows(_open[0] + 8, _open[1] - 8)
	if green:
		_motorway()
	else:
		for t in _side._places(_open[0] + 60, _open[1] - 60, 9.5, 16.0, 3.5, 3):
			_side._tea_house(t, ["CHAI KHANA", "HIGHWAY HOTEL", "CHAI PARATHA"][randi() % 3]).visible = false

func _bends() -> void: # a warning before every sharp bend, for both directions
	for way: int in [1, -1]:
		var from := _open[0] + 30 if way > 0 else _open[1] - 30
		var to := _open[1] - 12 if way > 0 else _open[0] + 12
		var i := from
		while (to - i) * way > 0:
			var turn: float = (_main._trk[i] - _main._trk[i - 6 * way]).angle_to(_main._trk[i + 6 * way] - _main._trk[i]) # right if above 0, for who drives `way`
			if absf(turn) < 0.55: # sharper than a radius of about 33 m
				i += 2 * way
				continue
			_warn(i - 24 * way, way, turn)
			i += 60 * way # the ones close behind it have their chevrons

func _warn(i: int, way: int, turn: float) -> void: # a white triangle with a red rim, and which way the bend goes
	var t := _facing(i, -way * (_rail[i] + 1.4), 0.0, way)
	var black := Color(0.03, 0.03, 0.03)
	var parts := [[_side._box(0.1, 4.2, 0.1), _side._at(0, 0.6, -0.08), Color(0.4, 0.42, 0.43)]]
	for k in 2:
		var tri := PrismMesh.new()
		tri.size = [Vector3(1.75, 1.55, 0.04), Vector3(1.2, 1.06, 0.04)][k]
		parts.append([tri, _side._at(0, 2.55 - 0.07 * k, 0.012 * k), [Color(0.62, 0.03, 0.02), Color(0.85, 0.85, 0.82)][k]])
	_arrow(parts, Vector3(0, 2.32, 0.045), 0.36, -PI * 0.5 * signf(turn), black)
	parts.append([_side._box(1.5, 0.5, 0.04), _side._at(0, 1.42, 0), Color(0.85, 0.85, 0.82)])
	_side._one(_side._baked(parts), t, 220.0).name = "Board"
	_rows(t * _side._at(0, 1.42, 0.03), [["SLOW", ""]], -0.52, 0.0, 0.46, black, 150.0)
	_side._block(Vector2(t.origin.x, t.origin.z), 5.0)

# The toll plaza, and roads that cross over the motorway.
func _motorway() -> void:
	var toll: int = _d.marks[0][0]
	var pale := Color(0.62, 0.61, 0.58)
	var t := _facing(toll, 0.0, 0.0, 1)
	var wide := _rail[toll] + 9.0
	var parts := [[_side._box(wide * 2.0, 1.3, 15.0), _side._at(0, 7.4, 0), Color(0.05, 0.22, 0.13)], [_side._box(wide * 2.0 + 0.6, 0.25, 15.6), _side._at(0, 8.1, 0), pale]]
	for z: float in [-5.5, 5.5]:
		parts.append([_side._box(0.5, 8.0, 0.7), _side._at(0, 3.0, z), pale])
		for x: float in [-1.0, 1.0]:
			parts.append([_side._box(0.7, 9.0, 0.7), _side._at(x * (_rail[toll] + 1.2), 2.6, z), pale])
	for x: float in [-1.0, 1.0]: # the offices beside it
		parts.append([_side._box(5.0, 4.4, 9.0), _side._at(x * (_rail[toll] + 5.6), 1.7, 0), Color(0.70, 0.66, 0.56)])
		parts.append([_side._box(5.04, 1.1, 7.6), _side._at(x * (_rail[toll] + 5.6), 2.3, 0), Color(0.05, 0.09, 0.11)])
	_side._one(_side._baked(parts), t, 1500.0).name = "Toll plaza"
	for s: float in [1.0, -1.0]:
		_side._words(t * _side._at(0, 7.4, 7.56 * s, Vector3(0, 0.0 if s > 0.0 else PI, 0)), "ISLAMABAD  TOLL PLAZA", Vector2(24.0, 1.2), Color(1.0, 0.95, 0.8), Color(0.05, 0.22, 0.13), 900.0)
	_side._block(Vector2(t.origin.x, t.origin.z), 34.0)
	for f: float in [0.34, 0.56, 0.80]:
		var i := int(lerpf(_open[0], _open[1], f))
		t = _facing(i, 0.0, 0.0, 1)
		parts = [[_side._box(110.0, 1.1, 9.0), _side._at(0, 7.6, 0), pale]]
		for z: float in [-4.4, 4.4]:
			parts.append([_side._box(110.0, 1.0, 0.25), _side._at(0, 8.6, z), pale * 1.1])
		for x: float in [-1.0, 0.0, 1.0]:
			for z: float in [-3.0, 3.0]:
				parts.append([_side._box(0.8, 9.0, 0.8), _side._at(x * (_rail[i] + 2.4), 2.6, z), pale * 0.9])
		_side._one(_side._baked(parts), t, 1800.0).name = "Overpass"
		var soil := SurfaceTool.new() # the banks that carry the crossing road down
		soil.begin(Mesh.PRIMITIVE_TRIANGLES)
		for s: float in [1.0, -1.0]:
			var out := func(x: float, z: float, y: float) -> Vector3:
				var p := t * Vector3(x * s, 0, z)
				return Vector3(p.x, t.origin.y + y if y > 0.0 else land.ground(Vector2(p.x, p.z)) - 1.0, p.z)
			var rim: Array[Vector3] = [out.call(34.0, -5.0, 7.9), out.call(34.0, 5.0, 7.9), out.call(150.0, 5.0, 0.3), out.call(150.0, -5.0, 0.3)]
			var foot: Array[Vector3] = [out.call(24.0, -20.0, -1.0), out.call(24.0, 20.0, -1.0), out.call(152.0, 8.0, -1.0), out.call(152.0, -8.0, -1.0)]
			for q: Array in [[rim[0], rim[1], rim[2], rim[3]], [rim[0], foot[0], foot[1], rim[1]], [rim[1], foot[1], foot[2], rim[2]], [rim[3], foot[3], foot[0], rim[0]]]:
				var n: Vector3 = (q[2] - q[0]).cross(q[1] - q[0]).normalized()
				var turn := n.y < 0.0
				soil.set_normal(n * (-1.0 if turn else 1.0))
				for e: int in [0, 2, 1, 0, 3, 2] if turn else [0, 1, 2, 0, 2, 3]:
					soil.add_vertex(q[e])
			for x in range(34, 150, 8):
				_side._block(Vector2(out.call(x, 0.0, 1.0).x, out.call(x, 0.0, 1.0).z), 20.0)
		_side._one(soil.commit(), Transform3D.IDENTITY, 1800.0).material_override = _earth(true)
