extends Node3D
# What people built along the two highways of the northern road: the tunnel from the city, petrol stations with their shops,
# power lines, signs, farms by the city, mud houses and camels where the land has dried out, and the gate of the desert.
# A forecourt is part of the road: the car can drive onto it, so what stands there is solid. All names are invented.

const Data := preload("res://scripts/north_data.gd")
const Traffic := preload("res://scripts/traffic.gd")
const GREY := Color(0.30, 0.30, 0.29)
const WHITE := Color(0.62, 0.61, 0.57)
const IRON := Color(0.035, 0.037, 0.04)
const MUD := Color(0.36, 0.23, 0.13)
const GREEN := Color(0.04, 0.24, 0.13)
const BRANDS := [ # of the stations, from the south: name, its colour, the shop, the board before it, the tea
	["LARK PETROL", Color(0.02, 0.17, 0.07), "LARK MART", "PETROL  500 m", "HIGHWAY TEA"],
	["SUMMIT FUEL", Color(0.03, 0.09, 0.30), "SUMMIT STORE", "HOT TEA, PETROL\n500 m", "SNOW LINE DHABA"],
	["ZARD PETROLEUM", Color(0.55, 0.28, 0.01), "ZARD KIRYANA", "PETROL  500 m", "ZARD CHAI"],
	["SEHRA FUEL", Color(0.42, 0.05, 0.02), "THANDA PANI", "LAST PETROL\nBEFORE THE DESERT", "LAST CHAI"]]

var land: Node3D
var life: Node3D
var _rng := RandomNumberGenerator.new()
var _lit := StandardMaterial3D.new()  # lamps: white by day, glowing by night
var _lights: Array[OmniLight3D] = []
var _solid: StaticBody3D

func build(of: Node3D) -> void:
	begin(of, of.life)
	_tunnel()
	for k in Data.STATIONS.size():
		station(BRANDS[k], k, _spot.bind(k))
	_wires()
	_signs()
	_farms()
	_dry()
	_gate()

func begin(of: Node3D, tools: Node3D) -> void: # tools: a roadside.gd
	land = of
	life = tools
	_rng.seed = 5
	_lit.albedo_color = Color(0.8, 0.8, 0.76)
	_lit.emission = Color(1.0, 0.93, 0.78)
	_solid = StaticBody3D.new()
	_solid.add_to_group(&"solid")
	add_child(_solid)
	add_to_group(&"headlights")

func set_headlights(on: bool) -> void: # called by weather.gd
	_lit.emission_enabled = on
	for l in _lights:
		l.visible = on

func _hard(t: Transform3D, size: Vector3) -> void: # t: the middle of the foot of the box
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = size
	cs.transform = t * life._at(0, size.y * 0.5, 0)
	_solid.add_child(cs)

func _lamp(t: Transform3D, x: float, z: float, reach: float) -> void: # a flat lamp that shines down
	var b: BoxMesh = life._box(x, 0.06, z)
	b.material = _lit
	life._one(b, t, reach).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# ---------------- Petrol stations ----------------
# Place on forecourt k: u m along the road from its middle, v m out from the edge of the asphalt; +z looks at the road.
func _spot(u: float, v: float, k: int) -> Transform3D:
	var s: Vector2i = Data.STATIONS[k]
	var i := s.x + u / Data.STEP
	var here := func(off: float) -> Vector3: return land.on(floori(i), s.y * (land._half[s.x] + off)).lerp(land.on(floori(i) + 1, s.y * (land._half[s.x] + off)), i - floorf(i))
	return life._facing(here.call(v), here.call(v - 5.0))

