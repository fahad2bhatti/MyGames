extends "res://scripts/roadside.gd"
# What stands along the road over FALCON PASS and on the hills round it, like the northern mountains one above the other: green
# pines, ferns and a waterfall low down, bare boulders and scree in the middle, snow on trees and stones near the top, a frozen
# fall and flags at the pass and on the peak. Nothing here is solid: rails and rock walls hold the car.

const Data := preload("res://scripts/valley_data.gd")
const Route := preload("res://scripts/route.gd")
const North := preload("res://scripts/north_life.gd") # its water
const WOODS := 215.0 # m: above this height the pines thin out
const WHITE := 330.0 # ...and carry snow, and there is snow on the stones

var _hill: Node3D

func build(hill: Node3D) -> void:
	_hill = hill
	var route := Route.new()
	route.name = "Pass"
	route._main = hill._main
	add_child(route)
	for i in hill.first:
		var s: float = minf(i * hill.STEP, hill.length)
		route.add(hill.pts[i], hill.left[i], [hill._rail(s, 0), hill._rail(s, 1)] as Array[float])
	begin(route, 8, Data.AT, Data.SIZE, Data.CELL)
	var fine: float = 1.0 if Gfx.high() else 0.5
	var bare := [_stone(3, Color(0.36, 0.32, 0.27), Color(0.42, 0.37, 0.31)), _stone(4, Color(0.31, 0.28, 0.25), Color(0.40, 0.35, 0.29))]
	var icy := [_stone(6, Color(0.30, 0.30, 0.32), Color(0.76, 0.81, 0.88)), _stone(7, Color(0.26, 0.27, 0.29), Color(0.78, 0.83, 0.89))]
	for from in range(12, hill.first - 40, 40): # red below, fewer above, bare near the top
		var y: float = hill.pts[from].y
		var shape := Vector2(1.7, 1.6)
		if y < 165.0:
			_groves(from, from + 40, 20.0, 6, 19.0, 40.0, shape, [ORANGE, RED, GOLD, ORANGE] as Array[Color])
		elif y < WOODS + 35.0:
			_groves(from, from + 40, 36.0, 4, 19.0, 38.0, shape, [ORANGE, RED, DRY] as Array[Color])
		elif y > WHITE - 40.0:
			_groves(from, from + 40, 32.0, 4, 19.0, 34.0, Vector2(1.9, 1.8), [Color.WHITE] as Array[Color], true, 0.95 * smoothstep(WHITE - 60.0, WHITE, y))
	_slopes(fine, bare, icy)
	_crags(bare, icy)
	_verges(fine)
	_fall(140.0, 290.0, 4.6, false, bare[1])
	_fall(345.0, 425.0, 3.6, true, icy[0])
	var top: int = hill.Data.TOP
	for j: int in [-22, -14, 16, 24]: # flags across the road at the pass, and before the peak
		_line_of_flags(hill.point((top + j) * hill.STEP, 0.0), hill.left[top + j], hill._rail((top + j) * hill.STEP, 0) + 0.8, hill._rail((top + j) * hill.STEP, 1) + 0.8)
	for d: float in [30.0, 48.0]:
		_line_of_flags(hill.point(hill.peak_s - d, 0.0), hill._left_at(hill.peak_s - d), hill._rail(hill.peak_s - d, 0) + 1.0, hill._rail(hill.peak_s - d, 1) + 1.0)

func _beside(q: Vector2) -> float: # m from the rail of the pass's road or trail
	var w: Vector3 = _hill._find(Vector3(q.x, 0, q.y))
	return INF if w.x < 0.0 else absf(w.z) - _hill._rail(w.y, 0 if w.z > 0.0 else 1)

func _free(q: Vector2, how := 0) -> bool: # off the walls beside the road, and on this mountain
	return super(q, how) and _hill.AREA.has_point(q) and _beside(q) > 11.0 and main.city.along(main.city.links[0], q).y > 34.0 - 1000.0 * float(q.x < -20.0)

func _line_of_flags(mid: Vector3, l: Vector2, a: float, b: float) -> void:
	var ends: Array[Vector3] = [mid + Vector3(l.x, 0, l.y) * a, mid - Vector3(l.x, 0, l.y) * b]
	for p in ends:
		_one(_baked([[_pole(0.12, 0.07, 10.0, 6), _at(0, 3.4, 0), Color(0.62, 0.60, 0.55)]]), Transform3D(Basis.IDENTITY, p), 500.0)
	_flags(ends[0] + Vector3.UP * 8.2, ends[1] + Vector3.UP * 8.2, 1.4)

