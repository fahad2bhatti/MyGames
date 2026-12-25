extends "res://scripts/city_walls.gd"
# The buildings of Larkhaven: one builder for each letter in Plan.BLOCKS.

const SHOPS := ["LARKHAVEN BAKERY", "THE TEA ROOM", "CITY PHARMACY", "VALLEY TYRES", "RICE HOUSE", "CLOTH MARKET", "MOBILE CORNER", "SWEET PALACE",
	"SUMMIT TRAVEL", "BRIGHT ELECTRIC", "BOOK CENTRE", "FRUIT SHOP", "MILKSHAKE BAR", "CURRY POINT", "MASTER TAILOR", "SHOE MARKET",
	"GRILL HOUSE", "BREAD OVEN", "CAKE SHOP", "CORNER GROCERY", "FRESH DAIRY", "PHOTO STUDIO", "HARDWARE STORE", "PAINT HOUSE", "SPICE MARKET",
	"TOY SHOP", "WATCH CENTRE", "OPTICS", "BARBER SHOP", "COMPUTER ZONE", "FURNITURE HOUSE", "CARPET PALACE", "CYCLE WORKS", "AUTO PARTS",
	"BATTERY HOUSE", "JUICE CORNER", "ICE CREAM", "DENTAL CLINIC", "MEDICAL STORE", "STATIONERS", "BARBECUE HOUSE", "SOUP HOUSE",
	"SNACK CORNER", "SANDAL STORE", "BRIDAL HOUSE", "JEWELLERS", "PERFUME SHOP", "SPORTS SHOP", "KITE SHOP", "GENERAL STORE", "CROCKERY HOUSE",
	"FLOWER SHOP"]
const OFFICES := ["LARKHAVEN BANK", "SUMMIT TELECOM", "HIGHGATE PLAZA", "BRIGHTWATER HEIGHTS", "HOTEL LARKHAVEN", "VALLEY TRADE CENTRE", "HIGHGATE TOWER",
	"SUMMIT INSURANCE", "LARKHAVEN TIMES", "SILK ROUTE HOTEL", "ROSE CENTRE", "CENTRAL PLAZA"]

func build(main: Node, ground: Dictionary, props: Node3D) -> void: # ground: the materials of the streets
	add_to_group(&"headlights")
	_main = main
	_props = props
	_high = Gfx.high()
	_rng.seed = 23
	_part = {"Detail": 150.0, "Sign": 150.0}
	_walls = body("HouseWalls", &"rail") # a car slides along the fronts instead of stopping dead
	_walls.collision_layer |= LOOSE
	for b in Plan.blocks():
		match b.kind:
			"T": _downtown(b)
			"H": _houses(b)
			"P": _flats(b)
			"M": _mosque(b)
			"E": _school(b)
			"C": _hospital(b)
			"D": _stadium(b)
			"L": _lake(b)
			"N": _fuel(b)
			"G": _garage(b)
			"U": _buses(b)
			"W": _sheds(b)
			_: _bazaar(b)
	_outside()
	var front := ShaderMaterial.new()
	front.shader = Shader.new()
	front.shader.code = FRONT
	front.set_shader_parameter("detail", Gfx._detail)
	front.set_shader_parameter("fine", 1.0 if _high else 0.0)
	letters = signs.material()
	_mats = [front, letters, Cars.material()]
	commit(ground.merged({"Front": [front, 2500.0, true], # as far as FALCON PEAK; from the valley the mountains hide the city
		"Sign": [_mats[1], 380.0, false], "Detail": [painted(), 330.0, _high]}, true))
	_draw_parked(_mats[2])

# ---------------- Bazaar ----------------
# Boards and awnings over the shops along one front; the bays are those of the shader.
func _shops(a: Vector2, b: Vector2, names := SHOPS) -> void:
	var n := maxi(roundi(a.distance_to(b) / 3.8), 1)
	for k in n:
		var p := a.lerp(b, (k + 0.03) / n)
		var q := a.lerp(b, (k + 0.97) / n)
		_sign(p, q, Plan.KERB + 3.02, Plan.KERB + 3.78, _name(names), _pick(BOARDS), 0.2, _rng.randf_range(0.5, 1.1))
		if _rng.randf() < 0.5:
			_awning(p, q, Plan.KERB + 2.98, _pick(CLOTHS))
		shine((p + q) * 0.5 + (b - a).normalized().orthogonal() * 2.0, 7.0, Color(1.0, 0.80, 0.55, 0.5))

func _bazaar(b: Plan.Block) -> void:
	_plots(b, 13.0, Vector2(6.8, 10.5), _shophouse)
	_core(b, 13.0)
	_solid(_lot(b))

func _core(b: Plan.Block, deep: float) -> void: # lower houses behind those along the streets: seen from above only
	var r := b.lot().grow(-deep - 2.5)
	var n := Vector2i((r.size / 15.0).floor())
	var cell := r.size / Vector2(n)
	for k in n.x * n.y:
		var q := Rect2(r.position + cell * Vector2(k % n.x, k / n.x), cell).grow(-_rng.randf_range(0.7, 1.8))
		if _rng.randf() < 0.2:
			_tree(q.get_center())
			continue
		_new(_pick(WALLS))
		var top := Plan.KERB + FL * (1 + _rng.randi() % 3)
		_walls_of(corners(q), Plan.KERB, top, ROOMS, 4.4, 0.35)
		_walls_of(corners(q), top, top + 0.8)
		_lid(corners(q), top)
		_on_roof(corners(q), top)

func _shophouse(p: PackedVector2Array, fronts: int) -> void:
	if _rng.randf() < 0.22:
		_new(_pick(BRICKS), BRICK)
	else:
		_new(_pick(WALLS))
	var floors := 1 + _rng.randi() % 3
	var old := _rng.randf() < 0.28 # arched windows, as they used to build
	var bay := 2.5 if old else _rng.randf_range(2.6, 3.7)
	var top := _shell(p, fronts, SHOP, floors, ARCH if old else ROOMS, bay, _rng.randf_range(0.45, 0.72))
	var style := _rng.randi() % 4
	for k in fronts:
		var a := p[k]
		var b := p[k + 1]
		var d := (b - a).normalized()
		_shops(a, b)
		_beam(a, b, 0.2, top + 0.75, top + 0.95, TRIM)
		var n := maxi(roundi(a.distance_to(b) / bay), 1)
		for f in floors:
			var y := Plan.KERB + SHOP_H + f * FL
			if style == 0 and a.distance_to(b) > 5.0: # a long balcony on each floor
				_balcony(a + d * 0.4, b - d * 0.4, y + 0.12, _c * 1.05)
			elif style == 1: # a sunshade over the windows
				_beam(a.lerp(b, 0.04), a.lerp(b, 0.96), 0.6, y + 2.60, y + 2.70, TRIM)
			elif f > 0:
				_beam(a, b, 0.1, y - 0.1, y + 0.08, _c * 1.12)
			for e in n:
				if style != 0 and _rng.randf() < 0.3:
					_cooler(a.lerp(b, (e + 0.5) / n), d.orthogonal(), y + 0.12)
				elif style == 2 and n > 1 and e % 2 == 0:
					_balcony(a.lerp(b, (e + 0.08) / n), a.lerp(b, (e + 0.92) / n), y + 0.12, TRIM * 0.92, 0.9)
	_on_roof(p, top)

# ---------------- Downtown ----------------
func _downtown(b: Plan.Block) -> void:
	_plots(b, 28.0, Vector2(20, 32), func(p: PackedVector2Array, fronts: int) -> void:
		if fronts == 3:
			_tower(p, _rng.randi_range(8, 13) + (7 if p[1].distance_to(p[2]) > 8.0 else 0)) # tall round the chowk
		else:
			_office(p))
	_core(b, 28.0)
	_solid(_lot(b))

func _tower(p: PackedVector2Array, floors: int) -> void:
	var glass := _rng.randf() < 0.7
	_new(_pick(TINTS) if glass else _pick([Color(0.80, 0.76, 0.68), Color(0.70, 0.60, 0.50), Color(0.78, 0.78, 0.76)]))
	var y := _shell(p, 3, SHOP, 1, GLASS, 2.0, 0.9, 0.7)
	var look: Array = _pick(BOARDS)
	var title := _name(OFFICES)
	for k in 3:
		_shops(p[k], p[k + 1])
		_beam(p[k], p[k + 1], 1.6, Plan.KERB + SHOP_H, Plan.KERB + SHOP_H + 0.35, TRIM)
	var q := _inset(p, 2.2)
	var high := y + floors * FL_GLASS
	var open: float = _pick([1.0, 0.8, 0.62])
	var step_ := y + floorf(floors * 0.7) * FL_GLASS
	for part: Array in [[q, y, step_], [_inset(q, 2.6), step_, high]]: # it steps back once
		_walls_of(part[0], part[1], part[2], GLASS if glass else ROOMS, 1.7 if glass else 3.4, open)
		_walls_of(part[0], part[2], part[2] + 1.1)
		_lid(part[0], part[2])
		for v: Vector2 in part[0]: # posts up the corners
			var g := geo("Front", v)
			g.paint(Color(0.74, 0.74, 0.72))
			g.tag = Vector2(0, _no)
			g.box(Rect2(v - Vector2(0.4, 0.4), Vector2(0.8, 0.8)), part[1], part[2] + 1.6)
	var s := _inset(q, 2.6)
	for k in 3:
		_sign(s[k], s[k + 1], high - 0.6, high + 2.2, title, look, 0.35, 1.2)
	var r := _inset(s, 4.0)
	_walls_of(r, high, high + 4.0)
	_lid(r, high + 4.0)
	var m := (r[0] + r[3]) * 0.5
	var g := geo("Front", m)
	g.paint(Color(0.62, 0.20, 0.16))
	g.tag = Vector2(0, _no)
	g.tube(up(m, high + 4.0), 0.22, up(m, high + 15.0), 0.06, 5)

