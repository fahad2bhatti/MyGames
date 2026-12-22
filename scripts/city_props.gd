extends "res://scripts/city_kit.gd"
# What stands beside the streets: lamps, the posts of the traffic lights, signs, bins, trees. Drawn with multimeshes.
# Hitting a post: it takes a fixed energy to break it off its foot. A car that brings less is stopped by it as by a wall. A
# faster one loses that energy and what it takes to push the post along, is turned if it was hit off centre, and the post
# flies off as a loose body. Broken posts stand again after a restart, or once the car is far away.

const Signals := preload("res://scripts/city_signals.gd")
const KINDS := { # r: radius of the foot, h: height, mass: kg, hold: J that breaks it (INF: never), far: m it is drawn to
	"lamp": {r = 0.13, h = 8.0, mass = 130.0, hold = 95e3, far = 480.0},
	"lamp2": {r = 0.13, h = 8.6, mass = 170.0, hold = INF, far = 480.0},
	"mast": {r = 0.15, h = 6.4, mass = 180.0, hold = 110e3, far = 420.0},
	"keep": {r = 0.08, h = 2.0, mass = 20.0, hold = INF, far = 160.0},
	"bin": {r = 0.30, h = 1.0, mass = 35.0, hold = 3e3, far = 130.0},
	"tree": {r = 0.25, h = 8.5, mass = 900.0, hold = INF, far = 420.0},
	"palm": {r = 0.22, h = 9.0, mass = 900.0, hold = INF, far = 420.0},
}
const STRUCK := 0.6     # m above the ground: where a bumper meets a post
const TWIST := 0.35     # share of the turning kick that gets past the driver and the tyres
const BACK := 170.0     # m: a broken post stands again when the car is this far away
const CELL := 8.0
const STEEL := Color(0.52, 0.54, 0.55)
const DARK := Color(0.13, 0.14, 0.15)
const WARM := Color(1.0, 0.76, 0.42)

class Thing:
	var kind: String
	var spec: Dictionary
	var at: Vector2
	var xf: Transform3D
	var draws: Array[Array] = [] # [MultiMesh, instance, its transform]
	var shape := -1              # in _posts; -1 = behind a wall, no car gets there
	var light := []              # for a traffic light: [crossing, direction of travel]
	var loose: RigidBody3D

var signals: Signals
var things: Array[Thing] = []
var _meshes := {}
var _posts: StaticBody3D
var _cells := {}                # cell -> things in it that can be hit
var _down: Array[Thing] = []
var _was := Vector3.INF
var _night: Array[Node3D] = []
var _rng := RandomNumberGenerator.new()

func build(main: Node) -> void:
	_main = main
	_high = Gfx.high()
	_rng.seed = 11
	_posts = body("Posts", &"solid")
	for s in Plan.streets():
		_beside(s)
	_crossings()
	for b in Plan.blocks(): # a bin on each side of a block
		var r := b.rect.grow(-0.75)
		for e: Array in [[r.position, Vector2(r.end.x, r.position.y)], [Vector2(r.end.x, r.position.y), r.end], [r.end, Vector2(r.position.x, r.end.y)], [Vector2(r.position.x, r.end.y), r.position]]:
			put("bin", (e[0] as Vector2).lerp(e[1], _rng.randf_range(0.2, 0.8)), Vector2.RIGHT)
	_draw_all()

