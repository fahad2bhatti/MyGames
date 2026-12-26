extends Node3D
# Hero trees, bushes, and distant 2-plane billboards (assets/trees/hero_trees.glb, made by models/hero_trees.py).
# Bark uses StandardMaterial3D with tiling albedo + normal; leaves use a wind-swayed alpha-scissor ShaderMaterial
# with Data Transfer sphere normals and vertex-color AO. Nothing here is solid.

const Gfx := preload("res://scripts/gfx.gd")
const CHUNK := 80.0 # m: road/world split into 50-100 m chunks, one MultiMeshInstance3D per variant per chunk
const REACH := 800.0
const BUSH_REACH := 160.0
const KINDS := 3 # Tree0, Tree1, Tree2
const BARE := 2  # Bare0, Bare1
const BUSHES := 2 # Bush0, Bush1

const LEAF_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D foliage_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float alpha_cut : hint_range(0.1, 0.9) = 0.45;
uniform float backlight_amt : hint_range(0.0, 1.0) = 0.48;
uniform float wind_amp : hint_range(0.0, 0.3) = 0.08;
uniform float wind_speed : hint_range(0.1, 4.0) = 1.45;
uniform float sway_start = 0.45; // m: trunk base stays pinned
uniform float sway_full = 4.2;
varying float snow;
varying vec3 v_col;
void vertex() {
	// COLOR = mesh vertex AO (dark inner/bottom, bright outer/top) * MultiMesh instance tint (use_colors)
	v_col = COLOR.rgb;
	snow = INSTANCE_CUSTOM.r * smoothstep(0.05, 0.55, normalize(MODEL_NORMAL_MATRIX * NORMAL).y);
	float h_mask = smoothstep(sway_start, sway_full, VERTEX.y);
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = wp.x * 0.65 + wp.z * 0.55;
	vec3 gust = vec3(
		sin(TIME * wind_speed + phase) + 0.35 * sin(TIME * (wind_speed * 2.1) + phase * 1.7),
		0.0,
		cos(TIME * (wind_speed * 0.82) + phase * 1.2)
	) * (wind_amp * h_mask);
	VERTEX += (inverse(mat3(MODEL_MATRIX)) * gust);
}
void fragment() {
	vec4 tex = texture(foliage_tex, UV);
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	vec3 col = tex.rgb * v_col * 1.15;
	ALBEDO = mix(col, vec3(0.76, 0.80, 0.87), snow);
	ROUGHNESS = 0.88;
	SPECULAR = 0.10;
	BACKLIGHT = ALBEDO * backlight_amt;
}
"""

const BILLBOARD_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D bb_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float alpha_cut : hint_range(0.1, 0.9) = 0.45;
uniform float backlight_amt : hint_range(0.0, 1.0) = 0.42;
varying vec3 inst_tint;
varying float snow;
void vertex() {
	inst_tint = COLOR.rgb;
	snow = INSTANCE_CUSTOM.r;
}
void fragment() {
	vec4 tex = texture(bb_tex, UV);
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	// Billboard atlas leaves have slight green bias (G > R); bark is warm brown (R > G).
	float is_leaf = smoothstep(-0.004, 0.025, tex.g - tex.r * 0.92);
	float luma = dot(tex.rgb, vec3(0.28, 0.58, 0.14));
	vec3 leaf_col = clamp(vec3(luma * 1.75) * inst_tint, 0.0, 1.0);
	vec3 col = mix(tex.rgb, leaf_col, is_leaf);
	float top_snow = snow * is_leaf * smoothstep(0.35, 0.82, 1.0 - UV.y);
	ALBEDO = mix(col, vec3(0.76, 0.80, 0.87), top_snow);
	ROUGHNESS = 0.90;
	SPECULAR = 0.08;
	BACKLIGHT = ALBEDO * backlight_amt * is_leaf;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 0.72, 0.69, 0.0)).xyz);
}
"""

var stems := PackedVector3Array() # of all trees, for tests/road_clear.gd
var _models: Node
var _bark_mat: StandardMaterial3D
var _leaf_mat: ShaderMaterial
var _bush_mat: ShaderMaterial
var _bb_mat: ShaderMaterial
var _turn := 0
var _meshes := {} # name -> Mesh (with game materials assigned once)

