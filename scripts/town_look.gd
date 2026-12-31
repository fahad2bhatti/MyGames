extends "res://scripts/city_walls.gd"
# What makes streets and houses of the plain ones of islamabad.gd and pak.gd: ledges, balconies, boards, water tanks, doors, and
# beside the streets footpaths, lamps, wires and garden walls. The big shapes are made there and seen from afar; what is made here
# is small, and drawn only near by. Heights are real ones, not over a flat plan as in the city.

const Things := preload("res://scripts/city_things.gd")
const Signals := preload("res://scripts/city_signals.gd")
const GRID := 16.0 # m: squares in which the roads are looked up
const SHOPS_ := ["MADINA STORE", "KARACHI BIRYANI", "PUNJAB TIKKA", "CAPITAL BOOKS", "MARGALLA PHARMACY", "SUFI SWEETS", "CHAI DHABA", "ROYAL TAILORS", "MOBILE ZONE", "NEW FASHION",
	"LASSI CORNER", "TANDOOR HOUSE", "BISMILLAH TYRES", "CITY OPTICS", "HAIR SALON", "SABZI MART", "SHAN JEWELLERS", "KHAN AUTOS", "PAINT HOUSE", "ELECTRIC CENTRE", "FRESH JUICE", "TOY WORLD",
	"HARDWARE STORE", "RICE & SPICES"]
const HILL_SHOPS := ["CHAPLI KABAB", "SHAWL HOUSE", "DRY FRUITS", "HONEY & NUTS", "PATTU & CAPS", "CHAI KHANA", "TROUT FISH", "GEMS & STONES", "TOURIST SHOP", "GENERAL STORE", "JEEP HIRE", "PAKORA POINT",
	"WOOLLEN SHOP", "NAAN SHOP", "HANDICRAFTS", "APRICOT OIL"]
const HOTELS := ["PINE VIEW HOTEL", "SNOW LAND HOTEL", "RIVER SIDE INN", "GREEN VALLEY HOTEL", "MOUNTAIN LODGE", "CLOUD NINE HOTEL", "SHANGRI VIEW", "PEAK GUEST HOUSE", "TRAVELLERS INN", "EAGLE HOTEL"]
const PLAZAS := ["CAPITAL PLAZA", "MARGALLA CENTRE", "SILVER HEIGHTS", "CITY TRADE CENTRE", "NATIONAL ARCADE", "AVENUE TOWER", "UNITY PLAZA", "CRESCENT CENTRE", "MOTORWAY HEIGHTS", "GRAND ARCADE"]
const WOOD := Color(0.36, 0.23, 0.13)
const LEDGE := Color(0.74, 0.72, 0.67)
const BLOOMS := [Color(0.62, 0.08, 0.34), Color(0.70, 0.16, 0.10), Color(0.72, 0.60, 0.62)] # bougainvillea
const PAVING := """
shader_type spatial;
// UV: m along the street, m across from its edge. UV2.x: 1 = the kerb is painted.
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
void fragment() {
	vec2 w = fwidth(UV) + 0.002;
	float near = 1.0 - smoothstep(0.04, 0.16, max(w.x, w.y));
	vec3 stone = vec3(0.30, 0.285, 0.26) * (0.75 + 0.5 * texture(detail, UV * 0.09).r);
	vec2 f = abs(fract(UV / vec2(0.6, 0.45)) - 0.5);
	stone *= 1.0 - 0.35 * near * smoothstep(0.45, 0.48, max(f.x, f.y));
	float kerb = 1.0 - smoothstep(0.40 - w.y, 0.40 + w.y, UV.y);
	vec3 paint = mix(vec3(0.62, 0.61, 0.57), vec3(0.035, 0.035, 0.035), smoothstep(-w.x, w.x, sin(UV.x * 3.1416)));
	stone = mix(stone, mix(vec3(0.42, 0.41, 0.38), paint, UV2.x * (0.35 + 0.65 * near)), kerb);
	ALBEDO = stone;
	ROUGHNESS = 0.92;
}
"""