func _office(p: PackedVector2Array) -> void:
	var glass := _rng.randf() < 0.3
	_new(_pick(TINTS) if glass else _pick(WALLS))
	var floors := _rng.randi_range(3, 7)
	var bay := 1.8 if glass else _rng.randf_range(3.0, 4.2)
	var top := _shell(p, 1, SHOP, floors, GLASS if glass else ROOMS, bay, _pick([1.0, 0.82, 0.62]), 1.1)
	_shops(p[0], p[1])
	_beam(p[0], p[1], 1.3, Plan.KERB + SHOP_H, Plan.KERB + SHOP_H + 0.3, TRIM)
	if not glass:
		var n := roundi(p[0].distance_to(p[1]) / bay)
		var ribs := _rng.randf() < 0.5
		for e in n + 1:
			if ribs: # upright
				var q := p[0].lerp(p[1], float(e) / n)
				var d := (p[1] - p[0]).normalized() * 0.18
				_beam(q - d, q + d, 0.4, Plan.KERB + SHOP_H + 0.3, top + 0.6, _c * 1.1, "Front")
		for f in floors:
			if not ribs:
				_beam(p[0], p[1], 0.5, Plan.KERB + SHOP_H + f * FL + 2.62, Plan.KERB + SHOP_H + f * FL + 2.74, TRIM)
	_beam(p[0], p[1], 0.3, top + 0.95, top + 1.2, TRIM)
	_sign(p[0].lerp(p[1], 0.15), p[0].lerp(p[1], 0.85), top - 0.55, top + 0.85, _name(OFFICES), _pick(BOARDS), 0.45, 1.1)
	_on_roof(p, top)

# ---------------- Houses with gardens ----------------
func _houses(b: Plan.Block) -> void:
	_plots(b, 26.0, Vector2(14.5, 19), _villa)
	var yard := b.lot().grow(-26.0)
	_lawn(corners(yard))
	for k in 6:
		_tree(yard.position + yard.size * Vector2(_rng.randf(), _rng.randf()))
	_solid(_lot(b))

func _villa(p: PackedVector2Array, fronts: int) -> void:
	var stone := _rng.randf() < 0.25
	_new(_pick(BRICKS) if stone else _pick([WALLS[0], WALLS[2], WALLS[2], WALLS[4], WALLS[7], WALLS[8], WALLS[9]]), BRICK if stone else 0.0)
	var f := Frame.new(p[0], p[1])
	var w := p[0].distance_to(p[1]) if fronts == 1 else 26.0
	var iron: Color = _pick([Color(0.12, 0.13, 0.14), Color(0.10, 0.24, 0.18), Color(0.38, 0.12, 0.10), Color(0.16, 0.22, 0.34), Color(0.45, 0.38, 0.26)])
	var high := _rng.randf_range(1.5, 2.1)
	var left := fronts == 3 or _rng.randf() < 0.5 # the gate and the drive are on this side
	var g0 := 1.0 if left else w - 5.0
	_fence(f.at(0, 0), f.at(g0, 0), high)
	_gate(f.at(g0, 0), f.at(g0 + 4.0, 0), high, iron)
	_fence(f.at(g0 + 4.0, 0), p[1] if fronts == 3 else f.at(w, 0), high)
	for k in range(1, fronts):
		_fence(p[k], p[k + 1], high)
	var lawn := f.rect(5.6, 0.4, w - (3.0 if fronts == 3 else 0.4), 7.0) if left else f.rect(0.4, 0.4, w - 5.6, 7.0)
	_lawn(lawn)
	if _rng.randf() < 0.55:
		_tree(lawn[0].lerp(lawn[2], _rng.randf_range(0.35, 0.65)), 0.7)
	for k in 2:
		_bush(lawn[3].lerp(lawn[2], _rng.randf_range(0.1, 0.9)), _rng.randf_range(0.5, 0.8))
	# two floors, the upper one shorter with a terrace beside it, and a thicker part up the front where the stairs are
	var u1 := w - (4.5 if fronts == 3 else 0.8)
	var low := f.rect(0.8, 7.5, u1, 21.0)
	var cut := _rng.randf_range(3.0, 5.0)
	var upper := f.rect(0.8 if left else 0.8 + cut, 8.6, u1 - cut if left else u1, 20.0)
	var y1 := Plan.KERB + FL
	var y2 := y1 + FL
	for e: Array in [[low, Plan.KERB, y1], [upper, y1, y2]]:
		var q: PackedVector2Array = e[0]
		_face(q[0], q[1], e[1], e[2], ROOMS, 3.6, 0.6)
		_face(q[1], q[2], e[1], e[2], ROOMS if fronts == 3 else PLAIN, 4.2, 0.4)
		_face(q[2], q[3], e[1], e[2])
		_face(q[3], q[0], e[1], e[2])
		_lid(q, e[2] + 0.3)
		for k in 4:
			_beam(q[k], q[(k + 1) % 4], 0.45, e[2], e[2] + 0.3, TRIM, "Front")
	_beam(low[0], low[1], 0.1, y1 + 0.3, y1 + 1.0, TRIM) # round the terrace
	var su := (u1 - cut - 1.6) if left else 0.8 + cut + 1.6
	var c := _c
	_c = _pick([BRICKS[1], Color(0.45, 0.40, 0.34), TRIM, Color(0.38, 0.30, 0.24)])
	_walls_of(f.rect(su - 1.5, 7.0, su + 1.5, 12.0), Plan.KERB, y2 + 1.7)
	_lid(f.rect(su - 1.5, 7.0, su + 1.5, 12.0), y2 + 1.7)
	_c = c
	_beam(f.at(su - 0.55, 7.0), f.at(su + 0.55, 7.0), 0.06, Plan.KERB, Plan.KERB + 2.3, Color(0.26, 0.15, 0.09)) # door
	var porch := f.rect(g0 - 0.2, 2.6, g0 + 4.2, 7.5)
	_slab(porch, Plan.KERB + 2.85, Plan.KERB + 3.1, TRIM)
	_posts([porch[0].lerp(porch[2], 0.05), porch[1].lerp(porch[3], 0.05)], 0.15, Plan.KERB, Plan.KERB + 2.85, TRIM)
	if _rng.randf() < 0.6:
		_parked(_pick(["car", "sedan", "sedan", "van"]), f.at(g0 + 2.0, 4.9), f.d.orthogonal() * _pick([1.0, -1.0]), _pick(PAINTS))
	_on_roof(upper, y2 + 0.3)

# ---------------- Flats ----------------
func _flats(b: Plan.Block) -> void:
	var accent: Color = _pick([Color(0.62, 0.30, 0.22), Color(0.30, 0.46, 0.46), Color(0.72, 0.52, 0.26), Color(0.44, 0.48, 0.52)])
	_new(_pick([WALLS[0], WALLS[2], Color(0.84, 0.78, 0.70)]))
	_yard(b, 1.2, [0, 1, 2, 3], IRON * 1.4)
	var c := corners(b.lot())
	_lawn(_lot(b, 0.4))
	for k in 4:
		var f := Frame.new(c[k], c[(k + 1) % 4])
		var long := c[k].distance_to(c[(k + 1) % 4])
		var u0 := 8.0 if k % 2 == 0 else 32.0 # the slabs on the east and west side stand between the others
		var n := maxi(1, roundi((long - 2.0 * u0) / 38.0))
		var wide := (long - 2.0 * u0 + 9.0) / n - 9.0
		for e in n:
			_flat_slab(f, u0 + e * (wide + 9.0), wide, 5 + _rng.randi() % 3, accent, "BLOCK " + "ABCDEFGH"[(k * 2 + e) % 8])
		for u in range(6, int(long) - 5, 11):
			if absf(u - long * 0.5) > 6.0:
				_tree(f.at(u, 3.0), 0.75)

