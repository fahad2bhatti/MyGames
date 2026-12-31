extends "res://scripts/city_kit.gd"
# What the buildings of the city are made of. Walls are plain quads: windows, shops and arches are drawn into them by the
# shader, with depth. What sticks out (balconies, ledges, boards, tanks) is really there. A plot is a convex outline,
# clockwise from above, that begins with the sides that face a street.

const Signs := preload("res://scripts/city_signs.gd")
const Cars := preload("res://scripts/city_cars.gd")
const Traffic := preload("res://scripts/city_traffic.gd")
enum {PLAIN, ROOMS, SHOP, GLASS, ARCH, SHEET} # kinds of wall, in the order of the shader
const BRICK := 0.25 # finish of a wall, added to the number of the house
const FLOODLIT := 0.5
const FL := 3.3     # height of a floor
const FL_GLASS := 3.6
const SHOP_H := 3.9 # ...of a floor of shops
const DIRS := [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)] # along the north, east, south and west side of a block
const ROOF := Color(0.52, 0.50, 0.47)
const TRIM := Color(0.86, 0.84, 0.78)
const IRON := Color(0.16, 0.17, 0.18)
const WALLS := [Color(0.88, 0.80, 0.65), Color(0.80, 0.68, 0.50), Color(0.88, 0.86, 0.81), Color(0.72, 0.44, 0.32), Color(0.83, 0.64, 0.36),
	Color(0.64, 0.75, 0.67), Color(0.45, 0.58, 0.57), Color(0.68, 0.72, 0.75), Color(0.80, 0.61, 0.55), Color(0.66, 0.65, 0.62)]
const BRICKS := [Color(0.62, 0.34, 0.25), Color(0.68, 0.42, 0.30), Color(0.55, 0.32, 0.26)]
const TINTS := [Color(0.62, 0.74, 0.84), Color(0.56, 0.72, 0.68), Color(0.74, 0.64, 0.52), Color(0.76, 0.79, 0.82), Color(0.46, 0.58, 0.74)] # of glass
const BOARDS := [[Color(0.55, 0.09, 0.08), Signs.WHITE], [Color(0.08, 0.30, 0.18), Signs.WHITE], [Color(0.10, 0.18, 0.40), Signs.WHITE], [Color(0.86, 0.84, 0.78), Signs.RED],
	[Color(0.88, 0.66, 0.16), Signs.BLACK], [Color(0.86, 0.84, 0.78), Signs.NAVY], [Color(0.10, 0.10, 0.11), Signs.GOLD], [Color(0.86, 0.84, 0.78), Signs.GREEN],
	[Color(0.40, 0.20, 0.10), Signs.CREAM], [Color(0.12, 0.36, 0.40), Signs.WHITE]]
const CLOTHS := [Color(0.60, 0.16, 0.12), Color(0.12, 0.36, 0.24), Color(0.14, 0.26, 0.48), Color(0.72, 0.52, 0.18), Color(0.70, 0.66, 0.56)]
const PAINTS := [Color(0.84, 0.84, 0.82), Color(0.60, 0.62, 0.64), Color(0.22, 0.24, 0.26), Color(0.42, 0.10, 0.09), Color(0.12, 0.20, 0.36), Color(0.66, 0.60, 0.48)]
const MARBLE := Color(0.88, 0.85, 0.77)
const GOLD := Color(0.76, 0.58, 0.20)
const GREENS := [Color(0.13, 0.24, 0.07), Color(0.34, 0.47, 0.17)] # shade and sun on leaves

