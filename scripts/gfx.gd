extends RefCounted
# Graphics upgrade for both maps, built to stay cheap on the Mobile renderer:
#  - world-space detail shaders (the Blender meshes have no UVs): terrain with slope rock, snow, lake beach;
#    asphalt with grain and aggregate; gravel shoulders; rocks; leaf colour variation; animated lake
#  - a ring of distant mountains behind the map, hazed into the sky
#  - lake fix: the water sheet floated above a hollow on its north side (dark strip); the bank is raised under it
#  - a light colour grade
# Every texture is generated at start-up, so nothing has to be downloaded. Optional CC0 photo textures are used
# instead when present: res://assets/textures/grass.jpg, rock.jpg, asphalt.jpg (see the upgrade notes).
# GFX LOW (pause menu, or by itself on a slow phone) keeps the plain materials and no sun shadow, at 30 FPS.
# RESOLUTION is a choice of its own: 480p, 720p, 1080p or AUTO.

const GFX_FILE := "user://gfx.cfg"
const HEIGHTS: Array[int] = [480, 720, 1080]
const TEX_DIR := "res://assets/textures/"
const WATER_Y := 40.4
const LAKE := Rect2(-1092.4, 65.7, 645.0, 248.4) # Blender water sheet: x, z, width, depth
const LAKE_GROW := 25.0                           # water sheet grows this much on every side
const ROAD_GAP := Rect2(-777, 268, 59, 71.1)          # no water here: past the bridge the road dips below WATER_Y

static var _detail: ImageTexture
static var _bump: ImageTexture
static var _shaders := {}
static var _rested := 0 # ms
static var ending: Semaphore # the game quits: the thread stops at its next rest(), see regions.gd
static var stopped := false

static func _read(key: String, default: Variant) -> Variant:
	var c := ConfigFile.new()
	c.load(GFX_FILE)
	return c.get_value("gfx", key, default)

static func _write(key: String, value: Variant) -> void:
	var c := ConfigFile.new()
	c.load(GFX_FILE) # keep the other choices
	c.set_value("gfx", key, value)
	c.save(GFX_FILE)

static func high() -> bool:
	return _read("high", true)

static func set_high(on: bool) -> void:
	_write("high", on)

static func traffic() -> bool:
	return _read("traffic", true)

static func set_traffic(on: bool) -> void:
	_write("traffic", on)

static func chosen() -> bool: # HIGH or LOW is settled, by the player or by a slow phone
	return _read("high", null) != null

# Lines of the 3D picture. 0 = AUTO: the most this phone keeps up with (found by slower()).
static func resolution() -> int:
	return _read("res", 0)

static func lines() -> int:
	var r := resolution()
	return r if r > 0 else (int(_read("auto", HEIGHTS[-1])) if high() else HEIGHTS[0])

static func next_resolution(screen: int) -> void: # AUTO, then each size this screen can show
	var all := [0] + HEIGHTS.filter(func(h: int) -> bool: return h <= maxi(screen, HEIGHTS[0]))
	_write("res", all[(all.find(resolution()) + 1) % all.size()])
	_write("auto", HEIGHTS[-1]) # choosing AUTO again starts the search again

static func slower() -> void: # AUTO only: one size down
	if resolution() == 0:
		_write("auto", HEIGHTS[maxi(HEIGHTS.find(lines()) - 1, 0)])

static func resolution_name() -> String:
	return ("AUTO (%dp)" if resolution() == 0 else "%dp") % lines()

static func scale(screen: Vector2i) -> float: # of the 3D picture; the UI stays crisp
	return clampf(float(lines()) / mini(screen.x, screen.y), 0.25, 1.0)