func _flat_slab(f: Frame, u: float, wide: float, floors: int, accent: Color, title: String) -> void:
	var p := f.rect(u, 9.0, u + wide, 22.0)
	var top := Plan.KERB + floors * FL
	var n := roundi(wide / 3.2)
	for k in 4:
		_face(p[k], p[(k + 1) % 4], Plan.KERB, top, ROOMS, 3.2 if k % 2 == 0 else 4.4, 0.55 if k % 2 == 0 else 0.22)
		_face(p[k], p[(k + 1) % 4], top, top + 1.0)
		_beam(p[k], p[(k + 1) % 4], 0.25, top + 0.8, top + 1.05, TRIM, "Front")
	_lid(p, top)
	var c := _c
	for e in n: # window, two bays of balcony, stairs, and again
		var a := p[0].lerp(p[1], (e + 0.04) / n)
		var b := p[0].lerp(p[1], (e + 0.96) / n)
		if e % 4 == 3:
			_c = accent
			var s := Frame.new(a, b).rect(0.0, -0.7, a.distance_to(b), 1.0)
			for k: int in [0, 1, 3]:
				_face(s[k], s[(k + 1) % 4], Plan.KERB, top + 2.4, ROOMS if k == 0 else PLAIN, 3.0, 0.3)
			_lid(s, top + 2.4)
			_c = c
		elif e % 4 == 1 and e + 1 < n:
			for y in range(0, floors):
				_balcony(a, p[0].lerp(p[1], (e + 1.96) / n), Plan.KERB + y * FL + 0.16, accent if y % 2 else TRIM * 0.94, 1.25)
	_sign(f.at(u + wide * 0.5 - 3.0, 9.0), f.at(u + wide * 0.5 + 3.0, 9.0), top - 0.2, top + 0.9, title, [accent * 0.7, Signs.WHITE], 0.3, 0.7)
	for k in 3:
		_parked(_pick(["car", "sedan", "van"]), f.at(u + 4.0 + k * 5.5, 26.5), f.d.orthogonal(), _pick(PAINTS))

# ---------------- Mosque ----------------
func _dome(q: Vector2, y: float, r: float, c: Color) -> void:
	var g := geo("Front", q)
	g.tag = Vector2(0, _no)
	g.paint(_c)
	g.lathe(q, [Vector2(r, y), Vector2(r, y + r * 0.3), Vector2(r * 1.08, y + r * 0.34), Vector2(r * 1.08, y + r * 0.42), Vector2(r * 0.97, y + r * 0.42)], 20)
	g.paint(c, 0.85)
	y += r * 0.42
	g.lathe(q, [Vector2(r * 0.97, y), Vector2(r * 1.04, y + r * 0.25), Vector2(r * 1.01, y + r * 0.5), Vector2(r * 0.86, y + r * 0.79), Vector2(r * 0.60, y + r * 1.03), Vector2(r * 0.28, y + r * 1.22),
		Vector2(r * 0.07, y + r * 1.36), Vector2(0.0, y + r * 1.42)], 20)
	g.paint(GOLD)
	g.lathe(q, [Vector2(r * 0.03, y + r * 1.36), Vector2(r * 0.07, y + r * 1.48), Vector2(r * 0.02, y + r * 1.56), Vector2(r * 0.045, y + r * 1.66), Vector2(0.0, y + r * 1.86)], 6)

func _minaret(q: Vector2) -> void:
	var g := geo("Front", q)
	g.tag = Vector2(0, _no)
	g.paint(_c)
	g.box(Rect2(q - Vector2(1.9, 1.9), Vector2(3.8, 3.8)), Plan.KERB, 11.0)
	g.paint(_c * 1.04)
	g.lathe(q, [Vector2(1.55, 11), Vector2(1.3, 25.4), Vector2(1.3, 25.4), Vector2(2.3, 26.2), Vector2(2.3, 26.2), Vector2(2.3, 27.2), Vector2(2.3, 27.2), Vector2(1.2, 27.2), Vector2(1.2, 27.2),
		Vector2(1.05, 34.2), Vector2(1.05, 34.2), Vector2(1.8, 34.8), Vector2(1.8, 34.8), Vector2(1.8, 35.6), Vector2(1.8, 35.6), Vector2(0.95, 35.6), Vector2(0.95, 35.6), Vector2(0.95, 38.0)], 10)
	_dome(q, 37.4, 1.15, Color(0.13, 0.38, 0.33))

func _mosque(b: Plan.Block) -> void:
	_new(MARBLE)
	_no = 7.0
	_yard(b, 1.1, [0, 1, 2], Color(0.13, 0.32, 0.27))
	_no += FLOODLIT
	var m := b.lot().get_center()
	var teal := Color(0.13, 0.38, 0.33)
	var hall := Rect2(m.x - 42, m.y - 27, 34, 54)
	var court := Rect2(m.x - 8, m.y - 27, 48, 54)
	var all := hall.merge(court).grow(5.0)
	var lot := b.lot().grow(-0.4)
	_lawn(Plan.round_rect(Rect2(lot.position, Vector2(lot.size.x, all.position.y - lot.position.y)), [-2.4, -2.4, -0.01, -0.01]))
	_lawn(Plan.round_rect(Rect2(lot.position.x, all.end.y, lot.size.x, lot.end.y - all.end.y), [-0.01, -0.01, -2.4, -2.4]))
	_lawn(corners(Rect2(lot.position.x, all.position.y, all.position.x - lot.position.x, all.size.y)))
	_lawn(corners(Rect2(all.end.x, all.position.y, lot.end.x - all.end.x, all.size.y)))
	# the prayer hall, the arcades round the court, and a gate house in the east
	_walls_of(corners(hall), Plan.KERB, 7.63, ARCH, 5.0, 0.60)
	_walls_of(corners(hall), 7.63, 11.4)
	_lid(corners(hall), 10.6)
	for r: Rect2 in [Rect2(court.position, Vector2(48, 5.5)), Rect2(court.position.x, court.end.y - 5.5, 48, 5.5), Rect2(court.end.x - 5.5, court.position.y + 5.5, 5.5, 43)]:
		_walls_of(corners(r), Plan.KERB, 5.23, ARCH, 3.4, 0.66)
		_walls_of(corners(r), 5.23, 6.1)
		_lid(corners(r), 5.9)
	for r: Rect2 in [Rect2(court.end.x - 6.5, m.y - 4.75, 8.0, 9.5), Rect2(hall.end.x - 2.0, m.y - 4.75, 4.5, 9.5)]:
		var q := corners(r)
		for k in 4:
			_face(q[k], q[(k + 1) % 4], Plan.KERB, 14.35, ARCH if k % 2 else PLAIN, 9.5, 0.62)
		_walls_of(q, 14.35, 15.4)
		_lid(corners(r), 15.0, MARBLE)
	for q: PackedVector2Array in [corners(hall), corners(court)]:
		var y := 11.2 if q[0] == hall.position else 6.0
		for k in 4:
			_beam(q[k], q[(k + 1) % 4], 0.35, y, y + 0.35, TRIM, "Front")
	_dome(hall.get_center(), 10.6, 10.0, teal)
	for q in Plan.round_rect(all.grow(3.0), [6.0, 6.0, 6.0, 6.0]) + PackedVector2Array([Vector2(m.x - 20, all.position.y - 3), Vector2(m.x + 12, all.position.y - 3), Vector2(m.x - 20, all.end.y + 3), Vector2(m.x + 12, all.end.y + 3)]):
		shine(q, 13.0, Color(Light.LAMP, 0.55))
	for z: float in [-18.0, 18.0]:
		_dome(hall.get_center() + Vector2(0, z), 10.6, 5.4, teal)
	for q in [hall.position, Vector2(hall.position.x, hall.end.y), Vector2(court.end.x, court.position.y), court.end]:
		_minaret(q)
	var pool := circle(court.get_center(), 5.0, 8)
	var g := geo("Front", pool[0])
	g.paint(TRIM)
	g.tag = Vector2(0, _no)
	g.prism(pool, Plan.KERB, Plan.KERB + 0.45)
	geo("Water", pool[0]).poly(circle(court.get_center(), 4.6, 8), Plan.KERB + 0.47)
	for e in range(-5, 6):
		if e != 0:
			_tree(Vector2(m.x + e * 11.0, lot.position.y + 8.0), 1.0, "blossom")
			_tree(Vector2(m.x + e * 11.0, lot.end.y - 8.0), 1.0, "blossom")
			_tree(Vector2(lot.end.x - 8.0, m.y + e * 9.0), 0.9)