const FRONT := """
shader_type spatial;
// UV: m along the wall and up from the foot of this piece. UV2.x: kind of wall + width of a bay / 16. UV2.y: number of the
// house + its finish (0.25: bricks, 0.5: lit from below at night). COLOR.a: how much of a bay is window. Openings are drawn where the line of sight ends
// behind the wall, so they have depth.
uniform float night = 0.0;
uniform float fine = 1.0;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
varying vec3 eye; // the camera as seen from this point of the wall: m along it, up, and away from it
float rnd(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float band(float x, float a, float b, float w) { return smoothstep(a - w, a + w, x) - smoothstep(b - w, b + w, x); }
float hole(vec2 p, vec2 a, vec2 b, vec2 w) { return band(p.x, a.x, b.x, w.x) * band(p.y, a.y, b.y, w.y); }
float arch(vec2 p, float r, float spring, vec2 w) { // pointed: two circles as wide as the opening; p.x from its middle
	float x = abs(p.x);
	float side = p.y < spring ? x - r : length(vec2(x + r, p.y - spring)) - 2.0 * r;
	return (1.0 - smoothstep(-w.x, w.x, side)) * smoothstep(-w.y, w.y, p.y);
}
void vertex() {
	vec3 d = CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	eye = vec3(dot(d, vec3(-NORMAL.z, 0.0, NORMAL.x)), d.y, dot(d, NORMAL));
}
void fragment() {
	vec3 wall = pow(COLOR.rgb, vec3(2.2));
	float kind = floor(UV2.x);
	float bay = fract(UV2.x) * 16.0;
	float house = floor(UV2.y);
	vec2 w = fwidth(UV) * 0.6 + 0.003;
	float near = 1.0 - smoothstep(0.02, 0.10, max(w.x, w.y));
	float rough = 0.92;
	float metal = 0.0;
	vec3 lit = vec3(0.0);
	if (abs(fract(UV2.y) - 0.25) < 0.1) {
		vec2 b = UV / vec2(0.25, 0.085);
		b.x += 0.5 * mod(floor(b.y), 2.0);
		vec2 f = fract(b);
		wall *= mix(0.94, (0.80 + 0.30 * rnd(floor(b))) * (1.0 + 0.5 * max(step(f.x, 0.06), step(f.y, 0.16))), near);
	}
	if (fine > 0.5) {
		wall *= 0.84 + 0.32 * texture(detail, vec2(UV.x * 0.07 + house * 0.37, UV.y * 0.035)).r; // weather
	}
	vec3 col = wall;
	if (kind > 0.5) {
		vec2 slope = -eye.xy / max(eye.z, 0.4); // how far the line of sight goes sideways and up for each metre into the house
		float story = kind > 3.5 && kind < 4.5 ? max(3.3, bay * 1.5) : (kind > 2.5 && kind < 3.5 ? 3.6 : 3.3);
		vec2 cell = floor(UV / vec2(bay, story));
		vec2 p = UV - cell * vec2(bay, story);
		float k = rnd(cell + house * 1.7);
		float mid = 0.5 * bay;
		float r = mid * COLOR.a;
		if (kind < 1.5) { // rooms
			vec2 a = vec2(COLOR.a > 0.97 ? -1.0 : mid - r, 0.90);
			vec2 b = vec2(COLOR.a > 0.97 ? bay + 1.0 : mid + r, 2.50);
			float open = hole(p, a, b, w);
			vec2 q = p + slope * 0.22;
			float pane = hole(q, a, b, w);
			float x = abs(q.x - mid);
			float bars = 1.0 - band(x, 0.035, r - 0.07, w.x) * band(q.y, 0.97, 2.43, w.y);
			vec3 frame = rnd(vec2(house, 3.0)) < 0.55 ? vec3(0.55, 0.55, 0.51) : vec3(0.075, 0.05, 0.035);
			vec3 cloth = mix(vec3(0.34, 0.30, 0.23), vec3(0.16, 0.20, 0.22), step(0.5, fract(k * 13.0)));
			float drawn = step(0.4, k) * step(r * (0.95 - 0.8 * fract(k * 3.7)), x); // curtains, more or less open
			vec3 in_ = mix(vec3(0.020, 0.028, 0.035), cloth, drawn * 0.8);
			vec3 side = wall * (q.y > b.y ? 0.30 : (q.y < a.y ? 1.10 : 0.55));
			float on = step(0.55, fract(k * 5.7));
			lit = mix(vec3(1.0, 0.70, 0.36), vec3(0.80, 0.90, 1.0), step(0.82, k)) * mix(0.75, 0.42, drawn) * on * open * pane * (1.0 - bars);
			col *= 1.0 - 0.16 * hole(p, vec2(a.x, 0.0), vec2(b.x, 0.8), w * 3.0); // dirt under the sill
			col = mix(col, wall * 1.2 + 0.02, hole(p, vec2(a.x - 0.1, 0.78), vec2(b.x + 0.1, 0.90), w));
			col = mix(col, mix(side, mix(in_, frame, bars), pane), open);
			rough = mix(rough, 0.10, open * pane * (1.0 - bars) * (1.0 - 0.6 * drawn));
		} else if (kind < 2.5) { // shops: a box 3 m deep
			vec2 a = vec2(0.14, 0.0);
			vec2 b = vec2(bay - 0.14, 2.90);
			float open = hole(p, a, b, w);
			vec3 in_;
			if (k < 0.2) { // shutter down
				in_ = mix(vec3(0.20, 0.21, 0.22), vec3(0.03, 0.13, 0.16), step(0.1, k)) * (1.0 - 0.35 * near * step(0.5, fract(p.y * 8.0)));
			} else {
				vec2 s = slope + vec2(slope.x < 0.0 ? -1e-3 : 1e-3, slope.y < 0.0 ? -1e-3 : 1e-3);
				vec2 t = ((vec2(s.x > 0.0 ? b.x : a.x, s.y > 0.0 ? b.y : a.y)) - p) / s;
				float d = min(3.0, min(t.x, t.y)); // where the line of sight ends: a side wall, floor or ceiling, or the back
				vec2 h = p + s * d;
				if (d == t.y) {
					in_ = h.y > 1.5 ? vec3(0.55, 0.53, 0.48) : vec3(0.26, 0.23, 0.19);
				} else { // shelves with goods, in two colours of the shop's own; some sell cloth in rolls
					bool rolls = fract(k * 17.0) > 0.7;
					vec2 c = vec2(d == t.x ? d + 9.0 : h.x, h.y) / (rolls ? vec2(0.17, 1.05) : vec2(0.22 + 0.4 * fract(k * 29.0), 0.40 + 0.2 * fract(k * 41.0)));
					vec2 id = floor(c) + floor(k * 97.0);
					vec2 f = fract(c);
					vec3 one = vec3(0.34, 0.24, 0.15) * (0.4 + 1.2 * vec3(rnd(vec2(k, 1.0)), rnd(vec2(k, 2.0)), rnd(vec2(k, 3.0))));
					vec3 two = vec3(0.30, 0.27, 0.22) * (0.3 + 1.4 * vec3(rnd(vec2(k, 4.0))));
					vec3 goods = mix(one, two, rnd(id)) * (0.65 + 0.6 * rnd(id + 3.1));
					goods *= step(0.08, f.x) * step(f.y, 0.70 + 0.2 * rnd(id + 7.7));
					goods = mix(goods, vec3(0.16, 0.10, 0.06), step(f.y, 0.09));
					in_ = h.y > 2.15 ? vec3(0.42, 0.38, 0.30) : mix((one + two) * 0.36, goods, 1.0 - smoothstep(0.04, 0.16, max(w.x, w.y)));
				}
				vec2 c1 = p + s * 0.8; // the counter: its front, or its top
				float top = (0.95 - p.y) / s.y;
				if (c1.x > a.x + 0.9 && c1.x < b.x && (c1.y < 0.95 || (top > 0.8 && top < 1.3))) {
					in_ = mix(vec3(0.22, 0.13, 0.08), vec3(0.36, 0.34, 0.30), step(0.5, fract(k * 7.0))) * (c1.y < 0.95 ? 1.0 : 1.5);
					d = 0.8;
				}
				lit = in_ * vec3(1.0, 0.80, 0.55) * 2.0 * open;
				in_ *= mix(0.95, 0.34, d / 3.0);
			}
			col = mix(col, in_, open);
		} else if (kind < 3.5) { // a skin of glass: it mirrors the sky and, low down, the houses across the street
			float bars = 1.0 - band(p.x, 0.05, bay - 0.05, w.x) * band(p.y, 0.07, 3.6, w.y);
			float below = 1.0 - smoothstep(0.80 - w.y, 0.80 + w.y, p.y); // the edge of the floor behind it
			float across = eye.x / max(eye.z, 0.4);
			float roofs = 0.18 + 0.5 * rnd(vec2(floor(across * 3.0), house));
			float sky = smoothstep(-0.02, 0.02, slope.y / sqrt(1.0 + across * across) - roofs);
			vec3 there = mix(vec3(0.040, 0.052, 0.062), vec3(0.125, 0.105, 0.085), rnd(vec2(floor(across * 3.0), house + 5.0)));
			col = mix(there * (0.85 + 0.3 * k), wall * (0.80 + 0.12 * k), sky);
			col = mix(col, col * 0.6, below);
			col = mix(col, vec3(0.10, 0.11, 0.12), bars);
			metal = 0.85 * sky * (1.0 - bars);
			rough = mix(0.07, 0.5, bars);
			lit = vec3(1.0, 0.86, 0.62) * 0.55 * step(0.62, rnd(vec2(floor(cell.x / 3.0), cell.y) + house)) * (1.0 - bars) * (1.0 - below);
		} else if (kind < 4.5) { // pointed arches
			float spring = story - 0.45 - 1.73 * r;
			float open = arch(vec2(p.x - mid, p.y), r, spring, w);
			vec2 q = p + slope * 0.35;
			float pane = arch(vec2(q.x - mid, q.y), r, spring, w);
			float rim = arch(vec2(p.x - mid, p.y), r + 0.14, spring, w);
			vec2 c = abs(fract(vec2(q.x + q.y, q.x - q.y) * 2.4) - 0.5); // a lattice
			vec3 in_ = mix(vec3(0.025, 0.030, 0.035), vec3(0.24, 0.15, 0.08), mix(0.3, smoothstep(0.32, 0.38, max(c.x, c.y)), near));
			col = mix(col, wall * 1.18 + 0.02, rim);
			col = mix(col, mix(wall * 0.5, in_, pane), open);
			lit = vec3(1.0, 0.72, 0.38) * 0.6 * open * pane * step(0.35, k);
		} else { // corrugated iron
			col *= 1.0 + 0.22 * sin(UV.x * 21.0) * (1.0 - smoothstep(0.03, 0.12, w.x));
			rough = 0.55;
		}
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = lit * night;
}
"""

