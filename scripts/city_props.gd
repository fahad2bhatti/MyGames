extends "res://scripts/city_kit.gd"
# What stands beside the streets: lamps, the posts of the traffic lights, signs, bins, trees. Drawn with multimeshes.
# Hitting a post: it takes a fixed energy to break it off its foot. A car that brings less is stopped by it as by a wall. A
# faster one loses that energy and what it takes to push the post along, is turned if it was hit off centre, and the post
# flies off as a loose body. Broken posts stand again after a restart, or once the car is far away.

const Signals := preload("res://scripts/city_signals.gd")
const Signs := preload("res://scripts/city_signs.gd")
const Things := preload("res://scripts/city_things.gd")
const KINDS := { # r: radius of the foot, h: height, mass: kg, hold: J that breaks it (INF: never; 100 and less: only stands there), far: m it is drawn to
	"lamp": {r = 0.13, h = 8.0, mass = 130.0, hold = 95e3, far = 480.0},
	"lamp2": {r = 0.13, h = 8.6, mass = 170.0, hold = INF, far = 480.0},
	"mast": {r = 0.15, h = 6.4, mass = 180.0, hold = 110e3, far = 420.0},
	"pole": {r = 0.17, h = 9.0, mass = 420.0, hold = 160e3, far = 300.0},
	"keep": {r = 0.08, h = 2.0, mass = 20.0, hold = INF, far = 160.0},
	"speed": {r = 0.05, h = 2.3, mass = 16.0, hold = 4e3, far = 110.0},
	"name": {r = 0.05, h = 3.1, mass = 22.0, hold = 5e3, far = 110.0},
	"bin": {r = 0.30, h = 1.0, mass = 35.0, hold = 3e3, far = 130.0},
	"bench": {r = 0.42, h = 0.9, mass = 60.0, hold = 2e3, far = 130.0},
	"stop": {r = 0.0, h = 2.6, mass = 400.0, hold = INF, far = 260.0},
	"bike": {r = 0.34, h = 1.05, mass = 110.0, hold = 150.0, far = 130.0},
	"cart": {r = 0.60, h = 1.95, mass = 95.0, hold = 120.0, far = 160.0},
	"crates": {r = 0.40, h = 0.6, mass = 11.0, hold = 40.0, far = 90.0},
	"cone": {r = 0.17, h = 0.72, mass = 3.0, hold = 15.0, far = 130.0},
	"tree": {r = 0.25, h = 8.5, mass = 900.0, hold = INF, far = 420.0},
	"blossom": {r = 0.22, h = 8.0, mass = 900.0, hold = INF, far = 420.0},
}
const LIMITS := {"S": "50", "A": "60", "F": "50", "K": "50", "L": "30"} # on the speed signs, km/h
const STRUCK := 0.6     # m above the ground: where a bumper meets a post
const TWIST := 0.35     # share of the turning kick that gets past the driver and the tyres
const BACK := 170.0     # m: a broken post stands again when the car is this far away
const CELL := 8.0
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
	var bits: Array[RigidBody3D] = [] # what flew off it

var signals: Signals
var signs: Signs
var things: Array[Thing] = []
var parked: Array[Array] = [] # [where, facing, kind, height of the ground]: cars for city_traffic.gd to leave there
var _lines := {}              # poles that one wire runs along: [street, side] -> [m along it, pole]
var _feet := {}               # kind -> its collision shape
var _meshes := {}
var _posts: StaticBody3D
var _cells := {}                # cell -> things in it that can be hit
var _down: Array[Thing] = []
var _was := Vector3.INF
var _night: Array[Node3D] = []
var _paint := painted(0.7)
var _rng := RandomNumberGenerator.new()

