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
const SHADER := """
shader_type spatial;
uniform float night = 0.0;
varying flat vec4 own; // the paint of this one; a: 1 brakes + 2 indicates left + 4 indicates right
void vertex() { own = INSTANCE_CUSTOM; }
void fragment() { // UV2: roughness, kind of lamp
	vec3 c = mix(own.rgb * COLOR.rgb, COLOR.rgb, COLOR.a);
	ALBEDO = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
	ROUGHNESS = UV2.x;
	int lamp = int(UV2.y + 0.5);
	int on = int(own.a + 0.5);
	float lit = 0.0;
	if (lamp == 1) lit = (on & 1) != 0 ? 3.0 : night * 0.7;
	if (lamp == 2) lit = night * 1.5;
	if (lamp > 2) lit = (on & (lamp == 3 ? 2 : 4)) != 0 && fract(TIME * 1.4) < 0.5 ? 3.0 : 0.0;
	EMISSION = ALBEDO * lit;
}
"""

static func material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SHADER
	return m

static func model(kind: String) -> ArrayMesh:
	var g := Kit.Geo.new()
	match kind:
		"car": _hatch(g)
		"sedan": _sedan(g)
		"rickshaw": _rickshaw(g)
		"van": _van(g)
		"bus": _bus(g)
		"truck": _lorry(g)
	return g.mesh()

# The same for far away: a few boxes. y of the shoulder, z of the back and the front of the cabin; size and lamps as in city_traffic.gd.
static func simple(kind: String, size: Vector3, lamps: Array) -> ArrayMesh:
	var g := Kit.Geo.new()
	var s: Array = {"car": [0.86, -1.75, 0.70], "sedan": [0.86, -1.50, 0.75], "rickshaw": [0.72, -1.05, 0.75], "van": [1.02, -1.70, 1.50], "bus": [1.35, -4.35, 4.40], "truck": [1.10, 1.45, 3.05]}[kind]
	var x := size.x * 0.5
	var z := size.z * 0.5
	var open := kind == "rickshaw"
	for e: Array in [[-z, z, 0.28, s[0], x - 0.03, PAINT], [s[1], s[2], s[0], size.y - 0.08, x - 0.12, RUBBER if open else GLASS], [s[1] + 0.12, s[2] - 0.25, size.y - 0.08, size.y, x - 0.14, RUBBER if open else PAINT],
			[z * 0.62 - 0.3, z * 0.62 + 0.3, 0.0, 0.5, x, RUBBER], [-z * 0.62 - 0.3, -z * 0.62 + 0.3, 0.0, 0.5, x, RUBBER]] + ([[-z, 1.2, s[0], 2.3, x - 0.02, SHADE]] if kind == "truck" else []):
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

static func _wheels(g: Kit.Geo, x: float, zs: Array, r: float, wide: float, side := 0.0, rim := CHROME) -> void: # side: where the body is, for the arches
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
			_ink(g, RUBBER, 0.95)
			g.tube(c - out * wide * 0.5, r, c + out * wide * 0.5, r, 14)
			g.disc(c + out * wide * 0.5, r, out, 14)
			if x == 0.0:
				g.disc(c - out * wide * 0.5, r, -out, 14)
			_ink(g, rim, 0.4)
			for f: float in ([1.0] if x > 0.0 else [1.0, -1.0]):
				g.disc(c + out * f * (wide * 0.5 + 0.006), r * 0.64, out * f, 12)
				_ink(g, Color(0.06, 0.06, 0.07), 0.8)
				for k in 5: # gaps between the spokes
					var d := Vector3(0, sin(TAU * k / 5.0 + 0.3), cos(TAU * k / 5.0 + 0.3))
					var e := out.cross(d) * r
					var o := c + out * f * (wide * 0.5 + 0.012)
					g.quad(o + d * r * 0.22 - e * 0.05, o + d * r * 0.22 + e * 0.05, o + d * r * 0.54 + e * 0.17, o + d * r * 0.54 - e * 0.17, out * f)
				_ink(g, rim, 0.4)

static func _plate(g: Kit.Geo, y: float, z: float) -> void: # z < 0: at the back
	_box(g, Vector3(0, y, z), Vector3(0.44, 0.13, 0.03), WHITE)
	_box(g, Vector3(0, y, z + signf(z) * 0.012), Vector3(0.34, 0.055, 0.02), PLASTIC)

static func _mirrors(g: Kit.Geo, x: float, y: float, z: float, c := PAINT) -> void:
	for s: float in [-1.0, 1.0]:
		_box(g, Vector3(x * s, y, z), Vector3(0.17, 0.11, 0.09), c, 0.4)

