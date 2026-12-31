extends RefCounted
# The vehicles of the city as low-poly models, forward = +Z, wheels on y = 0. One mesh per kind is drawn for all vehicles of
# that kind: SHADER gives each its own paint and lights its lamps. Used for the traffic and for the parked cars.

const Kit := preload("res://scripts/city_kit.gd")
const PAINT := Color(1, 1, 1, 0)    # alpha 0: takes the paint of the vehicle, darkened by the colour given here
const SHADE := Color(0.62, 0.62, 0.62, 0)
const RUBBER := Color(0.045, 0.045, 0.05)
const PLASTIC := Color(0.10, 0.10, 0.11)
const GLASS := Color(0.05, 0.075, 0.095)
const CHROME := Color(0.70, 0.71, 0.73)
const WHITE := Color(0.86, 0.85, 0.80)
const LAMP := Color(0.93, 0.93, 0.86)
const TAIL := Color(0.55, 0.02, 0.02)
const ORANGE := Color(0.80, 0.33, 0.02)
enum {OFF, STOP, HEAD, LEFT, RIGHT} # what a lamp is for: UV2.y
const DUSTY := """ALBEDO = mix(ALBEDO, vec3(0.24, 0.19, 0.13), 0.28 * (1.0 - smoothstep(0.15, 0.85, up))) * mix(0.5, 1.0, smoothstep(0.05, 0.55, up)); // the road's dust, and little light under the sills"""
# Every vehicle is one mesh: its wheels roll and turn in here, and its body leans on its springs. See state() and UV2.x: 2.5, 4.5...: first, second... wheel.
const MOVE := """uniform vec4 hub[6]; // of each wheel: its middle, y is its radius too; w: 1 steers
uniform vec4 coat = vec4(0.0); // state() of one that stands alone
varying flat vec4 own; // the paint of this one; a: 1 brakes + 2 indicates left + 4 indicates right
varying float up; // m over the road
void vertex() {
	vec4 d = INSTANCE_CUSTOM + coat;
	own = vec4(vec3(mod(d.x, 256.0), mod(floor(d.x / 256.0), 256.0), floor(d.x / 65536.0)) / 255.0, mod(d.w, 8.0));
	int w = int(UV2.x * 0.5);
	if (w > 0) {
		vec4 h = hub[w - 1];
		vec3 q = VERTEX - h.xyz;
		vec2 a = vec2(cos(d.y / h.y), sin(d.y / h.y));
		vec2 b = vec2(cos(d.z * h.w), sin(d.z * h.w));
		q.yz = vec2(q.y * a.x - q.z * a.y, q.y * a.y + q.z * a.x);
		q.xz = vec2(q.x * b.x + q.z * b.y, q.z * b.x - q.x * b.y);
		VERTEX = h.xyz + q;
		NORMAL.yz = vec2(NORMAL.y * a.x - NORMAL.z * a.y, NORMAL.y * a.y + NORMAL.z * a.x);
		NORMAL.xz = vec2(NORMAL.x * b.x + NORMAL.z * b.y, NORMAL.z * b.x - NORMAL.x * b.y);
	} else {
		vec2 tilt = (vec2(mod(floor(d.w / 8.0), 256.0), floor(d.w / 2048.0)) - 128.0) / 1000.0;
		VERTEX += vec3(-tilt.x * (VERTEX.y - 0.4), tilt.x * VERTEX.x - tilt.y * VERTEX.z, tilt.y * (VERTEX.y - 0.4));
	}
	up = VERTEX.y;
}
"""
const SHADER := """
shader_type spatial;
uniform float night = 0.0;
MOVE
void fragment() { // UV2: roughness, kind of lamp
	vec3 c = mix(own.rgb * COLOR.rgb, COLOR.rgb, COLOR.a);
	ALBEDO = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
	float rough = mod(UV2.x, 2.0);
	ROUGHNESS = rough;
	SPECULAR = mix(1.0, 0.4, smoothstep(0.2, 0.6, rough));
	DUSTY
	int lamp = int(UV2.y + 0.5);
	int on = int(own.a + 0.5);
	float lit = 0.0;
	if (lamp == 1) lit = (on & 1) != 0 ? 3.0 : night * 0.7;
	if (lamp == 2) lit = night * 1.5;
	if (lamp > 2) lit = (on & (lamp == 3 ? 2 : 4)) != 0 && fract(TIME * 1.4) < 0.5 ? 3.0 : 0.0;
	EMISSION = ALBEDO * lit;
}
"""

