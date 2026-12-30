extends "res://scripts/roadside.gd"
# A road tunnel, for every tunnel of the world: the tube with its panels, kerbs, lamps and boards, and a stone portal at either
# end that is built into the hill. Only the look: the road in it, its rails and the hole in the ground belong to the road.

const WALL := Color(0.60, 0.57, 0.49)
const DADO := Color(0.05, 0.17, 0.19)
const ROOF := Color(0.33, 0.33, 0.34)
const LAMPS := 20.0 # m from lamp to lamp
const HIGH := 14.0  # m from the road to the top of a portal

const TILES := """
shader_type spatial;
render_mode ambient_light_disabled; // no daylight in here
void fragment() {
	ALBEDO = COLOR.rgb;
	float lamp = 0.5 - 0.5 * cos(UV.x / 20.0 * TAU); // UV.x: m from the first one (LAMPS), which begins in the dark between two
	EMISSION = COLOR.rgb * vec3(0.40, 0.31, 0.19) * mix(0.10, 0.75, lamp * lamp); // its own lamps, day and night
	ROUGHNESS = 0.55;
}
"""

var ground: Callable # Vector3 -> height of the land over it; the valley's if nobody says
var beyond := 0.0    # m of the tunnel past b, which somebody else builds
var _place: Callable
var _half: float
var _from := 0.0

# place(s, off, up) -> Vector3: s m along the road, off m to its left, up m above it. The tunnel runs from s = a to s = b, `half`
# is its half width, lanes: m from the middle to those of each direction. turf: the ground's material for the slope over a
# portal. ends: which of the two ends gets a portal and bars across the road before it (a, b).
func build(of: Node, place: Callable, a: float, b: float, half: float, name_: String, lanes: Array, turf: Material, ends := [true, true]) -> void:
	colours(of)
	_rng.seed = 31
	if not ground.is_valid():
		ground = func(p: Vector3) -> float: return main.valley.ground(p)
	_place = place
	_half = half
	_tube(a, b)
	_marks(a, b, lanes, ends)
	for s in range(200, int(b - a) - 100, 200): # how far it is to either end, on the wall
		for e: float in [-1.0, 1.0]:
			var at: Vector3 = place.call(a + s, e * (half - 0.12), 2.3)
			_words(_facing(at, place.call(a + s, 0.0, 2.3)), "<  %d m      %d m  >" % ([s, b - a + beyond - s] if e < 0.0 else [b - a + beyond - s, s]), Vector2(4.4, 0.8), Color(0.92, 0.95, 0.90), Color(0.02, 0.22, 0.11), 150.0)
	var long := "LENGTH  %d m" % (roundi((b - a + beyond) / 10.0) * 10)
	if ends[0]:
		_portal(_facing(place.call(a, 0.0, 0.0), place.call(a - 5.0, 0.0, 0.0)), name_, long, turf)
	if ends[1]:
		_portal(_facing(place.call(b, 0.0, 0.0), place.call(b + 5.0, 0.0, 0.0)), name_, long, turf)

func _st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

func _mesh(st: SurfaceTool, mat: Material, nm: String) -> MeshInstance3D:
	st.set_material(mat)
	var mi := _one(st.commit(), Transform3D.IDENTITY, 0.0)
	mi.name = nm
	mi.layers = 2 # main's sun does not light layer 2
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

# From s to e along the road, between two points of its cross-section [m to the left, m up]; `out`: the side it is seen from.
func _strip(st: SurfaceTool, s: float, e: float, p: Vector2, q: Vector2, out: Vector2, c: Color) -> void:
	var v: Array[Vector3] = [_place.call(s, p.x, p.y), _place.call(s, q.x, q.y), _place.call(e, q.x, q.y), _place.call(e, p.x, p.y)]
	var l: Vector3 = (_place.call(s, 1.0, 0.0) - _place.call(s, 0.0, 0.0)) * out.x + Vector3.UP * out.y
	st.set_color(c)
	st.set_normal(l.normalized())
	for i: int in ([0, 1, 2, 0, 2, 3] if (v[2] - v[0]).cross(v[1] - v[0]).dot(l) > 0.0 else [0, 2, 1, 0, 3, 2]):
		st.set_uv(Vector2((s if i < 2 else e) - _from, 0))
		st.add_vertex(v[i])

