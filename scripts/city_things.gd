extends RefCounted
# What stands along the streets, as low-poly models: foot at y = 0, facing +Z. One mesh per kind; a second surface carries
# lettering from the picture of city_signs.gd. How they stand and fall is in city_props.gd.

const Kit := preload("res://scripts/city_kit.gd")
const Signs := preload("res://scripts/city_signs.gd")
const STEEL := Color(0.52, 0.54, 0.55)
const DARK := Color(0.13, 0.14, 0.15)
const WOOD := Color(0.46, 0.31, 0.18)
const CREAM := Color(0.86, 0.82, 0.70)
const FRUIT := [Color(0.80, 0.36, 0.05), Color(0.55, 0.08, 0.06), Color(0.80, 0.62, 0.14), Color(0.42, 0.52, 0.18)]
const MAST := 8.2 # height of the street lamp on a traffic light
const ARM := 8.45      # height of the wires on a power pole...
const WIRES := [-0.8, -0.35, 0.35, 0.8] # ...and where they hang on its arm
const COLUMNS := ["WILLOW ROAD", "MARKET STREET", "CRESCENT ROAD", "KING STREET", "GRAND AVENUE", "GARDEN ROAD", "LAKESIDE DRIVE", "FOUNDRY ROAD"] # names of the streets...
const ROWS := ["HILLCREST ROAD", "CANAL ROAD", "MAPLE ROAD", "SKYWAY BOULEVARD", "LANTERN STREET", "STATION ROAD", "SOUTHGATE ROAD"] # ...from west to east and from north to south

static func model(kind: String, signs: Signs) -> ArrayMesh:
	var g := Kit.Geo.new()
	var text := Kit.Geo.new()
	var of := kind.get_slice(" ", 1) # what there is after the name of the kind
	match kind.get_slice(" ", 0):
		"lamp": _lamp(g, 8.0, [Vector3.BACK])
		"lamp2": _lamp(g, 8.6, [Vector3.RIGHT, Vector3.LEFT])
		"mast": _mast(g, float(of))
		"keep": _keep(g)
		"bin": _bin(g)
		"cone": _cone(g)
		"tree": _tree(g)
		"shade": _shade(g)
		"palm": _palm(g)
		"pole": _pole(g, of != "")
		"bike": _bike(g, [Color(0.50, 0.06, 0.05), Color(0.09, 0.09, 0.10), Color(0.10, 0.18, 0.36)][int(of)])
		"cart": _cart(g, [Color(0.60, 0.16, 0.12), Color(0.12, 0.36, 0.24), Color(0.72, 0.52, 0.18)][int(of)])
		"crates":
			_crate(g, Vector3(-0.24, 0, 0.02), FRUIT[0])
			_crate(g, Vector3(0.25, 0, -0.03), FRUIT[2])
			_crate(g, Vector3(0.03, 0.30, 0.0), FRUIT[1])
		"crate": _crate(g, Vector3.ZERO, FRUIT[0])
		"bench": _bench(g)
		"stop": _stop(g, text, signs)
		"speed":
			_post(g, 2.3)
			g.paint(Color(0.80, 0.80, 0.78))
			g.disc(Vector3(0, 2.0, -0.01), 0.34, Vector3.FORWARD, 14)
			g.paint(Color(0.60, 0.05, 0.05))
			g.disc(Vector3(0, 2.0, 0.045), 0.34, Vector3.BACK, 14)
			g.paint(Color(0.88, 0.88, 0.86))
			g.disc(Vector3(0, 2.0, 0.055), 0.265, Vector3.BACK, 14)
			text.paint(Color(0.88, 0.88, 0.86))
			_write(text, signs, of, Vector3(0, 2.0, 0.065), Vector3.BACK, 0.42, 0.30, Signs.BLACK)
		"name": # of the two streets that meet here, each along its street
			_post(g, 3.1)
			_board(text, signs, ROWS[int(kind.get_slice(" ", 2))], 2.95, Vector3.BACK)
			_board(text, signs, COLUMNS[int(of)], 2.55, Vector3.RIGHT)
	var m := g.mesh()
	if not text.v.is_empty():
		text.mesh(m)
	return m