const MADE := ["car", "sedan", "fastback", "saloon", "hybrid", "pickup", "van", "truck", "loader"] # from models/traffic_cars.py, each with its texture
# The same for those, with a texture: its alpha says what it is: 0 = the paint of the vehicle, half = glass, chrome and lamps, full = matt.
const SKIN := """
shader_type spatial;
uniform sampler2D skin : filter_linear_mipmap_anisotropic;
uniform float night = 0.0;
MOVE
void fragment() {
	vec4 t = texture(skin, UV);
	vec3 c = mix(own.rgb * t.rgb, t.rgb, smoothstep(0.05, 0.40, t.a));
	ALBEDO = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
	float matt = smoothstep(0.55, 0.95, t.a);
	float paint = 1.0 - smoothstep(0.05, 0.40, t.a);
	ROUGHNESS = mix(mix(0.05, 0.32, paint), 0.85, matt);
	SPECULAR = mix(1.0, 0.4, matt);
	METALLIC = 0.35 * paint;
	CLEARCOAT = 1.0 - matt;
	CLEARCOAT_ROUGHNESS = 0.04;
	DUSTY
	int lamp = int(UV2.y + 0.5);
	int on = int(own.a + 0.5);
	float lit = 0.0;
	if (lamp == 1) lit = (on & 1) != 0 ? 3.0 : night * 0.7;
	if (lamp == 2) lit = night * 1.5;
	if (lamp > 2) lit = (on & (lamp == 3 ? 2 : 4)) != 0 && fract(TIME * 1.4) < 0.5 ? 3.0 : 0.0;
	EMISSION = ALBEDO * lit;
}
"""

static func material(kind: String, mesh: ArrayMesh) -> ShaderMaterial: # mesh: model(kind)
	var m := ShaderMaterial.new()
	var skin := kind in MADE
	m.shader = Kit.Gfx._shader("cars skin" if skin else "cars", (SKIN if skin else SHADER).replace("DUSTY", DUSTY).replace("MOVE", MOVE))
	if skin:
		m.set_shader_parameter("skin", load("res://assets/traffic/%s.png" % kind))
	m.set_shader_parameter("hub", hubs(mesh))
	return m

static func parked(kind: String, paint: Color) -> ArrayMesh: # one that only stands there
	var m: ArrayMesh = model(kind).duplicate()
	var skin := material(kind, m)
	skin.set_shader_parameter("coat", coat(state(paint)))
	m.surface_set_material(0, skin)
	return m

static func coat(s: Color) -> Vector4:
	return Vector4(s.r, s.g, s.b, s.a)

# What the shader has to know of a vehicle: paint; lamps: 1 brakes + 2 left + 4 right; m its wheels have rolled; rad its front wheels are turned
# to the left; rad its body leans to the right and dips its nose.
static func state(paint: Color, lamps := 0.0, rolled := 0.0, steer := 0.0, tilt := Vector2.ZERO) -> Color:
	return Color(paint.r8 + paint.g8 * 256 + paint.b8 * 65536, rolled, steer, lamps + 8 * (clampi(roundi(tilt.x * 1000.0), -127, 127) + 128) + 2048 * (clampi(roundi(tilt.y * 1000.0), -127, 127) + 128))

static func hubs(mesh: ArrayMesh) -> PackedVector4Array:
	var box: Array[AABB] = []
	var a := mesh.surface_get_arrays(0)
	for i in a[Mesh.ARRAY_VERTEX].size():
		var w := int(a[Mesh.ARRAY_TEX_UV2][i].x * 0.5)
		if w > 0:
			while box.size() < w:
				box.append(AABB())
			box[w - 1] = box[w - 1].expand(a[Mesh.ARRAY_VERTEX][i]) if box[w - 1] else AABB(a[Mesh.ARRAY_VERTEX][i], Vector3.ZERO)
	var out := PackedVector4Array()
	for b in box:
		var c := b.get_center()
		out.append(Vector4(c.x if absf(c.x) > 0.1 else 0.0, c.y, c.z, 1.0 if c.z > 0.0 else 0.0)) # both halves of a single front wheel turn round one axis
	out.resize(6)
	return out