# ---------------- School ----------------
func _school(b: Plan.Block) -> void:
	var c := corners(b.lot())
	var f := Frame.new(c[2], c[3]) # its front is on the canal
	var w := c[2].distance_to(c[3])
	var maroon := Color(0.48, 0.17, 0.13)
	_new(Color(0.86, 0.78, 0.62))
	_yard(b, 1.9, [2], maroon)
	_sign(f.at(w * 0.5 - 8.0, 0.1), f.at(w * 0.5 + 8.0, 0.1), Plan.KERB + 3.6, Plan.KERB + 5.2, "HILLCREST SCHOOL", [maroon, Signs.WHITE], 0.3)
	_posts([f.at(w * 0.5 - 7.0, 0.3), f.at(w * 0.5 + 7.0, 0.3)], 0.35, Plan.KERB, Plan.KERB + 5.6, _c)
	_lawn(f.rect(3.0, 0.5, w * 0.5 - 6.0, 26.0))
	_lawn(f.rect(w * 0.5 + 6.0, 0.5, w - 3.0, 26.0))
	var main_ := f.rect(20, 32, w - 20, 46)
	for e: Array in [[main_, 3], [f.rect(20, 46, 34, 92), 2], [f.rect(w - 34, 46, w - 20, 92), 2]]:
		var p: PackedVector2Array = e[0]
		var top := Plan.KERB + int(e[1]) * FL
		_walls_of(p, Plan.KERB, top, ROOMS, 3.6, 0.72)
		_walls_of(p, top, top + 0.9)
		_lid(p, top)
		for k in 4:
			for y in int(e[1]) + 1:
				_beam(p[k], p[(k + 1) % 4], 0.35, Plan.KERB + y * FL - 0.22 + (0.9 if y == e[1] else 0.0), Plan.KERB + y * FL + 0.1 + (0.9 if y == e[1] else 0.0), maroon, "Front")
	_c = maroon
	var hall := f.rect(w * 0.5 - 6.0, 29.0, w * 0.5 + 6.0, 34.0)
	_walls_of(hall, Plan.KERB, 12.6, ARCH, 8.0, 0.7)
	_lid(hall, 12.6)
	_on_roof(main_, Plan.KERB + 3 * FL)
	for u in range(6, int(w) - 4, 10):
		if absf(u - w * 0.5) > 9.0:
			_tree(f.at(u, 4.0), 0.9)
	_lawn(f.rect(37, 50, w - 37, 90))
	# round it: a basketball court, a playing field with goals, and the school's buses
	var u0 := w - 18.0
	_asphalt(f.rect(u0, 34, u0 + 15.0, 62))
	var g := geo("Detail", f.at(u0, 48))
	g.paint(Color(0.80, 0.80, 0.76))
	for e: Array in [[0, 0, 0.1, 28], [14.9, 0, 15, 28], [0, 0, 15, 0.1], [0, 27.9, 15, 28], [0, 13.95, 15, 14.05],
			[5.1, 0, 5.2, 5.8], [9.8, 0, 9.9, 5.8], [5.1, 5.7, 9.9, 5.8], [5.1, 22.2, 5.2, 28], [9.8, 22.2, 9.9, 28], [5.1, 22.2, 9.9, 22.3]]:
		g.poly(f.rect(u0 + e[0], 34.0 + e[1], u0 + e[2], 34.0 + e[3]), Plan.KERB + 0.06)
	for s: float in [-1.0, 1.0]:
		var q := f.at(u0 + 7.5, 48.0 + s * 15.0)
		var in_ := f.at(u0 + 7.5, 48.0) - q
		g.paint(maroon)
		g.tube(up(q, Plan.KERB), 0.09, up(q, 3.6), 0.09)
		g.tube(up(q, 3.5), 0.06, up(q + in_.normalized() * 1.9, 3.5), 0.06, 4)
		_sign(q + in_.normalized() * 1.9 - f.d * s * 0.9, q + in_.normalized() * 1.9 + f.d * s * 0.9, 3.0, 4.1, "", [Color(0.82, 0.82, 0.78), 0], 0.05, 0.3)
	_lawn(f.rect(22, 96, w - 22, 116))
	g = geo("Detail", f.at(w * 0.5, 106))
	g.paint(Color(0.80, 0.80, 0.76))
	for u: float in [26.0, w - 26.0]:
		for v: float in [102.4, 109.6]:
			g.tube(up(f.at(u, v), Plan.KERB), 0.06, up(f.at(u, v), 2.6), 0.06, 4)
		g.tube(up(f.at(u, 102.4), 2.55), 0.06, up(f.at(u, 109.6), 2.55), 0.06, 4)
	for k in 3:
		_parked("bus", f.at(10.0, 44.0 + k * 13.0), f.d.orthogonal(), Color(0.82, 0.58, 0.10))
	for q: Vector2 in [Vector2(w - 4, 70), Vector2(w - 14, 78), Vector2(w - 5, 88), Vector2(w - 12, 100), Vector2(w - 6, 112), Vector2(8, 92), Vector2(14, 104), Vector2(6, 113)]:
		_tree(f.at(q.x, q.y), 0.95)

# ---------------- Hospital ----------------
func _hospital(b: Plan.Block) -> void:
	var c := corners(b.lot())
	var f := Frame.new(c[0], c[1]) # its front is on the avenue
	var w := c[0].distance_to(c[1])
	var blue := Color(0.30, 0.44, 0.47)
	_new(Color(0.90, 0.90, 0.87))
	_yard(b, 0.9, [0, 1, 3], blue, 9.0)
	_asphalt(f.rect(4, 4, w - 4, 27))
	var parts := [[f.rect(26, 34, w - 26, 50), 7], [f.rect(6, 31, 26, 60), 2], [f.rect(w - 26, 31, w - 6, 72), 3], [f.rect(w * 0.5 - 8, 50, w * 0.5 + 8, 92), 5]]
	for e: Array in parts:
		var p: PackedVector2Array = e[0]
		var top := Plan.KERB + int(e[1]) * FL
		_walls_of(p, Plan.KERB, top, ROOMS, 3.4, 1.0 if e[1] == 7 else 0.7)
		_walls_of(p, top, top + 1.0)
		_lid(p, top)
		for k in 4:
			_beam(p[k], p[(k + 1) % 4], 0.3, top + 0.6, top + 1.05, blue, "Front")
	var top := Plan.KERB + 7 * FL
	for u: float in [26.0, w * 0.5 - 4.0, w - 30.0]: # shafts up the front
		_c = blue
		_walls_of(f.rect(u, 33.0, u + 4.0, 36.0), Plan.KERB, top + 2.6)
		_lid(f.rect(u, 33.0, u + 4.0, 36.0), top + 2.6)
	_sign(f.at(w * 0.5 - 15, 34.4), f.at(w * 0.5 + 15, 34.4), top + 2.8, top + 6.0, "CITY HOSPITAL", [Color(0.90, 0.90, 0.88), Signs.RED], 0.5, 1.3)
	_posts([f.at(w * 0.5 - 12, 34.8), f.at(w * 0.5 + 12, 34.8)], 0.2, top, top + 2.9, IRON * 1.5)
	_slab(f.rect(w * 0.5 - 11, 22, w * 0.5 + 11, 34), 4.6, 5.2, TRIM)
	_posts([f.at(w * 0.5 - 10, 23), f.at(w * 0.5 - 3.5, 23), f.at(w * 0.5 + 3.5, 23), f.at(w * 0.5 + 10, 23)], 0.25, Plan.KERB, 4.6, blue)
	_slab(f.rect(8, 25, 24, 31), 3.9, 4.4, TRIM)
	_posts([f.at(9, 25.6), f.at(23, 25.6)], 0.2, Plan.KERB, 3.9, IRON * 1.6)
	_sign(f.at(8, 25), f.at(24, 25), 4.3, 5.7, "EMERGENCY", [Color(0.60, 0.07, 0.06), Signs.WHITE], 0.25, 1.4)
	_parked("van", f.at(12, 22), f.d, PAINTS[0])
	_parked("van", f.at(20, 22), f.d, PAINTS[0])
	for k in 14:
		if _rng.randf() < 0.8 and absf(k - 6.5) > 1.6:
			_parked(_pick(["car", "sedan", "sedan"]), f.at(w * 0.5 + (k - 6.5) * 3.0, 7.5), f.d.orthogonal() * _pick([1.0, -1.0]), _pick(PAINTS))
	for u in range(8, int(w) - 6, 12):
		if absf(u - w * 0.5) > 7.0:
			_tree(f.at(u, 2.2), 0.7)

# ---------------- Stadium ----------------
func _oval(at: Vector2, r: Vector2, sides := 36) -> PackedVector2Array:
	var p := circle(Vector2.ZERO, 1.0, sides)
	for k in sides:
		p[k] = at + p[k] * r
	return p

func _ring(p: PackedVector2Array, y0: float, q: PackedVector2Array, y1: float, c: Color, inward := false, mat := "Front") -> void:
	var g := geo(mat, p[0])
	g.paint(c)
	g.tag = Vector2(0, _no)
	g.band(p, y0, q, y1, inward)

