extends Node3D
# Ordinary traffic on the valley road: trucks, rickshaws and cars to dodge. A fixed set of vehicles lives in a window
# around the player; one that leaves the window at one end comes back in at the other. They follow the centreline, keep
# their lane and brake for whatever is in front. Once the player touches one it becomes a normal physics body.
# The models are built here from tapered boxes; one mesh each, so one draw call per vehicle.

const COUNT := 10
const SPAN := 450.0    # m of road kept populated on each side of the player
const GIVE_WAY := 1.0  # m a driver moves over while the player squeezes past in the middle
const LANE := 3.0      # m from the centreline; the player's direction keeps right
const CLEAR := 90.0    # m kept empty round the player at the start and after a respawn
const CAR_HALF := 2.75 # the player's collision hull
const CAR_WIDE := 2.2
const CLOSE := 1.4      # m between the two bodies that counts as a close pass (staying in your own lane never does)
const CLOSE_KMH := 60.0 # slower than this is no feat
const LAYER := 2       # the player's car is on 4, so moving traffic touches only it and not the road mesh
const KINDS := {       # w, h, l in m; speed range in m/s; lamps: x, y, z of the front and the tail lamp, x = 0: a single one
	truck = {size = Vector3(2.3, 3.1, 6.6), mass = 5000.0, speed = [11.0, 15.0], lamps = [Vector3(0.8, 1.0, 3.34), Vector3(0.95, 0.6, -3.34)], paint = [Color(0.75, 0.1, 0.08), Color(0.05, 0.3, 0.55), Color(0.05, 0.42, 0.25)]},
	rickshaw = {size = Vector3(1.3, 1.75, 2.7), mass = 420.0, speed = [8.0, 11.0], lamps = [Vector3(0.0, 0.82, 1.24), Vector3(0.52, 0.67, -1.38)], paint = [Color(0.1, 0.5, 0.2), Color(0.1, 0.35, 0.65)]},
	car = {size = Vector3(1.7, 1.45, 4.1), mass = 1050.0, speed = [15.0, 21.0], lamps = [Vector3(0.62, 0.6, 2.1), Vector3(0.64, 0.61, -2.1)], paint = [Color(0.85, 0.85, 0.82), Color(0.45, 0.47, 0.5), Color(0.55, 0.08, 0.08), Color(0.12, 0.2, 0.4)]},
}
const ORDER := ["truck", "car", "rickshaw", "car"]
const DARK := Color(0.05, 0.05, 0.06)
const GLASS := Color(0.09, 0.13, 0.17)
const LAMP := Color(1.0, 0.95, 0.75)
const TAIL := Color(0.8, 0.03, 0.03)
const STEEL := Color(0.6, 0.62, 0.65)

class Vehicle:
	var body: RigidBody3D
	var glow: MeshInstance3D # lit lamps, front and back
	var kind: String
	var dir: float        # +1 with the player, -1 oncoming
	var half: float       # half length
	var wide: float
	var u: float          # road sample (fractional)
	var off: float        # m left of the centreline
	var speed: float
	var cruise: float
	var hit := false
	var gap := INF        # least room left while the player is alongside

var vehicles: Array[Vehicle] = []
var _main: Node
var _car: RigidBody3D
var _n: int
var _step: float         # m between road samples
var _prev_p := Vector3.INF
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_main = get_parent()
	_car = _main.car
	if vehicles.is_empty():
		prepare()
	_car.collision_layer |= 4
	_car.collision_mask |= LAYER
	_car.body_entered.connect(_on_hit)
	add_to_group(&"headlights")

func prepare() -> void: # the slow part; regions.gd has it done on its thread
	_main = get_parent()
	_n = _main._trk.size()
	_step = _main._trk[0].distance_to(_main._trk[1])
	var meshes := {}
	for i in COUNT:
		var v := Vehicle.new()
		v.kind = ORDER[i % ORDER.size()]
		v.dir = 1.0 if i % 8 in [0, 2, 3, 5] else -1.0 # each lane gets all three kinds
		v.off = -LANE * v.dir
		var k: Dictionary = KINDS[v.kind]
		v.half = k.size.z * 0.5
		v.wide = k.size.x
		var paint: Color = k.paint[(i / ORDER.size() + i) % k.paint.size()]
		if not meshes.has([v.kind, paint]):
			meshes[[v.kind, paint]] = _model(v.kind, paint)
		v.body = _make_body(k, meshes[[v.kind, paint]])
		if not meshes.has(v.kind):
			meshes[v.kind] = _glow(k.lamps)
		v.glow = MeshInstance3D.new()
		v.glow.mesh = meshes[v.kind]
		v.glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		v.glow.visible = false
		v.body.add_child(v.glow)
		vehicles.append(v)
		_respawn(v, -SPAN + (i + 0.5) * 2.0 * SPAN / COUNT)