static func _made(kind: String, part: String) -> ArrayMesh:
	var root: Node = load("res://assets/traffic/%s.glb" % kind).instantiate()
	var m: ArrayMesh = (root.find_child(part, true, false) as MeshInstance3D).mesh
	root.free()
	return m

static func model(kind: String) -> ArrayMesh:
	if kind in MADE:
		return _made(kind, "Full")
	var g := Kit.Geo.new()
	match kind:
		"rickshaw": _rickshaw(g)
		"bus": _bus(g)
	return g.mesh()

# The same for far away: a few boxes. y of the shoulder, z of the back and the front of the cabin; size and lamps as in city_traffic.gd.
static func simple(kind: String, size: Vector3, lamps: Array) -> ArrayMesh:
	if kind in MADE:
		return _made(kind, "Far")
	var g := Kit.Geo.new()
	var s: Array = {"rickshaw": [0.72, -1.05, 0.75], "bus": [1.35, -4.35, 4.40]}[kind]
	var x := size.x * 0.5
	var z := size.z * 0.5
	var open := kind == "rickshaw"
	for e: Array in [[-z, z, 0.28, s[0], x - 0.03, PAINT], [s[1], s[2], s[0], size.y - 0.08, x - 0.12, RUBBER if open else GLASS], [s[1] + 0.12, s[2] - 0.25, size.y - 0.08, size.y, x - 0.14, RUBBER if open else PAINT],
			[z * 0.62 - 0.3, z * 0.62 + 0.3, 0.0, 0.5, x, RUBBER], [-z * 0.62 - 0.3, -z * 0.62 + 0.3, 0.0, 0.5, x, RUBBER]]:
		_box(g, Vector3(0, (e[2] + e[3]) * 0.5, (e[0] + e[1]) * 0.5), Vector3(e[4] * 2.0, e[3] - e[2], e[1] - e[0]), e[5])
	for k in 2:
		var at: Vector3 = lamps[k]
		_ink(g, [LAMP, TAIL][k], 0.4, [HEAD, STOP][k])
		for side: float in [-1.0, 1.0]:
			var p := Vector3(at.x * side, at.y, (z + 0.01) * signf(at.z))
			g.quad(p + Vector3(-0.12, -0.08, 0), p + Vector3(0.12, -0.08, 0), p + Vector3(0.12, 0.08, 0), p + Vector3(-0.12, 0.08, 0), Vector3(0, 0, at.z))
	return g.mesh()

# ---------------- Pieces ----------------
static func _ink(g: Kit.Geo, c: Color, rough := 0.35, lamp := OFF, foot := 1.0) -> void:
	g.top = c
	g.ink = Color(c.r * foot, c.g * foot, c.b * foot, c.a)
	g.tag = Vector2(rough, lamp)

# A body from cross-sections: [z, y of the sill, of the shoulder, of the top, half width at the sill, at the shoulder, at the top].
static func _body(g: Kit.Geo, rings: Array, c := PAINT, rough := 0.35) -> void:
	var p := func(r: Array, k: int, s: float) -> Vector3: return Vector3(r[4 + k] * s, r[1 + k], r[0])
	for i in rings.size() - 1:
		var a: Array = rings[i]
		var b: Array = rings[i + 1]
		for s: float in [-1.0, 1.0]:
			_ink(g, c, rough, OFF, 0.8)
			g.quad(p.call(a, 0, s), p.call(b, 0, s), p.call(b, 1, s), p.call(a, 1, s), Vector3(s, 0, 0))
			_ink(g, c, rough)
			g.quad(p.call(a, 1, s), p.call(b, 1, s), p.call(b, 2, s), p.call(a, 2, s), Vector3(s, 0.6, 0))
		g.quad(p.call(a, 2, -1.0), p.call(a, 2, 1.0), p.call(b, 2, 1.0), p.call(b, 2, -1.0), Vector3.UP)
		_ink(g, RUBBER, 0.95)
		g.quad(p.call(a, 0, -1.0), p.call(a, 0, 1.0), p.call(b, 0, 1.0), p.call(b, 0, -1.0), Vector3.DOWN)
	for e: Array in [[rings[0], Vector3.FORWARD], [rings[-1], Vector3.BACK]]:
		_ink(g, c, rough, OFF, 0.85)
		for k in 2:
			g.quad(p.call(e[0], k, -1.0), p.call(e[0], k, 1.0), p.call(e[0], k + 1, 1.0), p.call(e[0], k + 1, -1.0), e[1])

