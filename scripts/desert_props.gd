extends "res://scripts/city_props.gd"
# What a car can run down in the desert: cactuses, pots, drums, carts, lamps... The crash itself (energy to break it, speed
# lost, spin) is worked out in city_props.gd. Here: which things, how they fly, and the goats that jump aside.

const BREAK := { # h: height, m; mass: kg; hold: J that breaks it, see city_props.gd; soft: no sparks
	Cactus = {h = 4.8, mass = 420.0, hold = 45e3, r = 0.32, soft = true},
	Barrel = {h = 0.8, mass = 45.0, hold = 1500.0, soft = true},
	Scrub0 = {h = 0.7, mass = 2.0, hold = 5.0, soft = true}, Scrub1 = {h = 0.7, mass = 2.0, hold = 5.0, soft = true},
	Hedge = {h = 1.5, mass = 35.0, hold = 600.0, soft = true},
	Drum = {h = 0.9, mass = 24.0, hold = 60.0}, Tyre = {h = 0.4, mass = 11.0, hold = 20.0, soft = true}, Tyres = {h = 0.9, mass = 44.0, hold = 60.0, soft = true},
	Pots = {h = 0.7, mass = 14.0, hold = 20.0, soft = true}, Sacks = {h = 1.0, mass = 140.0, hold = 150.0, soft = true},
	Charpai = {h = 0.6, mass = 17.0, hold = 30.0, soft = true}, Table = {h = 0.9, mass = 28.0, hold = 50.0, soft = true},
	Motorbike = {h = 1.0, mass = 110.0, hold = 150.0}, Lamp = {h = 3.6, mass = 38.0, hold = 5e3, r = 0.12},
	Cart = {h = 1.5, mass = 210.0, hold = 2500.0, r = 1.0, soft = true}, Stall = {h = 2.4, mass = 130.0, hold = 1800.0, r = 1.2, soft = true},
	Hay = {h = 2.4, mass = 900.0, hold = 6e3, r = 1.5, soft = true},
}
const LIGHT := 200.0 # J: what breaks with less cannot stop a car at walking pace either, so nothing solid stands there
const CLAY := Color(0.55, 0.24, 0.12)

var _mats := {}               # kind -> material
var _goats: Array[Array] = [] # [MultiMesh, instance, its transform, desert_folk.gd's Person that dodges, height of the hop]

func start(main: Node) -> void:
	_main = main
	_rng.seed = 11
	_posts = body("Breakable", &"solid")

func add(kind: String, mesh: Mesh, mat: Material, at: Array[Transform3D]) -> Array[Thing]:
	_meshes[kind] = mesh
	_mats[kind] = mat
	var box := mesh.get_aabb()
	var out: Array[Thing] = []
	for xf in at:
		var t := Thing.new()
		var k := xf.basis.get_scale().x
		t.kind = kind
		t.spec = {far = 0.0, soft = false, r = (box.size.x + box.size.z) * 0.22}.merged(BREAK[kind], true)
		t.spec.h *= k
		t.spec.r *= k
		t.spec.mass *= k * k * k
		t.spec.hold *= k * k
		t.xf = xf
		var mid := xf * box.get_center() if not BREAK[kind].has("r") else xf.origin
		t.at = Vector2(mid.x, mid.z)
		if t.spec.hold > LIGHT:
			var pts := PackedVector3Array()
			for q in circle(Vector2.ZERO, t.spec.r, 8):
				pts.append(up(q, -0.2))
				pts.append(up(q, minf(t.spec.h, 3.5)))
			var foot := ConvexPolygonShape3D.new()
			foot.points = pts
			t.shape = _posts.create_shape_owner(_posts)
			_posts.shape_owner_add_shape(t.shape, foot)
			_posts.shape_owner_set_transform(t.shape, Transform3D(Basis(), up(t.at, xf.origin.y)))
		var c := Vector2i((t.at / CELL).floor())
		if not _cells.has(c):
			_cells[c] = [] as Array[Thing]
		_cells[c].append(t)
		things.append(t)
		out.append(t)
	return out

