extends Node3D
# The desert, the last region of the world. One closed road of 7 km past a race camp, dunes, a red canyon, a dry
# salt lake and an oasis; the sand beside it can be driven on. models/desert.py makes the land, the models and the list of
# what stands where; this file gives them materials, colliders and light. All of that is laid out round 0, 0: this node
# stands at AT, so what is inside it (and in its scripts) has the numbers of models/desert.py, and main.gd's road the world's.
# The phone's renderer has no glow, occlusion, subsurface light or volumetric fog that it could afford, so: occlusion is
# baked into the vertex colours, dust is worked out in the rock's shader, the flag uses BACKLIGHT, hot metal gets a glow
# quad, and the oasis mirrors a flattened copy of its palms and rocks. GFX LOW shows the vertex colours alone.

const Gfx := preload("res://scripts/gfx.gd")
const Data := preload("res://scripts/desert_data.gd")
const Town := preload("res://scripts/desert_town.gd")
const Folk := preload("res://scripts/desert_folk.gd")
const Props := preload("res://scripts/desert_props.gd")
const Roadside := preload("res://scripts/roadside.gd")
const Route := preload("res://scripts/route.gd")
const AT := Vector3(-30, 0, -25860) # its middle in the world; its ground points then meet those of the northern road
const Out := preload("res://scripts/north_data.gd")
const WAY := Vector2(-55, 884) # the road from the north runs along this x, from the edge of the land to this z at the ring
const AIR := {fog_density = 0.00055, fog_sky_affect = 0.05, fog_sun_scatter = 0.25, ambient_light_energy = 1.1,
	ambient_light_sky_contribution = 0.55} # the rest comes back from the sand, in the haze's colour (light())
const DUST := [Color(0.70, 0.36, 0.16), Color(0.70, 0.38, 0.19)] # behind the car, off a rail
const HALF := 1500.0   # half width of the land
const SALT := Rect2(-960, -1185, 1420, 500) # the salt lake: nothing grows there
const EDGE := 1420.0   # beyond this the car is lost
const CELL := 10.0
const N := 301         # ground points along one side
const SKY := {top = Color(0.0, 0.31, 0.66), horizon = Color(0.90, 0.83, 0.68), cloud = Color(1.0, 0.95, 0.88), cover = 0.66}
const HAZE := [Color(0.84, 0.70, 0.54), Color(0.93, 0.62, 0.42)] # at noon, at sunset
const CANYON := Vector3(730, -345, 400) # x, z, radius of the part that dust lies in
const WRECKS := ["muscle_gt", "shaheen", "nawab"]
const PAINTS := [Color(0.16, 0.30, 0.33), Color(0.52, 0.40, 0.22), Color(0.42, 0.10, 0.06)]
# kind -> [m from which it is no longer drawn, side of the squares drawn in one go, collider: radius and height, a box, or 0 = its hull]
const KINDS := {
	Boulder0 = [420.0, 240.0, 0], Boulder1 = [420.0, 240.0, 0], Boulder2 = [420.0, 240.0, 0], Boulder3 = [420.0, 240.0, 0],
	Hoodoo0 = [1300.0, 700.0, Vector2(1.6, 11)], Hoodoo1 = [1300.0, 700.0, Vector2(1.6, 8)],
	Butte0 = [0.0, 9000.0, 0], Butte1 = [0.0, 9000.0, 0], Butte2 = [0.0, 9000.0, 0],
	Cactus = [700.0, 130.0, Vector2(0.32, 5)], Barrel = [130.0, 130.0, null], Scrub0 = [190.0, 150.0, null], Scrub1 = [190.0, 150.0, null],
	Palm0 = [900.0, 400.0, Vector2(0.3, 7)], Palm1 = [900.0, 400.0, Vector2(0.3, 5)],
	Drum = [260.0, 400.0, Vector2(0.3, 0.9)], Tyre = [220.0, 400.0, null], Spikes = [300.0, 400.0, null], Engine = [200.0, 400.0, Vector2(0.6, 1.2)],
	Gate = [900.0, 400.0, null], Tent = [500.0, 400.0, null], Flag = [700.0, 400.0, Vector2(0.1, 9)],
	Pots = [110.0, 100.0, null], Charpai = [130.0, 100.0, null], Goat = [150.0, 100.0, null], Sacks = [130.0, 100.0, null], Lamp = [260.0, 100.0, null], Hedge = [150.0, 60.0, null],
	Cart = [200.0, 100.0, Vector2(1.0, 1.4)], Stall = [220.0, 100.0, Vector2(1.2, 2.2)], Hay = [300.0, 100.0, Vector2(1.5, 2.2)], Camel = [300.0, 100.0, Vector2(0.7, 2.2)],
	Hut = [900.0, 200.0, Vector2(2.6, 3.5)], Neem = [600.0, 130.0, Vector2(0.35, 3)], Pole2 = [450.0, 200.0, Vector2(0.14, 7)],
	Motorbike = [90.0, 100.0, null], Handpump = [130.0, 100.0, Vector2(0.9, 1.2)], Bricks = [170.0, 100.0, Vector3(1.7, 1.1, 1.3)], Trough = [150.0, 100.0, Vector3(2.2, 0.7, 0.9)], Tyres = [150.0, 100.0, Vector2(0.4, 0.9)],
	Tandoor = [130.0, 100.0, Vector2(0.6, 0.9)], Table = [130.0, 100.0, null], Fuel = [220.0, 100.0, Vector3(1.5, 1.9, 1.0)], Plot = [110.0, 100.0, null],
	Wagon0 = [180.0, 100.0, Vector3(2.0, 1.9, 4.5)], Wagon1 = [180.0, 100.0, Vector3(2.0, 1.9, 4.5)], Pickup = [180.0, 100.0, Vector3(2.0, 1.7, 4.4)],
}
# The sandstorm that comes by itself: a wall of dust that crosses the whole map with the wind. Its place follows from the
# hour alone, so friends see the same one; where their clock is held (10:00 and 0:30, net_drive.gd) none is on the map.
const STORM_FROM := 4.0  # o'clock of the first one of the day...
const STORM_EVERY := 8.0 # ...and hours to the next. An hour is a minute of play
const FRONT := Vector3(-2800.0, 24.0, 1680.0) # x where it rises, m/s, m from its front to its end: 70 s for a car that stands
const CACTUS_NEAR := 120.0 # m: closer than this the spines are drawn

var land: Node3D
var town: Node3D
var folk: Node3D
var props: Props
const TRACKS := 2400 # pieces of 0.5 m for all four wheels: 300 m of driving
var tracks: MultiMesh # null on GFX LOW: there main.gd draws its flat marks
var _tint := PackedColorArray() # the land's own colour, at the points of _hd
var _pressed := 0 # pieces so far
var _buried := 0  # of them, taken away by the storm
var _last := {}   # wheel -> [where its last piece ended, m so far]
var _beams: Array[MeshInstance3D] = []
var _plumes: Array[CPUParticles3D] = [] # sand thrown up by the wheels, on GFX LOW by the rear ones only
var _main: Node
var _hd := PackedFloat32Array()
var _rail := PackedFloat32Array()
var _lib := {}
var _mats := {}        # the glb's material name -> material
var _lit: Array[ShaderMaterial] = [] # those that need the sun and the dust colour
var _solid: StaticBody3D
var _storm := 0.0
var _herd := []
var _night := 0.0
var _walls: Array[MeshInstance3D] = [] # of the storm: its front, its end
var _gusts: MultiMeshInstance3D
var _dunes := PackedByteArray() # 255: the sun reaches it
var _dunes_tex: ImageTexture
var _tops := PackedFloat32Array() # of the shade over the last row that _shade() has done
var _row := -1        # the next one; -1: none under way
var _shade_sun := Vector3.ZERO # the sun it was made for
var _scan := 0