# Windows all round between the body and the roof. lo, hi: [z of the back, z of the front, half width, y]; posts: where along
# the side, 0 = back, 1 = front.
static func _cabin(g: Kit.Geo, lo: Array, hi: Array, posts: Array, c := PAINT, roof := 0.05) -> void:
	var at := func(e: Array, s: float, f: float) -> Vector3: return Vector3(e[2] * s, e[3], lerpf(e[0], e[1], f))
	_ink(g, GLASS, 0.12)
	for s: float in [-1.0, 1.0]:
		g.quad(at.call(lo, s, 0.0), at.call(lo, s, 1.0), at.call(hi, s, 1.0), at.call(hi, s, 0.0), Vector3(s, 0.2, 0))
	for f: float in [0.0, 1.0]:
		g.quad(at.call(lo, -1.0, f), at.call(lo, 1.0, f), at.call(hi, 1.0, f), at.call(hi, -1.0, f), Vector3(0, 0.3, f * 2.0 - 1.0))
	_ink(g, c)
	for s: float in [-1.0, 1.0]:
		var out := Vector3(s * 0.012, 0, 0)
		for f: float in posts:
			var w: float = (0.05 if f > 0.0 and f < 1.0 else 0.06) / (lo[1] - lo[0])
			var a := clampf(f - w, 0.0, 1.0)
			var b := clampf(f + w, 0.0, 1.0)
			g.quad(at.call(lo, s, a) + out, at.call(lo, s, b) + out, at.call(hi, s, b) + out, at.call(hi, s, a) + out, Vector3(s, 0.2, 0))
			if f == 0.0 or f == 1.0: # and round the corner
				var end := Vector3(0, 0, (f * 2.0 - 1.0) * 0.012)
				var inn := Vector3(-s * 0.09, 0, 0)
				g.quad(at.call(lo, s, f) + end, at.call(lo, s, f) + end + inn, at.call(hi, s, f) + end + inn, at.call(hi, s, f) + end, Vector3(0, 0.3, f * 2.0 - 1.0))
	var r := Rect2(-hi[2] - 0.02, hi[0] - 0.03, hi[2] * 2.0 + 0.04, hi[1] - hi[0] + 0.06)
	var corner := func(q: Rect2) -> PackedVector2Array: return Kit.Plan.round_rect(q, [0.12, 0.12, 0.12, 0.12])
	g.band(corner.call(r), hi[3] - 0.01, corner.call(r.grow(-0.03)), hi[3] + roof * 0.6)
	g.band(corner.call(r.grow(-0.03)), hi[3] + roof * 0.6, corner.call(r.grow(-0.16)), hi[3] + roof)
	g.poly(corner.call(r.grow(-0.16)), hi[3] + roof)

static func _box(g: Kit.Geo, at: Vector3, size: Vector3, c: Color, rough := 0.7, lamp := OFF) -> void: # at: middle
	_ink(g, c, rough, lamp)
	g.cube(at - size * 0.5, at + size * 0.5)