# ---------------- Pieces ----------------
static func _post(g: Kit.Geo, high: float) -> void:
	g.paint(STEEL)
	g.tube(Vector3(0, -0.1, 0), 0.032, Vector3(0, high, 0), 0.032, 5)

# In the colour last painted.
static func _write(g: Kit.Geo, signs: Signs, text: String, at: Vector3, out: Vector3, wide: float, high: float, ink: int) -> void:
	var r := signs.spot(text)
	wide = minf(wide, high * signs.aspect(text))
	high = wide / signs.aspect(text)
	var x := Vector3.UP.cross(out) * wide * 0.5
	var y := Vector3.UP * high * 0.5
	g.tag = Vector2(ink, 0.35)
	g.quad(at - x - y, at + x - y, at + x + y, at - x + y, out, Vector2(r.position.x, r.end.y), r.end, Vector2(r.end.x, r.position.y), r.position)

static func _board(g: Kit.Geo, signs: Signs, text: String, y: float, out: Vector3) -> void: # read from both sides
	var x := Vector3.UP.cross(out) * 0.95
	for o: Vector3 in [out, -out]:
		var c := Vector3(0, y, 0) + o * 0.04
		g.paint(Color(0.07, 0.27, 0.17))
		g.tag = Vector2(0, 0.35)
		g.quad(c - x - Vector3(0, 0.17, 0), c + x - Vector3(0, 0.17, 0), c + x + Vector3(0, 0.17, 0), c - x + Vector3(0, 0.17, 0), o, Signs.BLANK, Signs.BLANK, Signs.BLANK, Signs.BLANK)
		_write(g, signs, text, c + o * 0.012, o, 1.75, 0.27, Signs.WHITE)

static func _wheel(g: Kit.Geo, at: Vector3, r: float, wide: float) -> void: # upright, rolls along z
	g.paint(DARK * 0.6)
	g.tube(at - Vector3(wide, 0, 0), r, at + Vector3(wide, 0, 0), r, 9)
	for s: float in [-1.0, 1.0]:
		g.paint(DARK * 0.6)
		g.disc(at + Vector3(wide * s, 0, 0), r, Vector3(s, 0, 0), 9)
		g.paint(STEEL * 0.8)
		g.disc(at + Vector3((wide + 0.005) * s, 0, 0), r * 0.62, Vector3(s, 0, 0), 7)

# ---------------- Lamps and signals ----------------
static func _lamp(g: Kit.Geo, h: float, arms: Array) -> void:
	g.paint(Kit.CONCRETE, 0.8)
	g.cube(Vector3(-0.22, -0.2, -0.22), Vector3(0.22, 0.28, 0.22))
	g.paint(DARK * 1.6)
	g.tube(Vector3(0, 0.2, 0), 0.13, Vector3(0, 1.3, 0), 0.12, 8)
	g.paint(STEEL)
	g.tube(Vector3(0, 1.3, 0), 0.095, Vector3(0, h - 0.4, 0), 0.055, 8)
	for d: Vector3 in arms:
		_arm(g, h, d)

static func _arm(g: Kit.Geo, h: float, d: Vector3) -> void: # with the lamp at its end
	g.paint(STEEL)
	g.tube(Vector3(0, h - 0.55, 0), 0.05, d * 0.8 + Vector3(0, h - 0.12, 0), 0.045)
	g.tube(d * 0.8 + Vector3(0, h - 0.12, 0), 0.045, d * 1.9 + Vector3(0, h, 0), 0.04)
	var s := d.cross(Vector3.UP).abs() * 0.17
	var lo := d * 1.75 + Vector3(0, h - 0.05, 0) - s
	var hi := d * 2.5 + Vector3(0, h + 0.09, 0) + s
	g.paint(STEEL * 0.8)
	g.cube(lo.min(hi), lo.max(hi))
	g.paint(Color(0.93, 0.92, 0.85))
	var a := (lo.min(hi)) + Vector3(0.05, -0.01, 0.05)
	var b := (lo.max(hi)) - Vector3(0.05, 0, 0.05)
	g.flat(Rect2(a.x, a.z, b.x - a.x, b.z - a.z), a.y, Vector3.DOWN)

