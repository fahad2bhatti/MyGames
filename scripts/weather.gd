extends Node3D
# Weather, chosen with the WEATHER button on the pause screen and remembered: clear (main.gd's own sky and day cycle),
# rain, fog or night. Rain, fog and night switch on the headlights: a spotlight for the player, glow quads on the
# traffic (ten more real lights would be too much for a phone). Looks and sound only: the tyres grip as always.

const FILE := "user://weather.cfg"
const NAMES := ["CLEAR", "RAIN", "FOG", "NIGHT"]
const LOOK := { # sun: its strength; fog: thickness per metre; dim / mist: distant mountains darker / hidden in the haze; veil: so is the sky; blow: wind full of sand
	"RAIN": {top = Color(0.24, 0.28, 0.33), horizon = Color(0.47, 0.51, 0.55), cloud = Color(0.42, 0.45, 0.49), cover = 0.3, gleam = 1.1,
		sun = 0.35, sun_col = Color(0.80, 0.87, 0.95), haze = Color(0.45, 0.49, 0.53), fog = 0.0045, dim = 0.7, mist = 0.55},
	"FOG": {top = Color(0.66, 0.70, 0.74), horizon = Color(0.72, 0.75, 0.78), cloud = Color(0.70, 0.73, 0.76), cover = 0.1,
		sun = 0.4, sun_col = Color(1.0, 0.97, 0.92), haze = Color(0.70, 0.73, 0.76), fog = 0.013, dim = 1.0, mist = 1.0, veil = 1.0},
	"STORM": {top = Color(0.50, 0.34, 0.21), horizon = Color(0.60, 0.41, 0.25), cloud = Color(0.52, 0.35, 0.21), cover = 0.3, # desert only
		sun = 0.32, sun_col = Color(1.0, 0.78, 0.55), haze = Color(0.67, 0.44, 0.26), fog = 0.021, dim = 0.8, mist = 1.0, veil = 1.0, blow = 1.0},
	"CLOUDY": {top = Color(0.34, 0.42, 0.52), horizon = Color(0.62, 0.68, 0.74), cloud = Color(0.66, 0.70, 0.75), cover = 0.26, gleam = 0.5, # these four: the northern road
		sun = 0.7, sun_col = Color(0.92, 0.95, 1.0), haze = Color(0.58, 0.65, 0.72), fog = 0.0011, dim = 1.0, lamp = 0.0},
	"HAZE": {top = Color(0.34, 0.50, 0.70), horizon = Color(0.86, 0.76, 0.60), cloud = Color(0.95, 0.90, 0.82), cover = 0.62, gleam = 0.1, # hot and dusty, by the desert
		sun = 1.15, sun_col = Color(1.0, 0.92, 0.76), haze = Color(0.80, 0.68, 0.50), fog = 0.0013, dim = 1.0, lamp = 0.0},
	"CLOUDS": {top = Color(0.50, 0.57, 0.65), horizon = Color(0.72, 0.76, 0.80), cloud = Color(0.74, 0.77, 0.81), cover = 0.2,
		sun = 0.6, sun_col = Color(1.0, 0.98, 0.95), haze = Color(0.70, 0.74, 0.79), fog = 0.0062, dim = 1.0},
	"SNOW": {top = Color(0.44, 0.50, 0.58), horizon = Color(0.66, 0.71, 0.77), cloud = Color(0.68, 0.72, 0.77), cover = 0.16, gleam = 0.5,
		sun = 0.55, sun_col = Color(0.88, 0.94, 1.0), haze = Color(0.63, 0.69, 0.76), fog = 0.0026, dim = 1.0, snow = 0.55},
	"BLIZZARD": {top = Color(0.52, 0.57, 0.63), horizon = Color(0.66, 0.70, 0.75), cloud = Color(0.65, 0.69, 0.74), cover = 0.1,
		sun = 0.4, sun_col = Color(0.88, 0.94, 1.0), haze = Color(0.64, 0.69, 0.75), fog = 0.0085, dim = 1.0, snow = 1.0},
	"NIGHT": {top = Color(0.09, 0.13, 0.25), horizon = Color(0.20, 0.26, 0.38), cloud = Color(0.24, 0.29, 0.40), cover = 0.5,
		sun = 0.3, sun_col = Color(0.55, 0.68, 1.0), haze = Color(0.14, 0.19, 0.29), fog = 0.002, dim = 0.2, mist = 0.2},
}
const NIGHT: Dictionary = LOOK.NIGHT
const FAIR := {top = Color(0.22, 0.42, 0.76), horizon = Color(0.72, 0.81, 0.90), ground = Color(0.45, 0.49, 0.50), cloud = Color(0.987, 0.991, 1.0), cover = 0.5, photo = 1.0} # the sky shader's own values
const AIR := {fog_density = 0.00085, fog_sky_affect = 0.15, fog_sun_scatter = 0.0, ambient_light_sky_contribution = 1.0, ambient_light_energy = 1.22} # a region's own AIR goes before this
const UNDER := {ambient_light_sky_contribution = 0.3, fog_density = 0.15} # how much of AIR is left in a tunnel; ambient_light_energy says nothing about light from the sky
const BLEND := 8.0 # s in which the look of one region becomes that of the next
const FLAKES := 1100
const SKY := [["top_col", "top"], ["hor_col", "horizon"], ["gnd_col", "ground"], ["cloud_col", "cloud"], ["cover", "cover"], ["gleam", "gleam"], ["photo", "photo"]] # name in the sky's shader and in LOOK
const SNOW_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never, skip_vertex_transform;
uniform vec3 box;
uniform vec3 streak;
uniform vec3 moved; // how far the wind has carried them
varying float seen;
void vertex() {
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 sway = vec3(sin(TIME * 1.3 + at.y * 5.0), 0.0, cos(TIME * 1.1 + at.x * 5.0)) * 0.25;
	vec3 p = mod(at + moved + sway - cam, box) - box * 0.5;
	float size = 0.018 + 0.016 * fract(at.x * 7.3);
	vec3 along = normalize(streak + vec3(0.0, -0.0001, 0.0));
	vec3 side = normalize(cross(along, p)) * size;
	seen = smoothstep(1.2, 4.0, length(p)) * (1.0 - smoothstep(9.0, 13.0, length(p)));
	VERTEX = (VIEW_MATRIX * vec4(cam + p + (streak + along * size * 2.0) * VERTEX.y + side * VERTEX.x * 2.0, 1.0)).xyz;
}
void fragment() {
	ALBEDO = vec3(0.93, 0.96, 1.0);
	ALPHA = 0.85 * seen * smoothstep(0.5, 0.2, length(UV - 0.5));
}
"""
const SNOW_BOX := Vector3(26, 14, 26)
const RAIN_BOX := Vector3(26, 14, 26)
const RAIN_FALL := 16.0 # m/s
const RAIN_PAST := 6.0 # m/s: faster than this it does not come at the camera, or it lies flat instead of falling when the view turns
# Each drop has its place in a box that repeats through the world; a fast car carries the box along, see RAIN_PAST.
const RAIN_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never, skip_vertex_transform;
uniform vec3 box;
uniform vec3 streak; // m travelled past the camera while the eye sees one drop
uniform vec3 moved;
varying float seen;
void vertex() {
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 p = mod(MODEL_MATRIX[3].xyz + moved - cam, box) - box * 0.5;
	vec3 side = normalize(cross(streak, p)) * 0.008;
	seen = smoothstep(1.5, 5.0, length(p));
	VERTEX = (VIEW_MATRIX * vec4(cam + p + streak * VERTEX.y + side * VERTEX.x * 2.0, 1.0)).xyz;
}
void fragment() {
	ALBEDO = vec3(0.75, 0.8, 0.88);
	ALPHA = 0.3 * seen;
}
"""

