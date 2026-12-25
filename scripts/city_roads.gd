extends "res://scripts/city_kit.gd"
# The streets of the city: asphalt with its paint, kerbs and footpaths, hedges, the canal, the flyover and the chowk with
# the clock tower. The car stands on one flat slab; footpaths are low blocks that its wheels can climb.

const KIND := {"S": 1, "A": 2, "K": 3, "F": 4, "L": 5} # for the shader
const STONE := Color(0.60, 0.56, 0.49)
const SPAN := 41.0        # the flyover is open underneath this far to each side of the crossing below it

# Paint on the asphalt, worked out per pixel: thin lines fade with distance instead of flickering, and lie in the surface.
# UV: m right of the centreline, m from the start. UV2.x: length. UV2.y: kind + 10 * what is at the start + 100 * at the end
# (0 street runs on, 1 lights, 2 give way, 3 chowk, 4 to 6 lights without going straight on, left, right).
const PAINT := """
const vec4 LINES[7] = { vec4(0.0), vec4(1.05, 4.5, 0.0, 7.65), vec4(1.65, 5.2, 8.8, 12.6), vec4(9.3, 12.85, 0.0, 16.6), vec4(9.4, 0.0, 0.0, 12.6), vec4(0.0, 0.0, 0.0, 3.95), vec4(0.14, 5.2, 0.0, 8.3) };
float bar(float d, float w, float px) { return clamp((w - abs(d)) / px + 0.5, 0.0, 1.0) * min(1.0, 2.0 * w / px); }
float dash(float y, float on, float every, float px) {
	float f = mod(y, every);
	return mix(clamp(min(f, on - f) / px + 0.5, 0.0, 1.0), on / every, smoothstep(0.2, 0.8, px / every));
}
float arrow(vec2 q, bool ahead, float side, float px) { // q: m right of the lane's middle, m back from the tip
	float a = max(ahead ? min(0.27 * q.y - abs(q.x), 1.5 - q.y) : -1.0, min(0.09 - abs(q.x), min(5.0 - q.y, q.y - (ahead ? 1.4 : 2.3))));
	if (side != 0.0) {
		float s = q.x * side;
		a = max(a, min(0.09 - abs(q.y - 2.4), min(s, 0.6 - s)));
		a = max(a, min(0.45 * (1.0 - (s - 0.5) / 0.6) - abs(q.y - 2.4), s - 0.5));
	}
	return clamp(a / px + 0.5, 0.0, 1.0);
}
vec4 marks(vec2 p, vec2 info, vec2 px) {
	int code = int(info.y + 0.5);
	int kind = code % 10;
	vec3 white = vec3(0.78, 0.78, 0.73);
	vec3 yellow = vec3(0.78, 0.53, 0.07);
	float e = max(px.x, px.y);
	if (kind == 0) { return vec4(0.0); }
	if (kind == 7) { // big crossing: yellow hatching, keep it clear
		vec2 h = vec2(info.x, float(code / 10)) - 2.0 - abs(p);
		float in_ = min(h.x, h.y);
		vec2 g = (mod(vec2(p.x + p.y, p.x - p.y) + 1.5, 3.0) - 1.5) * 0.707;
		return vec4(yellow, max(bar(in_, 0.09, e), step(0.0, in_) * max(bar(g.x, 0.07, e), bar(g.y, 0.07, e))) * 0.8);
	}
	if (kind == 8) { // chowk: a line round the island and one between the lanes
		float r = length(p);
		return vec4(white, max(bar(r - 14.7, 0.08, e), bar(r - 20.2, 0.07, e) * dash(atan(p.y, p.x) * 20.2, 2.4, 6.0445, e)));
	}
	float x = abs(p.x);
	bool end = p.y > info.x * 0.5;
	float d = end ? info.x - p.y : p.y; // m to the nearer crossing
	int meets = end ? code / 100 : (code / 10) % 10;
	bool mine = (end ? p.x : -p.x) > 0.0; // the half that drives towards it
	bool lit = meets == 1 || meets > 3;
	vec4 l = LINES[kind];
	float a = 0.0;
	if (meets == 0 || d > 6.8) {
		float solid = lit && mine && d < 26.0 ? 1.0 : dash(p.y, 3.0, 9.0, px.y);
		if (kind == 5) { // bazaar lane: dashes in the middle, bays for parked cars
			a = max(bar(p.x, 0.06, px.x) * dash(p.y, 2.0, 6.0, px.y), step(12.0, d) * max(bar(x - l.w, 0.05, px.x), step(l.w, x) * bar(mod(d - 12.0, 5.6) - 2.8, 0.05, px.y)));
		} else {
			a = max(bar(x - l.x, 0.07, px.x), bar(x - l.w, 0.07, px.x));
			a = max(a, max(bar(x - l.y, 0.06, px.x) * step(0.1, l.y), bar(x - l.z, 0.06, px.x) * step(0.1, l.z)) * solid);
		}
	}
	if (meets == 3) {
		a = max(a, (mine ? 1.0 : 0.0) * bar(d - 0.6, 0.25, px.y) * dash(p.x, 0.6, 1.0, px.x));
	} else if (meets > 0) {
		a = max(a, bar(d - 4.0, 1.5, px.y) * dash(p.x + 0.25, 0.5, 1.0, px.x)); // zebra
		if (mine && x > l.x && (kind == 5 || x < l.w)) {
			a = max(a, bar(d - 6.75, 0.25, px.y) * (lit ? 1.0 : dash(p.x, 0.6, 1.0, px.x)));
		}
		if (lit && mine && d > 9.0 && d < 15.0) {
			float in_ = l.x;
			for (int k = 1; k < 4; k++) {
				float to = k == 3 ? l.w : (k == 1 ? l.y : l.z);
				if (to > 0.0) {
					bool first = in_ == l.x;
					bool last = to == l.w;
					float side = last && meets != 6 ? 1.0 : (first && meets != 5 ? -1.0 : 0.0);
					a = max(a, arrow(vec2(x - (in_ + to) * 0.5, d - 9.5), meets != 4, side, e));
					in_ = to;
				}
			}
		}
	}
	return vec4(white, a);
}
"""
const LOW_ROAD := """
shader_type spatial;
uniform vec3 base : source_color = vec3(0.07);
uniform float rough_lo = 0.7;
uniform float rough_hi = 0.95;
void vertex() {
}
void fragment() {
	vec4 m = marks(UV, UV2, fwidth(UV));
	ALBEDO = mix(base, m.rgb, m.a);
	ROUGHNESS = rough_hi;
}
"""
# For ground that lies on other ground: from far away the depth buffer cannot tell the two apart, so it rises a little there.
const LIFT := """
uniform float lift = 0.0;
void vertex() {
	vec3 away = CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += dot(away, away) * lift;
"""
const PAVING := """
shader_type spatial;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
uniform float fine = 1.0;
varying vec2 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz; }
void fragment() { // slabs of 60 cm in a running bond
	vec2 q = wp / 0.6;
	q.x += 0.5 * mod(floor(q.y), 2.0);
	vec2 id = floor(q);
	vec2 f = abs(fract(q) - 0.5);
	float px = max(fwidth(q.x), fwidth(q.y));
	float near = 1.0 - smoothstep(0.25, 0.7, px);
	float k = fract(sin(dot(id, vec2(12.9898, 78.233))) * 43758.5453);
	vec3 col = pow(COLOR.rgb, vec3(2.2)) * mix(1.0, 0.88 + 0.2 * k, near);
	col *= 1.0 - 0.3 * near * smoothstep(0.47 - px, 0.47 + px, max(f.x, f.y));
	if (fine > 0.5) { col *= 0.82 + 0.36 * texture(detail, wp * 0.021).r; }
	ALBEDO = col;
	ROUGHNESS = 0.92;
}
"""