class Frame: # one end of a plot, and the way along its street
	var o: Vector2
	var d: Vector2
	func _init(from: Vector2, to: Vector2) -> void:
		o = from
		d = (to - from).normalized()
	func at(u: float, v: float) -> Vector2: # u m along the street, v m in from it
		return o + d * u - d.orthogonal() * v
	func rect(u0: float, v0: float, u1: float, v1: float) -> PackedVector2Array:
		return [at(u0, v0), at(u1, v0), at(u1, v1), at(u0, v1)]

var signs := Signs.new()
var letters: ShaderMaterial # draws them
var _yards := {} # [kind, part of town] -> [[where a car stands, its paint]]
var _props: Node3D
var _walls: StaticBody3D
var _rng := RandomNumberGenerator.new()
var _c := Color.WHITE # of the house that is being built...
var _no := 0.0        # ...and its number and finish
var _mats: Array[ShaderMaterial] = []
var _hats := {} # list of names -> those not used yet

func set_headlights(on: bool) -> void: # called by weather.gd
	for m in _mats:
		m.set_shader_parameter("night", 1.0 if on else 0.0)

# ---------------- Pieces ----------------
func _new(c: Color, finish := 0.0) -> void: # a new house begins
	_c = c * _rng.randf_range(0.92, 1.05)
	_no = _rng.randi() % 89 + finish

