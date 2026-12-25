extends "res://scripts/roadside.gd"
# What stands beside the ring road, with the plants, houses, power lines and boards of the northern road. Every stretch of
# Valley.STRETCHES has a character of its own:
#   FARM     fields, an avenue of broadleaf trees, a power line, mud farms with a well, haystacks
#   VILLAGE  the same with stone houses and smoke round the old village, and orchards
#   MEADOW   flowers, bushes, single trees, goats
#   PINE     a dark wood with ferns, logs and mossy rocks
#   FOOT     below the mountains: boulders and thin pines, a stream
#   LAKE     reeds and boulders on the shore, a landing stage with boats, tea with a view of the water
# The rails keep the car away from all of it, so nothing here is solid.

const Data := preload("res://scripts/valley_data.gd")
const Valley := preload("res://scripts/valley.gd")
const PIECE := 30 # samples of the road (180 m) per group of plants
const GREEN := Color(0.04, 0.24, 0.13)
# per stretch, for every 180 m: [trees, share of them that are pines, how far they stand, rocks, bushes, ferns, flowers, logs]
const PLANTS := {
	Valley.FARM: [16, 0.15, 150.0, 5, 16, 10, 34, 0], Valley.VILLAGE: [34, 0.1, 130.0, 5, 24, 14, 34, 0], Valley.MEADOW: [22, 0.3, 160.0, 16, 26, 26, 70, 1],
	Valley.PINE: [330, 1.0, 130.0, 20, 14, 70, 14, 8], Valley.FOOT: [70, 0.92, 150.0, 58, 20, 34, 16, 3], Valley.LAKE: [38, 0.6, 120.0, 26, 22, 44, 26, 2]}

const GROVES := {Valley.FARM: 16.0, Valley.VILLAGE: 16.0, Valley.MEADOW: 9.0, Valley.PINE: 15.0, Valley.FOOT: 16.0, Valley.LAKE: 10.0} # samples from one group of fantasy trees to the next

var _n: int
var _tree: ArrayMesh
var _green: Dictionary
var _lantern: OmniLight3D

func build(of: Node3D) -> void:
	begin(of, 21, Data.AT, Data.SIZE, Data.CELL)
	_n = main._trk.size()
	_tree = _broadleaf(_rng)
	_green = _greens()
	_mark()
	_lake()
	_culverts()
	_boards()
	_groves(455, 483, 5.0, 5, 16.0, 34.0, Vector2(1.8, 1.8), [PINK, GOLD, PINK, GREEN1] as Array[Color])
	for k in Valley.STRETCHES.size():
		_stretch(Valley.STRETCHES[k][1], Valley.STRETCHES[k][0], Valley.STRETCHES[k + 1][0] if k + 1 < Valley.STRETCHES.size() else _n)
	_plants()
	_woods()
	add_to_group(&"headlights")
	set_headlights(false)

func set_headlights(on: bool) -> void: # called by weather.gd
	_lantern.visible = on

func _mark() -> void:
	for i in _n:
		_block(main._trk[i], 9.6)
		_block(main._trk[i], 13.6, 1)
	var town: MeshInstance3D = main.find_child("Town", true, false)
	var box := town.global_transform * town.get_aabb()
	_block_box(Rect2(box.position.x, box.position.z, box.size.x, box.size.z).grow(5.0))
	var r: Rect2 = Gfx.LAKE.grow(Gfx.LAKE_GROW)
	for z in range(r.position.y, r.end.y, 5):
		for x in range(r.position.x, r.end.x, 5):
			if _on(Vector2(x, z)).y < Gfx.WATER_Y + 0.4:
				_block(Vector2(x, z), 3.0)
	for s: Array in Data.STREAMS:
		for p: Vector3 in s:
			_block(_flat(p), 6.0)
	for l in main.city.links:
		for i in l.pts.size():
			if l.pts[i].y > -1500.0:
				_block(l.pts[i], 24.0 if i * l.step < 40.0 else 15.0 + l.half * 0.4)

func _free(q: Vector2, how := 0) -> bool:
	return super(q, how) and not main.mountain.close(q)

