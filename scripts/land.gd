extends RefCounted
# A piece of open country made from heights on a grid. It has too many points to build meshes from while a phone waits: the
# graphics chip reads them from a picture and lifts flat squares into place. The solid ground is made of the same numbers. The
# northern road and the valley share this; each says with its own lines of shader (material()) where its rock, snow, fields and
# sand lie.

const Gfx := preload("res://scripts/gfx.gd")
const TILE := 40       # cells along one side of a drawn square
const NEAR := 420.0    # m: closer than this the land is drawn in full detail
const COARSE := 4      # cells between the points of a square far away
const GROUP := 3       # squares on each side that are drawn as one, coarse as before, from FAR on: they were most of the picture's draw calls
const FAR := 710.0     # m from the middle of such a group: here its outer squares are NEAR or more away
const HAZY := 2400.0   # ...and from here on with half as many points each way: from the northern roads one sees 9 km of it
const SKIRT := 14.0    # m the edge of a square hangs down, to hide the gaps between fine and coarse ones

const LAND := """
shader_type spatial;
render_mode specular_disabled;
uniform sampler2D heights : filter_nearest, repeat_disable;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D bump : filter_linear_mipmap, repeat_enable;
uniform vec2 at;
uniform ivec2 size;
uniform float cell;
uniform vec2 frame; // where 0 lies in the pattern of the fields: see long.gd
//UNIFORMS
varying vec3 wp;
varying vec3 wn;
float rnd(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float h(ivec2 p) { return texelFetch(heights, clamp(p, ivec2(0), size - 1), 0).r; }
//VERTEX
void fragment() {
	vec3 n = normalize(wn);
	float near = 1.0 - smoothstep(120.0, 600.0, length(wp - CAMERA_POSITION_WORLD));
	vec3 big = texture(detail, wp.xz * 0.0035).rgb;
	vec3 mid = texture(detail, wp.xz * 0.045).rgb;
	float wander = (big.r - 0.5) * 260.0;
//ZONES
	vec3 grass = mix(vec3(0.075, 0.13, 0.035), vec3(0.17, 0.19, 0.055), smoothstep(0.35, 0.75, big.g)) * mix(0.75, 1.2, mix(0.5, mid.g, near));
	vec3 scree = mix(vec3(0.20, 0.165, 0.125), vec3(0.30, 0.26, 0.21), big.g) * mix(0.75, 1.2, mix(0.5, mid.g, near));
	vec3 col = mix(grass, scree, rocky);
	if (tilled > 0.0) { // fields: wheat, mustard in flower, clover, ploughed earth; a grass bank between them
		vec2 q = mat2(vec2(0.94, 0.34), vec2(-0.34, 0.94)) * (wp.xz + frame) / vec2(74.0, 46.0);
		q.x += 0.37 * floor(q.y);
		float k = rnd(floor(q));
		vec2 e = min(fract(q), 1.0 - fract(q)) * vec2(74.0, 46.0);
		vec3 crop = k < 0.34 ? vec3(0.36, 0.27, 0.07) : (k < 0.52 ? vec3(0.44, 0.36, 0.02) : (k < 0.82 ? vec3(0.055, 0.15, 0.025) : vec3(0.17, 0.105, 0.06)));
		float rows = 0.5 + 0.5 * sin(q.y * 46.0 * 4.2);
		crop *= mix(0.8, 1.15, mid.g) * mix(1.0, 0.75 + 0.4 * rows, smoothstep(130.0, 30.0, length(wp - CAMERA_POSITION_WORLD)));
		col = mix(col, crop, tilled * smoothstep(1.0, 2.2, min(e.x, e.y)));
	}
	col = mix(col, mix(vec3(0.20, 0.155, 0.065), vec3(0.31, 0.24, 0.115), big.g) * mix(0.8, 1.2, mix(0.5, mid.g, near)), steppe);
	col = mix(col, mix(vec3(0.43, 0.275, 0.14), vec3(0.52, 0.35, 0.19), big.r) * mix(0.92, 1.08, mid.g), sand);
	// steep ground is bare rock, looked at from three sides so that walls are not stretched
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	vec3 r = texture(detail, wp.zy * GRAIN).rgb * w.x + mid * w.y + texture(detail, wp.xy * GRAIN).rgb * w.z;
	r = mix(texture(detail, wp.zy * 0.0041).rgb * w.x + big * w.y + texture(detail, wp.xy * 0.0041).rgb * w.z, r, 0.15 + 0.85 * near); // far off the small pattern repeats visibly
	vec3 stone = mix(mix(vec3(0.23, 0.22, 0.20), vec3(0.27, 0.21, 0.16), rocky), vec3(0.36, 0.22, 0.13), sand) * mix(0.5, 1.4, r.r) * mix(1.0, smoothstep(0.02, 0.16, r.b) * 0.5 + 0.55, near);
	float steep = smoothstep(0.20, 0.36, 1.0 - n.y + (r.b - 0.5) * 0.18) * (1.0 - 0.85 * sand);
	col = mix(col, stone, steep);
	col = mix(col, mix(vec3(0.54, 0.60, 0.70), vec3(0.74, 0.78, 0.84), r.r), snowy * (1.0 - smoothstep(0.34, 0.5, 1.0 - n.y + (r.b - 0.5) * 0.2)));
	ALBEDO = col;
	ROUGHNESS = 0.95;
	vec2 b = (texture(bump, wp.xz * 0.06).rg - 0.5) * 2.0 * near * mix(0.3, 0.9, steep);
	float wave = cos(dot(wp.xz, vec2(2.1, 1.5)) + 5.0 * mid.r + 9.0 * big.g) * sand * smoothstep(70.0, 15.0, length(wp - CAMERA_POSITION_WORLD)); // ripples
	b = mix(b, b * 0.4, sand) + vec2(0.81, 0.58) * wave * 0.13;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + vec3(b.x, 0.0, b.y)), 0.0)).xyz);
}
"""
# On LOW the ground, half of the picture, reads 4 textures instead of 9: 4 of 27 ms on a Mali-G52. Rock is looked at from its steepest
# side only, and small bumps take no light.
const ROCK := """	vec3 r = texture(detail, wp.zy * GRAIN).rgb * w.x + mid * w.y + texture(detail, wp.xy * GRAIN).rgb * w.z;
	r = mix(texture(detail, wp.zy * 0.0041).rgb * w.x + big * w.y + texture(detail, wp.xy * 0.0041).rgb * w.z, r, 0.15 + 0.85 * near); // far off the small pattern repeats visibly
"""
const ROCK_LOW := """	vec3 r = mix(big, mix(mid, texture(detail, (w.x > w.z ? wp.zy : wp.xy) * GRAIN).rgb, w.x + w.z), 0.15 + 0.85 * near);
"""
const BUMPS := "vec2 b = (texture(bump, wp.xz * 0.06).rg - 0.5) * 2.0 * near * mix(0.3, 0.9, steep);"
const BUMPS_LOW := "vec2 b = vec2(0.0);"
const LIFTED := """const vec2 GRAIN = vec2(0.04);
void vertex() { // UV.x: how far this point hangs down: the squares' skirts hide the gaps between fine and coarse ones; UV.y: 1 in a coarse one
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ivec2 p = ivec2(round((wp.xz - at) / cell));
	float y = h(p);
	float w = h(p - ivec2(1, 0)), e = h(p + ivec2(1, 0)), n = h(p - ivec2(0, 1)), s = h(p + ivec2(0, 1));
	if (UV.y > 0.5) y = min(min(y, min(min(w, e), min(n, s))), min(min(h(p + ivec2(-1, -1)), h(p + ivec2(1, -1))), min(h(p + ivec2(-1, 1)), h(p + ivec2(1, 1))))); // the few points of a far square: the road's bed counts, not the slopes beside it, or grass would hang over the road
	VERTEX.y = y - UV.x;
	wp.y = y;
	wn = normalize(vec3(w - e, 2.0 * cell, n - s));
	NORMAL = wn;
}
"""
const PLAIN := """const vec2 GRAIN = vec2(0.045, 0.15); // seen from the road beside it: in layers
void vertex() { // a mesh of its own, in the colours of the land
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
"""

