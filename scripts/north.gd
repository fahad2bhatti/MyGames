extends Node3D
# The northern road: a map of its own. One road of 23 km from south to north over three mountains, each starting where the last
# one ends: CHEENAR PASS (green), SHEESHA PASS (rock) and BARFANI TOP (snow). tools/make_north.py lays the road and the land.
# The land has 700 000 points, too many to build meshes from while a phone waits: the graphics chip reads them from a picture
# and lifts flat squares into place. The solid ground is made of the same numbers.

const Gfx := preload("res://scripts/gfx.gd")
const Data := preload("res://scripts/north_data.gd")
const Life := preload("res://scripts/north_life.gd")
const HALF := 5.0      # half width of the asphalt
const VERGE := 1.6     # gravel beside it
const RAIL := 6.4      # m from the middle to the face of the rail
const TILE := 40       # cells along one side of a drawn square
const PIECE := 60      # points of the road in one mesh
const NEAR := 420.0    # m: closer than this the land is drawn in full detail
const ENDS := 12       # points at both ends that nobody drives on: a wall stands there
const SKY := {} # the look of a clear day is the shared one
const WEATHER := [ # along the road: point, weather.gd's look there; between two points it changes slowly
	[0, "CLEAR"], [420, "CLEAR"], [700, "CLOUDY"], [900, "RAIN"], [1330, "RAIN"], [1560, "CLOUDY"], [1850, "CLEAR"], # CHEENAR: rain over the pass
	[2750, "CLEAR"], [3050, "CLOUDY"], [3420, "CLOUDS"], [3720, "CLOUDS"], [3950, "CLOUDY"], # SHEESHA: into the clouds
	[4350, "CLOUDY"], [4650, "SNOW"], [5650, "SNOW"], [5980, "BLIZZARD"], [6330, "BLIZZARD"], [6650, "SNOW"], [7350, "SNOW"], [7690, "CLOUDY"]] # BARFANI
const LAND := """
shader_type spatial;
render_mode specular_disabled;
uniform sampler2D heights : filter_nearest, repeat_disable;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D bump : filter_linear_mipmap, repeat_enable;
uniform vec2 at;
uniform ivec2 size;
uniform float cell;
uniform vec2 zones; // z where the rock begins, z where the snow begins
varying vec3 wp;
varying vec3 wn;
float h(ivec2 p) { return texelFetch(heights, clamp(p, ivec2(0), size - 1), 0).r; }
void vertex() { // UV.x: how far this point hangs down: the squares' skirts hide the gaps between fine and coarse ones
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ivec2 p = ivec2(round((wp.xz - at) / cell));
	float y = h(p);
	VERTEX.y = y - UV.x;
	wp.y = y;
	wn = normalize(vec3(h(p - ivec2(1, 0)) - h(p + ivec2(1, 0)), 2.0 * cell, h(p - ivec2(0, 1)) - h(p + ivec2(0, 1))));
	NORMAL = wn;
}
void fragment() {
	vec3 n = normalize(wn);
	float near = 1.0 - smoothstep(120.0, 600.0, length(wp - CAMERA_POSITION_WORLD));
	vec3 big = texture(detail, wp.xz * 0.0035).rgb;
	vec3 mid = texture(detail, wp.xz * 0.045).rgb;
	float wander = (big.r - 0.5) * 260.0;
	float rocky = smoothstep(130.0, -130.0, wp.z + wander - zones.x);
	float snowy = max(smoothstep(130.0, -130.0, wp.z + wander - zones.y), smoothstep(430.0, 510.0, wp.y + (mid.r - 0.5) * 50.0 + (big.g - 0.5) * 60.0));
	vec3 grass = mix(vec3(0.075, 0.13, 0.035), vec3(0.17, 0.19, 0.055), smoothstep(0.35, 0.75, big.g)) * mix(0.75, 1.2, mix(0.5, mid.g, near));
	vec3 scree = mix(vec3(0.20, 0.165, 0.125), vec3(0.30, 0.26, 0.21), big.g) * mix(0.75, 1.2, mix(0.5, mid.g, near));
	vec3 col = mix(grass, scree, rocky);
	// steep ground is bare rock, looked at from three sides so that walls are not stretched
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	vec3 r = texture(detail, wp.zy * 0.04).rgb * w.x + mid * w.y + texture(detail, wp.xy * 0.04).rgb * w.z;
	r = mix(texture(detail, wp.zy * 0.0041).rgb * w.x + big * w.y + texture(detail, wp.xy * 0.0041).rgb * w.z, r, 0.15 + 0.85 * near); // far off the small pattern repeats visibly
	mid = mix(big, mid, 0.2 + 0.8 * near);
	vec3 stone = mix(vec3(0.23, 0.22, 0.20), vec3(0.27, 0.21, 0.16), rocky) * mix(0.5, 1.4, r.r) * mix(1.0, smoothstep(0.02, 0.16, r.b) * 0.5 + 0.55, near);
	float steep = smoothstep(0.20, 0.36, 1.0 - n.y + (mid.b - 0.5) * 0.18);
	col = mix(col, stone, steep);
	col = mix(col, mix(vec3(0.54, 0.60, 0.70), vec3(0.74, 0.78, 0.84), mid.r), snowy * (1.0 - smoothstep(0.34, 0.5, 1.0 - n.y + (mid.b - 0.5) * 0.2)));
	ALBEDO = col;
	ROUGHNESS = 0.95;
	vec2 b = (texture(bump, wp.xz * 0.06).rg - 0.5) * 2.0 * near * mix(0.3, 0.9, steep);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + vec3(b.x, 0.0, b.y)), 0.0)).xyz);
}
"""