var mats := {} # see commit()
var _road: ShaderMaterial
var _rails: StaticBody3D
var _columns: StaticBody3D

func build(main: Node, asphalt: Material) -> void:
	_main = main
	_high = Gfx.high()
	_road = _road_material(asphalt)
	_rails = body("StreetWalls", &"rail")
	_columns = body("Columns", &"solid")
	_slab()
	_asphalt()
	_kerbs()
	for s in Plan.streets():
		match s.kind:
			"S": _hedge(s)
			"A": _planted(s)
			"K": _canal(s)
	_flyover()
	_chowk()
	var stripes := Image.create(2, 1, false, Image.FORMAT_RGB8)
	stripes.set_pixel(0, 0, Color(0.85, 0.68, 0.10))
	stripes.set_pixel(1, 0, Color(0.08, 0.08, 0.08))
	stripes.generate_mipmaps()
	var kerb := painted()
	kerb.set_shader_parameter("stripes", ImageTexture.create_from_image(stripes))
	mats = {"Road": [_road, 0.0, false], "Lot": [_over(_road.duplicate()), 0.0, false], "Paving": [_paving_material(), 0.0, false], "Kerb": [kerb, 520.0, false],
		"Detail": [painted(), 900.0, true], "Grass": [_grass(), 0.0, false], "Water": [Gfx._water_mat() if _high else plain(Color(0.06, 0.20, 0.24), 0.1), 700.0, false]}
	commit(mats)

func _road_material(asphalt: Material) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	if asphalt is ShaderMaterial: # the valley road's own look, with the paint on top
		m.shader.code = asphalt.shader.code.replace("void fragment() {", PAINT + "void fragment() {").replace("\tALBEDO = col;",
			"\tvec4 mk = marks(UV, UV2, fwidth(UV));\n\tcol = mix(col, mk.rgb * mix(0.72, 1.05, d.r), mk.a * mix(0.62, 1.0, smoothstep(0.3, 0.55, d.g)));\n\tALBEDO = col;")
		for u: Dictionary in asphalt.shader.get_shader_uniform_list():
			m.set_shader_parameter(u.name, asphalt.get_shader_parameter(u.name))
	else:
		m.shader.code = LOW_ROAD.replace("void fragment() {", PAINT + "void fragment() {")
		m.set_shader_parameter("base", (asphalt as BaseMaterial3D).albedo_color)
	m.shader.code = m.shader.code.replace("void vertex() {", LIFT)
	return m

