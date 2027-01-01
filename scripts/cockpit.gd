extends Node3D
# The inside of the player's car, seen with the INSIDE camera. models/cockpits.py builds one for each car (assets/cockpits/<car>.glb);
# a car that has none yet has no INSIDE view. What moves is found by its node's name: SteerWheel, Pedal_Gas, Pedal_Brake, Glass_L and
# Glass_R, Wiper_*, Paddle_*, Lever, Lamp_Start; Screen_* are displays drawn here, Glass_Front is where the rain runs down, Eye is the
# driver's head and carries what else is to be known (`told`). The driver's hands are one model for all cars (models/hands.py).

const Look := preload("res://scripts/look.gd")
const DIR := "res://assets/cockpits/"
const PITCH := deg_to_rad(-13.0)     # the driver looks a little down
const FOV := 74.0
const LEAN := 0.16                   # m the eye is ahead of the driver's: a wide road, and the speed still shows through the wheel (from 0.24 SHAHEEN's did not)
const TURN_MIN := deg_to_rad(55.0)   # the wheel turns at least this far for full steering: at speed the real angle is hardly seen
const PRESS := Vector2(0.24, -0.20)  # rad the gas and the brake pedal go down (one stands on the floor, the other hangs)
const HEAD := Vector2(2.0, 0.9)      # rad the head turns to a side and down
const GLASS_TIME := 1.4              # s for the windows to go down
const HOLD := deg_to_rad(50.0)       # turned further than this the wheel slides through the hands: else an arm covers the meters
const YOKE := deg_to_rad(65.0)       # a wheel that is not round turns only this far, the hands never leave their places on it
const GRIP := deg_to_rad(8.0)        # the hands are this much above a quarter to three
const WRIST := Vector3(0.046, -0.030, -0.112) # in the left hand, as in models/hands.py
const SHIFT_TIME := 0.5              # s the hand is off the wheel for a gear
const TOUCH := 0.22                  # s a hand takes from the wheel to a switch
const GLANCE := Vector2(-0.22, -0.24)  # rad: the keys of the windows lie low on the door
const TIP := Vector3(0.040, 0.029, 0.060) # of the left forefinger, in models/hands.py's Point_L
const WIPE := 1.5                    # s a wiper takes there and back
const NIGHT_LIGHT := 0.6             # of the lamp over the dashboard
const LAYER := 2                     # no direct sun and no contact shadow of the car in here, see main.gd
const OUT := 4                       # layer meanwhile of the car's own parts that are in the way: every camera but the driver's still sees it (the police take photos)

var eye := Vector3.ZERO
var told := {}             # from the model: hide (names of parts that are in the way), open (no windows), dial, top km/h, text...
var look := Vector2.ZERO   # rad the driver's head is turned: to the left, up
var windows_down := false
var _car: VehicleBody3D
var _wheel: Node3D
var _gas: Node3D
var _brake: Node3D
var _rest := {}            # moving part -> its transform in the model
var _panes := {}           # window -> m it slides
var _hidden: Array[MeshInstance3D] = []
var _lamp: StandardMaterial3D
var _dial: ShaderMaterial
var _text := {}            # name -> Label3D
var _labels: Array[GeometryInstance3D] = [] # what goes dark with the displays
var _turn := 0.0
var _foot := Vector2.ZERO
var _glass := 0.0
var _centre: ShaderMaterial
var _road: MeshInstance3D   # the roads on the map of the centre screen, null without one
var _road_at := Vector2.INF # where they were last looked up
var _power := 0.0          # 0..1: the displays light up
var _hands: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _lever: Node3D         # none where buttons do it
var _paddles: Array[Node3D] = [] # up, down
var _gear := "N"
var _gear_kmh := 0.0
var _up := false           # the last change was to a higher gear
var _busy := 0.0           # s left of a gear change
var _stick := Vector3.ZERO # where the lever stands: left, turned, forwards
var _by_hand := false      # this change needs the lever
var _nudge := false        # ...which only tips and comes back
var _reach := 0.0          # 0 the left hand is on the wheel .. 1 on the lever
var _points: Array[Node3D] = [] # the hands with the forefinger out
var _jobs := [[], []]      # of each hand: [where, what it does], the first one is being done
var _go := [0.0, 0.0]      # 0 on the wheel .. 1 on the switch
var _spot := [Vector3.ZERO, Vector3.ZERO]
var _window_key := Vector3.ZERO
var horn := false          # the right hand lies on the hub
var wiping := false        # the switch; the driver works it as rain begins and ends
var _unwiped := 0.0        # 0..1: how far the drops have closed again over a glass that nobody wipes
var _wipers: Array[Node3D] = []
var _swing := 0.0          # rad, a turn is there and back; it counts on, so that no two wipes leave the same drops
var _rain := 0.0           # outside, 0..1
var _wet := 0.0            # on the glass
var _dark := false
var _drops: Array[ShaderMaterial] = [] # windscreen, side windows
var _night_light: SpotLight3D

static func path(spec: Dictionary) -> String:
	return DIR + str(spec.model).get_file()

static func has(spec: Dictionary) -> bool:
	return spec.style == "BIKE" or ResourceLoader.exists(path(spec))

