extends "res://scripts/car.gd"
# Another player's car: looks like car.gd, but is moved between the states that player sends. The physics engine does not know
# it: hit() works out a crash with it. Each phone moves only its own car. Because of the delay often only one of the two phones
# sees the cars touch, so every state also carries the sum of all pushes given to one other car: that phone adds what it missed.

const SIZE := 46          # bytes of one state (room.gd knows it too)
const DELAY := 120.0      # ms drawn behind the newest state, so a late or lost packet is not seen
const REACH := 250.0      # ms to keep rolling when nothing arrives
const TALL := 1.2         # m: further apart in height is one car above the other
const BOUNCE := 0.3
const HIT_MAX := 20.0     # m/s a crash may change a car's speed by
const SEEN := 300.0       # ms in which both phones find the same crash
const PART := 2.5         # m/s at which two cars that overlap move apart
const STEER_MAX := 0.45

var gate := 0             # gates passed
var delay := DELAY
var live := false         # near us: drawn where it is now, not DELAY ago, so that what is seen is what is hit
var _buf: Array = []      # [t, position, rotation, velocity, steer, flags, yaw rate], oldest first
var _off := INF           # our clock minus the sender's, for the quickest packets
var _clock := INF         # _off eased: a new quickest packet must not shift the car in one frame
var _now := 0.0           # ms
var _shove := Vector3.ZERO # what our hit did to it, until its own states show it
var _shove_at := -INF     # ...on the sender's clock
var _shove_from := Vector3.ZERO # ...and its velocity before
var given := Vector3.ZERO # all pushes we found and gave it: N s to the east and south, and its yaw, N m s
var given_at := -INF      # ms, our clock
var _taken := Vector3.INF # the same sum from it for us, as last heard
var _due := Vector3.ZERO  # what came in and is not on our car yet
var _own := Vector3.ZERO  # what our own finds gave our car, until its sum has them too
var _last: Array = []     # state drawn from in the last frame
var _gap := Vector3.ZERO  # a new state corrects the guess: the difference fades instead of jumping
var _gap_rot := Quaternion.IDENTITY
var _hubs := {}           # wheel -> [place, radius]
var _roll := 0.0
var _tag: Label3D

func _ready() -> void:
	super()
	freeze = true
	collision_layer = 0
	collision_mask = 0
	contact_monitor = false
	for w: VehicleWheel3D in _hub_y:
		_hubs[w] = [Vector3(w.position.x, _hub_y[w], w.position.z), w.wheel_radius]
	body.position.y = spec.ride
	# Cars of one model share their materials: without its own tail lights this car would brake with the player's.
	_tail_mats.clear()
	for mi: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count() if mi.mesh else 0:
			var m := mi.get_active_material(s) as BaseMaterial3D
			if m and "Taillight" in m.resource_name:
				m = m.duplicate()
				mi.set_surface_override_material(s, m)
				_tail_mats.append(m)

func _physics_process(_delta: float) -> void:
	pass

func _integrate_forces(_state: PhysicsDirectBodyState3D) -> void:
	pass

func label(text: String) -> void:
	_tag = Label3D.new()
	_tag.text = text
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.position.y = 2.1
	_tag.fixed_size = true # readable from far behind
	_tag.pixel_size = 0.0007
	_tag.font_size = 64
	_tag.outline_size = 16
	add_child(_tag)

static func pack(t: int, car: Node3D, passed: int, to := 0, push_sum := Vector3.ZERO) -> PackedByteArray: # to: slot of the car push_sum is for
	var b := PackedByteArray()
	b.resize(SIZE)
	b.encode_u32(0, t)
	var p: Vector3 = car.global_position
	var r: Quaternion = car.global_basis.get_rotation_quaternion()
	var q := Vector4(r.x, r.y, r.z, r.w)
	for i in 3:
		b.encode_float(4 + 4 * i, p[i])
		b.encode_s16(24 + 2 * i, clampi(roundi(car.linear_velocity[i] * 100.0), -32767, 32767))
	for i in 4:
		b.encode_s16(16 + 2 * i, roundi(q[i] * 32767.0))
	b.encode_s8(30, roundi(clampf(car.steering / STEER_MAX, -1.0, 1.0) * 127.0))
	b.encode_u8(31, int(car.is_braking()) | int(car.gear == -1) << 1)
	b.encode_u8(32, passed)
	b.encode_u8(33, to)
	for i in 3:
		b.encode_float(34 + 4 * i, push_sum[i])
	return b