func _over(m: ShaderMaterial) -> ShaderMaterial: # lies on the ground; without marks (UV2) the shader of the road does for all of it
	m.shader = _road.shader
	m.set_shader_parameter("lift", 1.2e-6)
	return m

func _paving_material() -> Material:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = PAVING
	m.set_shader_parameter("detail", Gfx._detail)
	m.set_shader_parameter("fine", 1.0 if _high else 0.0)
	return m

func _grass() -> Material:
	if _high:
		return _over(Gfx._surface_mat(Color(0.13, 0.25, 0.07), 0.12, 0.3, 0.2, 0.0, 0.85, 1.0, 0.3, false))
	var m := _over(_road.duplicate())
	m.set_shader_parameter("base", Color(0.13, 0.25, 0.07))
	return m

# ---------------- Ground ----------------
static func area() -> Rect2: # inside the house fronts of the outermost streets
	var a := Vector2(Plan.COLS[0], Plan.ROWS[0])
	return Rect2(a, Vector2(Plan.COLS[-1], Plan.ROWS[-1]) - a).grow(Plan.KINDS.S.half + Plan.KINDS.S.walk)

# One slab carries the whole city: a single flat box has no joints to snag the car.
func _slab() -> void:
	var r := area()
	hull(body("RoadCity"), corners(r), -2.0, corners(r), 0.0)

func _asphalt() -> void:
	for s in Plan.streets():
		var h: float = s.spec.half
		var g := geo("Road", s.at(s.length * 0.5, 0))
		g.tag = Vector2(s.length, KIND[s.kind] + 10 * _meets(s, s.a) + 100 * _meets(s, s.b))
		if s.kind in ["K", "F"]:
			_strip(g, s, 0, s.length, -h, -s.spec.mid)
			_strip(g, s, 0, s.length, s.spec.mid, h)
			if s.kind == "K": # in front of the canal's ends
				_strip(g, s, 0, Plan.NOSE, -s.spec.mid, s.spec.mid)
				_strip(g, s, s.length - Plan.NOSE, s.length, -s.spec.mid, s.spec.mid)
		else:
			_strip(g, s, 0, s.length, -h, h)
	for j in Plan.ROWS.size():
		for i in Plan.COLS.size():
			var c := Vector2i(i, j)
			var at := Plan.node(c)
			var b := Plan.box(c)
			var g := geo("Road", at)
			if c == Plan.CHOWK:
				var p := PackedVector2Array()
				var e := b.x + Plan.half("A")
				for k in 4:
					for q: Vector2 in [Vector2(-Plan.half("A"), -b.y), Vector2(Plan.half("A"), -b.y)]:
						p.append(q.rotated(k * PI * 0.5))
				g.tag = Vector2(e, 8)
				for k in range(1, p.size() - 1):
					g.quad(up(at + p[0]), up(at + p[k]), up(at + p[k + 1]), up(at + p[k + 1]), Vector3.UP, p[0], p[k], p[k + 1], p[k + 1])
				continue
			g.tag = Vector2(b.x, 7 + 10 * int(b.y)) if Plan.lights(c) and b.x * b.y > 100.0 else Vector2.ZERO
			g.quad(up(at - b), up(at + Vector2(b.x, -b.y)), up(at + b), up(at + Vector2(-b.x, b.y)), Vector3.UP, -b, Vector2(b.x, -b.y), b, Vector2(-b.x, b.y))
	for b in Plan.blocks(): # the corners rounded off the blocks
		var line := Plan.outline(b)
		var k := 0
		for c in 4:
			var tip: Vector2 = corners(b.rect)[c]
			if b.cut[c] < 0.0:
				k += 2
				continue
			var g := geo("Road", tip)
			g.tag = Vector2.ZERO
			for e in 5:
				g.quad(up(tip), up(line[k + e]), up(line[k + e + 1]), up(line[k + e + 1]), Vector3.UP)
			k += 6
	var gate := Plan.node(Plan.GATE)
	var half: float = Plan.KINDS.S.half + 3.0
	var g := geo("Road", gate)
	g.tag = Vector2.ZERO
	g.flat(Rect2(gate.x - half, gate.y + Plan.KINDS.S.half, half * 2.0, area().end.y - gate.y - Plan.KINDS.S.half), 0.0)
	var top := area().position.y
	g = geo("Road", Plan.node(Plan.NORTH))
	g.tag = Vector2.ZERO
	g.flat(Rect2(Plan.node(Plan.NORTH).x - half, top, half * 2.0, Plan.ROWS[0] - Plan.KINDS.S.half - top), 0.0)

func _strip(g: Geo, s: Plan.Street, u0: float, u1: float, v0: float, v1: float) -> void:
	g.quad(up(s.at(u0, v0)), up(s.at(u0, v1)), up(s.at(u1, v1)), up(s.at(u1, v0)), Vector3.UP, Vector2(v0, u0), Vector2(v1, u0), Vector2(v1, u1), Vector2(v0, u1))