func _pick(from: Array) -> Variant:
	return from[_rng.randi() % from.size()]

# The wall from a to b, with the house on the right. bay: about how wide a window with its piece of wall is; open: its share.
func _face(a: Vector2, b: Vector2, y0: float, y1: float, kind := PLAIN, bay := 3.2, open := 0.55) -> void:
	var g := geo("Front", (a + b) * 0.5)
	var l := a.distance_to(b)
	g.paint(_c)
	g.ink.a = open
	g.top.a = open
	g.tag = Vector2(kind + minf(l / maxf(roundf(l / bay), 1.0), 15.9) / 16.0, _no)
	g.quad(up(a, y0), up(b, y0), up(b, y1), up(a, y1), Vector3(b.y - a.y, 0, a.x - b.x), Vector2.ZERO, Vector2(l, 0), Vector2(l, y1 - y0), Vector2(0, y1 - y0))

func _walls_of(p: PackedVector2Array, y0: float, y1: float, kind := PLAIN, bay := 3.2, open := 0.55) -> void:
	for k in p.size():
		_face(p[k], p[(k + 1) % p.size()], y0, y1, kind, bay, open)

func _lid(p: PackedVector2Array, y: float, c := ROOF) -> void:
	var g := geo("Front", p[0])
	g.paint(c)
	g.tag = Vector2(0, _no)
	g.poly(p, y)

