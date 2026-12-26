extends Node3D
# The tools and models that stand beside a road, shared by the northern road (north_life.gd, north_stops.gd) and the valley
# (valley_life.gd). land: the map's script, with point(i, off) = the place off m to the left of the road's point i, and _left(i).

const Gfx := preload("res://scripts/gfx.gd")
const Fantasy := preload("res://scripts/fantasy_trees.gd")
const WOOD := Color(0.30, 0.20, 0.12)
const STONE := Color(0.36, 0.33, 0.29)
const CLOTH := [Color(0.10, 0.25, 0.62), Color(0.85, 0.85, 0.82), Color(0.72, 0.10, 0.08), Color(0.10, 0.42, 0.16), Color(0.86, 0.62, 0.08)]
# leaves of the fantasy trees
const GOLD := Color(0.88, 0.60, 0.14)
const ORANGE := Color(0.780, 0.541, 0.322) # ochre #C78A52
const RED := Color(0.612, 0.384, 0.290) # rust #9C624A
const PINK := Color(0.80, 0.22, 0.42)
const VIOLET := Color(0.42, 0.17, 0.62)
const GREEN1 := Color(0.26, 0.46, 0.09)
const GREEN2 := Color(0.15, 0.35, 0.10)
const DRY := Color(0.54, 0.40, 0.18)
const LEAVES: Array[Color] = [Color(0.15, 0.33, 0.09), Color(0.21, 0.40, 0.10), Color(0.12, 0.27, 0.09), Color(0.27, 0.45, 0.11)] # of a wood
const THIN: Array[Color] = [Color(0.28, 0.34, 0.10), Color(0.38, 0.37, 0.12)] # acacias
const BUSH_TINTS: Array[Color] = [Color(0.18, 0.34, 0.09), Color(0.24, 0.39, 0.10), Color(0.32, 0.36, 0.11)]
const LOT := 80.0 # m: chunks of 50-100 m, matching Fantasy.CHUNK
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

var land: Node3D
var main: Node
var paint: StandardMaterial3D # takes the pieces' colours
var leaf: ShaderMaterial
var cloth: ShaderMaterial
var _fantasy: Fantasy
var _woods_ := {} # what _tree_kind() gave -> how it looks
var _base_tuft: ArrayMesh
var _base_rock: ArrayMesh
var _rng := RandomNumberGenerator.new()
var grid_at: Vector2     # the land's grid: corner, points, m between them
var grid_size: Vector2i
var grid_cell: float
var _taken := PackedByteArray() # per point of it: 2 on the road or in water, 1 close beside

func begin(of: Node3D, seed_: int, corner: Vector2, points: Vector2i, step: float) -> void:
	land = of
	colours(land._main)
	_rng.seed = seed_
	_fantasy = Fantasy.new()
	add_child(_fantasy)
	_base_rock = _stone(19, STONE * 0.95, Color(0.22, 0.27, 0.14))
	var tuft_blades := []
	for k in 7:
		var a := k * TAU / 7.0
		var w := Vector3(cos(a), 0, sin(a))
		tuft_blades.append([w * 0.08, w * 0.42 + Vector3.UP * (0.34 + 0.12 * (k % 2)), 0.055, Color(0.06, 0.12, 0.03), Color(0.16, 0.26, 0.06)])
	_base_tuft = _leaves(tuft_blades)
	grid_at = corner
	grid_size = points
	grid_cell = step
	_taken.resize(points.x * points.y)

func colours(of: Node) -> void: # enough for the models alone, without a road
	main = of
	paint = StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.roughness = 0.95
	leaf = _shader("north leaf", SWAY)
	cloth = _shader("north leaf", SWAY)
	cloth.set_shader_parameter("cloth", 1.0)