func _make_body(k: Dictionary, mesh: Mesh) -> RigidBody3D:
	var b := RigidBody3D.new()
	b.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_ON # see main.gd _set_up
	b.mass = k.mass
	b.can_sleep = false
	b.collision_layer = LAYER
	b.angular_damp = 1.0
	b.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	b.center_of_mass = Vector3(0, k.size.y * 0.3, 0)
	b.physics_material_override = PhysicsMaterial.new()
	b.physics_material_override.friction = 0.6
	b.add_to_group(&"solid") # car.gd: a real crash, not a bump in the road
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = k.size - Vector3(0, 0.05, 0)
	cs.position.y = k.size.y * 0.5 + 0.025
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	b.add_child(mi)
	add_child(b)
	return b

func set_headlights(on: bool) -> void: # called by weather.gd
	for v in vehicles:
		v.glow.visible = on

func _physics_process(delta: float) -> void:
	var p := _car.global_position
	var near: Vector2 = _main._nearest(p)
	var moved := p.distance_to(_prev_p)
	if _prev_p != Vector3.INF and moved > 1.0 + _car.linear_velocity.length() * delta * 1.5: # the car was put somewhere else (start, respawn): never on top of someone
		for v in vehicles:
			if absf(_ahead(near.x, v.u)) < CLEAR:
				_respawn(v, SPAN * (1.0 if _ahead(near.x, v.u) > 0.0 else -1.0))
	_prev_p = p
	var along := _dir_at(near.x)
	for v in vehicles:
		if v.hit:
			var hint: int = _main._hint # _nearest searches round the last hit: use this vehicle's own
			_main._hint = int(v.u)
			var at: Vector2 = _main._nearest(v.body.global_position)
			_main._hint = hint
			v.u = at.x
			v.off = at.y
			v.speed = v.body.linear_velocity.dot(_dir_at(v.u)) * v.dir
			var road_y := _point(v.u, 0.0).y
			if absf(v.off) < _main.ROAD_HALF and v.body.global_position.y < road_y - 0.3: # a hard hit pressed it through the thin road mesh
				v.body.global_position.y = road_y + 0.05
				v.body.linear_velocity.y = 0.0
		var rel := _ahead(near.x, v.u)
		if absf(rel) > SPAN:
			_respawn(v, -SPAN * signf(rel))
		if v.hit:
			continue
		_score_pass(v, rel, near.y)
		# About to be run into: share the speed out by weight now. Left to the physics engine, a 300 km/h hit is 1.5 m deep
		# before it is noticed, and pushing the bodies apart threw the car 10 m high.
		var side := signf(rel)
		var closing := (_car.linear_velocity.dot(along) - v.speed * v.dir) * side
		if closing > 5.0 and absf(rel) - v.half - CAR_HALF < closing * delta * 1.5 and absf(near.y - v.off) < v.wide * 0.5 + CAR_WIDE * 0.5 - 0.4:
			_on_hit(v.body, closing * v.body.mass / (_car.mass + v.body.mass))
			v.body.linear_velocity += along * side * closing * _car.mass / (_car.mass + v.body.mass)
			_car.linear_velocity -= along * side * closing * v.body.mass / (_car.mass + v.body.mass)
			_car._prev_h = _car.linear_velocity * Vector3(1, 0, 1) # or car.gd undoes it as a physics glitch
			continue
		var want := _limit(v, v.cruise, near.x, near.y, CAR_HALF, _car.linear_velocity.dot(along))
		for o in vehicles:
			if o != v:
				want = _limit(v, want, o.u, o.off, o.half, o.speed * o.dir)
		v.speed = move_toward(v.speed, want, (9.0 if want < v.speed else 2.5) * delta)
		v.u = fposmod(v.u + v.dir * v.speed * delta / _step, _n)
		var room := GIVE_WAY if absf(rel) < 80.0 and absf(near.y) < 2.0 else 0.0
		v.off = move_toward(v.off, -(LANE + room) * v.dir, 1.5 * delta)
		_place(v)