func _stadium(b: Plan.Block) -> void:
	var lot := b.lot()
	var m := Vector2(lot.position.x + 72.0, lot.get_center().y)
	var o := Vector2(69, 57)
	_new(Color(0.82, 0.80, 0.75))
	_no = 11.0
	var p := _oval(m, o)
	_walls_of(p, Plan.KERB, 6.13, ARCH, 4.0, 0.74)
	_ring(p, 6.13, _oval(m, o + Vector2(1.2, 1.2)), 6.8, Color(0.20, 0.40, 0.30))
	_ring(_oval(m, o + Vector2(1.2, 1.2)), 6.8, _oval(m, o + Vector2(1.2, 1.2)), 7.8, Color(0.20, 0.40, 0.30))
	_walls_of(p, 7.8, 11.1, ROOMS, 4.0, 1.0)
	_ring(p, 11.1, p, 12.4, TRIM)
	# the stands: three tiers of seats round the grass
	var seats := [Color(0.22, 0.42, 0.30), Color(0.72, 0.70, 0.64), Color(0.24, 0.34, 0.50)]
	for k in 3:
		_ring(_oval(m, o * (1.0 - k * 0.13)), 12.4 - k * 3.6, _oval(m, o * (0.87 - k * 0.13)), 8.8 - k * 3.6, seats[k], true)
	_lawn(_oval(m, o * 0.62))
	# a roof over the west half, on masts behind it
	var out := _oval(m, o + Vector2(2.5, 2.5))
	var rim := _oval(m, o * 0.78)
	var g := geo("Front", m)
	g.tag = Vector2(0, _no)
	for k in range(9, 27):
		var j := (k + 1) % 36
		g.paint(Color(0.86, 0.86, 0.84))
		g.quad(up(out[k], 15.5), up(out[j], 15.5), up(rim[j], 18.0), up(rim[k], 18.0), Vector3.UP)
		g.paint(Color(0.50, 0.50, 0.49))
		g.quad(up(out[k], 15.45), up(out[j], 15.45), up(rim[j], 17.95), up(rim[k], 17.95), Vector3.DOWN)
		g.paint(Color(0.20, 0.40, 0.30))
		g.quad(up(out[k], 15.0), up(out[j], 15.0), up(out[j], 15.6), up(out[k], 15.6), up(out[k] - m))
		g.paint(Color(0.70, 0.70, 0.68))
		g.tube(up(out[k], Plan.KERB), 0.3, up(out[k], 15.3), 0.22, 5)
	for a: float in [0.7, PI - 0.7, PI + 0.7, TAU - 0.7]: # floodlights
		var q := m + Vector2.from_angle(a) * (o + Vector2(3.0, 3.0))
		var to := (m - q).normalized()
		g.paint(Color(0.66, 0.67, 0.67))
		g.tube(up(q, Plan.KERB), 0.75, up(q, 36.0), 0.4, 6)
		var side := to.orthogonal() * 4.0
		_sign(q + side, q - side, 34.0, 39.0, "", [Color(0.88, 0.88, 0.84), 0], 0.5, 1.6)
	_solid(_oval(m, o + Vector2(3.5, 3.5), 24), 14.0)
	for k: float in [-1.0, 1.0]:
		var q := m + Vector2(0, k * (o.y + 1.3))
		_sign(q + Vector2(-14 * k, 0) * -1.0, q + Vector2(14 * k, 0) * -1.0, 7.4, 10.4, "EASTFIELD CRICKET STADIUM", [Color(0.12, 0.26, 0.19), Signs.WHITE], 0.4, 1.2)

	for k in 14:
		shine(m + Vector2.from_angle(TAU * k / 14.0) * (o + Vector2(6.0, 6.0)), 14.0, Color(Light.LAMP, 0.6))
	_parking(Rect2(m.x + o.x + 6.0, lot.position.y, lot.end.x - m.x - o.x - 6.0, lot.size.y))

# The car park of the stadium is open: room to slide a car about, with cones to go round. Hedges with gaps along the streets.
func _parking(r: Rect2) -> void:
	_asphalt(corners(r.grow_individual(0.0, -1.2, -1.2, -1.2)))
	var c := corners(r)
	for e: Array in [[c[0], c[1]], [c[1], c[2]], [c[2], c[3]]]:
		var d: Vector2 = (e[1] - e[0]).normalized()
		var long: float = e[0].distance_to(e[1])
		for part: Vector2 in [Vector2(1.5, long * 0.5 - 9.0), Vector2(long * 0.5 + 9.0, long - 1.5)]:
			var a: Vector2 = e[0] + d * part.x
			var b: Vector2 = e[0] + d * part.y
			_hedge(a, b, 0.9)
			var in_ := -d.orthogonal() * 0.9
			hull(_walls, [a, b, b + in_, a + in_], -1.0, [a, b, b + in_, a + in_], 3.0)
	var g := geo("Detail", r.get_center())
	g.paint(Color(0.80, 0.80, 0.76))
	for z: float in [r.position.y + 5.0, r.end.y - 10.0]: # parking bays along two sides
		for k in range(0, int(r.size.x / 2.8) - 3):
			g.flat(Rect2(r.position.x + 5.0 + k * 2.8, z, 0.12, 5.0), Plan.KERB + 0.06)
			if _rng.randf() < 0.35:
				_props.parked.append([Vector2(r.position.x + 6.46 + k * 2.8, z + 2.5), Vector2(0, 1 if _rng.randf() < 0.5 else -1), _pick(["car", "sedan", "van"]), Plan.KERB + 0.03])
	var m := r.get_center()
	shine(m, 60.0, Color(Light.LAMP, 0.5))
	for q: Vector2 in [Vector2(-26, -26), Vector2(26, -26), Vector2(26, 26), Vector2(-26, 26)]:
		_props.put("lamp2", m + q, Vector2.RIGHT)
	for k in 9: # a slalom
		_props.put("cone", m + Vector2(-32.0 + k * 8.0, 0), Vector2.RIGHT)
	for k in 10: # and a ring to slide round
		_props.put("cone", m + Vector2(0, 32) + Vector2.from_angle(TAU * k / 10.0) * 5.0, Vector2.RIGHT)

# ---------------- Lake park ----------------
func _lake(b: Plan.Block) -> void:
	_new(TRIM)
	_no = 5.0
	var lot := b.lot()
	var m := lot.get_center()
	var p := _lot(b)
	for k in 8:
		if k % 2 == 0:
			_hedge(p[k], p[(k + 1) % 8])
			continue
		var half := (p[(k + 1) % 8] - p[k]).normalized() * 3.5 # a way in in the middle of each side
		var q := (p[k] + p[(k + 1) % 8]) * 0.5
		_hedge(p[k], q - half)
		_hedge(q + half, p[(k + 1) % 8])
		_posts([q - half, q + half], 0.45, Plan.KERB, Plan.KERB + 3.4, MARBLE)
		_sign(q - half, q + half, Plan.KERB + 3.0, Plan.KERB + 4.0, "SILVER LAKE PARK", [Color(0.10, 0.28, 0.20), Signs.CREAM], 0.3)
		var path := geo("Paving", q)
		path.paint(Color(0.72, 0.60, 0.46))
		var in_ := -half.normalized().orthogonal() * (absf(m.dot(half.normalized().orthogonal()) - q.dot(half.normalized().orthogonal())) - (48.0 if k % 4 == 1 else 112.0) + 2.0)
		path.poly([q - half * 0.6, q + half * 0.6, q + half * 0.6 + in_, q - half * 0.6 + in_], Plan.KERB + 0.09)
	_solid(p)
	_lawn(_lot(b, 0.8))
	var walk := geo("Paving", m)
	walk.paint(Color(0.72, 0.60, 0.46))
	walk.band(_oval(m, Vector2(112, 48), 48), Plan.KERB + 0.09, _oval(m, Vector2(107.5, 43.5), 48), Plan.KERB + 0.0901)
	for q in _oval(m, Vector2(113.5, 49.5), 14):
		_props.put("lamp", q, (m - q).normalized(), Plan.KERB, false)
	var shore := Vector2(94, 32)
	_ring(_oval(m, shore + Vector2(0.7, 0.7), 40), Plan.KERB, _oval(m, shore + Vector2(0.7, 0.7), 40), 0.55, CONCRETE * 1.2)
	_ring(_oval(m, shore + Vector2(0.7, 0.7), 40), 0.55, _oval(m, shore, 40), 0.5501, CONCRETE * 1.35)
	geo("Water", m).poly(_oval(m, shore, 40), 0.42)
	# an island with a pavilion, and a bridge to it
	_ring(circle(m, 10.0, 16), 0.3, circle(m, 10.0, 16), 0.95, CONCRETE * 1.2)
	_lid(circle(m, 10.0, 16), 0.95, Color(0.70, 0.62, 0.50))
	_slab(corners(Rect2(m.x - 1.5, m.y + 8.0, 3.0, shore.y - 7.0)), 0.75, 0.95, Color(0.66, 0.58, 0.47))
	for s: float in [-1.5, 1.5]:
		_posts([Vector2(m.x + s, m.y + 11), Vector2(m.x + s, m.y + 17), Vector2(m.x + s, m.y + 23), Vector2(m.x + s, m.y + 29)], 0.12, 0.9, 1.95, MARBLE)
		_beam(Vector2(m.x + s, m.y + 9), Vector2(m.x + s, m.y + shore.y), 0.1 * signf(s), 1.75, 1.9, MARBLE, "Front")
		_beam(Vector2(m.x + s, m.y + shore.y), Vector2(m.x + s, m.y + 9), 0.1 * signf(s), 1.75, 1.9, MARBLE, "Front")
	var ring_ := circle(m, 6.0, 8)
	_posts(Array(ring_), 0.32, 0.95, 5.0, MARBLE)
	_ring(circle(m, 7.0, 8), 5.0, circle(m, 7.0, 8), 5.9, MARBLE)
	_ring(circle(m, 7.0, 8), 5.0, circle(m, 5.0, 8), 5.0001, MARBLE * 0.6, true)
	_lid(circle(m, 7.0, 8), 5.9, MARBLE)
	_no += FLOODLIT
	_dome(m, 5.9, 4.4, Color(0.13, 0.38, 0.33))
	_no -= FLOODLIT
	for k in 4: # boats
		var q := m + Vector2([-62, -44, 40, 66][k], [6, -14, 13, -8][k])
		var d := Vector2.from_angle(k * 1.9)
		var s := d.orthogonal()
		var g := geo("Detail", q)
		g.paint([Color(0.62, 0.16, 0.12), Color(0.80, 0.60, 0.18), Color(0.14, 0.30, 0.46), Color(0.82, 0.80, 0.74)][k])
		g.prism([q + d * 1.9, q + d * 1.0 - s * 0.7, q - d * 1.6 - s * 0.7, q - d * 1.6 + s * 0.7, q + d * 1.0 + s * 0.7], 0.35, 0.95)
	for k in 14:
		var d := Vector2.from_angle(TAU * (k + 0.5) / 14)
		_bench(m + d * Vector2(105, 41.5), (-d * Vector2(1, 2)).normalized())
		if k % 2:
			_props.put("lamp", m + d * Vector2(114, 50), (-d * Vector2(1, 2)).normalized(), Plan.KERB, false, 0.7)
	for k in 140:
		var q := lot.position + lot.size * Vector2(_rng.randf_range(0.02, 0.98), _rng.randf_range(0.05, 0.95))
		var e := ((q - m) / Vector2(118, 53)).length()
		if e > 1.0 and absf(q.x - m.x) > 5.0 and absf(q.y - m.y) > 5.0:
			_tree(q, _rng.randf_range(0.8, 1.2))
	for k in 16:
		_tree(m + Vector2.from_angle(TAU * (k + 0.5) / 16) * Vector2(100, 37.5), 0.9, "blossom")