static func _wheels(g: Kit.Geo, first: int, x: float, zs: Array, r: float, wide: float, side := 0.0, rim := CHROME) -> void: # first: number of the first one; side: where the body is, for the arches
	var turns := 2.0 * first # UV2.x, see MOVE
	for z: float in zs:
		for s: float in ([-1.0, 1.0] if x > 0.0 else [1.0]):
			var c := Vector3(x * s, r, z)
			var out := Vector3(s, 0, 0)
			if side > 0.0: # dark wheel arch
				_ink(g, Color(0.02, 0.02, 0.02), 1.0)
				var mid := Vector3(side * s, r, z)
				for k in 3:
					var e := []
					for q: int in [k * 2, k * 2 + 1, k * 2 + 2]:
						e.append(mid + Vector3(0, sin(PI * q / 6.0), -cos(PI * q / 6.0)) * (r + 0.075))
					g.quad(mid, e[0], e[1], e[2], out)
			_ink(g, RUBBER, 0.95 + turns)
			g.tube(c - out * wide * 0.5, r, c + out * wide * 0.5, r, 14)
			g.disc(c + out * wide * 0.5, r, out, 14)
			g.disc(c - out * wide * 0.5, r, -out, 14) # the inside shows from behind and when it is turned
			_ink(g, rim, 0.4 + turns)
			for f: float in ([1.0] if x > 0.0 else [1.0, -1.0]):
				g.disc(c + out * f * (wide * 0.5 + 0.006), r * 0.64, out * f, 12)
				_ink(g, Color(0.06, 0.06, 0.07), 0.8 + turns)
				for k in 5: # gaps between the spokes
					var d := Vector3(0, sin(TAU * k / 5.0 + 0.3), cos(TAU * k / 5.0 + 0.3))
					var e := out.cross(d) * r
					var o := c + out * f * (wide * 0.5 + 0.012)
					g.quad(o + d * r * 0.22 - e * 0.05, o + d * r * 0.22 + e * 0.05, o + d * r * 0.54 + e * 0.17, o + d * r * 0.54 - e * 0.17, out * f)
				_ink(g, rim, 0.4 + turns)
			turns += 2.0

static func _plate(g: Kit.Geo, y: float, z: float) -> void: # z < 0: at the back
	_box(g, Vector3(0, y, z), Vector3(0.44, 0.13, 0.03), WHITE)
	_box(g, Vector3(0, y, z + signf(z) * 0.012), Vector3(0.34, 0.055, 0.02), PLASTIC)

