extends "res://scripts/roadside.gd"
# What stands beside the northern road. Each mountain keeps what the one before had and adds its own:
#   CHEENAR PASS  pines, bushes, ferns, flowers, logs, mossy rocks, waterfalls, a footbridge, goats, stone houses with smoke
#   SHEESHA PASS  cracked boulders, a landslide, the lake, a hanging bridge, a watchtower, flags, cairns, falcons, clouds
#                 below the road, a tea stall with a lantern
#   BARFANI TOP   snow on trees, rocks and roofs, snow walls, frozen waterfalls, a shrine at the top
# The car cannot get past the rails, so nothing here is solid. Everything is drawn in pieces that are only there near by.

const Data := preload("res://scripts/north_data.gd")
const PIECE := 60 # road points per group of plants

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

var _lantern: OmniLight3D
var _wind: AudioStreamPlayer
var _bird: AudioStreamPlayer
var _bird_t := 3.0
var _herds: Array[Vector3] = []

func build(of: Node3D) -> void:
	begin(of, 12, Data.AT, Data.SIZE, Data.CELL)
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
	_trees()
	_plants()
	add_to_group(&"headlights")
	set_headlights(false)

func set_headlights(on: bool) -> void: # called by weather.gd
	_lantern.visible = on

# ---------------- Tools ----------------
func _mark() -> void:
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


# ---------------- Plants and stones ----------------
func _acacia(tall: float) -> ArrayMesh: # flat-topped, of the dry plain
	var parts := [[_pole(0.2, 0.13, 2.6 * tall, 5), _at(0, 1.2 * tall, 0, Vector3(0.1, 0, 0.12)), WOOD]]
	for k in 5:
		var a := k * TAU / 5.0
		var out := Vector3(cos(a) * 1.25, 3.0 * tall + 0.25 * (k % 2), sin(a) * 1.25)
		parts.append([_pole(0.08, 0.05, 1.9, 4), Transform3D(Basis(Quaternion(Vector3.UP, Vector3(out.x, 1.1, out.z).normalized())), Vector3(out.x * 0.5, 2.6 * tall, out.z * 0.5)), WOOD])
		parts.append([_pole(1.0, 1.25, 0.55, 7), _at(out.x, out.y, out.z, Vector3(0.08 * k - 0.16, k, 0.1)), Color(0.085, 0.092, 0.030) * (0.85 + 0.12 * k)])
	return _baked(parts)

func _trees() -> void: # fantasy trees, other ones on every mountain
	var f: Array = Data.FEET
	var dry: Array = land.DRY
	_groves(4, f[0], 90.0, 6, 26.0, 70.0, Vector2(1.8, 1.8), [GREEN1, GOLD, GREEN2] as Array[Color])
	_groves(f[0], f[1] - 90, 55.0, 5, 20.0, 60.0, Vector2(2.4, 1.8), [RED, ORANGE, RED, GOLD] as Array[Color]) # planes
	_groves(f[1], f[2] - 60, 130.0, 3, 18.0, 45.0, Vector2(1.6, 1.2), [Color.WHITE] as Array[Color], true)
	_groves(f[2], f[3] - 60, 75.0, 4, 22.0, 55.0, Vector2(1.6, 1.5), [Color.WHITE] as Array[Color], true, 0.95)
	_groves(f[3], dry[0], 70.0, 6, 24.0, 70.0, Vector2(1.8, 1.8), [GOLD, GOLD, ORANGE] as Array[Color])
	_groves(dry[0], dry[1], 95.0, 5, 24.0, 70.0, Vector2(1.8, 1.5), [DRY, GOLD, DRY] as Array[Color])
	_groves(dry[1], main._trk.size() - 60, 150.0, 3, 24.0, 80.0, Vector2(2.4, 1.05), [Color(0.24, 0.30, 0.07), Color(0.34, 0.34, 0.09)] as Array[Color]) # acacias
	_groves(dry[1], main._trk.size() - 60, 260.0, 2, 24.0, 60.0, Vector2(1.5, 1.2), [Color.WHITE] as Array[Color], true)

func _plants() -> void:
	var fine: float = 1.0 if Gfx.high() else 0.5
	var pines := [_pine(1.0, 1.0, false), _pine(1.25, 0.85, false), _pine(0.8, 1.2, false)]
	var white := [_pine(1.0, 1.0, true), _pine(1.25, 0.9, true)]
	var moss := [_stone(1, Color(0.33, 0.32, 0.29), Color(0.13, 0.20, 0.05)), _stone(2, Color(0.36, 0.34, 0.31), Color(0.16, 0.22, 0.06))]
	var bare := [_stone(3, Color(0.40, 0.33, 0.26), Color(0.44, 0.37, 0.30)), _stone(4, Color(0.33, 0.29, 0.25), Color(0.42, 0.36, 0.29)), _stone(5, Color(0.42, 0.31, 0.22), Color(0.45, 0.35, 0.26))]
	var icy := [_stone(6, Color(0.30, 0.30, 0.32), Color(0.76, 0.81, 0.88)), _stone(7, Color(0.26, 0.27, 0.29), Color(0.78, 0.83, 0.89))]
	var green := _greens()
	var bush: ArrayMesh = green.bush
	var flowers: Array[ArrayMesh] = green.flowers
	var log_: ArrayMesh = green.log
	var kinds := { # mesh -> [reach, throws a shadow]
		"tree": [640.0, true], "rock": [420.0, true], "low": [150.0, false]}
	var acacia := [_acacia(1.0), _acacia(1.35)]
	var lots_add := func(lots: Dictionary, mesh: Mesh, kind: String, at: Vector3, size: float) -> void:
		if not lots.has(mesh):
			lots[mesh] = [kind, [] as Array[Transform3D], [] as Array[Color]]
		lots[mesh][1].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * size), at - Vector3.UP * 0.25))
		lots[mesh][2].append(Color.WHITE * _rng.randf_range(0.78, 1.18))
	var ferns: ArrayMesh = green.fern
	var thorns: ArrayMesh = green.thorn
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
			_smoke(t * Vector3(2.2, 6.4, -0.8))
	# a low wall of stones round some of them
	var stones: Array[Transform3D] = []
	for t in spots:
		for k in 22:
			var q := _flat(t * Vector3(-7.0 + k * 0.65, 0, 6.6))
			if _free(q, 1) or _taken[_cell(q).y * Data.SIZE.x + _cell(q).x] == 2:
				stones.append(Transform3D(Basis.from_euler(Vector3(0, k * 1.7, 0)).scaled(Vector3(0.5, 0.42, 0.42)), _on(q, 0.15)))
	_many(_stone(11, STONE, STONE * 1.1), stones, 350.0)

func _goats() -> void:
	var kinds: Array[ArrayMesh] = [_goat(true), _goat(false)]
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
	var t := _beside(Data.PASSES[1], 60, 11.0)
	_lantern = _tea_house(t, "CLOUD TEA HOUSE")
	_block(_flat(t.origin), 9.0)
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
func _boards() -> void:
	var green := Color(0.04, 0.24, 0.13)
	for m in 3:
		_board(maxi(Data.FEET[m] + 14, 34), -1.0, "%s\n%d m" % [Data.NAMES[m], roundi(main._trk_y[Data.PASSES[m]])], green)
		_board(Data.PASSES[m] - 8, -1.0, "%s\nTOP  %d m" % [Data.NAMES[m], roundi(main._trk_y[Data.PASSES[m]])], Color(0.08, 0.15, 0.27))
	_arrows(20, main._trk.size() - 20)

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