static func _doors(g: Kit.Geo, x: float, y0: float, y1: float, zs: Array, handle: float) -> void: # gaps, and a handle behind each
	for s: float in [-1.0, 1.0]:
		for i in zs.size():
			_box(g, Vector3(x * s, (y0 + y1) * 0.5, zs[i]), Vector3(0.012, y1 - y0, 0.014), Color(0.02, 0.02, 0.02), 1.0)
			if i > 0:
				_box(g, Vector3((x + 0.012) * s, handle, zs[i - 1] + 0.16), Vector3(0.02, 0.028, 0.15), CHROME, 0.3)

# ---------------- Vehicles ----------------
static func _hatch(g: Kit.Geo) -> void: # 1.70 x 1.45 x 4.10
	_body(g, [
		[-2.04, 0.34, 0.66, 0.84, 0.70, 0.76, 0.66], [-1.95, 0.24, 0.72, 0.92, 0.76, 0.82, 0.70], [-1.35, 0.20, 0.74, 0.93, 0.79, 0.845, 0.735],
		[0.75, 0.20, 0.70, 0.90, 0.79, 0.845, 0.735], [1.35, 0.20, 0.66, 0.82, 0.79, 0.84, 0.70], [1.88, 0.22, 0.60, 0.70, 0.74, 0.80, 0.66], [2.04, 0.32, 0.54, 0.62, 0.66, 0.72, 0.58]])
	_cabin(g, [-1.90, 0.95, 0.73, 0.90], [-1.45, 0.15, 0.585, 1.38], [0.0, 0.47, 1.0])
	_wheels(g, 0.755, [-1.27, 1.28], 0.30, 0.19, 0.846)
	_doors(g, 0.842, 0.28, 0.76, [-0.95, 0.02, 0.92], 0.70)
	_mirrors(g, 0.86, 0.97, 0.70)
	_box(g, Vector3(0, 0.30, 2.0), Vector3(1.42, 0.17, 0.13), PLASTIC)
	_box(g, Vector3(0, 0.505, 2.035), Vector3(0.72, 0.09, 0.04), Color(0.03, 0.03, 0.03))
	_box(g, Vector3(0, 0.30, -2.0), Vector3(1.50, 0.17, 0.13), PLASTIC)
	for s: float in [-1.0, 1.0]:
		_box(g, Vector3(s * 0.55, 0.545, 1.985), Vector3(0.30, 0.13, 0.12), LAMP, 0.15, HEAD)
		_box(g, Vector3(s * 0.725, 0.53, 1.90), Vector3(0.09, 0.10, 0.14), ORANGE, 0.2, LEFT if s > 0.0 else RIGHT)
		_box(g, Vector3(s * 0.65, 0.72, -1.985), Vector3(0.18, 0.22, 0.10), TAIL, 0.2, STOP)
		_box(g, Vector3(s * 0.65, 0.57, -2.0), Vector3(0.17, 0.07, 0.09), ORANGE, 0.2, LEFT if s > 0.0 else RIGHT)
	_plate(g, 0.40, 2.075)
	_plate(g, 0.58, -2.045)
	_box(g, Vector3(-0.45, 0.22, -2.03), Vector3(0.07, 0.06, 0.12), CHROME, 0.4)