# ---------------- Petrol station and a small park ----------------
func _fuel(b: Plan.Block) -> void:
	var lot := b.lot()
	var x := lot.end.x - 46.0 # the station is on the avenue, the park behind it
	var z := lot.get_center().y
	var park := Rect2(lot.position, Vector2(x - lot.position.x - 1.0, lot.size.y))
	var p := Plan.round_rect(park, [-2.4, -0.01, -0.01, -2.4])
	for k in 8:
		_hedge(p[k], p[(k + 1) % 8])
	_solid(p, 5.0)
	_lawn(Plan.round_rect(park.grow(-0.8), [-2.4, -0.01, -0.01, -2.4]))
	var m := park.get_center()
	var path := geo("Paving", m)
	path.paint(Color(0.72, 0.60, 0.46))
	path.band(circle(m, 21.0, 28), Plan.KERB + 0.09, circle(m, 18.0, 28), Plan.KERB + 0.0901)
	_new(MARBLE) # a bandstand in the middle
	_ring(circle(m, 5.0, 8), Plan.KERB, circle(m, 5.0, 8), 0.7, CONCRETE * 1.2)
	_lid(circle(m, 5.0, 8), 0.7, Color(0.70, 0.62, 0.50))
	_posts(Array(circle(m, 4.4, 8)), 0.14, 0.7, 3.6, TRIM)
	var g := geo("Front", m)
	g.paint(Color(0.55, 0.24, 0.17))
	g.tag = Vector2(0, _no)
	g.lathe(m, [Vector2(5.2, 3.5), Vector2(5.2, 3.7), Vector2(2.4, 5.0), Vector2(0.0, 5.9)], 8)
	for k in 8:
		_bench(m + Vector2.from_angle(TAU * (k + 0.5) / 8) * 17.2, -Vector2.from_angle(TAU * (k + 0.5) / 8))
	for k in 34:
		var q := park.position + park.size * Vector2(_rng.randf_range(0.05, 0.95), _rng.randf_range(0.04, 0.96))
		if q.distance_to(m) > 24.0:
			_tree(q)
	# the station: open towards the avenue
	var green := Color(0.10, 0.34, 0.22)
	_asphalt(corners(Rect2(x, lot.position.y + 14.0, 46.0, lot.size.y - 28.0)))
	var roof := Rect2(x + 14.0, z - 14.0, 22.0, 28.0)
	_slab(corners(roof), 5.3, 6.4, Color(0.86, 0.86, 0.83))
	var e := corners(roof)
	for k in 4:
		_sign(e[k], e[(k + 1) % 4], 5.35, 6.45, "LARK PETROL", [green, Signs.WHITE], 0.12, 1.2)
	for u: float in [-9.0, 0.0, 9.0]:
		for v: float in [-5.5, 5.5]: # lamps under it
			var q := roof.get_center() + Vector2(v, u)
			shine(q, 15.0, Color(0.92, 0.95, 1.0, 0.75))
			var s := geo("Sign", q)
			s.paint(Color(0.92, 0.92, 0.86))
			s.tag = Vector2(0, 2.5)
			s.quad(up(q + Vector2(-1.5, -0.5), 5.27), up(q + Vector2(1.5, -0.5), 5.27), up(q + Vector2(1.5, 0.5), 5.27), up(q + Vector2(-1.5, 0.5), 5.27), Vector3.DOWN, Signs.BLANK, Signs.BLANK, Signs.BLANK, Signs.BLANK)
	var hard := body("Pumps", &"solid")
	for v: float in [-5.5, 5.5]:
		var isle := Rect2(roof.get_center().x + v - 0.7, z - 10.0, 1.4, 20.0)
		var i := geo("Front", isle.get_center())
		i.tag = Vector2(0, _no)
		i.paint(Color(0.75, 0.74, 0.70))
		i.box(isle, Plan.KERB, 0.32)
		_posts([Vector2(isle.get_center().x, z - 8.8), Vector2(isle.get_center().x, z + 8.8)], 0.3, 0.3, 5.3, Color(0.82, 0.82, 0.80))
		for w: float in [-4.5, 0.0, 4.5]:
			var q := Vector2(isle.get_center().x, z + w)
			var d := geo("Detail", q)
			d.paint(Color(0.82, 0.82, 0.80))
			d.box(Rect2(q - Vector2(0.4, 0.75), Vector2(0.8, 1.5)), 0.3, 1.5)
			d.paint(green)
			d.box(Rect2(q - Vector2(0.42, 0.77), Vector2(0.84, 1.54)), 1.5, 2.15)
			d.paint(IRON)
			for s: float in [-0.43, 0.43]:
				d.quad(up(q + Vector2(s, -0.4), 1.6), up(q + Vector2(s, 0.4), 1.6), up(q + Vector2(s, 0.4), 2.0), up(q + Vector2(s, -0.4), 2.0), Vector3(s, 0, 0))
		var h := corners(isle)
		hull(hard, h, -0.5, h, 3.0)
		_props.parked.append([isle.get_center() + Vector2(1.9 if v > 0.0 else -1.9, 4.5 if v > 0.0 else -0.5), Vector2(0, 1), "sedan" if v > 0.0 else "van", Plan.KERB + 0.03])
	_new(Color(0.86, 0.85, 0.80))
	for e2: Array in [[Rect2(x, z - 12.0, 9.0, 24.0), "LARK MART"], [Rect2(x + 4.0, lot.position.y + 2.0, 26.0, 11.0), "TYRE AND OIL"]]:
		var r: Rect2 = e2[0]
		var q := corners(r)
		var k := 1 if r.size.y > r.size.x else 2 # the side with the shop windows
		for s in 4:
			_face(q[s], q[(s + 1) % 4], Plan.KERB, 4.4, SHOP if s == k else PLAIN, 3.8)
		_lid(q, 4.4)
		_sign(q[k], q[(k + 1) % 4], 3.25, 4.6, e2[1], [green, Signs.WHITE], 0.4, 1.1)
		hull(_walls, q, -1.0, q, 6.0)
	var post := Vector2(lot.end.x - 2.2, z + 26.0) # what it costs
	_posts([post - Vector2(1.3, 0), post + Vector2(1.3, 0)], 0.12, Plan.KERB, 7.4, IRON * 1.6)
	for e2: Array in [[6.0, 7.4, "LARK PETROL", [green, Signs.WHITE]], [4.7, 5.9, "PETROL 278", [TRIM, Signs.BLACK]], [3.4, 4.6, "DIESEL 284", [TRIM, Signs.BLACK]]]:
		_plate(post - Vector2(1.6, 0), post + Vector2(1.6, 0), e2[0], e2[1], e2[2], e2[3])
	var foot := corners(Rect2(post - Vector2(1.5, 0.25), Vector2(3.0, 0.5)))
	hull(hard, foot, -0.5, foot, 3.0)