var _land: Node3D
var _cells := {} # square -> which pieces of road begin in it
var _from := PackedVector2Array() # of each piece: where it begins...
var _to := PackedVector2Array()   # ...and ends,
var _half := PackedFloat32Array() # half its width,
var _of := PackedInt32Array()     # which road it belongs to
var _no_in := PackedInt32Array()  # and which piece of that it is
var _homes := {} # squares of 4 m that a house touches -> has it a garden wall?
var _lamps: Array[Vector3] = [] # where their light comes from
var signals: Signals
var _poles := {} # part of town -> StaticBody3D
var _masts := {} # reach of its arm -> [mesh, places]
var hills := false # shops of the mountains

func begin(land: Node3D, seed_: int) -> void:
	_land = land
	_main = land._main
	_high = Gfx.high()
	_rng.seed = seed_
	_part = {"Detail": 100.0, "Wall": 100.0, "Sign": 150.0}

func road(line: PackedVector3Array, half: Variant) -> void: # half: of its width, one number or one per point
	var id: int = _of[-1] + 1 if _of else 0
	for i in line.size() - 1:
		var a := Vector2(line[i].x, line[i].z)
		_cells.get_or_add(Vector2i((a / GRID).floor()), []).append(_from.size())
		_from.append(a)
		_to.append(Vector2(line[i + 1].x, line[i + 1].z))
		_half.append(half if half is float else half[i])
		_of.append(id)
		_no_in.append(i)

# The place on the edge of the nearest road and how far that is, or [].
func _near(q: Vector2, reach: float) -> Array:
	var best := reach
	var out := []
	var c := Vector2i((q / GRID).floor())
	var n := ceili(reach / GRID)
	for x in range(-n, n + 1):
		for z in range(-n, n + 1):
			for k: int in _cells.get(c + Vector2i(x, z), []):
				if q.distance_to(_from[k]) - _half[k] - 6.0 > best: # a piece is at most 6 m long
					continue
				var p := Geometry2D.get_closest_point_to_segment(q, _from[k], _to[k])
				var d := p.distance_to(q) - _half[k]
				if d < best:
					best = d
					out = [p, d]
	return out

func _crossed(q: Vector2, id: int, no: int, reach: float) -> bool: # is another road that close?
	var c := Vector2i((q / GRID).floor())
	for x in range(-1, 2):
		for z in range(-1, 2):
			for k: int in _cells.get(c + Vector2i(x, z), []):
				if (_of[k] != id or absi(_no_in[k] - no) > 8) and q.distance_to(_from[k]) - _half[k] < reach + 6.0 and Geometry2D.get_closest_point_to_segment(q, _from[k], _to[k]).distance_to(q) - _half[k] < reach:
					return true
	return false