func build(main: Node, letters: Signs) -> void:
	_main = main
	signs = letters
	_high = Gfx.high()
	_rng.seed = 11
	_posts = body("Posts", &"solid")
	for s in Plan.streets():
		_beside(s)
	_crossings()
	_goods()
	for b in Plan.blocks(): # a bin on each side of a block
		var r := b.rect.grow(-0.75)
		for e: Array in [[r.position, Vector2(r.end.x, r.position.y)], [Vector2(r.end.x, r.position.y), r.end], [r.end, Vector2(r.position.x, r.end.y)], [Vector2(r.position.x, r.end.y), r.position]]:
			put("bin", (e[0] as Vector2).lerp(e[1], _rng.randf_range(0.2, 0.8)), Vector2.RIGHT)

	for t in things:
		_model(t.kind) # the lettering has to be known before it is drawn

# hit: a car can get at it. light: see Thing.
func put(kind: String, at: Vector2, facing: Vector2, y := Plan.KERB, hit := true, size := 1.0, light := []) -> Thing:
	var t := Thing.new()
	t.kind = kind
	t.spec = KINDS[kind.get_slice(" ", 0)]
	t.at = at
	t.light = light
	t.xf = Transform3D(Basis(Vector3(facing.y, 0, -facing.x), Vector3.UP, up(facing)).scaled(Vector3.ONE * size), up(at, y))
	if hit:
		if not _feet.has(t.spec):
			var pts := PackedVector3Array()
			for q in circle(Vector2.ZERO, t.spec.r, 8):
				pts.append(up(q, -0.2))
				pts.append(up(q, minf(t.spec.h, 3.5)))
			_feet[t.spec] = ConvexPolygonShape3D.new()
			_feet[t.spec].points = pts
		t.shape = _posts.create_shape_owner(_posts)
		_posts.shape_owner_add_shape(t.shape, _feet[t.spec])
		_posts.shape_owner_set_transform(t.shape, Transform3D(Basis(), up(at)))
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
			_along(s, 16.0, func(u: float, _k: int) -> void: tree.call("blossom", u, 0.0), 8.0)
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
			_bays(s, side)
	if s.kind == "L" or (s.kind == "S" and s.a.x < 4): # power lines in the older half of the town
		_along(s, 30.0, func(u: float, _k: int) -> void:
			var q := s.at(u, -s.spec.half - 0.5)
			var key := [s.dir, s.a.y if s.dir.x else s.a.x]
			if not _lines.has(key):
				_lines[key] = []
			_lines[key].append([q.dot(s.dir), put("pole 1" if _rng.randf() < 0.2 else "pole", q, s.dir)]), 8.0)
	for v: float in [-1.0, 1.0]: # what the drivers on each side of the street come to
		var on := func(u: float) -> float: return u if v > 0.0 else s.length - u
		put("speed " + LIMITS[s.kind], s.at(on.call(Plan.NOSE + 9.0), v * (s.spec.half + 0.45)), -s.dir * v)
		if s.kind in ["A", "K"]:
			_along(s, 38.0, func(u: float, _k: int) -> void: put("bench", s.at(u, v * (s.spec.half + s.spec.walk - 0.75)), -side * v), 6.0 * v)
		if s.kind in ["S", "A", "K"] and (s.a.x * 2 + s.a.y * 3 + int(s.dir.x)) % 4 == 0:
			var q := s.at(on.call(s.length * 0.62), v * (s.spec.half + s.spec.walk - 0.45))
			put("stop", q, -side * v, Plan.KERB, false)
			hull(_posts, [q - s.dir * 2.0, q + s.dir * 2.0, q + s.dir * 2.0 - side * v * 0.15, q - s.dir * 2.0 - side * v * 0.15], -0.2, [q - s.dir * 2.0, q + s.dir * 2.0, q + s.dir * 2.0 - side * v * 0.15, q - s.dir * 2.0 - side * v * 0.15], 2.6)
	if s.kind == "K": # keep right: in front of the corner pillars, the water is behind them
		put("keep", s.at(Plan.NOSE - 0.35, s.spec.mid - 0.6), -s.dir, 0.0, false)
		put("keep", s.at(s.length - Plan.NOSE + 0.35, 0.6 - s.spec.mid), s.dir, 0.0, false)
	elif s.spec.mid > 0.0 and s.kind != "F": # ...or on the tip of the island
		put("keep", s.at(Plan.NOSE + 0.45 * s.spec.mid, 0), -s.dir, 0.2, false)
		put("keep", s.at(s.length - Plan.NOSE - 0.45 * s.spec.mid, 0), s.dir, 0.2, false)