func _tube(a: float, b: float) -> void:
	_from = a
	var tube := _st()
	var lit := _st()
	var pools: Array[Transform3D] = []
	var fans: Array[Transform3D] = []
	var h := _half
	var n := roundi((b - a) / 10.0)
	for k in n:
		var s := lerpf(a, b, k / float(n))
		var e := lerpf(a, b, (k + 1.0) / n)
		var shade := 1.0 if k % 4 < 2 else 0.86 # panels: they show the speed
		for o: float in [-1.0, 1.0]:
			var inward := Vector2(-o, 0)
			_strip(tube, s, e, Vector2(o * h, 0.3), Vector2(o * h, 1.25), inward, DADO * shade)
			_strip(tube, s, e, Vector2(o * h, 1.25), Vector2(o * h, 1.38), inward, Color(0.62, 0.42, 0.04))
			_strip(tube, s, e, Vector2(o * h, 1.38), Vector2(o * h, 3.3), inward, WALL * shade)
			_strip(tube, s, e, Vector2(o * h, 3.3), Vector2(o * h, 4.8), inward, ROOF * 1.15)
			_strip(tube, s, e, Vector2(o * h, 4.8), Vector2(o * h * 0.7, 7.2), Vector2(-o * 0.55, -0.83), ROOF)
			_strip(tube, s, e, Vector2(o * h, 0.3), Vector2(o * (h - 0.6), 0.3), Vector2(0, 1), Color(0.40, 0.40, 0.39))
			_strip(tube, s, e, Vector2(o * (h - 0.6), 0.3), Vector2(o * (h - 0.6), -0.4), inward, Color(0.60, 0.42, 0.04) if k % 2 else Color(0.05, 0.05, 0.05))
			_strip(lit, s, s + 0.35, Vector2(o * (h - 0.03), 0.75), Vector2(o * (h - 0.03), 0.95), inward, Color(1.0, 0.42, 0.04)) # reflectors
			if k % 10 == 5: # a way out for people on foot
				_strip(tube, s, s + 1.4, Vector2(o * (h - 0.05), 0.3), Vector2(o * (h - 0.05), 2.5), inward, Color(0.02, 0.20, 0.09))
				_strip(lit, s + 0.1, s + 1.3, Vector2(o * (h - 0.06), 2.6), Vector2(o * (h - 0.06), 3.1), inward, Color(0.10, 0.75, 0.30))
		_strip(tube, s, e, Vector2(-h * 0.7, 7.2), Vector2(h * 0.7, 7.2), Vector2(0, -1), ROOF * 0.9)
	for k in int((b - a) / LAMPS + 0.5):
		var s := a + k * LAMPS
		for o: float in [-h * 0.44, h * 0.44]:
			_strip(lit, s + 6.0, minf(s + 14.0, b), Vector2(o - 0.25, 7.12), Vector2(o + 0.25, 7.12), Vector2(0, -1), Color(1.0, 0.90, 0.68))
			var at: Vector3 = _place.call(minf(s + 10.0, b), o, 0.07)
			pools.append(_facing(at, _place.call(minf(s + 10.0, b) + 3.0, o, 0.07)))
			if k % 5 == 2:
				fans.append(_facing(_place.call(s, o * 0.55, 6.6), _place.call(s + 3.0, o * 0.55, 6.6)))
	var tm := _shader("tunnel", TILES)
	_mesh(tube, tm, "Tunnel").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED # keeps the sun off the car
	var lm := StandardMaterial3D.new()
	lm.vertex_color_use_as_albedo = true
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mesh(lit, lm, "Tunnel lamps")
	var g := GradientTexture2D.new() # soft round light on the road, added to what is behind it
	g.gradient = Gradient.new()
	g.gradient.colors = PackedColorArray([Color(1.0, 0.76, 0.42), Color.BLACK])
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(0.5, 0.0)
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	gm.albedo_texture = g
	gm.albedo_color = Color(0.7, 0.7, 0.7)
	var pool := PlaneMesh.new()
	pool.size = Vector2(h * 0.9, 17)
	pool.material = gm
	_many(pool, pools, 0.0, [], false)
	_many(_baked([[_pole(0.42, 0.42, 3.4, 10), _at(0, 0, 0, Vector3(PI / 2, 0, 0)), Color(0.30, 0.31, 0.32)], [_pole(0.34, 0.34, 3.44, 10), _at(0, 0, 0, Vector3(PI / 2, 0, 0)), Color(0.02, 0.02, 0.02)], [_box(0.1, 0.6, 1.6), _at(0, 0.45, 0), ROOF]]), fans, 0.0, [], false)