var mode := "CLEAR"
var air := Color.GRAY       # what the haze has come to in the end; main.gd's own is the clear day's until _process has run
var _main: Node
var _sky: ShaderMaterial
var _rain: MultiMeshInstance3D
var _lamp: SpotLight3D
var _need := false   # should the headlights be on?
var _turned := false # the driver has it the other way round
var _halos: Array[MeshInstance3D] = [] # none on the F1, which has no headlights
var _roads := []      # [material, dry values]
var _clear := {}      # what main.gd built, to go back to
var _fallen := Vector3.ZERO
var _spray: Array[CPUParticles3D] = [] # one behind each rear wheel
var _paint: BaseMaterial3D
var _look := {}       # what is on now
var _strength := 1.0  # of that look over the clear day; below 1 only on the way up a mountain
var _snow: MultiMeshInstance3D
var _moved := Vector3.ZERO
var _at := -99.0      # point of the northern road the look was made for
var _want := {}       # sky and air of that look
var _from := {}       # ...and what was seen when the car crossed into this region
var _t := 1.0         # how far the one has become the other
var _sky_t := 0.0
var _told := 0.0      # s since the sky last heard the hour
var _dark := false    # the lamps are on because of the hour
var _inside := false  # the car is in a tunnel...
var _deep := 0.0      # ...and how far the eyes are used to its dark, 0..1
var _soaked := 0.0    # how wet the roads are
var _car_box := AABB() # around the player's car as drawn, for its picture on the wet road
var _car_paint := Color(0.1, 0.1, 0.1)

