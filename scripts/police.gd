extends Node3D
# Traffic rules and the police, only in free drive: speed limits, the highway's cameras, red lights, footpaths and crashes.
# Breaking a rule is a report. It costs nothing by itself: only if the police catch the player before it runs out is there a
# ticket, paid in SCORE. A child of the city traffic, which makes it: TRAFFIC OFF or another region ends it as well.
# The police car follows the way the player has driven, so it never has to look for one.

const Plan := preload("res://scripts/city_plan.gd")
const Props := preload("res://scripts/city_props.gd")
const Signals := preload("res://scripts/city_signals.gd")
const Look := preload("res://scripts/look.gd")

const HIGHWAY := 120       # km/h, on its boards
const FLASH := 130.0       # km/h: above it the cameras flash
const OVER := 10.0         # km/h above a city limit that nobody minds
const LONG := 3.0          # s above that until it is a report
const LAST := 90.0         # s a report lasts
const ASK := 10.0          # s to stop once the police ask for it
const FINES := {speed = 200, camera = 200, racing = 400, light = 300, footpath = 300, crash = 500}
const NOSE := 2.3          # m from the middle of the car to its nose
const ANSWERS := [ # what the player can say, what the officer says to it, and the fine is so many times as high
	["Sorry, officer. My mistake.", "Thank you for being honest. I will cut your fine in half.", 0.5, "HONEST DRIVER"],
	["The road was empty!", "Empty or not, the rules are the rules. Full fine.", 1.0, ""],
	["Do you know who I am?", "Yes. The driver in my report. Double fine.", 2.0, "BAD MANNERS"],
	["SKIP", "Drive safely.", 1.0, ""]]
# The police's cars, in the order in which they join in (models/police_car.py): their own numbers, not those of the traffic.
# top m/s (331, 288 and 241 km/h), pull m/s^2 (less and less towards the top), lamps: where they sit on the roof, wheel: its radius
const KINDS := [
	{model = "police", size = Vector3(2.02, 1.38, 4.95), mass = 1700.0, big = false, top = 92.0, pull = 12.0, lamps = Vector3(0, 1.456, -0.18), wheel = 0.37},
	{model = "police_sheriff", size = Vector3(2.0, 1.46, 4.95), mass = 1800.0, big = false, top = 80.0, pull = 10.5, lamps = Vector3(0, 1.539, -0.20), wheel = 0.368},
	{model = "police_suv", size = Vector3(2.06, 1.95, 5.0), mass = 2500.0, big = false, top = 67.0, pull = 9.0, lamps = Vector3(0, 2.067, 0.10), wheel = 0.42}]
const JOIN := [0.0, 7.0, 14.0] # s of chase after which each of them comes; at once if he does not stop
const STOP := 24.0         # m/s^2, hardest braking
const PLAN := 15.0         # what it reckons with when it comes up to somebody or to a bend
const GRIP := 20.0         # m/s^2 sideways in a bend
const NEAR := 45.0         # m: from here on it asks the player to stop
const SIGHT := 60.0        # m: closer than this the report's clock waits
const GRID := 2.0          # m between the points of the way
const WAY := 500           # so many of them
const RED := Color(1.0, 0.06, 0.05)
const BLUE := Color(0.08, 0.25, 1.0)
const GLOW := """
shader_type canvas_item;
void fragment() {
	float side = step(0.5, UV.x);
	float edge = smoothstep(0.36, 0.5, abs(UV.x - 0.5));
	float beat = step(0.5, fract(TIME * 1.6 + side * 0.5));
	COLOR = vec4(mix(vec3(1.0, 0.06, 0.05), vec3(0.08, 0.25, 1.0), side), edge * beat * 0.55);
}
"""
const GREY := """
shader_type canvas_item;
void fragment() { COLOR = vec4(vec3(dot(texture(TEXTURE, UV).rgb, vec3(0.3, 0.59, 0.11)) * 1.25), 1.0); }
"""

var rows := {}             # kind of offence -> [text, fine, what the officer says about it]; empty = no report
var clock := 0.0           # s the report still lasts
var cops: Array[Cop] = []
var out: bool:             # at least one of them is on the road
	get: return cops.any(func(c: Cop) -> bool: return c.out)
var asked := false         # it wants the player to stop
var fled := false          # and he did not
var tickets := 0
var _main: Node
var _traffic: Node3D
var _car: RigidBody3D
var _limit := 0            # km/h here; 0 = none
var _fast := 0.0           # 0..1: how full the speeding meter is
var _worst := Vector2.ZERO # km/h and the limit there, while it fills
var _zone := 0             # km/h: the limit in the report
var _s := NAN              # m along the highway a step ago
var _street: Plan.Street   # the one the car is in
var _line := []            # the stop line ahead
var _crossed := false
var _ran := false
var _walk := 0.0           # s with two wheels on a footpath
var _warned := 0.0         # s a warning still counts
var _count := 0.0          # s left to stop
var _still := 0.0          # s the player has stood in front of the police
var _wait := 0.0           # s until the police car sets out; below 0 it looks for a place
var _gate := false         # it waits at the city gate
var _brake := false        # PULL OVER was pressed
var _way := PackedVector3Array() # where the player has driven
var _since := 0.0          # s the chase has lasted
var _was := Vector3.INF
var _note := []            # [title, text, s]: what the chip says when there is nothing else
var _photo: SubViewport
var _ui: Control
var _chip: PanelContainer
var _chip_text: Array[Label] = []
var _sign: Label
var _meter: ProgressBar
var _slow: Label
var _pull: Button
var _voice: Label
var _white: ColorRect
var _edge: ColorRect
var _card: CanvasLayer

