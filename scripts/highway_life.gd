extends "res://scripts/roadside.gd"
# What stands along the highway and round the city: the avenue, power line, farms and boards of the northern road's highway, a
# petrol station, and on the city's edge houses with gardens, orchards and farms, so that the streets do not begin in empty
# grass. The rails and the outer houses keep the car away from it all; solid is only what stands on the station's forecourt.

const Data := preload("res://scripts/valley_data.gd")
const Route := preload("res://scripts/route.gd")
const Stops := preload("res://scripts/north_stops.gd")
const STEP := 5.0 # m between the road's points here
const BRAND := ["FALCON FUEL", Color(0.03, 0.09, 0.30), "FALCON MART", "PETROL  500 m", "HIGHWAY TEA"]
const EDGE := 26.0 # m from the city's outer street to where its last houses end

var _city: Node3D
var _tree: ArrayMesh
var _small: ArrayMesh # a tree of the orchards

func build(of: Node) -> void:
	_city = of.city
	var l = _city.links[0]
	var route := Route.new()
	route.name = "Highway"
	route._main = of
	add_child(route)
	for i in int(l.length / STEP) + 1:
		var s := i * STEP
		var f: Vector2 = _city.dir_at(l, s)
		route.add(_city.point(l, s, 0.0), Vector2(f.y, -f.x), [_city._rail_off(l, s) + _city._bay(l, s, 1.0), _city._rail_off(l, s) + _city._bay(l, s, -1.0)] as Array[float])
	begin(route, 44, Data.AT, Data.SIZE, Data.CELL)
	_tree = _broadleaf(_rng)
	_small = _baked([[_pole(0.14, 0.09, 2.0, 4), _at(0, 0.8, 0), WOOD], [of._ball(1.5, 5, 3), _at(0, 2.7, 0).scaled_local(Vector3(1, 0.85, 1)), Color(0.045, 0.10, 0.022)], [of._ball(1.0, 4, 2), _at(0.5, 3.5, 0.3), Color(0.07, 0.135, 0.03)]])
	_mark(l)
	var from := int(_city.along(l, Vector2(_city.TUNNEL_X, l.bore.y)).x / STEP) # where the tunnel ends
	var to := route.at.size() - 1
	_station(int(_city.PUMPS / STEP))
	_power_line(from + 7, to - 14, 1.0, 9)
	_avenue(from + 7, to - 24, 4, Vector2(1.0, 2.5), [GOLD, GOLD, Color(0.80, 0.62, 0.10)] as Array[Color]) # poplars
	_many(_stack(), _places(from + 20, to - 20, 34.0, 120.0, 4.0, 7, 70.0), 600.0)
	for t in _places(from + 20, to - 20, 34.0, 110.0, 9.0, 4, 170.0):
		_one(_mud(Color(0.40, 0.27, 0.17), true), t, 900.0)
	for t in _places(18, 60, 24.0, 90.0, 6.0, 2, 60.0): # and two houses before the tunnel
		_one(_house(false, 1), t.translated_local(Vector3(0, 0.5, 0)), 900.0)
	_groves(18, 68, 18.0, 6, 20.0, 60.0, Vector2(1.8, 1.8), [GREEN1, GOLD, GREEN2] as Array[Color])
	_groves(from + 6, to - 6, 34.0, 6, 26.0, 80.0, Vector2(1.8, 1.8), [GREEN1, GREEN2, GOLD] as Array[Color])
	_plants(18, 68, 0.6)
	_plants(from + 6, to - 6, 0.15)
	_edge()
	_woods()

func _mark(l) -> void:
	for i in land.at.size():
		if not _city.in_tunnel(land.at[i]):
			_block(_flat(land.at[i]), 14.5)
			for v in range(12, int(_city._bay(l, i * STEP, -1.0)) + 12, 4):
				_block(_flat(land.on(i, -v)), 10.0)
	for z: float in [l.bore.x, l.bore.y]:
		_block(Vector2(_city.TUNNEL_X, z), 34.0)
	var hill: Node3D = main.mountain
	for i in range(0, hill.first, 3):
		_block(_flat(hill.pts[i]), 14.0)
	_block_box(_city.RECT.grow(EDGE))
	_block_box(_city.NORTH_BORE.grow(8.0)) # a house's foundations would come through the roof