# On a phone that manages 24 FPS, frames cover 2 or 3 physics steps by turns and the road jerks past. At a steady 30 each covers 2.
static func apply(main: Node) -> void:
	var on := high()
	var vp: Viewport = main.get_viewport()
	vp.scaling_3d_scale = scale(main.get_window().size)
	vp.msaa_3d = Viewport.MSAA_2X if on else Viewport.MSAA_DISABLED # 0.3 ms on a Pixel 7a
	main._sun.shadow_enabled = on
	if not on:
		Engine.max_fps = 30
	elif Engine.max_fps == 30:
		Engine.max_fps = 0

# For what makes models and shapes. A region that regions.gd builds during the drive is made on a thread, but the graphics chip and
# the physics take everything from the main thread, and that goes on until nothing more comes: after a few ms of work the thread
# waits for the next frame.
static func rest(work := 5) -> void:
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		return
	if ending:
		stopped = true
		ending.wait() # for good
	if Time.get_ticks_msec() - _rested < work:
		return
	var frame := Engine.get_process_frames()
	for ms in 100:
		if Engine.get_process_frames() != frame:
			break
		OS.delay_msec(1)
	_rested = Time.get_ticks_msec()

# create_trimesh_collision() for a mesh whose points are still at hand: that one asks the graphics chip for them, and the frame waits.
static func solid(mi: MeshInstance3D, points: PackedVector3Array, index: PackedInt32Array) -> void:
	var faces := PackedVector3Array()
	faces.resize(index.size())
	for i in index.size():
		faces[i] = points[index[i]]
	var cs := CollisionShape3D.new()
	cs.shape = ConcavePolygonShape3D.new()
	cs.shape.set_faces(faces)
	var body := StaticBody3D.new()
	body.name = mi.name + "_col"
	body.add_child(cs)
	mi.add_child(body)

# ---------------- Generated textures ----------------
# One RGB texture holds three tileable noises: R broad blotches, G fine grain, B cells (pebbles, cracks).
static func _textures() -> void:
	if _detail:
		return
	const S := 256
	var a := _noise(11, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.012, 4, S)
	var b := _noise(23, FastNoiseLite.TYPE_SIMPLEX, 0.09, 2, S)
	var c := _noise(37, FastNoiseLite.TYPE_CELLULAR, 0.05, 1, S)
	var da := a.get_data(); var db := b.get_data(); var dc := c.get_data()
	var rgb := PackedByteArray()
	rgb.resize(S * S * 3)
	for i in S * S:
		rgb[i * 3] = da[i]; rgb[i * 3 + 1] = db[i]; rgb[i * 3 + 2] = dc[i]
	var img := Image.create_from_data(S, S, false, Image.FORMAT_RGB8, rgb)
	img.generate_mipmaps()
	_detail = ImageTexture.create_from_image(img)
	# Small-scale bumps: a normal map from mid-frequency noise; shaders read its RG as a world-space slope.
	var bm := _noise(51, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.05, 3, S)
	bm.convert(Image.FORMAT_RGBA8)
	bm.bump_map_to_normal_map(6.0)
	bm.generate_mipmaps()
	_bump = ImageTexture.create_from_image(bm)

static func _noise(seed_: int, kind: int, freq: float, octaves: int, size: int) -> Image:
	var n := FastNoiseLite.new()
	n.seed = seed_
	n.noise_type = kind
	n.frequency = freq
	n.fractal_octaves = octaves
	if kind == FastNoiseLite.TYPE_CELLULAR:
		n.fractal_type = FastNoiseLite.FRACTAL_NONE
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	var img := n.get_seamless_image(size, size)
	img.convert(Image.FORMAT_L8)
	return img

static func _photo(file: String) -> Texture2D:
	var p := TEX_DIR + file
	return load(p) as Texture2D if ResourceLoader.exists(p) else null

static func _shader(key: String, code: String) -> Shader:
	if not _shaders.has(key):
		var s := Shader.new()
		s.code = code
		_shaders[key] = s
	return _shaders[key]