# brand: as in BRANDS; k: which mix of cars and prices; spot(u, v): a place on its forecourt, see _spot()
func station(brand: Array, k: int, spot: Callable) -> void:
	var name_: String = brand[0]
	var paint: Color = brand[1]
	var sandy := k > 1
	var wall := Color(0.50, 0.40, 0.28) if sandy else WHITE
	var parts := []
	var hose := TorusMesh.new()
	hose.inner_radius = 0.2
	hose.outer_radius = 0.24
	hose.rings = 12
	hose.ring_segments = 4
	# the roof over the pumps
	var mid: Transform3D = spot.call(0, 9.3)
	parts = [[life._box(28.0, 0.9, 11.0), life._at(0, 5.9, 0), WHITE], [life._box(28.1, 0.32, 11.1), life._at(0, 5.72, 0), paint]]
	for x: float in [-11.0, 11.0]:
		for z: float in [-2.8, 2.8]:
			parts.append([life._box(0.5, 5.5, 0.5), life._at(x, 2.75, z), WHITE])
			parts.append([life._box(0.56, 1.1, 0.56), life._at(x, 0.85, z), paint])
	for z: float in [-2.8, 2.8]: # two islands with two pumps each
		parts.append([life._box(24.0, 0.2, 1.3), life._at(0, 0.1, z), GREY])
		for e: float in [-1.0, 1.0]:
			parts.append([life._box(0.5, 0.24, 1.34), life._at(e * 11.8, 0.11, z), Color(0.55, 0.36, 0.01)])
		for x: float in [-5.0, 5.0]:
			parts.append([life._box(1.0, 1.5, 0.6), life._at(x, 0.95, z), WHITE])
			parts.append([life._box(1.04, 0.5, 0.64), life._at(x, 1.95, z), paint])
			for f: float in [-1.0, 1.0]:
				parts.append([life._box(0.62, 0.34, 0.02), life._at(x, 1.42, z + f * 0.31), Color(0.03, 0.05, 0.045)]) # its display
				parts.append([life._box(0.09, 0.3, 0.12), life._at(x + 0.56, 1.25, z + f * 0.14), IRON]) # nozzle
				parts.append([hose, life._at(x + 0.62, 0.85, z + f * 0.14, Vector3(0, 0, PI / 2)).scaled_local(Vector3(1.7, 1.0, 0.7)), IRON])
			parts.append([life._pole(0.16, 0.2, 0.55, 8), life._at(x + 1.7, 0.47, z), Color(0.35, 0.03, 0.02)]) # sand bucket
	life._one(life._baked(parts), mid, 1100.0).name = "Canopy%d" % k
	for z: float in [-2.8, 2.8]:
		_hard(mid * life._at(0, 0, z), Vector3(24.2, 3.0, 1.3))
		for x: float in [-8.0, 0.0, 8.0]:
			_lamp(mid * life._at(x, 5.42, z), 2.6, 0.7, 700.0)
	life._words(mid * life._at(0, 6.0, 5.55), name_, Vector2(11.0, 0.85), Color(0.95, 0.92, 0.82), paint, 420.0)
	for e: float in [-1.0, 1.0]:
		life._words(mid * life._at(e * 14.06, 6.0, 0, Vector3(0, e * PI / 2, 0)), name_, Vector2(8.0, 0.85), Color(0.95, 0.92, 0.82), paint, 420.0)
	var light := OmniLight3D.new()
	light.position = mid * Vector3(0, 4.6, 0)
	light.light_color = Color(1.0, 0.94, 0.82)
	light.light_energy = 5.0
	light.omni_range = 24.0
	light.distance_fade_enabled = true
	light.distance_fade_begin = 160.0
	light.visible = false
	add_child(light)
	_lights.append(light)
	# the shop
	var shop: Transform3D = spot.call(0, 20.6)
	parts = [[life._box(17.0, 4.0, 5.6), life._at(0, 2.0, 0), wall], [life._box(17.4, 0.5, 6.0), life._at(0, 4.2, 0), paint], [life._box(17.4, 0.12, 1.5), life._at(0, 3.05, 3.4), wall * 0.7], [life._box(1.3, 2.2, 0.1), life._at(1.0, 1.1, 2.8), Color(0.03, 0.05, 0.06)]]
	for x: float in [-6.6, -4.4, -2.2, 3.6, 5.8]:
		parts.append([life._box(2.0, 1.7, 0.08), life._at(x, 1.5, 2.79), Color(0.02, 0.035, 0.045)])
		parts.append([life._box(2.0, 0.07, 0.12), life._at(x, 1.5, 2.8), GREY])
		for j in 4: # goods in the window
			parts.append([life._box(0.34, 0.4, 0.02), life._at(x - 0.7 + j * 0.46, 1.0, 2.84), Color.from_hsv(fmod(j * 0.31 + x, 1.0), 0.75, 0.32)])
	for j in 6: # gas bottles and water in front
		parts.append([life._pole(0.17, 0.17, 0.7, 8), life._at(7.2 + 0.4 * (j % 3), 0.35, 3.0 + 0.4 * (j / 3)), [Color(0.45, 0.04, 0.02), Color(0.03, 0.16, 0.34)][j / 3]])
	parts.append([life._box(1.7, 0.8, 0.75), life._at(-7.6, 0.4, 3.3), Color(0.40, 0.04, 0.03)]) # ice-cream box
	parts.append([life._pole(1.0, 1.0, 1.5, 12), life._at(6.4, 5.2, -1.2), Color(0.03, 0.10, 0.26)]) # water tank on the roof
	life._one(life._baked(parts), shop, 900.0).name = "Shop%d" % k
	_hard(shop, Vector3(17.0, 4.0, 5.8))
	_lamp(shop * life._at(0, 2.96, 3.5), 12.0, 0.3, 500.0)
	life._words(shop * life._at(0, 3.75, 3.05), brand[2], Vector2(7.0, 0.8), Color(0.95, 0.92, 0.82), paint, 260.0)
	# prices, to be read from both directions
	var sign_: Transform3D = spot.call(44.0, 3.4)
	parts = [[life._box(0.35, 8.0, 0.35), life._at(-1.3, 4.0, 0), GREY], [life._box(0.35, 8.0, 0.35), life._at(1.3, 4.0, 0), GREY], [life._box(3.4, 0.5, 1.2), life._at(0, 0.25, 0), GREY]]
	var across: Transform3D = sign_ * life._at(0, 0, 0, Vector3(0, PI / 2, 0))
	life._one(life._baked(parts), across, 700.0).name = "Prices%d" % k
	_hard(across, Vector3(3.2, 4.0, 0.8))
	for turn: float in [0.0, PI]:
		var face: Transform3D = across * life._at(0, 0, 0, Vector3(0, turn, 0))
		life._words(face * life._at(0, 7.4, 0.22), name_, Vector2(3.4, 1.0), Color(0.95, 0.92, 0.82), paint, 420.0)
		life._words(face * life._at(0, 5.9, 0.22), "PETROL %d\nDIESEL %d" % [278 + 4 * k, 284 + 4 * k], Vector2(3.4, 1.7), Color(0.05, 0.05, 0.05), WHITE, 300.0)
	# the tyre man: an iron roof, tyres in stacks and on the wall, a compressor
	var tyre: Transform3D = spot.call(27.0, 20.4)
	parts = [[life._box(9.0, 3.2, 0.2), life._at(0, 1.6, -2.4), wall * 0.8], [life._box(0.2, 3.2, 4.8), life._at(-4.4, 1.6, 0), wall * 0.8], [life._box(0.2, 3.2, 4.8), life._at(4.4, 1.6, 0), wall * 0.8], [life._box(9.8, 0.1, 6.2), life._at(0, 3.35, 0.5, Vector3(0.10, 0, 0)), Color(0.22, 0.24, 0.25) if not sandy else Color(0.26, 0.13, 0.07)],
		[life._pole(0.42, 0.42, 1.5, 10), life._at(2.6, 0.7, 0.2, Vector3(0, 0, PI / 2)), Color(0.40, 0.05, 0.03)], [life._box(1.9, 0.8, 0.8), life._at(-2.8, 0.4, -1.4), life.WOOD]]
	var ring := TorusMesh.new()
	ring.inner_radius = 0.2
	ring.outer_radius = 0.36
	ring.rings = 10
	ring.ring_segments = 5
	for j in 22:
		var high := _rng.randf_range(0.85, 1.15)
		parts.append([ring, life._at(-3.9 + 0.8 * (j % 4), 0.1 + 0.17 * (j / 4), 1.9).scaled_local(Vector3(high, 1.1, high)) if j < 16 else life._at(-3.0 + (j - 16) * 1.2, 2.4, -2.2, Vector3(PI / 2, 0, 0)), IRON])
	life._one(life._baked(parts), tyre, 420.0).name = "Tyres%d" % k
	_hard(tyre, Vector3(9.0, 3.2, 4.8))
	life._words(tyre * life._at(0, 3.75, 3.3), "TYRE SHOP", Vector2(4.0, 0.7), Color(0.95, 0.80, 0.20), Color(0.05, 0.05, 0.05), 220.0)
	# tea and food: a thatched roof, string beds, a stove
	var tea: Transform3D = spot.call(-28.0, 20.0)
	parts = [[life._box(11.0, 0.16, 7.0), life._at(0, 0.08, 0), GREY], [life._box(11.0, 3.0, 0.2), life._at(0, 1.5, -3.2), wall * 0.85], [life._box(11.8, 0.28, 7.6), life._at(0, 3.25, 0, Vector3(0.07, 0, 0)), Color(0.30, 0.21, 0.10)], [life._box(2.6, 0.95, 0.8), life._at(-3.6, 0.6, -1.6), Color(0.22, 0.10, 0.06)],
		[life._pole(0.26, 0.2, 0.34, 8), life._at(-4.2, 1.25, -1.6), GREY], [life._pole(0.34, 0.34, 0.2, 8), life._at(-3.1, 1.18, -1.6), IRON]]
	for x: float in [-5.2, 0.0, 5.2]:
		parts.append([life._pole(0.09, 0.08, 3.1, 6), life._at(x, 1.55, 3.0), life.WOOD])
	for j in 4: # string beds and a low table between them
		var at: Transform3D = life._at(-0.6 + 3.4 * (j % 2), 0.16, 1.7 - 2.6 * (j / 2))
		parts.append([life._box(2.0, 0.07, 1.0), at * life._at(0, 0.45, 0), Color(0.42, 0.30, 0.15)])
		for c in 4:
			parts.append([life._box(0.09, 0.55, 0.09), at * life._at(-0.95 + 1.9 * (c % 2), 0.27, -0.45 + 0.9 * (c / 2)), [Color(0.30, 0.03, 0.02), Color(0.03, 0.12, 0.25)][j % 2]])
	parts.append([life._box(1.0, 0.06, 0.7), life._at(1.1, 0.62, 0.4), life.WOOD * 1.4])
	life._one(life._baked(parts), tea, 420.0).name = "Dhaba%d" % k
	_hard(tea, Vector3(11.4, 3.0, 7.0))
	_lamp(tea * life._at(0, 2.95, 1.0), 1.6, 0.2, 300.0)
	life._words(tea * life._at(0, 3.85, 3.5), brand[4], Vector2(5.0, 0.8), Color(0.95, 0.80, 0.20), Color(0.40, 0.05, 0.04), 260.0)
	# lamps at both ends, and a line of flags between roof and lamp
	for e: float in [-1.0, 1.0]:
		var at: Transform3D = spot.call(e * 50.0, 5.0)
		life._one(life._baked([[life._pole(0.13, 0.08, 9.0, 6), life._at(0, 4.5, 0), GREY], [life._box(0.12, 0.12, 2.0), life._at(0, 8.9, 0.8), GREY]]), at, 500.0)
		_lamp(at * life._at(0, 8.8, 1.6), 0.4, 0.8, 700.0)
		_hard(at, Vector3(0.4, 5.0, 0.4))
	# who has stopped here
	var maker := Traffic.new() # only for its models
	maker._main = land._main
	for c: Array in [["truck", 14.0, 15.3, 0], ["truck", -20.0 if k % 2 else 34.0, 12.0, 1], ["car", -4.0, 9.3, 2], ["car", -10.0, 15.2, 1], ["rickshaw", 21.0, 9.0, k]]:
		var kind: Dictionary = Traffic.KINDS[c[0]]
		var at: Transform3D = spot.call(c[1], c[2]) * life._at(0, 0, 0, Vector3(0, PI / 2 * (1.0 if c[3] % 2 else -1.0), 0))
		life._one(maker._model(c[0], kind.paint[(c[3] + k) % kind.paint.size()]), at, 500.0)
		_hard(at * life._at(0, 0.15, 0), kind.size)
	maker.free()

