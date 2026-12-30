extends Node3D
# The tail lights of a car, with a shine in the shape of the lamps themselves, and its indicators: they blink on one side until the
# driver has gone round the bend or presses again. Made by car.gd as a child of the drawn body; each car has its own materials.

const ON := 0.8               # light of the tail lights while driving (kept moderate so ACES keeps it red, not pink)...
const BRAKE := 5.5            # ...and while braking
const RED := Color(0.78, 0.0, 0.02) # deep crimson: any blue/green in the emission tonemaps to pink
const BLINK := 0.38           # s on, and as long off
const BACK := 0.6             # rad: a turn this big switches them off as soon as the wheel is straight again
const AMBER := Color(1.0, 0.36, 0.0)
const PIXEL := 0.02           # m of the picture of the shine...
const SHINE := 0.16           # ...and how far it reaches beyond the lamp
const SIDES := """
shader_type spatial;
uniform vec4 amber : source_color;
uniform float side = 0.0; // 1: the left ones are alight, -1: the right ones
varying float x;
void vertex() { x = VERTEX.x; }
void fragment() {
	ALBEDO = amber.rgb;
	ROUGHNESS = 0.25;
	EMISSION = amber.rgb * 3.0 * step(0.001, x * side);
}
"""

const TAIL := """
shader_type spatial;
uniform vec4 red : source_color;
uniform vec4 amber : source_color;
uniform float energy = 0.8;
uniform float line = 0.0;  // a thin line may join the two lamps: up to here from the middle...
uniform float top = 0.0;   // ...and below this it does not brake with them
uniform float far = 1.0;   // the outer end of the lamps blinks
uniform float side = 0.0;
varying vec3 p;
void vertex() { p = VERTEX; }
void fragment() {
	bool blink = p.x * side > far * 0.74;
	ALBEDO = blink ? amber.rgb * 0.5 : vec3(0.07, 0.0, 0.0);
	ROUGHNESS = 0.25;
	EMISSION = blink ? amber.rgb * 2.2 : red.rgb * (abs(p.x) < line && p.y < top ? min(energy, 0.8) : energy);
}
"""

var side := 0     # 1: left, -1: right, as car.gd steers
var lit := false  # at this moment
var _car: RigidBody3D
var _t := 0.0
var _turned := 0.0
var _mat := ShaderMaterial.new() # of the small lamps on mirrors and wings...
var _tail := ShaderMaterial.new() # ...and of the tail lights
var _glow: StandardMaterial3D # their shine
var _shine := {}  # side -> its two soft lights, front and back

func setup(car: RigidBody3D) -> void: # in the tree, below the drawn body
	_car = car
	_mat.shader = Shader.new()
	_mat.shader.code = SIDES
	_tail.shader = Shader.new()
	_tail.shader.code = TAIL
	_tail.set_shader_parameter("red", RED)
	for m: ShaderMaterial in [_mat, _tail]:
		m.set_shader_parameter("amber", AMBER)
	var ends := {front = [], back = []} # corners of the lamps there
	for mi: MeshInstance3D in get_parent().find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count() if mi.mesh else 0:
			var m := mi.get_active_material(s)
			var nm := m.resource_name if m else ""
			if "Indicator" in nm or "Amber" in nm:
				mi.set_surface_override_material(s, _mat)
			var end := "front" if "Headlight" in nm else "back" if "Taillight" in nm else ""
			if end == "back":
				mi.set_surface_override_material(s, _tail)
				_tail.set_shader_parameter("far", mi.get_aabb().end.x)
			if end:
				var to := global_transform.affine_inverse() * mi.global_transform
				for p: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
					p = to * p
					if (p.z > 0.0) == (end == "front"): # some have the reflectors at the back in the same material
						ends[end].append(p)
		if "Taillight" in mi.name:
			_add_glow(mi)
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	look.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	look.albedo_color = AMBER
	var soft := GradientTexture2D.new()
	soft.width = 64
	soft.height = 64
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(0.5, 0.0)
	soft.gradient = Gradient.new()
	soft.gradient.offsets = [0.0, 0.35, 1.0]
	soft.gradient.colors = [Color(1, 1, 1, 0.8), Color(1, 1, 1, 0.25), Color(1, 1, 1, 0)]
	look.albedo_texture = soft
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 0.36
	quad.material = look
	for way: int in [1, -1]:
		_shine[way] = []
		for end: String in ends:
			if ends[end].is_empty():
				continue
			var far: float = ends[end].map(func(p: Vector3) -> float: return p.x * way).max()
			var outer: Array = ends[end].filter(func(p: Vector3) -> bool: return p.x * way > far * 0.8)
			var box := AABB(outer[0], Vector3.ZERO)
			for p: Vector3 in outer:
				box = box.expand(p)
			var g := MeshInstance3D.new()
			g.mesh = quad
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			g.position = Vector3(way * maxf(far - 0.06, 0.15), box.get_center().y, box.end.z + 0.05 if end == "front" else box.position.z - 0.05) # a bike's tail is narrow
			g.visible = false
			add_child(g)
			_shine[way].append(g)
	set_process(false)

func press(way: int) -> void: # the driver's lever
	side = 0 if side == way else way
	_t = 0.0
	_turned = 0.0
	_light(side != 0)
	set_process(side != 0)