static func _sedan(g: Kit.Geo) -> void: # 1.76 x 1.44 x 4.55
	_body(g, [
		[-2.27, 0.36, 0.70, 0.86, 0.72, 0.78, 0.66], [-2.17, 0.25, 0.76, 0.96, 0.79, 0.85, 0.72], [-1.45, 0.20, 0.78, 0.99, 0.82, 0.875, 0.76],
		[0.75, 0.20, 0.72, 0.92, 0.82, 0.875, 0.76], [1.50, 0.20, 0.68, 0.83, 0.82, 0.87, 0.72], [2.10, 0.22, 0.62, 0.72, 0.77, 0.83, 0.68], [2.27, 0.33, 0.55, 0.63, 0.68, 0.74, 0.60]])
	_cabin(g, [-1.62, 0.95, 0.755, 0.93], [-0.95, 0.12, 0.60, 1.39], [0.0, 0.5, 1.0])
	_wheels(g, 0.785, [-1.38, 1.42], 0.32, 0.20, 0.876)
	_doors(g, 0.872, 0.28, 0.80, [-1.0, -0.05, 0.95], 0.74)
	_mirrors(g, 0.89, 0.99, 0.70)
	_box(g, Vector3(0, 0.31, 2.22), Vector3(1.50, 0.16, 0.14), SHADE, 0.4)
	_box(g, Vector3(0, 0.52, 2.262), Vector3(0.70, 0.12, 0.05), CHROME, 0.3)
	_box(g, Vector3(0, 0.52, 2.275), Vector3(0.62, 0.08, 0.05), Color(0.03, 0.03, 0.03))
	_box(g, Vector3(0, 0.31, -2.22), Vector3(1.56, 0.16, 0.14), SHADE, 0.4)
	for s: float in [-1.0, 1.0]:
		_box(g, Vector3(s * 0.56, 0.56, 2.21), Vector3(0.34, 0.12, 0.13), LAMP, 0.15, HEAD)
		_box(g, Vector3(s * 0.765, 0.55, 2.11), Vector3(0.08, 0.10, 0.16), ORANGE, 0.2, LEFT if s > 0.0 else RIGHT)
		_box(g, Vector3(s * 0.60, 0.75, -2.225), Vector3(0.32, 0.13, 0.10), TAIL, 0.2, STOP)
		_box(g, Vector3(s * 0.80, 0.75, -2.16), Vector3(0.07, 0.13, 0.12), ORANGE, 0.2, LEFT if s > 0.0 else RIGHT)
	_plate(g, 0.38, 2.30)
	_plate(g, 0.58, -2.275)
	for s: float in [-0.5, 0.5]:
		_box(g, Vector3(s, 0.22, -2.26), Vector3(0.08, 0.06, 0.12), CHROME, 0.4)

static func _van(g: Kit.Geo) -> void: # 1.55 x 1.90 x 3.50: a small high box with a flat nose
	_body(g, [
		[-1.74, 0.34, 0.80, 1.02, 0.70, 0.74, 0.70], [-1.68, 0.26, 0.84, 1.04, 0.73, 0.77, 0.73], [1.25, 0.26, 0.84, 1.02, 0.73, 0.77, 0.73],
		[1.62, 0.26, 0.78, 0.98, 0.71, 0.75, 0.71], [1.74, 0.34, 0.66, 0.92, 0.66, 0.70, 0.66]])
	_cabin(g, [-1.70, 1.58, 0.73, 1.00], [-1.60, 1.10, 0.63, 1.76], [0.0, 0.32, 0.64, 1.0], PAINT, 0.09)
	_wheels(g, 0.68, [-1.08, 1.12], 0.27, 0.17, 0.771)
	_doors(g, 0.768, 0.32, 1.0, [-0.62, 0.42, 1.36], 0.86)
	_mirrors(g, 0.84, 1.10, 1.34, PLASTIC)
	_box(g, Vector3(0, 0.34, 1.72), Vector3(1.44, 0.17, 0.12), PLASTIC)
	_box(g, Vector3(0, 0.34, -1.72), Vector3(1.48, 0.17, 0.12), PLASTIC)
	_box(g, Vector3(0, 0.62, 1.735), Vector3(0.62, 0.10, 0.04), PLASTIC)
	for s: float in [-1.0, 1.0]:
		_box(g, Vector3(s * 0.51, 0.64, 1.71), Vector3(0.24, 0.17, 0.09), LAMP, 0.15, HEAD)
		_box(g, Vector3(s * 0.67, 0.64, 1.68), Vector3(0.07, 0.15, 0.10), ORANGE, 0.2, LEFT if s > 0.0 else RIGHT)
		_box(g, Vector3(s * 0.66, 0.72, -1.72), Vector3(0.11, 0.24, 0.07), TAIL, 0.2, STOP)
		_box(g, Vector3(s * 0.66, 0.54, -1.72), Vector3(0.11, 0.09, 0.07), ORANGE, 0.2, LEFT if s > 0.0 else RIGHT)
		_box(g, Vector3(s * 0.48, 1.90, -0.1), Vector3(0.05, 0.05, 2.3), PLASTIC) # roof rack
	for z: float in [-1.0, -0.1, 0.8]:
		_box(g, Vector3(0, 1.91, z), Vector3(1.0, 0.04, 0.05), PLASTIC)
	_plate(g, 0.45, 1.775)
	_plate(g, 0.60, -1.76)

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
	_wheels(g, 0.0, [1.02], 0.24, 0.11)
	_wheels(g, 0.53, [-0.88], 0.24, 0.12)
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
	_wheels(g, 1.06, [-2.45, 2.55], 0.48, 0.28, 1.196, Color(0.62, 0.62, 0.60))
	_plate(g, 0.45, 4.54)
	_plate(g, 0.72, -4.50)