func setup(car: VehicleBody3D) -> void:
	_car = car
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF # moved every frame, not every physics step
	var model: Node3D = load(path(car.spec)).instantiate()
	var seat: Node3D = model.get_node("Eye")
	told = JSON.parse_string(seat.get_meta("extras").cockpit)
	eye = seat.position + Vector3(0, 0, 0.0 if told.open else LEAN)
	var skin := {} # name of a material -> the car's own, painted as the player chose
	for n: MeshInstance3D in car.body.find_children("*", "MeshInstance3D", true, false):
		if told.hide.any(func(s: String): return str(n.name).trim_suffix("_001") == s.trim_suffix("$") if s.ends_with("$") else str(n.name).begins_with(s)):
			_hidden.append(n)
			for s in n.mesh.get_surface_count():
				var m := n.get_active_material(s)
				skin[m.resource_name] = m
	add_child(model)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.layers = LAYER
		_rest[mi] = mi.transform
		for s in mi.mesh.get_surface_count():
			(mi.mesh.surface_get_material(s) as BaseMaterial3D).metallic_specular = 0.2 # the open sky does not shine in here
		if str(mi.name).begins_with("Wiper_"):
			_wipers.append(mi)
		elif str(mi.name) == "Glass_Front":
			mi.visible = false
			mi.set_surface_override_material(0, _rain_on(told.up, true))
		elif str(mi.name).begins_with("Glass_"):
			mi.material_overlay = _rain_on([0, 1, 0], false)
			_panes[mi] = mi.get_aabb().size.y + 0.012
		elif str(mi.name).begins_with("Shell"): # an older car's body, with its cabin cut open: it stands in the sun like the rest of the car
			mi.layers = 1
			for s in mi.mesh.get_surface_count():
				mi.set_surface_override_material(s, skin.get(mi.mesh.surface_get_material(s).resource_name.trim_prefix("Shell_")))
	_wheel = model.get_node("SteerWheel")
	_gas = model.get_node("Pedal_Gas")
	_brake = model.get_node("Pedal_Brake")
	_lamp = (model.get_node("Lamp_Start") as MeshInstance3D).mesh.surface_get_material(0).duplicate()
	(model.get_node("Lamp_Start") as MeshInstance3D).set_surface_override_material(0, _lamp)
	_build_dials(model.find_child("Screen_Cluster", true, false)) # F1: on the wheel
	if model.has_node("Screen_Centre"):
		_build_centre(model.get_node("Screen_Centre"), car.spec.name)
	_lever = model.get_node_or_null("Lever")
	if model.has_node("Paddle_Up"):
		_paddles = [model.get_node("Paddle_Up"), model.get_node("Paddle_Down")]
	_build_hands()
	_night_light = SpotLight3D.new() # a weak lamp in the roof, in the colour of the dials: it falls on the dashboard, the wheel and the hands
	_night_light.light_cull_mask = LAYER
	_night_light.light_energy = 0.0
	_night_light.light_specular = 0.0
	_night_light.light_color = _colour(told.tint).lerp(Color(1.0, 0.9, 0.78), 0.75)
	_night_light.spot_range = 1.6
	_night_light.spot_angle = 68.0
	_night_light.spot_angle_attenuation = 0.6
	_night_light.position = Vector3(eye.x * 0.35, eye.y + 0.06, eye.z + 0.05)
	_night_light.basis = Basis.looking_at(_wheel.position * Vector3(0.6, 1, 1) - _night_light.position)
	add_child(_night_light)
	show_inside(true)

func show_inside(on: bool) -> void:
	visible = on
	look = Vector2.ZERO
	if not on: # nobody sees the hands: what they were about to do is done
		finish()
	for n in _hidden:
		n.layers = n.layers & ~1 | OUT if on else n.layers & ~OUT | 1

func turn_head(by: Vector2) -> void: # rad, as a finger moves over the screen
	look = Vector2(clampf(look.x + by.x, -HEAD.x, HEAD.x), clampf(look.y + by.y, -HEAD.y, HEAD.y * 0.6))

func head() -> Transform3D: # on the car's body
	var glance := smoothstep(0.0, 1.0, _go[1]) * GLANCE if _spot[1] == _window_key else Vector2.ZERO
	return Transform3D(Basis.from_euler(Vector3(PITCH + look.y + glance.y, PI + look.x + glance.x, 0)), eye)

func sway() -> Vector3: # m the driver's head is thrown about: forwards on the brakes, outwards in a bend
	return Vector3(clampf(_car.feel.g.x * -0.02, -0.035, 0.035), 0.0, clampf(_car.feel.g.z * -0.03, -0.035, 0.035))

func closed() -> float: # how much of the world's noise the car keeps out
	return 0.0 if told.open else 1.0 - 0.65 * _glass

# ---------------- the driver's hands ----------------
func _build_hands() -> void:
	var model: Node3D = load(DIR + "hands.glb").instantiate()
	add_child(model)
	var colours := {Glove = _colour(told.glove).linear_to_srgb(), Glove_Accent = _colour(told.accent).linear_to_srgb(), Sleeve = _colour(told.sleeve).linear_to_srgb()}
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.layers = LAYER
		for s in mi.mesh.get_surface_count():
			var m: StandardMaterial3D = mi.mesh.surface_get_material(s).duplicate()
			m.metallic_specular = 0.2
			m.albedo_color = colours.get(m.resource_name, m.albedo_color)
			mi.set_surface_override_material(s, m)
	_hands = [model.get_node("Hand_L"), model.get_node("Hand_R")]
	_arms = [model.get_node("Arm_L"), model.get_node("Arm_R")]
	_points = [model.get_node("Point_L"), model.get_node("Point_R")]
	_find_window_key()

# The keys on the arm rest of the driver's door carry white signs (models/cabins.py, doors()): the middle of these.
func _find_window_key() -> void:
	_window_key = _wheel.position + Vector3(-0.28, -0.04, 0.06) # SHAHEEN's, from models/cockpits.py
	var signs: MeshInstance3D = get_child(0).get_node_or_null("In_Sign")
	if signs == null or told.open:
		return
	var box := AABB()
	for s in signs.mesh.get_surface_count():
		for v: Vector3 in signs.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			var p := signs.transform * v
			var from := p - _wheel.position
			if from.x < -0.2 and from.y < 0.0 and absf(from.z) < 0.08:
				box = box.expand(p) if box.has_surface() or box.position else AABB(p, Vector3.ZERO)
	if box.position:
		_window_key = box.get_center()