# On the asphalt: bars across the lanes before each mouth, arrows inside.
func _marks(a: float, b: float, lanes: Array, ends: Array) -> void:
	var st := _st()
	var white := Color(0.55, 0.55, 0.55)
	var out: float = lanes[-1] + 1.7
	for k in 5:
		if ends[0]:
			_strip(st, a - 14.0 - k * 5.0, a - 13.5 - k * 5.0, Vector2(-1.2, 0.034), Vector2(-out, 0.034), Vector2(0, 1), white)
		if ends[1]:
			_strip(st, b + 13.5 + k * 5.0, b + 14.0 + k * 5.0, Vector2(1.2, 0.034), Vector2(out, 0.034), Vector2(0, 1), white)
	for s in range(40, int(b - a) - 20, 120):
		for lane: float in lanes:
			for way: float in [1.0, -1.0]:
				var x := -lane * way
				_strip(st, a + s, a + s + 2.6, Vector2(x - 0.08, 0.034), Vector2(x + 0.08, 0.034), Vector2(0, 1), white)
				var tip: Vector3 = _place.call(a + s + (4.0 if way > 0.0 else -1.4), x, 0.034)
				var foot := a + s + (2.6 if way > 0.0 else 0.0)
				var v: Array[Vector3] = [tip, _place.call(foot, x - 0.4 * way, 0.034), _place.call(foot, x + 0.4 * way, 0.034)]
				for p in v:
					st.add_vertex(p)
	st.set_material(null)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.8
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh(st, m, "Tunnel marks")