# ---------------- Shaders ----------------
const TERRAIN_SHADER := """
shader_type spatial;
render_mode specular_disabled;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D bump : filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float use_grass = 0.0;
uniform float use_rock = 0.0;
uniform vec3 rock_col : source_color = vec3(0.47, 0.44, 0.40);
uniform vec3 sand_col : source_color = vec3(0.66, 0.60, 0.46);
uniform vec4 lake = vec4(1e6, 1e6, 1e6, 1e6);
uniform float water_y = 40.4;
varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec3 n = normalize(wn);
	float near = 1.0 - smoothstep(150.0, 700.0, length(wp - CAMERA_POSITION_WORLD));
	vec3 big = texture(detail, wp.xz * 0.0035).rgb;
	vec3 mid = texture(detail, wp.xz * 0.045).rgb;
	vec3 vc = COLOR.rgb;
	float snowy = smoothstep(0.5, 0.75, min(vc.r, vc.b));
	// grass: deeper and richer than the raw vertex colour, broad light/dark patches, dry yellow areas
	vec3 grass = vc * vec3(0.66, 0.68, 0.50) * mix(0.72, 1.12, big.r);
	grass = mix(grass, grass * vec3(1.35, 1.12, 0.62), smoothstep(0.62, 0.86, big.g) * 0.7);
	grass *= mix(1.0, mix(0.8, 1.14, mid.g), near);
	if (use_grass > 0.5) {
		grass = mix(grass, texture(grass_tex, wp.xz * 0.16).rgb * mix(0.7, 1.15, big.r), near * 0.85);
	}
	vec3 snow = mix(vec3(0.82, 0.86, 0.92), vec3(0.97, 0.98, 1.0), mid.r);
	vec3 col = mix(grass, snow, snowy);
	// steep ground turns to rock (triplanar, so cliffs are not stretched)
	vec3 bw = pow(abs(n), vec3(4.0));
	bw /= bw.x + bw.y + bw.z;
	float rn = texture(detail, wp.zy * 0.05).r * bw.x + mid.r * bw.y + texture(detail, wp.xy * 0.05).r * bw.z;
	vec3 rock = rock_col * mix(0.6, 1.3, rn) * mix(0.82, 1.1, big.b);
	if (use_rock > 0.5) {
		vec3 rt = texture(rock_tex, wp.zy * 0.08).rgb * bw.x + texture(rock_tex, wp.xz * 0.08).rgb * bw.y + texture(rock_tex, wp.xy * 0.08).rgb * bw.z;
		rock = mix(rock, rt, near * 0.9);
	}
	float rk = smoothstep(0.24, 0.42, 1.0 - n.y + (mid.b - 0.5) * 0.2);
	col = mix(col, rock * mix(1.0, 1.25, snowy), rk);
	// sand and pebbles where the bank meets the lake
	float in_lake = step(lake.x, wp.x) * step(wp.x, lake.z) * step(lake.y, wp.z) * step(wp.z, lake.w);
	float beach = in_lake * (1.0 - smoothstep(water_y + 0.5, water_y + 2.8, wp.y)) * (1.0 - rk);
	col = mix(col, sand_col * mix(0.78, 1.1, mid.g), beach);
	ALBEDO = col;
	ROUGHNESS = 0.95;
	vec2 b = (texture(bump, wp.xz * 0.06).rg - 0.5) * 2.0 * near * mix(0.35, 0.8, rk);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + vec3(b.x, 0.0, b.y)), 0.0)).xyz);
}
"""

