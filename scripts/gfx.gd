extends RefCounted
# Graphics upgrade for both maps, built to stay cheap on the Mobile renderer:
#  - world-space detail shaders (the Blender meshes have no UVs): terrain with slope rock, snow, lake beach;
#    asphalt with grain and aggregate; gravel shoulders; rocks; leaf colour variation; animated lake
#  - a ring of distant mountains behind the map, hazed into the sky
#  - lake fix: the water sheet floated above a hollow on its north side (dark strip); the bank is raised under it
#  - a light colour grade
# Every texture is generated at start-up, but for the asphalt: a CC0 photo (assets/textures/SOURCES.md), on HIGH only. Optional CC0
# photo textures are used instead when present: res://assets/textures/grass.jpg, rock.jpg (see the upgrade notes).
# GFX LOW (pause menu, or by itself on a slow phone) keeps the plain materials and no sun shadow, at 30 FPS.
# RESOLUTION is a choice of its own: 480p, 720p, 1080p or AUTO.

const GFX_FILE := "user://gfx.cfg"
const HEIGHTS: Array[int] = [480, 720, 900, 1080]
const SLOW_LOOP := 12.0 # ms; the Redmi (Helio G85 class) needs 8, and its chip is on the list. shortcut: only far slower processors count, lower it with more phones measured
const TEX_DIR := "res://assets/textures/"
const WATER_Y := 40.4
const LAKE := Rect2(-1092.4, 65.7, 645.0, 248.4) # Blender water sheet: x, z, width, depth
const LAKE_GROW := 25.0                           # water sheet grows this much on every side
const ROAD_GAP := Rect2(-777, 268, 59, 71.1)          # no water here: past the bridge the road dips below WATER_Y

static var _detail: ImageTexture
static var _bump: ImageTexture
static var _shaders := {}
static var _shaders_lock := Mutex.new()
static var _rested := 0 # ms
static var _loop := -1.0 # ms
static var _top := 0     # FPS, see top_rate()
static var _asked := 0.0 # FPS
static var ending: Semaphore # the game quits: the thread stops at its next rest(), see regions.gd
static var stopped := false

static func _read(key: String, default: Variant) -> Variant:
	var c := ConfigFile.new()
	c.load(GFX_FILE)
	return c.get_value("gfx", key) if c.has_section_key("gfx", key) else default

static func _write(key: String, value: Variant) -> void:
	var c := ConfigFile.new()
	c.load(GFX_FILE) # keep the other choices
	c.set_value("gfx", key, value)
	c.save(GFX_FILE)

# GRAPHICS is AUTO until the player chooses. AUTO starts from what the phone is (weak()), then the frame rate of the drive decides
# (_watch_fps() in main.gd): below 30 FPS HIGH becomes LOW, and the picture gets smaller. What it finds is kept for the next start.
static func high() -> bool:
	return choice() if chosen() else _read("auto_high", not (OS.has_feature("mobile") and weak(RenderingServer.get_video_adapter_name(), _loop_ms())))

static func choice() -> Variant: # true HIGH, false LOW, null AUTO
	return _read("high", null)

static func chosen() -> bool:
	return choice() != null

static func set_high(on: Variant) -> void: # null: AUTO, which looks at the phone afresh
	_write("high", on)
	_write("auto_high", null)

static func too_slow() -> void: # what AUTO found out
	_write("auto_high", false)

# A graphics chip that draws HIGH at 10 FPS (measured on a Mali-G52; LOW 27-30), or a slow processor. Better found before the map is built: one built on
# HIGH keeps its trees and materials when the picture turns LOW during the drive.
static func weak(chip: String, loop_ms: float) -> bool:
	var r := RegEx.create_from_string("Mali-(T|G3|G5[127]\\b)|Adreno.* ([345]\\d\\d|6[01]\\d)$|PowerVR Rogue")
	return loop_ms > SLOW_LOOP or r.search(chip) != null

static func _loop_ms() -> float: # how long the processor takes for the same small sum; the best of three, once per start
	if _loop < 0.0:
		var best := INF
		for k in 3:
			var t := Time.get_ticks_usec()
			var x := 0.0
			for i in 50000:
				x += sqrt(i) * 0.5
			best = minf(best, (Time.get_ticks_usec() - t) / 1000.0)
		_loop = best
	return _loop