func _station(i: int) -> void:
	var stops := Stops.new()
	stops.name = "Station"
	add_child(stops)
	stops.begin(land, self)
	var half: float = _city.HWAY
	stops.station(BRAND, 0, func(u: float, v: float) -> Transform3D:
		var k := i + u / STEP
		var here := func(off: float) -> Vector3: return land.on(floori(k), -half - off).lerp(land.on(floori(k) + 1, -half - off), k - floorf(k))
		return _facing(here.call(v), here.call(v - 5.0)))
	_board(i - 100, -1.0, BRAND[3], BRAND[1])
	for b: Array in [[i - 62, 1.0, "LARK TEA\nSTRONG SINCE MORNING", Color(0.42, 0.05, 0.03)], [i + 44, -1.0, "FALCON PASS\nSNOW IN SUMMER", Color(0.03, 0.14, 0.36)]]:
		stops.hoarding(_facing(_on(_flat(land.point(b[0], b[1] * 15.0))), land.on(b[0] - 9, 0.0)), b[2], b[3])
		_block(_flat(land.point(b[0], b[1] * 15.0)), 8.0)

func _plants(from: int, to: int, pines: float) -> void:
	var fine: float = 1.0 if Gfx.high() else 0.5
	var green := _greens()
	var mesh := {pine = _pine(1.0, 1.0, false), pine2 = _pine(1.25, 0.85, false), tree = _tree, rock = _stone(2, Color(0.36, 0.34, 0.31), Color(0.16, 0.22, 0.06)), bush = green.bush, fern = green.fern, flowers = green.flowers[1], flowers2 = green.flowers[0]}
	# [how many every 200 m, from, to m beyond the rail, sizes, reach, throws a shadow]
	var how := {pine = [70 * pines, 10.0, 150.0, 0.7, 1.35, 640.0, true], pine2 = [40 * pines, 10.0, 150.0, 0.7, 1.3, 640.0, true], tree = [7 * (1.0 - pines), 16.0, 170.0, 0.7, 1.3, 620.0, true],
		rock = [7, 9.0, 80.0, 0.4, 1.3, 420.0, false], bush = [24, 7.8, 50.0, 0.7, 1.3, 220.0, false], fern = [16, 7.6, 30.0, 0.7, 1.4, 150.0, false], flowers = [22, 7.6, 34.0, 0.8, 1.5, 150.0, false], flowers2 = [22, 7.6, 34.0, 0.8, 1.5, 150.0, false]}
	for a in range(from, to, 40):
		for nm: String in how:
			var h: Array = how[nm]
			var at: Array[Transform3D] = []
			var tint: Array[Color] = []
			for k in int(h[0] * fine):
				var q := _flat(land.point(_rng.randi_range(a, mini(a + 40, to)), lerpf(h[1], h[2], pow(_rng.randf(), 1.5)) * (1.0 if _rng.randf() < 0.5 else -1.0)))
				var steep := _steep(q)
				if not _free(q, 0 if h[6] else 1) or steep > 0.9:
					continue
				at.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(h[3], h[4])), _on(q, -0.15 - steep * 0.6)))
				tint.append(Color.WHITE * _rng.randf_range(0.78, 1.18))
			_many(mesh[nm], at, h[5], tint, h[6])

