extends "res://scripts/city_kit.gd"
# Traffic lights. They all run on one clock, so nothing is stored per crossing: state() works out what a light shows, and
# the lamps' shader does the same sum. The posts are things a car can knock over (city_props.gd): their light goes with them.

const GREEN := 13.0
const YELLOW := 3.0
const CLEAR := 2.0    # red for everybody: the crossing empties
const READY := 1.2    # red and yellow together before green
const HALF_TURN := GREEN + YELLOW + CLEAR # first one street has its turn, then the other
enum {RED, READY_, AMBER, GO}
const LAMP := """
shader_type spatial;
render_mode unshaded, %s;
uniform float clock;
uniform float night = 0.0;
varying flat vec3 shine;
varying flat float lit;
void vertex() { // INSTANCE_CUSTOM: seconds this light is ahead of the clock, lamp (0 red, 1 yellow, 2 green), 1 = gone
	float t = mod(clock + INSTANCE_CUSTOM.x, 36.0);
	float n = INSTANCE_CUSTOM.y;
	bool on = n > 1.5 ? t < 13.0 : (n > 0.5 ? (t >= 13.0 && t < 16.0) || t >= 34.8 : t >= 16.0);
	lit = on ? 1.0 : 0.0;
	shine = n > 1.5 ? vec3(0.03, 0.80, 0.25) : (n > 0.5 ? vec3(1.0, 0.50, 0.02) : vec3(0.95, 0.03, 0.02));
	%s
	VERTEX *= 1.0 - INSTANCE_CUSTOM.z;
}
void fragment() { %s }
"""

var clock := 0.0
var _lamps: Array[ShaderMaterial] = []
var _at := {} # crossing and direction of travel -> [[MultiMesh, first lamp], ...]

# What the light at crossing c shows to somebody who goes east or west (along_x), or north or south.
func state(c: Vector2i, along_x: bool) -> int:
	var t := fposmod(clock + ahead(c, along_x), HALF_TURN * 2.0)
	if t < GREEN:
		return GO
	if t < GREEN + YELLOW:
		return AMBER
	return READY_ if t >= HALF_TURN * 2.0 - READY else RED

func to_red(c: Vector2i, along_x: bool) -> float: # s of green and yellow left; below 0 it is red
	return GREEN + YELLOW - fposmod(clock + ahead(c, along_x), HALF_TURN * 2.0)

static func ahead(c: Vector2i, along_x: bool) -> float: # neighbours are out of step, so the whole town is never red at once
	return fposmod(c.x * 9.0 + c.y * 14.0, HALF_TURN * 2.0) + (HALF_TURN if along_x else 0.0)

# posts: [crossing, direction of travel, transform of the post, lamp places on it (the middle one of each three)]
func build(main: Node, posts: Array) -> void:
	_main = main
	var disc := CylinderMesh.new()
	disc.top_radius = 0.17
	disc.bottom_radius = 0.17
	disc.height = 0.04
	disc.radial_segments = 10
	disc.rings = 0
	var glow := QuadMesh.new()
	glow.size = Vector2(1.5, 1.5)
	for d: Array in [[disc, "cull_back", "", "ALBEDO = shine * mix(0.07, 1.25, lit);", 420.0],
			[glow, "blend_add, depth_draw_never, shadows_disabled, fog_disabled", """vec3 eye = normalize(INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz);
	float s = lit * mix(0.75, 1.2, night) * smoothstep(0.0, 0.4, dot(normalize(MODEL_MATRIX[1].xyz), eye)); // not from behind
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);""", """float r = 1.0 - clamp(length(UV - 0.5) * 2.0, 0.0, 1.0);
	ALBEDO = shine * r * r * mix(0.55, 0.9, night);""", 420.0]]:
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = LAMP % [d[1], d[2], d[3]]
		_lamps.append(m)
		(d[0] as PrimitiveMesh).material = m
	var parts := {}
	for p: Array in posts:
		var key := Vector2i((Vector2(p[2].origin.x, p[2].origin.z) / CHUNK).floor())
		if not parts.has(key):
			parts[key] = []
		parts[key].append(p)
	for key: Vector2i in parts:
		var made: Array[MultiMesh] = []
		var count := 0
		for p: Array in parts[key]:
			count += p[3].size() * 3
		for k in 2:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = [disc, glow][k]
			mm.instance_count = count
			var mi := MultiMeshInstance3D.new()
			mi.name = "Lights"
			mi.multimesh = mm
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 520.0
			add_child(mi)
			made.append(mm)
		var n := 0
		for p: Array in parts[key]:
			_at[[p[0], p[1]]] = [made, n, p[3].size() * 3]
			for place: Vector3 in p[3]:
				for lamp in 3:
					var x: Transform3D = p[2] * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), place + Vector3(0, 0.42 * (1 - lamp), 0))
					for mm in made:
						mm.set_instance_transform(n, x if mm == made[0] else x.translated(p[2].basis.z * 0.12))
						mm.set_instance_custom_data(n, Color(ahead(p[0], p[1].x != 0.0), lamp, 0))
					n += 1

func put_out(c: Vector2i, go: Vector2, out: bool) -> void: # its post was knocked over, or stands again
	var at: Array = _at[[c, go]]
	for mm: MultiMesh in at[0]:
		for k in range(at[1], at[1] + at[2]):
			var d := mm.get_instance_custom_data(k)
			d.b = 1.0 if out else 0.0
			mm.set_instance_custom_data(k, d)

func set_headlights(on: bool) -> void: # called by weather.gd
	for m in _lamps:
		m.set_shader_parameter("night", 1.0 if on else 0.0)

func _ready() -> void:
	add_to_group(&"headlights")

func _physics_process(delta: float) -> void:
	clock = fmod(clock + delta, HALF_TURN * 2.0)
	for m in _lamps:
		m.set_shader_parameter("clock", clock)