# ---------------- Houses ----------------
# p: outline, the house on the right of its sides. foot: height of the ground floor, top: of the walls. kind: 0 town, 1 tin roof, 2 stone.
func dress(p: PackedVector2Array, foot: float, top: float, floors: int, shop: bool, paint: Color, no: float, bay: float, kind := 0, base := INF, title := "", look := []) -> void:
	_c = paint
	_no = no
	var mid := Vector2.ZERO
	for q in p:
		mid += q / p.size()
	var way := _near(mid, 46.0)
	var to: Vector2 = (way[0] - mid).normalized() if way else Vector2.ZERO
	var edge := WOOD if kind == 2 else LEDGE
	var style := _rng.randi() % 4
	var front := -1 # the longest side towards the road
	for k in p.size():
		var a := p[k]
		var b := p[(k + 1) % p.size()]
		if kind != 1:
			_beam(a, b, 0.3 if kind == 2 else 0.14, top - 0.14, top + 0.06, edge)
		if a.distance_to(b) > 3.0 and (b - a).normalized().orthogonal().dot(to) > 0.6 and (front < 0 or a.distance_to(b) > p[front].distance_to(p[(front + 1) % p.size()])):
			front = k
		for s in ceili(a.distance_to(b) / 3.0): # for the garden walls
			_homes[Vector2i((a.move_toward(b, s * 3.0) / 4.0).floor())] = not shop and kind == 0
	if front < 0:
		return
	for k in p.size():
		var a := p[k]
		var b := p[(k + 1) % p.size()]
		var l := a.distance_to(b)
		var out := (b - a).normalized().orthogonal()
		if l < 2.6 or out.dot(to) < -0.1:
			continue
		var n := maxi(roundi(l / bay), 1)
		var facing := out.dot(to) > 0.6
		for f in range(1 if shop else 0, floors):
			var y := foot + f * FL
			if not facing or not _high or style == 3:
				if f:
					_beam(a, b, 0.09, y - 0.1, y + 0.08, edge if kind == 2 else _c * 1.1)
				if not facing or not _high:
					continue
			if style == 0 or (f == 0 and style != 3):
				_beam(a.lerp(b, 0.03), a.lerp(b, 0.97), 0.55, y + 2.60, y + 2.70, edge) # a ledge against the sun
			elif style == 1 and l > 5.0:
				_rail(a.lerp(b, 0.06), b.lerp(a, 0.06), y, edge if kind else _c)
			elif style == 2:
				for e in range(_rng.randi() % 2, mini(n, 9), 2):
					_rail(a.lerp(b, (e + 0.1) / n), a.lerp(b, (e + 0.9) / n), y, edge if kind else _c)
			for e in mini(n, 8):
				if kind == 0 and style != 1 and _rng.randf() < 0.16:
					_cooler(a.lerp(b, (e + 0.94) / n), out, y + 0.3)
		if facing and style == 3 and kind == 0 and _high:
			for e in mini(n, 10) + 1: # upright ribs
				var q := a.lerp(b, clampf(float(e) / n, 0.02, 0.98))
				var d := (b - a).normalized() * 0.14
				_beam(q - d, q + d, 0.32, foot + (FL + 0.35 if shop else 0.0), top + 0.25, _c * 1.12, "Wall")
	var a := p[front]
	var b := p[(front + 1) % p.size()]
	if shop:
		_fronts(a, b, foot, top, floors, kind, title, look, base)
	else:
		_door(a, b, foot, floors, kind, _near((a + b) * 0.5, 5.0).is_empty())
	if kind == 0:
		_tank(mid, top - 0.7)
	elif kind == 1 and _rng.randf() < 0.5: # a chimney
		var g := geo("Detail", mid)
		g.paint(Color(0.42, 0.36, 0.30))
		g.box(Rect2(mid + to * 1.5 - Vector2(0.35, 0.35), Vector2(0.7, 0.7)), top, top + 3.3)

func _rail(a: Vector2, b: Vector2, y: float, c: Color) -> void: # a balcony; c: of its front
	_beam(a, b, 1.05, y - 0.12, y + 0.10, LEDGE)
	_beam(a, b, 1.05, y + 0.10, y + 0.88, c * 1.05)
	_beam(a, b, 1.10, y + 0.88, y + 0.98, LEDGE)

func _tank(q: Vector2, y: float) -> void:
	if _rng.randf() < 0.75:
		q += Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * 0.4
		var g := geo("Detail", q)
		g.paint(_pick([Color(0.10, 0.20, 0.42), Color(0.12, 0.12, 0.13), Color(0.66, 0.66, 0.62)]))
		g.lathe(q, [Vector2(0.62, y + 2.5), Vector2(0.62, y + 3.7), Vector2(0.0, y + 4.0)], 7)