# ---------------- The city's edge ----------------
func _villa(k: int) -> ArrayMesh: # a small house in its garden, gate to +z
	var wall: Color = [Color(0.55, 0.47, 0.34), Color(0.40, 0.50, 0.46), Color(0.56, 0.36, 0.27), Color(0.58, 0.56, 0.50)][k]
	var frame: Color = [Color(0.05, 0.20, 0.22), Color(0.30, 0.10, 0.05), Color(0.10, 0.24, 0.10), Color(0.08, 0.14, 0.30)][k]
	var two := k % 2 == 1 # storeys
	var parts := [[_box(8.4, 7.0, 7.0), _at(0, 0.2, -2.5), wall], [_box(8.9, 0.3, 7.5), _at(0, 3.8, -2.5), wall * 0.7], [_box(1.1, 2.1, 0.12), _at(-0.8, 1.2, 1.02), frame], [_box(3.4, 0.14, 1.8), _at(-0.8, 2.7, 1.7), wall * 0.8],
		[_box(0.16, 2.7, 0.16), _at(-2.3, 1.3, 2.4), wall * 0.8], [_box(0.16, 2.7, 0.16), _at(0.7, 1.3, 2.4), wall * 0.8], [_pole(0.55, 0.55, 1.1, 8), _at(2.8, 7.3 if two else 4.4, -4.2), Color(0.03, 0.10, 0.26)]]
	if two:
		parts.append([_box(6.0, 3.0, 5.0), _at(1.0, 5.3, -3.3), wall * 1.08])
		parts.append([_box(6.4, 0.25, 5.4), _at(1.0, 6.8, -3.3), wall * 0.7])
		parts.append([_box(1.2, 1.2, 0.1), _at(0.0, 5.3, -0.78), frame])
		parts.append([_box(1.2, 1.2, 0.1), _at(2.4, 5.3, -0.78), frame])
	for x: float in [2.4, -3.2]:
		parts.append([_box(1.2, 1.2, 0.12), _at(x, 1.9, 1.02), frame])
	for e: float in [-1.0, 1.0]: # its wall, open at the gate
		parts.append([_box(0.25, 3.4, 18.0), _at(e * 8.0, -0.6, 0.5), wall * 0.85])
		parts.append([_box(6.4, 3.4, 0.25), _at(e * 4.8, -0.6, 9.5), wall * 0.85])
		parts.append([_box(0.6, 3.8, 0.6), _at(e * 1.6, -0.5, 9.5), wall * 1.1])
	for j in 3: # vegetable beds
		parts.append([_box(5.0, 1.6, 0.8), _at(4.6, -0.55, 3.6 + j * 1.7), [Color(0.05, 0.13, 0.02), Color(0.10, 0.15, 0.03), Color(0.03, 0.09, 0.03)][j]])
	parts.append([_box(7.4, 0.9, 0.7), _at(-4.0, 0.45, 8.6), Color(0.03, 0.075, 0.02)]) # hedge
	return _baked(parts)

