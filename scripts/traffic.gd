extends Node3D
# Ordinary traffic on the valley road: trucks, rickshaws and cars to dodge. A fixed set of vehicles lives in a window
# around the player; one that leaves the window at one end comes back in at the other. They follow the centreline, keep
# their lane and brake for whatever is in front. Once the player touches one it becomes a normal physics body.
# The models come from city_cars.gd; one mesh each, so one draw call per vehicle.

const Cars := preload("res://scripts/city_cars.gd")
const COUNT := 10     # with TRAFFIC: HIGH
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
	truck = {size = Vector3(2.3, 3.1, 6.85), mass = 5000.0, speed = [11.0, 15.0], lamps = [Vector3(0.80, 1.17, 3.32), Vector3(0.86, 0.86, -3.48)], paint = [Color.WHITE]}, # every truck is painted alike
	rickshaw = {size = Vector3(1.3, 1.75, 2.7), mass = 420.0, speed = [8.0, 11.0], lamps = [Vector3(0.0, 0.80, 1.28), Vector3(0.52, 0.72, -1.39)], paint = [Color(0.1, 0.5, 0.2), Color(0.1, 0.35, 0.65)]},
	car = {size = Vector3(1.6, 1.4, 3.9), mass = 850.0, speed = [15.0, 21.0], lamps = [Vector3(0.54, 0.64, 1.97), Vector3(0.65, 0.73, -1.97)], paint = [Color(0.88, 0.88, 0.86), Color(0.50, 0.53, 0.56), Color(0.50, 0.07, 0.08), Color(0.12, 0.2, 0.4)]},
	sedan = {size = Vector3(1.77, 1.47, 4.65), mass = 1300.0, speed = [15.0, 21.0], lamps = [Vector3(0.57, 0.68, 2.34), Vector3(0.66, 0.88, -2.37)], paint = [Color(0.88, 0.88, 0.86), Color(0.10, 0.11, 0.12), Color(0.55, 0.57, 0.60), Color(0.30, 0.25, 0.20)]},
	fastback = {size = Vector3(1.8, 1.42, 4.7), mass = 1350.0, speed = [16.0, 22.0], lamps = [Vector3(0.60, 0.68, 2.35), Vector3(0.66, 0.86, -2.38)], paint = [Color(0.88, 0.88, 0.86), Color(0.10, 0.17, 0.33), Color(0.42, 0.06, 0.08), Color(0.10, 0.11, 0.12)]},
	saloon = {size = Vector3(1.7, 1.47, 4.5), mass = 1150.0, speed = [15.0, 21.0], lamps = [Vector3(0.57, 0.70, 2.27), Vector3(0.66, 0.87, -2.28)], paint = [Color(0.62, 0.64, 0.67), Color(0.88, 0.88, 0.86), Color(0.15, 0.22, 0.30), Color(0.55, 0.50, 0.40)]},
	hybrid = {size = Vector3(1.76, 1.47, 4.6), mass = 1350.0, speed = [15.0, 20.0], lamps = [Vector3(0.60, 0.68, 2.30), Vector3(0.68, 0.86, -2.32)], paint = [Color(0.92, 0.92, 0.90), Color(0.50, 0.53, 0.56), Color(0.20, 0.32, 0.42)]},
	pickup = {size = Vector3(1.86, 1.8, 5.5), mass = 2000.0, speed = [16.0, 22.0], lamps = [Vector3(0.74, 0.98, 2.64), Vector3(0.82, 1.0, -2.66)], paint = [Color(0.10, 0.10, 0.11), Color(0.88, 0.88, 0.86), Color(0.45, 0.47, 0.50)]},
	van = {size = Vector3(1.4, 1.85, 3.45), mass = 900.0, speed = [12.0, 16.0], lamps = [Vector3(0.48, 0.72, 1.72), Vector3(0.61, 0.72, -1.74)], paint = [Color(0.88, 0.88, 0.86), Color(0.88, 0.88, 0.86), Color(0.42, 0.55, 0.62)]},
	loader = {size = Vector3(1.32, 1.6, 3.15), mass = 520.0, speed = [8.0, 11.0], lamps = [Vector3(0.0, 0.93, 1.24), Vector3(0.54, 0.56, -1.60)], paint = [Color(0.10, 0.42, 0.16), Color(0.10, 0.26, 0.52), Color(0.52, 0.09, 0.08)]},
}
const ORDER := ["truck", "", "rickshaw", "car", "truck", "", "rickshaw", "car", "", ""] # "": one of REST, others in every drive
const REST := ["sedan", "fastback", "saloon", "hybrid", "pickup", "van", "loader"]
const HOLD := 7.0       # m/s^2 the tyres of one that was hit give
const STARTLED := 0.4   # s until its driver has found the brake
const SEEN := 75.0      # m: farther away nobody sees its wheels
const HORNS := {        # Hz of its tones: whole tens, see _horn()
	car = [420, 510],
	big = [150, 190, 250],
	small = [640, 760],
}
const HORNS_AT_ONCE := 3
const EARSHOT := 150.0  # m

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
	var held := 0.0       # s it has been standing
	var red := 0.0        # s the brake lights stay on
	var bend := 0.0       # 1/m: how sharply it is turning left
	var at := Vector3.INF # where it was put last: the physics engine moves it on from there
	var felt := Vector2.ZERO # m/s^2 to its left and forwards
	var rolled := 0.0     # m its wheels have
	var steer := 0.0      # rad its front wheels are turned to the left
	var tilt := Vector2.ZERO # rad its body leans to the right and dips its nose...
	var rock := Vector2.ZERO # ...and how fast that changes
	var locked := false   # parked: nobody in it, handbrake on
	var loose := 0.0      # s since it was hit
	var minds := false    # it is the player who holds it up
	var quiet := 0        # physics frame until which its driver leaves the horn alone
	var skin: ShaderMaterial # the valley road: each has its own
	var paint: Color