func _meets(s: Plan.Street, c: Vector2i) -> int:
	if c == Plan.CHOWK:
		return 3
	if not Plan.lights(c):
		return 2 if s.kind == "L" and Plan.arms(c).count(".") < 2 else 0
	var k := Plan.arms(c)
	var from := 0 # the arm this street is: north, east, south, west
	if s.dir.x > 0.0:
		from = 1 if c == s.a else 3
	else:
		from = 2 if c == s.a else 0
	if c == Plan.GATE:
		k[2] = "S" # the highway
	return 4 if k[(from + 2) % 4] == "." else (5 if k[(from + 1) % 4] == "." else (6 if k[(from + 3) % 4] == "." else 1))

# ---------------- Kerbs and footpaths ----------------
func _kerbs() -> void:
	var curb := body("CurbBlocks")
	for b in Plan.blocks():
		_path(curb, func(inset: float) -> PackedVector2Array: return Plan.outline(b, inset))
	# Outside the last streets: a footpath and the ground of one row of houses, open at the two gates.
	var a := area().grow(-Plan.KINDS.S.walk)
	var out: float = Plan.KINDS.S.walk + 17.0
	var gate := Plan.node(Plan.GATE).x
	var north := Plan.node(Plan.NORTH).x
	for r: Rect2 in [Rect2(a.position.x - out, a.position.y - out, north - 11.0 - a.position.x + out, out), Rect2(north + 11.0, a.position.y - out, a.end.x + out - north - 11.0, out),
			Rect2(a.position.x - out, a.position.y - 1.0, out, a.size.y + 2.0), Rect2(a.end.x, a.position.y - 1.0, out, a.size.y + 2.0),
			Rect2(a.position.x - out, a.end.y, gate - 11.0 - a.position.x + out, out), Rect2(gate + 11.0, a.end.y, a.end.x + out - gate - 11.0, out)]:
		_path(curb, func(inset: float) -> PackedVector2Array: return Plan.round_rect(r.grow(-inset), [0.5, 0.5, 0.5, 0.5]))

# outline: distance in from the edge -> outline there
func _path(curb: StaticBody3D, outline: Callable) -> void:
	var edge: PackedVector2Array = outline.call(0.0)
	var lip: PackedVector2Array = outline.call(0.07)
	var in_: PackedVector2Array = outline.call(0.4)
	hull(curb, edge, -1.0, edge, Plan.KERB) # upright sides: a wheel that rolls along a sloped edge takes the slope for the ground and tips the car
	var mid := (edge[0] + edge[edge.size() / 2]) * 0.5
	var g := geo("Paving", mid)
	g.paint(Color(0.66, 0.61, 0.53))
	g.poly(in_, Plan.KERB)
	var run := 0.0
	for k in edge.size():
		var j := (k + 1) % edge.size()
		var l := edge[k].distance_to(edge[j])
		var parts := maxi(1, roundi(l / 50.0)) # so that each piece belongs to the right part of town
		for e in parts:
			var t := float(e) / parts
			var t1 := float(e + 1) / parts
			var kg := geo("Kerb", edge[k].lerp(edge[j], t))
			var u := Vector2((run + l * t) / 3.0, 0)
			var w := Vector2((run + l * t1) / 3.0, 0)
			var out := up((edge[k] + edge[j]) * 0.5 - mid, 0.5)
			kg.quad(up(edge[k].lerp(edge[j], t), -0.05), up(edge[k].lerp(edge[j], t1), -0.05), up(lip[k].lerp(lip[j], t1), Plan.KERB), up(lip[k].lerp(lip[j], t), Plan.KERB), out, u, w, w, u)
			kg.quad(up(lip[k].lerp(lip[j], t), Plan.KERB), up(lip[k].lerp(lip[j], t1), Plan.KERB), up(in_[k].lerp(in_[j], t1), Plan.KERB), up(in_[k].lerp(in_[j], t), Plan.KERB), Vector3.UP, u, w, w, u)
		run += l

# ---------------- What stands in the middle ----------------
# A long island with pointed ends, so a clumsy car is turned aside instead of stopped. In street coordinates.
func _spindle(s: Plan.Street, u0: float, u1: float, half: float) -> PackedVector2Array:
	var t := half * 2.5
	return [s.at(u0, 0), s.at(u0 + t, half), s.at(u1 - t, half), s.at(u1, 0), s.at(u1 - t, -half), s.at(u0 + t, -half)]

func _island(s: Plan.Street, half: float) -> void:
	var p := _spindle(s, Plan.NOSE, s.length - Plan.NOSE, half)
	hull(_rails, p, -1.0, p, 3.0)
	var g := geo("Detail", s.at(s.length * 0.5, 0))
	g.paint(Color(0.62, 0.60, 0.55), 0.7)
	g.prism(p, 0.0, 0.22)

func _hedge(s: Plan.Street) -> void:
	var m: float = s.spec.mid
	_island(s, m)
	var g := geo("Detail", s.at(s.length * 0.5, 0))
	g.paint(HEDGE, 0.45)
	var foot := _spindle(s, Plan.NOSE + 0.8, s.length - Plan.NOSE - 0.8, m - 0.22)
	g.band(foot, 0.2, _spindle(s, Plan.NOSE + 1.0, s.length - Plan.NOSE - 1.0, m - 0.32), 0.88)
	g.paint(HEDGE * 1.15)
	g.poly(_spindle(s, Plan.NOSE + 1.0, s.length - Plan.NOSE - 1.0, m - 0.32), 0.88)