# ---------------- Tools ----------------
func _shader(nm: String, code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Gfx._shader(nm, code)
	if code.contains("sampler2D detail"):
		m.set_shader_parameter("detail", Gfx._detail)
	return m

func _cell(q: Vector2) -> Vector2i:
	return Vector2i(((q - grid_at) / grid_cell).round())

func _block(q: Vector2, r: float, how := 2) -> void:
	var c := _cell(q)
	var n := ceili(r / grid_cell)
	for z in range(maxi(c.y - n, 0), mini(c.y + n, grid_size.y - 1) + 1):
		for x in range(maxi(c.x - n, 0), mini(c.x + n, grid_size.x - 1) + 1):
			if (Vector2(x, z) * grid_cell + grid_at).distance_to(q) <= r:
				var k := z * grid_size.x + x
				_taken[k] = maxi(_taken[k], how)

func _block_box(r: Rect2) -> void:
	var a := _cell(r.position).clamp(Vector2i.ZERO, grid_size)
	var b := (_cell(r.end) + Vector2i.ONE).clamp(Vector2i.ZERO, grid_size)
	for z in range(a.y, b.y):
		for x in range(a.x, b.x):
			_taken[z * grid_size.x + x] = 2

func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)

func _free(q: Vector2, how := 0) -> bool:
	var c := _cell(q)
	return c.x > 1 and c.y > 1 and c.x < grid_size.x - 2 and c.y < grid_size.y - 2 and _taken[c.y * grid_size.x + c.x] <= how

func _on(q: Vector2, up := 0.0) -> Vector3:
	return Vector3(q.x, land.ground(Vector3(q.x, 0, q.y)) + up, q.y)

func _steep(q: Vector2, r := 3.0) -> float: # m up per m
	Gfx.rest() # every loop that plants something comes through here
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
		Gfx.rest()
	st.index()
	st.set_material(mat if mat else paint)
	return st.commit()