func _ready() -> void:
	_main = get_parent()
	_sky = _main._env.sky.sky_material
	process_priority = 1 # after the scripts of a region that was built later
	_region(_main.get_children())
	_build_rain()
	if _main.open_world:
		_build_snow()
	_build_spray()
	_lamp = SpotLight3D.new()
	_lamp.position = Vector3(0, 0.8, 2.6)
	_lamp.rotation = Vector3(deg_to_rad(-1.5), PI, 0)
	_lamp.light_color = Color(1.0, 0.95, 0.82)
	_lamp.light_energy = 50.0
	_lamp.spot_range = 150.0
	_lamp.spot_angle = 40.0
	_lamp.spot_attenuation = 0.75
	_main.car.add_child(_lamp)
	_build_halos()
	(func() -> void: apply(_saved())).call_deferred() # after the traffic is on the road, and when main.gd knows whether others play

func _saved() -> String:
	if _main.race: # with other players the host has chosen
		var sky: String = _main.race._room.sky
		return sky if sky in LOOK else names()[0]
	var cfg := ConfigFile.new()
	cfg.load(FILE)
	var saved: String = cfg.get_value("weather", _key(), names()[0])
	return saved if saved in names() else names()[0]

func _region(nodes: Array) -> void: # its roads and its air
	for n: Node in nodes:
		for mi: MeshInstance3D in ([n] if n is MeshInstance3D and n.name.begins_with("Road") else []) + n.find_children("Road*", "MeshInstance3D", true, false) + n.find_children("GravelRoad", "MeshInstance3D", true, false):
			for s in mi.mesh.get_surface_count():
				var m := mi.get_active_material(s)
				if _roads.any(func(r: Array) -> bool: return r[0] == m): # it may be wet just now
					continue
				elif m is ShaderMaterial:
					_roads.append([m, m.get_shader_parameter("rough_lo"), m.get_shader_parameter("rough_hi")])
				elif mi.name == "Road paint and lane dashes":
					_paint = m # unshaded: would glow at night
				elif m is BaseMaterial3D:
					_roads.append([m, m.roughness, 0.0])
	var air: Dictionary = _main.own.AIR if _main.own else {}
	for k: String in AIR:
		_clear[k] = air.get(k, AIR[k])

# The car has crossed into another region (by main.gd): its weather comes on slowly, but night stays night and day stays day.
func enter(nodes: Array) -> void:
	_from = _seen()
	_t = 0.0
	_region(nodes)
	var to := _saved()
	apply("NIGHT" if mode == "NIGHT" else to if to != "NIGHT" else names()[0])

func _seen() -> Dictionary:
	var out := {sun_x = _main._sun.rotation_degrees.x, sun = _main._sun.light_energy, sun_col = _main._sun.light_color, haze = _main._env.fog_light_color}
	for k: Array in SKY:
		var v: Variant = _sky.get_shader_parameter(k[0])
		out[k[0]] = v if v != null else FAIR.get(k[1], 0.0)
	for k: String in AIR:
		out[k] = _main._env.get(k) / lerpf(1.0, UNDER.get(k, 1.0), _deep) # borders lie in tunnels
	return out