# ---------------- Along the road ----------------
func _wires() -> void:
	life._power_line(60, Data.HIGHWAYS[0].y - 40, 1.0)
	life._power_line(Data.HIGHWAYS[1].x + 60, Data.HIGHWAYS[1].y - 60, -1.0)

func _over(i: int, way: int, text: String) -> void: # a sign over the road for who drives north (way 1) or south (-1)
	var t: Transform3D = life._facing(land.on(i, 0.0), land.on(i - way * 4, 0.0))
	var out: float = land._half[i] + 2.4
	var parts := [[life._box(out * 2.0 + 0.4, 0.4, 0.4), life._at(0, 7.4, -0.3), GREY]]
	for e: float in [-1.0, 1.0]:
		parts.append([life._box(0.4, 9.4, 0.4), life._at(e * out, 2.8, -0.3), GREY])
	life._one(life._baked(parts), t, 700.0)
	life._words(t * life._at(4.6, 7.6, 0), text, Vector2(8.4, 2.4), Color(1.0, 0.96, 0.85), GREEN, 420.0)

func _signs() -> void:
	var n: int = land._main._trk.size()
	var km := func(from: int, to: int) -> int: return maxi(roundi(absi(to - from) * Data.STEP / 1000.0), 1)
	var top: int = Data.PASSES[0]
	var far: Vector2i = Data.HIGHWAYS[1]
	for i: int in [110, 900]:
		_over(i, 1, "CHEENAR PASS  %d km\nTHE DESERT  %d km" % [km.call(i, top), km.call(i, n)])
	_over(Data.HIGHWAYS[0].y - 120, -1, "LARKHAVEN  %d km" % km.call(0, Data.HIGHWAYS[0].y))
	for i: int in [far.x + 130, 10250, 11250]:
		_over(i, 1, "THE DESERT  %d km" % km.call(i, n))
		_over(i + 70, -1, "BARFANI TOP  %d km\nLARKHAVEN  %d km" % [km.call(i, Data.PASSES[2]), km.call(i, 0)])
	for k in Data.STATIONS.size():
		var i: int = Data.STATIONS[k].x
		life._board(i - 167, -1.0, BRANDS[k][3], BRANDS[k][1])
		life._board(i + 167, 1.0, "PETROL  500 m", BRANDS[k][1], Color.WHITE, 6)
	for b: Array in [[260, 1, "LARK TEA\nSTRONG SINCE MORNING", Color(0.42, 0.05, 0.03)], [760, -1, "FRESH MANGOES\nNEXT VILLAGE", Color(0.50, 0.28, 0.01)], [9900, 1, "SNOWLINE WATER", Color(0.03, 0.14, 0.36)],
			[10450, -1, "SILK ROAD TYRES\nTHEY COME BACK", Color(0.06, 0.06, 0.06)], [11400, 1, "CARAVAN HOTEL\n60 ROOMS, 1 WELL", Color(0.28, 0.10, 0.03)]]:
		var p: Vector3 = land.point(b[0], b[1] * 15.0)
		p.y = land.ground(p)
		hoarding(life._facing(p, land.on(b[0] - 14, 0.0)), b[2], b[3])