func _one(mesh: Mesh, at: Transform3D, reach: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = at
	mi.visibility_range_end = reach
	add_child(mi)
	Gfx.rest()
	return mi

func _many(mesh: Mesh, at: Array[Transform3D], reach: float, tint: Array[Color] = [], shade := true) -> void:
	if at.is_empty():
		return
	if _woods_.has(mesh):
		_wood(_woods_[mesh], at, reach)
		return
	Gfx.rest()
	var mm: MultiMeshInstance3D = main._mm(mesh, at, not tint.is_empty(), tint)
	mm.visibility_range_end = reach
	if not shade:
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _stone(seed_: int, under: Color, over: Color) -> ArrayMesh: # over: what lies on top of it: moss or snow
	var nz := FastNoiseLite.new()
	nz.seed = seed_
	nz.frequency = 0.75
	var ball: Array = main._points(main._ball(1.0, 10, 6))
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
# A kind of fantasy tree for _many(), which knows it by this empty mesh. shape: as in _groves().
func _tree_kind(shape: Vector2, tints: Array[Color], snow := 0.0, model := "Wood") -> ArrayMesh:
	var name_ := ArrayMesh.new()
	_woods_[name_] = [shape, tints, snow, model]
	return name_

func _forest(snow := 0.0) -> Array[ArrayMesh]: # three shapes of tall trees
	return [_tree_kind(Vector2(1.35, 1.9), LEAVES, snow), _tree_kind(Vector2(1.6, 1.7), LEAVES, snow), _tree_kind(Vector2(1.15, 1.5), LEAVES, snow)]

func _wood(how: Array, at: Array[Transform3D], reach: float) -> void:
	var shape: Vector2 = how[0]
	var stood := {}
	var lots := {}
	for t in at:
		var q := _flat(t.origin)
		var place := Vector2i((q / (3.2 * shape.x)).round())
		if stood.has(place): # their crowns would stand in each other
			continue
		stood[place] = true
		var lot := Vector2i((q / LOT).floor()) if how[3] == "Wood" else Vector2i.ZERO
		if not lots.has(lot):
			lots[lot] = [] as Array[Transform3D]
		lots[lot].append(t * Transform3D(Basis.from_scale(Vector3(shape.x, shape.y, shape.x)), Vector3.ZERO))
	for lot: Vector2i in lots:
		_fantasy.grove(lots[lot], how[1], false, how[2], reach, how[3])

func _greens() -> Dictionary: # what grows low: bush, fern, thorn, three flowers; and a fallen log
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
	return {bush = bush, fern = _leaves(fern), thorn = _leaves(thorn), flowers = flowers, log = log_}

# ---------------- What people made ----------------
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

func _smoke(at: Vector3) -> void: # out of a chimney
	var smoke: CPUParticles3D = main._puffs(14, 6.0, 0.9, 4.5, 0.28)
	smoke.position = at
	smoke.color = Color(0.68, 0.69, 0.72)
	smoke.direction = Vector3(0.3, 1, 0.1)
	smoke.spread = 8.0
	smoke.gravity = Vector3(0.25, 0.1, 0.1)
	smoke.initial_velocity_min = 0.9
	smoke.initial_velocity_max = 1.5
	smoke.tree_entered.connect(smoke.set_emitting.bind(true)) # it asks for its place in the scene, see regions.gd
	smoke.visibility_range_end = 420.0
	smoke.reparent(self, false)

func _mud(c: Color, well: bool) -> ArrayMesh: # flat roofs, a yard behind a low wall
	var parts := [[_box(7.0, 4.4, 4.6), _at(0, 1.0, -2.0), c], [_box(7.4, 0.25, 5.0), _at(0, 3.2, -2.0), c * 0.75], [_box(3.4, 3.7, 3.8), _at(-5.0, 0.7, -1.8), c * 0.9], [_box(1.1, 2.0, 0.1), _at(0.6, 1.0, 0.33), Color(0.03, 0.12, 0.16)],
		[_box(0.8, 0.7, 0.1), _at(-1.6, 1.8, 0.33), Color(0.03, 0.025, 0.02)], [_box(0.8, 0.7, 0.1), _at(2.6, 1.8, 0.33), Color(0.03, 0.025, 0.02)]]
	for x in 6:
		parts.append([_pole(0.07, 0.07, 0.7, 5), _at(-3.0 + x * 1.2, 2.8, 0.5, Vector3(PI / 2, 0, 0)), WOOD])
	for w: Array in [[-7.0, 2.4, 0.3, 6.0], [7.0, 2.4, 0.3, 6.0], [-4.3, 5.4, 5.6, 0.3], [4.3, 5.4, 5.6, 0.3]]:
		parts.append([_box(w[2], 2.6, w[3]), _at(w[0], 0.1, w[1]), c * 0.85])
	if well:
		parts.append([_box(2.6, 1.0, 1.6), _at(9.4, 0.3, 4.0), Color(0.30, 0.30, 0.29)])
		parts.append([_box(2.3, 0.05, 1.3), _at(9.4, 0.79, 4.0), Color(0.03, 0.14, 0.16)])
		parts.append([_pole(0.14, 0.14, 2.0, 7), _at(8.0, 1.2, 4.0, Vector3(0, 0, -1.1)), Color(0.05, 0.16, 0.30)])
	return _baked(parts)

func _stack() -> ArrayMesh: # of hay
	return _baked([[_pole(1.7, 1.9, 2.2, 10), _at(0, 1.0, 0), Color(0.42, 0.30, 0.09)], [_pole(2.1, 0.1, 1.7, 10), _at(0, 2.9, 0), Color(0.48, 0.35, 0.12)]])

func _goat(eats: bool) -> ArrayMesh:
	var c := Color.WHITE * 0.75
	var down := 0.62 if eats else 1.12
	var parts := [[_box(0.36, 0.42, 0.95), _at(0, 0.72, 0), c], [_box(0.3, 0.2, 0.8), _at(0, 0.48, 0), c * 0.85], [_box(0.2, 0.2, 0.55), _at(0, (0.8 + down) * 0.5, 0.55, Vector3(0.7 if eats else -0.8, 0, 0)), c],
		[_box(0.17, 0.2, 0.36), _at(0, down, 0.82, Vector3(0.9 if eats else 0.2, 0, 0)), c * 0.9], [_box(0.08, 0.12, 0.1), _at(0, 0.95, -0.5), c]]
	for x: float in [-0.12, 0.12]:
		parts.append([_pole(0.03, 0.01, 0.34, 4), _at(x * 0.6, down + 0.2, 0.68, Vector3(-0.8, 0, 0)), Color(0.16, 0.13, 0.10)])
		for z: float in [-0.36, 0.36]:
			parts.append([_box(0.09, 0.55, 0.09), _at(x, 0.26, z), c * 0.6])
	return _baked(parts)

func _power_line(from: int, end: int, side: float, step := 15) -> void: # poles with three wires; side 1: left of the road
	var pole: ArrayMesh = _baked([[_pole(0.17, 0.11, 10.0, 6), _at(0, 4.6, 0), Color(0.23, 0.22, 0.20)], [_box(2.6, 0.14, 0.14), _at(0, 9.1, 0), Color(0.30, 0.30, 0.29)], [_pole(0.06, 0.06, 0.3, 5), _at(-1.2, 9.3, 0), Color(0.62, 0.61, 0.57)], [_pole(0.06, 0.06, 0.3, 5), _at(0, 9.75, 0), Color(0.62, 0.61, 0.57)], [_pole(0.06, 0.06, 0.3, 5), _at(1.2, 9.3, 0), Color(0.62, 0.61, 0.57)]])
	var thin := StandardMaterial3D.new()
	thin.albedo_color = Color(0.05, 0.05, 0.055)
	thin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	thin.cull_mode = BaseMaterial3D.CULL_DISABLED
	while from < end:
		var to: int = mini(from + 8 * step, end)
		var at: Array[Transform3D] = []
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var last := Transform3D.IDENTITY
		for i in range(from, to + 1, step):
			var p: Vector3 = land.point(i, side * 11.0)
			p.y = maxf(_on(_flat(p)).y, p.y - 3.0)
			var l: Vector2 = land._left(i)
			var t := Transform3D(Basis(Vector3.UP, -l.angle()), p)
			at.append(t)
			for k in step: # no tree in the wires
				_block(_flat(land.point(i + k, side * 11.0)), 5.0)
			if i > from:
				for w: Vector3 in [Vector3(-1.2, 9.45, 0), Vector3(0, 9.9, 0), Vector3(1.2, 9.45, 0)]:
					for s in 6:
						var a := (last * w).lerp(t * w, s / 6.0) + Vector3.DOWN * 4.4 * (s / 6.0) * (1.0 - s / 6.0)
						var b := (last * w).lerp(t * w, (s + 1) / 6.0) + Vector3.DOWN * 4.4 * ((s + 1) / 6.0) * (1.0 - (s + 1) / 6.0)
						for v: Vector3 in [a, b, b + Vector3.UP * 0.05, a, b + Vector3.UP * 0.05, a + Vector3.UP * 0.05]:
							st.add_vertex(v)
			last = t
		st.set_material(thin)
		_one(st.commit(), Transform3D.IDENTITY, 520.0).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_many(pole, at, 700.0, [] as Array[Color], false)
		from = to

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

# Groups of hero trees: 1 large, 2 medium, and 3-4 bushes with small grass tufts and stones under the trunks.
# near, far: m from the road to their middles; shape: how many times as wide and as high as the hero model.
func _groves(from: int, to: int, gap: float, count: int, near: float, far: float, shape: Vector2, tints: Array[Color], bare := false, snow := 0.0) -> void:
	var n_trees := maxi(3, count) if Gfx.high() else maxi(2, ceili(count * 0.5))
	var where_ := from + gap * _rng.randf()
	var grass_at: Array[Transform3D] = []
	var stones_at: Array[Transform3D] = []
	while where_ < to:
		var i := int(where_)
		where_ += gap * _rng.randf_range(0.7, 1.3)
		var side := 1.0 if _rng.randf() < 0.5 else -1.0
		for other in 2: # no room on this side: try the other
			var mid := _flat(land.point(i, side * _rng.randf_range(near, far)))
			var in_: Vector2 = land._left(i) * -side * maxf(2.6 * shape.x - 4.5, 0.0) # a wide crown must not hang over the road
			var at: Array[Transform3D] = []
			var shrub_at: Array[Transform3D] = []
			var tree_count := mini(n_trees, 3 if Gfx.high() else 2) if count <= 3 else n_trees
			for k in tree_count * 5:
				var q := mid + Vector2.from_angle(_rng.randf() * TAU) * 8.5 * shape.x * sqrt(_rng.randf())
				var steep := _steep(q)
				if at.size() < tree_count and steep < 1.0 and _free(q) and _free(q + in_):
					# Phase 4.13-4.15: 1 large (1.18-1.40), 2 medium (0.85-1.12), sunk 0.15-0.25 m
					var sc := _rng.randf_range(1.18, 1.40) if at.size() == 0 else (_rng.randf_range(0.85, 1.12) if at.size() < 3 else _rng.randf_range(0.80, 1.35))
					var sink := _rng.randf_range(0.15, 0.25) + steep * 0.5
					at.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(shape.x, shape.y, shape.x) * sc), _on(q, -sink)))
					_block(q, 2.6 * shape.x)
					if Gfx.high():
						for g_i in 2:
							var gq := q + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.7, 2.1)
							if _free(gq, 1):
								grass_at.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.9, 1.45)), _on(gq, -0.08)))
						if _rng.randf() < 0.75:
							var rq := q + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.8, 1.9)
							if _free(rq, 1):
								stones_at.append(Transform3D(Basis.from_euler(Vector3(_rng.randf_range(-0.2, 0.2), _rng.randf() * TAU, _rng.randf_range(-0.2, 0.2))).scaled(Vector3.ONE * _rng.randf_range(0.32, 0.72)), _on(rq, -0.08)))
			if not at.is_empty():
				_fantasy.grove(at, tints, bare, snow)
				if not bare:
					var n_shrubs := _rng.randi_range(3, 4) if Gfx.high() else 2
					for s_i in n_shrubs:
						var host := at[s_i % at.size()].origin
						var sq := _flat(host) + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(1.6, 3.6) * shape.x * 0.65
						if _free(sq, 1) and _steep(sq) < 0.9:
							var bs := _rng.randf_range(0.80, 1.25)
							shrub_at.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * bs), _on(sq, -0.10)))
					if not shrub_at.is_empty():
						var b_tints: Array[Color] = BUSH_TINTS if tints != THIN else THIN
						_fantasy.bushes(shrub_at, b_tints, snow)
				break
			side = -side
	if not grass_at.is_empty():
		_many(_base_tuft, grass_at, 140.0, [] as Array[Color], false)
	if not stones_at.is_empty():
		_many(_base_rock, stones_at, 180.0, [] as Array[Color], false)