# ---------------- Stretches ----------------
func _stretch(kind: int, from: int, to: int) -> void:
	if kind == Valley.FARM or kind == Valley.VILLAGE:
		_power_line(from + 2, to - 2, -1.0, 7)
		_avenue(from, to, 3, Vector2(1.5, 1.7), [GREEN1, GREEN1, GOLD] as Array[Color])
		_many(_stack(), _places(from + 10, to - 10, 30.0, 110.0, 4.0, 8, 60.0), 600.0)
		for t in _places(from + 12, to - 12, 26.0, 80.0, 9.0, 3 if kind == Valley.FARM else 1, 160.0):
			_one(_mud(Color(0.40, 0.27, 0.17), true), t, 900.0)
	if kind == Valley.VILLAGE or kind == Valley.MEADOW:
		var spots := _places(from + 8, to - 8, 20.0, 90.0, 6.0, 7 if kind == Valley.VILLAGE else 2, 30.0)
		for k in spots.size():
			_one(_house(false, k % 3), spots[k].translated_local(Vector3(0, 0.5, 0)), 900.0)
			if k % 3 == 0:
				_smoke(spots[k] * Vector3(2.2, 6.4, -0.8))
	if kind == Valley.MEADOW or kind == Valley.FOOT:
		_herd(from + 6, to - 6)
	var leaves: Array[Color] = [GREEN1, GREEN2, GREEN1, GOLD, GOLD]
	if kind == Valley.PINE:
		leaves = [GOLD]
	_groves(from + 3, to - 3, GROVES[kind], 7, 18.0, 60.0, Vector2(1.8, 1.8), leaves)

func _herd(from: int, to: int) -> void:
	var coat := [Color(1.1, 1.08, 1.0), Color(0.25, 0.18, 0.13), Color(0.55, 0.36, 0.22)]
	for t in _places(from, to, 12.0, 26.0, 4.0, 1):
		for m in 2:
			var at: Array[Transform3D] = []
			var tint: Array[Color] = []
			for k in 6:
				var q := _flat(t.origin) + Vector2(_rng.randf_range(-8, 8), _rng.randf_range(-8, 8))
				if _free(q, 2) and land.off(q) > 11.0:
					at.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.7, 1.1)), _on(q)))
					tint.append(coat[_rng.randi() % 3])
			_many(_goat(m == 0), at, 260.0, tint)

# ---------------- Water ----------------
# Each stream runs through a pipe under the road: a stone wall round both ends.
func _culverts() -> void:
	var parts := [[_box(7.0, 2.6, 0.7), _at(0, 0.1, 0), STONE], [_box(7.6, 0.3, 1.0), _at(0, 1.5, 0), STONE * 1.25], [_pole(1.0, 1.0, 0.2, 14), _at(0, 0.0, 0.33, Vector3(PI / 2, 0, 0)), Color(0.02, 0.025, 0.03)]]
	for e: float in [-1.0, 1.0]:
		parts.append([_box(0.6, 2.2, 3.4), _at(e * 3.6, -0.3, 1.5, Vector3(0.18, e * 0.45, 0)), STONE * 0.9])
	var wall := _baked(parts)
	for s: Array in Data.STREAMS:
		var off := s.map(func(p: Vector3) -> float: return land.off(_flat(p)))
		for i in s.size() - 1:
			var a: float = off[i]
			var b: float = off[i + 1]
			if (a < 12.0) != (b < 12.0):
				var out: Vector3 = s[i + 1] - s[i] if b > a else s[i] - s[i + 1]
				var j := i if a < b else i + 1
				while j > 1 and j < s.size() - 2 and _on(_flat(s[j])).y > s[j].y + 0.9: # where the water comes out of the bank
					j += 1 if b > a else -1
				_one(wall, _facing(s[j] + Vector3.UP * 0.3, s[j] + Vector3(out.x, 0, out.z)), 420.0)