# Something long on the wall from a to b, up to `d` m out from it. Only what is seen from the street is drawn: its face, the
# underside, and the ends if it sticks out far.
func _beam(a: Vector2, b: Vector2, d: float, y0: float, y1: float, c: Color, mat := "Detail") -> void:
	var g := geo(mat, (a + b) * 0.5)
	var out := (b - a).normalized().orthogonal() * d
	g.paint(c)
	g.tag = Vector2(0, _no)
	g.quad(up(a + out, y0), up(b + out, y0), up(b + out, y1), up(a + out, y1), up(out))
	if d > 0.25:
		g.quad(up(a, y0), up(a + out, y0), up(a + out, y1), up(a, y1), up(a - b))
		g.quad(up(b, y0), up(b + out, y0), up(b + out, y1), up(b, y1), up(b - a))
	g.paint(c * 0.55)
	g.quad(up(a + out, y0), up(b + out, y0), up(b, y0), up(a, y0), Vector3.DOWN)

func _inset(p: PackedVector2Array, d: float) -> PackedVector2Array:
	var q := PackedVector2Array()
	for k in p.size():
		var n0 := -(p[k] - p[k - 1]).normalized().orthogonal()
		var n1 := -(p[(k + 1) % p.size()] - p[k]).normalized().orthogonal()
		q.append(p[k] + (n0 + n1) * d / (1.0 + n0.dot(n1)))
	return q

# A board on the wall from a to b, `off` m thick, with a text in the middle.
func _sign(a: Vector2, b: Vector2, y0: float, y1: float, text: String, look: Array, off := 0.2, shine := 0.9) -> void:
	var g := geo("Sign", (a + b) * 0.5)
	var d := (b - a).normalized()
	var out := d.orthogonal()
	var e := Signs.BLANK
	g.paint(look[0])
	g.tag = Vector2(0, shine)
	var p: PackedVector2Array = [a + out * off, b + out * off, b, a]
	g.quad(up(p[0], y0), up(p[1], y0), up(p[1], y1), up(p[0], y1), up(out), e, e, e, e)
	g.quad(up(p[3], y0), up(p[0], y0), up(p[0], y1), up(p[3], y1), up(-d), e, e, e, e)
	g.quad(up(p[1], y0), up(p[2], y0), up(p[2], y1), up(p[1], y1), up(d), e, e, e, e)
	g.quad(up(p[0], y0), up(p[1], y0), up(p[2], y0), up(p[3], y0), Vector3.DOWN, e, e, e, e)
	if text == "":
		return
	var r := signs.spot(text)
	var high := (y1 - y0) * 0.72
	var wide := minf(high * signs.aspect(text), a.distance_to(b) * 0.92)
	high = wide / signs.aspect(text)
	var m := (a + b) * 0.5 + out * (off + 0.04)
	var y := (y0 + y1) * 0.5
	g.tag = Vector2(look[1], shine)
	g.quad(up(m + d * wide * 0.5, y - high * 0.5), up(m - d * wide * 0.5, y - high * 0.5), up(m - d * wide * 0.5, y + high * 0.5), up(m + d * wide * 0.5, y + high * 0.5), up(out),
		Vector2(r.position.x, r.end.y), r.end, Vector2(r.end.x, r.position.y), r.position)