func glow(mm: MultiMesh) -> void: # a lamp's light goes out with it
	for i in mm.instance_count:
		var g := mm.get_instance_transform(i)
		for t in things:
			if t.kind == "Lamp" and t.at.distance_to(Vector2(g.origin.x, g.origin.z)) < 1.5:
				t.draws.append([mm, i, g])

func _show(t: Thing, on: bool) -> void:
	for d in t.draws:
		(d[0] as MultiMesh).set_instance_transform(d[1], d[2] if on else (d[2] as Transform3D).scaled_local(Vector3.ONE * 0.001))
	if t.shape >= 0:
		_posts.shape_owner_set_disabled(t.shape, not on)

func _fall(t: Thing, way: Vector3, speed: float, tumble: float) -> void:
	_show(t, false)
	_down.append(t)
	var size := t.xf.basis.get_scale()
	var box: AABB = _meshes[t.kind].get_aabb()
	var part := AABB(box.position * size, box.size * size)
	if t.kind == "Cactus": # its trunk; the arms are thin
		part = AABB(Vector3(-0.3, 0.05, -0.3) * size, Vector3(0.6, 5.2, 0.6) * size)
	var r := _loose(_meshes[t.kind], t.spec.mass, [part])
	var seen := r.get_child(-1) as MeshInstance3D
	seen.scale = size
	seen.material_override = _mats[t.kind]
	r.transform = Transform3D(t.xf.basis.orthonormalized(), t.xf.origin + Vector3.UP * 0.08)
	speed *= 1.0 + 0.3 * clampf(1.0 - t.spec.mass / 150.0, 0.0, 1.0) # light things bounce off, ahead of the car
	r.linear_velocity = way * speed + Vector3.UP * (1.2 + 0.05 * speed)
	r.angular_velocity = (way.cross(Vector3.UP) * speed * tumble).limit_length(9.0) + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-2, 2), _rng.randf_range(-1, 1))
	t.loose = r
	if t.kind == "Pots": # they do not survive it
		seen.visible = false
		for k in 12:
			_bit(t, _shard(), AABB(), Vector3(0.05 * (k % 6), 0.15 + 0.2 * (k / 6), 0.1 * (k % 3)), way * speed)

func _shard() -> Mesh:
	if not _meshes.has("shard"):
		var m := PrismMesh.new()
		m.size = Vector3(0.24, 0.19, 0.03)
		m.material = plain(CLAY, 0.9)
		_meshes["shard"] = m
	return _meshes["shard"]

func _noise(t: Thing, lost: float) -> void:
	if not t.spec.soft:
		super(t, lost)
		return
	var hard := clampf(log(t.spec.mass) / 6.0, 0.1, 1.0)
	_main.sfx.one("thud", lerpf(-20.0, -5.0, hard), _rng.randf_range(0.9, 1.1) * lerpf(1.9, 0.8, hard), 0.05)
	if t.spec.mass > 10.0:
		_main.impact_dust.global_position = global_position + up(t.at, t.xf.origin.y + 0.5)
		_main.impact_dust.restart()

# ---------------- Goats ----------------
func herd(lot: Array, folk: Node3D) -> void: # lot: [MultiMesh, instance, its transform]
	for d: Array in lot:
		var p = folk.Person.new()
		p.at = d[2].origin
		_goats.append(d + [p, 0.0])

func hop(folk: Node3D, delta: float) -> void: # away from the car, in leaps
	for g in _goats:
		var p = g[3]
		if (p.at + global_position).distance_squared_to(_main.car.global_position) > 3600.0:
			if p.aside == Vector3.ZERO:
				continue
			p.aside = Vector3.ZERO
			g[4] = 0.0
		else:
			var want: Vector3 = folk._dodge(p) # may move p at once
			var was: Vector3 = p.aside
			p.aside = was.move_toward(want, delta * (folk.HURRY if want != Vector3.ZERO else 0.8))
			if p.aside == was and g[4] == 0.0:
				continue
			g[4] = fmod(g[4] + delta * 3.0, 1.0) if p.aside != was else 0.0
		var xf: Transform3D = g[2]
		xf.origin += p.aside + Vector3.UP * 0.35 * sin(g[4] * PI)
		(g[0] as MultiMesh).set_instance_transform(g[1], xf)