func hoarding(t: Transform3D, text: String, back: Color) -> void:
	var parts := []
	for x: float in [-3.6, 0.0, 3.6]:
		parts.append([life._box(0.25, 6.5, 0.25), life._at(x, 2.4, -0.3), GREY])
		parts.append([life._box(0.12, 5.0, 0.12), life._at(x, 2.2, -1.5, Vector3(0.5, 0, 0)), GREY])
	life._one(life._baked(parts), t, 700.0)
	life._words(t * life._at(0, 6.4, 0), text, Vector2(10.0, 4.2), Color(1.0, 0.94, 0.78), back, 600.0)

# ---------------- By the city: farms ----------------
func _farms() -> void:
	var tree: ArrayMesh = life._broadleaf(_rng)
	var to: int = Data.HIGHWAYS[0].y
	for from in range(60, to, 120):
		var at: Array[Transform3D] = []
		var tint: Array[Color] = []
		for i in range(from, mini(from + 120, to), 7):
			for side: float in [-1.0, 1.0]:
				var q: Vector2 = life._flat(land.point(i, side * (14.5 + _rng.randf() * 1.5)))
				if _rng.randf() < 0.75 and land.edge(i, side) < land._half[i] + 0.5:
					at.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.85, 1.35)), life._on(q, -0.2)))
					tint.append(Color.WHITE * _rng.randf_range(0.8, 1.2))
		life._many(tree, at, 620.0, tint)
	var hay: Array[Transform3D] = life._places(90, to - 80, 30.0, 110.0, 4.0, 14, 70.0)
	life._many(life._stack(), hay, 600.0)
	for t: Transform3D in life._places(120, to - 60, 30.0, 90.0, 9.0, 6, 220.0): # a farm, and the well that waters its fields
		life._one(life._mud(Color(0.40, 0.27, 0.17), true), t, 900.0)