# hit: a car can get at it. light: see Thing.
func put(kind: String, at: Vector2, facing: Vector2, y := Plan.KERB, hit := true, size := 1.0, light := []) -> Thing:
	var t := Thing.new()
	t.kind = kind
	t.spec = KINDS[kind.get_slice(" ", 0)]
	t.at = at
	t.light = light
	t.xf = Transform3D(Basis(Vector3(facing.y, 0, -facing.x), Vector3.UP, up(facing)).scaled(Vector3.ONE * size), up(at, y))
	if hit:
		var foot := ConvexPolygonShape3D.new()
		var pts := PackedVector3Array()
		for q in circle(at, t.spec.r, 8):
			pts.append(up(q, -0.2))
			pts.append(up(q, minf(t.spec.h, 3.5)))
		foot.points = pts
		t.shape = _posts.create_shape_owner(_posts)
		_posts.shape_owner_add_shape(t.shape, foot)
		var c := Vector2i((at / CELL).floor())
		if not _cells.has(c):
			_cells[c] = [] as Array[Thing]
		_cells[c].append(t)
	things.append(t)
	return t

# ---------------- Where they stand ----------------
func _along(s: Plan.Street, every: float, then: Callable, shift := 0.0) -> void:
	var room := s.length - 2.0 * (Plan.NOSE + 4.0)
	var n := maxi(1, roundi(room / every))
	for k in n:
		then.call(Plan.NOSE + 4.0 + room * (k + 0.5) / n + shift, k)

func _beside(s: Plan.Street) -> void:
	var side := s.at(0, 1) - s.at(0, 0)
	var tree := func(kind: String, u: float, v: float) -> void:
		put(kind, s.at(u + _rng.randf_range(-1.0, 1.0), v), Vector2.from_angle(_rng.randf() * TAU), 0.15, false, _rng.randf_range(0.9, 1.15))
	match s.kind:
		"S":
			_along(s, 32.0, func(u: float, _k: int) -> void: put("lamp2", s.at(u, 0), s.dir, 0.2, false))
		"A":
			_along(s, 32.0, func(u: float, _k: int) -> void: put("lamp2", s.at(u, 0), s.dir, 0.2, false))
			_along(s, 16.0, func(u: float, _k: int) -> void: tree.call("palm", u, 0.0), 8.0)
		"K":
			for v: float in [-7.3, 7.3]:
				_along(s, 13.0, func(u: float, _k: int) -> void: tree.call("tree", u, v), signf(v) * 2.5)
			for v: float in [-1.0, 1.0]:
				_along(s, 34.0, func(u: float, _k: int) -> void: put("lamp", s.at(u, v * (s.spec.half + 0.7)), -side * v))
		"F":
			for v: float in [-1.0, 1.0]:
				_along(s, 34.0, func(u: float, _k: int) -> void: put("lamp", s.at(u, v * (s.spec.half + 0.7)), -side * v))
		"L":
			_along(s, 30.0, func(u: float, k: int) -> void:
				var v := 1.0 if k % 2 else -1.0
				put("lamp", s.at(u, v * (s.spec.half + 0.6)), -side * v))
	if s.spec.mid > 0.0 and s.kind != "F": # keep right of the island
		put("keep", s.at(Plan.NOSE + 0.45 * s.spec.mid, 0), -s.dir, 0.2, false)
		put("keep", s.at(s.length - Plan.NOSE - 0.45 * s.spec.mid, 0), s.dir, 0.2, false)