# ---------------- The garage where a free drive begins ----------------
func _garage(b: Plan.Block) -> void:
	_plots(b, 13.0, Vector2(6.8, 10.5), _shophouse, 37.0)
	_core(b, 13.0)
	_solid(_lot(b))
	var c := corners(b.lot())
	var f := Frame.new(c[0], c[1])
	var red := Color(0.55, 0.08, 0.07)
	_new(Color(0.80, 0.79, 0.75))
	# two halls open to the street: the workshop, and the showroom with the cars for sale
	for e: Array in [[13.0, 32.0, Color(0.34, 0.35, 0.36), Color(0.58, 0.57, 0.53)], [32.0, 50.0, Color(0.70, 0.69, 0.65), Color(0.88, 0.87, 0.83)]]:
		var u0: float = e[0]
		var u1: float = e[1]
		var was := _c
		_c = e[3]
		_face(f.at(u0, 11), f.at(u1, 11), Plan.KERB, 4.6)
		_face(f.at(u0, 0), f.at(u0, 11), Plan.KERB, 4.6)
		_face(f.at(u1, 11), f.at(u1, 0), Plan.KERB, 4.6)
		_c = was
		_lid(f.rect(u0, 0, u1, 11), Plan.KERB + 0.04, e[2])
		var g := geo("Front", f.at(u0, 5))
		g.paint(TRIM * 0.8)
		g.quad(up(f.at(u0, 0), 4.6), up(f.at(u1, 0), 4.6), up(f.at(u1, 11), 4.6), up(f.at(u0, 11), 4.6), Vector3.DOWN)
		for k in 3: # tubes on the ceiling
			var q := f.at(lerpf(u0, u1, (k + 0.5) / 3.0), 4.0)
			shine(q, 10.0, Color(0.92, 0.95, 1.0, 0.7))
			var s := geo("Sign", q)
			s.paint(Color(0.95, 0.95, 0.90))
			s.tag = Vector2(0, 2.4)
			var a := f.d * 0.25
			var o := f.d.orthogonal() * 2.0
			s.quad(up(q - a - o, 4.56), up(q + a - o, 4.56), up(q + a + o, 4.56), up(q - a + o, 4.56), Vector3.DOWN, Signs.BLANK, Signs.BLANK, Signs.BLANK, Signs.BLANK)
			_parked(["sedan", "car", "van", "sedan", "car", "sedan"][k + (3 if u0 > 20.0 else 0)], f.at(lerpf(u0, u1, (k + 0.5) / 3.0), 5.5), f.d.orthogonal().rotated(0.5 if u0 > 20.0 else 0.0),
				[PAINTS[1], PAINTS[4], PAINTS[0], Color(0.72, 0.10, 0.07), Color(0.80, 0.60, 0.16), PAINTS[2]][k + (3 if u0 > 20.0 else 0)])
		_posts([f.at(u0 + 0.3, 0.3), f.at(lerpf(u0, u1, 1.0 / 3.0), 0.3), f.at(lerpf(u0, u1, 2.0 / 3.0), 0.3), f.at(u1 - 0.3, 0.3)], 0.3 if u0 < 20.0 else 0.12, Plan.KERB, 4.6, red if u0 < 20.0 else IRON)
	for k in 5: # tool chests and shelves at the back of the workshop
		_beam(f.at(14.0 + k * 3.6, 10.9), f.at(16.6 + k * 3.6, 10.9), 0.6, Plan.KERB, [1.0, 2.2, 1.0, 1.9, 1.1][k], [red, IRON * 1.6, Color(0.14, 0.26, 0.44), Color(0.40, 0.28, 0.17), red][k])
	var all := f.rect(13, 0, 50, 13)
	for k in 4:
		_face(all[k], all[(k + 1) % 4], 4.6 if k == 0 else Plan.KERB, 6.8)
		_face(all[k], all[(k + 1) % 4], 6.8, 6.8 + FL, ROOMS if k == 0 else PLAIN, 3.1, 0.8)
		_face(all[k], all[(k + 1) % 4], 6.8 + FL, 7.8 + FL)
	_lid(all, 6.8 + FL)
	_beam(all[0], all[1], 0.3, 7.6 + FL, 7.9 + FL, TRIM)
	_sign(f.at(13.2, 0), f.at(31.8, 0), 4.7, 6.7, "ZUKI MOTORS", [red, Signs.WHITE], 0.35, 1.2)
	_sign(f.at(32.2, 0), f.at(49.8, 0), 4.9, 6.5, "SHOWROOM", [Color(0.10, 0.10, 0.11), Signs.GOLD], 0.3, 1.2)
	_on_roof(all, 6.8 + FL)

# ---------------- Bus station ----------------
func _buses(b: Plan.Block) -> void:
	var c := corners(b.lot())
	var f := Frame.new(c[0], c[1])
	var w := c[0].distance_to(c[1])
	var green := Color(0.12, 0.34, 0.25)
	_new(Color(0.84, 0.79, 0.68))
	_yard(b, 1.2, [0, 3], green, 12.0)
	_asphalt(f.rect(2.5, 2.5, w - 2.5, 98.0))
	_plate(f.at(w * 0.5 - 7.0, 0.2), f.at(w * 0.5 + 7.0, 0.2), 4.9, 6.6, "SOUTHGATE BUS STATION", [green, Signs.WHITE])
	_posts([f.at(w * 0.5 - 6.6, 0.2), f.at(w * 0.5 + 6.6, 0.2)], 0.3, Plan.KERB, 6.9, _c)
	var hall := f.rect(14, 98, w - 14, 114)
	var top := _shell(hall, 1, SHOP, 1, ROOMS, 3.6, 0.8)
	_shops(hall[0], hall[1], ["TICKETS", "BREAKFAST BAR", "THE TEA ROOM", "WAITING ROOM", "SUMMIT TRAVEL", "BOOK STALL", "JUICE CORNER", "LUGGAGE", "INQUIRY"])
	_sign(f.at(w * 0.5 + 6.0, 98), f.at(w * 0.5 + 32.0, 98), top + 0.4, top + 2.8, "SOUTHGATE BUS TERMINAL", [green, Signs.WHITE], 0.4, 1.2)
	_c = green
	var tower := f.rect(w * 0.5 - 3.0, 95.0, w * 0.5 + 3.0, 101.0)
	_walls_of(tower, Plan.KERB, 19.0)
	_lid(tower, 19.0)
	for k in 4: # a clock on each side
		var a := tower[k]
		var e := tower[(k + 1) % 4]
		var out := (e - a).normalized().orthogonal()
		var g := geo("Front", a)
		g.tag = Vector2(0, _no)
		var m := (a + e) * 0.5
		var x := up((e - a).normalized())
		for part: Array in [[TRIM, 2.2, 0.05], [IRON, 0.2, 0.1]]:
			g.paint(part[0])
			g.disc(up(m + out * part[2], 15.6), part[1], up(out), 16)
		for hand: Array in [[2.1, 1.1, 0.14], [5.6, 1.7, 0.09]]:
			var go := x * cos(hand[0]) + Vector3.UP * sin(hand[0])
			var side: Vector3 = go.cross(up(out)) * hand[2]
			var o := up(m + out * 0.09, 15.6)
			g.quad(o - side, o + side, o + side + go * hand[1], o - side + go * hand[1], up(out))
		_beam(a, e, 0.4, 18.6, 19.3, TRIM, "Front")
	for q: Vector2 in [Vector2(0.04, 20), Vector2(0.35, 12), Vector2(0.65, 12), Vector2(0.96, 20), Vector2(0.04, 60), Vector2(0.96, 60), Vector2(0.35, 60), Vector2(0.65, 60)]:
		_props.put("lamp", f.at(w * q.x, q.y), -f.d.orthogonal() if q.x > 0.1 and q.x < 0.9 else f.d * signf(0.5 - q.x), Plan.KERB, false)
	for k in 3: # platforms with a roof, buses on both sides
		var u := w * (0.2 + 0.3 * k)
		var g := geo("Front", f.at(u, 60))
		g.tag = Vector2(0, _no)
		g.paint(CONCRETE * 1.3)
		g.prism(f.rect(u - 2.5, 26, u + 2.5, 82), Plan.KERB, 0.4)
		_slab(f.rect(u - 3.6, 25, u + 3.6, 83), 4.5, 4.8, TRIM)
		for v in [30.0, 42.0, 54.0, 66.0, 78.0]:
			_posts([f.at(u, v)], 0.16, 0.4, 4.5, green)
			_bench(f.at(u + 1.2, v + 4.0), f.d)
			shine(f.at(u, v), 11.0, Color(0.92, 0.95, 1.0, 0.6))
		for v in 4:
			for s: float in [-1.0, 1.0]:
				if _rng.randf() < 0.72:
					_parked("bus", f.at(u + s * 4.6, 33.0 + v * 14.0), f.d.orthogonal(), _pick([Color(0.82, 0.81, 0.77), Color(0.14, 0.34, 0.26), Color(0.16, 0.26, 0.44), Color(0.58, 0.14, 0.11), Color(0.80, 0.60, 0.20)]))
	for u in range(8, int(w) - 6, 11):
		if absf(u - w * 0.5) > 9.0:
			_tree(f.at(u, 118.5), 0.9)

