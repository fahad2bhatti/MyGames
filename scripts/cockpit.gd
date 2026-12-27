extends Node3D
# The inside of the player's car, seen with the INSIDE camera. models/cockpits.py builds one for each car (assets/cockpits/<car>.glb);
# a car that has none yet has no INSIDE view. What moves is found by its node's name: SteerWheel, Pedal_Gas, Pedal_Brake, Glass_L and
# Glass_R, Lamp_Start; Screen_* are displays drawn here, Eye is the driver's head.

const Look := preload("res://scripts/look.gd")
const DIR := "res://assets/cockpits/"
const OUTSIDE := ["Body_Cabin", "Liner", "Window", "Interior", "Trim"] # parts of the car's own model that are in the way in here
const PITCH := deg_to_rad(-10.0)     # the driver looks a little down
const FOV := 66.0
const TURN_MIN := deg_to_rad(55.0)   # the wheel turns at least this far for full steering: at speed the real angle is hardly seen
const PRESS := Vector2(0.24, -0.20)  # rad the gas and the brake pedal go down (one stands on the floor, the other hangs)
const HEAD := Vector2(2.0, 0.9)      # rad the head turns to a side and down
const GLASS_TIME := 1.4              # s for the windows to go down
const LAYER := 2                     # not lit by the car's own contact shadow, see main.gd

var eye := Vector3.ZERO
var look := Vector2.ZERO   # rad the driver's head is turned: to the left, up
var windows_down := false
var _car: VehicleBody3D
var _wheel: Node3D
var _gas: Node3D
var _brake: Node3D
var _rest := {}            # moving part -> its transform in the model
var _panes := {}           # window -> m it slides
var _hidden: Array[Node3D] = []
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
	add_child(model)
	eye = model.get_node("Eye").position
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.layers = LAYER
		_rest[mi] = mi.transform
		for s in mi.mesh.get_surface_count():
			(mi.mesh.surface_get_material(s) as BaseMaterial3D).metallic_specular = 0.2 # the open sky does not shine in here
		if str(mi.name).begins_with("Glass_"):
			_panes[mi] = mi.get_aabb().size.y + 0.012
	_wheel = model.get_node("SteerWheel")
	_gas = model.get_node("Pedal_Gas")
	_brake = model.get_node("Pedal_Brake")
	_lamp = (model.get_node("Lamp_Start") as MeshInstance3D).mesh.surface_get_material(0).duplicate()
	(model.get_node("Lamp_Start") as MeshInstance3D).set_surface_override_material(0, _lamp)
	_build_dials(model.get_node("Screen_Cluster"))
	_build_centre(model.get_node("Screen_Centre"), car.spec.name)
	for n: Node3D in car.body.find_children("*", "MeshInstance3D", true, false):
		if OUTSIDE.any(func(s: String): return str(n.name).begins_with(s)):
			_hidden.append(n)
	show_inside(true)

func show_inside(on: bool) -> void:
	visible = on
	look = Vector2.ZERO
	for n in _hidden:
		n.visible = not on

func turn_head(by: Vector2) -> void: # rad, as a finger moves over the screen
	look = Vector2(clampf(look.x + by.x, -HEAD.x, HEAD.x), clampf(look.y + by.y, -HEAD.y, HEAD.y * 0.6))

func head() -> Transform3D: # on the car's body
	return Transform3D(Basis.from_euler(Vector3(PITCH + look.y, PI + look.x, 0)), eye)