func _planted(s: Plan.Street) -> void: # hedges round a strip of grass with trees
	var m: float = s.spec.mid
	_island(s, m)
	var g := geo("Detail", s.at(s.length * 0.5, 0))
	var outer := _spindle(s, Plan.NOSE + 0.8, s.length - Plan.NOSE - 0.8, m - 0.15)
	var inner := _spindle(s, Plan.NOSE + 2.2, s.length - Plan.NOSE - 2.2, m - 0.6)
	g.paint(HEDGE, 0.45)
	g.band(outer, 0.2, outer, 0.75)
	g.band(inner, 0.2, inner, 0.75, true)
	g.paint(HEDGE * 1.15)
	g.band(outer, 0.75, inner, 0.7501)
	geo("Grass", s.at(s.length * 0.5, 0)).poly(inner, 0.26)

func _canal(s: Plan.Street) -> void:
	var m: float = s.spec.mid
	var a := Plan.NOSE
	var b := s.length - Plan.NOSE
	var at := func(u: float, v: float, y: float) -> Vector3: return up(s.at(u, v), y)
	var rim := func(d: float) -> PackedVector2Array: return [s.at(a + d, m - d), s.at(b - d, m - d), s.at(b - d, d - m), s.at(a + d, d - m)]
	var bevel := PackedVector2Array() # corners cut a little
	for e: Vector2 in [Vector2(a + 0.8, m), Vector2(b - 0.8, m), Vector2(b, m - 0.8), Vector2(b, 0.8 - m), Vector2(b - 0.8, -m), Vector2(a + 0.8, -m), Vector2(a, 0.8 - m), Vector2(a, m - 0.8)]:
		bevel.append(s.at(e.x, e.y))
	hull(_rails, bevel, -1.0, bevel, 3.0)
	var g := geo("Detail", s.at(s.length * 0.5, 0))
	g.paint(Color(0.62, 0.60, 0.55), 0.7)
	g.band(rim.call(0.0), 0.0, rim.call(0.0), 0.22)
	g.band(rim.call(0.0), 0.22, rim.call(0.12), 0.2201)
	# hedges beside the roads, a stone parapet with corner pillars where the bridges are
	for side: float in [-1.0, 1.0]:
		g.paint(HEDGE, 0.45)
		g.quad(at.call(a + 0.6, side * (m - 0.12), 0.2), at.call(b - 0.6, side * (m - 0.12), 0.2), at.call(b - 0.6, side * (m - 0.2), 0.9), at.call(a + 0.6, side * (m - 0.2), 0.9), up(s.at(0, side) - s.at(0, 0)))
		g.quad(at.call(a + 0.6, side * (m - 0.8), 0.2), at.call(b - 0.6, side * (m - 0.8), 0.2), at.call(b - 0.6, side * (m - 0.75), 0.9), at.call(a + 0.6, side * (m - 0.75), 0.9), up(s.at(0, -side) - s.at(0, 0)))
		g.paint(HEDGE * 1.15)
		g.quad(at.call(a + 0.6, side * (m - 0.2), 0.9), at.call(b - 0.6, side * (m - 0.2), 0.9), at.call(b - 0.6, side * (m - 0.75), 0.9), at.call(a + 0.6, side * (m - 0.75), 0.9), Vector3.UP)
		var gr := geo("Grass", s.at(s.length * 0.5, 0))
		gr.quad(at.call(a, side * m, 0.21), at.call(b, side * m, 0.21), at.call(b, side * 6.9, 0.21), at.call(a, side * 6.9, 0.21), Vector3.UP)
		g.paint(STONE * 0.8, 0.55)
		g.quad(at.call(a, side * 5.9, -1.4), at.call(b, side * 5.9, -1.4), at.call(b, side * 6.9, 0.21), at.call(a, side * 6.9, 0.21), up(s.at(0, -side) - s.at(0, 0), 1.0))
	for e: float in [a, b]:
		var way := 1.0 if e == a else -1.0
		var in_ := up(s.dir * way)
		g.paint(STONE * 0.7, 0.6)
		g.quad(at.call(e + 0.55 * way, -m, -1.4), at.call(e + 0.55 * way, m, -1.4), at.call(e + 0.55 * way, m, 0.25), at.call(e + 0.55 * way, -m, 0.25), in_)
		g.paint(Color(0.03, 0.05, 0.05))
		g.quad(at.call(e + 0.58 * way, -4.2, -1.4), at.call(e + 0.58 * way, 4.2, -1.4), at.call(e + 0.58 * way, 3.0, -0.35), at.call(e + 0.58 * way, -3.0, -0.35), in_) # the culvert
		g.paint(STONE, 0.75)
		g.prism([s.at(e + 0.05 * way, 1.0 - m), s.at(e + 0.05 * way, m - 1.0), s.at(e + 0.5 * way, m - 1.0), s.at(e + 0.5 * way, 1.0 - m)], 0.0, 0.95)
		g.paint(STONE * 1.15)
		g.prism([s.at(e - 0.03 * way, 1.0 - m), s.at(e - 0.03 * way, m - 1.0), s.at(e + 0.58 * way, m - 1.0), s.at(e + 0.58 * way, 1.0 - m)], 0.95, 1.06)
		for side: float in [-1.0, 1.0]:
			var p := s.at(e + 0.55 * way, side * (m - 0.55))
			g.paint(STONE, 0.75)
			g.box(Rect2(p - Vector2(0.5, 0.5), Vector2.ONE), 0.0, 1.45)
			g.paint(STONE * 1.15)
			g.box(Rect2(p - Vector2(0.6, 0.6), Vector2.ONE * 1.2), 1.45, 1.6)
	geo("Water", s.at(s.length * 0.5, 0)).quad(at.call(a, -6.1, -1.05), at.call(b, -6.1, -1.05), at.call(b, 6.1, -1.05), at.call(a, 6.1, -1.05), Vector3.UP)