static func _lorry(g: Kit.Geo) -> void: # 2.30 x 3.10 x 6.60: a cab, and boards round a load under a sheet
	var wood := Color(0.42, 0.30, 0.19)
	_box(g, Vector3(0, 0.62, -0.6), Vector3(0.9, 0.24, 5.2), PLASTIC)
	_body(g, [[1.35, 0.55, 1.10, 1.38, 1.02, 1.08, 1.06], [2.90, 0.55, 1.10, 1.36, 1.02, 1.08, 1.06], [3.18, 0.58, 1.02, 1.30, 0.98, 1.04, 1.00], [3.26, 0.66, 0.96, 1.20, 0.92, 0.98, 0.94]])
	_cabin(g, [1.40, 3.12, 1.05, 1.34], [1.44, 2.82, 0.95, 2.14], [0.0, 0.42, 1.0], PAINT, 0.12)
	_doors(g, 1.072, 0.66, 1.34, [1.95, 2.86], 1.18)
	_box(g, Vector3(0, 0.92, 3.255), Vector3(1.10, 0.36, 0.06), PLASTIC)
	for k in 3:
		_box(g, Vector3(0, 0.80 + k * 0.12, 3.28), Vector3(1.0, 0.035, 0.05), CHROME, 0.3)
	_box(g, Vector3(0, 0.55, 3.22), Vector3(2.14, 0.24, 0.16), CHROME, 0.4)
	_mirrors(g, 1.16, 1.62, 2.95, PLASTIC)
	_box(g, Vector3(0, 0.90, -0.95), Vector3(2.26, 0.14, 4.60), PLASTIC)
	for s: float in [-1.0, 1.0]:
		for k in 4:
			_box(g, Vector3(s * 1.10, 1.12 + k * 0.30, -0.95), Vector3(0.05, 0.26, 4.60), wood * (0.85 + 0.1 * (k % 2)), 0.9)
		for z: float in [-3.1, -2.0, -0.9, 0.2, 1.25]:
			_box(g, Vector3(s * 1.135, 1.55, z), Vector3(0.04, 1.24, 0.08), SHADE, 0.6)
		_box(g, Vector3(s * 0.80, 0.90, 3.27), Vector3(0.26, 0.20, 0.08), LAMP, 0.15, HEAD)
		_box(g, Vector3(s * 0.99, 0.90, 3.22), Vector3(0.09, 0.18, 0.10), ORANGE, 0.2, LEFT if s > 0.0 else RIGHT)
		_box(g, Vector3(s * 0.92, 0.72, -3.27), Vector3(0.28, 0.14, 0.05), TAIL, 0.2, STOP)
		_box(g, Vector3(s * 0.70, 0.72, -3.27), Vector3(0.12, 0.14, 0.05), ORANGE, 0.2, LEFT if s > 0.0 else RIGHT)
		_box(g, Vector3(s * 0.92, 0.42, -2.95), Vector3(0.40, 0.42, 0.03), RUBBER, 0.95) # mud flaps
	for z: float in [-3.24, 1.34]:
		for k in 4:
			_box(g, Vector3(0, 1.12 + k * 0.30, z), Vector3(2.20, 0.26, 0.05), wood * (0.95 - 0.1 * (k % 2)), 0.9)
	_ink(g, Color(0.30, 0.34, 0.26), 0.95, OFF, 0.8) # sheet over the load
	var top := [Vector2(-1.12, 2.20), Vector2(-0.98, 2.52), Vector2(-0.45, 2.78), Vector2(0.45, 2.78), Vector2(0.98, 2.52), Vector2(1.12, 2.20)]
	for k in 5:
		var a: Vector2 = top[k]
		var b: Vector2 = top[k + 1]
		g.quad(Vector3(a.x, a.y, -3.26), Vector3(b.x, b.y, -3.26), Vector3(b.x, b.y, 1.36), Vector3(a.x, a.y, 1.36), Vector3(a.x + b.x, 1.0, 0))
	for z: float in [-3.26, 1.36]:
		for k in 2:
			g.quad(Vector3(top[k].x, top[k].y, z), Vector3(top[5 - k].x, top[5 - k].y, z), Vector3(top[4 - k].x, top[4 - k].y, z), Vector3(top[k + 1].x, top[k + 1].y, z), Vector3(0, 0, z + 0.95))
	_wheels(g, 0.92, [2.25], 0.47, 0.28, 1.085, Color(0.62, 0.62, 0.60))
	_wheels(g, 0.88, [-1.35, -2.40], 0.47, 0.42, 0.0, Color(0.62, 0.62, 0.60))
	_plate(g, 0.62, 3.31)
	_plate(g, 0.52, -3.28)