# ---------------- Shaders ----------------
# Shared: the dust that lies in the canyon, and light under water.
const HEAD := "shader_type spatial;\n"
const COMMON := """
uniform sampler2D rock_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mask : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 dust = vec3(0.6, 0.35, 0.2);
uniform vec3 sun = vec3(1.0, 0.9, 0.8);
uniform vec3 sun_dir = vec3(0.4, 0.6, 0.5);
uniform float storm = 0.0;
uniform float night = 0.0;
uniform float water_y = 5.1;
uniform vec4 pond;
uniform vec3 canyon;
uniform float cliffs = 13.0;
uniform sampler2D dunes : filter_linear, repeat_disable; // where a low sun is behind a dune: _shade()
uniform vec3 dunes_at; // its corner in the world, points along a side
varying vec3 wp;
varying vec3 wn;

const vec3 LANTERN = vec3(1.5, 0.75, 0.28);
float buried(float dist) {
	float low = 1.0 - smoothstep(-4.0, 24.0, wp.y - cliffs);
	float drift = texture(mask, wp.xz * 0.004 + vec2(TIME * 0.004, 0.0)).g;
	return low * smoothstep(20.0, 260.0, dist) * (0.45 + 0.8 * drift) * (1.0 - smoothstep(canyon.z * 0.75, canyon.z * 1.25, distance(wp.xz, canyon.xy)));
}

vec3 sunken(vec3 col) { // what lies under water: tinted by the depth, with moving nets of light
	float deep = water_y - wp.y;
	if (deep <= 0.0 || wp.x < pond.x || wp.z < pond.y || wp.x > pond.z || wp.z > pond.w) return col;
	float a = texture(mask, wp.xz * 0.055 + TIME * vec2(0.012, 0.008), 2.0).r;
	float b = texture(mask, wp.xz * 0.071 - TIME * vec2(0.009, -0.013), 2.0).r;
	float net = pow(a * b, 0.8) * 1.6 + 0.10 * (a + b);
	return col * exp(-deep * vec3(0.55, 0.16, 0.13)) * (0.85 + 3.2 * net * smoothstep(0.0, 0.35, deep) * exp(-deep * 0.25));
}

vec3 shaded(vec3 col, vec2 p) { // the engine's own shadows end 110 m from the car
	return col * mix(vec3(0.50, 0.53, 0.62), vec3(1.0), texture(dunes, ((p - dunes_at.xy) / 10.0 + 0.5) / dunes_at.z).r);
}

float streaks(vec2 p) { // sand blown over the ground
	float a = texture(mask, vec2(p.x * 0.012 - TIME * 0.22, p.y * 0.11)).g;
	float b = texture(mask, vec2(p.x * 0.021 - TIME * 0.37, p.y * 0.19 + 0.4)).g;
	return smoothstep(0.50, 0.72, a * 0.6 + b * 0.4);
}
"""
const VERTEX := """
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
"""
# The land. UV = (rock, salt). In the town u < 0: 0 to -1 trodden earth without ripples, below that the light of the lanterns.
const SAND := HEAD + COMMON + VERTEX + """
void fragment() {
	vec3 n = normalize(wn);
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(25.0, 130.0, dist);
	float rock = smoothstep(0.25, 0.6, UV.x + (texture(mask, wp.xz * 0.03).g - 0.5) * 0.5);
	float salt = smoothstep(0.3, 0.7, UV.y + (texture(mask, wp.xz * 0.02).g - 0.5) * 0.7);
	vec3 big = texture(mask, wp.xz * 0.0045).rgb;
	vec3 small = texture(mask, wp.xz * 0.11).rgb;
	vec3 col = COLOR.rgb * mix(0.72, 1.26, big.g) * mix(0.90, 1.08, small.g);
	col = mix(col, col * vec3(1.12, 0.92, 0.72), smoothstep(0.45, 0.7, big.g) * 0.6); // redder drifts
	vec2 lie = vec2(wp.x * 0.24 + wp.z, wp.z * 0.24 - wp.x); // the ripples lie across the wind, like the dunes
	vec3 rip = texture(sand_tex, lie.yx * 0.20).rgb;
	vec3 wave = texture(sand_tex, lie.yx * 0.021).rgb;
	float loose = (1.0 - rock) * (1.0 - salt) * (1.0 - 0.96 * clamp(-UV.x, 0.0, 1.0));
	vec2 b = ((rip.rg - 0.5) * 1.1 * near + (wave.rg - 0.5) * 0.42) * loose;
	col *= 1.0 + ((rip.b - 0.45) * 0.30 * near + (wave.b - 0.45) * 0.16) * loose;
	col *= 1.0 + (small.b - 0.5) * 0.16 * near;
	// salt: plates with raised white seams
	float seam = texture(mask, wp.xz * 0.085).r;
	col = mix(col, vec3(0.70, 0.64, 0.56) * mix(0.80, 1.12, big.g) * mix(0.86, 1.25, seam * (0.35 + 0.65 * near)), salt * 0.85);
	// rock: bands of colour, cracks from the side and from above
	if (rock > 0.01) {
		vec3 w = pow(abs(n), vec3(4.0));
		w /= w.x + w.y + w.z;
		vec3 c = texture(rock_tex, wp.zy * 0.07).rgb * w.x + texture(rock_tex, wp.xz * 0.07).rgb * w.y + texture(rock_tex, wp.xy * 0.07).rgb * w.z;
		float band = texture(mask, vec2(wp.y * 0.055 + big.g * 0.12, 0.37)).g;
		vec3 stone = COLOR.rgb * mix(0.55, 1.5, band) * mix(0.35, 1.12, c.b);
		col = mix(col, stone, rock);
		b = mix(b, (c.rg - 0.5) * 1.5, rock);
	}
	col = shaded(sunken(col), wp.xz);
	float blow = streaks(wp.xz) * (0.05 + 0.55 * storm) * (1.0 - smoothstep(60.0, 300.0, dist));
	col = mix(col, vec3(0.80, 0.47, 0.24), blow);
	float hide = buried(dist);
	ALBEDO = col * (1.0 - hide);
	EMISSION = dust * hide + col * LANTERN * max(-UV.x - 1.0, 0.0) * night;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + vec3(b.x, 0.0, b.y)), 0.0)).xyz);
}
"""
# Canyon walls, buttes and boulders: baked bands and occlusion, cracks cut in by the normal map, dust at the foot.
const ROCK := HEAD + COMMON + VERTEX + """
void fragment() {
	vec3 n = normalize(wn);
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(15.0, 90.0, dist);
	vec3 w = pow(abs(n), vec3(5.0));
	w /= w.x + w.y + w.z;
	vec3 a = texture(rock_tex, wp.zy * 0.085).rgb * w.x + texture(rock_tex, wp.xz * 0.085).rgb * w.y + texture(rock_tex, wp.xy * 0.085).rgb * w.z;
	vec3 c = texture(rock_tex, wp.zy * 0.37).rgb * w.x + texture(rock_tex, wp.xz * 0.37).rgb * w.y + texture(rock_tex, wp.xy * 0.37).rgb * w.z;
	float bend = texture(mask, wp.xz * 0.006).g;
	float band = texture(mask, vec2(wp.y * 0.09 + bend * 0.25, 0.61)).g;
	vec3 col = COLOR.rgb * mix(0.62, 1.42, band) * mix(0.30, 1.14, a.b) * mix(1.0, mix(0.55, 1.18, c.b), near);
	col = mix(col, vec3(0.62, 0.30, 0.12) * COLOR.rgb / max(max(COLOR.r, COLOR.g), 0.02) * 0.9, smoothstep(0.72, 0.95, n.y) * 0.55); // sand on the ledges
	vec2 cut = (a.rg - 0.5) * 1.7 + (c.rg - 0.5) * 1.2 * near;
	vec3 bump = vec3(cut.x * w.z + cut.x * w.y, cut.y * (w.x + w.z), cut.x * w.x + cut.y * w.y);
	col = sunken(col);
	float hide = buried(dist);
	ALBEDO = col * (1.0 - hide);
	EMISSION = dust * hide;
	ROUGHNESS = 0.9;
	SPECULAR = 0.3;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + bump), 0.0)).xyz);
}
"""
# Bleached asphalt with sand blown over its edges. UV = m from the middle, m along the road.
const ROAD := HEAD + COMMON + VERTEX + """
void fragment() {
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(30.0, 160.0, dist);
	vec3 m = texture(mask, wp.xz * 0.15).rgb;
	vec3 fine = texture(mask, wp.xz * 0.45).rgb;
	float big = texture(mask, wp.xz * 0.011).g;
	float x = abs(UV.x);
	vec3 col = COLOR.rgb * mix(0.8, 1.25, big) * mix(0.86, 1.14, fine.b);
	col *= 1.0 - 0.16 * smoothstep(1.4, 0.4, abs(x - 2.6)); // where the tyres run
	col *= 1.0 - 0.45 * smoothstep(0.8, 1.0, m.r) * smoothstep(0.5, 0.6, big) * near; // cracks
	float worn = smoothstep(0.36, 0.52, fine.g * 0.5 + m.g * 0.5);
	float aa = fwidth(UV.x) + 0.01;
	float edge = 1.0 - smoothstep(0.07, 0.07 + aa, abs(x - 5.35));
	float mid = (1.0 - smoothstep(0.07, 0.07 + aa, x)) * step(fract(UV.y / 12.0), 0.42);
	col = mix(col, vec3(0.62, 0.59, 0.53), edge * worn * 0.85);
	col = mix(col, vec3(0.62, 0.36, 0.05), mid * worn * 0.9);
	float sand = smoothstep(4.6, 6.4, x + (m.g - 0.5) * 5.0 + (big - 0.5) * 5.0);
	sand = max(sand, smoothstep(0.60, 0.74, big * 0.75 + m.g * 0.25) * 0.75);
	sand = max(sand, streaks(wp.xz) * (0.10 + 0.75 * storm) * (1.0 - smoothstep(80.0, 350.0, dist)));
	col = mix(col, vec3(0.58, 0.27, 0.105) * mix(0.8, 1.15, m.g), sand);
	ALBEDO = shaded(col, wp.xz);
	ROUGHNESS = mix(mix(0.62, 0.85, fine.b), 0.95, sand);
	SPECULAR = mix(0.45, 0.2, sand);
	vec2 b = (texture(rock_tex, wp.xz * 1.9).rg - 0.5) * 0.10 * near;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(wn + vec3(b.x, 0.0, b.y)), 0.0)).xyz);
}
"""
# Plastered mud: patches where the plaster fell off the bricks, hairline cracks, damp below the roof spouts.
# UV: see models/desert_town.py.
const ADOBE := HEAD + COMMON + VERTEX + """
void fragment() {
	vec3 n = normalize(wn);
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(12.0, 60.0, dist);
	vec2 side = normalize(vec2(n.z, -n.x) + 0.0001);
	vec2 q = abs(n.y) > 0.6 ? wp.xz : vec2(dot(wp.xz, side), wp.y);
	vec3 big = texture(mask, q * 0.045).rgb;
	vec3 fine = texture(mask, q * 0.4).rgb;
	vec3 stone = texture(rock_tex, q * 0.33).rgb;
	float raw = 1.0 - UV.y; // wood and cloth have no plaster
	vec3 col = COLOR.rgb * mix(1.0, mix(0.80, 1.20, big.g) * mix(0.90, 1.10, fine.b), raw);
	col *= mix(1.0, 0.86 + 0.28 * texture(mask, vec2(q.x * 0.35, q.y * 0.02)).g, raw * step(abs(n.y), 0.6)); // rain has run down it
	float bare = smoothstep(0.57, 0.61, big.g * 0.72 + fine.g * 0.28) * raw * step(abs(n.y), 0.6);
	vec2 brick = vec2(q.x / 0.34 + 0.5 * floor(q.y / 0.13), q.y / 0.13);
	vec2 e = abs(fract(brick) - 0.5);
	float joint = max(smoothstep(0.40, 0.48, e.x), smoothstep(0.32, 0.46, e.y)) * near;
	float light = max(COLOR.r, 0.05) / 0.5;
	col = mix(col, vec3(0.40, 0.205, 0.095) * min(light, 1.2) * mix(1.0, 0.55, joint), bare * 0.85);
	vec2 b = (stone.rg - 0.5) * 0.45 * raw * near;
	col *= mix(1.0, mix(0.72, 1.06, stone.b), 0.6 * raw * near);
	ALBEDO = col;
	EMISSION = (vec3(0.80, 0.36, 0.10) * mix(0.35, 1.5, fine.g) * max(UV.x, 0.0) + col * LANTERN * max(-UV.x, 0.0)) * night;
	ROUGHNESS = mix(0.7, 0.93, raw);
	SPECULAR = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + vec3(b.x * side.x, b.y, b.x * side.y)), 0.0)).xyz);
}
"""
# Stone slabs with sand in the joints. UV = (1 + distance from the middle, lantern light).
const PAVE := HEAD + COMMON + VERTEX + """
void fragment() {
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(18.0, 90.0, dist);
	vec3 m = texture(mask, wp.xz * 0.15).rgb;
	float big = texture(mask, wp.xz * 0.011).g;
	float seam = texture(mask, wp.xz * 0.21).r;
	float fine = texture(mask, wp.xz * 0.9).b;
	vec3 col = COLOR.rgb * mix(0.75, 1.25, big) * mix(0.85, 1.15, m.b) * mix(0.9, 1.1, fine);
	col *= 1.0 - 0.30 * smoothstep(0.55, 0.95, seam) * near;
	col *= 1.0 - 0.14 * smoothstep(1.4, 0.4, abs(UV.x - 3.0));
	float sand = smoothstep(3.9, 5.6, UV.x + (m.g - 0.5) * 4.0 + (big - 0.5) * 4.0);
	sand = max(sand, streaks(wp.xz) * (0.06 + 0.7 * storm) * (1.0 - smoothstep(80.0, 350.0, dist)));
	col = mix(col, vec3(0.50, 0.28, 0.13) * mix(0.85, 1.1, m.g), sand * 0.9);
	ALBEDO = col;
	EMISSION = col * LANTERN * UV.y * night;
	ROUGHNESS = mix(0.68, 0.95, sand);
	SPECULAR = 0.35;
	vec2 b = (texture(rock_tex, wp.xz * 0.8).rg - 0.5) * 0.22 * near * (1.0 - sand);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(wn + vec3(b.x, 0.0, b.y)), 0.0)).xyz);
}
"""
# Cactus, scrub and palms. UV.x: a spine, UV.y: a leaf. The low sun behind them draws a bright rim round every spine.
const PLANT := HEAD + "render_mode cull_disabled;" + COMMON + """
void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	VERTEX.y += UV.y * sin(TIME * 1.7 + VERTEX.x * 1.3 + at.x) * 0.06 * (1.0 + 2.0 * storm);
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = NORMAL;
}
void fragment() {
	vec3 to_sun = (VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz;
	float behind = max(dot(-VIEW, to_sun), 0.0);
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	ALBEDO = COLOR.rgb * mix(1.0, mix(0.55, 1.45, texture(mask, wp.xz * 0.43 + wp.y * 0.31).b), step(0.01, UV.y) * (1.0 - UV.x));
	ROUGHNESS = 0.8;
	BACKLIGHT = COLOR.rgb * 0.9 * UV.y;
	vec3 glow = sun * vec3(1.0, 0.78, 0.5);
	EMISSION = mix(glow * rim * (0.05 + 0.55 * behind * behind) * (1.0 - UV.y), glow * (0.06 + 0.75 * pow(behind, 3.0)), UV.x) * smoothstep(0.02, 0.1, max(COLOR.g, UV.x));
}
"""
# One noise decides where the metal is still bright and where it has rusted, and the roughness follows it.
const METAL := HEAD + COMMON + """
uniform float wreck = 0.0;  // 1: a car body: bare paint colour instead of UV
uniform float polish = 0.0;
uniform vec3 coat : source_color = vec3(0.3);
varying vec3 op;
void vertex() {
	op = VERTEX;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = NORMAL;
}
void fragment() {
	vec3 a = texture(mask, op.xz * 0.31).rgb;
	vec3 b = texture(mask, op.zy * 0.37 + 0.3).rgb;
	float n = mix(a.g, b.g, clamp(abs(wn.x) * 1.4, 0.0, 1.0));
	float bits = texture(mask, op.zy * 1.9 + op.xx).g;
	float shine = mix(UV.x, polish, wreck);
	float rust = smoothstep(0.44, 0.52, n * 0.75 + bits * 0.25 + 0.42 - shine * 0.62);
	vec3 brown = mix(vec3(0.085, 0.026, 0.012), vec3(0.36, 0.115, 0.03), smoothstep(0.3, 0.7, bits));
	float paint = wreck * (1.0 - step(0.5, polish)) * (1.0 - smoothstep(0.46, 0.50, n * 0.7 + bits * 0.3 + (1.0 - clamp(op.y, 0.0, 1.2)) * 0.10));
	vec3 ao = mix(COLOR.rgb / max(max(COLOR.r, max(COLOR.g, COLOR.b)), 0.001), vec3(1.0), 1.0) * mix(clamp(max(COLOR.r, COLOR.g) * 2.5, 0.25, 1.0), 1.0, wreck);
	ALBEDO = mix(mix(vec3(0.62, 0.61, 0.60), brown, rust), coat, paint) * min(ao, vec3(1.0));
	METALLIC = (1.0 - rust) * (1.0 - paint);
	ROUGHNESS = mix(mix(0.10, 0.93, rust), 0.55, paint);
	vec2 pit = (texture(rock_tex, op.zy * 0.9).rg - 0.5) * 0.7 * rust;
	NORMAL = normalize(NORMAL + vec3(pit, 0.0));
	float hot = UV.y * (1.0 - wreck);
	EMISSION = mix(vec3(1.6, 0.10, 0.01), vec3(5.0, 1.7, 0.35), smoothstep(0.4, 1.0, hot)) * hot * (0.9 + 0.1 * sin(TIME * 9.0));
}
"""
# Cloth in the wind. BACKLIGHT lets the sun shine through it.
const FLAG := HEAD + "render_mode cull_disabled;" + COMMON + """
uniform float cloth = 0.0; // 1: the shade roof, which only trembles
void vertex() {
	float t = TIME * (4.2 + 3.0 * storm) + MODEL_MATRIX[3].x;
	float k = mix(UV.x, 0.12, cloth);
	float ph = (cloth > 0.5 ? VERTEX.x * 1.3 + VERTEX.z : UV.x * 9.0 + UV.y * 1.6) - t;
	float wave = sin(ph) * 0.34 + sin(ph * 1.7 + 1.1) * 0.12;
	float turn = (cos(ph) * 0.34 + cos(ph * 1.7 + 1.1) * 0.20) * 2.5 * k;
	if (cloth > 0.5) {
		VERTEX.y += wave * k;
	} else {
		VERTEX.z += wave * k;
		VERTEX.y -= UV.x * UV.x * 0.35 * (1.0 - 0.7 * storm);
		NORMAL = normalize(vec3(-turn, 0.0, 1.0));
	}
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = NORMAL;
}
void fragment() {
	vec3 col = COLOR.rgb;
	if (cloth < 0.5) { // chequers at the free end, a sun on red at the pole
		vec2 g = floor(vec2(UV.x * 12.0, UV.y * 7.0));
		float checks = mod(g.x + g.y, 2.0);
		float disc = 1.0 - smoothstep(0.24, 0.25, length((UV - vec2(0.27, 0.5)) * vec2(1.71, 1.0)));
		col = mix(mix(vec3(0.55, 0.035, 0.015), vec3(0.85, 0.42, 0.04), disc), mix(vec3(0.02), vec3(0.75, 0.70, 0.62), checks), step(0.5, UV.x));
		col *= mix(0.75, 1.1, texture(mask, UV * 0.8).g);
	}
	ALBEDO = col;
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
	BACKLIGHT = col * 1.1;
}
"""
const WATER := HEAD + COMMON + VERTEX + """
uniform sampler2D bump : filter_linear_mipmap, repeat_enable;
void fragment() {
	vec2 a = texture(bump, wp.xz * 0.06 + TIME * vec2(0.010, 0.014)).rg;
	vec2 b = texture(bump, wp.zx * 0.11 - TIME * vec2(0.013, 0.007)).rg;
	vec2 s = (a + b - 1.0) * 0.16 * (1.0 + 2.0 * storm);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(vec3(s.x, 1.0, s.y)), 0.0)).xyz);
	float look = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = vec3(0.02, 0.14, 0.13);
	ROUGHNESS = 0.03;
	SPECULAR = 0.8;
	ALPHA = mix(0.92, 0.22, smoothstep(0.0, 0.75, look));
}
"""
# The mirror image: every point is reflected below the water, then drawn back to where the line of sight meets the
# surface. The picture is that of a planar reflection, but the depth is the water's: the shore and the car hide it.
const MIRROR := HEAD + "render_mode unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;" + COMMON + """
varying float high;
varying vec3 at;
void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	high = p.y - water_y;
	float below = max(high, 0.0) + 0.001;
	p.x += sin(TIME * 2.1 + below * 2.3) * 0.05 * min(below, 2.0);
	float up = max(eye.y - water_y, 0.05);
	at = mix(eye, vec3(p.x, water_y - below, p.z), up / (up + below));
	at.y = water_y + 0.02;
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
}
void fragment() {
	if (high < 0.0) discard;
	float up = normalize(CAMERA_POSITION_WORLD - at).y;
	ALBEDO = COLOR.rgb * (sun * 0.75 + 0.12);
	ALPHA = mix(0.80, 0.12, smoothstep(0.0, 0.7, up));
}
"""
# Banks of dust along the canyon's foot: soft sheets that turn to the camera and thin out before it reaches them.
const DUST_BANK := HEAD + "render_mode unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;" + COMMON + """
varying float seen;
void vertex() {
	vec3 mid = MODEL_MATRIX[3].xyz;
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec3 to = mid - eye;
	to.y = 0.0;
	float d = length(to);
	vec3 side = normalize(cross(to, vec3(0.0, 1.0, 0.0)));
	seen = smoothstep(22.0, 60.0, d) * (1.0 - smoothstep(240.0, 420.0, d));
	wp = mid;
	VERTEX = (VIEW_MATRIX * vec4(mid + side * VERTEX.x + vec3(0.0, VERTEX.y, 0.0), 1.0)).xyz;
}
void fragment() {
	float a = texture(mask, UV * vec2(0.45, 0.25) + vec2(TIME * 0.012 + wp.x * 0.13, wp.z * 0.17)).g;
	float soft = smoothstep(0.0, 0.35, UV.x) * smoothstep(1.0, 0.65, UV.x) * smoothstep(0.0, 0.55, UV.y) * smoothstep(1.0, 0.75, UV.y);
	ALBEDO = dust;
	ALPHA = soft * smoothstep(0.32, 0.70, a) * seen * 0.55;
}
"""
const HORIZON := HEAD + "render_mode unshaded, fog_disabled, cull_disabled;" + COMMON + VERTEX + """
uniform vec3 haze : source_color = vec3(0.8, 0.62, 0.45);
uniform float dim = 1.0;
uniform float mist = 0.0;
uniform float cut = 1e9; // z in the world: the northern road's own land stands behind it
void fragment() {
	if (wp.z > cut) discard;
	vec3 n = normalize(wn);
	float lit = 0.45 + 0.75 * max(dot(n, normalize(sun_dir)), 0.0);
	float band = texture(mask, vec2(wp.y * 0.012, 0.61)).g;
	vec3 col = COLOR.rgb * lit * mix(0.7, 1.35, band) * (0.08 + 0.92 * min(sun, vec3(1.0))); // dark at night
	float far = smoothstep(1500.0, 4200.0, length(wp - CAMERA_POSITION_WORLD));
	float h = clamp(wp.y / 330.0, 0.0, 1.0);
	ALBEDO = mix(haze * mix(vec3(1.0), vec3(0.80, 0.77, 0.72), storm), col * dim, mix(mix(0.8, 0.36, far), 0.62, h) * (1.0 - mist)); // the engine's haze is darker there: it has the sky in it
}
"""
# Grains carried past the camera in a sandstorm; as with the rain, each has its place in a box that repeats through the world.
const GRAINS := HEAD + "render_mode unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never, fog_disabled;" + COMMON + """
uniform vec3 streak;
varying float seen;
void vertex() {
	vec3 box = vec3(30.0, 9.0, 30.0);
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec3 p = mod(MODEL_MATRIX[3].xyz + vec3(TIME * 17.0, sin(TIME + MODEL_MATRIX[3].z) * 0.3, TIME * 3.0) - eye, box) - box * 0.5;
	vec3 side = normalize(cross(streak, p)) * 0.011;
	seen = smoothstep(1.5, 5.0, length(p)) * storm;
	VERTEX = (VIEW_MATRIX * vec4(eye + p + streak * VERTEX.y + side * VERTEX.x * 2.0, 1.0)).xyz;
}
void fragment() {
	ALBEDO = dust * 1.35;
	ALPHA = 0.45 * seen;
}
"""
# A tyre's track: the sand of SAND without its ripples, pressed into a groove with a bank on both sides and the marks of the
# tread. A piece of it: COLOR = the land's own colour there and how deep, INSTANCE_CUSTOM = m along the track where it begins, its length.
const TRACK := HEAD + "render_mode depth_draw_never;" + COMMON + """
varying flat vec2 run;
varying flat vec3 across;
varying flat vec3 along;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	across = normalize(MODEL_MATRIX[0].xyz);
	along = normalize(MODEL_MATRIX[2].xyz);
	run = INSTANCE_CUSTOM.xy;
}
void fragment() {
	float x = UV.x * 2.0 - 1.0;
	float out_ = abs(x);
	float in_ = 1.0 - smoothstep(0.40, 0.58, out_); // the bed of the groove
	float near = 1.0 - smoothstep(12.0, 45.0, length(wp - CAMERA_POSITION_WORLD));
	vec3 big = texture(mask, wp.xz * 0.0045).rgb;
	vec3 small = texture(mask, wp.xz * 0.11).rgb;
	vec3 fine = texture(mask, wp.xz * 0.9).rgb;
	vec3 col = COLOR.rgb * mix(0.72, 1.26, big.g) * mix(0.90, 1.08, small.g);
	col = mix(col, col * vec3(1.12, 0.92, 0.72), smoothstep(0.45, 0.7, big.g) * 0.6);
	float rise = smoothstep(0.34, 0.50, out_) * (1.0 - smoothstep(0.56, 0.68, out_)) * 1.3 - smoothstep(0.66, 0.76, out_) * (1.0 - smoothstep(0.86, 1.0, out_)) * 0.7;
	float bar = sin((run.x + UV.y * run.y) * 38.0 + out_ * 7.0) * in_ * near;
	col *= mix(1.0, 0.70 + 0.08 * bar, in_) * (1.0 + 0.10 * smoothstep(0.55, 0.7, out_)); // pressed sand is darker, and no sky reaches the bed
	ALBEDO = shaded(col, wp.xz);
	ROUGHNESS = 0.94;
	SPECULAR = 0.2;
	vec3 n = normalize(cross(along, across) - across * sign(x) * rise + along * bar * 0.35 + vec3(fine.g - 0.44, 0.0, fine.b - 0.5) * 0.5 * near);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALPHA = COLOR.a * (1.0 - smoothstep(0.72 + 0.2 * fine.g, 1.0, out_));
}
"""
# Dust off a tyre: a ball of it, brighter where the sun strikes and all through when the sun stands behind it.
const PUFF := HEAD + "render_mode unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;" + COMMON + """
varying flat float id;
varying float seen;
void vertex() {
	id = float(INSTANCE_ID);
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 mid = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz + vec3(0.0, size * 0.30, 0.0), 1.0)).xyz; // it stands on the ground: no straight cut along it
	float a = id * 2.4;
	seen = smoothstep(1.0, 2.8, -mid.z); // never a veil right before the lens
	VERTEX = mid + vec3(mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy * vec2(1.35, 1.0) * size, 0.0);
}
void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	float a = texture(mask, UV * 0.23 + vec2(id * 0.37, id * 0.11 + TIME * 0.03)).g;
	vec3 to_sun = (VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz;
	vec2 flat_ = (vec4(c.x, -c.y, 0.0, 0.0)).xy;
	float ca = cos(id * 2.4), sa = sin(id * 2.4);
	vec3 n = vec3(mat2(vec2(ca, sa), vec2(-sa, ca)) * flat_, sqrt(max(1.0 - r * r, 0.0)));
	float lit = max(dot(n, to_sun) * 0.65 + 0.35, 0.0) + 0.9 * pow(max(dot(-VIEW, to_sun), 0.0), 6.0);
	ALBEDO = COLOR.rgb * (dust * 0.42 + sun * lit * 0.85) * mix(0.75, 1.1, a) * (1.0 - 0.25 * storm);
	ALPHA = COLOR.a * (1.0 - smoothstep(0.05, 1.0, r)) * smoothstep(0.22, 0.62, a) * seen; // no edge: many of them make one cloud
}
"""
# The light of a headlamp in air full of dust.
const BEAM := HEAD + "render_mode unshaded, blend_add, cull_disabled, shadows_disabled, depth_draw_never, fog_disabled;" + COMMON + """
uniform float thick = 0.0;
varying float far;
void vertex() {
	far = 1.0 - UV.y;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float a = texture(mask, wp.xz * 0.045 + vec2(-TIME * 0.35, wp.y * 0.1)).g;
	float core = pow(abs(dot(NORMAL, VIEW)), 2.0);
	ALBEDO = vec3(1.0, 0.86, 0.62) * core * pow(1.0 - far, 2.2) * mix(0.35, 1.25, a) * thick;
}
"""
# Clouds of sand that the storm drives past the car, close to the ground; each has its place in a box, as the grains have.
const GUST := HEAD + "render_mode unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never, fog_disabled;" + COMMON + """
varying float seen;
varying flat vec2 own;
void vertex() {
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec3 box = vec3(120.0, 7.0, 120.0);
	own = MODEL_MATRIX[3].xz;
	vec3 p = mod(MODEL_MATRIX[3].xyz + vec3(TIME * 19.0, 0.0, TIME * 3.4) - eye, box) - box * 0.5;
	vec3 side = normalize(vec3(-p.z, 0.0, p.x) + vec3(0.001));
	float d = length(p.xz);
	seen = storm * smoothstep(9.0, 24.0, d) * (1.0 - smoothstep(44.0, 58.0, d));
	VERTEX = (VIEW_MATRIX * vec4(eye + p + side * VERTEX.x + vec3(0.0, VERTEX.y, 0.0), 1.0)).xyz;
}
void fragment() {
	float a = texture(mask, UV * vec2(0.33, 0.14) + own * 0.13 - vec2(TIME * 0.10, 0.0)).g;
	vec2 c = abs(UV - 0.5) * 2.0;
	ALBEDO = dust * mix(1.0, 1.5, a);
	ALPHA = (1.0 - smoothstep(0.35, 1.0, c.x)) * (1.0 - smoothstep(0.2, 1.0, c.y)) * smoothstep(0.34, 0.62, a) * seen * 0.55;
}
"""
# The storm's front, seen from far off: a sheet across the map whose billows bulge, boil upwards and catch the sun. Close by
# it thins out, because there weather.gd's haze has taken over.
const WALL := HEAD + "render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, fog_disabled;" + COMMON + """
uniform float rise = 1.0;
varying float up;
void vertex() {
	up = 1.0 - UV.y;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = textureLod(mask, vec2(wp.z * 0.0007 + TIME * 0.002, up * 0.23 - TIME * 0.004), 2.0).rgb;
	wp.x += (n.g - 0.44) * 420.0 * up + 90.0 * up * up; // its head is ahead of its foot
	wp.y = up * (230.0 + 420.0 * n.b) * rise - 25.0;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
}
float billow(vec2 at) { // heads of cloud with creases between them: the cells of the mask, out of focus
	float a = texture(mask, at * 0.00125 + vec2(TIME * 0.0015, TIME * 0.006), 3.5).r;
	float b = texture(mask, at * 0.0037 + vec2(-TIME * 0.002, TIME * 0.016), 3.0).r;
	float c = texture(mask, at * 0.0062 + vec2(TIME * 0.004, TIME * 0.03)).g;
	return 1.0 - a * 1.1 - b * 0.35 + (c - 0.44) * 0.22;
}
void fragment() {
	vec2 at = vec2(wp.z, wp.y * 1.25);
	at += (texture(mask, at * 0.0016, 2.0).gb - 0.5) * 140.0; // no straight creases
	float a = billow(at);
	float lit = clamp(0.45 + (a - billow(at + vec2(sun_dir.z, 0.8) * 34.0)) * 1.3, 0.0, 1.0);
	float dist = length(wp - CAMERA_POSITION_WORLD);
	vec3 col = vec3(0.60, 0.36, 0.18) * (dust * mix(0.42, 0.70, up) + sun * lit * mix(0.10, 0.62, up)) * mix(0.72, 1.06, clamp(a, 0.0, 1.0));
	ALBEDO = mix(col, dust, (1.0 - exp(-dist * 0.00022)) * 0.8);
	float edge = smoothstep(1.0, 0.80, up + (0.75 - a) * 0.35); // a ragged top
	ALPHA = edge * smoothstep(30.0, 170.0, dist) * smoothstep(0.0, 0.08, UV.x) * smoothstep(1.0, 0.92, UV.x) * smoothstep(0.0, 0.25, rise) * (1.0 - storm);
}
"""