var life: Node3D
var _main: Node
var _hd: PackedFloat32Array

func build(main: Node) -> void:
	_main = main
	var r := Data.road()
	for i in r.size() / 3:
		main._trk.append(Vector2(r[3 * i], r[3 * i + 1]))
		main._trk_y.append(r[3 * i + 2])
	_hd = FileAccess.get_file_as_bytes("res://assets/north_land.bin").to_float32_array()
	Gfx._textures()
	_draw_land()
	_solid_land()
	_road()
	_rivers()
	life = Life.new()
	life.name = "Life"
	add_child(life)
	life.build(self)

func dress() -> void: # after the sky, the car and its dust are there
	_main._env.fog_density = 0.0005

# ---------------- Land ----------------
func _square(step: int) -> ArrayMesh: # flat, TILE cells wide, a point every `step` cells, with skirts
	var n := TILE / step + 1
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in range(-1, n + 1):
		for i in range(-1, n + 1):
			v.append(Vector3(clampi(i, 0, n - 1), 0, clampi(j, 0, n - 1)) * step * Data.CELL)
			uv.append(Vector2(0.0 if i >= 0 and j >= 0 and i < n and j < n else 14.0, 0))
	var w := n + 2
	for j in w - 1:
		for i in w - 1:
			var k := j * w + i
			idx.append_array([k, k + 1, k + w, k + 1, k + w + 1, k + w])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m

func _draw_land() -> void:
	var m := ShaderMaterial.new()
	m.shader = Gfx._shader("north", LAND)
	m.set_shader_parameter("heights", ImageTexture.create_from_image(Image.create_from_data(Data.SIZE.x, Data.SIZE.y, false, Image.FORMAT_RF, _hd.to_byte_array())))
	m.set_shader_parameter("detail", Gfx._detail)
	m.set_shader_parameter("bump", Gfx._bump)
	m.set_shader_parameter("at", Data.AT)
	m.set_shader_parameter("size", Data.SIZE)
	m.set_shader_parameter("cell", Data.CELL)
	m.set_shader_parameter("zones", Vector2(_main._trk[Data.FEET[1]].y, _main._trk[Data.FEET[2]].y))
	var fine := _square(1)
	var coarse := _square(4)
	var spans := Data.spans()
	var side := TILE * Data.CELL
	var k := 0
	for j in (Data.SIZE.y - 1) / TILE:
		for i in (Data.SIZE.x - 1) / TILE:
			for mesh: ArrayMesh in [fine, coarse]:
				var mi := MeshInstance3D.new()
				mi.mesh = mesh
				mi.material_override = m
				mi.position = Vector3(Data.AT.x + i * side, 0, Data.AT.y + j * side)
				mi.custom_aabb = AABB(Vector3(0, spans[k] - 14.0, 0), Vector3(side, spans[k + 1] - spans[k] + 14.0, side))
				if mesh == fine:
					mi.visibility_range_end = NEAR
				else:
					mi.visibility_range_begin = NEAR
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mi)
			k += 2