# Asphalt, gravel, concrete, rocks and leaves: one shader, set up per material.
const SURFACE_SHADER := """
shader_type spatial;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D bump : filter_linear_mipmap, repeat_enable;
uniform sampler2D photo : source_color, filter_linear_mipmap, repeat_enable;
uniform float use_photo = 0.0;
uniform float photo_scale = 0.25;
uniform vec3 base : source_color = vec3(0.07);
uniform float scale = 0.25;
uniform float vary = 0.3;
uniform float patch_amt = 0.1;
uniform float speck = 0.0;
uniform float rough_lo = 0.7;
uniform float rough_hi = 0.95;
uniform float bump_amt = 0.2;
uniform float tri = 0.0;
uniform float tint = 0.0; // 1: base times the vertex colour
uniform float wet = 0.0; // rain: darker, with pools that mirror the sky
varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec3 n = normalize(wn);
	float near = 1.0 - smoothstep(50.0, 350.0, length(wp - CAMERA_POSITION_WORLD));
	vec3 d;
	vec2 bb;
	if (tri > 0.5) {
		vec3 bw = pow(abs(n), vec3(4.0));
		bw /= bw.x + bw.y + bw.z;
		d = texture(detail, wp.zy * scale).rgb * bw.x + texture(detail, wp.xz * scale).rgb * bw.y + texture(detail, wp.xy * scale).rgb * bw.z;
		bb = texture(bump, wp.zy * scale).rg * bw.x + texture(bump, wp.xz * scale).rg * bw.y + texture(bump, wp.xy * scale).rg * bw.z;
	} else {
		d = texture(detail, wp.xz * scale).rgb;
		bb = texture(bump, wp.xz * scale * 3.0).rg;
	}
	vec3 big = texture(detail, wp.xz * 0.012).rgb;
	vec3 col = base * mix(vec3(1.0), COLOR.rgb, tint) * mix(1.0 - vary, 1.0 + vary, d.r) * mix(1.0 - patch_amt, 1.0 + patch_amt, big.g);
	col += vec3(0.16, 0.155, 0.15) * step(1.0 - speck * 0.3, d.g) * near;
	if (use_photo > 0.5) {
		col = mix(col, texture(photo, wp.xz * photo_scale).rgb * mix(0.85, 1.15, big.r), near * 0.9);
	}
	ALBEDO = col;
	ROUGHNESS = mix(rough_lo, rough_hi, d.b);
	vec2 b = (bb - 0.5) * 2.0 * bump_amt * near;
	if (wet > 0.0) {
		float pool = wet * smoothstep(0.46, 0.62, texture(detail, wp.xz * 0.04).r * 0.7 + big.g * 0.3);
		ALBEDO *= mix(1.0, mix(0.6, 0.4, pool), wet);
		ROUGHNESS = mix(ROUGHNESS, 0.05, pool);
		SPECULAR = mix(0.5, 0.75, pool);
		b *= mix(0.5, 0.1, pool);
		float close = 1.0 - smoothstep(8.0, 25.0, length(wp - CAMERA_POSITION_WORLD));
		if (close > 0.0) { // rings where drops land
			vec2 cell = mod(floor(wp.xz * 3.0), 64.0);
			vec2 rnd = fract(sin(vec2(dot(cell, vec2(12.99, 78.23)), dot(cell, vec2(39.35, 11.14)))) * 437.58);
			vec2 off = fract(wp.xz * 3.0) - 0.3 - 0.4 * rnd;
			float age = fract(TIME * 1.6 + rnd.x);
			float dist = length(off);
			b += off / max(dist, 0.001) * smoothstep(0.07, 0.0, abs(dist - age * 0.3)) * (1.0 - age) * 0.35 * close * wet;
		}
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + vec3(b.x, b.y * tri, b.y)), 0.0)).xyz);
}
"""

const WATER_SHADER := """
shader_type spatial;
uniform sampler2D bump : filter_linear_mipmap, repeat_enable;
uniform vec3 deep : source_color = vec3(0.02, 0.13, 0.19);
uniform vec3 shallow : source_color = vec3(0.09, 0.30, 0.34);
varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 a = texture(bump, wp.xz * 0.018 + TIME * vec2(0.010, 0.006)).rg;
	vec2 b = texture(bump, wp.xz * 0.047 - TIME * vec2(0.007, -0.011)).rg;
	vec2 s = (a + b - 1.0) * 0.28;
	vec3 wn = normalize(vec3(s.x, 1.0, s.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = mix(shallow, deep, facing);
	METALLIC = 0.0;
	ROUGHNESS = 0.04;
	SPECULAR = 0.7;
}
"""