# ---------------- Flyover ----------------
func _flyover() -> void:
	var x: Array = Plan.FLY_X
	var z := Plan.FLY_Z
	var half := Plan.FLY_HALF
	var west: Plan.Street
	var east: Plan.Street
	for s in Plan.streets():
		if s.kind == "F":
			if west == null:
				west = s
			east = s
	var x0 := west.from.x # from crossing to crossing it is painted as one street
	var x1 := east.from.x + east.length
	var tag := Vector2(x1 - x0, 6 + 10 * _meets(west, west.a) + 100 * _meets(east, east.b))
	var strip := func(g: Geo, a: float, b: float, ha: float, hb: float) -> void:
		g.quad(Vector3(a, ha, z - half - 0.4), Vector3(a, ha, z + half + 0.4), Vector3(b, hb, z + half + 0.4), Vector3(b, hb, z - half - 0.4), Vector3.UP,
			Vector2(-half - 0.4, a - x0), Vector2(half + 0.4, a - x0), Vector2(half + 0.4, b - x0), Vector2(-half - 0.4, b - x0))
	var level := geo("Road", Vector2(x0, z)) # street level: up to the ramps, and underneath
	level.tag = tag
	strip.call(level, x0, x[0], 0.0, 0.0)
	level = geo("Road", Vector2(x1, z))
	level.tag = tag
	strip.call(level, x[3], x1, 0.0, 0.0)
	level.tag = Vector2.ZERO
	var c: float = Plan.COLS[2]
	strip.call(level, c - SPAN, west.from.x + west.length, 0.0, 0.0)
	strip.call(level, east.from.x, c + SPAN, 0.0, 0.0)
	# The deck has its own solid surface: the slab below carries the street underneath.
	var deck := Geo.new()
	deck.tag = tag
	var a: float = x[0]
	while a < x[3] - 0.1:
		var b := minf(a + 4.0, x[3])
		var ha := Plan.deck(a)
		var hb := Plan.deck(b)
		strip.call(deck, a, b, ha, hb)
		var g := geo("Detail", Vector2(a, z))
		var open := a > c - SPAN - 0.1 and b < c + SPAN + 0.1
		for side: float in [-1.0, 1.0]:
			var at := func(q: float, v: float, y: float) -> Vector3: return Vector3(q, y, z + v * side)
			var out := Vector3(0, 0, side)
			if ha > 0.05: # parapet, with a steel rail on top
				g.paint(CONCRETE * 1.15, 0.8)
				g.quad(at.call(a, half, ha), at.call(b, half, hb), at.call(b, half + 0.08, hb + 0.75), at.call(a, half + 0.08, ha + 0.75), -out)
				g.paint(CONCRETE * 1.2)
				g.quad(at.call(a, half + 0.08, ha + 0.75), at.call(b, half + 0.08, hb + 0.75), at.call(b, half + 0.4, hb + 0.75), at.call(a, half + 0.4, ha + 0.75), Vector3.UP)
				g.paint(Color(0.10, 0.30, 0.20))
				g.quad(at.call(a, half + 0.2, ha + 0.95), at.call(b, half + 0.2, hb + 0.95), at.call(b, half + 0.2, hb + 1.05), at.call(a, half + 0.2, ha + 1.05), -out)
				g.quad(at.call(a, half + 0.2, ha + 0.95), at.call(b, half + 0.2, hb + 0.95), at.call(b, half + 0.2, hb + 1.05), at.call(a, half + 0.2, ha + 1.05), out)
				g.quad(at.call(a, half + 0.17, ha + 0.75), at.call(a + 0.12, half + 0.17, ha + 0.75), at.call(a + 0.12, half + 0.17, ha + 1.05), at.call(a, half + 0.17, ha + 1.05), -out)
				g.paint(CONCRETE, 0.62)
				if open:
					g.quad(at.call(a, half + 0.4, ha - 0.9), at.call(b, half + 0.4, hb - 0.9), at.call(b, half + 0.4, hb + 0.75), at.call(a, half + 0.4, ha + 0.75), out)
				else:
					g.quad(at.call(a, half + 0.4, 0.0), at.call(b, half + 0.4, 0.0), at.call(b, half + 0.4, hb + 0.75), at.call(a, half + 0.4, ha + 0.75), out)
					g.paint(CONCRETE * 0.72, 0.62)
					g.quad(at.call(a, half + 0.43, 0.0), at.call(a + 0.12, half + 0.43, 0.0), at.call(a + 0.12, half + 0.43, ha + 0.7), at.call(a, half + 0.43, ha + 0.7), out)
		if open:
			g.paint(CONCRETE * 0.7)
			g.quad(Vector3(a, ha - 0.9, z - half - 0.4), Vector3(a, ha - 0.9, z + half + 0.4), Vector3(b, hb - 0.9, z + half + 0.4), Vector3(b, hb - 0.9, z - half - 0.4), Vector3.DOWN)
		a = b
	var mi := MeshInstance3D.new()
	mi.name = "RoadFlyover"
	mi.mesh = deck.mesh()
	mi.material_override = _road
	add_child(mi)
	mi.create_trimesh_collision()
	(mi.get_child(0) as StaticBody3D).collision_layer |= LOOSE
	# Walls for the traffic beside and below; on the deck itself guard() holds the car. Pointed where the ramp begins.
	for side: float in [-1.0, 1.0]:
		for e: Array in [[x[0] + 8.0, c - SPAN], [x[3] - 8.0, c + SPAN]]:
			var way := signf(e[1] - e[0])
			var p := PackedVector2Array([Vector2(e[0], z + side * (half + 0.2)), Vector2(e[0] + 3.0 * way, z + side * half), Vector2(e[1], z + side * half), Vector2(e[1], z + side * (half + 0.4)), Vector2(e[0] + 3.0 * way, z + side * (half + 0.4))])
			hull(_rails, p, -1.0, p, 9.0)
	for e: float in [c - SPAN, c + SPAN]: # end faces of the ramps
		var g := geo("Detail", Vector2(e, z))
		var h := Plan.deck(e) - 0.9
		g.paint(CONCRETE, 0.62)
		g.quad(Vector3(e, 0, z - half - 0.4), Vector3(e, 0, z + half + 0.4), Vector3(e, h, z + half + 0.4), Vector3(e, h, z - half - 0.4), Vector3(signf(c - e), 0, 0))
		hull(_rails, [Vector2(e, z - half - 0.4), Vector2(e, z + half + 0.4), Vector2(e - signf(c - e) * 1.0, z + half + 0.4), Vector2(e - signf(c - e) * 1.0, z - half - 0.4)], -1.0,
			[Vector2(e, z - half - 0.4), Vector2(e, z + half + 0.4), Vector2(e - signf(c - e) * 1.0, z + half + 0.4), Vector2(e - signf(c - e) * 1.0, z - half - 0.4)], h)
	for px: float in [c - 26.0, c - 13.0, c + 13.0, c + 26.0]: # columns under a cross beam
		var g := geo("Detail", Vector2(px, z))
		var h := Plan.deck(px) - 0.9
		for v: float in [-5.0, 5.0]:
			var ring := circle(Vector2(px, z + v), 0.55, 10)
			g.paint(CONCRETE, 0.6)
			g.band(ring, 0.0, ring, h - 0.7)
			hull(_columns, ring, -1.0, ring, h)
		g.paint(CONCRETE * 0.95, 0.9)
		g.box(Rect2(px - 0.7, z - 7.6, 1.4, 15.2), h - 0.8, h)
		g.flat(Rect2(px - 0.7, z - 7.6, 1.4, 15.2), h - 0.8, Vector3.DOWN)