func _fronts(a: Vector2, b: Vector2, foot: float, top: float, floors: int, kind: int, title: String, look: Array, base: float) -> void: # boards and awnings
	var l := a.distance_to(b)
	var n := maxi(roundi(l / 3.4), 1)
	var out := (b - a).normalized().orthogonal()
	if base < INF: # what one stands on before a shop above a slope
		_beam(a, b, 1.9, base, foot, Color(0.50, 0.48, 0.44))
	var each := 1 if title.is_empty() and n < 3 else 2
	var from := 0
	while from < n:
		var to := mini(from + (n if title else each if _rng.randf() < 0.6 else 1), n)
		var p := a.lerp(b, (from + 0.04) / n)
		var q := a.lerp(b, (to - 0.04) / n)
		var hue: Array = look if look else _pick(BOARDS)
		_sign(p, q, foot + 2.95, foot + 3.72, title if title else _name(HILL_SHOPS if hills else SHOPS_), hue, 0.22, _rng.randf_range(0.5, 1.1))
		if _rng.randf() < 0.45 or title:
			_awning(p, q, foot + 2.92, hue[0] if title else _pick(CLOTHS))
		from = to
	if floors > 2 and l > 7.0 and _rng.randf() < (0.8 if hills else 0.55): # its name, high up
		var y := top - 0.75 if kind == 0 else top - 1.05
		_sign(a.lerp(b, 0.12), a.lerp(b, 0.88), y, y + 1.15, _name(HOTELS if hills else PLAZAS), _pick(BOARDS), 0.4, 1.1)
	if floors > 1 and _rng.randf() < 0.3: # a board that sticks out over the footpath
		var at := a.lerp(b, 0.5 / n) + out * 0.2
		_plate(at, at + out * 1.1, foot + 4.1, foot + 5.6, "", _pick(BOARDS), 1.1)

func _door(a: Vector2, b: Vector2, foot: float, floors: int, kind: int, room: bool) -> void: # room: enough before it for a porch
	var l := a.distance_to(b)
	var d := (b - a) / l
	var out := d.orthogonal()
	var m := a + d * clampf(l * _rng.randf_range(0.3, 0.7), 1.6, maxf(l - 1.6, 1.6))
	if floors > 1 and l > 9.0 and kind == 0 and room and _rng.randf() < 0.6: # the stairs are in a thicker part, of another stone
		var was := [_c, _no]
		_c = _pick([BRICKS[1], Color(0.45, 0.40, 0.34), TRIM, Color(0.38, 0.30, 0.24)])
		_no = floorf(_no) + (BRICK if _c == BRICKS[1] else 0.0)
		_beam(m - d * 1.5, m + d * 1.5, 0.7, foot - 0.9, foot + floors * FL + 1.6, _c, "Wall")
		_lid([m - d * 1.5 + out * 0.7, m + d * 1.5 + out * 0.7, m + d * 1.5, m - d * 1.5], foot + floors * FL + 1.6)
		_c = was[0]
		_no = was[1]
		m += out * 0.7
	_beam(m - d * 0.72, m + d * 0.72, 0.05, foot, foot + 2.36, LEDGE)
	_beam(m - d * 0.58, m + d * 0.58, 0.09, foot, foot + 2.22, WOOD * _rng.randf_range(0.6, 1.1))
	_beam(m - d * 1.3, m + d * 1.3, 1.5 if room else 0.6, foot - 0.9, foot - 0.02, Color(0.52, 0.50, 0.46)) # step
	if _high and room:
		_beam(m - d * 1.7, m + d * 1.7, 1.7, foot + 2.62, foot + 2.80, WOOD if kind else LEDGE) # porch
		for s: float in [-1.5, 1.5]:
			var q := m + d * s + out * 1.5
			_beam(q - d * 0.1, q + d * 0.1, 0.2, foot - 0.9, foot + 2.62, WOOD if kind else LEDGE)

func _lid(p: PackedVector2Array, y: float, c := ROOF) -> void:
	var g := geo("Wall", p[0])
	g.paint(c)
	g.tag = Vector2(0, _no)
	g.poly(p, y)