static func _mast(g: Kit.Geo, reach: float) -> void:
	g.paint(Kit.CONCRETE, 0.8)
	g.cube(Vector3(-0.28, -0.2, -0.28), Vector3(0.28, 0.12, 0.28))
	for band in 6: # painted like the kerbs up to eye level
		g.paint(Color(0.85, 0.68, 0.10) if band % 2 else DARK)
		g.tube(Vector3(0, 0.1 + band * 0.3, 0), 0.115, Vector3(0, 0.4 + band * 0.3, 0), 0.115)
	g.paint(STEEL)
	g.tube(Vector3(0, 1.9, 0), 0.11, Vector3(0, MAST - 0.5, 0), 0.06, 8)
	_arm(g, MAST, Vector3.LEFT) # a crossing is where light is needed most
	g.tube(Vector3(0, 5.75, 0), 0.075, Vector3(-reach - 0.35, 5.95, 0), 0.045)
	g.tube(Vector3(0, 4.6, 0), 0.04, Vector3(-1.5, 5.78, 0), 0.035)
	_head(g, Vector3(-reach, 5.75, 0))
	if reach > 5.0:
		_head(g, Vector3(-reach * 0.5, 5.75, 0))
	_head(g, Vector3(0, 3.1, 0.16))
	g.paint(DARK * 1.8, 0.8) # control box
	g.cube(Vector3(0.35, -0.1, -0.35), Vector3(0.8, 1.15, 0.05))

static func _head(g: Kit.Geo, c: Vector3) -> void: # box of a traffic light, facing +z; its lamps are drawn by city_signals.gd
	g.paint(Color(0.80, 0.64, 0.10))
	g.cube(c + Vector3(-0.30, -0.74, -0.03), c + Vector3(0.30, 0.74, 0.0))
	g.paint(DARK * 0.6)
	g.cube(c + Vector3(-0.23, -0.67, -0.12), c + Vector3(0.23, 0.67, 0.14))
	for k in 3: # hoods
		var y := 0.42 * (1 - k)
		for up: Vector3 in [Vector3.UP, Vector3.DOWN]:
			g.quad(c + Vector3(-0.19, y + 0.19, 0.14), c + Vector3(0.19, y + 0.19, 0.14), c + Vector3(0.17, y + 0.16, 0.36), c + Vector3(-0.17, y + 0.16, 0.36), up)

static func _keep(g: Kit.Geo) -> void: # keep to the right of this
	for band in 4:
		g.paint(Color(0.85, 0.68, 0.10) if band % 2 else DARK)
		g.tube(Vector3(0, band * 0.25, 0), 0.09, Vector3(0, 0.25 + band * 0.25, 0), 0.09)
	g.paint(STEEL)
	g.tube(Vector3(0, 1.0, 0), 0.035, Vector3(0, 1.75, 0), 0.035)
	g.paint(Color(0.85, 0.86, 0.86))
	g.disc(Vector3(0, 1.7, 0.05), 0.36, Vector3.BACK, 16)
	g.disc(Vector3(0, 1.7, 0.02), 0.36, Vector3.FORWARD, 16)
	g.paint(Color(0.06, 0.22, 0.52))
	g.disc(Vector3(0, 1.7, 0.06), 0.32, Vector3.BACK, 16)
	g.paint(Color(0.93, 0.93, 0.92)) # arrow down to the right, as the driver sees it
	var tip := Vector3(0.18, 1.52, 0.07)
	var along := Vector3(-0.72, 0.69, 0)
	var wide := Vector3(0.69, 0.72, 0)
	g.quad(tip + along * 0.18 - wide * 0.045, tip + along * 0.18 + wide * 0.045, tip + along * 0.5 + wide * 0.045, tip + along * 0.5 - wide * 0.045, Vector3.BACK)
	g.quad(tip, tip + along * 0.2 + wide * 0.14, tip + along * 0.2 - wide * 0.14, tip + along * 0.2 - wide * 0.14, Vector3.BACK)