# ---------------- By the desert ----------------
func _dry() -> void:
	for t: Transform3D in life._places(9950, 11100, 30.0, 100.0, 9.0, 5, 160.0) + life._places(11150, 12050, 30.0, 100.0, 9.0, 4, 200.0):
		life._one(life._mud(MUD * _rng.randf_range(0.9, 1.2), false), t, 900.0)
	var coat := Color(0.40, 0.25, 0.12)
	var parts := [[life._main_ball(0.62), life._at(0, 1.75, 0).scaled_local(Vector3(0.85, 0.85, 1.7)), coat], [life._main_ball(0.42), life._at(0, 2.3, -0.05), coat * 0.85], [life._pole(0.2, 0.15, 1.2, 6), life._at(0, 1.95, 1.35, Vector3(1.0, 0, 0)), coat], [life._pole(0.15, 0.12, 0.9, 6), life._at(0, 2.5, 1.85, Vector3(0.1, 0, 0)), coat], [life._box(0.22, 0.24, 0.55), life._at(0, 2.95, 2.0, Vector3(0.15, 0, 0)), coat * 0.9]]
	for x: float in [-0.28, 0.28]:
		for z: float in [-0.7, 0.7]:
			parts.append([life._pole(0.09, 0.13, 1.5, 5), life._at(x, 0.72, z), coat * 0.85])
	var camel: ArrayMesh = life._baked(parts)
	for t: Transform3D in life._places(10900, 11500, 18.0, 45.0, 6.0, 1) + life._places(11850, 12100, 18.0, 45.0, 6.0, 1):
		var at: Array[Transform3D] = []
		for k in 6: # a string of them, one behind the other
			var q: Vector2 = life._flat(t * Vector3(-10.0 + k * 4.2, 0, _rng.randf_range(-0.8, 0.8)))
			at.append(Transform3D(t.basis * Basis(Vector3.UP, PI / 2 + _rng.randf_range(-0.15, 0.15)) * _rng.randf_range(0.85, 1.1), life._on(q)))
		life._many(camel, at, 500.0)