const TRAFFIC := {"OFF": 0, "LOW": 1, "MEDIUM": 2, "HIGH": 3}

static func traffic() -> int:
	var v: Variant = _read("traffic", 2)
	return clampi(v, 0, 3) if v is int else 2 if v else 0 # it was ON or OFF until 2026-12-30

static func set_traffic(level: int) -> void:
	_write("traffic", level)

static func traffic_name() -> String:
	return TRAFFIC.find_key(traffic())

static func crowd() -> float: # share of the vehicles on every road
	return [0.0, 0.25, 0.5, 1.0][traffic()]

# Lines of the 3D picture. 0 = AUTO: the most this phone keeps up with (found by slower()).
static func resolution() -> int:
	return _read("res", 0)

static func lines() -> int:
	var r := resolution()
	return r if r > 0 else (int(_read("auto_lines", HEIGHTS[-1])) if high() else HEIGHTS[0])

static func next_resolution(screen: int) -> void: # AUTO, then each size this screen can show
	var all := [0] + HEIGHTS.filter(func(h: int) -> bool: return h <= maxi(screen, HEIGHTS[0]))
	_write("res", all[(all.find(resolution()) + 1) % all.size()])
	_write("auto_lines", HEIGHTS[-1]) # choosing AUTO again starts the search again

static func slower() -> void: # AUTO only: one size down
	if resolution() == 0:
		var least := 1 if fast() else 0 # at 90 FPS and 480 lines the far road is a blur
		_write("auto_lines", HEIGHTS[maxi(HEIGHTS.find(lines()) - 1, least)])

static func resolution_name() -> String:
	return ("AUTO (%dp)" if resolution() == 0 else "%dp") % lines()

static func scale(screen: Vector2i) -> float: # of the 3D picture; the UI stays crisp
	return clampf(float(lines()) / mini(screen.x, screen.y), 0.25, 1.0)

# FRAME RATE. Android holds a game at 60 FPS, which is 45 on a 90 Hz screen, until it asks for more.
static func fast() -> bool:
	return top_rate() > 60 and _read("fast", false)

static func set_fast(on: bool) -> void:
	_write("fast", on)
	_write("res", 0) # a size chosen for 45 FPS would hold it back
	_write("auto_lines", HEIGHTS[-1])

static func top_rate() -> int: # the most this phone's screen can show; 60 where the game cannot ask for it
	if _top == 0:
		_top = 60
		if _surface():
			for m: Variant in _view().getDisplay().getSupportedModes():
				_top = maxi(_top, roundi(m.getRefreshRate()))
	return _top

static func goal() -> float: # FPS the phone gives the game at this moment
	var hz := DisplayServer.screen_get_refresh_rate()
	return 45.0 if hz <= 0.0 else hz if fast() else minf(hz, 60.0)

static func _view() -> Variant:
	return Engine.get_singleton("AndroidRuntime").getActivity().getGodot().getRenderView().getView()

static func _surface() -> Variant: # null: not Android, or older than Android 11
	if not Engine.has_singleton("AndroidRuntime"):
		return null
	var s: Variant = _view().getHolder().getSurface()
	return s if s and s.has_java_method("setFrameRate") else null

static func ask_rate(again := false) -> void: # again: Android has made the surface anew
	var tree: SceneTree = Engine.get_main_loop()
	if again: # Android says so before the new surface is there, and Swappy asks for its own rate on it with the first frame: the last one counts
		await tree.create_timer(0.5).timeout
	var hz := float(top_rate()) if fast() else 0.0 # 0: as the system likes
	if hz == _asked and not (again and hz > 0.0):
		return
	var s: Variant = _surface()
	if s == null:
		return
	_asked = hz
	s.setFrameRate(hz, 0)
	await tree.create_timer(0.5).timeout
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED) # Godot's frame pacing keeps the old rate until the swapchain is made anew
	await tree.process_frame
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED) # see main.gd _ready()