# Points once the player is fully clear in front of v: closer and faster is worth more, against the traffic double.
func _score_pass(v: Vehicle, rel: float, player_off: float) -> void:
	var beside := v.half + CAR_HALF
	if absf(rel) < beside:
		v.gap = minf(v.gap, absf(player_off - v.off) - (v.wide + CAR_WIDE) * 0.5)
		return
	var kmh := _car.linear_velocity.length() * 3.6
	if rel < 0.0 and v.gap < CLOSE and kmh > CLOSE_KMH:
		_main.close_pass(int((1.5 - maxf(v.gap, 0.0) / CLOSE) * kmh * (0.5 if v.dir > 0.0 else 1.0) / 10.0) * 10)
	v.gap = INF

# Speed at which v can still stop behind something at road position u, `off` from the centre, going `speed` along the road.
func _limit(v: Vehicle, want: float, u: float, off: float, half: float, speed: float) -> float:
	var ahead := _ahead(v.u, u) * v.dir
	if ahead <= 0.0 or ahead > 80.0 or absf(off - v.off) > 2.2:
		return want
	return minf(want, sqrt(12.0 * maxf(ahead - half - v.half - 3.0, 0.0)) + maxf(speed * v.dir, 0.0))

# m along the road from sample a to sample b, the short way round.
func _ahead(a: float, b: float) -> float:
	return wrapf(b - a, -_n * 0.5, _n * 0.5) * _step

func _dir_at(u: float) -> Vector3:
	var t: Vector2 = _main._tangent(int(u) % _n)
	return Vector3(t.x, 0, t.y)

func _point(u: float, off: float) -> Vector3:
	var i := int(fposmod(u, _n)) % _n
	return _main._guard_point(i, off).lerp(_main._guard_point((i + 1) % _n, off), fposmod(u, 1.0))

func _place(v: Vehicle) -> void:
	var a := _point(v.u - 0.3, v.off) # the two axles, so it follows bends and slopes
	var b := _point(v.u + 0.3, v.off)
	var z := (b - a).normalized() * v.dir
	var x := Vector3.UP.cross(z).normalized()
	v.body.transform = Transform3D(Basis(x, z.cross(x), z), (a + b) * 0.5) # this node stands at 0, 0, 0
	v.body.linear_velocity = z * v.speed
	v.body.angular_velocity = Vector3.ZERO

# Puts v back on the road `rel` m from the player, or the nearest free place towards the player.
func _respawn(v: Vehicle, rel: float) -> void:
	var me: float = _main._nearest(_car.global_position).x if _car else 0.0 # the car is in another region meanwhile
	var side := signf(rel)
	var at := clampf(absf(rel), CLEAR, SPAN - 1.0)
	while at > CLEAR and vehicles.any(func(o: Vehicle) -> bool:
			return o != v and absf(o.off - v.off) < 2.5 and absf(_ahead(me + side * at / _step, o.u)) < 25.0):
		at -= 10.0
	v.u = fposmod(me + side * at / _step, _n)
	v.hit = false
	v.gap = INF
	v.off = -LANE * v.dir
	var k: Dictionary = KINDS[v.kind]
	v.cruise = _rng.randf_range(k.speed[0], k.speed[1])
	v.speed = v.cruise
	v.body.gravity_scale = 0.0
	v.body.collision_mask = 4
	_place(v)
	v.body.reset_physics_interpolation()

# knock: m/s the player's car loses; from the contact signal it is what the physics engine just took away.
func _on_hit(b: Node, knock := -1.0) -> void:
	for v in vehicles:
		if v.body == b and not v.hit:
			v.hit = true
			if knock < 0.0:
				knock = (_car.linear_velocity * Vector3(1, 0, 1)).distance_to(_car._prev_h)
			if _main.story:
				_main.story.hit(maxf(knock * 2.5, 15.0))
			v.body.gravity_scale = 1.0
			v.body.collision_mask = 1 | LAYER | 4

# ---------------- models (forward = +Z, wheels on y = 0) ----------------
# A box whose top is scaled by `top` (x, z) and moved `lean` m along z: cabs, windscreens, canopies.
func _block(st: SurfaceTool, at: Vector3, size: Vector3, col: Color, top := Vector2.ONE, lean := 0.0) -> void:
	var c: Array[Vector3] = []
	for y in 2:
		var s := Vector2.ONE if y == 0 else top
		for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			c.append(at + Vector3(q.x * s.x * size.x * 0.5, y * size.y, q.y * s.y * size.z * 0.5 + y * lean))
	st.set_color(col)
	for f: Array in [[0, 1, 2, 3], [7, 6, 5, 4], [0, 4, 5, 1], [1, 5, 6, 2], [2, 6, 7, 3], [3, 7, 4, 0]]:
		var normal := (c[f[2]] - c[f[0]]).cross(c[f[1]] - c[f[0]]).normalized()
		for i in [0, 1, 2, 0, 2, 3]:
			st.set_normal(normal)
			st.add_vertex(c[f[i]])