class Cop: # one police car
	var unit               # a Driver of city_traffic.gd
	var spec: Dictionary
	var out := false       # on the road
	var at := 0            # the point of _way it heads for
	var bar: Array[Node3D] = []
	var wheels := []       # [node, its basis in the model]
	var turned := 0.0      # rad the wheels have rolled
	var steer := 0.0
	var tail: BaseMaterial3D
	var siren: AudioStreamPlayer3D

func prepare(traffic: Node3D) -> void: # the slow part; regions.gd has it done on its thread
	_traffic = traffic
	_main = traffic._main
	add_to_group(&"police")
	var wail := _wail()
	for spec: Dictionary in KINDS:
		var c := Cop.new()
		c.spec = spec
		c.unit = traffic.Driver.new()
		c.unit.kind = "police"
		c.unit.spec = spec
		c.unit.half = spec.size.z * 0.5
		c.unit.wide = spec.size.x
		c.unit.brake = PLAN
		c.unit.headway = 0.25
		c.unit.sight = 100.0
		c.unit.body = traffic._make_body(spec, null)
		_model(c)
		c.siren = AudioStreamPlayer3D.new()
		c.siren.stream = wail
		c.siren.bus = &"WORLD"
		c.siren.unit_size = 12.0
		c.siren.max_distance = 260.0
		c.unit.body.add_child(c.siren)
		c.unit.body.visible = false
		c.unit.body.process_mode = Node.PROCESS_MODE_DISABLED
		cops.append(c)

# The one closest to the player; null if none is on the road.
func nearest() -> Cop:
	var best: Cop = null
	for c in cops:
		if c.out and (best == null or _off(c) < _off(best)):
			best = c
	return best

func _off(c: Cop) -> float:
	return c.unit.body.global_position.distance_to(_car.global_position)

func _ready() -> void:
	_car = _main.car
	_photo = SubViewport.new()
	_photo.size = Vector2i(320, 200)
	_photo.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var cam := Camera3D.new()
	cam.fov = 26.0
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # or the picture is taken on its way there
	_photo.add_child(cam)
	add_child(_photo)
	_build_hud()
	_main.map_ctl.draw.connect(_draw_dot)

func _exit_tree() -> void:
	if is_instance_valid(_car):
		_calm()
	if is_instance_valid(_ui):
		_main.speed_label.self_modulate = Color.WHITE
		_ui.queue_free()

func _notification(what: int) -> void:
	if what == NOTIFICATION_DISABLED and is_instance_valid(_ui): # the car has left for another region
		reset()
		_ui.visible = false

func reset() -> void: # also called by main.gd, for a fresh start
	_done()
	for c in cops:
		_away(c)
	_way.clear()
	_was = Vector3.INF
	_s = NAN
	_line = []
	_street = null
	_walk = 0.0
	_main.speed_label.self_modulate = Color.WHITE
	_warned = 0.0
	_note = []
	if is_instance_valid(_card):
		_card.queue_free()
	_card = null

func _physics_process(delta: float) -> void:
	_ui.visible = _main.roam and _main.race == null
	if not _ui.visible:
		if not rows.is_empty() or out:
			reset()
		return
	if _car.frozen: # the free camera
		return
	var p := _car.global_position
	if _was != Vector3.INF and _was.distance_to(p) > 25.0: # put somewhere else
		reset()
	_was = p
	var kmh := _flat(_car.linear_velocity).length() * 3.6
	var city: Node3D = _traffic.get_parent()
	var w: Vector3 = city.where(p)
	if w.x == city.TOWN:
		_town(p, w.y > 0.0, kmh, delta)
		_s = NAN
	elif w.x == 0.0:
		_highway(city, w.y, kmh)
	else:
		_limit = 0
		_s = NAN
	if w.x != city.TOWN:
		_fast = 0.0
		_walk = 0.0
	_warned -= delta
	_remember(p)
	_police(p, kmh, delta)
	_show(kmh, w, city, delta)

