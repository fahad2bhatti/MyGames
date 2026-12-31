extends Node3D
# The light of the town at night. A real light for each of its 600 lamps is far too much for a phone: their light is painted
# on a map of the town instead, and every material of the city looks up how much of it falls on the place it draws. Only the
# player's car, which has materials of its own, gets a real light, as strong as the map says and from where it is brightest.

var step := 2.0 # m to a point of the map
var area := Rect2(-570, -800, 1140, 1020) # of the plan: the town, with a dark edge
const LAMP := Color(1.0, 0.77, 0.48, 0.84)
const CAR := 512 # layer of what the real light shines on
const CODE := """
uniform sampler2D lamps : source_color, filter_linear, repeat_disable;
uniform vec3 lamps_from; // corner of the map, at the height of the streets
uniform vec2 lamps_size;
uniform float lamps_on = 0.0;
uniform float lamps_gloss = 0.0;
vec3 lamplight(vec3 p, vec3 n, float high) { // on a place in the world, that high above the street: all of it on the ground, less on a wall, none above the lamps
	if (lamps_on < 0.5) {
		return vec3(0.0);
	}
	vec3 l = textureLod(lamps, (p.xz + n.xz * 1.5 - lamps_from.xz) / lamps_size, 0.0).rgb;
	return l * (0.55 + 0.45 * n.y) * (1.0 - smoothstep(4.0, 13.0, high));
}
vec3 floodlight(vec3 n) { // on buildings that are lit from below
	return lamps_on * vec3(1.0, 0.82, 0.56) * (0.6 + 0.4 * dot(n, vec3(0.53, -0.53, 0.66)));
}
"""