# On a phone that manages 24 FPS, frames cover 2 or 3 physics steps by turns and the road jerks past. At a steady 30 each covers 2.
static func apply(main: Node) -> void:
	var on := high()
	var vp: Viewport = main.get_viewport()
	vp.scaling_3d_scale = scale(main.get_window().size)
	vp.msaa_3d = Viewport.MSAA_2X if on and not fast() else Viewport.MSAA_DISABLED # 0.3 ms on a Pixel 7a
	main._sun.shadow_enabled = on and not fast() # 64 -> 80 FPS on a Pixel 7a
	if not on and not fast():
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
	_shaders_lock.lock() # regions.gd's thread asks too, also while a scene loads
	if not _shaders.has(key):
		var s := Shader.new()
		s.code = code
		_shaders[key] = s
	var found: Shader = _shaders[key]
	_shaders_lock.unlock()
	return found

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
uniform sampler2D photo : filter_linear_mipmap_anisotropic, repeat_enable; // of asphalt: r, g slope, b roughness, a brightness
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
uniform float drops = 1.0; // 0: the car is in a tunnel, no drops land around it
uniform mat4 car_from; // into the box around the player's car, whose picture and shade lie on the soaked road
uniform vec3 car_half = vec3(0.0); // half its size; 0: none (LOW has a flat shadow)
uniform vec3 car_paint = vec3(0.1); // as lit as it is now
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
		vec4 real = texture(photo, wp.xz * photo_scale);
		col *= real.a * 2.0;
		bb = real.rg;
		d.b = real.b;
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
			b += off / max(dist, 0.001) * smoothstep(0.07, 0.0, abs(dist - age * 0.3)) * (1.0 - age) * 0.35 * close * wet * drops;
		}
		vec3 q = (car_from * vec4(wp, 1.0)).xyz;
		if (car_half.x > 0.0 && dot(q, q) < 200.0) { // the Mobile renderer has no screen reflections: follow the mirrored ray to the car
			vec3 look = normalize(wp - CAMERA_POSITION_WORLD);
			vec3 up = normalize(n + vec3(b.x, 0.0, b.y) * 0.5);
			vec3 r = mat3(car_from) * reflect(look, up);
			vec3 size = car_half * vec3(1.12, 1.35, 1.08); // an egg about the size of the car: no hard edges, as on rough asphalt
			vec3 p = (q + vec3(0.0, car_half.y * 0.5, 0.0)) / size;
			r /= size;
			float mid = -dot(p, r) / dot(r, r);
			float off = dot(p, p) - mid * mid * dot(r, r);
			float seen = max(smoothstep(1.0, 0.4, off) * step(0.0, mid), smoothstep(1.0, 0.6, dot(p, p)));
			vec3 hit = p + r * max(mid - sqrt(max(1.0 - off, 0.0) / dot(r, r)), 0.0);
			vec3 c = mix(car_paint * 0.1, car_paint, smoothstep(-0.2, 0.1, hit.y) * (1.0 - 0.85 * smoothstep(0.45, 0.65, hit.y))); // sill, body, glass
			c += vec3(2.2, 0.04, 0.02) * smoothstep(-0.4, -0.65, hit.z) * smoothstep(0.3, 0.05, abs(hit.y - 0.3)) * smoothstep(0.15, 0.5, abs(hit.x)); // tail lights
			EMISSION = c * seen * (0.1 + 1.1 * pow(1.0 - max(dot(-look, up), 0.0), 5.0)) * mix(0.55, 1.0, pool);
			float under = (1.0 - smoothstep(0.0, 0.7, length(max(abs(q.xz) - car_half.xz + 0.35, 0.0)))) * (1.0 - smoothstep(0.3, 2.0, -q.y - car_half.y));
			ALBEDO *= 1.0 - 0.85 * under;
			SPECULAR *= (1.0 - seen) * (1.0 - under); // the car hides the sky: a dark decal alone does not show on a road that shines
		}
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + vec3(b.x, b.y * tri, b.y)), 0.0)).xyz);
}
"""

# Goes into the shader above, before "ALBEDO = col". UV.x: m from the middle of the road; UV2.x: half width of the asphalt.
const ROAD_LINES := """	float x = abs(UV.x);
	float aa = fwidth(UV.x) + 0.01;
	float line = 1.0 - smoothstep(0.07, 0.07 + aa, abs(x - UV2.x + 0.3));
	col = mix(col, vec3(0.62), line * mix(0.6, 0.95, d.g));
	col = mix(col, vec3(0.62, 0.42, 0.04), (1.0 - smoothstep(0.07, 0.07 + aa, abs(x - 0.13))) * mix(0.6, 0.95, d.g));
	float lane = (1.0 - smoothstep(0.07, 0.07 + aa, abs(x - UV2.x * 0.5))) * step(mod(UV.y, 12.0), 4.0) * smoothstep(7.5, 8.5, UV2.x); // two lanes each way
	col = mix(col, vec3(0.62), lane * mix(0.6, 0.95, d.g));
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
static func _surface_mat(base: Color, scale: float, vary: float, patch_: float, speck: float, rlo: float, rhi: float, bump: float, tri: bool) -> ShaderMaterial:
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
	return m