# Soft additive quads just off the lamps; cheaper than real lights and still readable a long way off.
func _glow(lamps: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Vector3 in lamps:
		var front := p.z > 0.0
		st.set_color(Color(1.0, 0.93, 0.75) if front else Color(0.9, 0.02, 0.02))
		var r := 0.5 if front else 0.32
		for s: float in [0.0] if p.x == 0.0 else [-1.0, 1.0]:
			for q: Vector2 in [Vector2(-1, -1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				st.set_uv(q * 0.5 + Vector2(0.5, 0.5))
				st.add_vertex(Vector3(p.x * s + q.x * r * signf(p.z), p.y + q.y * r, p.z))
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _main._soft_tex(1.2)
	m.disable_fog = true
	st.set_material(m)
	return st.commit()

func _wheel(st: SurfaceTool, x: float, z: float, r: float, wide: float) -> void:
	var m := CylinderMesh.new()
	m.top_radius = r; m.bottom_radius = r; m.height = wide
	m.radial_segments = 10; m.rings = 0
	var flat := Basis(Vector3.BACK, PI * 0.5)
	_main._add_part(st, m, Transform3D(flat, Vector3(x, r, z)), DARK)
	m.top_radius = r * 0.5; m.bottom_radius = r * 0.5; m.height = wide + 0.03
	_main._add_part(st, m, Transform3D(flat, Vector3(x, r, z)), STEEL)

func _model(kind: String, paint: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		"truck": _truck(st, paint)
		"rickshaw": _rickshaw(st, paint)
		_: _hatchback(st, paint)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.5
	st.set_material(m)
	return st.commit()

func _truck(st: SurfaceTool, paint: Color) -> void: # painted Pakistani-style lorry: high body, crown over the cab
	var gold := Color(0.95, 0.7, 0.12)
	_block(st, Vector3(0, 0.5, 0), Vector3(1.0, 0.25, 6.3), DARK)
	_block(st, Vector3(0, 0.6, 2.4), Vector3(2.1, 0.95, 1.7), paint)
	_block(st, Vector3(0, 1.55, 2.35), Vector3(2.1, 0.75, 1.6), GLASS, Vector2(0.95, 0.85), -0.08)
	_block(st, Vector3(0, 2.3, 2.3), Vector3(2.15, 0.12, 1.65), gold)
	_block(st, Vector3(0, 2.42, 2.3), Vector3(2.2, 0.6, 1.3), paint, Vector2(1.0, 1.25), 0.15)
	_block(st, Vector3(0, 2.55, 3.0), Vector3(1.7, 0.3, 0.12), gold)
	_block(st, Vector3(0, 0.75, -0.9), Vector3(2.3, 1.85, 4.7), paint)
	_block(st, Vector3(0, 2.6, -0.9), Vector3(2.3, 0.14, 4.75), gold)
	_block(st, Vector3(0, 0.7, -0.9), Vector3(2.32, 0.14, 4.75), gold)
	var art := [Color(0.95, 0.45, 0.1), Color(0.95, 0.9, 0.8), Color(0.1, 0.55, 0.6), Color(0.85, 0.15, 0.4)]
	for i in 4: # panels down both sides, and across the tailgate
		_block(st, Vector3(0, 1.05, -2.6 + i * 1.13), Vector3(2.34, 1.3, 0.85), art[i])
		_block(st, Vector3(0, 1.4, -2.6 + i * 1.13), Vector3(2.36, 0.6, 0.4), art[(i + 1) % 4])
	for i in 2:
		_block(st, Vector3(-0.53 + i * 1.06, 1.1, -3.24), Vector3(0.9, 1.25, 0.08), art[i * 2 + 1])
		_block(st, Vector3(-0.53 + i * 1.06, 1.45, -3.28), Vector3(0.45, 0.55, 0.06), gold)
	_block(st, Vector3(0, 0.5, 3.24), Vector3(2.2, 0.28, 0.12), STEEL)
	_block(st, Vector3(0, 0.85, 3.25), Vector3(1.1, 0.4, 0.05), STEEL)
	for s in [-1.0, 1.0]:
		_block(st, Vector3(s * 0.8, 0.88, 3.24), Vector3(0.26, 0.26, 0.08), LAMP)
		_block(st, Vector3(s * 0.95, 0.5, -3.24), Vector3(0.28, 0.18, 0.08), TAIL)
		_wheel(st, s * 0.92, 2.3, 0.48, 0.3)
		_wheel(st, s * 0.9, -1.3, 0.48, 0.42)
		_wheel(st, s * 0.9, -2.35, 0.48, 0.42)

func _rickshaw(st: SurfaceTool, paint: Color) -> void: # three wheels, open sides, black hood
	var yellow := Color(0.95, 0.75, 0.1)
	_block(st, Vector3(0, 0.28, -0.35), Vector3(1.25, 0.14, 1.9), DARK)
	_block(st, Vector3(0, 0.4, -0.85), Vector3(1.28, 0.6, 0.9), paint)
	_block(st, Vector3(0, 0.98, -0.85), Vector3(1.3, 0.07, 0.92), yellow)
	_block(st, Vector3(0, 1.05, -1.15), Vector3(1.24, 0.55, 0.3), DARK, Vector2(0.95, 0.8), 0.08)
	_block(st, Vector3(0, 0.3, 0.85), Vector3(0.95, 0.72, 0.65), paint, Vector2(0.95, 0.55), -0.1)
	_block(st, Vector3(0, 1.0, 0.72), Vector3(1.0, 0.52, 0.06), GLASS, Vector2.ONE, -0.18)
	_block(st, Vector3(0, 1.52, -0.32), Vector3(1.28, 0.22, 1.85), DARK, Vector2(0.8, 0.85))
	_block(st, Vector3(0, 1.48, -0.32), Vector3(1.3, 0.06, 1.88), yellow)
	_block(st, Vector3(0, 0.55, 0.0), Vector3(0.45, 0.4, 0.4), DARK) # driver's seat
	_block(st, Vector3(0, 0.92, 0.02), Vector3(0.42, 0.42, 0.24), Color(0.8, 0.78, 0.7)) # driver
	_block(st, Vector3(0, 1.34, 0.04), Vector3(0.2, 0.2, 0.2), Color(0.45, 0.3, 0.2))
	_block(st, Vector3(0, 0.72, 1.12), Vector3(0.2, 0.2, 0.1), LAMP)
	for s in [-1.0, 1.0]:
		_block(st, Vector3(s * 0.52, 0.6, -1.31), Vector3(0.14, 0.14, 0.04), TAIL)
		_block(st, Vector3(s * 0.58, 1.0, 0.35), Vector3(0.05, 0.5, 0.05), DARK)
		_wheel(st, s * 0.55, -0.85, 0.24, 0.14)
	_wheel(st, 0.0, 1.05, 0.24, 0.14)

func _hatchback(st: SurfaceTool, paint: Color) -> void:
	_block(st, Vector3(0, 0.26, 0), Vector3(1.66, 0.5, 4.05), paint)
	_block(st, Vector3(0, 0.76, 1.35), Vector3(1.6, 0.14, 1.25), paint, Vector2(0.92, 0.85), -0.1)
	_block(st, Vector3(0, 0.76, -0.55), Vector3(1.62, 0.6, 2.7), GLASS, Vector2(0.8, 0.66), -0.12)
	_block(st, Vector3(0, 1.36, -0.67), Vector3(1.32, 0.07, 1.82), paint, Vector2(0.94, 0.94))
	_block(st, Vector3(0, 0.2, 2.0), Vector3(1.62, 0.24, 0.12), DARK)
	_block(st, Vector3(0, 0.2, -2.0), Vector3(1.62, 0.24, 0.12), DARK)
	_block(st, Vector3(0, 0.46, -2.03), Vector3(0.5, 0.13, 0.02), Color(0.9, 0.9, 0.9))
	for s in [-1.0, 1.0]:
		_block(st, Vector3(s * 0.62, 0.52, 2.0), Vector3(0.34, 0.17, 0.08), LAMP)
		_block(st, Vector3(s * 0.64, 0.52, -2.0), Vector3(0.3, 0.19, 0.08), TAIL)
		_wheel(st, s * 0.76, 1.25, 0.31, 0.2)
		_wheel(st, s * 0.76, -1.25, 0.31, 0.2)