func _edge() -> void:
	var villas := [_villa(0), _villa(1), _villa(2), _villa(3)]
	var lots := {} # mesh -> cell -> [places, tints]
	var blossom := {} # cell -> places
	var put := func(mesh: Mesh, t: Transform3D) -> void:
		var c := Vector2i((_flat(t.origin) / (200.0 if mesh == _small else 320.0)).floor())
		if not lots.has(mesh):
			lots[mesh] = {}
		if not lots[mesh].has(c):
			lots[mesh][c] = [[] as Array[Transform3D], [] as Array[Color]]
		lots[mesh][c][0].append(t)
		lots[mesh][c][1].append(Color.WHITE * _rng.randf_range(0.8, 1.15))
	var bloom := func(p: Vector3) -> void:
		var c := Vector2i((_flat(p) / 150.0).floor())
		if not blossom.has(c):
			blossom[c] = [] as Array[Transform3D]
		if Gfx.high() or _rng.randf() < 0.5:
			blossom[c].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(1.0, 1.5)), _on(_flat(p), -0.1)))
	var plot := func(q: Vector2, face: Vector2, kind: int) -> void: # 0: house, 1: orchard, 2: farm
		for x: float in [-9.0, 0.0, 9.0]:
			for z: float in [-9.0, 0.0, 9.0]:
				if not _free(q + Vector2(x, z)):
					return
		if _steep(q, 9.0) > 0.16:
			return
		var t := _facing(_on(q), Vector3(q.x + face.x, 0, q.y + face.y))
		_block(q, 12.0)
		if kind == 1:
			for x in 4:
				for z in 4:
					var p := _flat(t * Vector3(-9.0 + x * 6.0, 0, -9.0 + z * 6.0))
					put.call(_small, Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.8, 1.15)), _on(p, -0.1)))
		elif kind == 2:
			put.call(villas[2], t)
			put.call(_stack_, _facing(_on(_flat(t * Vector3(12.0, 0, -6.0))), t.origin))
		else:
			put.call(villas[_rng.randi() % 4], t)
			put.call(_small, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * _rng.randf_range(0.7, 1.0)), t * Vector3(-4.7, -0.1, -7.5)))
			bloom.call(t * Vector3(-5.3, -0.1, 5.3))
			bloom.call(t * Vector3(11.0, -0.1, 7.0))
	_stack_ = _stack()
	var r: Rect2 = _city.RECT
	for row in 4: # further out ever fewer houses, more trees and fields
		var out: float = [40.0, 66.0, 96.0, 140.0][row]
		var box := r.grow(out)
		var round_ := 2.0 * (box.size.x + box.size.y)
		var d := 0.0
		while d < round_:
			var p := box.position
			var face := Vector2(0, 1)
			var rest := d
			for side: Array in [[Vector2(1, 0), box.size.x], [Vector2(0, 1), box.size.y], [Vector2(-1, 0), box.size.x], [Vector2(0, -1), box.size.y]]:
				if rest < side[1]:
					p += side[0] * rest
					face = Vector2(-side[0].y, side[0].x)
					break
				rest -= side[1]
				p += side[0] * side[1]
			d += _rng.randf_range(20.0, 27.0) * [1.0, 1.2, 1.8, 2.6][row]
			var kind := 0 if _rng.randf() < [0.78, 0.5, 0.25, 0.1][row] else 1 if _rng.randf() < 0.75 else 2
			plot.call(p + Vector2(_rng.randf_range(-4, 4), _rng.randf_range(-6, 6)), face if row else -face if _rng.randf() < 0.5 else face, kind)
	for k in 70: # hamlets and orchards on the plain between the city and the exit of FALCON PASS
		var hub: Vector2 = [Vector2(-420, -2680), Vector2(-170, -2360), Vector2(110, -2620), Vector2(-620, -2860)][k % 4]
		plot.call(hub + Vector2.from_angle(_rng.randf() * TAU) * 95.0 * sqrt(_rng.randf()), Vector2.from_angle(_rng.randi() % 4 * PI / 2 + 0.3), 0 if k % 5 < 2 else 1 if k % 5 < 4 else 2)
	for mesh: Mesh in lots:
		for c: Vector2i in lots[mesh]:
			_many(mesh, lots[mesh][c][0], 340.0 if mesh == _small else 900.0, lots[mesh][c][1], mesh != _small)

	for c: Vector2i in blossom:
		if blossom[c]:
			_fantasy.grove(blossom[c], [PINK, VIOLET, PINK, Color(0.80, 0.55, 0.62)] as Array[Color], false, 0.0, 520.0)

var _stack_: ArrayMesh

# Woods on the hills round the city that no plant beside the road reaches: simple trees, seen from far.
func _woods() -> void:
	var nz := FastNoiseLite.new()
	nz.seed = 3
	nz.frequency = 0.004
	var far := _baked([[_pole(2.3, 0.0, 4.6, 5), _at(0, 3.4, 0), Color(0.026, 0.062, 0.026)], [_pole(1.6, 0.0, 4.4, 5), _at(0, 6.4, 0), Color(0.040, 0.084, 0.030)]])
	var cells := {}
	for k in 7000 if Gfx.high() else 3000:
		var q := Vector2(_rng.randf_range(-1330.0, 1330.0), _rng.randf_range(-4440.0, -1980.0))
		if nz.get_noise_2dv(q) < 0.04 or _city.RECT.grow(110.0).has_point(q) or not _free(q) or main.mountain.close(q):
			continue
		var at := _on(q, -0.4)
		if at.y > 185.0 or _steep(q) > 0.8 or absf(_city.along(_city.links[0], q).y) < 120.0:
			continue
		var c := Vector2i((q / 480.0).floor())
		if not cells.has(c):
			cells[c] = [[] as Array[Transform3D], [] as Array[Color]]
		cells[c][0].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.9, 1.7)), at))
		cells[c][1].append(Color.WHITE * _rng.randf_range(0.75, 1.2))
	for c: Vector2i in cells:
		_many(far, cells[c][0], 1300.0, cells[c][1], false)