func _process(delta: float) -> void:
	_t += delta
	_turned += _car.angular_velocity.y * side * delta
	if _turned > BACK and absf(_car.steering) < 0.02:
		press(side)
	elif lit != (fmod(_t, BLINK * 2.0) < BLINK):
		_light(not lit)

func _light(on: bool) -> void:
	lit = on
	for m: ShaderMaterial in [_mat, _tail]:
		m.set_shader_parameter("side", float(side) if on else 0.0)
	for way: int in _shine:
		for g: Node3D in _shine[way]:
			g.visible = on and way == side

func brake(on: bool) -> void:
	_tail.set_shader_parameter("energy", BRAKE if on else ON)
	if _glow:
		_glow.albedo_color.a = 1.0 if on else 0.22

# Cheap fake bloom: an additive soft picture of the lamps just behind them (full-screen glow cost too much on mobile).
func _add_glow(mi: MeshInstance3D) -> void:
	if not mi.mesh.has_meta(&"shine"): # else the same model again
		mi.mesh.set_meta(&"shine", _shine_of(mi))
	var shine: Array = mi.mesh.get_meta(&"shine")
	_tail.set_shader_parameter("line", shine[1])
	_tail.set_shader_parameter("top", shine[2])
	var bb := mi.get_aabb()
	_glow = StandardMaterial3D.new()
	_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	_glow.albedo_texture = shine[0]
	_glow.albedo_color = Color(0.7, 0.0, 0.0, 0.22)
	var q := QuadMesh.new()
	q.size = Vector2(bb.size.x, bb.size.y) + Vector2.ONE * 2.0 * SHINE
	q.material = _glow
	var g := MeshInstance3D.new()
	g.mesh = q
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.position = Vector3(bb.get_center().x, bb.get_center().y, bb.position.z - 0.02) # rear is -Z
	mi.add_child(g)

# [picture of the lamps seen from behind, blurred: it shines where there is light and nowhere else, SHINE wider all round;
# how far from the middle a line that joins them reaches, its top]
static func _shine_of(mi: MeshInstance3D) -> Array:
	var bb := mi.get_aabb()
	var w := ceili((bb.size.x + 2.0 * SHINE) / PIXEL)
	var h := ceili((bb.size.y + 2.0 * SHINE) / PIXEL)
	var from := Vector2(bb.position.x - SHINE, bb.end.y + SHINE)
	var a := PackedFloat32Array()
	a.resize(w * h)
	for s in mi.mesh.get_surface_count():
		var data := mi.mesh.surface_get_arrays(s)
		var at: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var ids: PackedInt32Array = data[Mesh.ARRAY_INDEX]
		for t in range(0, ids.size(), 3):
			var c: Array[Vector2] = []
			for k in 3:
				c.append(Vector2(at[ids[t + k]].x - from.x, from.y - at[ids[t + k]].y) / PIXEL)
			var n := ceili(maxf(c[0].distance_to(c[1]), maxf(c[1].distance_to(c[2]), c[2].distance_to(c[0])))) + 1
			for i in n + 1:
				for j in n + 1 - i:
					var p := c[0] + ((c[1] - c[0]) * i + (c[2] - c[0]) * j) / n
					a[mini(int(p.y), h - 1) * w + mini(int(p.x), w - 1)] = 1.0
	var line := 0.0
	var top := 0.0
	var mid := w / 2
	if bb.size.x > 0.8 and range(h).any(func(y: int) -> bool: return a[y * w + mid] > 0.0):
		line = bb.end.x * 0.55
		var rows := range(h).filter(func(y: int) -> bool: return range(int((bb.end.x * 0.6 - from.x) / PIXEL), w).any(func(x: int) -> bool: return a[y * w + x] > 0.0))
		top = from.y - (rows[0] - 1) * PIXEL # over it there may be a third brake light
		for y in range(rows[0] - 1, h):
			for x in range(int((-line - from.x) / PIXEL), int((line - from.x) / PIXEL)):
				a[y * w + x] = 0.0
	var near := _blur(_blur(a, w, h, 1), w, h, 1)
	var wide := _blur(_blur(near, w, h, 3), w, h, 3)
	var img := Image.create(w, h, true, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			img.set_pixel(x, y, Color(1, 1, 1, minf(near[y * w + x] * 0.7 + wide[y * w + x] * 1.1, 1.0)))
	img.generate_mipmaps()
	return [ImageTexture.create_from_image(img), line, top]

static func _blur(a: PackedFloat32Array, w: int, h: int, r: int) -> PackedFloat32Array: # a box, along and across
	for step: Array in [[1, w, w, h], [w, h, 1, w]]: # from one to the next, how many, from line to line, how many
		var out := PackedFloat32Array()
		out.resize(a.size())
		for line: int in step[3]:
			var at: int = line * step[2]
			var sum := 0.0
			for k: int in step[1] + r:
				if k < step[1]:
					sum += a[at + k * step[0]]
				if k > 2 * r:
					sum -= a[at + (k - 2 * r - 1) * step[0]]
				if k >= r:
					out[at + (k - r) * step[0]] = sum / (2 * r + 1)
		a = out
	return a
