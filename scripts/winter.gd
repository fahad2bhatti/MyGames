extends Node3D
# December on the LONG DRIVE: above Naran snow lies on the road and the cars slip on it (car.gd `snow`), and snowstorms come
# down the valley by themselves, as the sandstorms do in the desert. long.gd makes one for every place that is high enough.

const Gfx := preload("res://scripts/gfx.gd")
const LINE := 2450.0     # m above the sea: from here on snow lies; Naran is at 2400, Babusar Top at 4160
const CELL := 34560.0    # m of road from one storm to the next: in 24 h (1440 s of play) exactly one passes, so none jumps at midnight
const SPEED := 24.0      # m/s, towards who drives up
const THICK := 2400.0    # m from its front to its end: 100 s for a car that stands, an hour of the day is a minute
const SEEN := 2600.0     # m: so far off its front is drawn
const ON_ROAD := """
	float lay = smoothstep(snow_from, snow_from + 320.0, wp.y); // as in lies()
	float white = smoothstep(0.30, 0.62, lay * 1.15 + (big.r - 0.5) * 0.9 + (d.r - 0.5) * 0.35 - 0.05) * step(0.001, lay);
	float rut = 1.0 - smoothstep(0.16, 0.50, abs(abs(abs(UV.x) - UV2.x * 0.5) - 0.78) + (d.g - 0.5) * 0.22); // where everybody drives
	white = max(white * (1.0 - 0.72 * rut), fresh * lay * 0.9);
	col = mix(col, vec3(0.66, 0.71, 0.78) * mix(0.84, 1.08, d.g), white);
	ALBEDO = col;"""
const WALL := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, fog_disabled;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform vec3 tint = vec3(0.7);
uniform float shown = 0.0;
varying vec3 wp;
void vertex() {
	float up = 1.0 - UV.y;
	float n = textureLod(noise, vec2(VERTEX.x * 0.0009, up * 0.3 - TIME * 0.006), 2.0).g;
	VERTEX.z += (n - 0.5) * 260.0 * up + 60.0 * up * up; // its head is ahead of its foot
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 at = vec2(UV.x * 5.0, UV.y * 1.3);
	float a = texture(noise, at * 0.45 + vec2(TIME * 0.004, TIME * 0.010), 2.5).r;
	float b = texture(noise, at * 1.3 + vec2(-TIME * 0.006, TIME * 0.022), 1.5).g;
	float cloud = a * 0.65 + b * 0.35;
	float over = texture(noise, (at + vec2(0.0, -0.10)) * 0.45 + vec2(TIME * 0.004, TIME * 0.010), 2.5).r; // heads of cloud, lit from above
	ALBEDO = tint * clamp(mix(0.62, 1.05, 1.0 - UV.y) + (cloud - 0.5) * 0.9 + (a - over) * 1.6, 0.45, 1.3);
	float top = smoothstep(0.02, 0.20, UV.y + (cloud - 0.5) * 0.45);
	float side = smoothstep(0.0, 0.12, UV.x) * smoothstep(1.0, 0.88, UV.x);
	ALPHA = clamp(top * side * shown * smoothstep(30.0, 260.0, length(wp - CAMERA_POSITION_WORLD)) * 1.05, 0.0, 1.0);
}
"""

var land: Node3D
var _main: Node: # regions.gd gives the land another one when it joins the drive
	get:
		return land._main
var _wall: MeshInstance3D
var _told := -1.0 # what the road was told last of the fresh snow

static func lies(asl: float) -> float: # how much snow is on the road so high up, 0..1
	return smoothstep(LINE, LINE + 320.0, asl)

static func road(m: ShaderMaterial, sea: float, ruts := true) -> ShaderMaterial: # the same asphalt or gravel, snowed over
	m.shader = Gfx._shader("winter road%d" % int(ruts), m.shader.code.replace("uniform float tint", "uniform float snow_from;\nuniform float fresh = 0.0;\nuniform float tint").replace("\tALBEDO = col;", ON_ROAD if ruts else ON_ROAD.replace("0.72 * rut", "0.0")))
	m.set_shader_parameter("snow_from", LINE - sea)
	return m

func _ready() -> void:
	var sheet := PlaneMesh.new()
	sheet.orientation = PlaneMesh.FACE_Z
	sheet.size = Vector2(2600, 420)
	sheet.subdivide_width = 40
	sheet.subdivide_depth = 7
	var m := ShaderMaterial.new()
	m.shader = Gfx._shader("snowstorm", WALL)
	m.set_shader_parameter("noise", Gfx.asphalt().get_shader_parameter("detail"))
	_wall = MeshInstance3D.new()
	_wall.name = "SnowFront"
	_wall.mesh = sheet
	_wall.material_override = m
	_wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wall.extra_cull_margin = 400.0
	_wall.visible = false
	add_child(_wall)

func _into(m: float) -> float: # m from the last front that has passed this point of the road, 0..CELL
	return fposmod(m + SPEED * _main.hour * _main.DAY / 24.0 * 60.0, CELL)

func storm_at(i: int) -> float: # how much of a storm is at that point of the road, 0..1
	var s := _into(land._shift + i * land.STEP)
	return smoothstep(0.0, 260.0, s) * smoothstep(THICK, THICK - 500.0, s) * smoothstep(LINE - 150.0, LINE + 100.0, land._main._trk_y[i] + land._d.sea)

func _process(_delta: float) -> void: # after main.gd's day cycle, before weather.gd
	if _main.own != land or _main.weather == null:
		_wall.visible = false
		return
	var i := clampi(int(_main._nearest(_main.car.global_position).x), 0, _main._trk_y.size() - 1)
	var clear: bool = _main.weather.mode == "CLEAR"
	var storm := storm_at(i) if clear else 0.0
	if clear:
		_main.weather.dust(storm, "BLIZZARD")
	_main.car.snow = maxf(_main.car.snow, lies(_main._trk_y[i] + land._d.sea) * lerpf(0.9, 1.0, storm))
	if absf(storm - _told) > 0.03 or storm != _told and storm in [0.0, 1.0]:
		_told = storm
		for r: Array in _main.weather._roads:
			if r[0] is ShaderMaterial:
				r[0].set_shader_parameter("fresh", storm)
	_roll(i, clear)

func _roll(i: int, clear: bool) -> void: # the front that is still to come
	var off := CELL - _into(land._shift + i * land.STEP)
	var k := i + roundi(off / land.STEP)
	_wall.visible = clear and off < SEEN and k < _main._trk_y.size() - 1 and _main._trk_y[k] + land._d.sea > LINE - 100.0
	if not _wall.visible:
		return
	var p: Vector3 = land.on(k, 0.0)
	var to: Vector3 = _main.cam.global_position - p
	_wall.position = p + Vector3.UP * 150.0
	_wall.rotation.y = atan2(to.x, to.z) # the valley winds: it always shows its front
	var m: ShaderMaterial = _wall.material_override
	m.set_shader_parameter("shown", smoothstep(SEEN, SEEN - 700.0, off))
	var haze: Color = (_main.weather.LOOK.BLIZZARD.haze as Color).lerp(_main.weather.NIGHT.haze, _main.night * 0.9).srgb_to_linear()
	m.set_shader_parameter("tint", Vector3(haze.r, haze.g, haze.b) * 1.25)
