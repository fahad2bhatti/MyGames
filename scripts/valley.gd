extends Node3D
# The valley: the ground of the first map (ring road, highway, FALCON PASS, city), and the look of the ring road. The road's
# line, its surface and what is solid come from assets/open_world.glb; the ground from tools/make_valley.gd. What stands
# beside the road is in valley_life.gd.

enum { FARM, FOOT, VILLAGE, PINE, MEADOW, LAKE }
const STRETCHES := [ # the ring's sample from which on the land has this character
	[0, FARM], [52, FOOT], [112, VILLAGE], [204, PINE], [306, MEADOW], [396, FOOT], [446, LAKE], [534, PINE], [636, FARM], [744, MEADOW], [812, FARM]]

const Gfx := preload("res://scripts/gfx.gd")
const Data := preload("res://scripts/valley_data.gd")
const Land := preload("res://scripts/land.gd")
const Hill := preload("res://scripts/mountain.gd")
const Life := preload("res://scripts/valley_life.gd")
const WIDER := 1.6 # see point()
const HALF := 5.0 # half width of the ring road's asphalt
const UNIFORMS := """
uniform sampler2D fields : filter_linear, repeat_disable;
uniform vec4 box; // of the map: its corner, and 1 / size
uniform vec4 lake; // west, north, east, south
uniform float water_y;
"""
const ZONES := """
	float rocky = smoothstep(80.0, 190.0, wp.y + (big.g - 0.5) * 120.0) * 0.8;
	float line = mix(205.0, 325.0, smoothstep(0.0, 160.0, min(wp.x + 1200.0, -wp.x)) * smoothstep(-2560.0, -2400.0, wp.z)); // FALCON PASS is higher
	float snowy = smoothstep(line - 22.0, line + 22.0, wp.y + (mid.r - 0.5) * 30.0 + (big.g - 0.5) * 60.0);
	float tilled = texture(fields, (wp.xz + (big.rb - 0.5) * 150.0 - box.xy) * box.zw).r * smoothstep(0.10, 0.05, 1.0 - n.y);
	float steppe = 0.0;
	vec2 inside = min(wp.xz - lake.xy, lake.zw - wp.xz);
	float sand = 0.55 * step(0.0, min(inside.x, inside.y)) * smoothstep(1.3, 0.3, wp.y - water_y + (mid.g - 0.5) * 1.4);
"""
const VERGE := """	float edge = 1.0 - smoothstep(-0.5, 0.5, abs(UV.x) - 7.1 + (mid.r - 0.5) * 2.2 + (big.b - 0.5) * 1.6);
	vec3 g = texture(detail, wp.xz * 0.35).rgb;
	vec3 stones = vec3(0.033, 0.0242, 0.0168) * mix(0.65, 1.35, g.r) * mix(0.82, 1.18, texture(detail, wp.xz * 0.012).g) + vec3(0.16, 0.155, 0.15) * step(0.865, g.g) * near;
	col = mix(col, stones, edge); // as the gravel of Gfx._surface_mat, running out into the grass
	ALBEDO = col;"""

var land: Land
var asphalt: ShaderMaterial # without lines, for the other roads
var gravel: ShaderMaterial
var turf: ShaderMaterial    # the ground's colours for meshes that are not part of it
var _wild: PackedFloat32Array # FALCON PASS without its road
var _main: Node

func build(main: Node, world: Node) -> void: # after the lines of the roads are planned
	_main = main
	var all := FileAccess.get_file_as_bytes("res://assets/valley_land.bin").to_float32_array()
	var n := Data.SIZE.x * Data.SIZE.y
	land = Land.new(Data.AT, Data.SIZE, Data.CELL, all.slice(0, n))
	_wild = all.slice(n, n + Hill.FW * Hill.FH)
	var fields := Image.create_from_data(Data.TILLED.x, Data.TILLED.y, false, Image.FORMAT_RF, all.slice(n + Hill.FW * Hill.FH).to_byte_array())
	fields.convert(Image.FORMAT_L8) # every phone can filter this one
	var ground_ := _material(fields, false)
	land.draw(self, ground_, Data.spans(), main.city.hole)
	land.solid(self, main.city.open_tunnel(land))
	turf = _material(fields, true)
	main.city.open_mouths(world)
	_road(world, fields)

func _material(fields: Image, plain: bool, verge := false) -> ShaderMaterial:
	var m := Land.material("verge" if verge else "valley", UNIFORMS, ZONES, plain)
	if verge:
		m.shader = Gfx._shader("verge", m.shader.code.replace("	ALBEDO = col;", VERGE).replace("float tilled =", "float tilled = 0.0 *"))
	m.set_shader_parameter("fields", ImageTexture.create_from_image(fields))
	var size := Vector2(Data.TILLED - Vector2i.ONE) * 20.0
	m.set_shader_parameter("box", Vector4(Data.AT.x, Data.AT.y, 1.0 / size.x, 1.0 / size.y))
	var r: Rect2 = Gfx.LAKE.grow(45.0)
	m.set_shader_parameter("lake", Vector4(r.position.x, r.position.y, r.end.x, r.end.y))
	m.set_shader_parameter("water_y", Gfx.WATER_Y)
	return m

func ground(p: Vector3) -> float: # height of the land under p
	return land.ground(Vector2(p.x, p.z))

