extends Node3D
# The inside of the player's car, seen with the INSIDE camera. models/cockpits.py builds one for each car (assets/cockpits/<car>.glb);
# a car that has none yet has no INSIDE view. What moves is found by its node's name: SteerWheel, Pedal_Gas, Pedal_Brake, Glass_L and
# Glass_R, Lamp_Start; Screen_* are displays drawn here, Eye is the driver's head and carries what else is to be known (`told`).

const Look := preload("res://scripts/look.gd")
const DIR := "res://assets/cockpits/"
const PITCH := deg_to_rad(-10.0)     # the driver looks a little down
const FOV := 66.0
const TURN_MIN := deg_to_rad(55.0)   # the wheel turns at least this far for full steering: at speed the real angle is hardly seen
const PRESS := Vector2(0.24, -0.20)  # rad the gas and the brake pedal go down (one stands on the floor, the other hangs)
const HEAD := Vector2(2.0, 0.9)      # rad the head turns to a side and down
const GLASS_TIME := 1.4              # s for the windows to go down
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
var _labels: Array[Label3D] = []
var _turn := 0.0
var _foot := Vector2.ZERO
var _glass := 0.0
var _power := 0.0          # 0..1: the displays light up

static func path(spec: Dictionary) -> String:
	return DIR + str(spec.model).get_file()

static func has(spec: Dictionary) -> bool:
	return ResourceLoader.exists(path(spec))

func setup(car: VehicleBody3D) -> void:
	_car = car
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF # moved every frame, not every physics step
	var model: Node3D = load(path(car.spec)).instantiate()
	var seat: Node3D = model.get_node("Eye")
	eye = seat.position
	told = JSON.parse_string(seat.get_meta("extras").cockpit)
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
		if str(mi.name).begins_with("Glass_"):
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
	show_inside(true)

func show_inside(on: bool) -> void:
	visible = on
	look = Vector2.ZERO
	for n in _hidden:
		n.layers = n.layers & ~1 | OUT if on else n.layers & ~OUT | 1

func turn_head(by: Vector2) -> void: # rad, as a finger moves over the screen
	look = Vector2(clampf(look.x + by.x, -HEAD.x, HEAD.x), clampf(look.y + by.y, -HEAD.y, HEAD.y * 0.6))

func head() -> Transform3D: # on the car's body
	return Transform3D(Basis.from_euler(Vector3(PITCH + look.y, PI + look.x, 0)), eye)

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

func _build_centre(at: MeshInstance3D, car_name: String) -> void:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.014, 0.017, 0.022)
	at.set_surface_override_material(0, m)
	var size := at.get_aabb().size
	size.y = minf(size.y, size.x / 1.7)
	_text.title = _label(at, Vector2(0.0, 0.34) * size.y, 0.17 * size.y, HORIZONTAL_ALIGNMENT_CENTER, _colour(told.tint))
	_text.title.text = car_name
	_text.keys = _label(at, Vector2(-size.x * 0.43, -0.12 * size.y), 0.15 * size.y, HORIZONTAL_ALIGNMENT_LEFT, Color(0.6, 0.65, 0.7))
	_text.keys.text = "ENGINE\nCRUISE\nWINDOWS"
	_text.values = _label(at, Vector2(size.x * 0.43, -0.12 * size.y), 0.15 * size.y, HORIZONTAL_ALIGNMENT_RIGHT)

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
	_turn = lerpf(_turn, _car.steering / _car.steer_lock * lock, 1.0 - exp(-14.0 * delta))
	_wheel.basis = _rest[_wheel].basis * Basis(Vector3.UP, _turn)
	_foot = _foot.move_toward(_car.foot, delta * 7.0)
	_gas.basis = _rest[_gas].basis * Basis(Vector3.RIGHT, _foot.x * PRESS.x)
	_brake.basis = _rest[_brake].basis * Basis(Vector3.RIGHT, _foot.y * PRESS.y)
	_glass = move_toward(_glass, float(windows_down), delta / GLASS_TIME)
	for p: Node3D in _panes:
		p.position = _rest[p].origin - _rest[p].basis.y * _panes[p] * smoothstep(0.0, 1.0, _glass)
	_power = move_toward(_power, float(_car.engine_on or starting), delta * 2.5)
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

func _write(what: String, words: String) -> void: # not every dashboard shows everything
	if _text.has(what):
		_text[what].text = words