func _crossings() -> void:
	for v: float in [-1.0, 1.0]: # on the flyover, in the parapet
		var x: float = Plan.FLY_X[0] + 24.0 + 8.0 * v
		while x < Plan.FLY_X[3] - 16.0:
			put("lamp", Vector2(x, Plan.FLY_Z + v * (Plan.FLY_HALF + 0.24)), Vector2(0, -v), Plan.deck(x) + 0.45, false)
			x += 32.0
	for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]:
		put("lamp", Plan.node(Plan.CHOWK) + d * 21.4, -d.normalized())
	var lights := []
	for j in Plan.ROWS.size():
		for i in Plan.COLS.size():
			var c := Vector2i(i, j)
			if not Plan.lights(c):
				continue
			var k := Plan.arms(c)
			if c == Plan.GATE:
				k[2] = "S" # the highway
			var b := Plan.box(c)
			for a in 4: # one light for each street that comes in, on the far right corner
				if k[(a + 2) % 4] == ".":
					continue
				var go: Vector2 = [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)][a]
				var right := Vector2(-go.y, go.x)
				var ahead := absf(b.dot(go)) + (2.6 if k[a] != "." else 0.9)
				var out := absf(b.dot(right)) + (2.6 if k[(a + 1) % 4] != "." else 0.9)
				var lanes: Array = Plan.KINDS[k[(a + 2) % 4]].lanes
				var reach := snappedf(out - (lanes[0] + lanes[-1]) * 0.5, 0.5)
				var t := put("mast %.1f" % reach, Plan.node(c) + go * ahead + right * out, -go, Plan.KERB, true, 1.0, [c, go])
				var places: Array[Vector3] = [Vector3(-reach, 5.75, 0.17), Vector3(0, 3.1, 0.33)]
				if reach > 5.0:
					places.append(Vector3(-reach * 0.5, 5.75, 0.17))
				lights.append([c, go, t.xf, places])
	signals = Signals.new()
	signals.name = "Signals"
	add_child(signals)
	signals.build(_main, lights)

# ---------------- What they look like ----------------
func _model(kind: String) -> Mesh:
	if _meshes.has(kind):
		return _meshes[kind]
	var g := Geo.new()
	match kind.get_slice(" ", 0):
		"lamp", "lamp2":
			var h: float = KINDS[kind].h
			g.paint(CONCRETE, 0.8)
			g.cube(Vector3(-0.22, -0.2, -0.22), Vector3(0.22, 0.28, 0.22))
			g.paint(DARK * 1.6)
			g.tube(Vector3(0, 0.2, 0), 0.13, Vector3(0, 1.3, 0), 0.12, 8)
			g.paint(STEEL)
			g.tube(Vector3(0, 1.3, 0), 0.095, Vector3(0, h - 0.4, 0), 0.055, 8)
			for d: Vector3 in ([Vector3.BACK] if kind == "lamp" else [Vector3.RIGHT, Vector3.LEFT]):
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
		"mast":
			var reach := float(kind.get_slice(" ", 1))
			g.paint(CONCRETE, 0.8)
			g.cube(Vector3(-0.28, -0.2, -0.28), Vector3(0.28, 0.12, 0.28))
			for band in 6: # painted like the kerbs up to eye level
				g.paint(Color(0.85, 0.68, 0.10) if band % 2 else DARK)
				g.tube(Vector3(0, 0.1 + band * 0.3, 0), 0.115, Vector3(0, 0.4 + band * 0.3, 0), 0.115, 8)
			g.paint(STEEL)
			g.tube(Vector3(0, 1.9, 0), 0.11, Vector3(0, 6.4, 0), 0.08, 8)
			g.tube(Vector3(0, 5.75, 0), 0.075, Vector3(-reach - 0.35, 5.95, 0), 0.045)
			g.tube(Vector3(0, 4.6, 0), 0.04, Vector3(-1.5, 5.78, 0), 0.035)
			_head(g, Vector3(-reach, 5.75, 0))
			if reach > 5.0:
				_head(g, Vector3(-reach * 0.5, 5.75, 0))
			_head(g, Vector3(0, 3.1, 0.16))
			g.paint(DARK * 1.8, 0.8) # control box
			g.cube(Vector3(0.35, -0.1, -0.35), Vector3(0.8, 1.15, 0.05))
		"keep":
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
		"bin":
			g.paint(DARK)
			g.tube(Vector3(0, -0.05, 0), 0.05, Vector3(0, 0.3, 0), 0.05)
			g.paint(Color(0.10, 0.34, 0.22), 0.8)
			g.tube(Vector3(0, 0.2, 0), 0.22, Vector3(0, 0.85, 0), 0.29, 10)
			g.disc(Vector3(0, 0.2, 0), 0.22, Vector3.DOWN, 10)
			g.paint(DARK)
			g.disc(Vector3(0, 0.80, 0), 0.28, Vector3.UP, 10)
			g.paint(Color(0.80, 0.80, 0.78))
			g.tube(Vector3(0, 0.80, 0), 0.30, Vector3(0, 0.90, 0), 0.30, 10)
		"tree":
			var bark := Color(0.33, 0.25, 0.17)
			g.paint(bark, 0.7)
			g.tube(Vector3(0, -0.2, 0), 0.25, Vector3(0.1, 3.2, 0.05), 0.16)
			g.tube(Vector3(0.1, 3.1, 0.05), 0.15, Vector3(0.9, 5.2, 0.3), 0.08, 5)
			g.tube(Vector3(0.1, 3.1, 0.05), 0.14, Vector3(-0.8, 5.1, -0.4), 0.08, 5)
			var rng := RandomNumberGenerator.new()
			rng.seed = 5
			for e: Array in [[Vector3(0, 7.0, 0), 1.9], [Vector3(1.3, 5.9, 0.5), 1.35], [Vector3(-1.2, 5.8, -0.6), 1.45], [Vector3(0.2, 6.0, -1.3), 1.25], [Vector3(-0.3, 5.9, 1.3), 1.3]]:
				g.blob(e[0], e[1], 0.78, Color(0.10, 0.20, 0.06), Color(0.36, 0.50, 0.17), rng)
		"palm":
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
						g.quad(p[e], p[e + 1], p[e + 1] + s * w1 * side - Vector3(0, w1 * 0.45, 0), p[e] + s * w0 * side - Vector3(0, w0 * 0.45, 0), Vector3.UP + s * side * 0.3)
	var m := g.mesh()
	var paint := painted(0.7)
	if kind == "palm":
		paint.cull_mode = BaseMaterial3D.CULL_DISABLED # leaves
	m.surface_set_material(0, paint)
	_meshes[kind] = m
	return m