func _lake() -> void:
	# a landing stage with boats and a tea house, where the road runs along the water
	var best := []
	for i in range(452, 482):
		for side: float in [-1.0, 1.0]:
			for off in range(16, 90, 4):
				var p: Vector3 = land.point(i, side * off)
				if _on(_flat(p)).y < Gfx.WATER_Y - 0.5 and _on(_flat(land.point(i, side * (off - 4)))).y >= Gfx.WATER_Y - 0.5:
					best.append([off, i, side])
					break
	best.sort()
	var foot: Vector3 = land.point(best[0][1], best[0][2] * (best[0][0] - 4))
	var t := _facing(Vector3(foot.x, Gfx.WATER_Y + 0.7, foot.z), land.point(best[0][1], best[0][2] * (best[0][0] + 20)))
	var parts := []
	for k in 28: # +z runs out over the water
		parts.append([_box(2.2, 0.09, 0.5), _at(0.02 * (k % 3), 0, k * 0.56 - 2.0), WOOD * (1.2 + 0.25 * (k % 3))])
	for z: float in [1.0, 5.0, 9.0, 13.0]:
		for e: float in [-1.0, 1.0]:
			parts.append([_pole(0.11, 0.11, 4.0, 6), _at(e * 1.05, -1.4, z), WOOD])
	_one(_baked(parts), t, 500.0).name = "Landing"
	for k in 3:
		var hull: Color = [Color(0.05, 0.22, 0.34), Color(0.42, 0.08, 0.04), Color(0.45, 0.32, 0.06)][k]
		var boat := _baked([[_box(1.3, 0.5, 3.4), _at(0, 0.05, 0), hull], [_roof(1.3, 0.9, 0.5), _at(0, 0.05, 2.15, Vector3(PI / 2, 0, 0)), hull], [_box(1.1, 0.02, 3.1), _at(0, 0.31, 0), WOOD * 0.6], [_box(1.2, 0.07, 0.3), _at(0, 0.36, -0.7), WOOD * 1.5], [_box(1.2, 0.07, 0.3), _at(0, 0.36, 0.7), WOOD * 1.5]])
		_one(boat, t * _at([-2.0, 2.1, -2.2][k], -0.62, [6.0, 8.5, 12.0][k], Vector3(0, 0.12 - 0.1 * k, 0)), 420.0)
	_block(_flat(t.origin), 8.0)
	var side: float = best[0][2]
	var hut := _facing(_on(_flat(land.point(best[0][1] + 5, side * 10.5))), land.point(best[0][1] + 5, 0.0))
	hut.origin.y = maxf(hut.origin.y, land.point(best[0][1] + 5, 0.0).y - 0.3)
	_lantern = _tea_house(hut, "LAKE TEA HOUSE")
	# reeds in the shallows and boulders above them
	var reed := []
	for k in 14:
		var a := k * 2.4
		var at := Vector3(cos(a), 0, sin(a)) * 0.09 * k
		reed.append([at, at + Vector3(cos(a) * 0.3, _rng.randf_range(1.1, 2.0), sin(a) * 0.3), 0.045, Color(0.04, 0.08, 0.02), Color(0.13, 0.17, 0.05)])
	var reeds := _leaves(reed)
	var cells := [{}, {}]
	var r: Rect2 = Gfx.LAKE.grow(40.0)
	for k in 5200:
		var q := Vector2(_rng.randf_range(r.position.x, r.end.x), _rng.randf_range(r.position.y, r.end.y))
		var up := _on(q).y - Gfx.WATER_Y
		var kind := 0 if up > -0.9 and up < 0.15 else 1 if up > -0.4 and up < 0.9 and k % 3 == 0 else -1
		if kind < 0 or land.off(q) < 13.0:
			continue
		var c := Vector2i((q / 220.0).floor())
		if not cells[kind].has(c):
			cells[kind][c] = [] as Array[Transform3D]
		cells[kind][c].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * (_rng.randf_range(0.8, 1.5) if kind == 0 else _rng.randf_range(0.4, 1.7))), _on(q, -0.15)))
	var rock := _stone(4, Color(0.33, 0.32, 0.29), Color(0.30, 0.30, 0.24))
	for kind in 2:
		for c: Vector2i in cells[kind]:
			_many([reeds, rock][kind], cells[kind][c], [380.0, 600.0][kind], [], kind == 1)

# ---------------- Boards ----------------
func _boards() -> void:
	_arrows(4, _n - 4, 2, 0.17)
	for b: Array in [[107, -1.0, "OLD VILLAGE\nDRIVE SLOWLY", GREEN, -6], [203, 1.0, "OLD VILLAGE\nDRIVE SLOWLY", GREEN, 6], [440, -1.0, "FALCON LAKE\nNARROW BRIDGE", Color(0.08, 0.15, 0.27), -6],
			[528, 1.0, "FALCON LAKE\nNARROW BRIDGE", Color(0.08, 0.15, 0.27), 6]]:
		_board(b[0], b[1], b[2], b[3], Color.WHITE, b[4])