# From another phone, so anything may be in it. False = not used.
func push(b: PackedByteArray, now: int, me := 0) -> bool:
	if b.size() != SIZE:
		return false
	var p := Vector3(b.decode_float(4), b.decode_float(8), b.decode_float(12))
	var q := Quaternion(b.decode_s16(16), b.decode_s16(18), b.decode_s16(20), b.decode_s16(22))
	if not p.is_finite() or p.length() > 40000.0 or q.length_squared() < 1.0:
		return false
	var t := b.decode_u32(0)
	if not _buf.is_empty() and t < _buf[-1][0] - 5000: # no late packet: that player has started anew
		_buf.clear()
		_last = []
		_shove = Vector3.ZERO
		_shove_at = -INF
		_off = INF
		_taken = Vector3.INF
	if not _buf.is_empty() and t <= _buf[-1][0]:
		return false
	var o := float(now) - t
	_off = o if o < _off or o > _off + 500.0 else lerpf(_off, o, 0.01)
	q = q.normalized()
	var spin := 0.0
	if not _buf.is_empty() and t - _buf[-1][0] < 300:
		spin = clampf((_buf[-1][2] * Vector3.BACK).signed_angle_to(q * Vector3.BACK, Vector3.UP) * 1000.0 / (t - _buf[-1][0]), -3.0, 3.0)
	_buf.append([t, p, q, Vector3(b.decode_s16(24), b.decode_s16(26), b.decode_s16(28)) / 100.0,
		b.decode_s8(30) / 127.0 * STEER_MAX, b.decode_u8(31), spin])
	if _buf.size() > 40:
		_buf.pop_front()
	gate = b.decode_u8(32)
	var sum := Vector3(b.decode_float(34), b.decode_float(38), b.decode_float(42))
	if me and b.decode_u8(33) == me and sum.is_finite():
		_due += sum - (_taken if _taken.is_finite() else Vector3.ZERO)
		_taken = sum
	return true

func _process(delta: float) -> void:
	# Runs on frame time, led gently by the real clock: whole milliseconds alone make the car shiver.
	_now += delta * 1000.0
	var real := Time.get_ticks_usec() / 1000.0
	_now = real if absf(_now - real) > 100.0 else lerpf(_now, real, 0.05)
	advance(_now, delta)

# Where state `a` leads to by time t of the sender: [position, rotation, velocity]
func _ahead(a: Array, t: float) -> Array:
	var h := clampf(t - a[0], 0.0, REACH) / 1000.0
	var v: Vector3 = a[3]
	var at: Vector3 = a[1] + v.rotated(Vector3.UP, a[6] * h * 0.5) * h
	if not _shown(a):
		v += _shove
		at += _shove * clampf(t - _shove_at, 0.0, REACH) / 1000.0
	return [at, Quaternion(Vector3.UP, a[6] * h) * a[2], v]

func _shown(a: Array) -> bool: # does state `a` have our last hit in it?
	return a[0] >= _shove_at + SEEN or (a[3] - _shove_from).dot(_shove) >= 0.5 * _shove.length_squared()