# The hand that is nearer goes to the switch, and `act` is done as it touches.
func press(what: String, act: Callable) -> void:
	_jobs[0 if _place(what).x > _wheel.position.x else 1].append([what, act])

func finish() -> void: # without waiting for the hands
	for jobs: Array in _jobs:
		for job: Array in jobs:
			if job and job[1].is_valid():
				job[1].call()
		jobs.clear()
	_go = [0.0, 0.0]

func _place(what: String) -> Vector3: # where the finger goes
	var n: Vector3 = _rest[_wheel].basis.y
	var start: Vector3 = (get_child(0).get_node("Lamp_Start") as Node3D).position
	match what:
		"horn":
			return _wheel.position + n * 0.03
		"wiper", "signal": # the stalks behind the wheel
			return _wheel.position - n * 0.03 + Vector3.RIGHT * (told.rim + 0.02) * (1.0 if what == "wiper" else -1.0) + Vector3.UP * 0.05
		"window": # on the driver's door
			return _window_key
		"lights", "traction": # two keys on the centre screen, or beside START
			var side := 1.0 if what == "traction" else -1.0
			var screen: MeshInstance3D = get_child(0).get_node_or_null("Screen_Centre")
			if screen == null:
				return start + Vector3.RIGHT * 0.045 * side
			var size := screen.get_aabb().size
			var h := minf(size.x, size.y)
			return screen.transform * Vector3(-side * h * 0.17, -size.y * 0.5 + h * 0.075, 0.0)
	return start

func _work(delta: float) -> void:
	if horn and _jobs[1].is_empty():
		_jobs[1].append(["horn", Callable()])
	for i in 2:
		var jobs: Array = _jobs[i]
		if jobs.is_empty() or jobs[0].is_empty() or (_go[i] == 0.0 and i == 0 and _reach > 0.0): # on its way back, or at the gear lever
			_go[i] = move_toward(_go[i], 0.0, delta / TOUCH)
			if _go[i] == 0.0 and jobs and jobs[0].is_empty():
				jobs.pop_front()
			continue
		_spot[i] = _place(jobs[0][0])
		_go[i] = move_toward(_go[i], 1.0, delta / TOUCH)
		if _go[i] == 1.0 and not (horn and jobs[0][0] == "horn"):
			if jobs[0][1].is_valid():
				jobs[0][1].call()
			jobs[0] = []

func _place_hands() -> void:
	var n: Vector3 = _rest[_wheel].basis.y # to the driver
	for i in 2:
		var side := 1.0 - 2.0 * i # the driver's left is +x
		var turn := Basis(n, (_turn if told.get("yoke", false) else clampf(_turn, -HOLD, HOLD)) - side * GRIP)
		var at := Transform3D(turn * Basis(Vector3.RIGHT, Vector3.RIGHT.cross(n), -n), _wheel.position + turn * Vector3.RIGHT * side * told.rim)
		var elbow: Vector3 = _wheel.position + Vector3(side * (told.rim + 0.045), -0.13, -0.40)
		if i == 0 and _reach > 0.0:
			var k := smoothstep(0.0, 1.0, _reach)
			var top := _lever.transform * _at(told.lever.grip)
			var fist := Basis(Vector3.UP, Vector3.LEFT, Vector3.BACK) if told.lever.palm else Basis() # palm on the knob, or round a stick
			at = at.interpolate_with(Transform3D(fist, top), k)
			at.origin.y += 0.03 * sin(PI * k)
			elbow = elbow.lerp(top + Vector3(-0.10, -0.12, -0.34), k)
		var flat: bool = _jobs[i].size() > 0 and _jobs[i][0].size() > 0 and _jobs[i][0][0] == "horn" # the fist, not a finger
		if _go[i] > 0.0:
			var k := smoothstep(0.0, 1.0, _go[i])
			var tilt := Basis(Vector3.RIGHT, 0.7 if _spot[i] == _window_key else 0.0) # those keys lie flat on the arm rest
			var tip := Vector3.ZERO if flat else tilt * (TIP * Vector3(side, 1, 1))
			at = at.interpolate_with(Transform3D(tilt, _spot[i] - tip), k)
			at.origin.z -= 0.05 * sin(PI * k) # over the rim
			elbow = elbow.lerp(_spot[i] + Vector3(-0.10 * side, -0.16, -0.40), k)
		_points[i].visible = _go[i] > 0.4 and not flat
		_hands[i].visible = not _points[i].visible
		_points[i].transform = at
		_hands[i].transform = at
		var wrist := at * Vector3(WRIST.x * side, WRIST.y, WRIST.z)
		_arms[i].transform = Transform3D(Basis.looking_at(elbow - wrist), wrist)

static func _at(p: Array) -> Vector3:
	return Vector3(p[0], p[1], p[2])