func _init() -> void:
	_models = (load("res://assets/trees/hero_trees.glb") as PackedScene).instantiate()

	_bark_mat = StandardMaterial3D.new()
	_bark_mat.albedo_texture = load("res://assets/trees/bark_albedo.png")
	_bark_mat.normal_enabled = true
	_bark_mat.normal_texture = load("res://assets/trees/bark_normal.png")
	_bark_mat.normal_scale = 1.0
	_bark_mat.roughness = 0.92
	_bark_mat.metallic = 0.0
	_bark_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	_bark_mat.vertex_color_use_as_albedo = false # keep bark untouched by MultiMesh leaf tint

	var atlas: Texture2D = load("res://assets/trees/foliage_atlas.png")
	_leaf_mat = ShaderMaterial.new()
	_leaf_mat.shader = Gfx._shader("hero tree leaf", LEAF_SHADER)
	_leaf_mat.set_shader_parameter("foliage_tex", atlas)
	_leaf_mat.set_shader_parameter("alpha_cut", 0.45)
	_leaf_mat.set_shader_parameter("backlight_amt", 0.48)
	_leaf_mat.set_shader_parameter("wind_amp", 0.08)
	_leaf_mat.set_shader_parameter("sway_start", 0.45)
	_leaf_mat.set_shader_parameter("sway_full", 4.2)

	_bush_mat = ShaderMaterial.new()
	_bush_mat.shader = Gfx._shader("hero tree leaf", LEAF_SHADER)
	_bush_mat.set_shader_parameter("foliage_tex", atlas)
	_bush_mat.set_shader_parameter("alpha_cut", 0.45)
	_bush_mat.set_shader_parameter("backlight_amt", 0.45)
	_bush_mat.set_shader_parameter("wind_amp", 0.06)
	_bush_mat.set_shader_parameter("sway_start", 0.05)
	_bush_mat.set_shader_parameter("sway_full", 1.15)

	_bb_mat = ShaderMaterial.new()
	_bb_mat.shader = Gfx._shader("hero tree billboard", BILLBOARD_SHADER)
	_bb_mat.set_shader_parameter("bb_tex", load("res://assets/trees/tree_billboards.png"))
	_bb_mat.set_shader_parameter("alpha_cut", 0.45)
	_bb_mat.set_shader_parameter("backlight_amt", 0.42)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_models.free()

func _mesh_for(key: String) -> Mesh:
	if _meshes.has(key):
		return _meshes[key]
	var mi := _models.find_child(key, true, false) as MeshInstance3D
	if mi == null or mi.mesh == null:
		return null
	var m := mi.mesh.duplicate() as Mesh
	for s in m.get_surface_count():
		var src := m.surface_get_material(s)
		var nm := src.resource_name if src else ""
		if key.begins_with("Billboard"):
			m.surface_set_material(s, _bb_mat)
		elif key.begins_with("Bush"):
			m.surface_set_material(s, _bush_mat)
		elif "Bark" in nm:
			m.surface_set_material(s, _bark_mat)
		else:
			m.surface_set_material(s, _leaf_mat)
	_meshes[key] = m
	return m

func _jitter_tint(base: Color, idx: int) -> Color:
	var h := fposmod(base.h + sin(float(idx) * 12.9898) * 0.022, 1.0)
	var s := clampf(base.s + cos(float(idx) * 7.13) * 0.05, 0.0, 1.0)
	var v := clampf(base.v * (0.86 + 0.28 * fposmod(sin(float(idx) * 43.17) * 4375.5, 1.0)), 0.08, 1.0)
	return Color.from_hsv(h, s, v, 1.0)