func advance(now: float, delta: float) -> void:
	if _buf.is_empty():
		return
	delay = move_toward(delay, 0.0 if live else DELAY, delta * 60.0) # slowly: it looks 6 % faster or slower meanwhile
	_clock = _off if absf(_clock - _off) > 500.0 else move_toward(_clock, _off, delta * 50.0) # at most 5 % faster or slower
	var t := now - _clock - delay
	while _buf.size() > 2 and _buf[1][0] <= t:
		_buf.pop_front()
	var a: Array = _buf[0]
	if _buf.size() > 1 and _buf[1][0] <= t:
		a = _buf[1]
	var at: Vector3 = a[1]
	var rot: Quaternion = a[2]
	if a == _buf[0] and _buf.size() > 1 and t > a[0]:
		var b: Array = _buf[1]
		var h: float = (b[0] - a[0]) / 1000.0
		var k: float = (t - a[0]) / (b[0] - a[0])
		if a[1].distance_to(b[1]) < maxf(a[3].length(), b[3].length()) * h * 2.0 + 5.0: # further = respawned: jump
			at = at.bezier_interpolate(a[1] + a[3] * h / 3.0, b[1] - b[3] * h / 3.0, b[1], k)
			rot = rot.slerp(b[2], k)
	elif t > a[0]:
		var guess := _ahead(a, t)
		at = guess[0]
		rot = guess[1]
		if not is_same(a, _last) and not _last.is_empty():
			var old := _ahead(_last, t)
			_gap += old[0] - at
			_gap_rot = _gap_rot * old[1] * rot.inverse()
			if _gap.length() > 5.0: # respawned: jump
				_gap = Vector3.ZERO
				_gap_rot = Quaternion.IDENTITY
	_last = a
	_gap *= exp(-10.0 * delta)
	_gap_rot = _gap_rot.normalized().slerp(Quaternion.IDENTITY, 1.0 - exp(-10.0 * delta))
	global_transform = Transform3D(Basis(_gap_rot * rot), at + _gap)
	linear_velocity = a[3]
	var braking: bool = a[5] & 1
	if braking != _was_braking:
		_was_braking = braking
		for m in _tail_mats:
			m.emission_energy_multiplier = TAIL_BRAKE if braking else TAIL_ON
		if _tail_glow:
			_tail_glow.albedo_color.a = 1.0 if braking else 0.22
	for l in _rev_lights:
		l.visible = a[5] & 2
	if front_rotor:
		pose_bike(a[3].dot(global_basis.z), a[6], a[4], delta)
	_roll += a[3].dot(global_basis.z) * delta
	for w: VehicleWheel3D in _hubs:
		var turn := Basis(Vector3.UP, a[4] if w.use_as_steering else 0.0)
		w.transform = Transform3D(turn * Basis(Vector3.RIGHT, fmod(_roll / _hubs[w][1], TAU)), _hubs[w][0])

# Our car against this one: [change of our velocity, of our yaw rate, power in m/s, where]; [] = nothing.
func hit(state: PhysicsDirectBodyState3D, car: Node3D, now: float) -> Array:
	if _buf.is_empty() or _clock == INF or now - _clock - _buf[-1][0] > REACH: # a phone that fell silent: nobody is there
		_due = Vector3.ZERO
		return []
	var t := now - _clock
	var he := _ahead(_buf[-1], t)
	var apart: Vector3 = he[0] - state.transform.origin
	var got := _touch(state, car, now, he, apart)
	if _due != Vector3.ZERO:
		if now - given_at > SEEN:
			_own = Vector3.ZERO
		var due := Vector2(_due.x, _due.y)
		var had := clampf(Vector2(_own.x, _own.y).dot(due) / maxf(due.length_squared(), 1.0), 0.0, 1.0)
		var rest := _due * (1.0 - had)
		_own -= _due * had
		_due = Vector3.ZERO
		if apart.length() < 15.0: # from another phone: only a car that is here can push
			var dv: Vector3 = (Vector3(rest.x, 0, rest.y) / car.mass).limit_length(HIT_MAX)
			if got.is_empty():
				got = [Vector3.ZERO, 0.0, 0.0, state.transform.origin + apart * 0.5]
			got[0] += dv
			got[1] += clampf(rest.z / (1.4 * car.mass), -3.0, 3.0)
			got[2] = maxf(got[2], dv.length())
	return got