# ---------------- The rules ----------------
func _town(p: Vector3, deck: bool, kmh: float, delta: float) -> void:
	var q := _flat(p) - Plan.MID
	if _street == null or Engine.get_physics_frames() % 4 == 0: # it looks through all of them
		_street = Plan.nearest(q)[0]
	var s := _street
	var u := (q - s.from).dot(s.dir)
	var on: bool = deck or (u > 0.0 and u < s.length and absf((q - s.from).cross(s.dir)) < s.spec.half + s.spec.walk)
	if on: # on a crossing the limit of the street before still holds
		_limit = int(Props.LIMITS["A" if deck else s.kind])
	elif _limit == 0 or _limit == HIGHWAY:
		_limit = 50
	var fast := on and kmh > _limit + OVER
	if fast and kmh - _limit > _worst.x - _worst.y:
		_worst = Vector2(kmh, _limit)
	_fast = clampf(_fast + (delta / LONG if fast else -delta / 1.5), 0.0, 1.0)
	if _fast == 1.0 and (not rows.has("speed") or _worst.x > rows.speed[3] + 1.0):
		_zone = int(_worst.y)
		report("speed", "SPEEDING  %.0f in a %.0f zone" % [_worst.x, _worst.y], FINES.speed, "%.0f in a %.0f zone." % [_worst.x, _worst.y], _worst.x)
	elif _fast == 1.0: # he goes on and on
		clock = LAST
	if _fast == 0.0:
		_worst = Vector2.ZERO
	if deck:
		_walk = 0.0
		_line = []
		return
	_red_light(s, u)
	var off := 0
	for wheel: Node3D in _car._hub_y:
		var r := _flat(wheel.global_position) - Plan.MID - s.from
		var v := absf(r.dot(Vector2(-s.dir.y, s.dir.x)))
		off += int(r.dot(s.dir) > 0.0 and r.dot(s.dir) < s.length and v > s.spec.half + 0.1 and v < s.spec.half + s.spec.walk)
	_walk = _walk + delta if off > 1 and kmh > 10.0 else minf(_walk, 0.0) + (delta if _walk < 0.0 else 0.0)
	if _walk > 1.0 and not rows.has("footpath"):
		if _warned > 0.0:
			report("footpath", "DRIVING ON THE FOOTPATH", FINES.footpath, "The footpath is for people, not for cars.")
		else:
			_warned = 20.0
			_walk = -1.5 # time to leave it
			_note = ["FOOTPATH", "get back on the road", 3.0]

# The light counts at the moment the nose crosses the line; whoever stops right behind it is forgiven.
func _red_light(s: Plan.Street, u: float) -> void:
	var way := _flat(_car.global_basis.z).normalized().dot(s.dir)
	if absf(way) < 0.7:
		return
	var left := (s.length - Plan.STOP - u if way > 0.0 else u - Plan.STOP) - NOSE # m from the nose to the line
	var key := [s.a, s.b, way > 0.0]
	if key != _line:
		_line = key
		_crossed = left < 0.0
		_ran = false
	if left > 0.5:
		_crossed = false
		_ran = false
	elif left < 0.0 and not _crossed:
		_crossed = true
		var c := s.b if way > 0.0 else s.a
		_ran = Plan.lights(c) and _traffic._signals.state(c, absf(s.dir.x) > 0.5) == Signals.RED and _car.linear_velocity.dot(_car.global_basis.z) > 1.0
	if _ran and left < -3.0:
		_ran = false
		report("light", "RED LIGHT", FINES.light, "You drove through a red light.")

func _highway(city: Node3D, s: float, kmh: float) -> void:
	_limit = HIGHWAY
	for c: Array in city.CAMERAS:
		if not is_nan(_s) and (s - _s) * c[1] > 0.0 and (_s - c[0]) * c[1] < 0.0 and (s - c[0]) * c[1] >= 0.0 and kmh > FLASH:
			(_photo.get_child(0) as Camera3D).look_at_from_position(city.point(city.links[0], c[0] + 13.0 * c[1], c[2]) + Vector3.UP * 5.0, _car.global_position + Vector3.UP * 0.4)
			_photo.render_target_update_mode = SubViewport.UPDATE_ONCE
			_white.color.a = 0.85
			_main.sfx.one("shift", -4.0, 2.0)
			report("camera", "SPEED CAMERA  %.0f, limit %d" % [kmh, HIGHWAY], FINES.racing if kmh > 200.0 else FINES.camera, "%.0f on the highway." % kmh, kmh)
			_gate = c[1] > 0.0 and not out
	_s = s

func crashed(into: Vector3, closing: float) -> void: # called by city_traffic.gd: the player has met somebody who is there
	if _ui.visible and closing > 5.0 and _flat(_car.linear_velocity).dot(_flat(into - _car.global_position).normalized()) > 5.0: # not if he was run into
		report("crash", "HIT A VEHICLE", FINES.crash, "You hit another vehicle.")

func report(kind: String, text: String, fine: int, say: String, worst := 0.0) -> void:
	if rows.has(kind) and (worst == 0.0 or worst <= rows[kind][3]):
		clock = LAST
		return
	if rows.is_empty():
		_wait = 5.0
		_since = 0.0
		fled = false
	if not rows.has(kind):
		_main.sfx.one("time_up", -10.0, 1.5)
	rows[kind] = [text, fine, say, worst]
	clock = LAST

func _done() -> void: # the report is over
	rows.clear()
	fled = false
	_gate = false
	_fast = 0.0
	_worst = Vector2.ZERO
	_calm()