func wild(q: Vector2) -> float: # ...without the road over FALCON PASS, if q is near it
	return Land.height(_wild, Vector2i(Hill.FW, Hill.FH), (q - Hill.AREA.position) / Hill.CELL) if Hill.AREA.has_point(q) else land.ground(q)

# ---------------- Ring road ----------------
# The Blender meshes keep their shape, which is also what is solid; they get the northern road's lines, gravel and grass.
func _road(world: Node, fields: Image) -> void:
	for nm: String in ["Terrain", "Posts", "Trees", "Rocks", "Shore", "Lamps", "EdgeL", "EdgeR", "Center"]:
		world.find_child(nm, true, false).free()
	asphalt = Gfx._surface_mat(Color(0.15, 0.15, 0.153), 0.22, 0.12, 0.10, 0.2, 0.80, 0.92, 0.07, false)
	gravel = Gfx._surface_mat(Color(0.20, 0.17, 0.14), 0.35, 0.35, 0.18, 0.45, 0.85, 1.0, 0.45, false)
	var lined: ShaderMaterial = asphalt.duplicate()
	lined.shader = Gfx._shader("valley road", Gfx.SURFACE_SHADER.replace("	ALBEDO = col;", Gfx.ROAD_LINES + "	ALBEDO = col;"))
	var verge := _material(fields, true, true)
	for nm: String in ["Road", "ShoulderL", "ShoulderR", "SkirtL", "SkirtR"]:
		var mi := world.find_child(nm, true, false) as MeshInstance3D
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv := PackedVector2Array()
		var half := PackedVector2Array()
		half.resize(v.size())
		half.fill(Vector2(HALF, 0))
		var n: int = _main._trk.size()
		for i in v.size(): # four points for every length of road
			Gfx.rest()
			var k := i / 4
			var p := mi.transform * v[i]
			var f: Vector2 = _main._tangent(k % n)
			uv.append(Vector2((Vector2(p.x, p.z) - _main._trk[k % n]).dot(Vector2(f.y, -f.x)), 0))
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = half
		mi.mesh = ArrayMesh.new()
		mi.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mi.material_override = lined if nm == "Road" else verge

# The steel rails of all roads: the beams in one mesh, and the posts, drawn near the car only.
func rails(beams: Mesh, posts: Array[Transform3D]) -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.42, 0.44, 0.46)
	steel.metallic = 0.5
	steel.roughness = 0.5
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	var beam := MeshInstance3D.new()
	beam.name = "Guardrail beam"
	beam.mesh = beams
	beam.material_override = steel
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)
	var post := BoxMesh.new()
	post.size = Vector3(0.12, 1.3, 0.14)
	post.material = steel
	var cells := {}
	for t in posts:
		var c := Vector2i((Vector2(t.origin.x, t.origin.z) / 300.0).floor())
		if not cells.has(c):
			cells[c] = [] as Array[Transform3D]
		cells[c].append(t)
	for c: Vector2i in cells:
		var mm: MultiMeshInstance3D = _main._mm(post, cells[c], false)
		mm.visibility_range_end = 420.0
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func dress() -> void: # after the other roads are built: what stands beside this one
	_streams()
	var life := Life.new()
	life.name = "Life"
	add_child(life)
	life.build(self)

# ---------------- What valley_life.gd stands on (as in north.gd) ----------------
func _left(i: int) -> Vector2:
	var n: int = _main._trk.size()
	var t: Vector2 = (_main._trk[posmod(i + 1, n)] - _main._trk[posmod(i - 1, n)]).normalized()
	return Vector2(t.y, -t.x)

func on(i: int, off: float, up := 0.0) -> Vector3: # off m to the left of the middle of the road
	var k := posmod(i, _main._trk.size())
	var q: Vector2 = _main._trk[k] + _left(k) * off
	return Vector3(q.x, _main._trk_y[k] + up, q.y)

# The same for what stands beside the road: the rail is WIDER further out than on the northern road.
func point(i: int, off: float, up := 0.0) -> Vector3:
	return on(i, off + signf(off) * WIDER if absf(off) >= HALF else off, up)

func off(q: Vector2, step := 1) -> float: # m from q to the nearest of the road's points, looking at every `step`th
	var best := INF
	for i in range(0, _main._trk.size(), step):
		best = minf(best, q.distance_squared_to(_main._trk[i]))
	return sqrt(best)

func _streams() -> void:
	var water := Gfx._water_mat()
	water.set_shader_parameter("shallow", Color(0.10, 0.46, 0.50))
	water.set_shader_parameter("deep", Color(0.02, 0.24, 0.31))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for s: Array in Data.STREAMS:
		for i in s.size() - 1:
			if off(Vector2(s[i].x, s[i].z)) < 12.0: # in its pipe under the road
				continue
			var e := []
			for j: int in [i, i + 1]:
				var f: Vector3 = (s[mini(j + 1, s.size() - 1)] - s[maxi(j - 1, 0)])
				var l := Vector3(f.z, 0, -f.x).normalized() * 3.4
				e.append_array([s[j] + l, s[j] - l])
			for v: Vector3 in [e[0], e[2], e[3], e[0], e[3], e[1]]:
				st.add_vertex(v)
	st.set_material(water)
	var mi := MeshInstance3D.new()
	mi.name = "Streams"
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