func _blend(delta: float) -> void:
	_t = minf(_t + delta / BLEND, 1.0)
	var k := smoothstep(0.0, 1.0, _t)
	var sun: DirectionalLight3D = _main._sun
	sun.rotation_degrees.x = lerpf(_from.sun_x, sun.rotation_degrees.x, k)
	sun.light_energy = lerpf(_from.sun, sun.light_energy, k)
	sun.light_color = _from.sun_col.lerp(sun.light_color, k)
	_main._env.fog_light_color = _from.haze.lerp(_main._env.fog_light_color, k)
	for key: String in AIR:
		_main._env.set(key, lerpf(_from[key], _want[key], k))
	_sky_t += delta
	if _sky_t > 0.2 or _t == 1.0: # every change of the sky is baked into the light once more
		_sky_t = 0.0
		for s: Array in SKY:
			var to: Variant = _want[s[0]]
			_sky.set_shader_parameter(s[0], to if _t == 1.0 else lerp(_from[s[0]], to if to != null else FAIR.get(s[1], 0.0), k))

func names() -> Array: # what this map can have
	if _main.north:
		return ["CLIMB", "CLEAR", "RAIN", "CLOUDS", "SNOW", "NIGHT"] # CLIMB: it changes along the road, see north.gd
	return ["CLEAR", "STORM", "NIGHT"] if _main.desert else NAMES

func _key() -> String:
	return "north" if _main.north else "pak" if _main.map_name != "islamabad" and _main.own and not _main.desert else "name"

func next() -> void:
	apply(names()[(names().find(mode) + 1) % names().size()])
	var cfg := ConfigFile.new()
	cfg.load(FILE)
	cfg.set_value("weather", _key(), mode)
	cfg.save(FILE)

static func kept_hour() -> float:
	var cfg := ConfigFile.new()
	cfg.load(FILE)
	return fposmod(float(cfg.get_value("clock", "hour", 10.0)), 24.0)

func keep_hour() -> void:
	var cfg := ConfigFile.new()
	cfg.load(FILE)
	cfg.set_value("clock", "hour", _main.hour)
	cfg.save(FILE)

func apply(to: String) -> void:
	mode = to
	if _t == 1.0: # else the light of the last region is still on its way to this one's
		_main.daylight() # NIGHT holds the clock's light still
	_strength = 1.0
	_at = -99.0
	if mode == "CLIMB":
		_climb()
	else:
		_show(LOOK.get(mode, {}), float(mode == "RAIN"))

# The look between two stages of the northern road's weather, for where the car is.
func _climb() -> void:
	var at: float = _main._nearest(_main.car.global_position).x
	if absf(at - _at) < 8.0:
		return
	_at = at
	var stages: Array = _main.north.WEATHER
	var k := 1
	while k < stages.size() - 1 and stages[k][0] < at:
		k += 1
	var t := smoothstep(stages[k - 1][0], stages[k][0], at)
	_between(stages[k - 1][1], stages[k][1], t)

# A storm that passes by itself: how much of it is where the car is, 0..1. desert.gd and winter.gd ask for it in every frame of a CLEAR day.
func dust(share: float, what := "STORM") -> void:
	if share == _at or absf(share - _at) < 0.03 and share > 0.0 and share < 1.0:
		return
	_at = share
	_between("CLEAR", what, share)
	if _look: # none of it below 1 %; the mesas go too; the northern road keeps its mountains in any weather
		_look.merge({dim = lerpf(1.0, LOOK[what].dim, share), mist = LOOK[what].get("mist", 1.0) * share})
	_main.sfx.storm = share

func _between(one: String, other: String, t: float) -> void:
	var a: Dictionary = LOOK.get(one, {})
	var b: Dictionary = LOOK.get(other, {})
	_strength = lerpf(float(not a.is_empty()), float(not b.is_empty()), t)
	if _strength < 0.01:
		_show({}, 0.0)
		return
	var look := {}
	for key: String in ["top", "horizon", "ground", "cloud", "cover", "gleam", "fog", "snow", "lamp", "veil", "blow"]: # against the clear day
		var plain: Variant = {gleam = 0.0, fog = _clear.fog_density, snow = 0.0, veil = _clear.fog_sky_affect, blow = 0.0}.get(key, FAIR.get(key))
		look[key] = lerp(_part(a, key, plain), _part(b, key, plain), t)
	for key: String in ["sun", "sun_col", "haze"]: # _process mixes these with the sun of the hour
		look[key] = lerp((a if not a.is_empty() else b)[key], (b if not b.is_empty() else a)[key], t)
	_show(look, lerpf(float(one == "RAIN"), float(other == "RAIN"), t))