func total() -> int:
	var sum := 0
	for r: Array in rows.values():
		sum += r[1]
	return sum * (2 if fled else 1)

# ---------------- The police car ----------------
func _remember(p: Vector3) -> void:
	if not _traffic._here and not out:
		_way.clear()
	elif _way.is_empty() or _way[-1].distance_to(p) > GRID:
		_way.append(p)
		if _way.size() > WAY:
			_way.remove_at(0)
			for c in cops:
				c.at = maxi(c.at - 1, 0)

func _police(p: Vector3, kmh: float, delta: float) -> void:
	if rows.is_empty():
		for c in cops:
			if c.out: # they stay behind
				_stand(c, delta)
				if _off(c) > 150.0 or (_off(c) > 50.0 and _traffic._hidden(_flat(c.unit.body.position))):
					_away(c)
		return
	var first := nearest()
	var d := _off(first) if first else INF
	if d > SIGHT:
		clock -= delta
		if clock <= 0.0:
			_done()
			_note = ["YOU GOT AWAY", "no ticket this time", 4.0]
			return
	_wait -= delta
	if first and not _gate:
		_since += delta
	for i in cops.size():
		var c := cops[i]
		if not c.out:
			if _gate and i == 0 and _traffic._here:
				_wait_at_gate(c)
			elif _wait < 0.0 and not _gate and (_traffic._here or first) and (i == 0 or first) and (fled or rows.size() > i or _since >= JOIN[i]):
				_send(c, p)
		elif _gate: # the player comes by
			_stand(c, delta)
			if not _way.is_empty() and _way[-1].distance_to(c.unit.body.global_position) < _way[c.at].distance_to(c.unit.body.global_position):
				c.at = _way.size() - 1 # if he turns round before the gate, it takes up his way from here
			if (p - c.unit.body.global_position).dot(c.unit.body.global_basis.z) > 4.0:
				_gate = false
				c.at = maxi(_way.size() - 2, 0)
		else:
			_follow(c, p, delta)
			if _off(c) > SIGHT and (c.unit.held > 6.0 or c.at == 0) and _traffic._hidden(_flat(c.unit.body.position)): # it lies on its roof, is stuck or has lost the way: it comes again
				_away(c)
				_wait = 3.0
	if first == null or not first.out:
		return
	if not asked and d < NEAR and not _gate:
		asked = true
		_count = ASK
		_voice.text = "\"%s, pull over!\"" % _car.spec.name
	elif asked and d > 120.0: # out of sight; it has to find him again
		_calm()
	if not asked:
		return
	if _brake:
		if _car.throttle_override != 0.0:
			_brake = false
			_car.brake_override = 0.0
		else:
			_car.brake_override = 1.0
	_still = _still + delta if kmh < 4.0 and d < 18.0 else 0.0
	if kmh >= 4.0:
		_count = maxf(_count - delta, 0.0)
		fled = fled or _count == 0.0
	if _still > 1.5:
		_caught()

func _calm() -> void: # nobody asks the player to stop any more
	asked = false
	_still = 0.0
	if _brake:
		_car.brake_override = 0.0
	_brake = false

func _put(c: Cop, at: Vector3, way: Vector2) -> void:
	c.out = true
	c.unit.hit = false
	c.unit.held = 0.0
	c.unit.speed = 0.0
	c.unit.body.process_mode = Node.PROCESS_MODE_INHERIT
	c.unit.body.visible = true
	c.unit.body.gravity_scale = 0.0
	c.unit.body.collision_mask = 4
	c.unit.body.global_transform = Transform3D(Basis(Vector3(way.y, 0, -way.x), Vector3.UP, Vector3(way.x, 0, way.y)), at)
	_set_down(c, 1.0)
	c.unit.body.reset_physics_interpolation()

func _away(c: Cop) -> void:
	c.out = false
	_traffic.visible = _traffic._here or out
	if not out:
		_gate = false
		_calm()
	if c.unit.body.visible:
		c.unit.body.visible = false
		c.unit.body.process_mode = Node.PROCESS_MODE_DISABLED

func _wait_at_gate(c: Cop) -> void: # beside the way in from the highway
	var city: Node3D = _traffic.get_parent()
	var l = city.links[0]
	var s: float = l.length - 26.0
	_put(c, city.point(l, s, 1.4 - city._wide(l, s)), city.dir_at(l, s))
	c.at = 0 # not that of an older chase

func _send(c: Cop, p: Vector3) -> void: # on the way the player came, where he does not see it appear
	var far := maxf(70.0 + _wait * 2.0, 30.0)
	for i in range(_way.size() - 2, 0, -1):
		if _way[i].distance_to(p) > far and not cops.any(func(o: Cop) -> bool: return o.out and o.unit.body.global_position.distance_to(_way[i]) < 15.0):
			if _traffic._hidden(_flat(_way[i] - _traffic.global_position)):
				c.at = i + 1
				_put(c, _way[i], _flat(_way[i + 1] - _way[i]).normalized())
				c.unit.speed = minf(_flat(_car.linear_velocity).length(), 25.0)
				_wait = 1.0
			return