func _avenue(from: int, to: int, step: int, shape: Vector2, tints: Array[Color]) -> void: # hero trees along both sides
	var at: Array[Transform3D] = []
	for i in range(from, to, step):
		for side: float in [-1.0, 1.0]:
			if _rng.randf() > 0.75:
				continue
			for off: float in [14.0, 18.0]: # further out where the power line runs
				var q := _flat(land.point(i, side * (off + _rng.randf())))
				if _free(q, 1):
					at.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(shape.x, shape.y, shape.x) * _rng.randf_range(0.82, 1.28)), _on(q, -_rng.randf_range(0.15, 0.25))))
					_block(q, 2.6 * shape.x)
					break
	if not at.is_empty():
		_fantasy.grove(at, tints)

func _tea_house(t: Transform3D, name_: String) -> OmniLight3D: # with benches; returns its lantern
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
	_words(t * _at(0, 3.15, 2.75), name_, Vector2(4.6, 0.6), Color(0.95, 0.80, 0.20), Color(0.40, 0.05, 0.04), 260.0)
	var lantern := OmniLight3D.new()
	lantern.position = t * Vector3(-2.2, 2.0, 3.1)
	lantern.light_color = Color(1.0, 0.72, 0.40)
	lantern.light_energy = 4.0
	lantern.omni_range = 15.0
	lantern.distance_fade_enabled = true
	lantern.distance_fade_begin = 120.0
	add_child(lantern)
	return lantern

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
	_block(_flat(p), 8.0) # nothing may hide it
	_one(_baked([[_box(0.12, 3.8, 0.12), _at(-1.3, 0.9, -0.1), Color(0.4, 0.42, 0.43)], [_box(0.12, 3.8, 0.12), _at(1.3, 0.9, -0.1), Color(0.4, 0.42, 0.43)]]), t, 200.0)
	_words(t * _at(0, 2.5, 0), text, Vector2(3.8, 1.5), ink, back, 240.0)

func _arrows(from: int, to: int, step := 3, tight := 0.24) -> void: # round the outside of every bend that turns more than `tight` within 4 points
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
	for i in range(from, to, step):
		var turn: float = (main._trk[i] - main._trk[i - 4]).angle_to(main._trk[(i + 4) % main._trk.size()] - main._trk[i])
		if absf(turn) > tight:
			if i - last > 33 * step: # the next bend gets its own mesh: one over both would be out of its own reach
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