# ---------------- Vehicles ----------------
static func _rickshaw(g: Kit.Geo) -> void: # 1.30 x 1.75 x 2.70: three wheels, open sides, black hood
	var skin := Color(0.42, 0.28, 0.19)
	var shirt := Color(0.70, 0.70, 0.66)
	_box(g, Vector3(0, 0.33, -0.15), Vector3(1.12, 0.06, 1.75), PLASTIC)
	_body(g, [[-1.33, 0.36, 0.62, 0.92, 0.54, 0.60, 0.56], [-1.24, 0.30, 0.66, 0.96, 0.58, 0.64, 0.60], [-0.55, 0.30, 0.66, 0.96, 0.58, 0.64, 0.60], [-0.42, 0.34, 0.62, 0.90, 0.56, 0.62, 0.58]])
	_body(g, [[0.42, 0.34, 0.78, 0.98, 0.50, 0.56, 0.50], [0.72, 0.34, 0.78, 1.00, 0.46, 0.52, 0.46], [1.02, 0.40, 0.72, 0.92, 0.30, 0.36, 0.30], [1.22, 0.50, 0.66, 0.78, 0.12, 0.17, 0.12]])
	for s: float in [-1.0, 1.0]: # low doors, posts
		_box(g, Vector3(s * 0.58, 0.52, -0.02), Vector3(0.04, 0.30, 0.86), SHADE, 0.5)
		_ink(g, PLASTIC, 0.6)
		g.tube(Vector3(s * 0.52, 0.9, 0.62), 0.022, Vector3(s * 0.52, 1.52, 0.36), 0.022, 5)
		g.tube(Vector3(s * 0.60, 0.9, -0.50), 0.022, Vector3(s * 0.58, 1.55, -0.50), 0.022, 5)
	_ink(g, GLASS, 0.12)
	g.quad(Vector3(-0.50, 0.97, 0.66), Vector3(0.50, 0.97, 0.66), Vector3(0.50, 1.50, 0.42), Vector3(-0.50, 1.50, 0.42), Vector3.BACK)
	g.quad(Vector3(-0.50, 0.97, 0.65), Vector3(0.50, 0.97, 0.65), Vector3(0.50, 1.50, 0.41), Vector3(-0.50, 1.50, 0.41), Vector3.FORWARD)
	var arch := [Vector2(-0.63, 1.34), Vector2(-0.57, 1.60), Vector2(-0.30, 1.73), Vector2(0.30, 1.73), Vector2(0.57, 1.60), Vector2(0.63, 1.34)]
	_ink(g, Color(0.07, 0.07, 0.08), 0.85)
	for k in 5:
		var a: Vector2 = arch[k]
		var b: Vector2 = arch[k + 1]
		for f: float in [1.0, 0.97]: # outside, inside
			g.quad(Vector3(a.x * f, a.y * f, -1.22), Vector3(b.x * f, b.y * f, -1.22), Vector3(b.x * f, b.y * f, 0.50), Vector3(a.x * f, a.y * f, 0.50), Vector3(a.x + b.x, a.y + b.y - 2.6, 0) * (1.0 if f == 1.0 else -1.0))
	for z: float in [-1.22, -1.20]: # back of the hood
		var out := Vector3.FORWARD if z < -1.21 else Vector3.BACK
		g.quad(Vector3(-0.60, 0.94, z), Vector3(0.60, 0.94, z), Vector3(0.63, 1.34, z), Vector3(-0.63, 1.34, z), out)
		g.quad(Vector3(-0.63, 1.34, z), Vector3(0.63, 1.34, z), Vector3(0.57, 1.60, z), Vector3(-0.57, 1.60, z), out)
		g.quad(Vector3(-0.57, 1.60, z), Vector3(0.57, 1.60, z), Vector3(0.30, 1.73, z), Vector3(-0.30, 1.73, z), out)
	_box(g, Vector3(0, 1.28, -1.225), Vector3(0.56, 0.24, 0.02), GLASS, 0.2)
	_box(g, Vector3(0, 1.36, 0.50), Vector3(1.24, 0.05, 0.05), Color(0.85, 0.68, 0.10)) # trim
	_box(g, Vector3(0, 0.955, -0.89), Vector3(1.29, 0.04, 0.86), Color(0.85, 0.68, 0.10))
	_box(g, Vector3(0, 0.62, -0.52), Vector3(1.02, 0.14, 0.44), Color(0.26, 0.10, 0.08)) # seats
	_box(g, Vector3(0, 0.90, -0.78), Vector3(1.02, 0.44, 0.10), Color(0.26, 0.10, 0.08))
	_box(g, Vector3(0, 0.62, 0.12), Vector3(0.62, 0.12, 0.30), PLASTIC)
	_box(g, Vector3(0, 0.92, 0.08), Vector3(0.40, 0.50, 0.22), shirt) # driver
	_box(g, Vector3(0, 0.72, 0.30), Vector3(0.36, 0.14, 0.34), Color(0.30, 0.31, 0.34))
	_box(g, Vector3(0, 1.29, 0.10), Vector3(0.18, 0.22, 0.19), skin)
	_box(g, Vector3(0, 1.40, 0.09), Vector3(0.20, 0.05, 0.21), Color(0.08, 0.07, 0.06))
	for s: float in [-1.0, 1.0]:
		_ink(g, shirt, 0.8)
		g.tube(Vector3(s * 0.22, 1.08, 0.10), 0.05, Vector3(s * 0.30, 0.98, 0.50), 0.04, 5)
		_ink(g, PLASTIC, 0.5)
		g.tube(Vector3(0, 0.92, 0.56), 0.02, Vector3(s * 0.36, 1.00, 0.50), 0.02, 5)
		_box(g, Vector3(s * 0.52, 0.72, -1.335), Vector3(0.12, 0.14, 0.04), TAIL, 0.2, STOP)
		_box(g, Vector3(s * 0.52, 0.58, -1.335), Vector3(0.12, 0.07, 0.04), ORANGE, 0.2, LEFT if s > 0.0 else RIGHT)
		_box(g, Vector3(s * 0.36, 0.76, 0.98), Vector3(0.08, 0.08, 0.08), ORANGE, 0.2, LEFT if s > 0.0 else RIGHT)
	_ink(g, CHROME, 0.3)
	g.tube(Vector3(0, 0.80, 1.05), 0.10, Vector3(0, 0.80, 1.24), 0.12, 10)
	_ink(g, LAMP, 0.15, HEAD)
	g.disc(Vector3(0, 0.80, 1.245), 0.115, Vector3.BACK, 10)
	_ink(g, SHADE, 0.5) # mudguard
	for k in 4:
		var a := Vector3(0, sin(0.35 + k * 0.62), cos(0.35 + k * 0.62)) * 0.30 + Vector3(0, 0.24, 1.02)
		var b := Vector3(0, sin(0.35 + (k + 1) * 0.62), cos(0.35 + (k + 1) * 0.62)) * 0.30 + Vector3(0, 0.24, 1.02)
		g.quad(a - Vector3(0.09, 0, 0), a + Vector3(0.09, 0, 0), b + Vector3(0.09, 0, 0), b - Vector3(0.09, 0, 0), (a + b) * 0.5 - Vector3(0, 0.24, 1.02))
	_wheels(g, 1, 0.0, [1.02], 0.24, 0.11)
	_wheels(g, 2, 0.53, [-0.88], 0.24, 0.12)
	_plate(g, 0.48, -1.35)