func _solid_land() -> void:
	var hs := HeightMapShape3D.new()
	hs.map_width = Data.SIZE.x
	hs.map_depth = Data.SIZE.y
	hs.map_data = _hd
	var cs := CollisionShape3D.new()
	cs.shape = hs
	cs.scale = Vector3(Data.CELL, 1, Data.CELL)
	var body := StaticBody3D.new()
	body.position = Vector3(Data.AT.x + (Data.SIZE.x - 1) * Data.CELL * 0.5, 0, Data.AT.y + (Data.SIZE.y - 1) * Data.CELL * 0.5)
	body.add_child(cs)
	add_child(body)

func ground(p: Vector3) -> float: # height of the land under p
	var u := clampf((p.x - Data.AT.x) / Data.CELL, 0.0, Data.SIZE.x - 1.001)
	var v := clampf((p.z - Data.AT.y) / Data.CELL, 0.0, Data.SIZE.y - 1.001)
	var k := int(v) * Data.SIZE.x + int(u)
	return lerpf(lerpf(_hd[k], _hd[k + 1], fposmod(u, 1.0)), lerpf(_hd[k + Data.SIZE.x], _hd[k + Data.SIZE.x + 1], fposmod(u, 1.0)), fposmod(v, 1.0))

# ---------------- Road ----------------
func _left(i: int) -> Vector2: # the ends are not joined, unlike the other roads
	var t: Vector2 = (_main._trk[mini(i + 1, _main._trk.size() - 1)] - _main._trk[maxi(i - 1, 0)]).normalized()
	return Vector2(t.y, -t.x)

func point(i: int, off: float, up := 0.0) -> Vector3:
	var q: Vector2 = _main._trk[i] + _left(i) * off
	return Vector3(q.x, _main._trk_y[i] + up, q.y)

# A band along the road between two lines [m to the left, m up], from point a to b. UV: m from the middle, m along.
func _band(st: SurfaceTool, a: int, b: int, from: Vector2, to: Vector2) -> void:
	for i in range(a, b):
		var p := [point(i, from.x, from.y), point(i + 1, from.x, from.y), point(i + 1, to.x, to.y), point(i, to.x, to.y)]
		var uv := [Vector2(from.x, i * Data.STEP), Vector2(from.x, (i + 1) * Data.STEP), Vector2(to.x, (i + 1) * Data.STEP), Vector2(to.x, i * Data.STEP)]
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.set_uv(uv[k])
			st.add_vertex(p[k])

func _mesh(nm: String, a: int, b: int, bands: Array, mat: Material, solid: StringName, reach := 0.0) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for l: Array in bands:
		_band(st, a, b, l[0], l[1])
	st.index()
	st.generate_normals()
	st.set_material(mat)
	var mi := MeshInstance3D.new()
	mi.name = nm # car.gd reads the grip from it
	mi.mesh = st.commit()
	mi.visibility_range_end = reach
	add_child(mi)
	if solid != &"":
		mi.create_trimesh_collision()
		if solid == &"rail":
			mi.get_child(0).add_to_group(&"rail")
	return mi