# ---------------- Building ----------------
func build(main: Node) -> void:
	_main = main
	position = AT
	var l := Data.line()
	for i in l.size() / 4:
		main._trk.append(Vector2(l[4 * i] + AT.x, l[4 * i + 1] + AT.z))
		main._trk_y.append(l[4 * i + 2])
		_rail.append(l[4 * i + 3])
	_dunes.resize(N * N)
	_dunes.fill(255)
	_dunes_tex = ImageTexture.create_from_image(Image.create_from_data(N, N, false, Image.FORMAT_R8, _dunes))
	land = (load("res://assets/desert.glb") as PackedScene).instantiate()
	add_child(land)
	_materials()
	_solid = StaticBody3D.new()
	_solid.name = "Things"
	_solid.add_to_group(&"solid") # car.gd: a hard crash
	_solid.collision_layer |= Props.LOOSE # what flies about lands on it
	add_child(_solid)
	_hd.resize(N * N)
	_tint.resize(N * N)
	for mi: MeshInstance3D in land.find_children("*", "MeshInstance3D", true, false):
		Gfx.rest() # the points come back from the graphics chip
		var nm := str(mi.name)
		if nm.begins_with("Lib_"):
			_lib[nm.trim_prefix("Lib_")] = mi.mesh
			mi.free()
			continue
		_dress(mi)
		if nm.begins_with("Ground"):
			var a: Array = mi.mesh.surface_get_arrays(0)
			for i: int in a[Mesh.ARRAY_VERTEX].size():
				var v: Vector3 = a[Mesh.ARRAY_VERTEX][i]
				var k := roundi((v.z + HALF) / CELL) * N + roundi((v.x + HALF) / CELL)
				_hd[k] = v.y
				_tint[k] = a[Mesh.ARRAY_COLOR][i]
		elif nm.begins_with("TownBits"): # small things on the walls
			mi.visibility_range_end = 160.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif nm.begins_with("TownGoods"): # on the shelves of the shops
			mi.visibility_range_end = 120.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif nm.begins_with("Town"): # its walls are boxes: desert_town.gd
			pass
		elif nm.begins_with("Horizon"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mi.create_trimesh_collision()
			(mi.get_child(0) as StaticBody3D).collision_layer |= Props.LOOSE
			if not nm.begins_with("Canyon"):
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # flat on the ground
			if nm.begins_with("Canyon"):
				mi.get_child(0).add_to_group(&"rail") # reached from outside only: _rail holds the car on the road
	for far: String in ["", "Far"]:
		var neem := ArrayMesh.new()
		neem.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, Roadside.Fantasy.dyed("Tiny2" if far else "Wood2", Color(0.17, 0.30, 0.06), Vector3.ONE * 1.15))
		_lib["Neem" + far] = neem
	var before := _hd.duplicate()
	_way()
	_ground_collider()
	props = Props.new()
	add_child(props)
	props.start(main)
	_place_all(before)
	_oasis()
	_dust_banks()
	town = Town.new()
	town.name = "Town"
	add_child(town)
	town.build(self, main)
	folk = Folk.new()
	folk.name = "Folk"
	add_child(folk)
	folk.build(self, main)
	_trees()
	props.herd(_herd, folk)
	props.glow((town.get_meta(&"glow") as MultiMeshInstance3D).multimesh)