# ---------------- The chowk ----------------
func _chowk() -> void:
	var c := Plan.node(Plan.CHOWK)
	var lawn := body("Lawn")
	hull(lawn, circle(c, Plan.ISLAND, 32), -1.0, circle(c, Plan.ISLAND, 32), Plan.KERB)
	var k := geo("Kerb", c)
	var edge := circle(c, Plan.ISLAND, 32)
	var lip := circle(c, Plan.ISLAND - 0.08, 32)
	var in_ := circle(c, Plan.ISLAND - 0.45, 32)
	for i in 32:
		var j := (i + 1) % 32
		var u := Vector2(i * 0.92, 0)
		var w := Vector2((i + 1) * 0.92, 0)
		k.quad(up(edge[i]), up(edge[j]), up(lip[j], Plan.KERB), up(lip[i], Plan.KERB), up(edge[i] - c), u, w, w, u)
		k.quad(up(lip[i], Plan.KERB), up(lip[j], Plan.KERB), up(in_[j], Plan.KERB), up(in_[i], Plan.KERB), Vector3.UP, u, w, w, u)
	geo("Grass", c).poly(in_, Plan.KERB)
	var g := geo("Detail", c)
	for bed: Array in [[11.6, 10.2, Color(0.62, 0.13, 0.10)], [10.2, 9.0, Color(0.80, 0.58, 0.12)]]: # flower beds
		g.paint(bed[2], 0.5)
		g.band(circle(c, bed[0], 32), 0.2, circle(c, bed[0] - 0.15, 32), 0.48)
		g.paint(bed[2])
		g.band(circle(c, bed[0] - 0.15, 32), 0.48, circle(c, bed[1], 32), 0.4801)
	# basin of the fountain
	hull(_rails, circle(c, 8.0), -1.0, circle(c, 8.0), 4.0)
	g.paint(STONE, 0.7)
	g.band(circle(c, 8.0), 0.2, circle(c, 8.0), 0.95)
	g.band(circle(c, 7.5), 0.2, circle(c, 7.5), 0.95, true)
	g.paint(STONE * 1.15)
	g.band(circle(c, 8.0), 0.95, circle(c, 7.5), 0.9501)
	geo("Water", c).poly(circle(c, 7.55), 0.7)
	g.tag.x = 0.6 # floodlit, see commit()
	_clock_tower(g, c)
	g.tag.x = 0.0
	for i in 6:
		shine(c + Vector2.from_angle(TAU * i / 6.0) * 13.0, 15.0, Color(Light.LAMP, 0.6))