# ---------------- Warehouses ----------------
# A hall of corrugated iron; its gables are the first and the third side of p.
func _shed(p: PackedVector2Array, eaves: float, ridge: float, roof: Color) -> void:
	_walls_of(p, Plan.KERB, eaves, SHEET)
	var a := (p[0] + p[1]) * 0.5
	var b := (p[2] + p[3]) * 0.5
	var g := geo("Front", (a + b) * 0.5)
	g.tag = Vector2(SHEET + 0.2, _no)
	g.paint(_c)
	var l := p[0].distance_to(p[1])
	for e: Array in [[p[0], p[1], a], [p[2], p[3], b]]:
		var t := Vector2(l * 0.5, ridge - eaves)
		g.quad(up(e[0], eaves), up(e[1], eaves), up(e[2], ridge), up(e[2], ridge), up(e[2] - (a + b) * 0.5), Vector2.ZERO, Vector2(l, 0), t, t)
	g.paint(roof)
	for e: Array in [[p[1], p[2], b, a], [p[3], p[0], a, b]]:
		var out: Vector2 = (e[1] - e[0]).normalized().orthogonal() * 0.6
		var long: float = e[0].distance_to(e[1])
		g.quad(up(e[0] + out, eaves - 0.2), up(e[1] + out, eaves - 0.2), up(e[2], ridge), up(e[3], ridge), up(out) + Vector3.UP, Vector2.ZERO, Vector2(long, 0), Vector2(long, l * 0.5), Vector2(0, l * 0.5))

func _sheds(b: Plan.Block) -> void:
	var c := corners(b.lot())
	var f := Frame.new(c[0], c[1])
	var w := c[0].distance_to(c[1])
	_new(Color(0.62, 0.58, 0.52))
	_yard(b, 2.3, [0, 2], Color(0.20, 0.30, 0.36), 12.0)
	_asphalt(f.rect(2.5, 2.5, w - 2.5, 36.0))
	var names := ["VALLEY CARGO", "FOUNDRY COLD STORE", "SUMMIT CEMENT", "BRIGHT COTTON MILLS", "LARKHAVEN FLOUR MILL"]
	var paints := [Color(0.56, 0.60, 0.61), Color(0.72, 0.71, 0.66), Color(0.34, 0.46, 0.48), Color(0.62, 0.42, 0.32), Color(0.74, 0.66, 0.50)]
	var n := 5
	for k in n:
		var u := 10.0 + k * (w - 20.0 - 40.0) / (n - 1)
		_new(paints[k])
		var p := f.rect(u, 36, u + 40, 104)
		var eaves := _rng.randf_range(7.5, 9.0)
		_shed(p, eaves, eaves + 3.6, _pick([Color(0.50, 0.52, 0.53), Color(0.44, 0.27, 0.21), Color(0.34, 0.40, 0.42)]))
		_sign(f.at(u + 9, 36), f.at(u + 31, 36), eaves - 1.2, eaves + 1.0, names[k], [TRIM, [Signs.RED, Signs.NAVY, Signs.GREEN, Signs.BLACK, Signs.RED][k]], 0.2, 0.9)
		_c = _pick([Color(0.20, 0.32, 0.42), Color(0.46, 0.18, 0.14), Color(0.70, 0.55, 0.22)])
		for d: float in [4.0, 16.5, 29.0]: # doors under a canopy, a lorry in front of some
			var a := f.at(u + d, 35.9)
			var e := f.at(u + d + 7.0, 35.9)
			_face(a, e, Plan.KERB, 4.8, SHEET)
			if _rng.randf() < 0.45:
				_parked("truck", f.at(u + d + 3.5, 30.0), f.d.orthogonal() * _pick([1.0, -1.0]), _pick([Color(0.80, 0.60, 0.20), Color(0.16, 0.26, 0.44), Color(0.58, 0.14, 0.11), Color(0.82, 0.81, 0.77)]))
		_beam(f.at(u + 2, 36), f.at(u + 38, 36), 2.4, 5.2, 5.45, TRIM, "Front")
	for k in 16: # containers along the wall
		var u := 8.0 + (k % 10) * (w - 34.0) / 9.0
		if absf(u + 6.0 - w * 0.5) < 14.0:
			continue
		_new(_pick([Color(0.52, 0.18, 0.13), Color(0.16, 0.30, 0.44), Color(0.20, 0.38, 0.30), Color(0.74, 0.52, 0.20), Color(0.60, 0.61, 0.60)]))
		var y := Plan.KERB + 2.65 * (k / 10)
		var p := f.rect(u, 3.2, u + 12.2, 5.7)
		_walls_of(p, y, y + 2.6, SHEET)
		_lid(p, y + 2.6, _c * 0.9)
	var g := geo("Front", f.at(w * 0.5, 112))
	g.tag = Vector2(0, _no)
	for k in 2: # chimneys with bands
		var q := f.at(w * 0.62 + k * 9.0, 112)
		for e in 8:
			g.paint(Color(0.80, 0.78, 0.73) if e % 2 else Color(0.58, 0.18, 0.13))
			g.tube(up(q, e * 4.2), 1.5 - e * 0.09, up(q, (e + 1) * 4.2), 1.41 - e * 0.09, 10)
	for k in 3: # silos
		var q := f.at(w * 0.3 + k * 10.0, 113)
		g.paint(Color(0.72, 0.72, 0.68))
		g.lathe(q, [Vector2(4.4, Plan.KERB), Vector2(4.4, 15.0), Vector2(4.4, 15.0), Vector2(0.4, 18.0)], 14)
	var q := f.at(w * 0.5 + 2.0, 112) # water tower
	g.paint(Color(0.60, 0.62, 0.62))
	for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]:
		g.tube(up(q + d * 3.0, Plan.KERB), 0.3, up(q + d * 2.4, 17.0), 0.25, 5)
	g.lathe(q, [Vector2(0.3, 15.6), Vector2(4.0, 17.4), Vector2(4.0, 17.4), Vector2(4.0, 21.6), Vector2(4.0, 21.6), Vector2(0.0, 23.2)], 14)

# ---------------- Outside the last streets ----------------
func _outside() -> void: # one row of houses, open where the highway comes in
	var r := Rect2(Vector2(Plan.COLS[0], Plan.ROWS[0]), Vector2(Plan.COLS[-1] - Plan.COLS[0], Plan.ROWS[-1] - Plan.ROWS[0])).grow(Plan.KINDS.S.half + Plan.KINDS.S.walk)
	var c := corners(r)
	var gate: float = Plan.COLS[Plan.GATE.x]
	var north: float = Plan.COLS[Plan.NORTH.x]
	for e: Array in [[c[1], Vector2(north + 11.3, r.position.y)], [Vector2(north - 11.3, r.position.y), c[0]], [c[2], c[1]], [c[0], c[3]], [c[3], Vector2(gate - 11.3, r.end.y)], [Vector2(gate + 11.3, r.end.y), c[2]]]:
		_row(e[0], e[1], 14.0, Vector2(8, 13), _shophouse)
		var out: Vector2 = -(e[1] - e[0]).normalized().orthogonal() * 14.0
		_solid([e[0], e[1], e[1] + out, e[0] + out])
	# painted on the bare walls beside the highway
	_sign(Vector2(gate - 11.3, r.end.y + 2.0), Vector2(gate - 11.3, r.end.y + 12.5), 2.6, 5.6, "WELCOME", [Color(0.10, 0.34, 0.22), Signs.CREAM], 0.04, 0.4)
	_sign(Vector2(gate + 11.3, r.end.y + 12.5), Vector2(gate + 11.3, r.end.y + 2.0), 2.6, 5.6, "LARK TEA", [Color(0.86, 0.80, 0.64), Signs.RED], 0.04, 0.4)