func _shaded(code: String, params := {}) -> Material:
	if not Gfx.high():
		var plain := StandardMaterial3D.new()
		plain.vertex_color_use_as_albedo = true
		plain.roughness = 0.95
		plain.cull_mode = BaseMaterial3D.CULL_DISABLED if "cull_disabled" in code else BaseMaterial3D.CULL_BACK
		if params.has("coat"):
			plain.vertex_color_use_as_albedo = false
			plain.albedo_color = params.coat.lerp(Color(0.33, 0.17, 0.09), 0.6)
		return plain
	return _own(code, params)

func _own(code: String, params := {}) -> ShaderMaterial: # also on GFX LOW
	Gfx.rest()
	var m := ShaderMaterial.new()
	m.shader = Gfx._shader("desert" + str(code.hash()), code)
	for t in ["rock", "sand"]:
		m.set_shader_parameter(t + "_tex", load("res://assets/desert_%s.png" % t))
	m.set_shader_parameter("mask", load("res://assets/desert_mask.png"))
	m.set_shader_parameter("water_y", Data.WATER)
	m.set_shader_parameter("pond", Vector4(Data.POND.position.x + AT.x, Data.POND.position.y + AT.z, Data.POND.end.x + AT.x, Data.POND.end.y + AT.z))
	m.set_shader_parameter("canyon", CANYON + Vector3(AT.x, AT.z, 0))
	m.set_shader_parameter("cliffs", Data.CLIFFS)
	m.set_shader_parameter("dunes", _dunes_tex)
	m.set_shader_parameter("dunes_at", Vector3(AT.x - HALF, AT.z - HALF, N))
	for k in params:
		m.set_shader_parameter(k, params[k])
	_lit.append(m)
	return m