func _clock_tower(g: Geo, c: Vector2) -> void:
	var sq := func(r: float) -> PackedVector2Array: return corners(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0))
	var sand := Color(0.66, 0.42, 0.28) # brick, with light bands
	var light := Color(0.80, 0.73, 0.60)
	for s: Array in [[3.6, 0.2, 1.4, light, 0.7], [3.1, 1.4, 2.0, light, 1.0], [2.5, 2.0, 9.0, sand, 0.7], [2.75, 9.0, 9.6, light, 0.9], [2.3, 9.6, 16.5, sand, 0.9], [2.6, 16.5, 17.1, light, 0.9],
			[2.45, 17.1, 22.4, sand, 0.95], [2.9, 22.4, 23.2, light, 0.85], [1.9, 23.2, 25.6, sand, 0.9], [2.2, 25.6, 26.0, light, 0.9]]:
		g.paint(s[3], s[4])
		g.prism(sq.call(s[0]), s[1], s[2])
	for d: Vector2 in [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)]:
		var side := Vector2(-d.y, d.x)
		var at := func(x: float, y: float, off: float) -> Vector3: return up(c + d * off + side * x, y)
		for a: Array in [[2.52, 2.4, 6.6, 0.9], [2.32, 10.6, 14.6, 0.62]]: # tall windows with an arch
			for w: Array in [[0.16, light], [0.0, Color(0.09, 0.10, 0.12)]]:
				var r: float = a[3] + w[0]
				var o: float = a[0] + (0.0 if w[0] > 0.0 else 0.02)
				g.paint(w[1])
				g.quad(at.call(-r, a[1] - w[0], o), at.call(r, a[1] - w[0], o), at.call(r, a[2], o), at.call(-r, a[2], o), up(d))
				g.quad(at.call(-r, a[2], o), at.call(r, a[2], o), at.call(r * 0.55, a[2] + r * 0.85, o), at.call(-r * 0.55, a[2] + r * 0.85, o), up(d))
		# the clock: ten past ten
		for f: Array in [[1.75, 2.47, Color(0.16, 0.15, 0.14)], [1.55, 2.50, Color(0.90, 0.88, 0.80)]]:
			g.paint(f[2])
			for k in 16:
				var p: Vector2 = Vector2.from_angle(TAU * k / 16.0) * f[0]
				var q: Vector2 = Vector2.from_angle(TAU * (k + 1) / 16.0) * f[0]
				g.quad(at.call(0.0, 19.8, f[1]), at.call(p.x, 19.8 + p.y, f[1]), at.call(q.x, 19.8 + q.y, f[1]), at.call(q.x, 19.8 + q.y, f[1]), up(d))
		g.paint(Color(0.10, 0.10, 0.11))
		for h: Array in [[deg_to_rad(150.0), 0.85, 0.09], [deg_to_rad(30.0), 1.25, 0.06]] + range(12).map(func(k: int) -> Array: return [k * PI / 6.0, 1.45, 0.05]):
			var dir := Vector2.from_angle(h[0])
			var n: Vector2 = Vector2(-dir.y, dir.x) * h[2]
			var from: Vector2 = dir * (0.0 if h[1] < 1.4 else 1.25)
			var to: Vector2 = dir * h[1]
			g.quad(at.call(from.x - n.x, 19.8 + from.y - n.y, 2.53), at.call(from.x + n.x, 19.8 + from.y + n.y, 2.53), at.call(to.x + n.x, 19.8 + to.y + n.y, 2.53), at.call(to.x - n.x, 19.8 + to.y - n.y, 2.53), up(d))
	# dome with a finial, and a small one on each corner
	for dome: Array in [[c, 1.95, 26.0]] + [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)].map(func(q: Vector2) -> Array: return [c + q * 2.35, 0.5, 23.2]):
		g.paint(Color(0.14, 0.34, 0.30), 0.8)
		var last := circle(dome[0], dome[1], 12)
		var y: float = dome[2]
		for k in range(1, 6):
			var t := k * 0.2
			var ring := circle(dome[0], dome[1] * maxf(cos(t * PI * 0.5) * (1.0 + 0.18 * sin(t * PI)), 0.02), 12)
			g.band(last, y, ring, dome[2] + dome[1] * 1.35 * sin(t * PI * 0.5))
			y = dome[2] + dome[1] * 1.35 * sin(t * PI * 0.5)
			last = ring
		g.paint(Color(0.80, 0.62, 0.20))
		g.box(Rect2(dome[0] - Vector2.ONE * 0.06 * dome[1], Vector2.ONE * 0.12 * dome[1]), y - 0.1, y + 0.8 * dome[1])