func _road() -> void:
	var n: int = _main._trk.size()
	var code := Gfx.SURFACE_SHADER.replace("uniform float tint", "uniform float snow_z;\nuniform vec4 falls[5];\nuniform float tint")
	var cut := code.find("	if (wet > 0.0) {")
	var dry := code.left(cut)
	var wetness := code.substr(cut)
	var asphalt := ShaderMaterial.new() # the valley road's asphalt with this road's lines on it
	asphalt.shader = Gfx._shader("north road", dry.replace("\tALBEDO = col;", """	float x = abs(UV.x);
	float aa = fwidth(UV.x) + 0.01;
	float line = 1.0 - smoothstep(0.07, 0.07 + aa, abs(x - 4.7));
	col = mix(col, vec3(0.62), line * mix(0.6, 0.95, d.g));
	col = mix(col, vec3(0.62, 0.42, 0.04), (1.0 - smoothstep(0.07, 0.07 + aa, abs(x - 0.13))) * mix(0.6, 0.95, d.g));
	float snow = smoothstep(120.0, -120.0, wp.z + (big.r - 0.5) * 200.0 - snow_z);
	snow *= smoothstep(3.2, 5.6, x + (d.r - 0.5) * 2.2 + (big.g - 0.5) * 3.0);
	col = mix(col, vec3(0.62, 0.67, 0.75) * mix(0.85, 1.1, d.g), snow);
	float soak = wet;
	for (int i = 0; i < 5; i++) soak = max(soak, falls[i].w * smoothstep(32.0, 9.0, distance(wp.xz, falls[i].xz) + (d.r - 0.5) * 8.0)); // spray of a waterfall
	soak *= 1.0 - snow;
	ALBEDO = col;""") + wetness.replace("wet", "soak"))
	_zone(asphalt)
	var like := Gfx._surface_mat(Color(0.075, 0.075, 0.08), 0.22, 0.28, 0.14, 0.2, 0.62, 0.92, 0.18, false)
	for u: Dictionary in like.shader.get_shader_uniform_list():
		asphalt.set_shader_parameter(u.name, like.get_shader_parameter(u.name))
	var gravel: ShaderMaterial = asphalt.duplicate() # the same shader: snow and spray do not stop at the edge
	like = Gfx._surface_mat(Color(0.20, 0.17, 0.14), 0.35, 0.35, 0.18, 0.45, 0.85, 1.0, 0.45, false)
	for u: Dictionary in like.shader.get_shader_uniform_list():
		gravel.set_shader_parameter(u.name, like.get_shader_parameter(u.name))
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.42, 0.44, 0.46)
	steel.metallic = 0.5
	steel.roughness = 0.5
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	var a := 0
	while a < n - 1:
		var b := mini(a + PIECE, n - 1)
		var k := a / PIECE
		_mesh("Road%d" % k, a, b, [[Vector2(HALF, 0), Vector2(-HALF, 0)]], asphalt, &"road", 1800.0).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var out := HALF + VERGE
		_mesh("Shoulder%d" % k, a, b, [[Vector2(out, -0.05), Vector2(HALF, 0)], [Vector2(-HALF, 0), Vector2(-out, -0.05)],
				[Vector2(out + 1.6, -1.6), Vector2(out, -0.05)], [Vector2(-out, -0.05), Vector2(-out - 1.6, -1.6)]], gravel, &"road", 900.0).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mesh("Rail%d" % k, a, b, [[Vector2(RAIL, 0.75), Vector2(RAIL, 0.40)], [Vector2(-RAIL, 0.40), Vector2(-RAIL, 0.75)]], steel, &"", 420.0)
		var wall := _mesh("Stop%d" % k, a, b, [[Vector2(RAIL + 0.5, 3.0), Vector2(RAIL + 0.5, -1.0)], [Vector2(-RAIL - 0.5, -1.0), Vector2(-RAIL - 0.5, 3.0)]], null, &"rail")
		wall.visible = false # only behind the rail that guard() works out
		a = b
	var post := BoxMesh.new()
	post.size = Vector3(0.12, 1.3, 0.14)
	post.material = steel
	for from in range(0, n, PIECE * 2):
		var at: Array[Transform3D] = []
		for i in range(from, mini(from + PIECE * 2, n)):
			for side: float in [-1.0, 1.0]:
				at.append(Transform3D(Basis(Vector3.UP, -_left(i).angle()), point(i, side * (RAIL + 0.09), 0.05)))
		var mm: MultiMeshInstance3D = _main._mm(post, at, false)
		mm.visibility_range_end = 250.0 + PIECE * Data.STEP
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i: int in [ENDS, n - 1 - ENDS]:
		var shape := BoxShape3D.new()
		shape.size = Vector3(2.0 * RAIL + 2.0, 6.0, 1.0)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		var body := StaticBody3D.new()
		body.add_child(cs)
		body.add_to_group(&"solid")
		add_child(body)
		var l := _left(i)
		body.global_transform = Transform3D(Basis(Vector3(l.x, 0, l.y), Vector3.UP, Vector3(l.x, 0, l.y).cross(Vector3.UP)), point(i, 0.0, 2.0))