func _materials() -> void:
	_mats = {Sand = _shaded(SAND), Shoulder = _shaded(SAND), Cliff = _shaded(ROCK), Rock = _shaded(ROCK), Road = _own(ROAD), Plant = _shaded(PLANT),
		Metal = _shaded(METAL), Flag = _shaded(FLAG), Cloth = _shaded(FLAG, {cloth = 1.0}), Horizon = _own(HORIZON), Adobe = _shaded(ADOBE), Pave = _own(PAVE)} # the road keeps its lines on GFX LOW
	var rubber := StandardMaterial3D.new()
	rubber.vertex_color_use_as_albedo = true
	rubber.roughness = 0.85
	_mats.Rubber = rubber
	_main._ring_mat = _mats.Horizon # weather.gd and the day cycle keep its haze up to date

func _dress(mi: MeshInstance3D) -> void:
	mi.set_surface_override_material(0, _mats[mi.mesh.surface_get_material(0).resource_name])

func _ground_collider() -> void:
	var hs := HeightMapShape3D.new()
	hs.map_width = N
	hs.map_depth = N
	hs.map_data = _hd
	var cs := CollisionShape3D.new()
	cs.shape = hs
	cs.scale = Vector3(CELL, 1, CELL)
	var body := StaticBody3D.new()
	body.collision_layer |= Props.LOOSE
	body.add_child(cs)
	add_child(body)

# The bed of the road from the north: the same sums as in tools/make_north.py, bed().
func _way() -> void:
	var o := Out.out()
	var n := o.size() / 3
	var on_way := func(z: float) -> float: # the road's height there
		var k := clampf((o[3 * n - 2] - AT.z - z) / -3.0, 0.0, n - 1.001)
		return lerpf(o[3 * (n - 1 - int(k)) + 2], o[3 * (n - 2 - int(k)) + 2], fposmod(k, 1.0))
	for r in range(ceili((WAY.y + HALF) / CELL), N):
		var road: float = on_way.call(r * CELL - HALF) - 0.35 - 0.4 * smoothstep(50.0, 10.0, r * CELL - HALF - WAY.y)
		for c in range(int((WAY.x - 130.0 + HALF) / CELL), int((WAY.x + 130.0 + HALF) / CELL) + 1):
			var h := _hd[r * N + c]
			_hd[r * N + c] = lerpf(road, h, smoothstep(15.0, 15.0 + maxf(20.0, 2.5 * absf(road + 0.35 - h)), absf(c * CELL - HALF - WAY.x)))
	var area := AABB(Vector3(WAY.x - 140.0, -100, WAY.y - 10.0), Vector3(280, 500, 700))
	for mi: MeshInstance3D in land.find_children("Ground*", "MeshInstance3D", true, false):
		if not area.intersects(mi.transform * mi.mesh.get_aabb()):
			continue
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		for i in v.size():
			var c := roundi((v[i].x + HALF) / CELL)
			var r := roundi((v[i].z + HALF) / CELL)
			if area.has_point(v[i]) and c > 0 and c < N - 1:
				v[i].y = _hd[r * N + c]
				var up := maxi(r - 1, 0)
				var down := mini(r + 1, N - 1)
				nrm[i] = Vector3(_hd[r * N + c - 1] - _hd[r * N + c + 1], 2.0 * CELL, (_hd[up * N + c] - _hd[down * N + c]) * 2.0 / (down - up)).normalized()
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = nrm
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(0, mi.mesh.surface_get_material(0))
		mi.mesh = mesh