var at: Vector2   # north-west corner
var size: Vector2i # heights in a row, and rows
var cell: float   # m between them
var look: ShaderMaterial # what it is drawn with
var h: PackedFloat32Array # row by row

func _init(at_: Vector2, size_: Vector2i, cell_: float, heights: PackedFloat32Array) -> void:
	at = at_
	size = size_
	cell = cell_
	h = heights

# uniforms and zones: shader code that says how much rocky, snowy, tilled, steppe and sand a place is (0 to 1). plain: for
# ordinary meshes, not for draw().
static func material(key: String, uniforms: String, zones: String, plain := false) -> ShaderMaterial:
	Gfx._textures()
	var land := LAND
	if not Gfx.high():
		key += "_low"
		land = land.replace(ROCK, ROCK_LOW).replace(BUMPS, BUMPS_LOW)
	var m := ShaderMaterial.new()
	m.shader = Gfx._shader(key + ("_plain" if plain else ""), land.replace("//UNIFORMS\n", uniforms).replace("//ZONES\n", zones).replace("//VERTEX\n", PLAIN if plain else LIFTED))
	m.set_shader_parameter("detail", Gfx._detail)
	m.set_shader_parameter("bump", Gfx._bump)
	return m

# spans: lowest and highest point of every square. hole(middle of COARSE x COARSE cells) -> int, 1: nothing is drawn there, 2: only
# no skirt, because it would hang into a tunnel.
func draw(parent: Node3D, m: ShaderMaterial, spans: PackedFloat32Array, hole := Callable()) -> void:
	m.set_shader_parameter("heights", ImageTexture.create_from_image(Image.create_from_data(size.x, size.y, false, Image.FORMAT_RF, h.to_byte_array())))
	look = m
	m.set_shader_parameter("at", at)
	m.set_shader_parameter("size", size)
	m.set_shader_parameter("cell", cell)
	var whole := PackedByteArray()
	var cut := TILE / COARSE
	whole.resize(cut * cut)
	var fine := _square(1, whole)
	var coarse := _square(COARSE, whole)
	var side := TILE * cell
	var tiles := Vector2i((size.x - 1) / TILE, ceili((size.y - 1.0) / TILE)) # the last row laps over the one before, and is a group of its own
	assert((size.y - 1) % TILE == 0 or (tiles.y - 1) % GROUP == 0)
	var corner_of := func(tile: Vector2i) -> Vector2: return at + Vector2(tile.x * TILE, mini(tile.y * TILE, size.y - 1 - TILE)) * cell
	var groups := {} # their first square -> [what is left out, lowest, highest point]
	var k := -2
	for j in tiles.y:
		for i in tiles.x:
			k += 2
			var corner: Vector2 = corner_of.call(Vector2i(i, j))
			var open := whole
			if hole.is_valid():
				open = whole.duplicate()
				for c in open.size():
					open[c] = (hole.call(corner + (Vector2(c % cut, c / cut) + Vector2(0.5, 0.5)) * COARSE * cell))
				if open.count(1) == open.size():
					continue
			var g := Vector2i(i, j) / GROUP
			if not groups.has(g):
				groups[g] = [PackedByteArray(), INF, -INF]
				groups[g][0].resize(whole.size() * GROUP * GROUP)
				groups[g][0].fill(1)
			for c in open.size():
				groups[g][0][((j % GROUP) * cut + c / cut) * cut * GROUP + (i % GROUP) * cut + c % cut] = open[c]
			groups[g][1] = minf(groups[g][1], spans[k])
			groups[g][2] = maxf(groups[g][2], spans[k + 1])
			for step: int in [1, COARSE]:
				var mi := MeshInstance3D.new()
				mi.name = "Land%d_%d_%d" % [i, j, step]
				mi.mesh = (fine if step == 1 else coarse) if open == whole else _square(step, open)
				mi.material_override = m
				mi.position = Vector3(corner.x, 0, corner.y)
				mi.custom_aabb = AABB(Vector3(0, spans[k] - SKIRT, 0), Vector3(side, spans[k + 1] - spans[k] + SKIRT, side))
				if step == 1:
					mi.visibility_range_end = NEAR
				else:
					mi.visibility_range_begin = NEAR
					mi.visibility_range_end = 2.0 * FAR - NEAR # until its whole group is there; both draw the same for a bit, but no gap
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				parent.add_child(mi)
			Gfx.rest()
	var all := PackedByteArray()
	all.resize(whole.size() * GROUP * GROUP)
	var big := _square(COARSE, all, GROUP)
	var hazy := _square(COARSE * 2, all, GROUP)
	for g: Vector2i in groups:
		var clear: bool = groups[g][0] == all
		for far: bool in [false, true]:
			if far and not clear: # the hole of a tunnel needs the finer squares
				continue
			var mi := MeshInstance3D.new()
			mi.name = "LandFar%d_%d" % [g.x, g.y]
			mi.mesh = hazy if far else big if clear else _square(COARSE, groups[g][0], GROUP)
			mi.material_override = m
			var corner: Vector2 = corner_of.call(g * GROUP)
			mi.position = Vector3(corner.x, 0, corner.y)
			var wide := Vector2((tiles - g * GROUP).min(Vector2i.ONE * GROUP)) * side
			mi.custom_aabb = AABB(Vector3(0, groups[g][1] - SKIRT, 0), Vector3(wide.x, groups[g][2] - groups[g][1] + SKIRT, wide.y))
			mi.visibility_range_begin = HAZY if far else FAR
			if clear and not far:
				mi.visibility_range_end = HAZY
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(mi)
			Gfx.rest()