func _stand(c: Cop, delta: float) -> void:
	if c.unit.hit or _traffic._run_into(c.unit, delta):
		_shake_off(c, delta)
		return
	c.unit.speed = move_toward(c.unit.speed, 0.0, STOP * delta)
	_roll(c, _flat(c.unit.body.global_basis.z).normalized())

func _shake_off(c: Cop, delta: float) -> void: # somebody ran into it: it lies where the blow has thrown it, then drives on
	c.unit.held = c.unit.held + delta if c.unit.body.linear_velocity.length_squared() < 0.5 else 0.0
	if c.unit.held > 1.5 and c.unit.body.global_basis.y.y > 0.95:
		c.unit.hit = false
		c.unit.speed = 0.0
		c.unit.body.gravity_scale = 0.0
		c.unit.body.collision_mask = 4

func _follow(c: Cop, p: Vector3, delta: float) -> void:
	if c.unit.hit or _traffic._run_into(c.unit, delta):
		_shake_off(c, delta)
		return
	var at := _flat(c.unit.body.global_position)
	var z := _flat(c.unit.body.global_basis.z).normalized()
	while c.at < _way.size() - 1 and _flat(_way[c.at]).distance_to(at) < 4.0 + c.unit.speed * 0.25:
		c.at += 1
	var to := (_flat(_way[c.at]) - at).normalized() if not _way.is_empty() else z
	var turn := z.angle_to(to)
	var gap: float = c.unit.body.global_position.distance_to(p)
	var want := minf(c.spec.top, _flat(_car.linear_velocity).length() + 10.0 + maxf(gap - 20.0, 0.0) * 0.6)
	if absf(turn) > 0.6:
		want = minf(want, 6.0)
	var far := 0.0
	for i in range(c.at + 3, mini(c.at + 100, _way.size() - 3), 3): # bends ahead, and room to brake for them
		var here := _flat(_way[i] - _way[i - 3])
		var next := _flat(_way[i + 3] - _way[i])
		far += here.length()
		want = minf(want, sqrt(GRIP * next.length() / maxf(absf(here.angle_to(next)), 0.01) + 2.0 * PLAN * far))
	want = minf(want, _traffic._follow(c.unit, gap - c.unit.half - _traffic.CAR_HALF, _flat(_car.linear_velocity).length(), 6.0)) # round a corner as well
	for o in cops:
		if o != c and o.out:
			want = minf(want, _traffic._dodge(c.unit, o.unit.body, 100.0))
	for some: Array in [_traffic.vehicles, _traffic._knocked]:
		for o in some:
			if o.lane == null and not o.hit: # not on the road at the moment
				continue
			var free: float = _traffic._dodge(c.unit, o.body, 100.0)
			if free < want:
				want = free
				if free < 4.0 and o.lane and _traffic._hidden(_flat(o.body.position)): # nobody sees that it makes way
					_traffic._leave(o)
					_traffic._enter(o, _flat(p - _traffic.global_position), _traffic.NEAR, true)
	c.unit.held = c.unit.held + delta if c.unit.speed < 0.3 else 0.0
	c.steer = clampf(turn * 2.0, -0.5, 0.5)
	c.tail.emission_energy_multiplier = 3.0 if want < c.unit.speed - 0.5 or c.unit.speed < 0.3 else 0.6
	c.unit.speed = move_toward(c.unit.speed, maxf(want, 0.0) if want > 0.3 else 0.0, (STOP if want < c.unit.speed else c.spec.pull * (1.0 - 0.7 * c.unit.speed / c.spec.top)) * delta)
	_roll(c, z.rotated(clampf(turn * 5.0, -1.7, 1.7) * delta * clampf(c.unit.speed / 4.0, 0.0, 1.0)))

func _roll(c: Cop, z: Vector2) -> void: # the physics engine moves it on
	var y: float = c.unit.body.global_basis.z.y
	var f := Vector3(z.x, y, z.y).normalized()
	var x := Vector3.UP.cross(f).normalized()
	c.unit.body.global_transform = Transform3D(Basis(x, f.cross(x), f), c.unit.body.global_position)
	_set_down(c, 0.35)
	c.unit.body.linear_velocity = c.unit.body.global_basis.z * c.unit.speed
	c.unit.body.angular_velocity = Vector3.ZERO