# ---------------- displays ----------------
const DIAL := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform float rpm = 0.0;    // share of the scale
uniform float red = 0.9;    // where the red starts
uniform float power = 1.0;
uniform vec3 tint : source_color = vec3(1.0, 0.45, 0.05);
const float W = 2.316;      // width of the display, in heights
float hexagon(vec2 p, float r) {
	p = abs(p);
	return max(p.x * 0.866 + p.y * 0.5, p.y) - r;
}
void fragment() {
	vec2 p = vec2(UV.x * W, 1.0 - UV.y);
	vec3 c = vec3(0.012, 0.014, 0.018) + tint * 0.035 * smoothstep(1.0, 0.0, abs(p.y - 0.62) * 3.0);
	// revs: a wedge of slanted bars that grows to the right
	float x = (p.x - 0.12 - (p.y - 0.62) * 0.35) / (W - 0.30);
	float n = 45.0;
	float at = (floor(x * n) + 0.5) / n;
	float top = 0.70 + 0.22 * at;
	float edge = 0.02;
	float bar = smoothstep(0.0, edge, x) * step(x, 1.0) * smoothstep(0.62 - edge, 0.62, p.y) * smoothstep(top + edge, top, p.y) * step(0.24, fract(x * n));
	vec3 col = at > red ? vec3(1.0, 0.06, 0.03) : mix(vec3(0.85, 0.9, 1.0), tint, smoothstep(0.25, 0.75, at));
	c += col * bar * (at < rpm ? 1.0 : 0.10);
	// the gear stands in a hexagon
	float h = abs(hexagon(p - vec2(W * 0.5, 0.30), 0.235));
	c += tint * smoothstep(0.018, 0.006, h);
	ALBEDO = c * power + vec3(0.004);
}
"""

func _build_dials(at: MeshInstance3D) -> void:
	_dial = ShaderMaterial.new()
	_dial.shader = Shader.new()
	_dial.shader.code = DIAL
	at.set_surface_override_material(0, _dial)
	var h := at.get_aabb().size.y
	_text.gear = _label(at, Vector2(0.0, -0.20) * h, 0.36 * h, HORIZONTAL_ALIGNMENT_CENTER)
	_text.speed = _label(at, Vector2(-0.36, -0.13) * h, 0.30 * h, HORIZONTAL_ALIGNMENT_RIGHT)
	_label(at, Vector2(-0.38, -0.38) * h, 0.12 * h, HORIZONTAL_ALIGNMENT_RIGHT, Color(0.6, 0.65, 0.7)).text = "km/h"
	_text.cruise = _label(at, Vector2(0.36, -0.13) * h, 0.14 * h, HORIZONTAL_ALIGNMENT_LEFT, Color(0.35, 1.0, 0.45))
	_text.note = _label(at, Vector2(0.36, -0.36) * h, 0.12 * h, HORIZONTAL_ALIGNMENT_LEFT, Color(1.0, 0.3, 0.2))

func _build_centre(at: MeshInstance3D, car_name: String) -> void:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.014, 0.017, 0.022)
	at.set_surface_override_material(0, m)
	var size := at.get_aabb().size
	_text.title = _label(at, Vector2(0.0, 0.34) * size.y, 0.17 * size.y, HORIZONTAL_ALIGNMENT_CENTER, Color(1.0, 0.45, 0.05))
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
func update(delta: float, rpm: float, gear: String, kmh: float, starting: bool) -> void:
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
	_dial.set_shader_parameter("red", 0.88)
	_dial.set_shader_parameter("power", _power)
	_lamp.emission_energy_multiplier = 0.7 if _car.engine_on else 1.6 + 1.2 * sin(Time.get_ticks_msec() * 0.006)
	_text.gear.text = gear
	_text.speed.text = str(roundi(kmh))
	_text.cruise.text = "CRUISE %d" % roundi(_car.cruise * 3.6) if _car.cruise > 0.0 else ""
	_text.note.text = "BRAKE" if _car.foot.y > 0.0 else ""
	_text.values.text = "%s\n%s\n%s" % ["STARTING" if starting else "ON" if _car.engine_on else "OFF", "%d km/h" % roundi(_car.cruise * 3.6) if _car.cruise > 0.0 else "OFF", "DOWN" if windows_down else "UP"]
	for l in _labels:
		l.visible = _power > 0.5