func _slopes(fine: float, bare: Array, icy: Array) -> void: # trees and boulders on the hills
	var nz := FastNoiseLite.new()
	nz.seed = 4
	nz.frequency = 0.009
	var pines := [_pine(1.0, 1.0, false), _pine(1.25, 0.85, false), _pine(0.8, 1.2, false)]
	var white := [_pine(1.0, 1.0, true), _pine(1.25, 0.9, true)]
	var area: Rect2 = _hill.AREA
	var hw = main.city.links[0]
	for cz in ceili(area.size.y / 200.0):
		for cx in ceili(area.size.x / 200.0):
			var lots := {} # mesh -> [places, tints]
			for k in int(125 * fine):
				var q := area.position + Vector2(cx + _rng.randf(), cz + _rng.randf()) * 200.0
				if not area.has_point(q) or q.x > -20.0 and main.city.along(hw, q).y < 34.0:
					continue
				var beside := _beside(q)
				if beside < 4.0 or not super._free(q): # in a grove
					continue
				var y: float = _hill.ground(q, beside < 11.0)
				var steep := Vector2(_hill.ground(q + Vector2(3, 0), beside < 11.0) - y, _hill.ground(q + Vector2(0, 3), beside < 11.0) - y).length() / 3.0
				var tree := k % 5 < 3
				var mesh: Mesh
				var big := _rng.randf_range(0.75, 1.3)
				var sink := 0.4 + steep
				if tree:
					if steep > 1.0 or nz.get_noise_2dv(q) < -0.16 + 0.55 * smoothstep(WOODS - 30.0, WOODS + 60.0, y) + 0.3 * smoothstep(400.0, 470.0, y):
						continue
					mesh = white[(cx + cz) % 2] if y > WHITE else pines[(cx + cz * 2) % 3]
				else:
					if y < WOODS - 40.0 and k % 5 == 4 or steep > 1.3:
						continue
					mesh = (icy if y > WHITE else bare)[(cx + cz) % 2]
					big *= big * (1.9 if k % 25 == 4 else 1.0)
					sink = 0.1 + 0.4 * steep * big
				if not lots.has(mesh):
					lots[mesh] = [[] as Array[Transform3D], [] as Array[Color]]
				lots[mesh][0].append(Transform3D(Basis.from_euler(Vector3(0.0 if tree else _rng.randf_range(-0.35, 0.35), _rng.randf() * TAU, 0)).scaled(Vector3.ONE * big), Vector3(q.x, y - sink, q.y)))
				lots[mesh][1].append(Color.WHITE * _rng.randf_range(0.78, 1.18))
			for mesh: Mesh in lots:
				var tall := mesh.get_aabb().size.y > 4.0
				_many(mesh, lots[mesh][0], 580.0 if tall else 400.0, lots[mesh][1], tall)

# The rock walls beside the road and the trail get blocks along their crest, and below them lies what fell off.
func _crags(bare: Array, icy: Array) -> void:
	for line in 2:
		var rows: PackedFloat32Array = _hill._rows[line]
		for from in range(0, rows.size(), 60):
			var at := [[] as Array[Transform3D], [] as Array[Transform3D]] # blocks on the wall, stones at its foot
			for r in range(from, mini(from + 60, rows.size())):
				for side in 2:
					var kind: int = _hill._kind[line][side][r]
					var sg := 1.0 - 2.0 * side
					var o: float = _hill._rail(rows[r], side)
					if kind == _hill.BANK and _rng.randf() < 0.3:
						at[1].append(_lump(_hill.point(rows[r], (o + _rng.randf_range(0.65, 1.0)) * sg) + Vector3.UP * 0.3, _rng.randf_range(0.12, 0.4)))
					if kind != _hill.ROCK or _hill._end(rows[r]) < 30.0:
						continue
					var tall: float = _hill._side(rows[r], (o + 1.6) * sg).y - _hill.point(rows[r], (o + 0.5) * sg).y
					if _rng.randf() < 0.55:
						at[1].append(_lump(_hill.point(rows[r], (o + _rng.randf_range(0.25, 0.7)) * sg) + Vector3.DOWN * 0.15, _rng.randf_range(0.12, 0.42)))
					if tall > 2.0 and _rng.randf() < 0.6: # on the crest, to break its straight line
						var size := minf(_rng.randf_range(0.8, 2.2), tall * 0.4)
						at[0].append(_lump(_hill._side(rows[r], (o + 1.5 + size) * sg) + Vector3.DOWN * 0.25 * size, size))
			var high: bool = _hill.point(rows[from], 0.0).y > WHITE - 10.0
			_many((icy if high else bare)[from / 60 % 2], at[0], 430.0, [], false)
			_many((icy if high else bare)[0], at[1], 200.0, [], false)

func _lump(p: Vector3, size: float) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf() * TAU, _rng.randf_range(-0.3, 0.3))).scaled(Vector3(size, size * _rng.randf_range(0.8, 1.3), size)), p)