func _bays(s: Plan.Street, side: Vector2) -> void: # parking along a bazaar lane, in the bays that city_roads.gd paints
	for from_b: bool in [false, true]:
		var d := 17.6
		while d < s.length * 0.5 - 2.8:
			for v: float in [-1.0, 1.0]:
				var u := s.length - d if from_b else d
				var r := _rng.randf()
				if r < 0.36:
					parked.append([s.at(u, v * 4.98), s.dir * v, ["car", "sedan", "van", "fastback", "rickshaw", "saloon", "car", "hybrid", "van", "loader"][_rng.randi() % 10], 0.0])
				elif r < 0.52:
					for k in 4:
						put("bike %d" % (_rng.randi() % 3), s.at(u - 1.5 + k, v * 5.05), (side * v).rotated(0.25 + _rng.randf_range(-0.08, 0.08)), 0.0)
				elif r < 0.60:
					put("cart %d" % (_rng.randi() % 3), s.at(u, v * 5.2), -side * v, 0.0)
			d += 5.6

func _goods() -> void: # crates in front of the shops
	for b in Plan.blocks():
		if b.kind not in ["B", "T", "G"]:
			continue
		var c := corners(b.lot())
		for k in range(1 if b.kind == "G" else 0, 4):
			var d := (c[(k + 1) % 4] - c[k]).normalized()
			var u := _rng.randf_range(6.0, 14.0)
			while u < c[k].distance_to(c[(k + 1) % 4]) - 6.0:
				put("crates", c[k] + d * u + d.orthogonal() * 0.55, d.orthogonal().rotated(_rng.randf_range(-0.2, 0.2)))
				u += _rng.randf_range(7.0, 16.0)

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
			var k := Plan.arms(c)
			if c != Plan.CHOWK:
				for e: float in [1.0, -1.0]: # the names of the streets, on two corners
					if k[0 if e > 0.0 else 2] != "." and k[1 if e > 0.0 else 3] != ".":
						put("name %d %d" % [i, j], Plan.node(c) + (Plan.box(c) + Vector2(4.4, 1.15)) * Vector2(e, -e), Vector2(0, 1))
			if not Plan.lights(c):
				continue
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
	if not _meshes.has(kind):
		var m := Things.model(kind, signs)
		m.surface_set_material(0, _paint)
		_meshes[kind] = m
	return _meshes[kind]

func draw(letters: Material) -> void: # once everything stands; letters: what draws the signs
	var lots := {}
	for t in things:
		var key := [t.kind, Vector2i((t.at / (150.0 if t.kind in ["tree", "blossom"] else CHUNK)).floor())]
		if not lots.has(key):
			lots[key] = [] as Array[Thing]
		lots[key].append(t)
	var bulb := QuadMesh.new()
	bulb.size = Vector2(1.6, 1.6)
	bulb.material = _glow()
	light.shine_on(_paint, 0.0, "UV2.x")
	for key: Array in lots:
		var lot: Array[Thing] = lots[key]
		var far: float = lot[0].spec.far * (1.0 if _high else 0.6)
		var kind: String = key[0]
		if _model(kind).get_surface_count() > 1:
			_model(kind).surface_set_material(1, letters)
		var seen := _instances(_model(kind), lot, [Transform3D.IDENTITY], far)
		if kind in ["tree", "blossom"]:
			seen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			seen.visibility_range_end = 150.0
			var simple := _instances(_model(kind + " far"), lot, [Transform3D.IDENTITY], far)
			simple.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			simple.visibility_range_begin = 150.0
			_instances(_model(kind + " far"), lot, [Transform3D.IDENTITY], 50.0).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		if kind.get_slice(" ", 0) in ["lamp", "lamp2", "mast"]:
			var h: float = lot[0].spec.h
			var heads: Array = {"lamp": [Vector3(0, h, 2.1)], "lamp2": [Vector3(2.1, h, 0), Vector3(-2.1, h, 0)]}.get(kind, [Vector3(-2.1, Things.MAST, 0)])
			var mi := _instances(bulb, lot, heads.map(func(p: Vector3) -> Transform3D: return Transform3D(Basis.IDENTITY, p - Vector3(0, 0.15, 0))), far)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visible = false
			_night.append(mi)
			for t in lot:
				for p: Vector3 in heads: # those in the middle of a wide street shine as far as its footpaths
					var wide := kind == "lamp2"
					var q := t.xf * (p * (2.7 if wide else 1.9))
					light.add(t, Vector2(q.x, q.z), 20.0 if wide else 15.0, Light.LAMP)

	_wires()