# Flat, `tiles` times TILE cells wide, a point every `step` cells, with skirts. open: what hole() says of every COARSE x COARSE
# cells.
func _square(step: int, open: PackedByteArray, tiles := 1) -> ArrayMesh:
	var n := TILE * tiles / step + 1
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in range(-1, n + 1):
		for i in range(-1, n + 1):
			v.append(Vector3(clampi(i, 0, n - 1), 0, clampi(j, 0, n - 1)) * step * cell)
			uv.append(Vector2(0.0 if i >= 0 and j >= 0 and i < n and j < n else SKIRT, 0.0 if step == 1 else 1.0))
	var w := n + 2
	for j in w - 1:
		for i in w - 1:
			var how := open[clampi(j - 1, 0, n - 2) * step / COARSE * (TILE * tiles / COARSE) + clampi(i - 1, 0, n - 2) * step / COARSE]
			if how == 1 or how == 2 and (i == 0 or j == 0 or i == w - 2 or j == w - 2):
				continue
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

# heights: other numbers than the drawn ones, for a tunnel through the hill.
func solid(parent: Node3D, heights := h) -> void:
	var hs := HeightMapShape3D.new()
	hs.map_width = size.x
	hs.map_depth = size.y
	hs.map_data = heights
	var cs := CollisionShape3D.new()
	cs.shape = hs
	cs.scale = Vector3(cell, 1, cell)
	var body := StaticBody3D.new()
	body.name = "Ground"
	body.position = Vector3(at.x + (size.x - 1) * cell * 0.5, 0, at.y + (size.y - 1) * cell * 0.5)
	body.add_child(cs)
	parent.add_child(body)

# Height of the ground, on the same two triangles in every cell as it is drawn and solid with.
func ground(q: Vector2) -> float:
	return height(h, size, (q - at) / cell)

static func height(map: PackedFloat32Array, of: Vector2i, g: Vector2) -> float: # g in cells from the corner
	var i := clampi(int(g.x), 0, of.x - 2)
	var j := clampi(int(g.y), 0, of.y - 2)
	var f := g - Vector2(i, j)
	var k := j * of.x + i
	if f.x + f.y < 1.0:
		return map[k] + (map[k + 1] - map[k]) * f.x + (map[k + of.x] - map[k]) * f.y
	return map[k + of.x + 1] + (map[k + of.x] - map[k + of.x + 1]) * (1.0 - f.x) + (map[k + 1] - map[k + of.x + 1]) * (1.0 - f.y)