# The paddles are pulled, a lever moves with the hand on it: through its gate (gate), back and forth (push), between R, N and D (select, knob).
func _change_gear(gear: String, kmh: float, delta: float) -> void:
	if gear != _gear and (not gear.is_valid_int() or not _gear.is_valid_int() or _car.box or absf(kmh - _gear_kmh) > 4.0): # not at every wink of a speed that hovers there
		var before := _slot()
		_up = "RN123456".find(gear) > "RN123456".find(_gear)
		_gear = gear
		_gear_kmh = kmh
		_nudge = _lever != null and _car.box != null and gear.is_valid_int() and told.lever.kind in ["select", "knob"] # SIMULATOR: an automatic's lever is tipped for each gear
		_by_hand = _slot() != before or _nudge
		if _by_hand or not _paddles.is_empty():
			_busy = SHIFT_TIME
	if _go[0] == 0.0: # the hand is free
		_busy = maxf(_busy - delta, 0.0)
	var pull := sin(PI * clampf(_busy / SHIFT_TIME * 2.0 - 1.0, 0.0, 1.0))
	for i in _paddles.size():
		_paddles[i].basis = _rest[_paddles[i]].basis * Basis(Vector3.UP, (0.0 if _nudge or _up == (i == 1) else pull) * (i * 2 - 1) * 0.16)
	if not _lever:
		return
	_reach = move_toward(_reach, float(_busy > 0.16 and _by_hand and _go[0] == 0.0), delta / 0.16)
	if _reach > 0.9 or _busy == 0.0:
		var to := _slot()
		if told.lever.kind == "push" or _nudge:
			to += (Vector3.UP if told.lever.kind == "knob" else Vector3.BACK) * (-1.0 if _up else 1.0) * sin(PI * clampf((_busy - 0.12) / 0.24, 0.0, 1.0))
		_stick = _stick.move_toward(to, delta * 14.0)
	_lever.basis = Basis.from_euler(Vector3(_stick.z * 0.17, _stick.y * 0.35, -_stick.x * 0.20))

func _slot() -> Vector3: # where the lever stands in this gear: left, turned, forwards
	match str(told.lever.kind) if _lever else "":
		"gate":
			var g := 6 if _gear == "R" else int(_gear)
			return Vector3.ZERO if g == 0 else Vector3(1 - (g - 1) / 2, 0.0, 1.0 if g % 2 else -1.0)
		"push":
			return Vector3("RN123456".find(_gear), 0.0, 0.0) # it comes back to the middle, see above
		"select":
			return Vector3(0.0, 0.0, {"R": 1.0, "N": 0.5}.get(_gear, 0.0))
		"knob":
			return Vector3(0.0, {"R": 2.0, "N": 1.0}.get(_gear, 0.0), 0.0)
	return Vector3.ZERO

