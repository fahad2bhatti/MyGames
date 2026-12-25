extends Node3D
# Groves of coloured fantasy trees (assets/fantasy_tree.glb, made by models/fantasy_tree.py). Nothing here is solid.

const Gfx := preload("res://scripts/gfx.gd")
const REACH := 800.0
const TINY := 300.0 # m: from here the lightest model with a trunk
const KINDS := 3 # ...with leaves
const BARE := 2
const LOOK := """
shader_type spatial;
render_mode cull_disabled;
varying flat vec3 tint;
varying float snow; // INSTANCE_CUSTOM.a: how much of it lies on top of branches and leaves
void vertex() { // COLOR.a: 1 on leaves, 0 on bark
	tint = INSTANCE_CUSTOM.rgb;
	snow = INSTANCE_CUSTOM.a * smoothstep(0.0, 0.45, normalize(MODEL_NORMAL_MATRIX * NORMAL).y);
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.xz += vec2(sin(TIME * 1.6 + at.x * 1.3 + at.z), cos(TIME * 1.3 + at.z * 1.1)) * 0.035 * COLOR.a;
}
void fragment() {
	vec3 col = mix(COLOR.rgb, tint * COLOR.rgb * 1.25, COLOR.a);
	ALBEDO = mix(col, vec3(0.70, 0.75, 0.84), snow);
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
	BACKLIGHT = col * 0.35 * COLOR.a;
	if (!FRONT_FACING) NORMAL = -NORMAL; // both sides take the light as one round crown
}
"""

var stems := PackedVector3Array() # of all trees, for tests/road_clear.gd: without a screen a MultiMesh forgets its places
var _models: Node
var _mat: ShaderMaterial
var _turn := 0 # of the kinds

func _init() -> void:
	_models = (load("res://assets/fantasy_tree.glb") as PackedScene).instantiate()
	_mat = ShaderMaterial.new()
	_mat.shader = Gfx._shader("fantasy tree", LOOK)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_models.free()

# at: where each tree stands; tints: the colours, dealt out in turn. One call = one group of one kind: its draw range counts
# from its middle. bare: without leaves. snow: 0 to 1. model: Tree; Wood: lighter, for many together; Dot: only seen from far.
func grove(at: Array[Transform3D], tints: Array[Color], bare := false, snow := 0.0, reach := REACH, model := "Tree") -> void:
	var mid := Vector3.ZERO
	for t in at:
		mid += t.origin / at.size()
		stems.append(t.origin)
	var k := _turn % (BARE if bare else KINDS)
	_turn += 1
	var near := (150.0 if model == "Wood" else 110.0) * (1.0 if Gfx.high() else 0.55) # m: up to here with single leaves; the middle of a wood is further away
	var steps := [["Bare", near], ["BareFar", reach]] if bare else [["Dot", reach]] if model == "Dot" else [["Wood", near], ["Tiny", reach]] if model == "Wood" else [["Tree", near], ["Far", minf(TINY, reach)], ["Tiny", reach]]
	var from := 0.0
	for j in steps.size():
		if steps[j][1] <= from:
			break
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = (_models.find_child(steps[j][0] + str(k), true, false) as MeshInstance3D).mesh
		mm.instance_count = at.size()
		for i in at.size():
			mm.set_instance_transform(i, at[i].translated(-mid))
			mm.set_instance_custom_data(i, Color(tints[(_turn + i / 2) % tints.size()], snow))
		var mi := _shown(mm, mid)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_begin = from
		mi.visibility_range_end = steps[j][1]
		if j == 1:
			mi = _shown(mm, mid) # the shadow of the near ones too: a quarter of the triangles
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			mi.visibility_range_end = near
		from = steps[j][1]

# The triangles of one tree in its own colours, for places that draw trees their own way. UV.y: 1 on leaves.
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
	mi.material_override = _mat
	mi.position = at
	add_child(mi)
	Gfx.rest()
	return mi
