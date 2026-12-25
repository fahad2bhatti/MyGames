extends Node3D
# What stands beside the northern road. Each mountain keeps what the one before had and adds its own:
#   CHEENAR PASS  pines, bushes, ferns, flowers, logs, mossy rocks, waterfalls, a footbridge, goats, stone houses with smoke
#   SHEESHA PASS  cracked boulders, a landslide, the lake, a hanging bridge, a watchtower, flags, cairns, falcons, clouds
#                 below the road, a tea stall with a lantern
#   BARFANI TOP   snow on trees, rocks and roofs, snow walls, frozen waterfalls, a shrine at the top
# The car cannot get past the rails, so nothing here is solid. Everything is drawn in pieces that are only there near by.

const Gfx := preload("res://scripts/gfx.gd")
const Data := preload("res://scripts/north_data.gd")
const PIECE := 60 # road points per group of plants
const WOOD := Color(0.30, 0.20, 0.12)
const STONE := Color(0.36, 0.33, 0.29)
const CLOTH := [Color(0.10, 0.25, 0.62), Color(0.85, 0.85, 0.82), Color(0.72, 0.10, 0.08), Color(0.10, 0.42, 0.16), Color(0.86, 0.62, 0.08)]

const FALL := """
shader_type spatial;
render_mode cull_disabled, shadows_disabled;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
uniform float ice = 0.0;
void fragment() { // UV: across 0..1, m down
	float run = TIME * (1.0 - ice);
	float a = texture(detail, vec2(UV.x * 1.1, UV.y * 0.035 - run * 0.55)).g;
	float b = texture(detail, vec2(UV.x * 2.3 + 0.4, UV.y * 0.06 - run * 0.85)).r;
	float foam = smoothstep(0.30, 0.75, a * 0.55 + b * 0.45);
	float side = smoothstep(0.0, 0.22, UV.x + (a - 0.5) * 0.25) * smoothstep(1.0, 0.78, UV.x + (b - 0.5) * 0.25);
	ALBEDO = mix(mix(vec3(0.36, 0.52, 0.58), vec3(0.88, 0.94, 0.97), foam), mix(vec3(0.30, 0.50, 0.62), vec3(0.72, 0.84, 0.92), foam), ice);
	ALPHA = side * mix(mix(0.55, 0.97, foam), 0.96, ice);
	ROUGHNESS = mix(0.4, 0.12, ice);
	EMISSION = ALBEDO * 0.10;
}
"""
const MIST := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, skip_vertex_transform, fog_disabled;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
uniform float full = 0.3;
uniform float speed = 0.02;
uniform vec2 fade = vec2(4.0, 14.0); // m from the camera: gone, full
varying float seen;
varying vec3 mid;
void vertex() {
	mid = MODEL_MATRIX[3].xyz;
	vec3 to = mid - INV_VIEW_MATRIX[3].xyz;
	vec3 side = normalize(vec3(-to.z, 0.0, to.x));
	vec3 up = normalize(cross(side, to)) * vec3(1.0);
	up = up.y < 0.0 ? -up : up;
	seen = smoothstep(fade.x, fade.y, length(to));
	VERTEX = (VIEW_MATRIX * vec4(mid + side * VERTEX.x * length(MODEL_MATRIX[0].xyz) + up * VERTEX.y * length(MODEL_MATRIX[1].xyz), 1.0)).xyz;
}
void fragment() {
	vec2 d = UV - 0.5;
	float n = texture(detail, UV * vec2(0.5, 0.25) + vec2(TIME * speed, TIME * speed * 0.4) + mid.xz * 0.013).r;
	ALBEDO = vec3(0.86, 0.90, 0.94);
	ALPHA = full * seen * smoothstep(0.5, 0.12, length(d)) * smoothstep(0.25, 0.7, n);
}
"""
const SWAY := """
shader_type spatial;
render_mode cull_disabled;
uniform float cloth = 0.0; // 1: flags, moved by UV.y; 0: plants, by their height
void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float k = mix(VERTEX.y * 0.10, UV.y * 0.28, cloth);
	vec3 push = vec3(sin(TIME * mix(1.8, 5.0, cloth) + at.x * 1.7 + at.z), 0.0, cos(TIME * mix(1.5, 4.1, cloth) + at.z * 1.3)) * k;
	VERTEX += (inverse(mat3(MODEL_MATRIX)) * push);
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
	BACKLIGHT = COLOR.rgb * 0.7;
}
"""
const BIRD := """
shader_type spatial;
render_mode cull_disabled, shadows_disabled;
void vertex() { // each circles its place; UV.x: how far out on the wing
	float me = MODEL_MATRIX[3].x * 0.37 + MODEL_MATRIX[3].z;
	float a = TIME * 0.28 + me;
	VERTEX.y += UV.x * UV.x * (0.35 + 0.45 * sin(TIME * 7.0 + me) * smoothstep(0.4, 0.9, sin(TIME * 0.7 + me)));
	VERTEX.y += VERTEX.x * 0.35;
	mat2 turn = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
	VERTEX.xz = turn * VERTEX.xz + vec2(-cos(a), -sin(a)) * 26.0;
	VERTEX.y += sin(TIME * 0.4 + me) * 3.0;
}
void fragment() {
	ALBEDO = vec3(0.10, 0.075, 0.05);
}
"""

var land: Node3D
var main: Node
var paint: StandardMaterial3D # takes the pieces' colours
var leaf: ShaderMaterial
var cloth: ShaderMaterial
var _rng := RandomNumberGenerator.new()
var _taken := PackedByteArray() # per cell of the land: 2 on the road or in water, 1 close beside
var _lantern: OmniLight3D
var _wind: AudioStreamPlayer
var _bird: AudioStreamPlayer
var _bird_t := 3.0
var _herds: Array[Vector3] = []

func build(of: Node3D) -> void:
	land = of
	main = land._main
	_rng.seed = 12
	paint = StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.roughness = 0.95
	leaf = _shader("north leaf", SWAY)
	cloth = _shader("north leaf", SWAY)
	cloth.set_shader_parameter("cloth", 1.0)
	_mark()
	for f: Vector3 in Data.FALLS:
		_waterfall(int(f.x), f.y, f.z, int(f.x) >= Data.FEET[2])
	_houses()
	_goats()
	_bridges()
	_slide()
	_tower()
	_tea()
	_snow_walls()
	_shrine()
	_boards()
	_clouds()
	_falcons()
	_plants()
	add_to_group(&"headlights")
	set_headlights(false)

func set_headlights(on: bool) -> void: # called by weather.gd
	_lantern.visible = on

# ---------------- Tools ----------------
func _shader(nm: String, code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Gfx._shader(nm, code)
	if code.contains("sampler2D detail"):
		m.set_shader_parameter("detail", Gfx._detail)
	return m

func _cell(q: Vector2) -> Vector2i:
	return Vector2i(((q - Data.AT) / Data.CELL).round())

func _block(q: Vector2, r: float, how := 2) -> void:
	var c := _cell(q)
	var n := ceili(r / Data.CELL)
	for z in range(maxi(c.y - n, 0), mini(c.y + n, Data.SIZE.y - 1) + 1):
		for x in range(maxi(c.x - n, 0), mini(c.x + n, Data.SIZE.x - 1) + 1):
			if (Vector2(x, z) * Data.CELL + Data.AT).distance_to(q) <= r:
				var k := z * Data.SIZE.x + x
				_taken[k] = maxi(_taken[k], how)

func _mark() -> void:
	_taken.resize(Data.SIZE.x * Data.SIZE.y)
	for i: int in main._trk.size():
		var wide: float = land._half[i] - land.HALF
		if wide > 2.0 and i % 3 > 0: # these circles are big enough to skip two points
			continue
		_block(main._trk[i], 8.0 + wide)
		_block(main._trk[i], 12.0 + wide, 1)
		for side: float in [-1.0, 1.0]:
			var bay: float = land.edge(i, side) - land._half[i]
			if bay > 1.0:
				_block(_flat(land.on(i, side * (land._half[i] + bay * 0.5 + 2.0))), bay * 0.5 + 6.0)
	for r: PackedFloat32Array in Data.rivers():
		for i in r.size() / 3:
			_block(Vector2(r[3 * i], r[3 * i + 1]), 28.0)
	for z in range(-190, 191, 5):
		for x in range(-110, 111, 5):
			if Vector2(x / 105.0, z / 190.0).length() < 1.1:
				_block(Vector2(Data.LAKE.x + x, Data.LAKE.y + z), 1.0 + Data.CELL * 0.5)
	for f: Vector3 in Data.FALLS:
		for v in range(12, 40, 4):
			_block(_flat(land.point(int(f.x), f.y * v)), 12.0)

func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)

func _free(q: Vector2, how := 0) -> bool:
	var c := _cell(q)
	return c.x > 1 and c.y > 1 and c.x < Data.SIZE.x - 2 and c.y < Data.SIZE.y - 2 and _taken[c.y * Data.SIZE.x + c.x] <= how

func _on(q: Vector2, up := 0.0) -> Vector3:
	return Vector3(q.x, land.ground(Vector3(q.x, 0, q.y)) + up, q.y)

func _steep(q: Vector2, r := 3.0) -> float: # m up per m
	return Vector2(_on(q + Vector2(r, 0)).y - _on(q - Vector2(r, 0)).y, _on(q + Vector2(0, r)).y - _on(q - Vector2(0, r)).y).length() / (2.0 * r)

func _facing(at: Vector3, to: Vector3) -> Transform3D: # upright, +z towards `to`
	return Transform3D(Basis(Vector3.UP, atan2(to.x - at.x, to.z - at.z)), at)

# The flattest free places beside the road between two points, best first, at least `apart` from each other; each is taken.
func _places(from: int, to: int, near: float, far: float, size: float, count: int, apart := 18.0) -> Array[Transform3D]:
	var found := []
	for i in range(from, to, 5):
		for side: float in [-1.0, 1.0]:
			var off := near
			while off <= far:
				var p: Vector3 = land.point(i, side * off)
				var q := _flat(p)
				if _free(q) and _free(q + Vector2(size, 0)) and _free(q - Vector2(size, 0)) and _free(q + Vector2(0, size)) and _free(q - Vector2(0, size)):
					found.append([_steep(q, size) + absf(_on(q).y - p.y) * 0.02, q, i])
				off += 5.0
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var out: Array[Transform3D] = []
	for f: Array in found:
		if out.size() < count and out.all(func(t: Transform3D) -> bool: return _flat(t.origin).distance_to(f[1]) > apart):
			out.append(_facing(_on(f[1]), land.point(f[2], 0.0)))
	for t in out:
		_block(_flat(t.origin), size + 2.0)
	return out

func _box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b

func _pole(r0: float, r1: float, h: float, sides := 7) -> CylinderMesh: # radius below, above
	var c := CylinderMesh.new()
	c.bottom_radius = r0; c.top_radius = r1; c.height = h
	c.radial_segments = sides; c.rings = 0
	return c

func _main_ball(r: float) -> Mesh:
	return main._ball(r, 7, 4)

func _roof(x: float, y: float, z: float) -> PrismMesh:
	var p := PrismMesh.new()
	p.size = Vector3(x, y, z)
	return p

func _at(x: float, y: float, z: float, turn := Vector3.ZERO) -> Transform3D:
	return Transform3D(Basis.from_euler(turn), Vector3(x, y, z))

func _baked(parts: Array, mat: Material = null) -> ArrayMesh: # parts: [mesh, place, colour]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Array in parts:
		main._add_part(st, p[0], p[1], p[2])
	st.index()
	st.set_material(mat if mat else paint)
	return st.commit()

func _one(mesh: Mesh, at: Transform3D, reach: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = at
	mi.visibility_range_end = reach
	add_child(mi)
	main.Gfx.rest()
	return mi

func _many(mesh: Mesh, at: Array[Transform3D], reach: float, tint: Array[Color] = [], shade := true) -> void:
	if at.is_empty():
		return
	var mm: MultiMeshInstance3D = main._mm(mesh, at, not tint.is_empty(), tint)
	mm.visibility_range_end = reach
	if not shade:
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _stone(seed_: int, under: Color, over: Color) -> ArrayMesh: # over: what lies on top of it: moss or snow
	var nz := FastNoiseLite.new()
	nz.seed = seed_
	nz.frequency = 0.75
	var ball: Array = main._ball(1.0, 10, 6).get_mesh_arrays()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var idx: PackedInt32Array = ball[Mesh.ARRAY_INDEX]
	for k in range(0, idx.size(), 3):
		var p: Array[Vector3] = []
		for j in 3:
			var v: Vector3 = ball[Mesh.ARRAY_VERTEX][idx[k + j]]
			v = v * Vector3(1.0, 0.8, 0.88) * (1.0 + 0.55 * nz.get_noise_3dv(v))
			p.append(v.snapped(Vector3.ONE * 0.02))
		var n := (p[2] - p[0]).cross(p[1] - p[0])
		if n.length() < 0.0001:
			continue
		n = n.normalized()
		var c := under * (0.72 + 0.5 * absf(nz.get_noise_3dv(p[0] * 3.0))) * (0.8 + 0.2 * n.y)
		c = c.lerp(over, smoothstep(0.55, 0.8, n.y + 0.2 * nz.get_noise_3dv(p[1] * 2.0)))
		c.a = 1.0
		for v in p:
			st.set_color(c)
			st.set_normal(n)
			st.add_vertex(v)
	st.set_material(paint)
	return st.commit()

func _leaves(blades: Array) -> ArrayMesh: # [foot, tip, half width, colour below, above]: bent blades
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b: Array in blades:
		var a: Vector3 = b[0]
		var z: Vector3 = b[1]
		var mid := a.lerp(z, 0.55) + Vector3.UP * a.distance_to(z) * 0.18
		var side: Vector3 = (z - a).cross(Vector3.UP).normalized() * b[2]
		if side == Vector3.ZERO:
			side = Vector3.RIGHT * b[2]
		for v: Array in [[a - side * 0.4, b[3]], [mid - side, b[4]], [mid + side, b[4]], [a - side * 0.4, b[3]], [mid + side, b[4]], [a + side * 0.4, b[3]], [mid - side, b[4]], [z, b[4]], [mid + side, b[4]]]:
			st.set_color(v[1])
			st.set_normal(Vector3(v[0].x, 1.2, v[0].z).normalized())
			st.add_vertex(v[0])
	st.set_material(leaf)
	return st.commit()

# ---------------- Plants and stones ----------------
func _pine(tall: float, dark: float, snow: bool) -> ArrayMesh:
	var parts := [[_pole(0.24, 0.12, 2.4, 5), _at(0, 1.0, 0), WOOD]]
	for k in 4:
		var u := k / 3.0
		var r := lerpf(2.2, 0.7, u)
		var y := lerpf(2.3, 7.4, u) * tall
		var lean := Vector3(_rng.randf_range(-0.09, 0.09), _rng.randf() * TAU, _rng.randf_range(-0.09, 0.09))
		parts.append([_pole(r, 0.0, 2.9 * tall, 6), _at(0, y, 0, lean), Color(0.018, 0.052, 0.024).lerp(Color(0.042, 0.088, 0.030), u) * dark])
		if snow:
			parts.append([_pole(r * 0.93, 0.0, 2.75 * tall, 6), _at(0, y + 0.13, 0, lean), Color(0.60, 0.66, 0.75).lerp(Color(0.72, 0.77, 0.85), u)])
	return _baked(parts)

func _acacia(tall: float) -> ArrayMesh: # flat-topped, of the dry plain
	var parts := [[_pole(0.2, 0.13, 2.6 * tall, 5), _at(0, 1.2 * tall, 0, Vector3(0.1, 0, 0.12)), WOOD]]
	for k in 5:
		var a := k * TAU / 5.0
		var out := Vector3(cos(a) * 1.25, 3.0 * tall + 0.25 * (k % 2), sin(a) * 1.25)
		parts.append([_pole(0.08, 0.05, 1.9, 4), Transform3D(Basis(Quaternion(Vector3.UP, Vector3(out.x, 1.1, out.z).normalized())), Vector3(out.x * 0.5, 2.6 * tall, out.z * 0.5)), WOOD])
		parts.append([_pole(1.0, 1.25, 0.55, 7), _at(out.x, out.y, out.z, Vector3(0.08 * k - 0.16, k, 0.1)), Color(0.085, 0.092, 0.030) * (0.85 + 0.12 * k)])
	return _baked(parts)

func _plants() -> void:
	var fine: float = 1.0 if Gfx.high() else 0.5
	var pines := [_pine(1.0, 1.0, false), _pine(1.25, 0.85, false), _pine(0.8, 1.2, false)]
	var white := [_pine(1.0, 1.0, true), _pine(1.25, 0.9, true)]
	var moss := [_stone(1, Color(0.33, 0.32, 0.29), Color(0.13, 0.20, 0.05)), _stone(2, Color(0.36, 0.34, 0.31), Color(0.16, 0.22, 0.06))]
	var bare := [_stone(3, Color(0.40, 0.33, 0.26), Color(0.44, 0.37, 0.30)), _stone(4, Color(0.33, 0.29, 0.25), Color(0.42, 0.36, 0.29)), _stone(5, Color(0.42, 0.31, 0.22), Color(0.45, 0.35, 0.26))]
	var icy := [_stone(6, Color(0.30, 0.30, 0.32), Color(0.76, 0.81, 0.88)), _stone(7, Color(0.26, 0.27, 0.29), Color(0.78, 0.83, 0.89))]
	var bush := _baked([[main._ball(0.65, 7, 4), _at(0, 0.35, 0), Color(0.035, 0.070, 0.020)], [main._ball(0.6, 6, 4), _at(0.6, 0.35, 0.2), Color(0.050, 0.088, 0.024)], [main._ball(0.55, 6, 4), _at(-0.4, 0.4, 0.5), Color(0.028, 0.056, 0.018)]])
	var thorn := []
	var fern := []
	for k in 9:
		var a := k * TAU / 9.0
		var way := Vector3(cos(a), 0, sin(a))
		fern.append([Vector3.ZERO, way * 0.75 + Vector3.UP * _rng.randf_range(0.25, 0.6), 0.10, Color(0.025, 0.05, 0.015), Color(0.065, 0.125, 0.03)])
		thorn.append([Vector3.ZERO, way * 0.45 + Vector3.UP * _rng.randf_range(0.3, 0.6), 0.035, Color(0.20, 0.15, 0.09), Color(0.42, 0.36, 0.20)])
	var flowers: Array[ArrayMesh] = []
	for petal: Color in [Color(0.85, 0.80, 0.86), Color(0.80, 0.55, 0.05), Color(0.45, 0.16, 0.55)]:
		var parts := []
		for k in 7:
			var at := Vector3(_rng.randf_range(-0.5, 0.5), 0, _rng.randf_range(-0.5, 0.5))
			var top := at + Vector3(0.04, _rng.randf_range(0.25, 0.45), 0.03)
			parts.append([at, top, 0.015, Color(0.08, 0.15, 0.04), Color(0.13, 0.22, 0.06)])
			for j in 3:
				var way := Vector3(cos(j * 2.1 + k), 0.25, sin(j * 2.1 + k)) * 0.11
				parts.append([top - way * 0.5, top + way, 0.06, petal, petal])
		flowers.append(_leaves(parts))
	var log_ := _baked([[_pole(0.32, 0.24, 6.0, 8), _at(0, 0.25, 0, Vector3(0, 0, PI / 2)), WOOD * 0.9], [_pole(0.08, 0.03, 1.2, 5), _at(1.0, 0.7, 0.2, Vector3(0.5, 0, 0.3)), WOOD], [main._ball(0.3, 6, 3), _at(-1.2, 0.42, 0), Color(0.13, 0.20, 0.05)]])
	var kinds := { # mesh -> [reach, throws a shadow]
		"tree": [640.0, true], "rock": [420.0, true], "low": [150.0, false]}
	var acacia := [_acacia(1.0), _acacia(1.35)]
	var lots_add := func(lots: Dictionary, mesh: Mesh, kind: String, at: Vector3, size: float) -> void:
		if not lots.has(mesh):
			lots[mesh] = [kind, [] as Array[Transform3D], [] as Array[Color]]
		lots[mesh][1].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * size), at - Vector3.UP * 0.25))
		lots[mesh][2].append(Color.WHITE * _rng.randf_range(0.78, 1.18))
	var ferns := _leaves(fern)
	var thorns := _leaves(thorn)
	var n: int = main._trk.size()
	for from in range(0, n - 1, PIECE):
		var lots := {} # mesh -> places
		var to := mini(from + PIECE, n - 1)
		var zone := 0 if from < Data.FEET[1] - 90 else 1 if from < Data.FEET[2] - 60 else 2 if from < land.DRY[0] - 30 else 1 if from < land.DRY[1] - 60 else 3 if from < land.DRY[2] else 4
		var plain := from < Data.FEET[0] - 60 # fields: few trees
		var high: float = main._trk_y[from]
		for k in int(290 * fine):
			var i := _rng.randi_range(from, to)
			var kind := "low" if k % 29 < 14 else "rock" if k % 29 < 18 else "tree"
			var side := 1.0 if _rng.randf() < 0.5 else -1.0
			var off := 7.6 + 26.0 * pow(_rng.randf(), 1.6) if kind == "low" else 10.0 + 150.0 * pow(_rng.randf(), 1.5)
			var p: Vector3 = land.point(i, side * off)
			var q := _flat(p)
			if not _free(q, 1 if kind == "low" else 0):
				continue
			var at := _on(q)
			var steep := _steep(q)
			if kind == "tree" and at.y < p.y - 2.0 and off < 45.0 and _rng.randf() < 0.75:
				continue # keep the view down into the valley open
			var size := _rng.randf_range(0.7, 1.3)
			var mesh: Mesh
			match kind:
				"tree":
					if zone > 2:
						if _rng.randf() < (0.86 if zone == 3 else 0.975) or steep > 0.5:
							continue
						lots_add.call(lots, acacia[k % 2], kind, at, size)
						continue
					if plain and _rng.randf() < 0.75:
						continue
					if steep > 0.95 or zone == 1 and _rng.randf() < 0.93 or zone == 2 and _rng.randf() < 0.3 + 0.7 * smoothstep(300.0, 500.0, high):
						continue
					mesh = white[k % 2] if zone == 2 else pines[k % 3]
				"rock":
					if steep > 0.9: # it would have rolled down
						continue
					if plain and _rng.randf() < 0.8 or zone == 4 and _rng.randf() < 0.7:
						continue
					if zone == 0 and _rng.randf() < 0.45:
						continue
					size *= size * (0.9 if zone == 0 else 1.5)
					if zone == 0 and k % 7 == 0 and steep < 0.4:
						mesh = log_
						size = 1.0
					else:
						mesh = moss[k % 2] if zone == 0 else icy[k % 2] if zone == 2 else bare[k % 3]
				"low":
					if zone == 2 or steep > 0.8 or zone == 1 and k % 3 > 0 or zone == 4 and k % 2 > 0:
						continue
					mesh = thorns if zone > 0 else [ferns, bush, flowers[(from / PIECE + k / 58) % 3], ferns, flowers[k % 3]][k % 5]
			if not lots.has(mesh):
				lots[mesh] = [kind, [] as Array[Transform3D], [] as Array[Color]]
			var turn := Basis(Vector3.UP, _rng.randf() * TAU)
			if kind == "rock" and mesh != log_:
				turn = Basis.from_euler(Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf() * TAU, 0))
			lots[mesh][1].append(Transform3D(turn.scaled(Vector3.ONE * size), at - Vector3.UP * (0.3 + steep * 0.8 if kind == "tree" else 0.12 if kind == "low" and mesh != bush else 0.05 + steep * size * 0.5)))
			lots[mesh][2].append(Color.WHITE * _rng.randf_range(0.78, 1.18))
		for mesh: Mesh in lots:
			var how: Array = kinds[lots[mesh][0]]
			var tint: Array[Color] = []
			if lots[mesh][0] == "tree":
				tint = lots[mesh][2]
			_many(mesh, lots[mesh][1], how[0], tint, how[1])
	# stones along the foot of the slopes and cairns by the rail, on the second and third mountain
	var pebbles: Array[Transform3D] = []
	for i in range(Data.FEET[1], land.DRY[0]):
		if i % 240 == 0:
			_many(bare[1] if i < Data.FEET[2] else icy[0], pebbles, 420.0, [], false)
			pebbles = []
		if _rng.randf() < 0.35:
			var p: Vector3 = land.point(i, (7.4 + _rng.randf() * 3.5) * (1.0 if _rng.randf() < 0.5 else -1.0))
			pebbles.append(Transform3D(Basis.from_euler(Vector3(_rng.randf(), _rng.randf() * TAU, 0)).scaled(Vector3.ONE * _rng.randf_range(0.10, 0.38)), Vector3(p.x, maxf(_on(_flat(p)).y, p.y - 0.4), p.z)))
	for i in range(Data.FEET[1] + 200, Data.FEET[3] - 200, 190):
		var heap: Array[Transform3D] = []
		var p: Vector3 = land.point(i, 8.6 if i % 380 == 0 else -8.6)
		p.y = maxf(_on(_flat(p)).y, p.y - 0.4)
		for k in 7:
			heap.append(Transform3D(Basis(Vector3.UP, k * 1.9).scaled(Vector3(1.0, 0.42, 1.0) * lerpf(0.62, 0.16, k / 6.0)), p + Vector3.UP * (0.12 + k * 0.27)))
		_many(bare[0] if i < Data.FEET[2] else icy[1], heap, 260.0)

# ---------------- Water ----------------
func _waterfall(i: int, side: float, tall: float, ice: bool) -> void:
	var path := [Vector2(34, tall + 0.7), Vector2(27, tall + 0.5), Vector2(22.6, tall + 0.2), Vector2(20.9, tall - 1.6), Vector2(20.0, tall * 0.72), Vector2(19.3, tall * 0.4), Vector2(18.6, tall * 0.12), Vector2(18.2, -1.5)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var here := func(u: float, v: float, up: float) -> Vector3:
		var a: Vector3 = land.point(i, side * v, up)
		var l: Vector2 = land._left(i)
		return a + Vector3(-l.y, 0, l.x) * u
	for layer in 2:
		var along := layer * 7.0
		for k in path.size() - 1:
			var long: float = path[k].distance_to(path[k + 1])
			for c in 6:
				for j: Array in [[c, k, along], [c + 1, k, along], [c + 1, k + 1, along + long], [c, k, along], [c + 1, k + 1, along + long], [c, k + 1, along + long]]:
					var u: float = j[0] / 6.0
					var wide: float = (4.6 + 0.18 * j[1]) * (1.0 - 0.38 * layer)
					var bow := 0.8 * sin(u * PI) + 0.35 * sin(u * 17.0 + layer) + layer * 0.5
					st.set_uv(Vector2(u, j[2]))
					st.add_vertex(here.call((u * 2.0 - 1.0) * wide + layer * 0.8, path[j[1]].x - bow, path[j[1]].y))
			along += long
	st.generate_normals()
	var water := _shader("north fall", FALL)
	water.set_shader_parameter("ice", float(ice))
	st.set_material(water)
	var sheet := _one(st.commit(), Transform3D.IDENTITY, 1500.0)
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# the rock it comes over
	var rough := _stone(20 + i, Color(0.27, 0.26, 0.25) if i < Data.FEET[1] else Color(0.35, 0.29, 0.24) if not ice else Color(0.27, 0.28, 0.31), Color(0.13, 0.19, 0.06) if i < Data.FEET[1] else Color(0.42, 0.35, 0.28) if not ice else Color(0.76, 0.81, 0.88))
	var rocks: Array[Transform3D] = []
	for k in 46:
		var u := _rng.randf_range(5.5, 27.0) * (1.0 if k % 2 else -1.0)
		var up := tall * _rng.randf_range(-0.02, 1.02)
		var size := _rng.randf_range(2.4, 5.2)
		rocks.append(Transform3D(Basis.from_euler(Vector3(_rng.randf_range(-0.15, 0.15), _rng.randf() * TAU, _rng.randf_range(-0.15, 0.15))).scaled(Vector3(size, size * 1.9, size)), here.call(u, 25.6 + 0.012 * u * u + up * 0.05, up)))
	for k in 12: # behind the water, and in the pool
		var size := _rng.randf_range(0.5, 1.5) if k > 6 else 3.6
		rocks.append(Transform3D(Basis(Vector3.UP, k * 1.3).scaled(Vector3(size, size * 1.3, size)), here.call(_rng.randf_range(-6.0, 6.0), 14.5 + k * 0.4 if k > 6 else 25.5, -1.3 if k > 6 else tall * (k + 0.5) / 7.5)))
	_many(rough, rocks, 1300.0)
	var pool := MeshInstance3D.new()
	var disc := _pole(9.0, 9.0, 0.02, 24)
	var top: ShaderMaterial = Gfx._water_mat()
	top.set_shader_parameter("shallow", Color(0.16, 0.42, 0.45) if not ice else Color(0.55, 0.70, 0.80))
	if ice:
		top.set_shader_parameter("deep", Color(0.30, 0.48, 0.60))
	disc.material = top
	pool.mesh = disc
	pool.position = here.call(0.0, 17.0, -1.0)
	pool.visibility_range_end = 400.0
	add_child(pool)
	if ice: # icicles
		var spike := StandardMaterial3D.new()
		spike.albedo_color = Color(0.62, 0.78, 0.88)
		spike.roughness = 0.12
		var cone := _pole(0.0, 0.34, 5.0, 6)
		cone.material = spike
		var hang: Array[Transform3D] = []
		for k in 34:
			var u := _rng.randf_range(-9.0, 9.0)
			var up := tall * _rng.randf_range(0.25, 1.0)
			hang.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * _rng.randf_range(0.5, 1.5)), here.call(u, 19.6 - 0.8 * _rng.randf() + (tall - up) * -0.02, up - 2.0)))
		_many(cone, hang, 700.0, [], false)
		return
	var quad := QuadMesh.new()
	quad.material = _shader("north mist", MIST)
	var mist: Array[Transform3D] = []
	for k in 9:
		mist.append(Transform3D(Basis.IDENTITY.scaled(Vector3(11, 8, 1) * _rng.randf_range(0.7, 1.4)), here.call(_rng.randf_range(-8, 8), _rng.randf_range(9, 17), _rng.randf_range(0.5, 6.0))))
	_many(quad, mist, 500.0, [], false)
	var drops: CPUParticles3D = main._puffs(26 if Gfx.high() else 12, 1.3, 0.5, 3.0, 0.3)
	drops.position = here.call(0.0, 17.5, -0.6)
	drops.color = Color(0.88, 0.93, 0.96)
	drops.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	drops.emission_box_extents = Vector3(4, 0.3, 4)
	drops.direction = Vector3.UP
	drops.spread = 50.0
	drops.gravity = Vector3(0, -4.0, 0)
	drops.initial_velocity_min = 2.0
	drops.initial_velocity_max = 5.0
	drops.tree_entered.connect(drops.set_emitting.bind(true)) # it asks for its place in the scene, see regions.gd
	drops.visibility_range_end = 220.0
	drops.reparent(self, false)
	var roar := AudioStreamPlayer3D.new()
	roar.bus = &"EFFECTS"
	roar.name = "Roar%d" % i
	roar.position = here.call(0.0, 18.0, 4.0)
	roar.unit_size = 14.0
	roar.max_distance = 230.0
	roar.volume_db = 2.0
	add_child(roar)

# ---------------- People ----------------
func _house(snow: bool, k: int) -> ArrayMesh: # door to +z
	var wall := (STONE * (0.85 + 0.12 * (k % 3))).lerp(Color(0.55, 0.50, 0.42), 0.25 * (k % 2))
	var top := Color(0.74, 0.79, 0.86) if snow else [Color(0.32, 0.12, 0.08), Color(0.16, 0.24, 0.30), Color(0.26, 0.22, 0.17)][k % 3] as Color
	var frame := [Color(0.08, 0.30, 0.38), Color(0.45, 0.13, 0.08), Color(0.62, 0.48, 0.12)][k % 3] as Color
	var parts := [[_box(7.2, 4.6, 5.4), _at(0, -0.9, 0), wall * 0.72], [_box(6.8, 2.9, 5.0), _at(0, 1.45, 0), wall], [_roof(6.0, 1.9, 7.8), _at(0, 3.85, 0, Vector3(0, PI / 2, 0)), top],
		[_box(1.0, 2.0, 0.12), _at(-1.2, 1.0, 2.5), frame], [_box(0.75, 2.4, 0.75), _at(2.2, 4.6, -0.8), wall * 0.8], [_box(7.6, 0.12, 0.2), _at(0, 2.9, 2.9), WOOD], [_box(3.2, 0.1, 1.6), _at(-1.2, 2.45, 3.2, Vector3(0.15, 0, 0)), WOOD],
		[_box(0.12, 2.5, 0.12), _at(-2.7, 1.2, 3.9), WOOD], [_box(0.12, 2.5, 0.12), _at(0.3, 1.2, 3.9), WOOD]]
	for x: float in [0.9, 2.4]:
		parts.append([_box(0.95, 0.95, 0.1), _at(x, 1.5, 2.49), frame])
		parts.append([_box(0.75, 0.75, 0.1), _at(x, 1.5, 2.53), Color(0.85, 0.55, 0.20)])
	for s in 14: # courses of bigger stones
		parts.append([_box(_rng.randf_range(0.5, 1.0), 0.32, 0.08), _at(_rng.randf_range(-3.0, 3.0), 0.2 + 0.38 * (s % 7), -2.5 if s % 2 else 2.5), wall * _rng.randf_range(0.7, 1.25)])
	for s in 9:
		parts.append([_box(0.42, 0.42, 0.5), _at(3.8, 0.2 + 0.4 * (s % 3), -1.6 + 0.5 * (s / 3)), WOOD * 1.3]) # firewood
	return _baked(parts)

func _houses() -> void:
	var spots := _places(Data.FEET[0] + 60, Data.FEET[0] + 640, 24.0, 95.0, 6.0, 7) + _places(Data.FEET[1] - 80, Data.FEET[1] + 90, 24.0, 90.0, 6.0, 3)
	var cold := _places(Data.FEET[2] - 20, Data.FEET[2] + 230, 22.0, 90.0, 6.0, 6)
	var plain := [_house(false, 0), _house(false, 1), _house(false, 2)]
	var white := [_house(true, 0), _house(true, 1), _house(true, 2)]
	for k in spots.size() + cold.size():
		var snow := k >= spots.size()
		var t := cold[k - spots.size()] if snow else spots[k]
		_one((white if snow else plain)[k % 3], t.translated_local(Vector3(0, 0.5, 0)), 900.0).name = "House%d" % k
		if k % 2 == 0:
			var smoke: CPUParticles3D = main._puffs(14, 6.0, 0.9, 4.5, 0.28)
			smoke.position = t * Vector3(2.2, 6.4, -0.8)
			smoke.color = Color(0.68, 0.69, 0.72)
			smoke.direction = Vector3(0.3, 1, 0.1)
			smoke.spread = 8.0
			smoke.gravity = Vector3(0.25, 0.1, 0.1)
			smoke.initial_velocity_min = 0.9
			smoke.initial_velocity_max = 1.5
			smoke.tree_entered.connect(smoke.set_emitting.bind(true))
			smoke.visibility_range_end = 420.0
			smoke.reparent(self, false)
	# a low wall of stones round some of them
	var stones: Array[Transform3D] = []
	for t in spots:
		for k in 22:
			var q := _flat(t * Vector3(-7.0 + k * 0.65, 0, 6.6))
			if _free(q, 1) or _taken[_cell(q).y * Data.SIZE.x + _cell(q).x] == 2:
				stones.append(Transform3D(Basis.from_euler(Vector3(0, k * 1.7, 0)).scaled(Vector3(0.5, 0.42, 0.42)), _on(q, 0.15)))
	_many(_stone(11, STONE, STONE * 1.1), stones, 350.0)

func _goats() -> void:
	var goat := func(eats: bool) -> ArrayMesh:
		var c := Color.WHITE * 0.75
		var down := 0.62 if eats else 1.12
		var parts := [[_box(0.36, 0.42, 0.95), _at(0, 0.72, 0), c], [_box(0.3, 0.2, 0.8), _at(0, 0.48, 0), c * 0.85], [_box(0.2, 0.2, 0.55), _at(0, (0.8 + down) * 0.5, 0.55, Vector3(0.7 if eats else -0.8, 0, 0)), c],
			[_box(0.17, 0.2, 0.36), _at(0, down, 0.82, Vector3(0.9 if eats else 0.2, 0, 0)), c * 0.9], [_box(0.08, 0.12, 0.1), _at(0, 0.95, -0.5), c]]
		for x: float in [-0.12, 0.12]:
			parts.append([_pole(0.03, 0.01, 0.34, 4), _at(x * 0.6, down + 0.2, 0.68, Vector3(-0.8, 0, 0)), Color(0.16, 0.13, 0.10)])
			for z: float in [-0.36, 0.36]:
				parts.append([_box(0.09, 0.55, 0.09), _at(x, 0.26, z), c * 0.6])
		return _baked(parts)
	var kinds: Array[ArrayMesh] = [goat.call(true), goat.call(false)]
	var coat := [Color(1.1, 1.08, 1.0), Color(0.25, 0.18, 0.13), Color(0.55, 0.36, 0.22), Color(0.14, 0.13, 0.13)]
	var herds := _places(Data.FEET[0] + 420, Data.FEET[0] + 640, 13.0, 26.0, 4.0, 1) + _places(Data.FEET[0] + 1420, Data.FEET[0] + 1800, 13.0, 28.0, 4.0, 1) + _places(Data.FEET[1] + 330, Data.FEET[1] + 620, 13.0, 30.0, 4.0, 1)
	for t in herds:
		_herds.append(t.origin)
		for m in 2:
			var at: Array[Transform3D] = []
			var tint: Array[Color] = []
			for k in 6:
				var q := _flat(t.origin) + Vector2(_rng.randf_range(-7, 7), _rng.randf_range(-7, 7))
				if _free(q, 1):
					at.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.7, 1.1)), _on(q)))
					tint.append(coat[_rng.randi() % 4])
			_many(kinds[m], at, 260.0, tint)

# A bridge for walkers over the river: beams on stone piers in the first valley, planks on ropes in the second.
func _bridges() -> void:
	for hang: bool in [false, true]:
		var r: PackedFloat32Array = Data.rivers()[int(hang)]
		var from: int = Data.FEET[int(hang)] + (330 if hang else 260)
		var near := _flat(land.point(from, 0.0))
		var best := 1
		for i in range(1, r.size() / 3 - 1):
			var p := Vector2(r[3 * i], r[3 * i + 1])
			if p.distance_to(near) < Vector2(r[3 * best], r[3 * best + 1]).distance_to(near):
				best = i
		var mid := Vector3(r[3 * best], r[3 * best + 2], r[3 * best + 1])
		var along := Vector3(r[3 * best + 3] - r[3 * best - 3], 0, r[3 * best + 4] - r[3 * best - 2]).normalized()
		var half := 32.0
		var t := Transform3D(Basis(along.cross(Vector3.UP), Vector3.UP, -along), mid) # x: across the river
		var deck := maxf(_on(_flat(t * Vector3(half, 0, 0))).y, _on(_flat(t * Vector3(-half, 0, 0))).y) - mid.y + 0.6
		deck = clampf(deck, 3.0, 14.0)
		var parts := []
		var sag := func(x: float) -> float: return deck - (2.6 * (1.0 - x * x / half / half) if hang else 0.0)
		for k in 80:
			var x := -half + (k + 0.5) * half / 40.0
			var tilt: float = atan((sag.call(x + 0.4) - sag.call(x - 0.4)) / 0.8)
			parts.append([_box(0.62, 0.09, 2.0), _at(x, sag.call(x), 0, Vector3(0, 0, tilt)), WOOD * _rng.randf_range(0.85, 1.4)])
			for z: float in [-1.0, 1.0]:
				var rope := deck + 1.1 + 4.4 * (x / half) * (x / half) if hang else deck + 1.0
				var lean: float = atan(8.8 * x / half / half) if hang else 0.0
				parts.append([_box(0.86 / cos(lean), 0.09, 0.09), _at(x, rope, z, Vector3(0, 0, lean)), Color(0.42, 0.34, 0.22) if hang else WOOD])
				if k % 4 == 0:
					parts.append([_box(0.06, rope - sag.call(x), 0.06), _at(x, (rope + sag.call(x)) * 0.5, z), WOOD])
		if hang:
			for x: float in [-half, half]:
				for z: float in [-1.0, 1.0]:
					parts.append([_box(0.4, 12.0, 0.4), _at(x, deck - 0.4, z), WOOD * 1.1])
				parts.append([_box(0.35, 0.35, 2.8), _at(x, deck + 5.2, 0), WOOD * 1.1])
				parts.append([_box(3.0, 9.0, 4.0), _at(x * 1.04, deck - 4.7, 0), STONE])
		else:
			for k in 5:
				parts.append([_box(1.8, deck + 4.0, 2.6), _at(-half + k * half * 0.5, (deck - 4.0) * 0.5 - 0.1, 0), STONE * (0.8 + 0.1 * (k % 3))])
			for z: float in [-0.8, 0.8]:
				parts.append([_box(half * 2.0, 0.35, 0.3), _at(0, deck - 0.22, z), WOOD * 0.8])
		_one(_baked(parts), t, 1100.0).name = "Bridge%d" % int(hang)
		if hang:
			_flags(t * Vector3(-half, deck + 5.4, 0), t * Vector3(half, deck + 5.4, 0), 5.0)

func _flags(a: Vector3, b: Vector3, sag: float) -> void: # a string of coloured flags
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := maxi(int(a.distance_to(b) / 0.62), 2)
	var on := func(u: float) -> Vector3: return a.lerp(b, u) + Vector3.DOWN * sag * 4.0 * u * (1.0 - u)
	var face := (b - a).cross(Vector3.UP).normalized()
	for k in n:
		var p: Vector3 = on.call((k + 0.08) / n)
		var q: Vector3 = on.call((k + 0.92) / n)
		var r: Vector3 = on.call((k + 1.0) / n)
		for v: Array in [[p, 0], [q, 0], [q + Vector3.DOWN * 0.6, 1], [p, 0], [q + Vector3.DOWN * 0.6, 1], [p + Vector3.DOWN * 0.6, 1]]:
			st.set_color(CLOTH[k % 5])
			st.set_normal(face)
			st.set_uv(Vector2(0, v[1]))
			st.add_vertex(v[0])
		for v: Vector3 in [p, r, r + Vector3.UP * 0.05]:
			st.set_color(WOOD)
			st.set_normal(face)
			st.set_uv(Vector2.ZERO)
			st.add_vertex(v)
	st.set_material(cloth)
	_one(st.commit(), Transform3D.IDENTITY, 420.0).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _slide() -> void: # a landslide that stopped beside the road
	var from: int = Data.FEET[1] + 700
	var best := [-INF, from, 1.0]
	for i in range(from, Data.PASSES[1] - 200, 6):
		for side: float in [-1.0, 1.0]:
			var up: float = _on(_flat(land.point(i, side * 34.0))).y - main._trk_y[i]
			if up < 26.0 and up > best[0] and _free(_flat(land.point(i, side * 20.0))) and _free(_flat(land.point(i, side * 34.0))):
				best = [up, i, side]
	var stones: Array[Transform3D] = []
	for k in 210:
		var v := 8.3 + 34.0 * pow(_rng.randf(), 1.4)
		var i: int = best[1] + roundi(_rng.randfn(0.0, 3.2) * (1.4 - v / 60.0))
		var q := _flat(land.point(i, best[2] * v))
		var size := _rng.randf_range(0.25, 1.1) * (2.2 if k % 11 == 0 and v > 12.0 else 1.0)
		if v - size > 7.6:
			stones.append(Transform3D(Basis.from_euler(Vector3(_rng.randf() * 3.0, _rng.randf() * TAU, 0)).scaled(Vector3.ONE * size), _on(q, size * 0.25)))
	_many(_stone(31, Color(0.40, 0.31, 0.23), Color(0.45, 0.36, 0.28)), stones, 600.0)
	_board(best[1] - 45, 1.0, "ROCKFALL\nDRIVE SLOW", Color(0.80, 0.58, 0.04), Color(0.05, 0.05, 0.05))

func _tower() -> void:
	var t := _places(Data.PASSES[1] - 260, Data.PASSES[1] + 60, 16.0, 60.0, 5.0, 1)[0]
	var parts := [[_pole(4.2, 3.2, 14.0, 10), _at(0, 5.0, 0), STONE], [_pole(3.9, 3.9, 0.7, 10), _at(0, 12.2, 0), STONE * 0.8], [_box(1.2, 2.2, 0.5), _at(0, 1.1, 3.55), WOOD]]
	for k in 10:
		var a := k * TAU / 10.0
		if k not in [3, 4]: # part of the battlement has fallen
			parts.append([_box(1.3, 1.5, 0.6), _at(sin(a) * 3.5, 13.2, cos(a) * 3.5, Vector3(0, a, 0)), STONE * _rng.randf_range(0.8, 1.15)])
		parts.append([_box(0.35, 1.3, 0.4), _at(sin(a) * 3.62, 7.5 if k % 2 else 4.6, cos(a) * 3.62, Vector3(0, a, 0)), Color(0.05, 0.045, 0.04)])
	for k in 60:
		var a := _rng.randf() * TAU
		var y := _rng.randf_range(0.0, 11.5)
		var r := lerpf(3.9, 3.25, y / 12.0)
		parts.append([_box(0.9, 0.4, 0.2), _at(sin(a) * r, y, cos(a) * r, Vector3(0, a, 0)), STONE * _rng.randf_range(0.7, 1.3)])
	_one(_baked(parts), t, 1400.0).name = "Tower"

func _tea() -> void: # at the second pass
	var at := _beside(Data.PASSES[1], 60, 11.0)
	var t := at
	var blue := Color(0.07, 0.33, 0.38)
	var parts := [[_box(6.4, 3.0, 4.4), _at(0, -1.45, 0), STONE], [_box(5.2, 2.6, 0.14), _at(0, 1.35, -1.6), blue], [_box(0.14, 2.6, 3.2), _at(-2.55, 1.35, 0), blue], [_box(0.14, 2.6, 3.2), _at(2.55, 1.35, 0), blue],
		[_box(5.2, 1.0, 0.45), _at(0, 0.55, 1.4), WOOD * 1.4], [_box(5.4, 0.07, 0.7), _at(0, 1.08, 1.45), Color(0.6, 0.55, 0.46)], [_box(6.2, 0.1, 5.0), _at(0, 2.8, 0.4, Vector3(0.12, 0, 0)), Color(0.45, 0.10, 0.06)]]
	for k in 10:
		parts.append([_box(0.24, 0.28, 0.2), _at(-2.0 + k * 0.44, 1.7 + 0.5 * (k % 2), -1.35), Color.from_hsv(fmod(k * 0.37, 1.0), 0.7, 0.6)])
		parts.append([_box(0.56, 0.32, 0.05), _at(-2.55 + k * 0.56, 2.32, 2.85), Color(0.8, 0.76, 0.66) if k % 2 else Color(0.66, 0.14, 0.07)])
	parts.append([_pole(0.22, 0.14, 0.4, 8), _at(1.5, 1.32, 1.5), Color(0.55, 0.56, 0.58)]) # the kettle
	for x: float in [-4.3, 4.3]:
		parts.append([_box(0.55, 0.08, 1.9), _at(x, 0.55, 2.0), WOOD * 1.3])
		parts.append([_box(0.4, 0.6, 0.1), _at(x, 0.25, 1.3), WOOD])
		parts.append([_box(0.4, 0.6, 0.1), _at(x, 0.25, 2.7), WOOD])
	parts.append([_box(0.2, 0.3, 0.2), _at(-2.2, 2.0, 2.9), Color(1.0, 0.75, 0.35)])
	_one(_baked(parts), t, 700.0).name = "Tea"
	_block(_flat(t.origin), 9.0)
	_words(t * _at(0, 3.15, 2.75), "CLOUD TEA HOUSE", Vector2(4.6, 0.6), Color(0.95, 0.80, 0.20), Color(0.40, 0.05, 0.04), 260.0)
	_lantern = OmniLight3D.new()
	_lantern.position = t * Vector3(-2.2, 2.0, 3.1)
	_lantern.light_color = Color(1.0, 0.72, 0.40)
	_lantern.light_energy = 4.0
	_lantern.omni_range = 15.0
	_lantern.distance_fade_enabled = true
	_lantern.distance_fade_begin = 120.0
	add_child(_lantern)
	for j: int in [-34, -14, 14]: # flags across the road over the pass
		var a: Vector3 = land.point(Data.PASSES[1] + j, 9.0)
		var b: Vector3 = land.point(Data.PASSES[1] + j + 5, -9.0)
		for p: Vector3 in [a, b]:
			_one(_baked([[_pole(0.12, 0.07, 10.0, 6), _at(0, 3.4, 0), Color(0.62, 0.60, 0.55)]]), Transform3D(Basis.IDENTITY, p), 500.0)
		_flags(a + Vector3.UP * 8.3, b + Vector3.UP * 8.3, 1.6)

func _beside(i: int, reach: int, off: float) -> Transform3D: # the levelest place right beside the road near point i, facing it
	var best := INF
	var out := Transform3D.IDENTITY
	for j in range(i - reach, i + reach, 3):
		for side: float in [-1.0, 1.0]:
			var p: Vector3 = land.point(j, side * off)
			var q := _flat(p)
			if _taken[_cell(q).y * Data.SIZE.x + _cell(q).x] == 2 or not _free(_flat(land.point(j, side * (off + 5.0))), 1):
				continue
			var cost := absf(_on(q).y - p.y) + absf(_on(_flat(land.point(j, side * (off + 4.0)))).y - p.y)
			if cost < best:
				best = cost
				out = _facing(Vector3(p.x, p.y - 0.05, p.z), land.point(j, 0.0))
	return out

# ---------------- Snow ----------------
func _snow_walls() -> void: # what the plough left, higher towards the top
	var nz := FastNoiseLite.new()
	nz.frequency = 0.03
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.72, 0.77, 0.85)
	m.roughness = 0.9
	m.normal_enabled = true
	m.normal_texture = Gfx._bump
	m.normal_scale = 0.6
	m.uv1_scale = Vector3(0.25, 0.12, 1)
	for side: float in [-1.0, 1.0]:
		for from in range(Data.FEET[2] + 100, Data.FEET[3] - 60, PIECE):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var any := false
			var rows := []
			for i in range(from, mini(from + PIECE, Data.FEET[3] - 60) + 1):
				var high := smoothstep(300.0, 520.0, main._trk_y[i])
				var h := (0.5 + 3.3 * high) * clampf(0.75 + nz.get_noise_2d(i * 3.0, side * 40.0) * 1.3, 0.0, 1.35)
				var step := 0.25 * nz.get_noise_2d(i * 22.0, side * 9.0)
				rows.append([Vector2(7.0, -0.25), Vector2(7.3 + step, h * 0.55), Vector2(7.75 + step, h * 0.95), Vector2(9.0, h), Vector2(11.0, h * 0.7 - 0.1), Vector2(13.5, -1.2)])
			for k in rows.size() - 1:
				for j in 5:
					var a: Array = [[k, j], [k + 1, j], [k + 1, j + 1], [k, j], [k + 1, j + 1], [k, j + 1]]
					if side > 0.0:
						a.reverse()
					for v: Array in a:
						var w: Vector2 = rows[v[0]][v[1]]
						st.set_uv(Vector2((from + v[0]) * 3.0, w.x + w.y))
						st.add_vertex(land.point(from + v[0], side * w.x, w.y))
					any = true
			if any:
				st.index()
				st.generate_normals()
				st.set_material(m)
				_one(st.commit(), Transform3D.IDENTITY, 1000.0)

func _shrine() -> void: # at the last pass
	var t := _beside(Data.PASSES[2], 70, 19.0)
	var white := Color(0.80, 0.80, 0.76)
	var green := Color(0.05, 0.30, 0.16)
	var parts := [[_box(9.0, 6.0, 9.0), _at(0, -2.4, 0), STONE], [_box(6.0, 3.8, 6.0), _at(0, 2.4, 0), white], [_box(6.5, 0.35, 6.5), _at(0, 4.4, 0), green], [_pole(2.5, 2.4, 0.9, 16), _at(0, 5.0, 0), white],
		[main._ball(2.45, 16, 10), _at(0, 5.5, 0), green], [_pole(0.1, 0.03, 1.6, 6), _at(0, 8.6, 0), Color(0.75, 0.58, 0.15)], [_box(1.5, 2.5, 0.2), _at(0, 1.75, 3.0), Color(0.10, 0.07, 0.05)], [_box(1.9, 0.25, 0.3), _at(0, 3.1, 3.02), green], [_box(3.0, 0.3, 1.6), _at(0, 0.5, 4.6), STONE * 1.2]]
	for x: float in [-2.9, 2.9]:
		for z: float in [-2.9, 2.9]:
			parts.append([_pole(0.32, 0.28, 5.4, 8), _at(x, 3.2, z), white])
			parts.append([main._ball(0.42, 8, 6), _at(x, 6.1, z), green])
	parts.append([main._ball(2.2, 14, 6), _at(0, 6.05, 0), Color(0.76, 0.81, 0.88)]) # snow on the dome
	_one(_baked(parts), t, 1200.0).name = "Shrine"
	for x: float in [-6.5, 6.5]:
		_one(_baked([[_pole(0.12, 0.06, 9.0, 6), _at(0, 4.0, 0), Color(0.62, 0.60, 0.55)]]), t * _at(x, 0, 5.0), 500.0)
	_flags(t * Vector3(-6.5, 8.2, 5.0), t * Vector3(0, 8.9, 0), 1.0)
	_flags(t * Vector3(6.5, 8.2, 5.0), t * Vector3(0, 8.9, 0), 1.0)

# ---------------- Boards ----------------
func _words(at: Transform3D, text: String, size: Vector2, ink: Color, back: Color, reach: float) -> void:
	_one(_baked([[_box(size.x, size.y, 0.08), Transform3D.IDENTITY, back]]), at, reach)
	var lines := text.split("\n")
	var longest := 0
	for line in lines:
		longest = maxi(longest, line.length())
	var l := Label3D.new()
	l.text = text
	l.font_size = 96
	l.pixel_size = minf(size.y / lines.size() * 0.0075, size.x * 1.45 / (96.0 * longest))
	l.modulate = ink
	l.outline_size = 0
	l.transform = at * _at(0, 0, 0.06)
	l.visibility_range_end = reach
	add_child(l)

func _board(i: int, side: float, text: String, back: Color, ink := Color.WHITE, from := -6) -> void: # read by who comes from the south (from 6: from the north); side 1: left
	var p: Vector3 = land.point(i, side * 8.7)
	var back_to: Vector3 = land.point(clampi(i + from, 0, main._trk.size() - 1), side * 8.7)
	var t := _facing(p, back_to)
	_one(_baked([[_box(0.12, 3.8, 0.12), _at(-1.3, 0.9, -0.1), Color(0.4, 0.42, 0.43)], [_box(0.12, 3.8, 0.12), _at(1.3, 0.9, -0.1), Color(0.4, 0.42, 0.43)]]), t, 200.0)
	_words(t * _at(0, 2.5, 0), text, Vector2(3.8, 1.5), ink, back, 240.0)

func _boards() -> void:
	var green := Color(0.04, 0.24, 0.13)
	for m in 3:
		_board(maxi(Data.FEET[m] + 14, 34), -1.0, "%s\n%d m" % [Data.NAMES[m], roundi(main._trk_y[Data.PASSES[m]])], green)
		_board(Data.PASSES[m] - 8, -1.0, "%s\nTOP  %d m" % [Data.NAMES[m], roundi(main._trk_y[Data.PASSES[m]])], Color(0.08, 0.15, 0.27))
	# arrows round the outside of every tight bend
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	main._add_part(st, _box(1.0, 1.0, 0.05), _at(0, 1.45, 0), Color(0.04, 0.04, 0.04))
	main._add_part(st, _box(0.09, 2.2, 0.09), _at(0, 0.5, -0.08), Color(0.4, 0.42, 0.43))
	for z: float in [0.03, -0.03]:
		for up: float in [-1.0, 1.0]:
			main._add_part(st, _box(0.62, 0.2, 0.01), _at(0, 1.45 + up * 0.19, z, Vector3(0, 0, up * -0.75)), Color(0.86, 0.60, 0.03))
	st.set_material(paint)
	var arrow := st.commit()
	var at: Array[Transform3D] = []
	var last := 0
	for i in range(20, main._trk.size() - 20, 3):
		var turn: float = (main._trk[i] - main._trk[i - 4]).angle_to(main._trk[i + 4] - main._trk[i])
		if absf(turn) > 0.24: # a radius below 50 m
			if i - last > 100:
				_many(arrow, at, 480.0, [], false)
				at = []
			last = i
			var out := signf(turn) # on a map with z down the page: turning right, the outside is the left
			var p: Vector3 = land.point(i, out * 7.5)
			var l: Vector2 = land._left(i) * -out
			var b := Basis(Vector3.UP, atan2(l.x, l.y))
			if out < 0.0:
				b = b * Basis(Vector3.UP, PI) # the arrow points the way of the bend
			at.append(Transform3D(b, p))
	_many(arrow, at, 480.0, [], false)

# ---------------- Air ----------------
func _clouds() -> void: # lying in the valleys, seen from above
	var m := _shader("north mist", MIST)
	m.set_shader_parameter("full", 0.55)
	m.set_shader_parameter("speed", 0.004)
	m.set_shader_parameter("fade", Vector2(70.0, 220.0))
	var quad := QuadMesh.new()
	quad.material = m
	for pass_ in 3:
		var top: Vector3 = land.point(Data.PASSES[pass_], 0.0)
		var at: Array[Transform3D] = []
		for k in 16 if Gfx.high() else 8:
			var a := k * 2.4
			var r := _rng.randf_range(330.0, 760.0)
			at.append(Transform3D(Basis.IDENTITY.scaled(Vector3(_rng.randf_range(220, 420), _rng.randf_range(45, 90), 1)), top + Vector3(cos(a) * r, -_rng.randf_range(60.0, 60.0 + 45.0 * (pass_ + 1)), sin(a) * r)))
		_many(quad, at, 1700.0, [], false)

func _falcons() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s: float in [-1.0, 1.0]:
		for v: Array in [[Vector3(0, 0, 0.35), 0.0], [Vector3(s * 0.75, 0, 0.22), 0.55], [Vector3(0, 0, -0.25), 0.0], [Vector3(s * 0.75, 0, 0.22), 0.55], [Vector3(s * 1.45, 0, -0.18), 1.0], [Vector3(0, 0, -0.25), 0.0], [Vector3(0, 0, -0.2), 0.0], [Vector3(s * 0.24, 0, -0.85), 0.0], [Vector3(0, 0, -0.75), 0.0]]:
			st.set_uv(Vector2(v[1], 0))
			st.set_normal(Vector3.UP)
			st.add_vertex(v[0])
	st.set_material(_shader("north bird", BIRD))
	var bird := st.commit()
	for i: int in [Data.PASSES[0] - 60, Data.PASSES[1] - 120, Data.PASSES[1] + 40, Data.PASSES[1] + 260]:
		var at: Array[Transform3D] = []
		for k in 3:
			at.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 1.4), land.point(i + k * 7, 30.0 - k * 22.0, 17.0 + k * 6.0)))
		_many(bird, at, 600.0, [], false)
		(main.get_child(-1) as MultiMeshInstance3D).extra_cull_margin = 60.0 # the shader moves them

# ---------------- Sound ----------------
# Made from noise like the game's other sounds; the ends are blended, so a loop has no join to hear.
func _loop(secs: float, low: float, high: float) -> AudioStreamWAV:
	var d: PackedFloat32Array = main.sfx._noise(secs + 0.4, low, high)
	var n := int(secs * main.sfx.MIX)
	for i in d.size() - n:
		var u := float(i) / (d.size() - n)
		d[i] = d[i] * sqrt(u) + d[n + i] * sqrt(1.0 - u)
	d.resize(n)
	d.append(d[0]) # the engine plays the frame at loop_end too: without this one it read outside the memory and crashed the phone
	var w: AudioStreamWAV = main.sfx._wav(d)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	return w

func _ready() -> void:
	_sounds.call_deferred()

func _sounds() -> void: # after main.gd has made its own; regions.gd has them made on its thread
	if _bird:
		return
	var water := _loop(2.6, 2600.0, 140.0)
	for p: AudioStreamPlayer3D in find_children("Roar*", "AudioStreamPlayer3D", true, false):
		p.stream = water
		p.autoplay = true
		if p.is_inside_tree():
			p.play(_rng.randf() * 2.0)
	_wind = AudioStreamPlayer.new()
	_wind.bus = &"EFFECTS"
	_wind.stream = _loop(4.0, 520.0, 60.0)
	_wind.volume_db = -60.0
	_wind.autoplay = true
	add_child(_wind)
	_bird = AudioStreamPlayer.new()
	_bird.bus = &"EFFECTS"
	_bird.stream = main.sfx._wav(main.sfx._chirp())
	add_child(_bird)

func _process(delta: float) -> void:
	if _bird == null:
		return
	var p: Vector3 = main.car.global_position
	var storm: float = main.weather._look.get("snow", 0.0)
	var blow := clampf(smoothstep(170.0, 520.0, p.y) * 0.55 + storm * 0.6, 0.0, 1.0) * (0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.0007) * sin(Time.get_ticks_msec() * 0.0019))
	_wind.volume_db = lerpf(_wind.volume_db, linear_to_db(maxf(blow, 0.001)) - 9.0, 1.0 - exp(-2.0 * delta))
	_wind.pitch_scale = 0.8 + 0.5 * blow
	_bird_t -= delta
	if _bird_t < 0.0:
		_bird_t = _rng.randf_range(2.5, 8.0)
		if p.z > main._trk[Data.FEET[1]].y and not main.weather._rain.visible and main.weather.mode != "NIGHT":
			_bird.pitch_scale = _rng.randf_range(0.75, 1.15)
			_bird.volume_db = _rng.randf_range(-26.0, -17.0)
			_bird.play()