# ---------------- Streets ----------------
# Beside street `id`: a footpath `wide` m wide on both sides wherever no other road comes near, with lamps on the larger streets and
# wires over the small ones; walls: the gardens behind it are walled. slopes: x = how much the street leans to the side.
func street(id: int, line: PackedVector3Array, half: float, slopes: PackedVector2Array, wide: float, painted_: bool, walls: bool) -> void:
	var last := line.size() - 1
	for s: float in [1.0, -1.0]:
		var edge := PackedVector3Array()
		var out := PackedVector2Array()
		var free := PackedByteArray()
		for i in last + 1:
			var t := line[mini(i + 1, last)] - line[maxi(i - 1, 0)]
			var l := Vector2(t.z, -t.x).normalized() * s
			var p := line[i] + Vector3(l.x, 0, l.y) * half + Vector3.UP * slopes[i].x * half * s
			edge.append(p)
			out.append(l)
			var turns := i > 0 and i < last and (line[i + 1] - line[i]).normalized().dot((line[i] - line[i - 1]).normalized()) < 0.5 # nearly back: its edge folds
			free.append(int(not turns and not _crossed(Vector2(p.x, p.z) + l * wide * 0.5, id, i, wide * 0.5 + 1.2) and _near(Vector2(p.x, p.z) + l * wide * 0.7, wide * 0.7 - 0.45).is_empty())) # in a sharp bend it is the street itself that is too near
		for i in last: # nor between two points
			var m := (edge[i] + edge[i + 1]) * 0.5
			if free[i] and free[i + 1] and _crossed(Vector2(m.x, m.z) + out[i] * wide * 0.5, id, i, wide * 0.5 + 1.2):
				free[i] = 0
		for i in last:
			if not (free[i] and free[i + 1]):
				continue
			var g: Geo = _land._piece("Curb", edge[i].x, edge[i].z)
			var section := [[Vector2(0, -0.04), Vector2(0.35, 0.13)], [Vector2(0.35, 0.13), Vector2(wide, 0.13)], [Vector2(wide, 0.13), Vector2(wide + 0.12, -0.75)]]
			var ends := [i > 0 and free[i - 1], i + 1 < last and free[i + 2]] # where it ends it slopes down
			g.tag = Vector2(float(painted_), 0)
			for q: Array in section:
				var c := []
				for e in 2:
					for v: Vector2 in q:
						c.append(edge[i + e] + Vector3(out[i + e].x * v.x, v.y if ends[e] or v.y < 0.0 else -0.05, out[i + e].y * v.x))
				g.quad(c[0], c[2], c[3], c[1], Vector3.UP + _up(out[i]) * (1.0 if q[1].y < 0.0 else 0.0), Vector2(i * 5.0, q[0].x), Vector2(i * 5.0 + 5.0, q[0].x), Vector2(i * 5.0 + 5.0, q[1].x), Vector2(i * 5.0, q[1].x))
		if painted_:
			for i in range(3 if s > 0.0 else 6, last - 1, 7):
				if free[i]:
					_lamp(edge[i], out[i], 0.75)
		elif s > 0.0:
			_wires(edge, out, free)
		if walls:
			_gardens(id, edge, out, free, wide)
		Gfx.rest()

static func _up(q: Vector2) -> Vector3:
	return Vector3(q.x, 0, q.y)

func _on_road(p: Vector3) -> bool: # in a sharp bend the street itself comes back
	var near := _near(Vector2(p.x, p.z), 1.0)
	return near and near[1] < 0.4

func _pole(p: Vector3, high: float) -> void: # solid
	var key := Vector2i((Vector2(p.x, p.z) / CHUNK).floor())
	if not _poles.has(key):
		_poles[key] = StaticBody3D.new()
		_poles[key].name = "Poles_%d_%d" % [key.x, key.y]
		_poles[key].add_to_group(&"solid")
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(0.24, high, 0.24)
	cs.position = p + Vector3.UP * high * 0.5
	_poles[key].add_child(cs)