func _set_down(c: Cop, share: float) -> void: # both axles on what is under them
	var t: Transform3D = c.unit.body.global_transform
	var ends: Array[Vector3] = []
	for e: float in [-1.4, 1.4]:
		var at := t * Vector3(0, 0, e)
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.2, at + Vector3.DOWN * 3.0, 1)
		ray.exclude = [_car.get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		ends.append(Vector3(at.x, lerpf(at.y, hit.position.y, share), at.z) if hit else at)
	var z := (ends[1] - ends[0]).normalized()
	var x := Vector3.UP.cross(z).normalized()
	c.unit.body.global_transform = Transform3D(Basis(x, z.cross(x), z), (ends[0] + ends[1]) * 0.5)

func _process(delta: float) -> void:
	var beat := fmod(Time.get_ticks_msec() * 0.0016, 1.0) < 0.5
	var heard := nearest() # three sirens at once are only noise
	for c in cops:
		var on := c.out and not rows.is_empty()
		if c.out:
			c.turned = fmod(c.turned + c.unit.speed / c.spec.wheel * delta, TAU)
			for w: Array in c.wheels:
				w[0].basis = Basis(Vector3.UP, c.steer if "_F" in w[0].name else 0.0) * Basis(Vector3.RIGHT, c.turned) * w[1]
		for i in c.bar.size():
			c.bar[i].visible = on and (i % 2 == 0) == beat
		if (on and c == heard) != c.siren.playing and c.siren.is_inside_tree():
			c.siren.playing = on and c == heard

func _draw_dot() -> void: # on main.gd's radar
	if not out or rows.is_empty() or not _ui.visible:
		return
	var ctl: Control = _main.map_ctl
	var r := ctl.size.x * 0.5
	for c in cops:
		if not c.out:
			continue
		var at := _flat(c.unit.body.global_position - _car.global_position) * (r - 8.0) / 500.0
		ctl.draw_circle(Vector2(r, r) + at.limit_length(r - 8.0), 7.0, RED if fmod(Time.get_ticks_msec() * 0.0016, 1.0) < 0.5 else Color(0.35, 0.55, 1.0))

static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)

# ---------------- What it looks and sounds like ----------------
func _model(c: Cop) -> void: # models/police_car.py; the lamps on its roof are nodes of their own, they flash
	var car: Node3D = load("res://assets/%s.glb" % c.spec.model).instantiate()
	c.unit.body.add_child(car)
	for mi: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if mi.name.begins_with("Wheel_"):
			c.wheels.append([mi, mi.basis])
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if m.resource_name in ["Mat_Paint", "Mat_TwoTone"]:
				m.metallic = 0.3
				m.roughness = 0.2
				m.clearcoat_enabled = true
				m.clearcoat_roughness = 0.03
			elif "Taillight" in m.resource_name:
				m.emission_enabled = true
				m.emission = RED
				c.tail = m
	for i in 2:
		var lamp := Node3D.new()
		lamp.position = c.spec.lamps + Vector3(0.29 - 0.58 * i, 0, 0)
		for size: float in [0.0, 2.6]: # the lamp, and its shine
			var mi := MeshInstance3D.new()
			var look := StandardMaterial3D.new()
			look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			look.albedo_color = [RED, BLUE][i]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if size == 0.0:
				mi.mesh = BoxMesh.new()
				mi.mesh.size = Vector3(0.52, 0.09, 0.24)
			else:
				mi.mesh = QuadMesh.new()
				mi.mesh.size = Vector2(size, size)
				look.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
				look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
				look.albedo_texture = _main._soft_tex(2.2)
			mi.material_override = look
			lamp.add_child(mi)
		c.bar.append(lamp)
		c.unit.body.add_child(lamp)

func _wail() -> AudioStreamWAV: # up and down in 3 s, a whole number of waves so that the loop has no click
	var rate: int = _main.sfx.MIX
	var data := PackedFloat32Array()
	data.resize(rate * 3 + 1)
	for i in data.size():
		if i % 500 == 0:
			_main.Gfx.rest()
		var t := float(i) / rate
		var ph := TAU * (900.0 * t - 300.0 * 3.0 / TAU * (cos(TAU * t / 3.0) - 1.0))
		data[i] = sin(ph) + 0.35 * sin(ph * 2.0) + 0.2 * sin(ph * 3.0)
	var w: AudioStreamWAV = _main.sfx._wav(data)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = data.size() - 1 # as in sound.gd _loop
	return w