# ---------------- rain ----------------
# Drops in two sizes on the glass; the wipers take them away and they come back until the next wipe. A plain picture laid over the
# glass: reading the screen for a real lens would cost a phone too much.
const RAIN := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
uniform vec3 up;            // along the glass
uniform bool front;
uniform vec4 wiper[2];      // where it turns, its length: metres on the plane of UV
uniform vec2 arc;           // rad: where it lies, how far it swings
uniform float swing = 0.0;  // rad, a turn is there and back
uniform float wet = 0.0;
uniform float unwiped = 0.0; // 0..1: the wipers stand still
uniform float speed = 0.0;  // 0..1: the wind draws the drops out
uniform vec3 tone : source_color = vec3(0.6);
varying vec2 at;
void vertex() {
	at = vec2(front ? VERTEX.x : VERTEX.z, dot(VERTEX, up));
}
vec3 hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
}
// how long ago a blade went over this place, in wipes (1 = none does), and which wipe that was
vec2 wiped(vec2 p) {
	vec2 last = vec2(1.0, 0.0);
	for (int i = 0; i < 2; i++) {
		vec2 d = p - wiper[i].xy;
		float r = length(d) / wiper[i].z;
		float a = (atan(d.y, d.x) - arc.x) / arc.y;
		if (r > 0.13 && r < 1.0 && a > 0.0 && a < 1.0) {
			float out_there = acos(1.0 - 2.0 * a);
			float ago = min(mod(swing - out_there, TAU), mod(swing + out_there, TAU));
			if (ago / TAU < last.x) last = vec2(ago / TAU, floor((swing - ago) / PI + 0.5) + 1.0);
		}
	}
	return last;
}
vec4 drops(vec2 p, float n, float share, float age, float seed) {
	vec2 q = p * n;
	vec2 id = floor(q);
	vec3 h = hash(id + seed * 17.0);
	vec3 k = hash(id + 91.0);
	vec2 d = fract(q) - 0.30 - 0.40 * vec2(h.x, k.x);
	d.y *= d.y < 0.0 ? 1.0 / (1.0 + 1.6 * speed) : 1.0;
	float size = 0.12 + 0.17 * k.y;
	d /= size;
	float edge = 1.0 - smoothstep(0.75, 1.0, length(d));
	float there = step(h.z, share * smoothstep(0.0, 1.0, age));
	float light = 0.45 + 0.75 * smoothstep(0.5, -0.9, d.y) + 0.9 * smoothstep(0.38, 0.1, length(d - vec2(-0.25, 0.42))); // the sky stands on its head in a drop
	return vec4(vec3(light), edge * there);
}
void fragment() {
	vec2 last = front ? wiped(UV) : vec2(1.0, 0.0);
	last.x = min(last.x + unwiped, 1.0);
	float dry = last.x < 1.0 ? last.x : 1.0;
	float slow = last.x < 1.0 ? last.y : floor(TIME * 0.4 + hash(floor(at * 20.0)).x); // nobody wipes there: new ones now and then
	vec4 a = drops(at, 46.0, (last.x < 1.0 ? 0.42 : front ? 0.80 : 0.50) * wet, dry * 1.3, slow);
	vec4 b = drops(at + 3.7, 20.0, (last.x < 1.0 ? 0.14 : front ? 0.45 : 0.20) * wet, dry * 1.3, last.y);
	vec4 c = mix(a, b, b.a);
	float film = last.x < 1.0 ? 0.16 * smoothstep(0.05, 0.0, last.x) : 0.13; // water that stands on the glass, a trace behind the blade
	ALBEDO = tone * mix(vec3(1.0), c.rgb, c.a);
	ALPHA = max(c.a * 0.62, film * wet);
}
"""

func _rain_on(up: Array, front: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = RAIN
	m.set_shader_parameter("up", _at(up))
	m.set_shader_parameter("front", front)
	if front:
		m.set_shader_parameter("wiper", told.wipe.map(func(w: Array) -> Vector4: return Vector4(w[0], w[1], w[2], 0.0)))
		m.set_shader_parameter("arc", Vector2(told.arc[0], told.arc[1]))
	_drops.append(m)
	return m

# wet: how hard it rains on the car, 0..1; air: the light outside; dark: the lamps are needed in here
func weather(wet: float, air: Color, dark: bool) -> void:
	if not _wipers.is_empty() and (wet > 0.0) != (_rain > 0.0) and wiping != (wet > 0.0):
		press("wiper", func(): wiping = _rain > 0.0)
	_rain = wet
	_dark = dark
	for m in _drops:
		m.set_shader_parameter("tone", air)

func _wipe(delta: float) -> void:
	_wet = move_toward(_wet, _rain, delta * 0.7)
	if _wipers.is_empty():
		return
	var go := wiping and _power > 0.5 or fmod(_swing, TAU) > 0.1 # they finish their way
	_unwiped = move_toward(_unwiped, float(not go), delta / WIPE)
	if go:
		_swing = fmod(_swing + TAU * delta / WIPE, TAU * 64.0)
	for w in _wipers:
		w.basis = _rest[w].basis * Basis(Vector3.UP, told.arc[0] + told.arc[1] * (0.5 - 0.5 * cos(_swing)))
	for m in _drops:
		m.set_shader_parameter("wet", _wet)
		m.set_shader_parameter("swing", _swing)
		m.set_shader_parameter("unwiped", _unwiped)
		m.set_shader_parameter("speed", clampf(_car.linear_velocity.length() / 45.0, 0.0, 1.0))
	(get_child(0).get_node("Glass_Front") as Node3D).visible = _wet > 0.01
	for p: MeshInstance3D in _panes:
		p.material_overlay = _drops[1] if _wet > 0.01 else null

# ---------------- displays ----------------
# One quad each; show(p) paints it, p in heights of the display from its middle (right, up). The numbers of a round dial are part of the model.
const DIAL := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform float wide = 2.0;   // width of the display, in heights
uniform float power = 1.0;  // it lights up with the engine
uniform float rpm = 0.0;    // share of the scale
uniform float kmh = 0.0;    // share of the scale
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 face = vec3(0.012, 0.014, 0.018);
uniform vec4 g0;            // round dials: middle, radius, steps of the scale. This one shows rpm,
uniform vec4 g1;            // this one km/h
const float RED = 0.88;
SHOW
void fragment() {
	vec3 c = show(vec2((UV.x - 0.5) * wide, 0.5 - UV.y));
	ALBEDO = mix(face * step(0.2, face.r) * 0.35, c, power) + vec3(0.004); // a printed face is seen without light too
}
"""
const ROUND := """
float band(float x, float a, float b, float w) { return smoothstep(a - w, a, x) * smoothstep(b + w, b, x); }
vec3 dial(vec2 p, vec4 g, float v, float red, vec3 c) {
	vec2 q = (p - g.xy) / g.z;
	float r = length(q);
	float w = fwidth(r) * 1.3;
	float t = atan(q.x, q.y) / 4.18879 + 0.5; // 0 at the lower left, 1 at the lower right
	float on = step(0.0, t) * step(t, 1.0);
	bool pale = face.r > 0.2;
	vec3 ink = t > red ? vec3(1.0, 0.07, 0.04) : pale ? vec3(0.02) : vec3(0.80, 0.84, 0.90);
	float big = abs(fract(t * g.w + 0.5) - 0.5) / g.w * 4.18879 * r; // from the nearest mark, along the circle
	float small = abs(fract(t * g.w * 4.0 + 0.5) - 0.5) / (g.w * 4.0) * 4.18879 * r;
	if (r < 1.0) c = face;
ARC
	float a = (v - 0.5) * 4.18879;
	vec2 to = vec2(sin(a), cos(a));
	float along = dot(q, to);
	float thick = 0.040 - 0.026 * along;
HAND
	return c;
}
vec3 show(vec2 p) { return dial(p, g1, kmh, 2.0, dial(p, g0, rpm, RED, face * step(face.r, 0.2))); }
"""
const HAND := """
	c = mix(c, ink, on * max(smoothstep(0.018 + w, 0.018, big) * band(r, 0.84, 0.97, w), smoothstep(0.008 + w, 0.008, small) * band(r, 0.90, 0.97, w)));
	c = mix(c, vec3(1.0, 0.07, 0.04), on * step(red, t) * band(r, 0.945, 0.985, w));"""
const HAND_2 := """
	c = mix(c, tint, smoothstep(thick + w, thick, abs(q.x * to.y - q.y * to.x)) * step(-0.24, along) * step(along, 0.88));
	c = mix(c, vec3(0.09), smoothstep(0.13 + w, 0.13, r));"""
const ARC := """
	vec3 light = t > red ? vec3(1.0, 0.07, 0.04) : tint;
	c += light * band(r, 0.86, 0.98, w) * on * (t < v ? 0.35 + 0.65 * smoothstep(v - 0.5, v, t) : 0.07);
	c += ink * on * smoothstep(0.010 + w, 0.010, big) * band(r, 0.78, 0.83, w) * 0.7;"""