const AFAR := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
void vertex() {
	float d = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	COLOR.rgb *= smoothstep(450.0, 900.0, d) * exp(d * -0.0004) * (0.8 + 0.2 * sin(TIME * 4.0 + VERTEX.x * 7.0));
	POINT_SIZE = 2.0;
}
void fragment() { ALBEDO = COLOR.rgb; }
"""

var _spots := {} # what gives light -> [[picture of its light, place of that on the map], ...]
var _main: Node
var _real := OmniLight3D.new()
var _shiny := {} # paint of the car -> how metallic it is by day; at night there is nothing bright for metal to mirror
var _out := []  # those of them that lie on the ground
var _users: Array[ShaderMaterial] = []
var _shaders := {} # code -> shader. Every different one is a wait of its own when the game is started for the first time
var _stamps := {}
var _afar: MeshInstance3D
var _map: Image
var _seen: ImageTexture
var _on := false

func _init(main: Node) -> void:
	_main = main
	_real.light_cull_mask = CAR
	_real.omni_range = 25.0
	_real.omni_attenuation = 0.0
	_real.light_energy = 5.0
	_real.visible = false
	add_child(_real)

func _exit_tree() -> void: # the car's materials outlive the drive
	for m: BaseMaterial3D in _shiny:
		m.metallic = _shiny[m]

func _physics_process(_delta: float) -> void:
	var p: Vector3 = _main.car.global_position - global_position
	_real.visible = _on and area.grow(-4.0).has_point(Vector2(p.x, p.z))
	if not _real.visible:
		return
	var all := Color.BLACK
	var from := Vector2.ZERO
	for d: Vector2 in [Vector2(3, 0), Vector2(-3, 0), Vector2(0, 3), Vector2(0, -3)]:
		var c := at(Vector2(p.x, p.z) + d)
		all += c * 0.25
		from += d * c.r
	var back: Vector3 = _main.car.global_basis.z * -4.0 # to the side that the camera sees
	_real.position = _real.position.lerp(p + back + Vector3(from.x * 3.0, 4.0, from.y * 3.0), 0.5)
	_real.light_color = _real.light_color.lerp(all, 0.2)

# fragment() must come last in the shader of m. gloss: asphalt is so dark that only its shine shows the light.
# flood: how much it is lit from below, high: m above the street, both in the language of shaders
func shine_on(m: ShaderMaterial, gloss := 0.0, flood := "0.0", high := "place.y - lamps_from.y") -> void:
	if m in _users:
		return
	var code := m.shader.code
	var end := code.rfind("}")
	code = code.substr(0, end).replace("void fragment() {", CODE + "void fragment() {") \
			+ "\tvec3 facing = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;\n\tvec3 place = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;\n\tEMISSION += (ALBEDO + lamps_gloss) * lamplight(place, facing, %s) + ALBEDO * %s * floodlight(facing);\n}\n" % [high, flood]
	if not _shaders.has(code):
		_shaders[code] = Shader.new()
		_shaders[code].code = code
	m.shader = _shaders[code]
	m.set_shader_parameter("lamps_gloss", gloss)
	m.set_shader_parameter("lamps_from", position + Vector3(area.position.x, 0, area.position.y))
	m.set_shader_parameter("lamps_size", area.size)
	_users.append(m)
	if _on:
		turn(true)

func moved(to: Vector3) -> void: # the town now lies there
	for m in _users:
		m.set_shader_parameter("lamps_from", to + position + Vector3(area.position.x, 0, area.position.y))

func turn(on: bool) -> void:
	_on = on
	if on and _map == null:
		_paint()
		_dots()
	if _afar:
		_afar.visible = on and _main.weather.dark()
	for v: MeshInstance3D in _main.car.find_children("*", "MeshInstance3D", true, false):
		v.layers |= CAR
		for s in v.mesh.get_surface_count() if v.mesh else 0:
			var m := v.get_active_material(s) as BaseMaterial3D
			if m and (m in _shiny or (m.metallic > 0.5 and m.metallic < 0.95)):
				m.metallic = minf(_shiny.get_or_add(m, m.metallic), 0.35 if _main.weather.dark() else 1.0)
	for m in _users:
		m.set_shader_parameter("lamps", _seen)
		m.set_shader_parameter("lamps_on", 1.0 if on else 0.0)

func add(what: Variant, at: Vector2, reach: float, c: Color, high := 5.0) -> void: # at: on the plan; c.a: how strong; high: of the lamp, for _dots()
	var m := _stamp(reach, c)
	_spots.get_or_add(what, []).append([m, Rect2i(((at - area.position) / step - m.get_size() * 0.5).round(), m.get_size()), high])

func fell(what: Object, down: bool) -> void:
	if not _spots.has(what):
		return
	if down:
		_out.append(what)
	else:
		_out.erase(what)
	if _map: # only the part round it
		var r: Rect2i = _spots[what][0][1]
		for s: Array in _spots[what]:
			r = r.merge(s[1])
		_paint(r)

func at(q: Vector2) -> Color: # the light on this place of the plan
	return _map.get_pixelv(Vector2i((q - area.position) / step)).srgb_to_linear()

func _paint(where := Rect2i(Vector2i.ZERO, area.size / step)) -> void:
	if _map == null:
		_map = Image.create(where.size.x, where.size.y, false, Image.FORMAT_RGBA8)
	_map.fill_rect(where, Color.BLACK)
	for what: Variant in _spots:
		if what in _out:
			continue
		for s: Array in _spots[what]:
			var r: Rect2i = s[1].intersection(where)
			if r.has_area():
				_map.blend_rect(s[0], Rect2i(r.position - s[1].position, r.size), r.position)
	if _seen:
		_seen.update(_map)
	else:
		_seen = ImageTexture.create_from_image(_map)

# The lights as mere dots, for whoever looks down on the town from the mountain: the haze would swallow what is painted.
func _dots() -> void:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array()
	arr[Mesh.ARRAY_COLOR] = PackedColorArray()
	for some: Array in _spots.values():
		for s: Array in some:
			var q := area.position + (Vector2(s[1].position) + Vector2(s[1].size) * 0.5) * step
			arr[Mesh.ARRAY_VERTEX].append(Vector3(q.x, s[2], q.y))
			var c: Color = _stamps.find_key(s[0])[1]
			arr[Mesh.ARRAY_COLOR].append((c * c.a).srgb_to_linear())
	_afar = MeshInstance3D.new()
	_afar.mesh = ArrayMesh.new()
	_afar.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arr)
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = AFAR
	_afar.material_override = m
	_afar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_afar)

func _stamp(reach: float, c: Color) -> Image: # one pool of light
	var key := [reach, c]
	if not _stamps.has(key):
		var n := ceili(reach / step) * 2
		var m := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for x in n:
			for y in n:
				var d := (Vector2(x + 0.5, y + 0.5) - Vector2(n, n) * 0.5).length() * step / reach
				m.set_pixel(x, y, Color(c, c.a * pow(maxf(1.0 - d * d, 0.0), 1.5)))
		_stamps[key] = m
	return _stamps[key]