static func _pole(g: Kit.Geo, transformer: bool) -> void: # concrete, for the electricity
	g.paint(Kit.CONCRETE * 1.15, 0.8)
	g.tube(Vector3(0, -0.2, 0), 0.17, Vector3(0, 9.0, 0), 0.09, 6)
	g.paint(DARK * 1.4)
	g.cube(Vector3(-0.95, ARM - 0.16, -0.05), Vector3(0.95, ARM - 0.06, 0.05))
	g.paint(Color(0.42, 0.22, 0.14))
	for x: float in WIRES:
		g.tube(Vector3(x, ARM - 0.06, 0), 0.035, Vector3(x, ARM + 0.06, 0), 0.03, 4)
	if transformer:
		g.paint(STEEL * 0.8)
		g.cube(Vector3(-0.45, 5.6, 0.14), Vector3(0.45, 6.7, 0.72))
		g.paint(STEEL * 0.6)
		g.cube(Vector3(-0.6, 5.5, -0.25), Vector3(0.6, 5.6, 0.8))
		g.paint(Color(0.42, 0.22, 0.14))
		for x: float in [-0.28, 0.0, 0.28]:
			g.tube(Vector3(x, 6.7, 0.42), 0.05, Vector3(x, 7.0, 0.42), 0.035, 5)

# ---------------- On the footpaths ----------------
static func _bin(g: Kit.Geo) -> void:
	g.paint(DARK)
	g.tube(Vector3(0, -0.05, 0), 0.05, Vector3(0, 0.3, 0), 0.05)
	g.paint(Color(0.10, 0.34, 0.22), 0.8)
	g.tube(Vector3(0, 0.2, 0), 0.22, Vector3(0, 0.85, 0), 0.29, 10)
	g.paint(DARK)
	g.disc(Vector3(0, 0.80, 0), 0.28, Vector3.UP, 10)
	g.paint(Color(0.80, 0.80, 0.78))
	g.tube(Vector3(0, 0.80, 0), 0.30, Vector3(0, 0.90, 0), 0.30, 10)

static func _cone(g: Kit.Geo) -> void:
	g.paint(DARK)
	g.cube(Vector3(-0.19, 0.0, -0.19), Vector3(0.19, 0.04, 0.19))
	for e: Array in [[0.15, 0.04, 0.105, 0.28, 0], [0.105, 0.28, 0.07, 0.46, 1], [0.07, 0.46, 0.02, 0.72, 0]]:
		g.paint(Color(0.86, 0.86, 0.84) if e[4] else Color(0.80, 0.30, 0.06))
		g.lathe(Vector2.ZERO, [Vector2(e[0], e[1]), Vector2(e[2], e[3])], 8)

static func _bench(g: Kit.Geo) -> void:
	g.paint(WOOD)
	g.cube(Vector3(-0.85, 0.40, -0.02), Vector3(0.85, 0.46, 0.44))
	g.cube(Vector3(-0.85, 0.56, -0.12), Vector3(0.85, 0.90, -0.06))
	g.paint(DARK)
	for x: float in [-0.7, 0.7]:
		g.cube(Vector3(x - 0.04, 0, -0.10), Vector3(x + 0.04, 0.40, 0.40))
		g.cube(Vector3(x - 0.04, 0.40, -0.12), Vector3(x + 0.04, 0.88, -0.06))

static func _stop(g: Kit.Geo, text: Kit.Geo, signs: Signs) -> void: # bus shelter; its back is at z = 0
	g.paint(DARK * 1.5)
	for x: float in [-1.9, 1.9]:
		g.cube(Vector3(x - 0.05, 0, 0.0), Vector3(x + 0.05, 2.5, 0.10))
		g.cube(Vector3(x - 0.03, 2.38, 0.0), Vector3(x + 0.03, 2.5, 1.5))
	g.paint(Color(0.10, 0.34, 0.26))
	g.cube(Vector3(-2.1, 2.5, -0.1), Vector3(2.1, 2.62, 1.65))
	g.paint(CREAM)
	g.cube(Vector3(-1.85, 0.45, 0.03), Vector3(1.85, 2.3, 0.07))
	g.paint(WOOD)
	g.cube(Vector3(-1.4, 0.42, 0.14), Vector3(0.7, 0.48, 0.55))
	g.paint(DARK)
	for x: float in [-1.2, 0.5]:
		g.cube(Vector3(x - 0.04, 0, 0.2), Vector3(x + 0.04, 0.42, 0.5))
	text.paint(Color(0.10, 0.34, 0.26))
	for o: float in [1.0, -1.0]: # what it says over the seats, and behind them
		_write(text, signs, "BUS STOP", Vector3(0, 2.56, 1.66 if o > 0.0 else -0.11), Vector3(0, 0, o), 1.6, 0.13, Signs.WHITE)
	text.paint(CREAM)
	_write(text, signs, "LARK TEA", Vector3(0.0, 1.45, 0.08), Vector3.BACK, 2.6, 0.55, Signs.RED)