func _touch(state: PhysicsDirectBodyState3D, car: Node3D, now: float, he: Array, apart: Vector3) -> Array: # both as boxes seen from above
	if absf(apart.y) > TALL or apart.length_squared() > 36.0:
		return []
	var d := _flat(apart)
	var half := _half_of(car)
	var half2 := _half_of(self)
	var mine := _axes(state.transform.basis)
	var his := _axes(Basis(he[1]))
	var deep := INF
	var n := Vector2.ZERO # from it to us, the shortest way out
	for x: Vector2 in mine + his:
		var o := _reach(mine, x, half) + _reach(his, x, half2) - absf(x.dot(d))
		if o <= 0.0:
			return []
		if o < deep:
			deep = o
			n = -x if x.dot(d) > 0.0 else x
	var at := Vector2.ZERO # the middle of the corners that are inside the other car, from our middle
	var count := 0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var a: Vector2 = mine[0] * half.x * sx + mine[1] * half.y * sz
			if absf((a - d).dot(his[0])) <= half2.x and absf((a - d).dot(his[1])) <= half2.y:
				at += a
				count += 1
			var b: Vector2 = d + his[0] * half2.x * sx + his[1] * half2.y * sz
			if absf(b.dot(mine[0])) <= half.x and absf(b.dot(mine[1])) <= half.y:
				at += b
				count += 1
	at = at / count if count else d * 0.5
	var arm := at.y * n.x - at.x * n.y # yaw a push along n gives us, and it
	var arm2 := (at.y - d.y) * n.x - (at.x - d.x) * n.y
	var m: float = car.mass
	var m2: float = spec.mass
	var closing: float = -_flat(state.linear_velocity - he[2]).dot(n) - state.angular_velocity.y * arm + _buf[-1][6] * arm2
	var push := 0.0
	if closing > 0.0: # 1.4: yaw inertia, see car.gd
		push = closing * (1.0 + BOUNCE) / (1.0 / m + 1.0 / m2 + arm * arm / (1.4 * m) + arm2 * arm2 / (1.4 * m2))
		push = minf(push, HIT_MAX * minf(m, m2))
		if _shown(_buf[-1]):
			_shove = Vector3.ZERO
			_shove_from = _buf[-1][3]
		_shove -= Vector3(n.x, 0, n.y) * push / m2
		_shove_at = now - _clock
		if now - given_at > SEEN:
			_own = Vector3.ZERO
		given_at = now
		given -= Vector3(n.x, n.y, arm2) * push
		_own += Vector3(n.x, n.y, arm) * push
	var part := maxf(minf(deep * 12.0, PART) - maxf(-closing, 0.0) - maxf(closing, 0.0) * BOUNCE, 0.0) * 0.5
	return [Vector3(n.x, 0, n.y) * (push / m + part), push * arm / (1.4 * m), closing, state.transform.origin + Vector3(at.x, 0.6, at.y)]

# Half the width and length of the car as it is drawn. The hull in car.gd is up to 0.7 m longer at each end: cars banged in the air.
# shortcut: the box is centred on the car, up to 0.2 m out on the F1 cars' long nose; give it a middle if that shows
static func _half_of(car: Node3D) -> Vector2:
	if not car.has_meta(&"half"):
		var box := AABB()
		for mi: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
			var to := mi.transform
			var n := mi.get_parent()
			while n != car:
				to = n.transform * to
				n = n.get_parent()
			box = box.merge(to * mi.get_aabb())
		car.set_meta(&"half", Vector2(minf(box.size.x * 0.5, car.spec.hull.x), minf(box.size.z * 0.5, 2.9)))
	return car.get_meta(&"half")

static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)

static func _axes(b: Basis) -> Array[Vector2]: # sideways and forwards
	var f := _flat(b.z).normalized()
	return [Vector2(f.y, -f.x), f]

static func _reach(axes: Array[Vector2], x: Vector2, half: Vector2) -> float:
	return half.x * absf(axes[0].dot(x)) + half.y * absf(axes[1].dot(x))