# ---------------- The two ends ----------------
func _tunnel() -> void: # the last metres of the tunnel from the city; its hill is in the land, cut open for the road and closed here
	var a: int = land.ENDS
	var b: int = Data.MOUTH
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.40, 0.38, 0.33)
	m.emission_enabled = true
	m.emission = Color(0.05, 0.038, 0.022)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	land._mesh("Tunnel", a, b, [[Vector3(7.0, 5.0, 1), Vector3(7.0, -0.3, 1)], [Vector3(-7.0, -0.3, 1), Vector3(-7.0, 5.0, 1)], [Vector3(3.0, 6.9, 1), Vector3(7.0, 5.0, 1)], [Vector3(-7.0, 5.0, 1), Vector3(-3.0, 6.9, 1)], [Vector3(-3.0, 6.9, 1), Vector3(3.0, 6.9, 1)]], m, &"").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	for i in range(a + 3, b - 2, 5):
		for off: float in [-4.5, 4.5]:
			var bulb: BoxMesh = life._box(0.5, 0.06, 6.0)
			var on := StandardMaterial3D.new()
			on.albedo_color = Color(1.0, 0.90, 0.68)
			on.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			bulb.material = on
			life._one(bulb, life._facing(land.on(i, off, 6.8), land.on(i + 1, off, 6.8)), 400.0)
	var end: Transform3D = life._facing(land.on(a + 1, 0.0), land.on(a + 4, 0.0))
	life._one(life._baked([[life._box(24.0, 8.0, 0.2), life._at(0, 3.4, 0), Color(0.004, 0.004, 0.005)]]), end, 0.0)
	var t: Transform3D = life._facing(land.on(b, 0.0), land.on(b + 3, 0.0))
	var stone := Color(0.21, 0.20, 0.18)
	var parts := [[life._box(23.0, 6.2, 1.2), life._at(0, 9.9, 0), stone], [life._box(56.0, 0.6, 1.8), life._at(0, 13.2, 0), stone * 1.3]]
	for e: float in [-1.0, 1.0]:
		parts.append([life._box(17.0, 17.0, 1.2), life._at(e * 19.5, 4.5, 0), stone])
		parts.append([life._box(0.7, 7.2, 1.7), life._at(e * 11.2, 3.4, 0), stone * 1.3])
	parts.append([life._box(23.0, 0.7, 1.7), life._at(0, 7.1, 0), stone * 1.3])
	life._one(life._baked(parts), t, 0.0).name = "Portal"
	life._words(t * life._at(0, 10.2, 0.66), "LARKHAVEN", Vector2(12.0, 2.2), Color(1.0, 0.95, 0.8), Color(0.02, 0.07, 0.20), 700.0)
	var st := SurfaceTool.new() # grass over the cut
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := []
	for i in range(b, -1, -2):
		var row: Array[Vector3] = []
		for off: float in [27.5, 13.0, 0.0, -13.0, -27.5]:
			var p: Vector3 = land.on(i, off)
			var side: Vector3 = land.on(i, 27.5 if off > 0.0 else -27.5)
			p.y = maxf(land.ground(side) + (1.0 if absf(off) < 20.0 else 0.0), lerpf(land._main._trk_y[b] + 13.0, 0.0, clampf((b - i) / 6.0, 0.0, 1.0)))
			row.append(p)
		rows.append(row)
	for r in rows.size() - 1:
		for c in 4:
			for v: Vector3 in [rows[r][c], rows[r + 1][c], rows[r + 1][c + 1], rows[r][c], rows[r + 1][c + 1], rows[r][c + 1]]:
				st.set_color(Color(0.105, 0.145, 0.042))
				st.add_vertex(v)
	st.index()
	st.generate_normals()
	var turf: StandardMaterial3D = life.paint.duplicate()
	turf.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(turf)
	life._one(st.commit(), Transform3D.IDENTITY, 0.0)