func _part(look: Dictionary, key: String, plain: Variant) -> Variant:
	if key == "lamp":
		return 0.0 if look.is_empty() else look.get("lamp", 1.0)
	return look.get("horizon" if key == "ground" and not look.is_empty() else key, plain)

func _show(look: Dictionary, wet: float) -> void:
	_look = look
	_soaked = wet
	for k: Array in SKY:
		var key: String = "horizon" if k[1] == "ground" and not look.has("ground") else k[1]
		_want[k[0]] = look.get(key, _main.own.SKY.get(key) if _main.own else null) # null = the shader's own value
	var env: Environment = _main._env
	for k: String in AIR:
		_want[k] = _clear[k]
	_want.fog_density = look.get("fog", _clear.fog_density)
	_want.photo = 1.0 if look.is_empty() or mode == "NIGHT" else 1.0 - _strength
	_want.fog_sky_affect = look.get("veil", _clear.fog_sky_affect)
	_main.sfx.storm = look.get("blow", 0.0)
	if _t == 1.0: # else _blend() is on its way there
		for k: Array in SKY:
			_sky.set_shader_parameter(k[0], _want[k[0]])
		for k: String in AIR:
			env.set(k, _want[k])
	for r: Array in _roads:
		if r[0] is ShaderMaterial:
			r[0].set_shader_parameter("rough_lo", _damp(r[1], 0.2, wet))
			r[0].set_shader_parameter("rough_hi", _damp(r[2], 0.45, wet))
			r[0].set_shader_parameter("wet", wet)
		else:
			r[0].roughness = lerpf(r[1], 0.3, wet)
	_rain.visible = wet > 0.02
	_rain.multimesh.visible_instance_count = roundi(wet * _rain.multimesh.instance_count)
	if _snow:
		_snow.multimesh.visible_instance_count = roundi(look.get("snow", 0.0) * FLAKES)
		_snow.visible = _snow.multimesh.visible_instance_count > 0
	for p in _spray:
		p.emitting = false
	_main.sfx.rain = wet
	_tell_hour()
	_switch_lamps()

func dark() -> bool:
	return _main.night > 0.4

func dim() -> float: # of the distant mountains
	return _look.get("dim", 1.0) * (1.0 if mode == "NIGHT" else lerpf(1.0, 0.2, _main.night))

# What has to know the hour but not in every frame: each change of the sky is baked into the light once more.
func _tell_hour() -> void:
	_told = 0.0
	var glow: Color = _main._sun.light_color.srgb_to_linear() * _main._sun.light_energy
	_sky.set_shader_parameter("sun_dir", _main.sun_at)
	_sky.set_shader_parameter("sun_glow", Vector3(glow.r, glow.g, glow.b))
	_sky.set_shader_parameter("haze", _main._env.fog_light_color)
	_sky.set_shader_parameter("dusk", smoothstep(0.1, 0.8, _main.dusk))
	_sky.set_shader_parameter("night", _main.night)
	_sky.set_shader_parameter("side", 1.0 if _main.hour < 12.0 else -1.0)
	if _main._ring_mat:
		_main._ring_mat.set_shader_parameter("dim", dim())
		_main._ring_mat.set_shader_parameter("mist", _look.get("mist", 0.0))
	if _paint:
		_paint.albedo_color = Color(0.88, 0.88, 0.78) * lerpf(1.0, 0.3, _main.night)
	if _dark != dark():
		_switch_lamps()

func _switch_lamps() -> void: # of the towns, the houses and the traffic
	_dark = dark()
	get_tree().call_group(&"headlights", &"set_headlights", _dark or not _look.is_empty() and _look.get("lamp", 1.0) > 0.5)
	_light_up()

func covered() -> bool: # the car is in a tunnel
	return _main.city and _main.city.in_tunnel(_main.car.global_position) or _main.borders and _main.borders.inside(_main.car.global_position) or _main.own and _main.own.has_method("deep") and _main.own.deep(_main.car.global_position) > 6.0

func wet() -> float: # how hard it rains on the car, 0..1
	return _main.sfx.rain if _rain.visible else 0.0

func _process(delta: float) -> void: # runs after main.gd's, which sets the clear-day sun every frame
	_weather(delta)
	if _t < 1.0:
		_blend(delta)
	_go_under(delta)
	_told += delta
	if _told > 0.5:
		_tell_hour()
	air = _main._env.fog_light_color
	if _soaked > 0.0 or _main.north: # there the waterfalls wet the road in any weather
		_mirror_car()