# Phase 4.12 & 4.14 & 5.18: Split placements into 80 m chunks, each variant gets its own MultiMeshInstance3D.
# Near range renders the full 3D hero tree (bark + leaf cards); far range renders the 2-plane billboard.
func grove(at: Array[Transform3D], tints: Array[Color], bare := false, snow := 0.0, reach := REACH, model := "Tree") -> void:
	if at.is_empty():
		return
	var is_dot := model == "Dot"
	var near := (150.0 if model == "Wood" else 120.0) * (1.0 if Gfx.high() else 0.58)
	var n_kinds := BARE if bare else KINDS
	var chunks := {} # Vector2i -> variant_idx -> [Array[Transform3D], Array[Color]]
	for i in at.size():
		var t := at[i]
		stems.append(t.origin)
		var c := Vector2i(floori(t.origin.x / CHUNK), floori(t.origin.z / CHUNK))
		var v := (_turn + i) % n_kinds
		if not chunks.has(c):
			chunks[c] = {}
		if not chunks[c].has(v):
			chunks[c][v] = [[] as Array[Transform3D], [] as Array[Color]]
		var col := _jitter_tint(tints[(_turn + i) % tints.size()], _turn * 31 + i)
		chunks[c][v][0].append(t)
		chunks[c][v][1].append(col)
	_turn += 1

	var cast_near := Gfx.high() and not is_dot
	for c: Vector2i in chunks:
		for v: int in chunks[c]:
			var list: Array[Transform3D] = chunks[c][v][0]
			var cols: Array[Color] = chunks[c][v][1]
			var mid := Vector3.ZERO
			for t in list:
				mid += t.origin
			mid /= float(list.size())

			if not is_dot and near > 1.0:
				var hero_name := ("Bare" if bare else "Tree") + str(v)
				var hero_mesh := _mesh_for(hero_name)
				if hero_mesh:
					var mm := MultiMesh.new()
					mm.transform_format = MultiMesh.TRANSFORM_3D
					mm.use_colors = true # Phase 4.14: must be enabled BEFORE instance_count
					mm.use_custom_data = true
					mm.mesh = hero_mesh
					mm.instance_count = list.size()
					for i in list.size():
						mm.set_instance_transform(i, list[i].translated(-mid))
						mm.set_instance_color(i, cols[i].srgb_to_linear())
						mm.set_instance_custom_data(i, Color(snow, 0.0, 0.0, 1.0))
					var mi := _shown(mm, mid)
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_near else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					mi.visibility_range_begin = 0.0
					mi.visibility_range_end = minf(near, reach)

			# Phase 5.18: 2-plane billboard for distant chunks
			var bb_start := 0.0 if is_dot else near
			if reach > bb_start:
				var bb_name := "BillboardBare0" if bare else ("Billboard" + str(v))
				var bb_mesh := _mesh_for(bb_name)
				if bb_mesh:
					var mm_bb := MultiMesh.new()
					mm_bb.transform_format = MultiMesh.TRANSFORM_3D
					mm_bb.use_colors = true # must be enabled BEFORE instance_count
					mm_bb.use_custom_data = true
					mm_bb.mesh = bb_mesh
					mm_bb.instance_count = list.size()
					for i in list.size():
						mm_bb.set_instance_transform(i, list[i].translated(-mid))
						mm_bb.set_instance_color(i, cols[i].srgb_to_linear())
						mm_bb.set_instance_custom_data(i, Color(snow, 0.0, 0.0, 1.0))
					var mi_bb := _shown(mm_bb, mid)
					mi_bb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					mi_bb.visibility_range_begin = bb_start
					mi_bb.visibility_range_end = reach

# Phase 3.11 & 4.12: Bush variants (Bush0, Bush1), chunked into 80 m MultiMeshInstance3Ds with use_colors.
func bushes(at: Array[Transform3D], tints: Array[Color], snow := 0.0, reach := BUSH_REACH) -> void:
	if at.is_empty():
		return
	var r := reach * (1.0 if Gfx.high() else 0.65)
	var chunks := {}
	for i in at.size():
		var t := at[i]
		var c := Vector2i(floori(t.origin.x / CHUNK), floori(t.origin.z / CHUNK))
		var v := (_turn + i) % BUSHES
		if not chunks.has(c):
			chunks[c] = {}
		if not chunks[c].has(v):
			chunks[c][v] = [[] as Array[Transform3D], [] as Array[Color]]
		chunks[c][v][0].append(t)
		chunks[c][v][1].append(_jitter_tint(tints[(_turn + i) % tints.size()], _turn * 17 + i))
	_turn += 1
	for c: Vector2i in chunks:
		for v: int in chunks[c]:
			var list: Array[Transform3D] = chunks[c][v][0]
			var cols: Array[Color] = chunks[c][v][1]
			var mid := Vector3.ZERO
			for t in list:
				mid += t.origin
			mid /= float(list.size())
			var bmesh := _mesh_for("Bush" + str(v))
			if bmesh == null:
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true # must be enabled BEFORE instance_count
			mm.use_custom_data = true
			mm.mesh = bmesh
			mm.instance_count = list.size()
			for i in list.size():
				mm.set_instance_transform(i, list[i].translated(-mid))
				mm.set_instance_color(i, cols[i].srgb_to_linear())
				mm.set_instance_custom_data(i, Color(snow, 0.0, 0.0, 1.0))
			var mi := _shown(mm, mid)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_begin = 0.0
			mi.visibility_range_end = r

# Kept for opaque single-mesh callers (city_things.gd, desert.gd Neem).
static func dyed(model: String, tint: Color, size: Vector3) -> Array:
	var all := (load("res://assets/fantasy_tree.glb") as PackedScene).instantiate()
	var arr := (all.find_child(model, true, false) as MeshInstance3D).mesh.surface_get_arrays(0)
	all.free()
	Gfx.rest()
	var uv := PackedVector2Array()
	for i in arr[Mesh.ARRAY_VERTEX].size():
		var c: Color = arr[Mesh.ARRAY_COLOR][i]
		uv.append(Vector2(0, c.a))
		arr[Mesh.ARRAY_VERTEX][i] *= size
		arr[Mesh.ARRAY_COLOR][i] = Color(tint.r * c.r, tint.g * c.g, tint.b * c.b) * 1.25 if c.a > 0.5 else Color(c.r, c.g, c.b)
	arr[Mesh.ARRAY_TEX_UV] = uv
	return arr

func _shown(mm: MultiMesh, at: Vector3) -> MultiMeshInstance3D:
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.position = at
	add_child(mi)
	Gfx.rest()
	return mi