func _place_all(before: PackedFloat32Array) -> void: # before: the ground without the road from the north
	var places := Data.props()
	var after := _hd
	var spots := {}
	for kind: String in places:
		var at: Array[Transform3D] = []
		var a: PackedFloat32Array = places[kind]
		for i in a.size() / 5:
			var p := Vector3(a[5 * i], a[5 * i + 1], a[5 * i + 2])
			if p.z > WAY.y - 10.0 and absf(p.x - WAY.x) < 130.0:
				if absf(p.x - WAY.x) < 14.0: # it would stand on the road
					continue
				p.y += ground(p + AT)
				_hd = before
				p.y -= ground(p + AT)
				_hd = after
			at.append(Transform3D(Basis(Vector3.UP, a[5 * i + 3]).scaled(Vector3.ONE * a[5 * i + 4]), p))
		spots[kind] = at
		if kind.begins_with("Wreck"):
			_wrecks(int(kind.right(1)), at)
			continue
		var k: Array = KINDS[kind]
		var lot: Array[Props.Thing] = []
		if Props.BREAK.has(kind):
			lot = props.add(kind, _lib[kind], _mats[_lib[kind].surface_get_material(0).resource_name], at)
		match kind:
			"Cactus":
				_spread(_lib.Cactus, _mats.Plant, at, 0.0, CACTUS_NEAR, k[1], lot)
				_spread(_lib.CactusFar, _mats.Plant, at, CACTUS_NEAR, k[0], k[1], lot)
			"Flag":
				_spread(_lib.Pole, _mats.Metal, at, 0.0, k[0], k[1])
				_spread(_lib.Flag, _mats.Flag, at, 0.0, k[0], k[1])
			"Tent":
				_spread(_lib.TentPoles, _mats.Metal, at, 0.0, k[0], k[1])
				_spread(_lib.Tent, _mats.Cloth, at, 0.0, k[0], k[1])
			"Scrub0", "Scrub1", "Barrel":
				_spread(_lib[kind], _mats.Plant, at, 0.0, k[0], k[1], lot)
				if Gfx.high():
					_foot(at)
			"Gate":
				_spread(_lib.Gate, _mats.Metal, at, 0.0, k[0], k[1])
				_spread(_lib.Sign, _mats.Metal, at, 0.0, k[0], k[1])
				_gate(at[0])
			"Neem", "Palm0", "Palm1":
				_spread(_lib[kind], _mats.Plant, at, 0.0, 110.0, 130.0)
				_spread(_lib[kind + "Far"], _mats.Plant, at, 110.0, k[0], 130.0)
			_:
				_spread(_lib[kind], _mats[_lib[kind].surface_get_material(0).resource_name], at, 0.0, k[0], k[1], lot)
		if not lot.is_empty(): # solid until they break: desert_props.gd
			continue
		if k[2] is Vector2:
			for t in at:
				var c := CylinderShape3D.new()
				c.radius = k[2].x * t.basis.get_scale().x
				c.height = k[2].y * t.basis.get_scale().y
				_block(c, Transform3D(Basis.IDENTITY, t.origin + Vector3.UP * c.height * 0.5))
		elif k[2] is Vector3:
			for t in at:
				var b := BoxShape3D.new()
				b.size = k[2]
				_block(b, t.translated_local(Vector3.UP * k[2].y * 0.5))
		elif k[2] is int:
			var hull: PackedVector3Array = _lib[kind].create_convex_shape(true, true).points
			for t in at:
				if t.basis.get_scale().x < 0.45: # a stone the car drives over
					continue
				var c: Shape3D
				if kind.begins_with("Butte"):
					c = ConcavePolygonShape3D.new()
					c.set_faces(Transform3D(t.basis, Vector3.ZERO) * (_lib[kind] as Mesh).get_faces())
				else:
					c = ConvexPolygonShape3D.new()
					c.points = Transform3D(t.basis, Vector3.ZERO) * hull
				_block(c, Transform3D(Basis.IDENTITY, t.origin))
	for t: Transform3D in spots.Engine:
		_hot(t * Vector3(0.62, 0.98, 0.5))

func _foot(at: Array[Transform3D]) -> void: # soft shade under the small plants
	var q := PlaneMesh.new()
	q.size = Vector2(2.4, 2.4)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = _main._soft_tex(1.6)
	m.albedo_color = Color(0.10, 0.04, 0.02, 0.6)
	q.material = m
	var lie: Array[Transform3D] = []
	for t in at:
		var p := t.origin + AT
		var up := Vector3(ground(p + Vector3.LEFT) - ground(p + Vector3.RIGHT), 2.0, ground(p + Vector3.FORWARD) - ground(p + Vector3.BACK)).normalized()
		lie.append(Transform3D(Basis(Quaternion(Vector3.UP, up)).scaled(Vector3.ONE * t.basis.get_scale().x), t.origin + up * 0.06))
	_spread(q, m, lie, 0.0, 90.0, 150.0)

func _block(shape: Shape3D, at: Transform3D) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = at
	_solid.add_child(cs)
	Gfx.rest()

# One MultiMesh per square of the map, so that what is behind the camera or far away costs nothing.
func _spread(mesh: Mesh, mat: Material, at: Array[Transform3D], from: float, to: float, square: float, lot: Array[Props.Thing] = []) -> void:
	var cells := {}
	var who := {} # square -> indices in `lot`
	for i in at.size():
		var t := at[i]
		var c := Vector2i(floori(t.origin.x / square), floori(t.origin.z / square))
		if not cells.has(c):
			cells[c] = [] as Array[Transform3D]
			who[c] = []
		cells[c].append(t)
		who[c].append(i)
	for c in cells:
		var mm := _mm(mesh, cells[c])
		mm.material_override = mat
		for i in who[c].size():
			var draw := [mm.multimesh, i, cells[c][i]]
			if not lot.is_empty():
				lot[who[c][i]].draws.append(draw)
			elif mesh == _lib.get("Goat"):
				_herd.append(draw)
		mm.visibility_range_begin = from
		mm.visibility_range_end = to
		if mesh.get_aabb().size.y < 1.0 or from > 0.0:
			mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _mm(mesh: Mesh, at: Array[Transform3D]) -> MultiMeshInstance3D: # main's, but at home in this node
	var mm: MultiMeshInstance3D = _main._mm(mesh, at, false)
	mm.reparent(self, false)
	return mm

func _gate(t: Transform3D) -> void:
	for x in [-9.6, 9.6]:
		var b := BoxShape3D.new()
		b.size = Vector3(1.2, 8, 1.2)
		_block(b, t * Transform3D(Basis.IDENTITY, Vector3(x, 4, 0)))
	for side: float in [1.0, -1.0]:
		var l := Label3D.new()
		l.text = "DUST KINGS RALLY"
		l.font = preload("res://scripts/look.gd").font()
		l.font_size = 120
		l.pixel_size = 0.0072
		l.modulate = Color(0.93, 0.80, 0.58)
		l.outline_size = 0
		l.visibility_range_end = 350.0
		l.transform = t * Transform3D(Basis(Vector3.UP, 0.0 if side > 0.0 else PI), Vector3(0, 6.8, 0.42 + side * 0.03))
		add_child(l)

# A soft light around hot metal: a quad, because full-screen glow crashed the phone's graphics chip (see main.gd).
func _hot(at: Vector3) -> void:
	for k: Array in [[1.5, Color(1.0, 0.32, 0.06, 0.55)], [0.55, Color(1.0, 0.7, 0.35, 0.7)]]:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.albedo_texture = _main._soft_tex(2.4)
		m.albedo_color = k[1]
		m.disable_fog = true
		var q := QuadMesh.new()
		q.size = Vector2.ONE * k[0]
		q.material = m
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.position = at
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 200.0
		add_child(mi)

# The game's own cars, left in the sun for forty years: rust, some chrome, flat on the sand. Baked into one mesh each.
func _wrecks(which: int, at: Array[Transform3D]) -> void:
	var car := (load("res://assets/%s.glb" % WRECKS[which]) as PackedScene).instantiate() as Node3D
	var parts := {} # look -> SurfaceTool
	for mi: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		var nm := str(mi.name)
		if "Interior" in nm or "Caliper" in nm or "Lugs_FL" in nm or "Lugs_RR" in nm or nm.begins_with("Wheel_FL") or nm.begins_with("Wheel_RR"):
			continue # two wheels are gone
		var t := Transform3D.IDENTITY
		var n: Node3D = mi
		while n != car:
			t = n.transform * t
			n = n.get_parent()
		for s in mi.mesh.get_surface_count():
			var m := str(mi.mesh.surface_get_material(s).resource_name)
			var look := "dark"
			if "Chrome" in m or "Rim" in m or "Steel" in m or "Aluminum" in m:
				look = "chrome"
			elif ("Body" in nm or "Roof" in nm or "Mirror" in nm or "Sail" in nm or "Wing" in nm or "Spoiler" in nm) and not "Arch" in m and not "Frame" in m:
				look = "body"
			if not parts.has(look):
				parts[look] = SurfaceTool.new()
				parts[look].begin(Mesh.PRIMITIVE_TRIANGLES)
			parts[look].append_from(mi.mesh, s, t)
	car.free()
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.09, 0.065, 0.05)
	dark.roughness = 0.9
	var looks := {dark = dark, chrome = _shaded(METAL, {wreck = 1.0, polish = 0.95, coat = Color(0.6, 0.6, 0.6)}), body = _shaded(METAL, {wreck = 1.0, polish = 0.0, coat = PAINTS[which]})}
	var mesh := ArrayMesh.new()
	for look in parts:
		parts[look].set_material(looks[look])
		parts[look].commit(mesh)
	for i in at.size():
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.transform = at[i] * Transform3D(Basis.from_euler(Vector3(0.03 - 0.05 * i, 0, 0.07 if which == 1 else -0.06)), Vector3(0, -0.24, 0))
		mi.visibility_range_end = 320.0
		add_child(mi)
		var b := BoxShape3D.new()
		b.size = Vector3(2.0, 1.4, 4.7)
		_block(b, mi.transform * Transform3D(Basis.IDENTITY, Vector3(0, 0.7, 0)))

func _oasis() -> void:
	var r := Data.POND
	var water := MeshInstance3D.new()
	var p := PlaneMesh.new()
	p.size = r.size
	water.mesh = p
	water.position = Vector3(r.get_center().x, Data.WATER, r.get_center().y)
	Gfx._textures()
	water.material_override = _own(WATER, {bump = Gfx._bump})
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	if not Gfx.high():
		return
	var mirror := _own(MIRROR)
	mirror.render_priority = 1 # on top of the water
	var places := Data.props()
	for kind in ["Palm0", "Palm1", "Boulder0", "Boulder1", "Boulder2", "Boulder3"]:
		var near: Array[Transform3D] = []
		var a: PackedFloat32Array = places[kind]
		for i in a.size() / 5:
			if r.grow(25.0).has_point(Vector2(a[5 * i], a[5 * i + 2])):
				near.append(Transform3D(Basis(Vector3.UP, a[5 * i + 3]).scaled(Vector3.ONE * a[5 * i + 4]), Vector3(a[5 * i], a[5 * i + 1], a[5 * i + 2])))
		if near.is_empty():
			continue
		var mm := _mm(_lib[kind], near)
		mm.material_override = mirror
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mm.custom_aabb = AABB(Vector3(r.position.x, Data.WATER - 1.0, r.position.y), Vector3(r.size.x, 2.0, r.size.y))
		mm.visibility_range_end = 350.0