func _plate(a: Vector2, b: Vector2, y0: float, y1: float, text: String, look: Array, shine := 1.0) -> void: # a board on posts, read from both sides
	_sign(a, b, y0, y1, text, look, 0.12, shine)
	_sign(b, a, y0, y1, text, look, 0.12, shine)

func _name(from: Array) -> String: # each name once before any comes again
	if _hats.get(from, []).is_empty():
		_hats[from] = from.duplicate()
	var hat: Array = _hats[from]
	return hat.pop_at(_rng.randi() % hat.size())

# ---------------- Plots ----------------
# Cuts the edge of a block into plots: one at each corner, `deep` m along both streets, and between them pieces `wide.x` to
# `wide.y` m wide. make: gets the outline and how many of its sides face a street. free: m of the north side to leave out.
func _plots(b: Plan.Block, deep: float, wide: Vector2, make: Callable, free := 0.0) -> void:
	var c := corners(b.lot())
	for k in 4:
		var d: Vector2 = DIRS[k]
		var came: Vector2 = DIRS[(k + 3) % 4]
		var cut := -_cut(b, k)
		make.call(PackedVector2Array([c[k] - came * deep, c[k] - came * cut, c[k] + d * cut, c[k] + d * deep, c[k] + (d - came) * deep]), 3)
		_row(c[k] + d * (deep + (free if k == 0 else 0.0)), c[(k + 1) % 4] - d * deep, deep, wide, make)

func _row(a: Vector2, b: Vector2, deep: float, wide: Vector2, make: Callable) -> void:
	var d := (b - a).normalized()
	var in_ := -d.orthogonal() * deep
	var left := a.distance_to(b)
	while left > 0.1:
		var w := _rng.randf_range(wide.x, wide.y)
		if left - w < wide.x:
			w = left if left < wide.y * 1.2 else left * 0.5
		make.call(PackedVector2Array([a, a + d * w, a + d * w + in_, a + in_]), 1)
		a += d * w
		left -= w

func _solid(p: PackedVector2Array, high := 12.0) -> void:
	hull(_walls, p, -1.0, p, high)

func _cut(b: Plan.Block, k: int) -> float: # of the lot's corner; negative: straight, see Plan.round_rect()
	return b.cut[k] + b.walk[k] * 0.586 if b.cut[k] < 0.0 else (-6.0 if b.kind == "T" else -2.4)

func _lot(b: Plan.Block, inset := 0.0) -> PackedVector2Array: # all of a block inside the footpaths
	return Plan.round_rect(b.lot().grow(-inset), [0, 1, 2, 3].map(func(k: int) -> float: return _cut(b, k)))

# The walls and the roof of a house; foot: what its ground floor is like, -1: none. Returns the height of the roof.
func _shell(p: PackedVector2Array, fronts: int, foot: int, floors: int, kind := ROOMS, bay := 3.2, open := 0.55, parapet := 0.9) -> float:
	var y1 := Plan.KERB + (SHOP_H if foot >= 0 else 0.0)
	var y2 := y1 + floors * (FL_GLASS if kind == GLASS else FL)
	for k in p.size():
		var a := p[k]
		var b := p[(k + 1) % p.size()]
		if k < fronts:
			if foot >= 0:
				_face(a, b, Plan.KERB, y1, foot, 3.8)
			_face(a, b, y1, y2, kind, bay, open)
			_face(a, b, y2, y2 + parapet)
		elif k == fronts + 1 and fronts == 1: # the back
			_face(a, b, Plan.KERB, y2, ROOMS, 4.6, 0.3)
			_face(a, b, y2, y2 + parapet)
		else:
			_face(a, b, Plan.KERB, y2 + parapet)
	_lid(p, y2)
	return y2

func _on_roof(p: PackedVector2Array, y: float) -> void: # the room over the stairs, a water tank
	var m := Vector2.ZERO
	for q in p:
		m += q / p.size()
	var r := corners(Rect2(m - Vector2(1.7, 1.7), Vector2(3.4, 3.4)))
	_walls_of(r, y, y + 2.6)
	_lid(r, y + 2.6)
	if _rng.randf() < 0.7:
		var g := geo("Detail", m)
		var q := m + Vector2(_rng.randf_range(-1, 1), 0.0)
		g.paint(_pick([Color(0.12, 0.22, 0.46), Color(0.13, 0.13, 0.14), Color(0.72, 0.72, 0.68), Color(0.12, 0.34, 0.22)]))
		g.lathe(q, [Vector2(0.65, y + 2.6), Vector2(0.65, y + 3.9), Vector2(0.0, y + 4.2)], 7)