# ---------------- On the screen ----------------
func _build_hud() -> void:
	var size: Vector2 = _main._ui_size
	var h := size.y
	var mid := size.x * 0.5
	_ui = Control.new()
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.visible = false
	_main._hud.add_child(_ui)
	_main._hud.move_child(_ui, 1) # below the buttons
	_edge = ColorRect.new()
	_white = ColorRect.new()
	for r: ColorRect in [_edge, _white]:
		r.size = size
		r.color = Color(1, 1, 1, 0)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ui.add_child(r)
	_edge.material = _shader(GLOW)
	_sign = Label.new()
	var ring := StyleBoxFlat.new()
	ring.bg_color = Color(0.97, 0.97, 0.95)
	ring.border_color = Color(0.80, 0.05, 0.06)
	ring.set_border_width_all(roundi(h * 0.014))
	ring.set_corner_radius_all(roundi(h * 0.06))
	ring.anti_aliasing_size = 1.5
	_sign.add_theme_stylebox_override("normal", ring)
	_sign.add_theme_font_override("font", _bold())
	_sign.add_theme_color_override("font_color", Color(0.06, 0.06, 0.07))
	_sign.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sign.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sign.position = Vector2(mid + h * 0.245, h * 0.035)
	_sign.size = Vector2.ONE * h * 0.12
	_ui.add_child(_sign)
	_chip = PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Look.YELLOW
	box.set_corner_radius_all(roundi(h * 0.02))
	box.content_margin_left = h * 0.022
	box.content_margin_right = h * 0.022
	box.content_margin_top = h * 0.004
	box.content_margin_bottom = h * 0.008
	_chip.add_theme_stylebox_override("panel", box)
	_chip.position.y = h * 0.03
	_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", roundi(-h * 0.008))
	_chip.add_child(col)
	for px: float in [0.038, 0.030]:
		var l := Look.label("", px * 390.0, Look.INK, h / 390.0)
		col.add_child(l)
		_chip_text.append(l)
	_ui.add_child(_chip)
	_slow = _main._hud_label(0.04, HORIZONTAL_ALIGNMENT_CENTER)
	_slow.text = "SLOW DOWN"
	_slow.add_theme_color_override("font_color", Color("ff8a7a"))
	_slow.position = Vector2(mid - h * 0.2, h * 0.27)
	_slow.size = Vector2(h * 0.4, h * 0.05)
	_ui.add_child(_slow)
	_meter = ProgressBar.new()
	_meter.show_percentage = false
	_meter.max_value = 1.0
	_meter.step = 0.0
	for part: Array in [["background", Color(0, 0, 0, 0.55)], ["fill", Color("ff5a48")]]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = part[1]
		sb.set_corner_radius_all(roundi(h * 0.007))
		_meter.add_theme_stylebox_override(part[0], sb)
	_meter.position = Vector2(mid - h * 0.16, h * 0.335)
	_meter.size = Vector2(h * 0.32, h * 0.016)
	_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_meter)
	_voice = _main._hud_label(0.045, HORIZONTAL_ALIGNMENT_CENTER)
	_voice.position = Vector2(mid - size.x * 0.25, h * 0.70)
	_voice.size = Vector2(size.x * 0.5, h * 0.07)
	_ui.add_child(_voice)
	_pull = Look.button("PULL OVER", 24, true, h / 390.0)
	_pull.focus_mode = Control.FOCUS_NONE
	_pull.position = Vector2(mid - h * 0.24, h * 0.79)
	_pull.size = Vector2(h * 0.48, h * 0.15)
	_pull.pressed.connect(func(): _brake = true)
	_ui.add_child(_pull)