func _wires() -> void: # each hangs between two poles, and is gone when one of them falls
	var spans := {}
	for key: Array in _lines:
		var line: Array = _lines[key]
		line.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		for k in line.size() - 1:
			var a: Thing = line[k][1]
			var b: Thing = line[k + 1][1]
			if absf(a.at.distance_to(b.at) - 36.0) < 30.0:
				var part := Vector2i((a.at / CHUNK).floor())
				if not spans.has(part):
					spans[part] = []
				spans[part].append([a, b])
	var mesh := Things.wires()
	for part: Vector2i in spans:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = spans[part].size()
		for i in mm.instance_count:
			var a: Thing = spans[part][i][0]
			var b: Thing = spans[part][i][1]
			var from: Vector3 = a.xf * Vector3(0, Things.ARM, 0)
			var go: Vector3 = b.xf * Vector3(0, Things.ARM, 0) - from
			var xf := Transform3D(Basis(a.xf.basis.x, Vector3.UP * go.length() * 0.025, go), from)
			mm.set_instance_transform(i, xf)
			a.draws.append([mm, i, xf])
			b.draws.append([mm, i, xf])
		var mi := MultiMeshInstance3D.new()
		mi.name = "Wires"
		mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 350.0
		add_child(mi)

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

func _glow() -> StandardMaterial3D: # soft round light, added to what is behind it
	var g := GradientTexture2D.new()
	g.gradient = Gradient.new()
	g.gradient.colors = PackedColorArray([WARM, Color.BLACK])
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(0.5, 0.0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_texture = g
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
				if t.loose == null and p.y - t.xf.origin.y < t.spec.h and t.spec.hold < INF:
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
	var hull_: Vector2 = Vector2(car.spec.hull.x, car.spec.hull.z) + Vector2.ONE * t.spec.r # half of the car's, see car.gd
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
	_noise(t, lost)

func _noise(t: Thing, lost: float) -> void:
	if t.spec.hold > 100.0: # sound, sparks, damage...
		_main.car.rail_hit.emit(global_position + up(t.at, t.xf.origin.y + minf(STRUCK, t.spec.h * 0.5)), clampf(lost * 2.0, 3.1, 14.0))
	else: # ...but a cone only makes a noise
		_main.sfx.one("thud", -14.0, _rng.randf_range(1.5, 1.9), 0.05)

func _fall(t: Thing, way: Vector3, speed: float, tumble: float) -> void:
	_show(t, false)
	_down.append(t)
	var parts: Array[AABB] = [AABB(Vector3(-t.spec.r, 0, -t.spec.r), Vector3(t.spec.r * 2.0, t.spec.h, t.spec.r * 2.0))]
	match t.kind.get_slice(" ", 0):
		"mast":
			var reach := float(t.kind.get_slice(" ", 1))
			parts.append(AABB(Vector3(-reach - 0.3, 5.1, -0.12), Vector3(reach + 0.3, 1.3, 0.3)))
		"lamp":
			parts.append(AABB(Vector3(-0.17, t.spec.h - 0.1, 0.0), Vector3(0.34, 0.2, 2.5)))
		"bike":
			parts = [AABB(Vector3(-0.12, 0.0, -0.9), Vector3(0.24, 0.85, 1.8)), AABB(Vector3(-0.33, 0.85, 0.2), Vector3(0.66, 0.2, 0.2))]
		"bench":
			parts = [AABB(Vector3(-0.85, 0, -0.12), Vector3(1.7, 0.46, 0.56)), AABB(Vector3(-0.85, 0.46, -0.12), Vector3(1.7, 0.44, 0.08))]
		"crates": # each one for itself
			for x: float in [-0.25, 0.25]:
				_bit(t, _model("crate"), AABB(Vector3(-0.22, 0, -0.17), Vector3(0.44, 0.29, 0.34)), Vector3(x, 0.02, 0), way * speed)
			parts = [AABB(Vector3(-0.22, 0, -0.17), Vector3(0.44, 0.29, 0.34))]
		"cart": # and there goes the fruit
			for k in 12:
				_bit(t, _fruit(), AABB(), Vector3(-0.6 + 0.24 * (k % 6), 1.0, -0.25 + 0.5 * (k / 6)), way * speed)
	var r := _loose(_model("crate" if t.kind == "crates" else t.kind), t.spec.mass, parts)
	r.transform = t.xf.translated_local(Vector3(0, 0.32 if t.kind == "crates" else 0.0, 0))
	r.linear_velocity = way * speed + Vector3.UP * (1.2 + 0.05 * speed)
	r.angular_velocity = (way.cross(Vector3.UP) * speed * tumble).limit_length(9.0) + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-2, 2), _rng.randf_range(-1, 1))
	t.loose = r