# ---------------- Plants ----------------
func _plants() -> void:
	var fine: float = 1.0 if Gfx.high() else 0.5
	var pines := [_pine(1.0, 1.0, false), _pine(1.25, 0.85, false), _pine(0.8, 1.2, false)]
	var moss := [_stone(1, Color(0.33, 0.32, 0.29), Color(0.13, 0.20, 0.05)), _stone(2, Color(0.36, 0.34, 0.31), Color(0.16, 0.22, 0.06))]
	var bare := [_stone(3, Color(0.36, 0.33, 0.29), Color(0.40, 0.37, 0.32)), _stone(5, Color(0.33, 0.30, 0.27), Color(0.38, 0.34, 0.30))]
	var kind := 0
	for from in range(0, _n, PIECE):
		var mid := from + PIECE / 2
		for s: Array in Valley.STRETCHES:
			if mid >= s[0]:
				kind = s[1]
		var how: Array = PLANTS[kind]
		var lots := {} # mesh -> [reach, throws a shadow, places, tints]
		var put := func(mesh: Mesh, count: float, near: float, far: float, bunch: float, sink: float, sizes: Vector2, reach: float, shade: bool, steepest: float) -> void:
			for k in int(count * fine):
				var i := from + _rng.randi() % PIECE
				var side := 1.0 if _rng.randf() < 0.5 else -1.0
				var off := near + (far - near) * pow(_rng.randf(), bunch)
				var q := _flat(land.point(i, side * off))
				var steep := _steep(q)
				if not _free(q, 0 if shade else 1) or steep > steepest or shade and _on(q).y < land.point(i, 0.0).y - 2.0 and off < 45.0 and _rng.randf() < 0.6: # keep the view down into the valley open
					continue
				if not lots.has(mesh):
					lots[mesh] = [reach, shade, [] as Array[Transform3D], [] as Array[Color]]
				lots[mesh][2].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(sizes.x, sizes.y)), _on(q, -sink - steep * sizes.y * 0.5)))
				lots[mesh][3].append(Color.WHITE * _rng.randf_range(0.78, 1.18))
		for k in 3:
			put.call(pines[k], how[0] * how[1] / 3.0, 10.0, how[2], 1.4, 0.3, Vector2(0.7, 1.35), 640.0, true, 0.95)
		put.call(_tree, how[0] * (1.0 - how[1]) * 0.4, 12.0, how[2], 1.2, 0.2, Vector2(0.7, 1.3), 620.0, true, 0.6)
		for k in 2:
			put.call(bare[k] if kind == Valley.FOOT else moss[k], how[3] / 2.0, 9.0, 90.0, 1.5, 0.05, Vector2(0.4, 2.1 if kind == Valley.FOOT else 1.3), 420.0, true, 0.9)
		put.call(_green.bush, how[4], 7.6, 50.0, 1.6, 0.0, Vector2(0.7, 1.3), 220.0, false, 0.8)
		put.call(_green.fern, how[5], 7.4, 34.0, 1.6, 0.12, Vector2(0.7, 1.4), 150.0, false, 0.8)
		for k in 2:
			put.call(_green.flowers[(from / PIECE + k) % 3], how[6] / 2.0, 7.4, 34.0, 1.5, 0.12, Vector2(0.8, 1.5), 150.0, false, 0.8)
		put.call(_green.log, how[7], 10.0, 40.0, 1.4, 0.05, Vector2(0.8, 1.1), 420.0, true, 0.35)
		for mesh: Mesh in lots:
			var tint: Array[Color] = []
			if lots[mesh][1]:
				tint = lots[mesh][3]
			_many(mesh, lots[mesh][2], lots[mesh][0], tint, lots[mesh][1])

# Woods on the hills that no plant beside the road reaches: simple trees, seen from far.
func _woods() -> void:
	var nz := FastNoiseLite.new()
	nz.seed = 9
	nz.frequency = 0.0035
	var far := _baked([[_pole(2.3, 0.0, 4.6, 5), _at(0, 3.4, 0), Color(0.026, 0.062, 0.026)], [_pole(1.6, 0.0, 4.4, 5), _at(0, 6.4, 0), Color(0.040, 0.084, 0.030)]])
	var cells := {}
	for k in 9000 if Gfx.high() else 4000:
		var q := Vector2(_rng.randf_range(-1330.0, 1330.0), _rng.randf_range(-1040.0, 1330.0))
		if nz.get_noise_2dv(q) < 0.06:
			continue
		var at := _on(q, -0.4)
		if at.y > 165.0 or not _free(q) or _steep(q) > 0.8 or land.off(q, 12) < 145.0:
			continue
		var c := Vector2i((q / 400.0).floor())
		if not cells.has(c):
			cells[c] = [[] as Array[Transform3D], [] as Array[Color]]
		cells[c][0].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.9, 1.7)), at))
		cells[c][1].append(Color.WHITE * _rng.randf_range(0.75, 1.2))
	for c: Vector2i in cells:
		_many(far, cells[c][0], 1500.0, cells[c][1], false)