const RING_SHADER := """
shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
uniform vec3 haze : source_color = vec3(0.62, 0.72, 0.84);
uniform vec3 sun_dir = vec3(0.4, 0.6, 0.5);
uniform float peak = 700.0;
uniform float dim = 1.0;
uniform float mist = 0.0;
varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = NORMAL;
}

void fragment() {
	vec3 n = normalize(wn);
	float lit = 0.55 + 0.45 * max(dot(n, normalize(sun_dir)), 0.0);
	float snow = smoothstep(0.5, 0.7, wp.y / peak + (COLOR.r - 0.5) * 0.25);
	vec3 rock = vec3(0.30, 0.33, 0.37) * lit;
	vec3 col = mix(rock, vec3(0.93, 0.95, 1.0) * mix(0.75, 1.0, lit), snow);
	float h = clamp(wp.y / peak, 0.0, 1.0);
	ALBEDO = mix(haze, col * dim, mix(0.38, 0.62, h) * (1.0 - mist)); // lower slopes sink into the haze, peaks stand out
}
"""

# ---------------- Apply ----------------
static func _surface_mat(base: Color, scale: float, vary: float, patch_: float, speck: float, rlo: float, rhi: float, bump: float, tri: bool, photo: Texture2D = null, photo_scale := 0.25) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("surface", SURFACE_SHADER)
	m.set_shader_parameter("detail", _detail)
	m.set_shader_parameter("bump", _bump)
	m.set_shader_parameter("base", Color(base.r, base.g, base.b))
	m.set_shader_parameter("scale", scale)
	m.set_shader_parameter("vary", vary)
	m.set_shader_parameter("patch_amt", patch_)
	m.set_shader_parameter("speck", speck)
	m.set_shader_parameter("rough_lo", rlo)
	m.set_shader_parameter("rough_hi", rhi)
	m.set_shader_parameter("bump_amt", bump)
	m.set_shader_parameter("tri", 1.0 if tri else 0.0)
	if photo:
		m.set_shader_parameter("photo", photo)
		m.set_shader_parameter("use_photo", 1.0)
		m.set_shader_parameter("photo_scale", photo_scale)
	return m

# The roadside gravel's material as earth, coloured by the vertices.
static func dirt(gravel: Material) -> Material:
	if gravel is ShaderMaterial:
		var m := _surface_mat(Color.WHITE, 0.35, 0.4, 0.2, 0.12, 0.85, 1.0, 0.6, false)
		m.set_shader_parameter("tint", 1.0)
		return m
	var plain := StandardMaterial3D.new()
	plain.vertex_color_use_as_albedo = true
	return plain