func _verges(fine: float) -> void: # what grows low, near the road
	var green := _greens()
	for from in range(20, land.at.size() - 20, 70):
		var y: float = land.at[from].y
		if y > WHITE - 20.0:
			continue
		var low := y < WOODS - 10.0
		var lots := {}
		for k in int((64 if low else 34) * fine):
			var mesh: Mesh = [green.fern, green.bush, green.flowers[0], green.fern][k % 4] if low else green.thorn if k % 3 else green.flowers[1]
			var side := 1.0 if _rng.randf() < 0.5 else -1.0
			var i := _rng.randi_range(from, from + 70)
			var o := 9.5 + 26.0 * pow(_rng.randf(), 1.5)
			var q := _flat(land.point(i, side * o))
			if _beside(q) < 2.0:
				continue
			var steep := _steep(q)
			if steep > 0.9:
				continue
			if not lots.has(mesh):
				lots[mesh] = [] as Array[Transform3D]
			lots[mesh].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.7, 1.4)), Vector3(q.x, _hill.ground(q, o < 17.0) - 0.1 - steep * 0.5, q.y)))
		for mesh: Mesh in lots:
			_many(mesh, lots[mesh], 170.0, [], false)

# A stream that comes down the hill and over the highest rock wall between two heights of the road.
func _fall(low: float, high: float, wide: float, ice: bool, rock: ArrayMesh) -> void:
	var best := [0.0]
	for r in range(40, _hill._rows[0].size() - 40):
		var s: float = _hill._rows[0][r]
		var y: float = _hill.point(s, 0.0).y
		if y < low or y > high:
			continue
		for side in 2:
			var ok := true
			for k in range(-3, 4):
				ok = ok and _hill._kind[0][side][r + k] == _hill.ROCK and absf(_hill.bend[int(s / _hill.STEP) + k]) < 0.02
			if not ok:
				continue
			var sg := 1.0 - 2.0 * side
			var o: float = _hill._rail(s, side)
			var wall: float = _hill._side(s, (o + 1.6) * sg).y - y
			var hang: float = _hill._side(s, (o + 34.0) * sg).y - y - wall
			var other: float = _hill._side(s, (o + 58.0) * sg).y - y - wall - hang # it comes from above, not over another bend
			if hang > 5.0 and other > 0.0 and wall + minf(hang, 14.0) * 0.4 > best[0]:
				best = [wall + minf(hang, 14.0) * 0.4, s, side]
	if best.size() < 3:
		return
	var s: float = best[1]
	var side: int = best[2]
	var sg := 1.0 - 2.0 * side
	var o: float = _hill._rail(s, side)
	var here := func(along: float, k: int) -> Vector3: # k: 0 in the ditch, 1 half way up the wall, 2 its top, then up the hill
		var at: float = s + along
		if k < 2:
			var foot: Vector3 = _hill.point(at, (o + [0.25, 0.65][k]) * sg)
			foot.y = lerpf(foot.y - 0.5, _hill._side(at, (o + 1.6) * sg).y, [0.0, 0.55][k])
			return foot
		var p: Vector3 = _hill._side(at, (o + [1.1, 5.4, 10.7, 16.0, 24.0, 34.0, 46.0][k - 2]) * sg)
		return p + Vector3.UP * (0.35 if k < 5 else 0.5)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var down := 0.0
	for k in range(8, 0, -1):
		var long: float = here.call(0.0, k).distance_to(here.call(0.0, k - 1))
		for c in 6:
			for j: Array in [[c, k, 0.0], [c + 1, k, 0.0], [c + 1, k - 1, long], [c, k, 0.0], [c + 1, k - 1, long], [c, k - 1, long]]:
				var u: float = j[0] / 6.0
				var half := wide * lerpf(0.62, 0.3, j[1] / 8.0) * (1.0 + 0.15 * sin(j[1] * 2.1))
				st.set_uv(Vector2(u, down + j[2]))
				st.add_vertex(here.call((u * 2.0 - 1.0) * half + 0.9 * sin(j[1] * 1.3), j[1]) + Vector3.UP * 0.25 * sin(u * PI))
		down += long
	st.generate_normals()
	var water := _shader("north fall", North.FALL)
	water.set_shader_parameter("ice", float(ice))
	st.set_material(water)
	var sheet := _one(st.commit(), Transform3D.IDENTITY, 900.0)
	sheet.name = "Fall"
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rocks: Array[Transform3D] = []
	for k in 40: # the rock it comes out of
		var e := 1.0 if k % 2 else -1.0
		var j := _rng.randi_range(1, 7)
		var size := _rng.randf_range(0.6, 1.5)
		var p: Vector3 = here.call(e * (wide * 0.62 + size * _rng.randf_range(0.5, 1.6)), j).lerp(here.call(e * (wide * 0.62 + size), j + 1), _rng.randf())
		if j < 2:
			var l: Vector2 = _hill._left_at(s) * sg * size
			p += Vector3(l.x, 0, l.y)
		rocks.append(_lump(p + Vector3.DOWN * 0.2 * size, size))
	_many(rock, rocks, 700.0)
	if ice:
		return
	var quad := QuadMesh.new()
	quad.material = _shader("north mist", North.MIST)
	var mist: Array[Transform3D] = []
	for k in 6:
		mist.append(Transform3D(Basis.IDENTITY.scaled(Vector3(6, 4.5, 1) * _rng.randf_range(0.7, 1.3)), here.call(_rng.randf_range(-3.0, 3.0), 0) + Vector3.UP * _rng.randf_range(0.5, 3.5)))
	_many(quad, mist, 350.0, [], false)