func _gate() -> void: # of the desert: two mud towers and a beam
	var i: int = land._main._trk.size() - land.GATE
	var t: Transform3D = life._facing(land.on(i, 0.0), land.on(i - 4, 0.0))
	var out: float = land._half[i] + 5.2
	var parts := [[life._box(out * 2.0 + 5.0, 2.2, 2.6), life._at(0, 9.4, 0), MUD], [life._box(out * 2.0 + 5.4, 0.4, 3.0), life._at(0, 10.6, 0), MUD * 0.75]]
	for e: float in [-1.0, 1.0]:
		parts.append([life._pole(3.3, 2.4, 15.0, 12), life._at(e * out, 5.5, 0), MUD * 1.1])
		parts.append([life._pole(2.8, 2.8, 0.6, 12), life._at(e * out, 12.6, 0), MUD * 0.75])
		for k in 8:
			var a := k * TAU / 8.0
			parts.append([life._box(0.9, 1.1, 0.5), life._at(e * out + sin(a) * 2.4, 13.4, cos(a) * 2.4, Vector3(0, a, 0)), MUD])
			parts.append([life._pole(0.08, 0.08, 1.0, 5), life._at(e * out + sin(a) * 2.8, 9.0 if k % 2 else 5.5, cos(a) * 2.8, Vector3(PI / 2, a, 0)), life.WOOD])
	life._one(life._baked(parts), t, 0.0).name = "Gate"
	life._words(t * life._at(0, 9.4, 1.36), "THE DESERT", Vector2(12.0, 1.7), Color(1.0, 0.9, 0.65), Color(0.20, 0.06, 0.02), 900.0)
	for e: float in [-1.0, 1.0]:
		life._flags(t * Vector3(e * out, 13.0, 0), t * Vector3(0, 11.0, 0), 0.8)