func _balcony(a: Vector2, b: Vector2, y: float, c: Color, deep := 1.1) -> void: # y: its floor
	_beam(a, b, deep, y - 0.16, y + 0.80, c)
	_beam(a, b, deep + 0.06, y + 0.80, y + 0.92, TRIM)

func _cooler(q: Vector2, out: Vector2, y: float) -> void: # the outdoor half of an air conditioner
	var d := Vector2(-out.y, out.x)
	_beam(q - d * 0.42, q + d * 0.42, 0.40, y, y + 0.6, Color(0.74, 0.74, 0.70))
	var g := geo("Detail", q)
	g.paint(IRON)
	g.disc(up(q + out * 0.415 + d * 0.12, y + 0.3), 0.23, up(out), 6)

func _awning(a: Vector2, b: Vector2, y: float, c: Color) -> void:
	var g := geo("Detail", (a + b) * 0.5)
	var out := (b - a).normalized().orthogonal()
	var lo := y - 0.5
	for e: Array in [[c, Vector3.UP], [c * 0.6, Vector3.DOWN]]:
		g.paint(e[0])
		g.quad(up(a + out * 1.35, lo), up(b + out * 1.35, lo), up(b + out * 0.05, y), up(a + out * 0.05, y), up(out * 0.3) + e[1])
	g.paint(c * 0.85)
	for s: float in [1.0, -1.0]:
		g.quad(up(a + out * 1.35, lo - 0.2), up(b + out * 1.35, lo - 0.2), up(b + out * 1.35, lo), up(a + out * 1.35, lo), up(out * s))

# ---------------- Yards ----------------
func _fence(a: Vector2, b: Vector2, high: float) -> void: # a garden wall
	var g := geo("Front", (a + b) * 0.5)
	var in_ := -(b - a).normalized().orthogonal() * 0.25
	var y := Plan.KERB + high
	_face(a, b, Plan.KERB, y)
	_face(b + in_, a + in_, Plan.KERB, y)
	_beam(a, b, 0.07, y - 0.08, y + 0.04, TRIM)
	g.paint(TRIM)
	g.tag = Vector2(0, _no)
	g.quad(up(a, y + 0.04), up(b, y + 0.04), up(b + in_, y + 0.04), up(a + in_, y + 0.04), Vector3.UP)

func _gate(a: Vector2, b: Vector2, high: float, c: Color) -> void:
	var was := _c
	_c = c
	_face(a, b, Plan.KERB + 0.1, Plan.KERB + high, SHEET)
	_c = was
	var g := geo("Front", (a + b) * 0.5)
	g.tag = Vector2(0, _no)
	for q: Vector2 in [a, b]:
		g.paint(_c * 1.05)
		g.box(Rect2(q - Vector2(0.3, 0.3), Vector2(0.6, 0.6)), Plan.KERB, Plan.KERB + high + 0.4)

# A wall round a whole block with a gate in the middle of some sides: 0 north, 1 east, 2 south, 3 west.
func _yard(b: Plan.Block, high: float, gates: Array, c: Color, wide := 7.0) -> void:
	var p := _lot(b)
	for k in p.size():
		var a := p[k]
		var e := p[(k + 1) % p.size()]
		if k % 2 == 1 and (k - 1) / 2 in gates:
			var half := (e - a).normalized() * wide * 0.5
			var m := (a + e) * 0.5
			_fence(a, m - half, high)
			_gate(m - half, m + half, high, c)
			_fence(m + half, e, high)
		else:
			_fence(a, e, high)
	_solid(p)

func _lawn(p: PackedVector2Array) -> void:
	geo("Grass", p[0]).poly(p, Plan.KERB + 0.03)