static func _bus(g: Kit.Geo) -> void: # 2.40 x 3.00 x 9.00
	var rings := []
	for e: Array in [[-4.48, 0.03], [-4.38, 0.0], [4.10, 0.0], [4.42, 0.04], [4.48, 0.12]]:
		rings.append([e[0], 0.36, 0.95, 1.16, 1.13 - e[1], 1.19 - e[1], 1.18 - e[1]])
	_body(g, rings)
	_cabin(g, [-4.40, 4.42, 1.175, 1.15], [-4.36, 4.20, 1.13, 2.42], [0.0, 0.14, 0.27, 0.40, 0.53, 0.66, 0.79, 1.0], WHITE, 0.10)
	_body(g, [[-4.40, 2.40, 2.62, 2.84, 1.16, 1.15, 0.90], [4.18, 2.40, 2.62, 2.84, 1.16, 1.15, 0.90], [4.36, 2.40, 2.60, 2.74, 1.10, 1.08, 0.84]], WHITE)
	_box(g, Vector3(0, 2.90, -1.2), Vector3(1.4, 0.16, 2.4), WHITE) # air conditioner
	for s: float in [-1.0, 1.0]:
		_box(g, Vector3(s * 1.19, 0.86, 0.0), Vector3(0.02, 0.14, 8.6), WHITE)
		_box(g, Vector3(s * 0.86, 0.72, 4.45), Vector3(0.36, 0.20, 0.10), LAMP, 0.15, HEAD)
		_box(g, Vector3(s * 1.07, 0.72, 4.42), Vector3(0.08, 0.18, 0.12), ORANGE, 0.2, LEFT if s > 0.0 else RIGHT)
		_box(g, Vector3(s * 1.02, 0.92, -4.47), Vector3(0.20, 0.30, 0.08), TAIL, 0.2, STOP)
		_box(g, Vector3(s * 1.02, 0.70, -4.47), Vector3(0.20, 0.12, 0.08), ORANGE, 0.2, LEFT if s > 0.0 else RIGHT)
		_box(g, Vector3(s * 1.27, 2.05, 4.40), Vector3(0.14, 0.42, 0.10), PLASTIC)
	for z: float in [3.55, -0.55]: # doors, on the kerb side
		_box(g, Vector3(-1.19, 1.35, z), Vector3(0.03, 1.94, 1.02), PLASTIC)
		for d: float in [-0.25, 0.25]:
			_box(g, Vector3(-1.205, 1.40, z + d), Vector3(0.02, 1.66, 0.40), GLASS, 0.12)
	_box(g, Vector3(0, 2.56, 4.36), Vector3(1.50, 0.26, 0.08), Color(0.05, 0.05, 0.05)) # where it goes
	_box(g, Vector3(0, 2.56, 4.385), Vector3(1.10, 0.10, 0.05), ORANGE, 0.4)
	_box(g, Vector3(0, 0.45, 4.46), Vector3(2.28, 0.24, 0.14), PLASTIC)
	_box(g, Vector3(0, 0.45, -4.46), Vector3(2.28, 0.24, 0.14), PLASTIC)
	_wheels(g, 1, 1.06, [-2.45, 2.55], 0.48, 0.28, 1.196, Color(0.62, 0.62, 0.60))
	_plate(g, 0.45, 4.54)
	_plate(g, 0.72, -4.50)