func _shader(code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = code
	return m

func _bold() -> FontVariation:
	var f := FontVariation.new()
	f.base_font = ThemeDB.fallback_font
	f.variation_embolden = 0.9
	return f

func _show(kmh: float, w: Vector3, city: Node3D, delta: float) -> void:
	var h: float = _main._ui_size.y
	_white.color.a = move_toward(_white.color.a, 0.0, delta * 3.0)
	_white.visible = _white.color.a > 0.0
	_sign.visible = _limit > 0
	if _sign.visible and _sign.text != str(_limit):
		_sign.text = str(_limit)
		_sign.add_theme_font_size_override("font_size", roundi(h * (0.055 if _limit < 100 else 0.043)))
	_main.speed_label.self_modulate = Color("ff8a7a") if _limit > 0 and kmh > _limit + 1.0 else Color.WHITE
	_slow.visible = _fast > 0.0 and not rows.has("speed")
	_meter.visible = _slow.visible
	_meter.value = _fast
	_edge.visible = asked
	_pull.visible = asked and not _brake and kmh > 4.0
	_voice.visible = asked
	var text := []
	if asked:
		text = ["POLICE", "stay where you are"] if kmh < 4.0 else ["STOP NOW", "%d, doubled" % total()] if fled else ["POLICE", "stop within %d s" % ceili(_count)]
	elif not _note.is_empty():
		text = [_note[0], _note[1]]
		_note[2] -= delta
		if _note[2] <= 0.0:
			_note = []
	elif not rows.is_empty():
		text = ["REPORTED", "%d if caught, %d s" % [total(), ceili(clock)]]
	elif w.x == 0.0:
		var way := signf(_flat(_car.linear_velocity).dot(city.dir_at(city.links[0], w.y)))
		for c: Array in city.CAMERAS:
			var left: float = (c[0] - w.y) * c[1]
			if way == c[1] and left > 0.0 and left < 300.0:
				text = ["SPEED CAMERA", "in %d m, limit %d" % [ceili(left / 10.0) * 10, HIGHWAY]]
	_chip.visible = not text.is_empty()
	for i in text.size():
		_chip_text[i].text = text[i]
	_chip.reset_size()
	_chip.position.x = (_main._ui_size.x * 0.5 - h * 0.32) - _chip.size.x # it ends at the speedometer

# ---------------- Caught ----------------
func _k() -> float: # as in look.gd, but a tablet is too narrow for that size
	return minf(_main._ui_size.y / 390.0, _main._ui_size.x / 620.0)

func _open() -> VBoxContainer: # a card over the standing game
	if is_instance_valid(_card):
		_card.queue_free()
	get_tree().paused = true
	var k := _k()
	var card := CanvasLayer.new()
	card.layer = 5 # below the pause menu
	card.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(card)
	_card = card
	var root := ColorRect.new()
	root.color = Color(0.02, 0.025, 0.035, 0.25)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	card.add_child(root)
	root.add_child(Look.shade(Vector2(0, 1), Vector2(0.55, -0.4), 0.95))
	var margin := Look.margin(k, 22.0)
	root.add_child(margin)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_END
	col.add_theme_constant_override("separation", roundi(7 * k))
	margin.add_child(col)
	_main._hud.visible = false
	var pause: CanvasLayer = _main._pause_ui
	var back := func() -> void: # RESUME leads back to this card, MAIN MENU ends it
		if pause.visible or _card != card:
			return
		if _main.menu and _main.menu.visible:
			reset()
			return
		get_tree().paused = true
		_main._hud.visible = false
	pause.visibility_changed.connect(back)
	card.tree_exiting.connect(func():
		pause.visibility_changed.disconnect(back)
		if _card == null: # not when another card took its place
			_main._hud.visible = not pause.visible)
	return col

func _close() -> void:
	_card.queue_free()
	_card = null
	get_tree().paused = false

func _caught() -> void:
	_calm()
	var k := _k()
	var col := _open()
	_look_back()
	col.add_child(Look.label("OFFICER", 17, Look.YELLOW, k))
	var says := " ".join(rows.values().map(func(r: Array) -> String: return r[2]))
	col.add_child(_text(("I asked you to stop. " if fled else "") + says + (" Are you late for something?" if rows.has("speed") or rows.has("camera") else " What do you have to say?"), 19, k))
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", roundi(10 * k))
	row.add_theme_constant_override("v_separation", roundi(8 * k))
	col.add_child(row)
	for a: Array in ANSWERS:
		var b := Look.button(a[0], 17, false, k)
		b.custom_minimum_size.y = 48 * k
		b.pressed.connect(_ticket.bind(a))
		row.add_child(b)
	(row.get_child(0) as Button).grab_focus()

func _ticket(a: Array) -> void:
	var k := _k()
	var col := _open()
	var pay := roundi(total() * a[2])
	var reply: String = a[1]
	if a[2] > 1.0 and rows.has("camera"):
		reply = "Yes. The driver who did %.0f past our camera. Double fine." % rows.camera[3]
	elif a == ANSWERS[1] and rows.has("speed"):
		reply = "Empty or not, the sign says %d. Full fine." % _zone
	var had: int = _main.score
	_main.score = maxi(had - pay, 0)
	tickets += 1
	col.add_child(_text("OFFICER: " + reply, 15, k))
	col.add_child(Look.label("TRAFFIC TICKET", 28, Look.TEXT, k))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(20 * k))
	col.add_child(row)
	if rows.has("camera"):
		var photo := TextureRect.new()
		photo.texture = _photo.get_texture()
		photo.material = _shader(GREY)
		photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		photo.custom_minimum_size = Vector2(176, 110) * k
		photo.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(photo)
	var list := GridContainer.new()
	list.columns = 2
	list.add_theme_constant_override("h_separation", roundi(26 * k))
	list.add_theme_constant_override("v_separation", 0)
	row.add_child(list)
	var add := func(text: String, sum: String, size := 14.5, col2 := Look.TEXT) -> void:
		list.add_child(Look.label(text, size, col2, k))
		var l := Look.label(sum, size, col2, k)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		list.add_child(l)
	for r: Array in rows.values():
		add.call(r[0], str(r[1]))
	if fled:
		add.call("DID NOT STOP", "x2")
	if a[3] != "":
		add.call(a[3], "x" + String.num(a[2]))
	add.call("TOTAL", "-%d" % pay, 20, Look.YELLOW)
	col.add_child(Look.label("SCORE  %d  >  %d      TICKETS SO FAR  %d" % [had, _main.score, tickets], 15, Look.SUB, k))
	var go := Look.button("DRIVE ON", 21, true, k)
	go.custom_minimum_size = Vector2(190, 48) * k
	go.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	go.pressed.connect(_close)
	col.add_child(go)
	go.grab_focus()
	_done()

func _text(text: String, size: float, k: float) -> Label:
	var l := Look.label(text, size, Look.TEXT, k)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _look_back() -> void: # both cars in the picture; the game's own camera takes over again after the card
	var at: Transform3D = _car.global_transform
	var aim: Vector3 = at.origin.lerp(nearest().unit.body.global_position, 0.7) + Vector3.UP * 0.2
	for from: Vector3 in [Vector3(-3.4, 1.5, 3.6), Vector3(3.4, 1.5, 3.6), Vector3(-1.5, 4.0, 5.0), Vector3(0.0, 7.0, 6.0)]:
		var eye := at * from
		var ray := PhysicsRayQueryParameters3D.create(at.origin + Vector3.UP * 1.6, eye, 1)
		ray.exclude = [_car.get_rid()]
		if get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			_main.cam.look_at_from_position(eye, aim)
			_main.cam.fov = 52.0
			_main._cam_ready = false
			return