func _lamp(edge: Vector3, out: Vector2, off: float) -> void:
	var p := edge + _up(out) * off
	if _on_road(p):
		return
	var g := geo("Tall", Vector2(p.x, p.z))
	g.paint(Color(0.50, 0.52, 0.53))
	g.tag = Vector2.ZERO
	g.tube(p, 0.11, p + Vector3.UP * 8.2, 0.07, 5)
	var tip := p + Vector3.UP * 8.7 - _up(out) * 2.2
	g.tube(p + Vector3.UP * 8.15, 0.06, tip, 0.05, 4)
	g = geo("Glow", Vector2(p.x, p.z))
	g.paint(Color(1.0, 0.86, 0.62))
	g.tag = Vector2(0, 3.0)
	for e: Array in [[-0.05, Vector3.DOWN], [0.05, Vector3.UP]]:
		var a := _up(out) * 0.4
		var b := _up(out.orthogonal()) * 0.16
		var m: Vector3 = tip + Vector3.UP * e[0]
		var u := Signs.BLANK
		g.quad(m - a - b, m + a - b, m + a + b, m - a + b, e[1], u, u, u, u)
	_pole(p, 4.0)
	_lamps.append(tip)

func _wires(edge: PackedVector3Array, out: PackedVector2Array, free: PackedByteArray) -> void:
	var before := Vector3.INF
	for i in range(2, edge.size() - 1, 8):
		if not free[i]:
			before = Vector3.INF
			continue
		var p := edge[i] + _up(out[i]) * 0.65
		if _on_road(p):
			before = Vector3.INF
			continue
		var g := geo("Tall", Vector2(p.x, p.z))
		g.tag = Vector2.ZERO
		g.paint(Color(0.47, 0.46, 0.43))
		g.tube(p, 0.15, p + Vector3.UP * 8.0, 0.09, 5)
		var x := _up(out[i]) * 0.8
		g.tube(p + Vector3.UP * 7.5 - x, 0.05, p + Vector3.UP * 7.5 + x, 0.05, 4)
		_pole(p, 4.0)
		if before != Vector3.INF:
			g.paint(Color(0.05, 0.05, 0.05))
			for k: float in [-0.7, 0.7]:
				var a := before + x * k + Vector3.UP * 7.55
				var b := p + x * k + Vector3.UP * 7.55
				var m := (a + b) * 0.5 - Vector3.UP * 0.7
				for q: Array in [[a, m], [m, b]]:
					g.tube(q[0], 0.02, q[1], 0.02, 3)
		before = p

func _gardens(id: int, edge: PackedVector3Array, out: PackedVector2Array, free: PackedByteArray, wide: float) -> void:
	var off := wide + 1.9
	var ok := PackedByteArray()
	var at := PackedVector3Array()
	for i in edge.size():
		var q := Vector2(edge[i].x, edge[i].z) + out[i] * off
		at.append(Vector3(q.x, _land.ground(Vector3(q.x, 0, q.y)), q.y))
		var home := false
		for k: float in [5.0, 9.0, 13.0, 17.0]: # a house with a garden behind it?
			home = home or _homes.get(Vector2i(((q + out[i] * k) / 4.0).floor()), false)
		if home:
			for x: float in [-1.6, 0.0, 1.6]:
				for z: float in [-1.6, 0.0, 1.6]:
					home = home and not _homes.has(Vector2i(((q + Vector2(x, z)) / 4.0).floor()))
		ok.append(int(home and free[i] and _land._side._free(q) and absf(at[i].y - edge[i].y) < 1.2 and not _crossed(q, id, i, 3.0) and _near(q, off - 0.7).is_empty()))
	var no := _rng.randi() % 4
	var high := 1.8
	for i in edge.size() - 1:
		if not (ok[i] and ok[i + 1]) or _crossed(Vector2(at[i].x + at[i + 1].x, at[i].z + at[i + 1].z) * 0.5, id, i, 3.0):
			continue
		no += 1
		if no % 4 == 0 or not ok[i - 1]: # the next garden
			_c = _pick([WALLS[0], WALLS[2], WALLS[2], WALLS[9], BRICKS[1], WALLS[8]]) * _rng.randf_range(0.9, 1.05)
			_no = _rng.randi() % 89 + (BRICK if _c.r - _c.g > 0.2 else 0.0)
			high = _rng.randf_range(1.5, 2.1)
		var a := at[i]
		var b := at[i + 1]
		if no % 4 == 2: # its gate
			_piece_of_wall(a, a.lerp(b, 0.14), out[i], high + 0.35, _c * 1.05, PLAIN)
			_piece_of_wall(a.lerp(b, 0.86), b, out[i], high + 0.35, _c * 1.05, PLAIN)
			_piece_of_wall(a.lerp(b, 0.14), a.lerp(b, 0.86), out[i], high, _pick([Color(0.12, 0.13, 0.14), Color(0.10, 0.24, 0.18), Color(0.38, 0.12, 0.10), Color(0.16, 0.22, 0.34)]), SHEET)
		else:
			_piece_of_wall(a, b, out[i], high, _c, PLAIN)
			if _high and _rng.randf() < 0.14:
				var q := a.lerp(b, _rng.randf_range(0.2, 0.8)) + _up(out[i]) * 0.5
				var bloom: Color = _pick(BLOOMS)
				for k in 3: # hangs over it
					geo("Detail", Vector2(q.x, q.z)).blob(q.lerp(b, 0.22 * k) + Vector3.UP * (high + 0.1 * (k % 2)), _rng.randf_range(0.4, 0.65), 0.8, GREENS[0], GREENS[1].lerp(bloom, 0.75 * (k % 2)), _rng, 6, 3)