static func asphalt() -> ShaderMaterial: # of every road but the desert's
	if not high():
		return _surface_mat(Color(0.15, 0.15, 0.153), 0.22, 0.12, 0.10, 0.2, 0.80, 0.92, 0.07, false)
	var m := _surface_mat(Color(0.30, 0.287, 0.271), 0.22, 0.12, 0.10, 0.0, 0.72, 0.95, 0.3, false)
	m.set_shader_parameter("photo", load(TEX_DIR + "asphalt.png"))
	m.set_shader_parameter("use_photo", 1.0)
	m.set_shader_parameter("photo_scale", 1.0 / 2.1) # a tile is 2.1 m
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

static func _terrain_mat() -> ShaderMaterial:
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
	return m

static func _water_mat() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("water", WATER_SHADER)
	m.set_shader_parameter("bump", _bump)
	return m

# Re-materials every mesh of an imported map by its Blender material name.
static func style(root: Node) -> void:
	if not high():
		return
	_textures()
	var mats := {}
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var src := mi.get_active_material(s) as BaseMaterial3D
			if src == null:
				continue
			var key := src.resource_name
			if not mats.has(key):
				mats[key] = _material_for(key, src)
			if mats[key]:
				mi.set_surface_override_material(s, mats[key])

static func _material_for(key: String, src: BaseMaterial3D) -> Material:
	var c := src.albedo_color
	match key:
		"Grass":
			return _terrain_mat()
		"Asphalt":
			return asphalt()
		"Gravel":
			return _surface_mat(c * Color(0.74, 0.72, 0.70), 0.35, 0.35, 0.18, 0.45, 0.85, 1.0, 0.45, false)
		"Rock", "ShoreRock":
			return _surface_mat(c * 0.95, 0.18, 0.4, 0.15, 0.2, 0.8, 1.0, 0.6, true)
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

# The Blender water sheet, a little larger so that its edge lies under the bank that tools/make_valley.gd raised round the lake,
# and not where the road dips below it.
static func fix_lake(world: Node) -> void:
	var water := world.find_child("Water", true, false) as MeshInstance3D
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

# Gentle grade, on HIGH a film's: warm lights, and shadows that are neither blue nor quite black, as in dusty air.
static func grade(env: Environment) -> void:
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.03
	env.adjustment_saturation = 0.97
	env.adjustment_brightness = 0.98
	if high():
		var film := Gradient.new() # what each of red, green and blue becomes
		film.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
		film.colors = PackedColorArray([Color(0.022, 0.02, 0.018), Color(0.27, 0.255, 0.238), Color(0.525, 0.505, 0.478), Color(0.79, 0.76, 0.715), Color(1.0, 0.98, 0.93)])
		var strip := GradientTexture1D.new()
		strip.gradient = film
		env.adjustment_color_correction = strip
	env.fog_light_color = Color(0.67, 0.74, 0.81) # gentle blue-grey haze for atmospheric depth
	env.fog_density = 0.00085
	env.ambient_light_energy = 1.22 # slight boost so shaded leaf undersides read softly