class Horn:
	var box: AudioStreamPlayer3D
	var v: Vehicle
	var left := 0.0       # s
	var beeps := false

var vehicles: Array[Vehicle] = []
var _main: Node
var _car: RigidBody3D
var _n: int
var _step: float         # m between road samples
var _prev_p := Vector3.INF
var _share: float = Cars.Kit.Gfx.crowd() # another choice makes this node anew
var _rng := RandomNumberGenerator.new()
var _horns: Array[Horn] = []
static var _tones := {}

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
	_add_horns()
	_n = _main._trk.size()
	_step = _main._trk[0].distance_to(_main._trk[1])
	var meshes := {}
	var rest := REST.duplicate()
	rest.shuffle()
	var many := ceili(COUNT * _share)
	for i in many:
		var v := Vehicle.new()
		v.kind = ORDER[i] if ORDER[i] else rest.pop_back()
		v.dir = 1.0 if i % 8 in [0, 2, 3, 5] else -1.0 # each lane gets all three kinds
		v.off = -LANE * v.dir
		var k: Dictionary = KINDS[v.kind]
		v.half = k.size.z * 0.5
		v.wide = k.size.x
		v.paint = k.paint[i % k.paint.size()]
		if not meshes.has(v.kind):
			meshes[v.kind] = [Cars.model(v.kind), _glow(k.lamps)]
		v.skin = Cars.material(v.kind, meshes[v.kind][0])
		v.body = _make_body(k, meshes[v.kind][0], v.skin)
		v.glow = MeshInstance3D.new()
		v.glow.mesh = meshes[v.kind][1]
		v.glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		v.glow.visible = false
		v.body.add_child(v.glow)
		vehicles.append(v)
		_respawn(v, -SPAN + (i + 0.5) * 2.0 * SPAN / many)

func _make_body(k: Dictionary, mesh: Mesh, skin: Material = null) -> RigidBody3D:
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
	mi.material_override = skin
	b.add_child(mi)
	add_child(b)
	return b