# Groups of flat acacias and of dead trees beside the ring road, where nothing else is. They are not solid.
func _trees() -> void:
	var trees := Roadside.new()
	trees.name = "Trees"
	trees.position = -AT # it counts in the world
	add_child(trees)
	var mid := Vector2(AT.x, AT.z)
	trees.begin(self, 71, mid - Vector2.ONE * HALF, Vector2i(N, N), CELL)
	var way := Route.new() # the road from the north
	way._main = _main
	trees.add_child(way)
	for z in range(int(HALF) - 20, int(WAY.y) + 40, -10):
		way.add(Vector3(mid.x + WAY.x, 0, mid.y + z), Vector2(-1, 0), [Route.RAIL, Route.RAIL] as Array[float])
	for i in _main._trk.size():
		trees._block(_main._trk[i], 60.0 if _rail[i] > 0.0 else 14.0) # the canyon
	var places := Data.props()
	for kind: String in places:
		var a: PackedFloat32Array = places[kind]
		var size: Vector3 = (_lib[kind] as Mesh).get_aabb().size if _lib.has(kind) else Vector3.ONE * 12.0
		for i in a.size() / 5:
			trees._block(mid + Vector2(a[5 * i], a[5 * i + 2]), maxf(size.x, size.z) * 0.5 * a[5 * i + 4] + 4.0)
	for street: Array in Data.streets():
		for i in street[1].size() / 3:
			trees._block(mid + Vector2(street[1][3 * i], street[1][3 * i + 2]), 32.0)
	for walk: PackedFloat32Array in Data.walks():
		for i in walk.size() / 3:
			trees._block(mid + Vector2(walk[3 * i], walk[3 * i + 2]), 8.0)
	for r: Rect2 in [Data.POND.grow(30.0), SALT, Rect2(WAY.x - 16.0, WAY.y, 32.0, HALF - WAY.y)]:
		trees._block_box(Rect2(r.position + mid, r.size))
	trees._groves(6, _main._trk.size() - 6, 42.0, 3, 22.0, 70.0, Vector2(2.4, 1.05), Roadside.THIN)
	trees._groves(6, _main._trk.size() - 6, 75.0, 2, 20.0, 60.0, Vector2(1.5, 1.2), [Color.WHITE] as Array[Color], true)
	trees.land = way
	trees._groves(0, way.at.size(), 11.0, 3, 17.0, 27.0, Vector2(2.4, 1.05), Roadside.THIN)
	trees._groves(0, way.at.size(), 20.0, 2, 17.0, 27.0, Vector2(1.5, 1.2), [Color.WHITE] as Array[Color], true)

func point(i: int, off: float, up := 0.0) -> Vector3: # in the world, off m to the left of the ring road's middle; for roadside.gd
	return _main_point(i, off) + AT + Vector3.UP * up

func _left(i: int) -> Vector2:
	var f: Vector2 = _main._tangent(i)
	return Vector2(f.y, -f.x)

func _dust_banks() -> void:
	var at: Array[Transform3D] = []
	for i in range(0, _rail.size(), 9):
		if _rail[i] > 0.0 and _rail[i] < 11.5:
			var side := 9.5 if i % 2 else -9.5
			at.append(Transform3D(Basis.IDENTITY, _main_point(i, side)))
	var q := QuadMesh.new()
	q.size = Vector2(46, 15)
	q.center_offset = Vector3(0, 6.0, 0)
	var mm := _mm(q, at)
	mm.material_override = _own(DUST_BANK)
	mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm.visible = Gfx.high()

func _main_point(i: int, off: float) -> Vector3:
	var f: Vector2 = _main._tangent(i)
	return Vector3(_main._trk[i].x + f.y * off, _main._trk_y[i], _main._trk[i].y - f.x * off) - AT

# ---------------- Light ----------------
func dress() -> void: # after the sky, the car and its dust are there
	if Gfx.high():
		_dress_high()
	else:
		for w in _main.car.rear_wheels:
			var p: CPUParticles3D = _main._puffs(32, 0.7, 0.75, 3.4, 0.2)
			p.reparent(self, false)
			p.color = Color(0.58, 0.27, 0.11)
			p.spread = 13.0
			p.emission_sphere_radius = 0.14
			p.gravity = Vector3(0, -5.0, 0)
			_plumes.append(p)
	var q := QuadMesh.new()
	var grains := _own(GRAINS)
	q.material = grains
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var at: Array[Transform3D] = []
	for i in 500:
		at.append(Transform3D(Basis.IDENTITY, Vector3(rng.randf() * 30.0, rng.randf() * 9.0, rng.randf() * 30.0)))
	var mm := _mm(q, at)
	mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0) # the shader moves it to the camera
	mm.visible = false
	set_meta(&"grains", mm)
	q = QuadMesh.new()
	q.size = Vector2(34, 11)
	q.material = _own(GUST)
	at.clear()
	for i in 16 if Gfx.high() else 6:
		at.append(Transform3D(Basis.IDENTITY, Vector3(rng.randf() * 120.0, rng.randf() * 7.0, rng.randf() * 120.0)))
	_gusts = _mm(q, at)
	_gusts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_gusts.custom_aabb = mm.custom_aabb
	_gusts.visible = false
	var sheet := PlaneMesh.new()
	sheet.orientation = PlaneMesh.FACE_X
	sheet.size = Vector2(7000, 1)
	sheet.subdivide_width = 90
	sheet.subdivide_depth = 7
	for i in 2:
		var w := MeshInstance3D.new()
		w.name = ["StormFront", "StormEnd"][i]
		w.mesh = sheet
		w.material_override = _own(WALL)
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		w.custom_aabb = AABB(Vector3(-600, -60, -3500), Vector3(1200, 800, 7000))
		w.visible = false
		add_child(w)
		_walls.append(w)

func _dress_high() -> void:
	var puff := _own(PUFF)
	for w: VehicleWheel3D in _main.car._hub_y:
		var rear: bool = w in _main.car.rear_wheels
		var p: CPUParticles3D = _main._puffs(56 if rear else 30, 2.4 if rear else 1.2, 1.2, 5.5 if rear else 3.6, 0.0)
		p.reparent(self, false)
		p.mesh.material = puff
		p.color = Color(1.0, 0.76, 0.52) # paler than the sand it comes from, or one would not see it
		p.color_ramp.set_color(0, Color(1, 1, 1, 0.0))
		p.color_ramp.add_point(0.025, Color(1, 1, 1, 0.85))
		p.color_ramp.add_point(0.4, Color(1, 1, 1, 0.5))
		p.spread = 16.0
		p.emission_sphere_radius = 0.16
		p.damping_min = 2.0
		p.damping_max = 4.0
		_plumes.append(p)
	var piece := PlaneMesh.new()
	piece.size = Vector2.ONE
	piece.material = _own(TRACK)
	tracks = MultiMesh.new()
	tracks.transform_format = MultiMesh.TRANSFORM_3D
	tracks.use_colors = true
	tracks.use_custom_data = true
	tracks.mesh = piece
	tracks.instance_count = TRACKS
	tracks.visible_instance_count = 0
	var mm := MultiMeshInstance3D.new()
	mm.name = "Tracks"
	mm.multimesh = tracks
	mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm.custom_aabb = AABB(Vector3(-HALF, -60, -HALF), Vector3(2.0 * HALF, 400, 2.0 * HALF))
	add_child(mm)

func _exit_tree() -> void: # they hang on the car, which drives on
	for b in _beams:
		if is_instance_valid(b):
			b.queue_free()
	_beams.clear()

func _light_beams() -> void: # weather.gd's halos carry them, so they go on and off with the lamps
	if _beams.is_empty():
		var cone := CylinderMesh.new()
		cone.top_radius = 2.6
		cone.bottom_radius = 0.10
		cone.height = 22.0
		cone.radial_segments = 20
		cone.rings = 1
		cone.cap_top = false
		cone.cap_bottom = false
		cone.material = _own(BEAM)
		for h: Node3D in _main.weather._halos:
			var b := MeshInstance3D.new()
			b.mesh = cone
			b.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5 + 0.03), Vector3(0, -0.3, 11.0))
			b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			h.add_child(b)
			_beams.append(b)
	for b in _beams:
		b.visible = _main.desert == self
		b.mesh.material.set_shader_parameter("thick", maxf(0.35 * _main.night, 1.1 * _storm))

# The dunes' own shade, over the whole land: from the sun's side to the other, a row at a time, each point lies as deep in
# the shade as the one before it on the sun's side, less what the light comes down on the way.
func _shade() -> void:
	var sun: Vector3 = _main._sun.global_basis.z
	if _row < 0:
		var low: bool = sun.y < 0.55 and _main.night < 0.9
		if not low and _shade_sun == Vector3.ZERO or low and sun.dot(_shade_sun) > 0.9998: # 1.1 degrees: 5 s
			return
		if not low:
			_shade_sun = Vector3.ZERO
			_dunes.fill(255)
			_dunes_tex.update(Image.create_from_data(N, N, false, Image.FORMAT_R8, _dunes))
			return
		_shade_sun = sun
		_row = 0
		_tops.resize(N)
		_tops.fill(-1e6)
	sun = _shade_sun
	var along_x := absf(sun.x) > absf(sun.z)
	var ahead := sun.x if along_x else sun.z
	var side := (sun.z if along_x else sun.x) / absf(ahead) # points to the side for one row towards the sun
	var drop := CELL * sun.y / absf(ahead)
	for r in range(_row, mini(_row + 2, N)):
		var row := r if ahead < 0.0 else N - 1 - r
		var now := PackedFloat32Array()
		now.resize(N)
		for c in N:
			var from := clampf(c + side, 0.0, N - 1.001)
			var i := int(from)
			var k := c * N + row if along_x else row * N + c
			var h := _hd[k]
			var top := lerpf(_tops[i], _tops[i + 1], from - i) - drop
			_dunes[k] = 255 - int(clampf((top - h) * 102.0, 0.0, 255.0)) # 2.5 m deep in it: dark
			now[c] = maxf(top, h)
		_tops = now
	_row += 2
	if _row >= N:
		_row = -1
		_dunes_tex.update(Image.create_from_data(N, N, false, Image.FORMAT_R8, _dunes))