static func _crate(g: Kit.Geo, at: Vector3, fruit: Color) -> void:
	g.paint(WOOD * 1.25, 0.7)
	g.cube(at + Vector3(-0.22, 0, -0.17), at + Vector3(0.22, 0.29, 0.17))
	g.paint(fruit)
	g.flat(Rect2(at.x - 0.19, at.z - 0.14, 0.38, 0.28), at.y + 0.295)

static func _cart(g: Kit.Geo, cloth: Color) -> void: # a fruit seller's
	for x: float in [-0.62, 0.62]:
		for z: float in [-0.44, 0.44]:
			_wheel(g, Vector3(x, 0.27, z), 0.27, 0.02)
			g.paint(WOOD * 0.8)
			g.tube(Vector3(x * 1.25, 0.72, z), 0.022, Vector3(x * 1.25, 1.95 if z < 0.0 else 1.75, z), 0.022, 4)
	g.paint(WOOD, 0.8)
	g.cube(Vector3(-0.85, 0.58, -0.52), Vector3(0.85, 0.74, 0.52))
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for k in 6:
		var c: Color = FRUIT[(k * 3) % 4]
		g.blob(Vector3(-0.56 + 0.56 * (k % 3), 0.76, -0.24 + 0.48 * (k / 3)), 0.27, 0.62, c * 0.6, c * 1.15, rng, 6, 3)
	for k in 4: # stripes
		var a := Vector3(-0.95 + 0.475 * k, 1.97, -0.6)
		var b := Vector3(-0.95 + 0.475 * k, 1.72, 0.75)
		var w := Vector3(0.475, 0, 0)
		g.paint(cloth if k % 2 else Color(0.82, 0.80, 0.74))
		for up: Vector3 in [Vector3.UP, Vector3.DOWN]:
			g.quad(b, b + w, a + w, a, up)
		g.quad(b - Vector3(0, 0.16, 0), b + w - Vector3(0, 0.16, 0), b + w, b, Vector3.BACK)

static func _bike(g: Kit.Geo, paint: Color) -> void:
	for z: float in [-0.62, 0.62]:
		_wheel(g, Vector3(0, 0.29, z), 0.29, 0.04)
	g.paint(STEEL * 0.7)
	g.cube(Vector3(-0.11, 0.26, -0.14), Vector3(0.11, 0.55, 0.20))
	g.tube(Vector3(0.13, 0.30, 0.1), 0.03, Vector3(0.13, 0.36, -0.75), 0.045, 5)
	g.paint(paint)
	g.cube(Vector3(-0.12, 0.60, 0.02), Vector3(0.12, 0.82, 0.42))
	g.cube(Vector3(-0.09, 0.52, -0.55), Vector3(0.09, 0.66, 0.02))
	g.paint(DARK)
	g.cube(Vector3(-0.12, 0.70, -0.70), Vector3(0.12, 0.79, 0.04))
	g.paint(STEEL)
	for x: float in [-0.07, 0.07]:
		g.tube(Vector3(x, 0.29, 0.62), 0.022, Vector3(x, 0.95, 0.38), 0.022, 4)
	g.paint(DARK)
	g.tube(Vector3(-0.33, 1.0, 0.30), 0.018, Vector3(0.33, 1.0, 0.30), 0.018, 4)
	g.paint(Color(0.86, 0.86, 0.80))
	g.cube(Vector3(-0.08, 0.80, 0.44), Vector3(0.08, 0.94, 0.56))