func set_headlights(on: bool) -> void: # called by weather.gd
	for v in vehicles:
		v.glow.visible = on

func _process(delta: float) -> void:
	for v in vehicles:
		if v.body.global_position.distance_squared_to(_car.global_position) < SEEN * SEEN:
			_ride(v, delta)
		v.skin.set_shader_parameter("coat", Cars.coat(Cars.state(v.paint, 1.0 if v.red > 0.0 else 0.0, v.rolled, v.steer, v.tilt)))

# Its wheels and its springs as they are drawn. Nothing in here moves the vehicle.
func _ride(v: Vehicle, delta: float) -> void:
	var speed := v.body.linear_velocity.dot(v.body.global_basis.z)
	if not v.locked:
		v.rolled = fposmod(v.rolled + speed * delta, 1000.0)
	if speed > 0.5 and not v.hit:
		v.steer = lerpf(v.steer, clampf(atan(v.bend * v.half * 1.2), -0.6, 0.6), minf(delta * 8.0, 1.0)) # 1.2: from axle to axle
	delta = minf(delta, 0.04)
	var to := Vector2(clampf(v.felt.x * (0.014 if v.wide > 2.0 else 0.009), -0.07, 0.07), clampf(v.felt.y * -0.0045, -0.03, 0.03)) # a tail that rises more looks as if it flew
	v.rock += ((to - v.tilt) * 70.0 - v.rock * 5.5) * delta # it rocks a little when it has stopped
	v.tilt += v.rock * delta

func _physics_process(delta: float) -> void:
	_blow(delta)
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
			_skid(v, delta)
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
		v.minds = want < v.cruise * 0.5
		for o in vehicles:
			if o != v:
				want = _limit(v, want, o.u, o.off, o.half, o.speed * o.dir)
		if v.minds:
			_grumble(v, want)
		var before := v.speed
		v.speed = move_toward(v.speed, want, (9.0 if want < v.speed else 2.5) * delta)
		v.held = v.held + delta if v.speed < 0.3 else 0.0
		v.red = 0.3 if want < before - 0.3 or v.speed < 0.3 else v.red - delta
		v.felt = Vector2(v.bend * v.speed * v.speed, (v.speed - before) / delta)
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
		if v.gap < 0.8:
			_honk(v, 0.35)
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
	_turned(v, z, (a + b) * 0.5)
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
	_settle(v)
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
			v.loose = 0.0
			v.red = 1e9
			v.quiet = 0
			_honk(v, 1.2)
			if knock < 0.0:
				knock = (_car.linear_velocity * Vector3(1, 0, 1)).distance_to(_car._prev_h)
			if _main.story:
				_main.story.hit(maxf(knock * 2.5, 15.0))
			v.body.gravity_scale = 1.0
			v.body.collision_mask = 1 | LAYER | 4

func _settle(v: Vehicle) -> void: # as if nothing had happened
	v.hit = false
	v.held = 0.0
	v.red = 0.0
	v.bend = 0.0
	v.steer = 0.0
	v.felt = Vector2.ZERO
	v.tilt = Vector2.ZERO
	v.rock = Vector2.ZERO
	v.minds = false
	v.body.physics_material_override.friction = 0.6

# It is about to be put at `to`, pointing along z: how sharp is the bend that it drives?
func _turned(v: Vehicle, z: Vector3, to: Vector3) -> void:
	var way := v.at.distance_to(to)
	v.at = to
	if way > 0.02 and way < 3.0: # farther: it was not driven there
		v.bend = lerpf(v.bend, clampf(v.body.basis.z.cross(z).y / way, -0.3, 0.3), 0.2)