# Every wheel on the sand leaves its track, until 300 m further on or until the storm has filled it.
func _press() -> void:
	for w: VehicleWheel3D in _main.car._hub_y:
		if not w.is_in_contact() or not _main._on_dirt(w):
			_last.erase(w)
			continue
		var at := w.get_contact_point() - AT
		if not _last.has(w) or at.distance_squared_to(_last[w][0]) > 9.0: # it was put somewhere else
			_last[w] = [at, 0.0]
			continue
		var d: Vector3 = at - _last[w][0]
		var long := d.length()
		if long < 0.5:
			continue
		var n := w.get_contact_normal()
		var x := n.cross(d / long).normalized()
		var k := _pressed % TRACKS
		var wide := 0.30 if _main.car.spec.style == "BIKE" else 0.62
		tracks.set_instance_transform(k, Transform3D(Basis(x * wide, n, d * 1.04), at - d * 0.5 + n * 0.05)) # the drawn sand is a little off the solid one
		var c := _tint[clampi(roundi((at.z + HALF) / CELL), 0, N - 1) * N + clampi(roundi((at.x + HALF) / CELL), 0, N - 1)]
		tracks.set_instance_color(k, Color(c, 0.92))
		tracks.set_instance_custom_data(k, Color(_last[w][1], long, 0, 0))
		_last[w] = [at, fmod(_last[w][1] + long, 100.0)]
		_pressed += 1
		tracks.visible_instance_count = mini(_pressed, TRACKS)
	_buried = maxi(_buried, _pressed - TRACKS)
	if _storm > 0.6:
		for i in 6:
			if _buried < _pressed - 160: # 20 m behind the car
				tracks.set_instance_color(_buried % TRACKS, Color(0, 0, 0, 0))
				_buried += 1

func _process(delta: float) -> void: # after main.gd's day cycle, before weather.gd's rain, night and storm
	if _main.weather == null:
		return
	if tracks:
		_press()
		if _main.car.rear_wheels[0].is_in_contact() and _main._on_dirt(_main.car.rear_wheels[0]):
			_main.car.rough = 1.0
	_throw_sand()
	var env: Environment = _main._env
	if _main.weather.mode == "CLEAR":
		_main.weather.dust(storm_at(_main.car.global_position))
		env.fog_light_color = (HAZE[0] as Color).lerp(HAZE[1], _main.dusk * _main.dusk).lerp(_main.weather.NIGHT.haze, _main.night)
	light(delta)
	if _main.weather._t == 1.0: # the storm comes in gusts
		var t := Time.get_ticks_msec() * 0.001
		env.fog_density = _main.weather._want.fog_density * (1.0 + 0.35 * _storm * sin(t * 0.9) * sin(t * 0.37 + 1.0))
	for p: CPUParticles3D in (_plumes if tracks == null else []) + [_main.dust, _main.impact_dust]: # unshaded: would glow at night
		p.mesh.material.albedo_color = Color.WHITE.darkened(0.85 * _night * _night)
	env.ambient_light_color = env.fog_light_color

func _front() -> float: # x of the storm's front; none of it is left on the map long before the next one rises
	return FRONT.x + FRONT.y * fposmod(_main.hour - STORM_FROM, STORM_EVERY) * _main.DAY / 24.0 * 60.0

func storm_at(p: Vector3) -> float: # how much of a passing storm is there, 0..1. Thin at the edge to the northern road, which has none
	var x := p.x - AT.x
	var f := _front()
	return smoothstep(f + 60.0, f - 90.0, x) * smoothstep(f - FRONT.z - 100.0, f - FRONT.z + 200.0, x) * smoothstep(HALF, HALF - 250.0, p.z - AT.z)

func _roll() -> void: # the storm's front and its end over the map
	var x := _front()
	var eye: float = _main.cam.global_position.x - AT.x
	for i in 2:
		var w := _walls[i]
		w.position.x = x - FRONT.z * i
		w.visible = _main.weather.mode == "CLEAR" and w.position.x > FRONT.x and w.position.x < HALF + 1500.0 and (i == 0 or eye < w.position.x + 100.0)
		if w.visible:
			w.material_override.set_shader_parameter("rise", smoothstep(0.0, 500.0, w.position.x - FRONT.x) * smoothstep(HALF + 1500.0, HALF + 500.0, w.position.x))

func light(delta: float) -> void: # of the hour and the weather; regions.gd asks for it while the car looks in from the northern road
	var env: Environment = _main._env
	var light: DirectionalLight3D = _main._sun
	var clear: bool = _main.weather._look.is_empty()
	var storm: float = _main.weather._look.get("blow", 0.0)
	_roll()
	_storm = move_toward(_storm, storm, delta)
	_night = move_toward(_night, maxf(0.45 * storm, _main.night), delta * 2.0)
	var grains: MultiMeshInstance3D = get_meta(&"grains")
	grains.visible = storm > 0.0
	_gusts.visible = grains.visible
	if tracks:
		_light_beams()
		_shade()
	var haze: Color = _main.weather.air.srgb_to_linear() # with the storm in it
	var glow := light.light_color.srgb_to_linear() * light.light_energy
	for m in _lit:
		m.set_shader_parameter("dust", Vector3(haze.r, haze.g, haze.b) * (0.95 if clear else 0.8))
		m.set_shader_parameter("sun", Vector3(glow.r, glow.g, glow.b))
		m.set_shader_parameter("sun_dir", light.global_transform.basis.z)
		m.set_shader_parameter("storm", _storm)
		m.set_shader_parameter("night", _night)
	if clear:
		_mats.Horizon.set_shader_parameter("haze", (SKY.horizon as Color).lerp(HAZE[1], 0.35).lerp(_main.weather.NIGHT.haze, _main.night))
	(grains.multimesh.mesh as QuadMesh).material.set_shader_parameter("streak", (Vector3(17, 0, 3) - _main.car.linear_velocity) * 0.03)

# Sand flies back from tyres that drive or slide on it, more of it the faster they go.
func _throw_sand() -> void:
	var car: VehicleBody3D = _main.car
	var v := car.linear_velocity
	var spin := absf(car.engine_force) / (car.mass * 9.8) # how hard the tyres dig
	var wheels: Array = car.rear_wheels if tracks == null else car._hub_y.keys()
	for i in _plumes.size():
		var w: VehicleWheel3D = wheels[i]
		var p := _plumes[i]
		var on: bool = w.is_in_contact() and _main._on_dirt(w)
		p.emitting = on and (v.length() > 7.0 or spin > 0.25 and v.length() > 1.0)
		if p.emitting:
			var slip := v - car.global_basis.z * v.dot(car.global_basis.z)
			p.global_position = w.get_contact_point() + Vector3.UP * 0.1
			p.direction = v * 0.35 + slip * 0.3 - car.global_basis.z * (2.0 + 14.0 * spin) + Vector3.UP * (1.8 + 0.09 * v.length())
			if tracks: # it hangs in the air, drifts with the wind, and a front wheel throws it aside
				var front: bool = w.use_as_steering
				p.direction = v * 0.62 + slip * 0.3 - car.global_basis.z * 9.0 * spin + Vector3.UP * (1.2 + 0.05 * v.length()) \
						+ (car.global_basis.x * signf(w.position.x) * (1.0 + 0.10 * v.length()) if front else Vector3.ZERO)
				p.gravity = Vector3(1.4 + 9.0 * _storm, -0.5, 0.3 + 1.5 * _storm)
				p.color.a = clampf(v.length() / 18.0 + spin * 0.5, 0.15, 1.0)
			p.initial_velocity_min = p.direction.length() * 0.7
			p.initial_velocity_max = p.direction.length() * (1.15 if tracks == null else 1.0)

func _physics_process(delta: float) -> void:
	# Off the road the car can cross to another part of the lap: main.gd looks for the road near the last place only.
	if _main.car:
		props.hop(folk, delta)
	_scan = (_scan + 1) % 12
	if _scan or _main.car == null or _main.own != self:
		return
	var q := Vector2(_main.car.global_position.x, _main.car.global_position.z)
	var best := INF
	for i in range(0, _main._trk.size(), 5):
		var d := q.distance_squared_to(_main._trk[i])
		if d < best:
			best = d
			_main._hint = i

# ---------------- Questions main.gd asks ----------------
func ground(p: Vector3) -> float: # height of the land under p, a place in the world like in all of these
	p -= AT
	var u := clampf((p.x + HALF) / CELL, 0.0, N - 1.001)
	var v := clampf((p.z + HALF) / CELL, 0.0, N - 1.001)
	var k := int(v) * N + int(u)
	var f := fposmod(u, 1.0)
	var g := fposmod(v, 1.0)
	if f + g < 1.0:
		return _hd[k] + (_hd[k + 1] - _hd[k]) * f + (_hd[k + N] - _hd[k]) * g
	return _hd[k + N + 1] + (_hd[k + N] - _hd[k + N + 1]) * (1.0 - f) + (_hd[k + 1] - _hd[k + N + 1]) * (1.0 - g)

func lost(p: Vector3) -> bool: # out of the map, or in deep water
	p -= AT
	return maxf(absf(p.x), absf(p.z)) > EDGE or (p.y < Data.WATER - 0.9 and Data.POND.has_point(Vector2(p.x, p.z)))

func guard(p: Vector3) -> Array: # car.gd: [left, m from the centreline, m to the rail]. Only the canyon has one.
	var near: Vector2 = _main._nearest(p)
	var i := int(near.x) % _rail.size()
	var j := (i + 1) % _rail.size()
	var k := fposmod(near.x, 1.0)
	var f: Vector2 = (_main._tangent(i) as Vector2).lerp(_main._tangent(j), k).normalized()
	var rail := lerpf(_rail[i], _rail[j], k) if _rail[i] > 0.0 and _rail[j] > 0.0 else 0.0
	# from outside, or up on the rock, it is not there
	var held: bool = rail > 0.0 and absf(near.y) < rail + 2.0 and p.y < _main._trk_y[i] + 8.0
	return [Vector3(f.y, 0.0, -f.x), near.y, rail if held else INF]