func _zone(m: ShaderMaterial) -> void:
	m.set_shader_parameter("snow_z", _main._trk[Data.FEET[2]].y)
	var at := []
	for f: Vector3 in Data.FALLS:
		var p := point(int(f.x), f.y * 16.0)
		at.append(Vector4(p.x, p.y, p.z, float(int(f.x) < Data.FEET[2]))) # the last ones are ice
	m.set_shader_parameter("falls", at)

func guard(p: Vector3) -> Array: # car.gd: [left, m from the centreline, m to the rail]
	var near: Vector2 = _main._nearest(p)
	var last: int = _main._trk.size() - 1
	var i := mini(int(near.x), last)
	var l := _left(i).lerp(_left(mini(i + 1, last)), fposmod(near.x, 1.0)).normalized()
	var held: bool = absf(near.y) < RAIL + 3.0 and absf(p.y - _main._trk_y[i]) < 6.0
	return [Vector3(l.x, 0, l.y), near.y, RAIL if held else INF]

func lost(p: Vector3) -> bool: # over the rail and down the mountain
	return absf(_main._nearest(p).y) > 12.0

# ---------------- Rivers ----------------
func _rivers() -> void:
	var water: ShaderMaterial = Gfx._water_mat()
	water.set_shader_parameter("shallow", Color(0.10, 0.46, 0.50)) # glacier water
	water.set_shader_parameter("deep", Color(0.02, 0.24, 0.31))
	var pool := PlaneMesh.new()
	pool.size = Vector2(Data.LAKE.z, Data.LAKE.w) * 2.7
	pool.material = water
	var lake := MeshInstance3D.new()
	lake.name = "Lake"
	lake.mesh = pool
	lake.position = Vector3(Data.LAKE.x, Data.rivers()[1][2] + 0.03, Data.LAKE.y)
	lake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lake)
	for r: PackedFloat32Array in Data.rivers():
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var n := r.size() / 3
		var side := func(i: int, off: float) -> Vector3:
			var a := Vector2(r[3 * maxi(i - 1, 0)], r[3 * maxi(i - 1, 0) + 1])
			var b := Vector2(r[3 * mini(i + 1, n - 1)], r[3 * mini(i + 1, n - 1) + 1])
			var t := (b - a).normalized()
			return Vector3(r[3 * i] + t.y * off, r[3 * i + 2], r[3 * i + 1] - t.x * off)
		for i in n - 1:
			for v: Vector3 in [side.call(i, 24.0), side.call(i + 1, 24.0), side.call(i + 1, -24.0), side.call(i, 24.0), side.call(i + 1, -24.0), side.call(i, -24.0)]:
				st.set_normal(Vector3.UP)
				st.add_vertex(v)
		st.set_material(water)
		var mi := MeshInstance3D.new()
		mi.name = "River"
		mi.mesh = st.commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