# No daylight in a tunnel: only its lamps and the car's own light.
func _go_under(delta: float) -> void:
	if _inside != covered():
		_inside = not _inside
		_main.sfx.tunnel = _inside
		_light_up()
	if _deep == float(_inside) and not _inside:
		return
	_deep = move_toward(_deep, float(_inside), delta * 1.4)
	for k: String in UNDER:
		_main._env.set(k, (_want[k] if _t == 1.0 else _main._env.get(k)) * lerpf(1.0, UNDER[k], _deep)) # _blend() has just set it
	_main._env.background_energy_multiplier = lerpf(1.0, 0.4, _deep) # and what paint and glass mirror of it

# The city's lamps and windows follow the weather (_show); in a tunnel only the traffic switches its lights on as well.
func _light_up() -> void:
	var need: bool = _inside or dark() or not _look.is_empty() and _look.get("lamp", 1.0) > 0.5
	if need != _need: # they come on and go out by themselves again
		_need = need
		_turned = false
	_lamp.visible = need != _turned
	_lamp.light_energy = 30.0 if _inside else 14.0 if mode == "CLIMB" else 50.0 # by day the full beam burns the snow out, and the walls are close
	_lamp.spot_angle_attenuation = 4.0 if mode == "CLIMB" or _inside else 1.0 # softer sideways: its edge slid along the snow banks
	for h in _halos:
		h.visible = _lamp.visible
	for n in get_tree().get_nodes_in_group(&"headlights"):
		if n.get("vehicles") != null:
			n.set_headlights(need)

func lights_on() -> bool:
	return _lamp.visible

func switch_lights() -> void: # the driver's own switch, until night, a tunnel or the weather asks for the other
	_turned = not _turned
	_light_up()

# The soaked road shows the car and its shade: see SURFACE_SHADER. shortcut: only the player's own car, add the nearest traffic if its lack shows
func _mirror_car() -> void:
	var high: bool = _main.contact_shadow is Decal
	if high and _car_box.size == Vector3.ZERO:
		_measure_car()
	var from: Transform3D = (_main.car.get_global_transform_interpolated() * Transform3D(Basis.IDENTITY, _car_box.get_center())).affine_inverse()
	var lit := _car_paint.srgb_to_linear() * air.srgb_to_linear() * 2.0
	for r: Array in _roads:
		if r[0] is ShaderMaterial:
			r[0].set_shader_parameter("drops", 0.0 if _inside else 1.0)
			if high:
				r[0].set_shader_parameter("car_from", from)
				r[0].set_shader_parameter("car_half", _car_box.size * 0.5)
				r[0].set_shader_parameter("car_paint", Vector3(lit.r, lit.g, lit.b))

func _measure_car() -> void:
	var car: Node3D = _main.car
	for mi: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if not mi.is_visible_in_tree() or mi in _halos or mi.mesh == null:
			continue
		var b := car.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		_car_box = b if _car_box.size == Vector3.ZERO else _car_box.merge(b)
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as BaseMaterial3D
			if m and (m.resource_name in _main.Car.Tuning.BODY_PAINT or m.resource_name.begins_with("Mat_Paint")):
				_car_paint = m.albedo_color

