extends "res://scripts/car.gd"
# Another player's car: looks like car.gd, but touches nothing and is moved between the states that player sends.

const SIZE := 33          # bytes of one state
const DELAY := 120.0      # ms drawn behind the newest state, so a late or lost packet is not seen
const REACH := 250.0      # ms to keep rolling when nothing arrives
const STEER_MAX := 0.45

var gate := 0             # gates passed
var delay := DELAY
var _buf: Array = []      # [t, position, rotation, velocity, steer, flags], oldest first
var _off := INF           # our clock minus the sender's, for the quickest packets
var _clock := INF         # _off eased: a new quickest packet must not shift the car in one frame
var _now := 0.0           # ms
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

static func pack(t: int, car: Node3D, passed: int) -> PackedByteArray:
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
	return b

# From another phone, so anything may be in it. False = not used.
func push(b: PackedByteArray, now: int) -> bool:
	if b.size() != SIZE:
		return false
	var p := Vector3(b.decode_float(4), b.decode_float(8), b.decode_float(12))
	var q := Quaternion(b.decode_s16(16), b.decode_s16(18), b.decode_s16(20), b.decode_s16(22))
	if not p.is_finite() or p.length() > 20000.0 or q.length_squared() < 1.0:
		return false
	var t := b.decode_u32(0)
	if not _buf.is_empty() and t <= _buf[-1][0]:
		return false
	var o := float(now) - t
	_off = o if o < _off or o > _off + 500.0 else lerpf(_off, o, 0.01)
	_buf.append([t, p, q.normalized(), Vector3(b.decode_s16(24), b.decode_s16(26), b.decode_s16(28)) / 100.0,
		b.decode_s8(30) / 127.0 * STEER_MAX, b.decode_u8(31)])
	if _buf.size() > 40:
		_buf.pop_front()
	gate = b.decode_u8(32)
	return true

func _process(delta: float) -> void:
	# Runs on frame time, led gently by the real clock: whole milliseconds alone make the car shiver.
	_now += delta * 1000.0
	var real := Time.get_ticks_usec() / 1000.0
	_now = real if absf(_now - real) > 100.0 else lerpf(_now, real, 0.05)
	advance(_now, delta)

func advance(now: float, delta: float) -> void:
	if _buf.is_empty():
		return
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
		at += a[3] * minf(t - a[0], REACH) / 1000.0
	global_transform = Transform3D(Basis(rot), at)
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
	_roll += a[3].dot(global_basis.z) * delta
	for w: VehicleWheel3D in _hubs:
		var turn := Basis(Vector3.UP, a[4] if w.use_as_steering else 0.0)
		w.transform = Transform3D(turn * Basis(Vector3.RIGHT, fmod(_roll / _hubs[w][1], TAU)), _hubs[w][0])