const SHOWS := {
	hex = """
float hexagon(vec2 p, float r) {
	p = abs(p);
	return max(p.x * 0.866 + p.y * 0.5, p.y) - r;
}
vec3 show(vec2 q) {
	vec2 p = q + vec2(wide * 0.5, 0.5);
	vec3 c = face + tint * 0.035 * smoothstep(1.0, 0.0, abs(p.y - 0.62) * 3.0);
	// revs: a wedge of slanted bars that grows to the right
	float x = (p.x - 0.12 - (p.y - 0.62) * 0.35) / (wide - 0.30);
	float n = 45.0;
	float at = (floor(x * n) + 0.5) / n;
	float top = 0.70 + 0.22 * at;
	float edge = 0.02;
	float bar = smoothstep(0.0, edge, x) * step(x, 1.0) * smoothstep(0.62 - edge, 0.62, p.y) * smoothstep(top + edge, top, p.y) * step(0.24, fract(x * n));
	vec3 col = at > RED ? vec3(1.0, 0.06, 0.03) : mix(vec3(0.85, 0.9, 1.0), tint, smoothstep(0.25, 0.75, at));
	c += col * bar * (at < rpm ? 1.0 : 0.10);
	// the gear stands in a hexagon
	return c + tint * smoothstep(0.018, 0.006, abs(hexagon(q - vec2(0.0, -0.20), 0.235)));
}
""",
	race = """
vec3 show(vec2 p) {
	vec3 c = face;
	// shift lights: all blue when it is time for the next gear
	float x = p.x / (wide * 0.94) + 0.5;
	float n = 14.0;
	float at = (floor(x * n) + 0.5) / n;
	float dot = smoothstep(0.052, 0.036, length(vec2((fract(x * n) - 0.5) * wide * 0.94 / n, p.y - 0.385))) * step(0.0, x) * step(x, 1.0);
	vec3 col = rpm > 0.95 ? vec3(0.15, 0.3, 1.0) * step(0.5, fract(TIME * 9.0)) : at < 0.45 ? vec3(0.1, 1.0, 0.2) : at < 0.8 ? vec3(1.0, 0.75, 0.05) : vec3(1.0, 0.07, 0.04);
	c += col * dot * (at < (rpm - 0.30) / 0.62 ? 1.0 : 0.06);
	// the gear stands between two lines, revs run along the bottom
	c += tint * 0.8 * smoothstep(0.012, 0.004, abs(abs(p.x) - 0.33)) * step(abs(p.y + 0.06), 0.28);
	c += (x > RED ? vec3(1.0, 0.07, 0.04) : tint) * step(abs(p.y + 0.435), 0.022) * step(0.0, x) * step(x, 1.0) * (x < rpm ? 1.0 : 0.08);
	return c;
}
""",
	bars = """
vec3 show(vec2 p) {
	// 1985: revs as a hill of little bricks, a grid behind them
	float x = p.x / (wide * 0.92) + 0.5;
	float n = 34.0;
	float at = (floor(x * n) + 0.5) / n;
	float top = 0.17 + 0.27 * pow(at, 1.6);
	float brick = step(0.22, fract(x * n)) * step(0.25, fract(p.y * 26.0)) * step(0.0, x) * step(x, 1.0) * step(0.06, p.y) * step(p.y, top);
	vec3 col = at > RED ? vec3(1.0, 0.10, 0.04) : at > 0.72 ? vec3(1.0, 0.65, 0.05) : tint;
	vec3 c = face + col * brick * (at < rpm ? 1.0 : 0.07);
	return c + tint * 0.10 * smoothstep(0.010, 0.003, abs(p.y - 0.035)) * step(0.0, x) * step(x, 1.0);
}
"""}

func _build_dials(at: MeshInstance3D) -> void:
	var round_one: String = ROUND.replace("ARC", ARC if told.get("arcs") else "").replace("HAND", "" if told.get("arcs") else HAND + HAND_2)
	_dial = ShaderMaterial.new()
	_dial.shader = Shader.new()
	_dial.shader.code = DIAL.replace("SHOW", SHOWS.get(told.dial, round_one))
	at.set_surface_override_material(0, _dial)
	var size := at.get_aabb().size
	var h := size.y
	_dial.set_shader_parameter("wide", size.x / h)
	_dial.set_shader_parameter("tint", _colour(told.tint))
	if told.has("face"):
		_dial.set_shader_parameter("face", Vector3(told.face[0], told.face[1], told.face[2]))
	for g: Array in told.get("g", []): # right, up, radius, 0 rpm or 1 km/h
		_dial.set_shader_parameter("g%d" % g[3], Vector4(g[0], g[1], g[2], told.steps[g[3]]))
	var pale: bool = told.has("face") and told.face[0] > 0.2
	var inks := {unit = Color(0.6, 0.65, 0.7), cruise = Color(0.35, 1.0, 0.45), note = Color(1.0, 0.3, 0.2), odo = Color(0.75, 0.8, 0.85)}
	for k: String in told.text: # right, up, size, -1 begins there | 0 is centred | 1 ends there
		var t: Array = told.text[k]
		var ink: Color = Color(0.04, 0.04, 0.05) if pale and t[0] != 0 else inks.get(k, Color(0.92, 0.95, 1.0)) # not on a round face
		_text[k] = _label(at, Vector2(t[0], t[1]) * h, t[2] * h, {-1: HORIZONTAL_ALIGNMENT_LEFT, 0: HORIZONTAL_ALIGNMENT_CENTER, 1: HORIZONTAL_ALIGNMENT_RIGHT}[int(t[3])], ink)
	if _text.has("unit"):
		_text.unit.text = "km/h"

static func _colour(c: Array) -> Color:
	return Color(c[0], c[1], c[2])