# One that was hit stands on its tyres: they roll on until the driver has found the brake, but hardly let it slide sideways. On its side or its
# roof the body itself scrapes along.
func _skid(v: Vehicle, delta: float) -> void:
	var b := v.body
	v.loose += delta
	var at := b.global_position
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 0.4, 1)
	var on := b.global_basis.y.y > 0.8 and not b.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
	b.physics_material_override.friction = 0.05 if on else 0.6
	var x := b.global_basis.x
	var z := b.global_basis.z
	var was := b.linear_velocity
	if on:
		var brake := 6.0 if v.locked or v.loose > STARTLED else 0.3
		for k: float in [-0.6, 0.6]: # the axles
			var arm := z * v.half * k
			var go := was + b.angular_velocity.cross(arm)
			var stop := Vector2(-go.dot(x), clampf(-go.dot(z), -brake * delta, brake * delta)).limit_length(HOLD * delta)
			b.apply_impulse((x * stop.x + z * stop.y) * b.mass * 0.5, b.global_basis * b.center_of_mass + arm)
			v.felt = v.felt.lerp(stop / delta, 0.2)
	else:
		v.felt = Vector2.ZERO

# ---------------- The horn ----------------
func _add_horns() -> void:
	for nm: String in HORNS:
		if not _tones.has(nm):
			_tones[nm] = _horn(HORNS[nm])
	for i in HORNS_AT_ONCE:
		var h := Horn.new()
		h.box = AudioStreamPlayer3D.new()
		h.box.bus = &"WORLD"
		h.box.unit_size = 16.0
		h.box.max_db = -4.0
		h.box.max_distance = EARSHOT * 1.5
		add_child(h.box)
		_horns.append(h)

static func _horn(tones: Array) -> AudioStreamWAV: # a tenth of a second again and again: tones of whole tens of Hz close without a click
	const MIX := 22050
	var data := PackedByteArray()
	data.resize(MIX / 10 * 2)
	for i in MIX / 10:
		var y := 0.0
		for hz: int in tones:
			var a := TAU * hz * i / MIX
			y += sin(a) + 0.7 * sin(2.0 * a) + 0.6 * sin(3.0 * a) + 0.4 * sin(4.0 * a) + 0.3 * sin(5.0 * a)
		data.encode_s16(i * 2, int(tanh(y / tones.size() * 1.6) * 26000.0)) # the plate that rattles in it
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = MIX
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = MIX / 10 - 1 # see Sound.loop()
	w.data = data
	return w

func _honk(v: Vehicle, long: float, beeps := false) -> void: # s; beeps: a few short ones
	if Engine.get_physics_frames() < v.quiet or v.body.global_position.distance_squared_to(_car.global_position) > EARSHOT * EARSHOT:
		return
	for h in _horns:
		if h.v == null:
			h.v = v
			h.left = long
			h.beeps = beeps
			h.box.stream = _tones["small" if v.kind in ["rickshaw", "loader"] else "big" if v.wide > 2.0 else "car"]
			h.box.position = v.body.position
			h.box.volume_db = -60.0
			h.box.play()
			v.quiet = Engine.get_physics_frames() + int(60.0 * (long + randf_range(2.0, 6.0)))
			return

func _blow(delta: float) -> void:
	for h in _horns:
		if h.v == null:
			continue
		h.left -= delta
		if h.left <= 0.0:
			h.v = null
			h.box.stop()
			continue
		h.box.position = h.v.body.position + Vector3.UP * 0.7
		var on := h.left > 0.05 and not (h.beeps and fmod(h.left, 0.4) < 0.13)
		h.box.volume_db = move_toward(h.box.volume_db, 0.0 if on else -60.0, delta * 1500.0)
		var leaves := (h.v.body.linear_velocity - _car.linear_velocity).dot((h.v.body.global_position - _car.global_position).normalized())
		h.box.pitch_scale = (0.94 + 0.12 * fposmod(h.v.cruise * 7.3, 1.0)) * 343.0 / (343.0 + clampf(leaves, -150.0, 150.0)) # no two alike

# The player is in his way: he cuts in, or stands there.
func _grumble(v: Vehicle, want: float) -> void:
	if v.speed - want > 5.0:
		_honk(v, 0.8)
	elif v.held > 3.0:
		_honk(v, 0.8, true)

# ---------------- models (forward = +Z, wheels on y = 0) ----------------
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