static func _terrain_mat(open_world: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("terrain", TERRAIN_SHADER)
	m.set_shader_parameter("detail", _detail)
	m.set_shader_parameter("bump", _bump)
	var g := _photo("grass.jpg")
	var r := _photo("rock.jpg")
	if g:
		m.set_shader_parameter("grass_tex", g); m.set_shader_parameter("use_grass", 1.0)
	if r:
		m.set_shader_parameter("rock_tex", r); m.set_shader_parameter("use_rock", 1.0)
	if open_world:
		var l := LAKE.grow(70.0)
		m.set_shader_parameter("lake", Vector4(l.position.x, l.position.y, l.end.x, l.end.y))
		m.set_shader_parameter("water_y", WATER_Y)
	return m

static func _water_mat() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("water", WATER_SHADER)
	m.set_shader_parameter("bump", _bump)
	return m

# Re-materials every mesh of an imported map by its Blender material name.
static func style(root: Node, open_world: bool) -> void:
	if not high():
		return
	_textures()
	var asphalt := _photo("asphalt.jpg")
	var mats := {}
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var src := mi.get_active_material(s) as BaseMaterial3D
			if src == null:
				continue
			var key := src.resource_name
			if not mats.has(key):
				mats[key] = _material_for(key, src, open_world, asphalt)
			if mats[key]:
				mi.set_surface_override_material(s, mats[key])

static func _material_for(key: String, src: BaseMaterial3D, open_world: bool, asphalt: Texture2D) -> Material:
	var c := src.albedo_color
	match key:
		"Grass":
			return _terrain_mat(open_world)
		"Asphalt":
			return _surface_mat(c, 0.22, 0.28, 0.14, 0.55, 0.62, 0.92, 0.18, false, asphalt, 0.2)
		"Gravel":
			return _surface_mat(c * Color(0.74, 0.72, 0.70), 0.35, 0.35, 0.18, 0.45, 0.85, 1.0, 0.45, false)
		"Rock", "ShoreRock":
			return _surface_mat(c * 0.95, 0.18, 0.4, 0.15, 0.2, 0.8, 1.0, 0.6, true)
		"Embankment": # road-side slopes from the Blender update: earthy grass, no specks
			return _surface_mat(c, 0.08, 0.3, 0.2, 0.0, 0.9, 1.0, 0.35, false)
		"Leaf", "Leaves", "Reed":
			return _surface_mat(c * 0.9, 0.02, 0.32, 0.25, 0.0, 0.8, 0.95, 0.0, false)
		"Concrete", "Pit":
			return _surface_mat(c * 0.92, 0.12, 0.12, 0.08, 0.3, 0.75, 0.95, 0.12, true)
		"Water":
			return _water_mat()
	return null

# True once a car has sunk into the lake (the sheet itself is not solid).
static func under_water(p: Vector3) -> bool:
	var q := Vector2(p.x, p.z)
	return p.y < WATER_Y - 0.8 and LAKE.grow(LAKE_GROW).has_point(q) and not ROAD_GAP.has_point(q)

# The Blender water sheet sits at y 40.4, but the ground just past its north edge dips to ~23 m, so the
# sheet's edge floated in the air and threw a shadow: the dark strip by the lake. Raise that bank under the
# water's edge (falling away at 1:4), grow the sheet a little so its edge lies on the bank, and stop it casting
# shadows. Runs before the heightfield collider is built, so driving matches what is drawn.
static func fix_lake(world: Node) -> void:
	var water := world.find_child("Water", true, false) as MeshInstance3D
	var terrain := world.find_child("Terrain", true, false) as MeshInstance3D
	if water == null or terrain == null:
		return
	var arr := terrain.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	const N := 151
	var grid := PackedInt32Array()
	grid.resize(N * N)
	grid.fill(-1)
	for i in v.size():
		grid[roundi((v[i].z + 1500.0) / 20.0) * N + roundi((v[i].x + 1500.0) / 20.0)] = i
	var changed := false
	for i in v.size():
		var p := v[i]
		var dx := maxf(maxf(LAKE.position.x - p.x, p.x - LAKE.end.x), 0.0)
		var dz := maxf(maxf(LAKE.position.y - p.z, p.z - LAKE.end.y), 0.0)
		var d := Vector2(dx, dz).length()
		if ROAD_GAP.grow(3.0).has_point(Vector2(p.x, p.z)) and not ROAD_GAP.has_point(Vector2(p.x, p.z)):
			d = 1.0 # banks either side of the road hold the lake back
		if d <= 0.0 or d > 110.0:
			continue
		var y := WATER_Y + 1.2 - 0.25 * maxf(d - LAKE_GROW - 8.0, 0.0)
		if y > p.y:
			v[i].y = y
			changed = true
	if changed:
		for r in range(1, N - 1): # smooth normals from the 20 m grid around the lake
			for col in range(1, N - 1):
				var i := grid[r * N + col]
				if i < 0:
					continue
				var x := col * 20.0 - 1500.0
				var z := r * 20.0 - 1500.0
				if not LAKE.grow(160.0).has_point(Vector2(x, z)):
					continue
				var hl := v[grid[r * N + col - 1]].y; var hr := v[grid[r * N + col + 1]].y
				var hd := v[grid[(r - 1) * N + col]].y; var hu := v[grid[(r + 1) * N + col]].y
				nrm[i] = Vector3(hl - hr, 40.0, hd - hu).normalized()
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = nrm
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(0, terrain.mesh.surface_get_material(0))
		terrain.mesh = mesh
	var lk := LAKE.grow(LAKE_GROW)
	var st := SurfaceTool.new()
	for r: Rect2 in [ # the sheet minus ROAD_GAP
			Rect2(lk.position, Vector2(lk.size.x, ROAD_GAP.position.y - lk.position.y)),
			Rect2(lk.position.x, ROAD_GAP.position.y, ROAD_GAP.position.x - lk.position.x, lk.end.y - ROAD_GAP.position.y),
			Rect2(ROAD_GAP.end.x, ROAD_GAP.position.y, lk.end.x - ROAD_GAP.end.x, lk.end.y - ROAD_GAP.position.y)]:
		var part := PlaneMesh.new()
		part.size = r.size
		st.append_from(part, 0, Transform3D(Basis.IDENTITY, Vector3(r.get_center().x, WATER_Y, r.get_center().y)))
	st.set_material(water.mesh.surface_get_material(0))
	water.mesh = st.commit()
	water.transform = Transform3D.IDENTITY
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# Distant ranges beyond the map (open world only): one unshaded mesh, peaks dusted with snow.
static func build_backdrop(parent: Node) -> ShaderMaterial:
	const SEG := 240
	const PEAK := 700.0
	var nz := FastNoiseLite.new()
	nz.seed = 7
	nz.frequency = 0.9
	nz.fractal_octaves = 5
	# the first row is a plain from under the edge of the map to the foot of these mountains: FALCON PASS looks down on it
	var rows := [[1350.0, 10.0, 0.0], [2350.0, -60.0, 0.0], [2600.0, 0.0, 0.55], [2850.0, 0.0, 1.0], [3150.0, 0.0, 0.7], [3300.0, -80.0, 0.0]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := []
	for k in SEG + 1:
		var ang := TAU * k / SEG
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var h := 0.5 + 0.5 * nz.get_noise_1d(k * 0.05)                    # 0..1 ridge line
		var h2 := 0.5 + 0.5 * nz.get_noise_1d(k * 0.05 + 40.0)
		var col := []
		for r in rows:
			var y: float = r[1] + r[2] * PEAK * (0.25 + 0.75 * pow(h if r[0] < 3000.0 else h2, 1.6))
			col.append(Vector3(dir.x * r[0], y, dir.z * (r[0] + 1500.0) - 1500.0)) # an oval: the map is 3 x 6 km, z -4500 to 1500
		pts.append(col)
	for k in SEG:
		for j in rows.size() - 1:
			var a: Vector3 = pts[k][j]; var b: Vector3 = pts[k + 1][j]
			var c: Vector3 = pts[k + 1][j + 1]; var d: Vector3 = pts[k][j + 1]
			for p in [a, b, c, a, c, d]:
				st.set_color(Color(randf(), 0, 0))
				st.add_vertex(p)
	st.generate_normals()
	var m := ShaderMaterial.new()
	m.shader = _shader("ring", RING_SHADER)
	m.set_shader_parameter("peak", PEAK)
	st.set_material(m)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-3400, -100, -6400), Vector3(6800, 900, 9800))
	parent.add_child(mi)
	return m

# Gentle grade: a little more contrast and colour than the flat default; affordable on Mobile.
static func grade(env: Environment) -> void:
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.07
	env.adjustment_saturation = 1.08
	env.adjustment_brightness = 0.98
	env.fog_density = 0.0008