# The centre screen: a map of the roads round the car that turns with it, what is switched on beside it (below it on an upright screen).
const CENTRE := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform vec2 size;   // m
uniform vec4 map;    // middle, half size: m from the middle of the display
uniform vec4 info;
uniform vec3 tint : source_color = vec3(1.0);
uniform float power = 0.0;
float tile(vec2 p, vec4 t, float r) { vec2 q = abs(p - t.xy) - t.zw + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
void fragment() {
	vec2 p = (UV - 0.5) * vec2(size.x, -size.y);
	float h = min(size.x, size.y);
	float w = fwidth(p.y);
	vec3 c = mix(vec3(0.010, 0.013, 0.020), vec3(0.018, 0.026, 0.042), UV.y);
	float m = tile(p, map, h * 0.05);
	vec2 b = abs(fract((p - map.xy) / (h * 0.17)) - 0.5);
	c = mix(c, vec3(0.020, 0.042, 0.066) + vec3(0.010, 0.016, 0.020) * step(0.46, max(b.x, b.y)), smoothstep(w, -w, m));
	float i = tile(p, info, h * 0.05);
	c = mix(c, vec3(0.028, 0.036, 0.050), smoothstep(w, -w, i));
	c += tint * 0.5 * smoothstep(w * 1.5, 0.0, abs(i));
	// the row of keys along the bottom
	float x = p.x / (h * 0.17);
	float n = clamp(floor(x + 0.5), -2.0, 2.0);
	float k = tile(p, vec4(n * h * 0.17, -size.y * 0.5 + h * 0.075, h * 0.045, h * 0.045), h * 0.014);
	vec3 col = n < -1.5 ? vec3(0.05, 0.50, 0.16) : n < -0.5 ? vec3(0.04, 0.22, 0.70) : n < 0.5 ? vec3(0.45, 0.48, 0.55) : n < 1.5 ? vec3(0.70, 0.28, 0.03) : vec3(0.55, 0.05, 0.10);
	c = mix(c, col, smoothstep(w, -w, k));
	c = mix(c, vec3(0.9), smoothstep(w, -w, abs(length(p - vec2(n * h * 0.17, -size.y * 0.5 + h * 0.075)) - h * 0.018) - h * 0.005));
	ALBEDO = mix(vec3(0.004, 0.005, 0.006), c, power);
}
"""
const ROADS := """
shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled;
uniform vec4 map;
uniform vec2 me;     // where the car is, m in the world (x, z)
uniform vec2 ahead;  // where it points
uniform float scale; // m on the display for a metre of road
varying vec2 at;
void vertex() {
	vec2 d = VERTEX.xz - me;
	at = vec2(dot(d, vec2(-ahead.y, ahead.x)), dot(d, ahead) - map.w * 0.35 / scale) * scale;
	VERTEX = vec3(map.xy + at, 0.0);
}
void fragment() {
	if (abs(at.x) > map.z || abs(at.y) > map.w) discard;
	ALBEDO = COLOR.rgb;
}
"""
const MAP_SEES := 260.0 # m from the lower to the upper edge

func _build_centre(at: MeshInstance3D, car_name: String) -> void:
	var size := at.get_aabb().size
	var h := minf(size.x, size.y)
	var gap := h * 0.04
	var foot := h * 0.15 # the row of keys
	var room := Rect2(-size.x * 0.5 + gap, -size.y * 0.5 + foot, size.x - gap * 2.0, size.y - foot - gap)
	var upright := size.x < size.y * 1.25
	var share := 0.55
	var map := Rect2(room.position + (Vector2(0, room.size.y * (1.0 - share)) if upright else Vector2.ZERO), room.size * (Vector2(1.0, share) if upright else Vector2(share, 1.0)))
	var info := Rect2(room.position + (Vector2.ZERO if upright else Vector2(room.size.x * share + gap, 0)), room.size * (Vector2(1.0, 1.0 - share) if upright else Vector2(1.0 - share, 1.0)) - (Vector2(0, gap) if upright else Vector2(gap, 0)))
	var four := func(q: Rect2) -> Vector4: return Vector4(q.get_center().x, q.get_center().y, q.size.x * 0.5, q.size.y * 0.5)
	_centre = _shader(CENTRE)
	_centre.set_shader_parameter("size", Vector2(size.x, size.y))
	_centre.set_shader_parameter("map", four.call(map))
	_centre.set_shader_parameter("info", four.call(info))
	_centre.set_shader_parameter("tint", _colour(told.tint))
	at.set_surface_override_material(0, _centre)
	_road = MeshInstance3D.new()
	_road.material_override = _shader(ROADS)
	(_road.material_override as ShaderMaterial).set_shader_parameter("map", four.call(map))
	(_road.material_override as ShaderMaterial).set_shader_parameter("scale", map.size.y / MAP_SEES)
	_road.custom_aabb = at.get_aabb().grow(0.01) # its points are metres of the world until they are drawn
	_on_screen(at, _road, 0.0008)
	var arrow := MeshInstance3D.new()
	var tri := ImmediateMesh.new()
	tri.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var q := map.get_center() - Vector2(0, map.size.y * 0.175)
	for p: Vector2 in [Vector2(0, 1), Vector2(0.72, -0.8), Vector2(0, -0.4), Vector2(0, 1), Vector2(0, -0.4), Vector2(-0.72, -0.8)]:
		tri.surface_add_vertex(Vector3(q.x + p.x * h * 0.055, q.y + p.y * h * 0.055, 0.0))
	tri.surface_end()
	arrow.mesh = tri
	var blue := StandardMaterial3D.new()
	blue.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	blue.albedo_color = Color(0.25, 0.85, 1.0)
	arrow.material_override = blue
	_on_screen(at, arrow, 0.0016)
	var big := minf(info.size.y * 0.15, info.size.x * 0.13)
	var line := minf(info.size.y * 0.125, info.size.x * 0.105)
	var mid := info.get_center()
	_text.title = _label(at, Vector2(mid.x, info.end.y - big * 1.1), big, HORIZONTAL_ALIGNMENT_CENTER, _colour(told.tint).lerp(Color.WHITE, 0.3))
	_text.title.text = car_name
	_text.keys = _label(at, Vector2(info.position.x + gap, mid.y - big * 0.8), line, HORIZONTAL_ALIGNMENT_LEFT, Color(0.6, 0.65, 0.7))
	_text.keys.text = "ENGINE\nCRUISE\nWINDOWS"
	_text.values = _label(at, Vector2(info.end.x - gap, mid.y - big * 0.8), line, HORIZONTAL_ALIGNMENT_RIGHT)
	_text.clock = _label(at, Vector2(map.position.x + gap, map.end.y - h * 0.09), h * 0.11, HORIZONTAL_ALIGNMENT_LEFT)

func _on_screen(at: MeshInstance3D, what: MeshInstance3D, lift: float) -> void:
	what.position.z = lift
	what.layers = LAYER
	what.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	at.add_child(what)
	_labels.append(what)

static func _shader(code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = code
	return m

func wants_roads() -> bool: # the car has come so far that the map needs new ones
	return _road != null and _road_at.distance_squared_to(_here()) > 90.0 * 90.0

func _here() -> Vector2:
	return Vector2(_car.global_position.x, _car.global_position.z)

func set_roads(main_road: PackedVector2Array, others: PackedVector2Array) -> void: # pairs of points, m in the world (x, z)
	_road_at = _here()
	var mesh := ImmediateMesh.new()
	_road.mesh = mesh
	if main_road.is_empty() and others.is_empty():
		return
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for lot: Array in [[others, Color(0.20, 0.25, 0.32), 5.0], [main_road, Color(0.95, 0.62, 0.16), 6.5]]:
		mesh.surface_set_color(lot[1])
		var l: PackedVector2Array = lot[0]
		for i in range(0, l.size() - 1, 2):
			var along := (l[i + 1] - l[i]).normalized() * float(lot[2])
			var side := along.orthogonal()
			var a := l[i] - along * 0.5
			var b := l[i + 1] + along * 0.5
			for p: Vector2 in [a - side, b - side, b + side, a - side, b + side, a + side]:
				mesh.surface_add_vertex(Vector3(p.x, 0.0, p.y))
	mesh.surface_end()

func _label(on: Node3D, at: Vector2, height: float, align: HorizontalAlignment, col := Color(0.92, 0.95, 1.0)) -> Label3D:
	var l := Label3D.new()
	l.font = Look.font()
	l.font_size = 64
	l.outline_size = 0
	l.pixel_size = height / 64.0
	l.horizontal_alignment = align
	l.modulate = col
	l.layers = LAYER
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.position = Vector3(at.x, at.y, 0.0015)
	on.add_child(l)
	_labels.append(l)
	return l

# ---------------- every frame ----------------
# rpm: main's needle, 0..1, red from 0.88
func update(delta: float, rpm: float, gear: String, kmh: float, starting: bool, km: float) -> void:
	var lock := maxf(_car.steer_lock * _car.STEER_WHEEL, TURN_MIN)
	if told.get("yoke", false):
		lock = minf(lock, YOKE)
	_turn = lerpf(_turn, _car.steering / _car.steer_lock * lock, 1.0 - exp(-14.0 * delta))
	_wheel.basis = _rest[_wheel].basis * Basis(Vector3.UP, _turn)
	_foot = _foot.move_toward(_car.foot, delta * 7.0)
	_gas.basis = _rest[_gas].basis * Basis(Vector3.RIGHT, _foot.x * PRESS.x)
	_brake.basis = _rest[_brake].basis * Basis(Vector3.RIGHT, _foot.y * PRESS.y)
	_glass = move_toward(_glass, float(windows_down), delta / GLASS_TIME)
	for p: Node3D in _panes:
		p.position = _rest[p].origin - _rest[p].basis.y * _panes[p] * smoothstep(0.0, 1.0, _glass)
	_power = move_toward(_power, float(_car.engine_on or starting), delta * 2.5)
	_work(delta)
	_change_gear(gear, kmh, delta)
	_place_hands()
	_wipe(delta)
	_night_light.light_energy = move_toward(_night_light.light_energy, NIGHT_LIGHT if _dark else 0.0, delta)
	_night_light.visible = _night_light.light_energy > 0.0
	_dial.set_shader_parameter("rpm", rpm)
	_dial.set_shader_parameter("kmh", kmh / told.top)
	_dial.set_shader_parameter("power", _power)
	_lamp.emission_energy_multiplier = 0.7 if _car.engine_on else 1.6 + 1.2 * sin(Time.get_ticks_msec() * 0.006)
	_write("gear", gear)
	_write("speed", str(roundi(kmh)))
	_write("odo", "%07.1f km" % km)
	_write("cruise", "CRUISE %d" % roundi(_car.cruise * 3.6) if _car.cruise > 0.0 else "")
	_write("note", "BRAKE" if _car.foot.y > 0.0 else "")
	_write("values", "%s\n%s\n%s" % ["STARTING" if starting else "ON" if _car.engine_on else "OFF", "%d km/h" % roundi(_car.cruise * 3.6) if _car.cruise > 0.0 else "OFF", "DOWN" if windows_down else "UP"])
	for l in _labels:
		l.visible = _power > 0.5
	if _road:
		_centre.set_shader_parameter("power", _power)
		var m := _road.material_override as ShaderMaterial
		m.set_shader_parameter("me", _here())
		m.set_shader_parameter("ahead", Vector2(_car.global_basis.z.x, _car.global_basis.z.z).normalized())
		var hour: float = _car.get_parent().hour # main.gd
		_text.clock.text = "%02d:%02d" % [int(hour), int(fmod(hour, 1.0) * 60.0)]

func _write(what: String, words: String) -> void: # not every dashboard shows everything
	if _text.has(what):
		_text[what].text = words