func _piece_of_wall(a: Vector3, b: Vector3, out: Vector2, high: float, c: Color, kind: int) -> void: # out: away from the street
	var g: Geo = _land._piece("TOWNWALL", a.x, a.z)
	var in_ := _up(out) * 0.24
	var up_ := Vector3.UP * high
	var low := Vector3.DOWN * 0.5
	var l := a.distance_to(b)
	g.paint(c)
	g.tag = Vector2(kind, _no)
	for q: Array in [[a, b, -in_], [a + in_, b + in_, in_]]:
		g.quad(q[0] + low, q[1] + low, q[1] + up_, q[0] + up_, q[2], Vector2(0, 0), Vector2(l, 0), Vector2(l, high), Vector2(0, high))
	g.tag = Vector2(0, _no)
	g.paint(LEDGE)
	g.quad(a + up_, b + up_, b + in_ + up_, a + in_ + up_, Vector3.UP)

# Traffic lights at the larger crossings. d: see signals() in tools/town_lanes.py. As in the city the post stands at the far right corner.
func crossings(d: PackedFloat32Array) -> void:
	var masts := {}
	var posts := []
	var at := 0
	while at < d.size():
		var right := Vector3(d[at + 2], d[at + 3], d[at + 4])
		var left := Vector3(d[at + 5], d[at + 6], d[at + 7])
		var go := Vector2(d[at + 8], d[at + 9])
		var side := Vector2(-go.y, go.x)
		var g := geo("Detail", Vector2(right.x, right.z)) # the line to stop at
		g.paint(Color(0.70, 0.70, 0.67))
		g.tag = Vector2.ZERO
		var low := Vector3.UP * 0.04
		g.quad(left + low - _up(go) * 0.45, right + low - _up(go) * 0.45, right + low, left + low, Vector3.UP)
		var from := Vector2(right.x, right.z) + side * 1.0
		var on := false # past the edge of the street that crosses?
		var p := from
		for k in 20: # beside the line, or before it, if no corner is found
			if _near(from - go * k, 0.6).is_empty():
				p = from - go * k
				break
		for k in range(2, 60):
			var near := _near(from + go * k, 0.9)
			if near and near[1] < 0.0:
				on = true
			elif on and near.is_empty():
				p = from + go * k
				break
		var reach := snappedf(clampf(1.0 + right.distance_to(left) * 0.5, 2.5, 6.0), 0.5)
		if not masts.has(reach):
			var m := Geo.new()
			Things._mast(m, reach)
			masts[reach] = [m.mesh(), []]
		var foot := Vector3(p.x, _land.ground(Vector3(p.x, 0, p.y)) + 0.1, p.y)
		var xf := Transform3D(Basis(_up(side), Vector3.UP, _up(-go)), foot)
		masts[reach][1].append(xf)
		var places: Array[Vector3] = [Vector3(-reach, 5.75, 0.17), Vector3(0, 3.1, 0.33)]
		if reach > 5.0:
			places.append(Vector3(-reach * 0.5, 5.75, 0.17))
		posts.append([Vector2i(int(d[at]), 0), Vector2(d[at + 1], posts.size() + 1), xf, places]) # Signals takes x for: which of the two has its turn
		_pole(foot, 4.0)
		_lamps.append(foot + Vector3.UP * Things.MAST - _up(side) * 2.0)
		at += 11 + int(d[at + 10])
	_masts = masts
	signals = Signals.new()
	signals.name = "Signals"
	_land.add_child(signals)
	signals.build(_main, posts)