func _head(g: Geo, c: Vector3) -> void: # box of a traffic light, facing +z; its lamps are drawn by city_signals.gd
	g.paint(Color(0.80, 0.64, 0.10))
	g.cube(c + Vector3(-0.30, -0.74, -0.03), c + Vector3(0.30, 0.74, 0.0))
	g.paint(DARK * 0.6)
	g.cube(c + Vector3(-0.23, -0.67, -0.12), c + Vector3(0.23, 0.67, 0.14))
	for k in 3: # dark glass and a hood each
		var y := 0.42 * (1 - k)
		g.paint([Color(0.24, 0.03, 0.03), Color(0.26, 0.15, 0.02), Color(0.02, 0.20, 0.08)][k])
		g.disc(c + Vector3(0, y, 0.145), 0.16, Vector3.BACK, 10)
		g.paint(DARK * 0.6)
		g.quad(c + Vector3(-0.19, y + 0.19, 0.14), c + Vector3(0.19, y + 0.19, 0.14), c + Vector3(0.17, y + 0.16, 0.36), c + Vector3(-0.17, y + 0.16, 0.36), Vector3.UP)
		g.quad(c + Vector3(-0.19, y + 0.19, 0.14), c + Vector3(0.19, y + 0.19, 0.14), c + Vector3(0.17, y + 0.16, 0.36), c + Vector3(-0.17, y + 0.16, 0.36), Vector3.DOWN)