func _asphalt(p: PackedVector2Array) -> void:
	var g := geo("Lot", p[0])
	g.tag = Vector2.ZERO # no lanes painted on it
	g.poly(p, Plan.KERB + 0.03)

func _hedge(a: Vector2, b: Vector2, high := 1.0) -> void: # 0.9 m thick
	var g := geo("Detail", (a + b) * 0.5)
	var in_ := -(b - a).normalized().orthogonal() * 0.9
	var c := HEDGE * _rng.randf_range(0.9, 1.1)
	g.paint(c, 0.5)
	g.band([a, b, b + in_, a + in_], Plan.KERB, [a, b, b + in_, a + in_], Plan.KERB + high)
	g.paint(c * 1.2)
	g.poly([a, b, b + in_, a + in_], Plan.KERB + high)

func _bench(q: Vector2, face: Vector2) -> void:
	var g := geo("Detail", q)
	var d := face.orthogonal() * 0.85
	g.paint(Color(0.45, 0.29, 0.16))
	g.prism([q - d + face * 0.45, q + d + face * 0.45, q + d, q - d], Plan.KERB + 0.38, Plan.KERB + 0.46)
	g.prism([q - d, q + d, q + d - face * 0.08, q - d - face * 0.08], Plan.KERB + 0.55, Plan.KERB + 0.92)
	g.paint(IRON)
	for s: float in [-0.8, 0.8]:
		g.prism([q + d * s + face * 0.4 - d * 0.05, q + d * s + face * 0.4 + d * 0.05, q + d * s + d * 0.05 - face * 0.05, q + d * s - d * 0.05 - face * 0.05], Plan.KERB, Plan.KERB + 0.4)

func _tree(q: Vector2, size := 1.0, kind := "tree") -> void: # behind a wall: no car gets there
	_props.put(kind, q, Vector2.from_angle(_rng.randf() * TAU), Plan.KERB, false, size * _rng.randf_range(0.85, 1.15))

func _bush(q: Vector2, r: float) -> void:
	geo("Detail", q).blob(up(q, Plan.KERB + r * 0.6), r, 0.85, GREENS[0], GREENS[1], _rng, 6, 3)

func _parked(kind: String, q: Vector2, d: Vector2, paint: Color) -> void: # ...nor here
	_yards.get_or_add([kind, Vector2i((q / 75.0).floor())], []).append([Transform3D(Basis(Vector3(d.y, 0, -d.x), Vector3.UP, up(d)), up(q, Plan.KERB)), Cars.state(paint)])

func _draw_parked() -> void: # the whole model near by, a simple one farther away
	var models := {}
	for key: Array in _yards:
		var kind: String = key[0]
		if not models.has(kind):
			var mesh := Cars.model(kind)
			var paint := Cars.material(kind, mesh)
			light.shine_on(paint)
			_mats.append(paint)
			models[kind] = [mesh, Cars.simple(kind, Traffic.TOWN[kind].size, Traffic.TOWN[kind].lamps), paint]
		for k in 2:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = models[kind][k]
			mm.instance_count = _yards[key].size()
			for i in mm.instance_count:
				mm.set_instance_transform(i, _yards[key][i][0])
				mm.set_instance_custom_data(i, _yards[key][i][1])
			Gfx.rest()
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = models[kind][2]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_begin = [0.0, 115.0][k]
			mi.visibility_range_end = [115.0, 380.0][k]
			add_child(mi)

func _posts(at: Array, r: float, y0: float, y1: float, c: Color) -> void:
	for q: Vector2 in at:
		var g := geo("Front", q)
		g.paint(c)
		g.tag = Vector2(0, _no)
		g.box(Rect2(q - Vector2(r, r), Vector2(r, r) * 2.0), y0, y1)

func _slab(p: PackedVector2Array, y0: float, y1: float, c: Color) -> void: # a flat roof on posts, seen from below too
	var g := geo("Front", p[0])
	g.paint(c)
	g.tag = Vector2(0, _no)
	g.prism(p, y0, y1)
	g.paint(c * 0.6)
	g.quad(up(p[0], y0), up(p[1], y0), up(p[2], y0), up(p[3], y0), Vector3.DOWN)