# ---------------- Trees ----------------
static func _tree(g: Kit.Geo) -> void:
	g.paint(Color(0.33, 0.25, 0.17), 0.7)
	g.tube(Vector3(0, -0.2, 0), 0.25, Vector3(0.1, 3.2, 0.05), 0.16)
	g.tube(Vector3(0.1, 3.1, 0.05), 0.15, Vector3(0.9, 5.2, 0.3), 0.08, 5)
	g.tube(Vector3(0.1, 3.1, 0.05), 0.14, Vector3(-0.8, 5.1, -0.4), 0.08, 5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for e: Array in [[Vector3(0, 7.0, 0), 1.9], [Vector3(1.3, 5.9, 0.5), 1.35], [Vector3(-1.2, 5.8, -0.6), 1.45], [Vector3(0.2, 6.0, -1.3), 1.25], [Vector3(-0.3, 5.9, 1.3), 1.3]]:
		var big: bool = e[1] > 1.5
		g.blob(e[0], e[1], 0.78, Color(0.10, 0.20, 0.06), Color(0.36, 0.50, 0.17), rng, 7 if big else 6, 4 if big else 3)

static func _shade(g: Kit.Geo) -> void: # what throws the shadow of a tree: simpler, and inside its leaves
	g.tube(Vector3(0, -0.2, 0), 0.22, Vector3(0.1, 4.8, 0.05), 0.16, 3)
	var rng := RandomNumberGenerator.new()
	for e: Array in [[Vector3(0, 6.9, 0), 1.75], [Vector3(1.0, 5.9, 0.7), 1.5], [Vector3(-0.9, 5.8, -0.7), 1.6]]:
		g.blob(e[0], e[1], 0.75, Color.BLACK, Color.BLACK, rng, 6, 3)

static func _palm(g: Kit.Geo) -> void:
	g.paint(Color(0.45, 0.37, 0.27), 0.8)
	var from := Vector3(0, -0.2, 0)
	for k in 4:
		var to := Vector3(0.05 * (k + 1) * (k + 1), 1.75 * (k + 1), 0)
		g.tube(from, 0.21 - k * 0.025, to, 0.185 - k * 0.025)
		from = to
	for k in 11:
		var a := TAU * k / 11.0 + (0.2 if k % 2 else 0.0)
		var d := Vector3(cos(a), 0, sin(a))
		var s := Vector3(-d.z, 0, d.x)
		var rise := 0.9 if k % 2 else 0.35
		var p := [from, from + d * 1.2 + Vector3(0, rise, 0), from + d * 2.4 + Vector3(0, rise * 0.6 - 0.25, 0), from + d * 3.2 + Vector3(0, rise * 0.2 - 1.3, 0)]
		for e in 3:
			var w0: float = [0.10, 0.42, 0.36][e]
			var w1: float = [0.42, 0.36, 0.04][e]
			for side: float in [-1.0, 1.0]: # two halves that hang a little: a keel in the middle
				g.paint(Color(0.24, 0.40, 0.14) if side > 0.0 else Color(0.30, 0.47, 0.17), 0.8)
				for up: float in [1.0, -1.0]: # seen from below too
					g.quad(p[e], p[e + 1], p[e + 1] + s * w1 * side - Vector3(0, w1 * 0.45, 0), p[e] + s * w0 * side - Vector3(0, w0 * 0.45, 0), (Vector3.UP + s * side * 0.3) * up)

# ---------------- Wires ----------------
# From one pole to the next: 1 long (z), hanging 1 deep in the middle; stretched to fit. NORMAL is the way it runs.
static func wires() -> ArrayMesh:
	var g := Kit.Geo.new()
	for x: float in WIRES:
		for k in 8:
			var i := g.v.size()
			for e: Array in [[k / 8.0, -1.0], [k / 8.0, 1.0], [(k + 1) / 8.0, 1.0], [(k + 1) / 8.0, -1.0]]:
				var t: float = e[0]
				g.v.append(Vector3(x, -4.0 * t * (1.0 - t), t))
				g.n.append(Vector3(0, 8.0 * t - 4.0, 1).normalized())
				g.uv.append(Vector2(e[1], 0))
				g.uv2.append(Vector2.ZERO)
				g.col.append(Color.WHITE)
			g.idx.append_array([i, i + 1, i + 2, i, i + 2, i + 3])
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
varying float seen;
void vertex() { // a ribbon turned to the camera, never thinner than a pixel: farther away it is fainter instead
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 d = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float wide = max(0.011, -p.z / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y));
	seen = 0.011 / wide;
	VERTEX = p + normalize(cross(d, p)) * UV.x * wide;
}
void fragment() {
	ALBEDO = vec3(0.012);
	ALPHA = min(seen * 1.4, 0.95);
}
"""
	var mesh := g.mesh()
	mesh.surface_set_material(0, m)
	return mesh