func _weather(delta: float) -> void:
	if mode == "CLIMB":
		_climb()
	if _look.is_empty():
		return
	var look := _look
	var sun: DirectionalLight3D = _main._sun
	sun.rotation_degrees.x = lerpf(sun.rotation_degrees.x, -42.0, _strength)
	sun.light_energy = lerpf(sun.light_energy, look.sun * lerpf(1.0, NIGHT.sun / 1.25, _main.night) if mode != "NIGHT" else look.sun, _strength)
	sun.light_color = sun.light_color.lerp((look.sun_col as Color).lerp(NIGHT.sun_col, _main.night), _strength)
	_main._env.fog_light_color = _main._env.fog_light_color.lerp((look.haze as Color).lerp(NIGHT.haze, _main.night * 0.9), _strength)
	if _snow and _snow.visible:
		var wind := Vector3(1.5, -1.6, 0.6).lerp(Vector3(9.0, -2.6, 3.0), smoothstep(0.55, 1.0, look.snow))
		_moved = (_moved + wind * delta).posmodv(SNOW_BOX)
		var flake: ShaderMaterial = _snow.multimesh.mesh.material
		flake.set_shader_parameter("moved", _moved)
		flake.set_shader_parameter("streak", (wind - _main.car.linear_velocity) * 0.012)
	if _main._ring_mat:
		_main._ring_mat.set_shader_parameter("haze", _main._env.fog_light_color)
	_rain.visible = _rain.multimesh.visible_instance_count != 0 and (mode == "RAIN" or _main.north != null) and not covered()
	var v: Vector3 = _main.car.linear_velocity
	for i in _spray.size():
		var w: VehicleWheel3D = _main.car.rear_wheels[i]
		_spray[i].emitting = _rain.visible and v.length() > 10.0 and w.is_in_contact() and not _main._on_dirt(w)
		if _spray[i].emitting:
			_spray[i].global_position = w.get_contact_point() + Vector3.UP * 0.2
			_spray[i].direction = v.normalized() + Vector3.UP * 0.12
			_spray[i].initial_velocity_min = v.length() * 0.55 # drags along behind the car
			_spray[i].initial_velocity_max = v.length() * 0.8
	if _rain.visible:
		var past := Vector3.DOWN * RAIN_FALL - v.limit_length(RAIN_PAST) # as the camera sees a drop go
		_fallen = (_fallen + (past + v) * delta).posmodv(RAIN_BOX)
		var m: ShaderMaterial = _rain.multimesh.mesh.material
		m.set_shader_parameter("moved", _fallen)
		m.set_shader_parameter("streak", past * 0.03)

# Soft light around the player's headlights: quads, because full-screen glow crashed the phone's GPU (see main.gd).
func _build_halos() -> void:
	var body: Node3D = _main.car.body
	var box := AABB()
	for mi: MeshInstance3D in body.find_children("*Headlight*", "MeshInstance3D", true, false):
		var b := body.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if box.size == Vector3.ZERO else box.merge(b)
	if box.size == Vector3.ZERO:
		return
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_texture = _main._soft_tex(4.0)
	m.albedo_color = Color(1.0, 0.95, 0.82)
	m.disable_fog = true
	var q := QuadMesh.new()
	q.size = Vector2(1.1, 1.1)
	q.material = m
	for side: float in [-1.0, 1.0]:
		var h := MeshInstance3D.new()
		h.mesh = q
		h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		h.position = Vector3(box.get_center().x + side * box.size.x * 0.38, box.get_center().y, box.end.z + 0.05)
		body.add_child(h)
		_halos.append(h)

func _build_spray() -> void: # water thrown up by the rear tyres
	for i in _main.car.rear_wheels.size():
		var p: CPUParticles3D = _main._puffs(24, 0.5, 0.5, 3.0, 0.16)
		p.color = Color(0.72, 0.77, 0.83)
		p.spread = 9.0
		p.emission_sphere_radius = 0.15
		p.gravity = Vector3(0, -3.0, 0)
		_spray.append(p)

func _build_rain() -> void:
	var sh := Shader.new()
	sh.code = RAIN_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("box", RAIN_BOX)
	var q := QuadMesh.new()
	q.material = m
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var drops: Array[Transform3D] = []
	for i in 1200:
		drops.append(Transform3D(Basis.IDENTITY, Vector3(rng.randf(), rng.randf(), rng.randf()) * RAIN_BOX))
	_rain = _main._mm(q, drops, false)
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain.custom_aabb = AABB(Vector3.ONE * -50000.0, Vector3.ONE * 100000.0) # the shader moves it to the camera, as far out as PASSU and the desert
	_rain.visible = false

func _damp(dry: Variant, soaked: float, wet: float) -> Variant: # dry is null where a road's material leaves it to its shader
	return dry if wet == 0.0 else soaked if dry == null else lerpf(dry, soaked, wet)

func _build_snow() -> void:
	var sh := Shader.new()
	sh.code = SNOW_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("box", SNOW_BOX)
	var q := QuadMesh.new()
	q.material = m
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var at: Array[Transform3D] = []
	for i in FLAKES:
		at.append(Transform3D(Basis.IDENTITY, Vector3(rng.randf(), rng.randf(), rng.randf()) * SNOW_BOX))
	_snow = _main._mm(q, at, false)
	_snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_snow.custom_aabb = _rain.custom_aabb
	_snow.visible = false