func _draw_all() -> void:
	var lots := {}
	for t in things:
		var key := [t.kind, Vector2i((t.at / CHUNK).floor())]
		if not lots.has(key):
			lots[key] = [] as Array[Thing]
		lots[key].append(t)
	var bulb := QuadMesh.new()
	bulb.size = Vector2(1.6, 1.6)
	bulb.material = _glow(BaseMaterial3D.BILLBOARD_ENABLED, 1.0)
	var pool := PlaneMesh.new() # light on the street under a lamp
	pool.size = Vector2(15, 15)
	pool.material = _glow(BaseMaterial3D.BILLBOARD_DISABLED, 0.32)
	for key: Array in lots:
		var lot: Array[Thing] = lots[key]
		var far: float = lot[0].spec.far * (1.0 if _high else 0.6)
		var kind: String = key[0]
		_instances(_model(kind), lot, [Transform3D.IDENTITY], far)
		if kind.begins_with("lamp"):
			var h: float = lot[0].spec.h
			var heads: Array = [Vector3(0, h, 2.1)] if kind == "lamp" else [Vector3(2.1, h, 0), Vector3(-2.1, h, 0)]
			for e: Array in [[bulb, 0.15], [pool, h - 0.03]]:
				var mi := _instances(e[0], lot, heads.map(func(p: Vector3) -> Transform3D: return Transform3D(Basis.IDENTITY, p * Vector3(1.0 if e[1] < 1.0 else 1.9, 1, 1.0 if e[1] < 1.0 else 1.9) - Vector3(0, e[1], 0))), far)
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.visible = false
				_night.append(mi)

# One multimesh for a lot of things of the same kind; `on`: where on each thing the mesh goes.
func _instances(mesh: Mesh, lot: Array[Thing], on: Array, far: float) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = lot.size() * on.size()
	var i := 0
	for t in lot:
		for x: Transform3D in on:
			var xf := t.xf * x
			mm.set_instance_transform(i, xf)
			t.draws.append([mm, i, xf])
			i += 1
	var mi := MultiMeshInstance3D.new()
	mi.name = "Things"
	mi.multimesh = mm
	mi.visibility_range_end = far + 150.0 # the distance is measured to the middle of the lot
	add_child(mi)
	return mi