func _loose(mesh: Mesh, mass: float, parts: Array[AABB]) -> RigidBody3D:
	var r := RigidBody3D.new()
	r.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_ON # see main.gd _set_up
	r.mass = mass
	r.collision_layer = 0
	r.collision_mask = LOOSE
	r.angular_damp = 0.6
	r.physics_material_override = PhysicsMaterial.new()
	r.physics_material_override.friction = 0.7
	r.physics_material_override.bounce = 0.12
	for a in parts:
		var cs := CollisionShape3D.new()
		if a.size == Vector3.ZERO: # a fruit
			cs.shape = SphereShape3D.new()
			cs.shape.radius = 0.07
		else:
			cs.shape = BoxShape3D.new()
			cs.shape.size = a.size
			cs.position = a.get_center()
		r.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	r.add_child(mi)
	add_child(r)
	return r

func _bit(t: Thing, mesh: Mesh, size: AABB, at: Vector3, speed: Vector3) -> void:
	var r := _loose(mesh, 0.25 if size.size == Vector3.ZERO else t.spec.mass, [size])
	r.transform = t.xf.translated_local(at)
	r.linear_velocity = speed * _rng.randf_range(0.5, 1.0) + Vector3(_rng.randf_range(-1.5, 1.5), _rng.randf_range(1.0, 3.0), _rng.randf_range(-1.5, 1.5))
	r.angular_velocity = Vector3(_rng.randf_range(-6, 6), _rng.randf_range(-6, 6), _rng.randf_range(-6, 6))
	t.bits.append(r)

func _fruit() -> Mesh:
	if not _meshes.has("fruit"):
		var m := SphereMesh.new()
		m.radius = 0.07
		m.height = 0.14
		m.radial_segments = 8
		m.rings = 4
		m.material = plain(Things.FRUIT[0], 0.6)
		_meshes["fruit"] = m
	return _meshes["fruit"]

func _stand(t: Thing) -> void:
	t.loose.queue_free()
	for r in t.bits:
		r.queue_free()
	t.bits.clear()
	t.loose = null
	_down.erase(t)
	_show(t, true)

func _show(t: Thing, on: bool) -> void:
	for d in t.draws:
		(d[0] as MultiMesh).set_instance_transform(d[1], d[2] if on else (d[2] as Transform3D).scaled_local(Vector3.ONE * 0.001))
	_posts.shape_owner_set_disabled(t.shape, not on)
	light.fell(t, not on)
	if not t.light.is_empty():
		signals.put_out(t.light[0], t.light[1], not on)