# t: the middle of the road in the mouth, +z out of the hill.
func _portal(t: Transform3D, name_: String, long: String, turf: Material) -> void:
	var h := _half
	var stone := Color(0.30, 0.28, 0.25)
	var pale := Color(0.44, 0.41, 0.36)
	var wide := h + 7.8
	var shape: Array[Vector2] = [Vector2(h, 0.0), Vector2(h, 4.8), Vector2(h * 0.7, 7.2), Vector2(-h * 0.7, 7.2), Vector2(-h, 4.8), Vector2(-h, 0.0)] # of the opening
	var parts := [[_box(h * 2.0, HIGH - 7.2, 1.2), _at(0, (HIGH + 7.2) * 0.5, -0.6), stone], [_box(wide * 2.0 + 2.8, 0.6, 2.2), _at(0, HIGH + 0.2, -0.3), pale]]
	for o: float in [-1.0, 1.0]:
		parts.append([_box(wide - h, HIGH + 2.0, 1.2), _at(o * (h + wide) * 0.5, HIGH * 0.5 - 1.0, -0.6), stone])
		for x: float in [h + 2.2, wide + 0.4]: # buttresses
			parts.append([_box(1.7, HIGH + 1.8, 2.6), _at(o * x, HIGH * 0.5 - 1.1, -0.2), stone * 1.12])
			parts.append([_box(2.1, 0.5, 3.0), _at(o * x, HIGH * 0.72, -0.2), pale])
		var turn := Basis(Vector3.UP, o * 0.62)
		for k in 4: # walls that hold the slope on both sides, lower and lower
			var tall: float = [10.4, 7.8, 5.2, 2.8][k]
			var at := Vector3(o * (wide + 1.0), 0, 0) + turn * Vector3(0, 0, 2.4 + k * 4.4)
			parts.append([_box(1.0, tall + 2.0, 4.5), Transform3D(turn, at + Vector3.UP * (tall * 0.5 - 1.0)), stone * (0.95 + 0.06 * (k % 2))])
			parts.append([_box(1.4, 0.35, 4.6), Transform3D(turn, at + Vector3.UP * tall), pale])
	for row in 14: # courses of cut stone
		for k in int(wide * 2.0 / 1.95) + 1:
			var x := -wide + 0.5 + k * 1.95 + 0.9 * (row % 2)
			var y := 0.5 + row
			if x > wide or absf(x) < h + 1.6 and y < 8.6 and absf(x) - 0.9 < lerpf(h, h * 0.7, clampf((y - 4.0) / 2.4, 0.0, 1.0)) + 0.9 or absf(x) < 9.4 and y > 8.2 and y < 12.8:
				continue
			parts.append([_box(1.86, 0.92, 0.14), _at(x, y, 0.03), stone * _rng.randf_range(0.72, 1.3)])
	for i in shape.size() - 1: # the ring of stones round the opening
		var a := shape[i]
		var b := shape[i + 1]
		var n := maxi(roundi(a.distance_to(b) / 1.15), 1)
		var up := (b - a).orthogonal().normalized() * -0.45
		if up.dot(a + b - Vector2(0, 4)) < 0.0:
			up = -up
		for k in n:
			var at := a.lerp(b, (k + 0.5) / n) + up
			parts.append([_box(a.distance_to(b) / n - 0.06, 0.95, 1.5), _at(at.x, at.y, -0.35, Vector3(0, 0, (b - a).angle())), pale * _rng.randf_range(0.82, 1.12)])
	parts.append([_box(1.5, 1.9, 1.9), _at(0, 7.9, -0.35), pale * 1.1])
	for k in range(-int(wide / 3.2), int(wide / 3.2) + 1):
		parts.append([_box(1.7, 0.8, 0.9), _at(k * 3.2, HIGH + 0.85, 0.2), pale * _rng.randf_range(0.85, 1.05)])
	var rough: ShaderMaterial = Gfx._surface_mat(Color.WHITE, 0.5, 0.35, 0.25, 0.0, 0.85, 1.0, 0.4, true)
	rough.set_shader_parameter("tint", 1.0)
	_one(_baked(parts, rough), t, 0.0).name = "Portal"
	_words(t * _at(0, 11.4, 0.45), name_, Vector2(17.0, 2.0), Color(1.0, 0.95, 0.8), Color(0.02, 0.07, 0.20), 700.0)
	_words(t * _at(0, 9.65, 0.45), long, Vector2(8.0, 0.9), Color(1.0, 0.95, 0.8), Color(0.02, 0.07, 0.20), 300.0)
	# grass from its top back to the hill, and the corners between the flat roof and the slanting sides of the opening
	var st := _st()
	var back := 20.0
	var up := func(x: float) -> Vector3:
		var p := t * Vector3(x, 0, -back)
		p.y = ground.call(p)
		return p
	for x: float in [-20.0, 0.0]:
		var v: Array[Vector3] = [t * Vector3(x, HIGH, -0.5), t * Vector3(x + 20.0, HIGH, -0.5), up.call(x + 20.0), up.call(x)]
		var n := (v[2] - v[0]).cross(v[1] - v[0])
		st.set_normal(n.normalized() * signf(n.y))
		for i: int in [0, 1, 2, 0, 2, 3] if n.y > 0.0 else [0, 2, 1, 0, 3, 2]:
			st.add_vertex(v[i])
	var slope := _one(st.commit(), Transform3D.IDENTITY, 0.0)
	slope.name = "Portal slope"
	slope.material_override = turf
	st = _st()
	st.set_color(stone)
	for o: float in [-1.0, 1.0]:
		st.set_normal(t.basis.z)
		for p: Vector3 in [Vector3(o * h, 4.8, -0.1), Vector3(o * h, 7.3, -0.1), Vector3(o * h * 0.7, 7.3, -0.1)]:
			st.add_vertex(t * p)
		st.set_normal(t.basis.x * o)
		for p: Vector3 in [t * Vector3(o * 20.0, -2.0, -0.5), t * Vector3(o * 20.0, HIGH, -0.5), up.call(o * 20.0)]:
			st.add_vertex(p)
	var both: ShaderMaterial = rough.duplicate()
	both.shader = Gfx._shader("surface both", Gfx.SURFACE_SHADER.replace("shader_type spatial;", "shader_type spatial;\nrender_mode cull_disabled;"))
	_one(st.commit(), Transform3D.IDENTITY, 0.0).material_override = both
	# what grew and fell round it
	var rocks: Array[Transform3D] = []
	var bushes: Array[Transform3D] = []
	for k in 26:
		var o := 1.0 if k % 2 else -1.0
		var p := t * Vector3(o * _rng.randf_range(wide + 3.0, wide + 22.0), 0, _rng.randf_range(-14.0, 20.0))
		p.y = ground.call(p)
		var size := _rng.randf_range(0.5, 2.2)
		rocks.append(Transform3D(Basis.from_euler(Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf() * TAU, 0)).scaled(Vector3.ONE * size), p))
		p = t * Vector3(_rng.randf_range(-19.0, 19.0), HIGH + 0.2, 0) if k % 3 else t * Vector3(o * _rng.randf_range(wide + 2.0, wide + 16.0), 0, _rng.randf_range(-8.0, 16.0))
		if k % 3:
			p = p.lerp(up.call((t.affine_inverse() * p).x), _rng.randf_range(0.12, 0.8))
		else:
			p.y = ground.call(p)
		bushes.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.9, 1.9)), p))
	_many(_stone(8, Color(0.33, 0.31, 0.28), Color(0.15, 0.21, 0.06)), rocks, 600.0)
	_many(_greens().bush, bushes, 420.0, [], false)