func _glow(turn: BaseMaterial3D.BillboardMode, strength: float) -> StandardMaterial3D: # soft round light, added to what is behind it
	var g := GradientTexture2D.new()
	g.gradient = Gradient.new()
	g.gradient.colors = PackedColorArray([WARM, Color.BLACK])
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(0.5, 0.0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = turn
	m.albedo_texture = g
	m.albedo_color = Color(strength, strength, strength)
	return m

func set_headlights(on: bool) -> void: # called by weather.gd
	for n in _night:
		n.visible = on

func _ready() -> void:
	add_to_group(&"headlights")

# ---------------- Hits ----------------
func _physics_process(delta: float) -> void:
	var car: RigidBody3D = _main.car
	var p := car.global_position - global_position
	var jumped := p.distance_to(_was) > 4.0 # restarted, or put back on the road
	_was = p
	for t: Thing in _down.duplicate():
		if jumped or t.at.distance_to(Vector2(p.x, p.z)) > BACK:
			_stand(t)
	var c := Vector2i((Vector2(p.x, p.z) / CELL).floor())
	for x in range(c.x - 1, c.x + 2):
		for z in range(c.y - 1, c.y + 2):
			for t: Thing in _cells.get(Vector2i(x, z), []):
				if t.loose == null and p.y < t.spec.h and t.spec.hold < INF:
					_meet(t, car, p, delta)

# Will the car touch this post in the next step, and hard enough to break it? This has to be known before the physics step:
# afterwards the standing post has already stopped the car.
func _meet(t: Thing, car: RigidBody3D, p: Vector3, delta: float) -> void:
	var b := car.global_basis
	var left := Vector2(b.x.x, b.x.z)
	var ahead := Vector2(b.z.x, b.z.z)
	var go := Vector2(car.linear_velocity.x, car.linear_velocity.z)
	var arm := t.at - Vector2(p.x, p.z)
	var q := Vector2(arm.dot(left), arm.dot(ahead))     # where the post is, seen from the car...
	var w := Vector2(go.dot(left), go.dot(ahead))       # ...and how fast it comes closer
	var hull_: Vector2 = Vector2(1.1, 2.75) + Vector2.ONE * t.spec.r # half of the car's, see car.gd
	var next := (q - w * delta * 1.5).abs() - hull_
	if next.x > 0.0 or next.y > 0.0:
		return
	var gap := q.abs() - hull_
	var end_on := gap.y / maxf(absf(w.y), 0.01) > gap.x / maxf(absf(w.x), 0.01) # the side that meets it last is the one that hits
	var n := ahead * signf(q.y) if end_on else left * signf(q.x)
	var into := go.dot(n)
	var m := car.mass
	if into <= 0.0 or 0.5 * m * into * into < t.spec.hold:
		return
	# A rod struck near its foot turns about its middle: only part of its mass has to be brought up to speed at once.
	var above: float = t.spec.h * 0.5 - minf(STRUCK, t.spec.h * 0.5)
	var swing: float = t.spec.h * t.spec.h / 12.0
	var share: float = t.spec.mass / (1.0 + above * above / swing)
	var after: float = sqrt(into * into - 2.0 * t.spec.hold / m) * m / (m + share)
	var lost := into - after
	go -= n * lost
	car.linear_velocity = Vector3(go.x, car.linear_velocity.y, go.y)
	car._prev_h = Vector3(go.x, 0, go.y) # car.gd undoes sudden changes of speed that it does not know about
	var kick := (arm.x * n.y - arm.y * n.x) * lost / (car.inertia.y / m) * TWIST
	car.angular_velocity.y += clampf(kick, -0.9, 0.9)
	_fall(t, up(n), after * share / t.spec.mass, above / swing)
	car.rail_hit.emit(global_position + up(t.at, minf(STRUCK, t.spec.h * 0.5)), clampf(lost * 2.0, 3.1, 14.0)) # sound, sparks, damage

func _fall(t: Thing, way: Vector3, speed: float, tumble: float) -> void:
	_show(t, false)
	_down.append(t)
	var r := RigidBody3D.new()
	r.mass = t.spec.mass
	r.collision_layer = 0
	r.collision_mask = LOOSE
	r.angular_damp = 0.6
	r.physics_material_override = PhysicsMaterial.new()
	r.physics_material_override.friction = 0.7
	r.physics_material_override.bounce = 0.12
	var parts: Array[AABB] = [AABB(Vector3(-t.spec.r, 0, -t.spec.r), Vector3(t.spec.r * 2.0, t.spec.h, t.spec.r * 2.0))]
	if t.kind.begins_with("mast"):
		var reach := float(t.kind.get_slice(" ", 1))
		parts.append(AABB(Vector3(-reach - 0.3, 5.1, -0.12), Vector3(reach + 0.3, 1.3, 0.3)))
	elif t.kind == "lamp":
		parts.append(AABB(Vector3(-0.17, t.spec.h - 0.1, 0.0), Vector3(0.34, 0.2, 2.5)))
	for a in parts:
		var cs := CollisionShape3D.new()
		cs.shape = BoxShape3D.new()
		cs.shape.size = a.size
		cs.position = a.get_center()
		r.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = _model(t.kind)
	r.add_child(mi)
	r.transform = t.xf
	add_child(r)
	r.linear_velocity = way * speed + Vector3.UP * (1.2 + 0.05 * speed)
	r.angular_velocity = (way.cross(Vector3.UP) * speed * tumble).limit_length(9.0) + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-2, 2), _rng.randf_range(-1, 1))
	t.loose = r

func _stand(t: Thing) -> void:
	t.loose.queue_free()
	t.loose = null
	_down.erase(t)
	_show(t, true)

func _show(t: Thing, on: bool) -> void:
	for d in t.draws:
		(d[0] as MultiMesh).set_instance_transform(d[1], d[2] if on else (d[2] as Transform3D).scaled_local(Vector3.ONE * 0.001))
	_posts.shape_owner_set_disabled(t.shape, not on)
	if not t.light.is_empty():
		signals.put_out(t.light[0], t.light[1], not on)