func _shine() -> void: # the light of the lamps on all that lies around them, see city_light.gd
	light = Light.new(_main)
	light.name = "Light"
	light.area = Rect2(_lamps[0].x, _lamps[0].z, 0, 0)
	for p in _lamps:
		light.area = light.area.expand(Vector2(p.x, p.z))
	light.area = light.area.grow(50.0)
	light.step = maxf(2.0, maxf(light.area.size.x, light.area.size.y) / 1000.0)
	for p in _lamps:
		light.add("town", Vector2(p.x, p.z), 20.0, Light.LAMP, p.y)
	_land.add_child(light)
	for mi: MeshInstance3D in _land.find_children("*", "MeshInstance3D", true, false):
		var m := mi.material_override as ShaderMaterial
		if m == _land._front:
			light.shine_on(m, 0.0, "0.0", "mix(UV.y, 20.0, step(0.7, facing.y))") # nothing on the roofs
		elif m and (mi.name.begins_with("Road_") or mi.name.begins_with("Curb_") or mi.name.begins_with("Shoulder_")):
			light.shine_on(m, 0.04 if mi.name.begins_with("Road_") else 0.0, "0.0", "0.0")
	light.shine_on(_land.land.look, 0.0, "0.0", "0.0")

# A round end for a street that leads nowhere. dir: on along it.
func cap(g: Geo, p: Vector3, dir: Vector2, half: float, slope: float) -> void:
	var l := Vector2(-dir.y, dir.x) # its left is where x, z turn from the way on
	g.tag = Vector2(half, 1.0)
	g.paint(Color.WHITE)
	for k in range(0, 8, 2):
		var c := [p]
		for e in 3:
			var a := PI * (k + e) / 8.0
			var side := cos(a) * half
			c.append(p + _up(l * side + dir * sin(a) * half) + Vector3.UP * -slope * side)
		g.quad(c[0], c[1], c[2], c[3], Vector3.UP)

# ---------------- All of it ----------------
func paving() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Gfx._shader("town paving", PAVING)
	m.set_shader_parameter("detail", Gfx._detail)
	return m

func finish() -> void:
	letters = signs.material()
	_mats = [letters]
	var tone := painted()
	var how := {"Detail": [tone, 190.0], "Wall": [_land._front, 230.0], "Sign": [letters, 260.0], "Tall": [tone, 330.0], "Glow": [letters, 700.0]}
	for key: Array in _geo:
		var mi := MeshInstance3D.new()
		mi.name = "%s %s" % key
		mi.mesh = _geo[key].mesh()
		mi.material_override = how[key[0]][0]
		mi.visibility_range_end = how[key[0]][1] + _part.get(key[0], CHUNK) * 0.5
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		Gfx.rest()
	_geo.clear()
	for reach: float in _masts:
		for xf: Transform3D in _masts[reach][1]:
			var mi := MeshInstance3D.new()
			mi.name = "Mast"
			mi.mesh = _masts[reach][0]
			mi.material_override = tone
			mi.transform = xf
			mi.visibility_range_end = 330.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
	if _lamps:
		_shine()
	for key: Vector2i in _poles:
		add_child(_poles[key])
	_poles.clear()
	_cells.clear()
	_homes.clear()
