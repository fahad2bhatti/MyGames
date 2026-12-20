extends Node3D

# ---- World ----
const WORLD_N := 512
const V_SPACING := 3.0
const MAX_H := 240.0

# ---- Road ring (offsets are radial metres from the ring centre line) ----
const ROAD_R := 520.0
const ROAD_HALF := 11.5                    # asphalt half-width -> 23 m road (was 26: tighter, so roadside props rush past)
const CURB_W := 0.9
const SHOULDER_W := 4.0                    # gravel runoff (was 8 m)
const SH_IN := ROAD_HALF + CURB_W          # 12.4
const SH_OUT := SH_IN + SHOULDER_W         # 17.9
const RAIL_OFF := SH_OUT - 0.4             # guardrail face
const SKIRT_OUT := SH_OUT + 2.5            # embankment foot, buried in the terrain
const ROAD_CORR := 22.0                    # sunk flat terrain corridor half-width
const SINK := 1.0                          # terrain sits this far below the ring base under the corridor
const ROAD_SEG := 600
const ROAD_LIFT := 0.43                    # asphalt height above the ring base (+0.08 vs before)
const SEG_LEN := TAU * ROAD_R / ROAD_SEG   # ~5.45 m
# Braking-zone corners (start angle, end angle in rad). The ring is one long bend, so these are the "major corners":
# yellow chevrons line the outside of each, with 150/100/50 m boards before it.
const CORNERS := [Vector2(0.55, 1.0), Vector2(2.0, 2.45), Vector2(3.55, 4.0), Vector2(5.0, 5.45)]
const SPEED_SHIFTS := [0.0, 45.0, 80.0, 120.0, 160.0, 205.0, 260.0] # km/h at each gear change (also the RPM bar)
const SKID_MAX := 1200 # ribbon pieces (~0.35 m each) shared by both rear tyres

var hnoise := FastNoiseLite.new()
var dnoise := FastNoiseLite.new()
var terrain: Terrain3D
var car: VehicleBody3D
var cam := Camera3D.new()
var contact_shadow: Decal
var fps_label: Label
var dust: CPUParticles3D
var smoke: Array[CPUParticles3D] = []
var skid_mm: MultiMesh
var skid_n := 0
var _skid_last: Array[Vector3] = [Vector3.INF, Vector3.INF]
var _road_pts: PackedVector3Array

# Free-orbit inspection camera
const CAM_MODES := ["CHASE", "HIGH", "HOOD", "FREE"]
var cam_mode := 0
var free_cam := false
var speed_label: Label
var rpm_bar: Control
var map_ctl: Control
var speed_fx: ColorRect
var _rpm := 0.25
var _cam_dir := Vector3.FORWARD # smoothed chase heading: smoothing the angle (not the distance) keeps the car framed at speed
var _cam_ready := false
var _clusters: Array[Vector2] = []  # (angle, signed offset) centres of roadside tree groves
var sparks: CPUParticles3D
var spark_burst: CPUParticles3D
var impact_dust: CPUParticles3D
var gear_label: Label
var orbit_yaw := 0.0
var orbit_pitch := 0.3
var orbit_dist := 7.0
var _ui_size := Vector2(1920, 1080)

func _ready() -> void:
	# Godot's Android vsync locks to 30 when it misses the 60Hz beat; OS compositor still paces to 60, so disable it for a steady 60.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	get_viewport().scaling_3d_scale = 0.6 # render 3D at 60% res, upscale; UI stays crisp
	hnoise.seed = 7
	hnoise.frequency = 0.0014
	hnoise.fractal_octaves = 5
	dnoise.seed = 21
	dnoise.frequency = 0.006
	dnoise.fractal_octaves = 3

	_build_terrain3d()
	_build_road()
	_build_rails()
	_build_lamps()
	_build_signs()
	_build_props()
	_build_sky()

	car = load("res://scripts/car.gd").new()
	add_child(car)
	_place_car_at_road_start()
	_build_contact_shadow()
	_build_fx()

	cam.fov = 65.0
	cam.near = 0.1
	cam.far = 1400.0
	add_child(cam)
	terrain.clipmap_target = cam
	terrain.collision_target = car
	terrain.snap()

	_build_touch_ui()
	if "--selftest" in OS.get_cmdline_user_args():
		_selftest()

# ---------------- Terrain ----------------
func _ring_h(ang: float) -> float:
	return 36.0 + 26.0 * sin(2.0 * ang) + 11.0 * sin(3.0 * ang + 1.3)

func _terrain_height(x: float, z: float) -> float:
	var d := Vector2(x, z).length()
	var road_base := _ring_h(atan2(z, x))
	var dr: float = absf(d - ROAD_R)
	# Sunk well below the road surfaces so the 3 m terrain grid can never poke through them.
	if dr < ROAD_CORR:
		return road_base - SINK
	var n := hnoise.get_noise_2d(x, z) * 0.5 + 0.5
	n = pow(n, 1.6)
	n += (dnoise.get_noise_2d(x, z) * 0.5 + 0.5) * 0.12
	var mountain: float = clampf(n, 0.0, 1.0) * MAX_H
	var rise := smoothstep(ROAD_CORR, ROAD_CORR + 150.0, dr)
	return lerp(road_base - SINK, maxf(road_base + 6.0, mountain), rise)

func _height_color(n: float, x: float, z: float, slope: float) -> Color:
	# n = height / MAX_H, slope = rise/run. Two noise scales + slope break up the flat green hillsides.
	var v := dnoise.get_noise_2d(x * 2.3, z * 2.3) * 0.5 + 0.5          # small patches
	var big := hnoise.get_noise_2d(x * 3.0 + 400.0, z * 3.0) * 0.5 + 0.5 # meadow-scale dry/lush zones
	if n < 0.03:
		return Color(0.50, 0.45, 0.34)
	var rock := Color(0.36, 0.34, 0.30).lerp(Color(0.48, 0.45, 0.40), v)
	var c: Color
	if n < 0.34:
		var lush := Color(0.17, 0.31, 0.12).lerp(Color(0.30, 0.45, 0.19), v)
		var dry := Color(0.40, 0.44, 0.22).lerp(Color(0.47, 0.46, 0.29), v)
		c = lush.lerp(dry, smoothstep(0.55, 0.8, big))
	elif n < 0.60:
		c = rock
	elif n < 0.74:
		c = Color(0.50, 0.49, 0.46)
	else:
		return Color(0.93, 0.94, 0.97)                                    # snow
	# steep faces show bare rock / scree; fine mottling keeps big meadows from reading as flat green
	var fine := dnoise.get_noise_2d(x * 9.0 + 90.0, z * 9.0) * 0.5 + 0.5
	return c.lerp(rock, smoothstep(0.55, 1.0, slope) * 0.85) * (0.88 + 0.24 * fine)

func _noise_tex(base: float, spread: float) -> ImageTexture:
	var img := Image.create(96, 96, false, Image.FORMAT_RGB8)
	var r := RandomNumberGenerator.new()
	for y in 96:
		for x in 96:
			var v := clampf(base + r.randf_range(-spread, spread), 0.0, 1.0)
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _build_terrain3d() -> void:
	terrain = Terrain3D.new()
	terrain.name = "Terrain3D"
	terrain.vertex_spacing = V_SPACING
	DirAccess.make_dir_recursive_absolute("user://terrain_data")
	terrain.data_directory = "user://terrain_data"
	terrain.collision_mode = Terrain3DCollision.DYNAMIC_GAME
	terrain.collision_radius = 96.0

	var mat := Terrain3DMaterial.new()
	mat.auto_shader_enabled = false  # color map already carries grass/rock/snow; skip the per-pixel slope blend
	mat.world_background = 0  # NONE: skip procedural background noise fill; fog + real region mountains hide the edge
	terrain.material = mat

	var assets := Terrain3DAssets.new()
	var grass := Terrain3DTextureAsset.new()
	grass.name = "ground"; grass.id = 0; grass.albedo_color = Color.WHITE
	grass.albedo_texture = _noise_tex(0.85, 0.06); grass.uv_scale = 0.06
	var rock := Terrain3DTextureAsset.new()
	rock.name = "slope"; rock.id = 1; rock.albedo_color = Color.WHITE
	rock.albedo_texture = _noise_tex(0.78, 0.09); rock.uv_scale = 0.1
	assets.set_texture_asset(0, grass)
	assets.set_texture_asset(1, rock)
	terrain.assets = assets
	add_child(terrain)

	var himg := Image.create(WORLD_N, WORLD_N, false, Image.FORMAT_RF)
	var cimg := Image.create(WORLD_N, WORLD_N, false, Image.FORMAT_RGBA8)
	var half := WORLD_N * V_SPACING * 0.5
	var hs := PackedFloat32Array(); hs.resize(WORLD_N * WORLD_N)
	for j in WORLD_N:
		for i in WORLD_N:
			var h := _terrain_height(i * V_SPACING - half, j * V_SPACING - half)
			hs[j * WORLD_N + i] = h
			himg.set_pixel(i, j, Color(h / MAX_H, 0, 0))
	for j in WORLD_N:
		for i in WORLD_N:
			var h: float = hs[j * WORLD_N + i]
			var dx: float = hs[j * WORLD_N + mini(i + 1, WORLD_N - 1)] - hs[j * WORLD_N + maxi(i - 1, 0)]
			var dz: float = hs[mini(j + 1, WORLD_N - 1) * WORLD_N + i] - hs[maxi(j - 1, 0) * WORLD_N + i]
			var slope := Vector2(dx, dz).length() / (2.0 * V_SPACING)
			var col := _height_color(h / MAX_H, i * V_SPACING - half, j * V_SPACING - half, slope)
			cimg.set_pixel(i, j, Color(col.r, col.g, col.b, 1.0))
	terrain.data.import_images([himg, null, cimg], Vector3(-half, 0, -half), 0.0, MAX_H)

# ---------------- Procedural surface textures ----------------
func _finish_tex(img: Image) -> ImageTexture:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# Charcoal asphalt: tileable mottling + fine grain + sparse light aggregate. Returns [albedo, normal, roughness].
func _asphalt_textures() -> Array:
	var n := 256
	var alb := Image.create(n, n, false, Image.FORMAT_RGB8)
	var bump := Image.create(n, n, false, Image.FORMAT_RGB8)
	var rgh := Image.create(n, n, false, Image.FORMAT_RGB8)
	var r := RandomNumberGenerator.new(); r.seed = 11
	for y in n:
		for x in n:
			# integer frequencies keep the mottling seamless across the tile
			var mott := 0.5 + 0.25 * sin(TAU * (2 * x + y) / n) * sin(TAU * (3 * y - x) / n) + 0.15 * sin(TAU * (5 * x + 4 * y) / n)
			var g := r.randf()
			var v := 0.24 + (mott - 0.5) * 0.05 + (g - 0.5) * 0.04
			var b := g * 0.5
			var ro := 0.88 + (mott - 0.5) * 0.08 # 0.84-0.92: matte, no plastic sun glare
			if g > 0.965:
				v += 0.12; b = 1.0; ro -= 0.06   # light aggregate, only slightly polished
			elif g < 0.06:
				v -= 0.06; b = 0.0               # pores
			alb.set_pixel(x, y, Color(v, v, v * 1.02))
			bump.set_pixel(x, y, Color(b, b, b))
			rgh.set_pixel(x, y, Color(ro, ro, ro))
	bump.bump_map_to_normal_map(2.0)
	return [_finish_tex(alb), _finish_tex(bump), _finish_tex(rgh)]

# Gravel/dirt runoff: brown base with scattered domed pebbles (drawn wrapped so the tile is seamless).
func _gravel_textures() -> Array:
	var n := 256
	var alb := Image.create(n, n, false, Image.FORMAT_RGB8)
	var bump := Image.create(n, n, false, Image.FORMAT_RGB8)
	var r := RandomNumberGenerator.new(); r.seed = 23
	for y in n:
		for x in n:
			var g := r.randf()
			alb.set_pixel(x, y, Color(0.40 + g * 0.05, 0.35 + g * 0.05, 0.28 + g * 0.04))
			bump.set_pixel(x, y, Color(0.2, 0.2, 0.2))
	for k in 900:
		var cx := r.randi_range(0, n - 1)
		var cy := r.randi_range(0, n - 1)
		var rad := r.randf_range(1.5, 4.5)
		var shade := r.randf_range(0.36, 0.62)
		var tint := Color(shade, shade * 0.95, shade * 0.88)
		var ir := int(ceil(rad))
		for dy in range(-ir, ir + 1):
			for dx in range(-ir, ir + 1):
				var d := Vector2(dx, dy).length() / rad
				if d > 1.0:
					continue
				var px := posmod(cx + dx, n)
				var py := posmod(cy + dy, n)
				var dome := sqrt(1.0 - d * d)
				alb.set_pixel(px, py, tint * (0.8 + 0.2 * dome))
				var hv := maxf(bump.get_pixel(px, py).r, 0.2 + 0.8 * dome)
				bump.set_pixel(px, py, Color(hv, hv, hv))
	bump.bump_map_to_normal_map(3.0)
	return [_finish_tex(alb), _finish_tex(bump)]

func _curb_tex() -> ImageTexture:
	# 1 m red / 1 m white blocks along the curb (v is in metres, material scales v by 0.5).
	var img := Image.create(8, 32, false, Image.FORMAT_RGB8)
	for y in 32:
		for x in 8:
			img.set_pixel(x, y, Color(0.78, 0.08, 0.06) if y < 16 else Color(0.92, 0.92, 0.9))
	return _finish_tex(img)

# White texture whose alpha falls off radially; used by the contact shadow and dust.
func _soft_tex(power: float) -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
			img.set_pixel(x, y, Color(1, 1, 1, pow(clampf(1.0 - d, 0.0, 1.0), power)))
	return _finish_tex(img)

# ---------------- Road ----------------
func _radial(t: float) -> Vector3:
	return Vector3(cos(t), 0.0, sin(t))

func _ground(t: float) -> Vector3:
	return Vector3(ROAD_R * cos(t), _ring_h(t), ROAD_R * sin(t))

# Gravel runoff height above the ring base: just below the asphalt, draining slightly outward.
func _sh_h(off_abs: float) -> float:
	return lerpf(ROAD_LIFT - 0.05, ROAD_LIFT - 0.13, clampf((off_abs - SH_IN) / SHOULDER_W, 0.0, 1.0))

# One quad of a ribbon from angle t0 to t1, radial offsets a..b at heights ha/hb.
# Each end uses its own radial so neighbouring segments share edge vertices exactly
# (a shared mid-angle radial left wedge gaps that showed the grass through the road).
func _strip(st: SurfaceTool, t0: float, t1: float, a: float, b: float, ha: float, hb: float, col: Color, v0: float) -> void:
	var r0 := _radial(t0)
	var r1 := _radial(t1)
	var g0 := _ground(t0)
	var g1 := _ground(t1)
	var v1 := v0 + SEG_LEN
	_quad4(st,
		[g0 + r0 * a + Vector3.UP * ha, g0 + r0 * b + Vector3.UP * hb, g1 + r1 * b + Vector3.UP * hb, g1 + r1 * a + Vector3.UP * ha],
		[Vector2(a, v0), Vector2(b, v0), Vector2(b, v1), Vector2(a, v1)],
		[col, col, col, col])

func _quad4(st: SurfaceTool, p: Array, uv: Array, c: Array) -> void:
	for k in [0, 1, 2, 0, 2, 3]:
		st.set_color(c[k])
		st.set_uv(uv[k])
		st.add_vertex(p[k])

func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

func _commit(st: SurfaceTool, mat: Material, tangents: bool) -> ArrayMesh:
	st.generate_normals()
	if tangents:
		st.generate_tangents()
	st.set_material(mat)
	return st.commit()

func _build_road() -> void:
	_road_pts = PackedVector3Array()
	for i in ROAD_SEG:
		var t := TAU * i / ROAD_SEG
		_road_pts.append(Vector3(ROAD_R * cos(t), _ring_h(t) + ROAD_LIFT, ROAD_R * sin(t)))

	var asp := _new_st()
	var mark := _new_st()
	var curb := _new_st()
	var shld := _new_st()
	var skirt := _new_st()
	var skid := _new_st()
	var w := Color.WHITE
	var cb := ROAD_LIFT + 0.04   # curb top
	var skirt_foot := -SINK - 0.3
	for i in ROAD_SEG:
		var t0 := TAU * i / ROAD_SEG
		var t1 := TAU * (i + 1) / ROAD_SEG
		var v0 := i * SEG_LEN
		_strip(asp, t0, t1, -ROAD_HALF, ROAD_HALF, ROAD_LIFT, ROAD_LIFT, w, v0)
		for s in [1.0, -1.0]:
			var lo: float = minf(ROAD_HALF * s, SH_IN * s)
			var hi: float = maxf(ROAD_HALF * s, SH_IN * s)
			# curb top + its two small vertical faces, so there is no slit to see through
			_strip(curb, t0, t1, lo, hi, cb, cb, w, v0)
			_strip(curb, t0, t1, ROAD_HALF * s, ROAD_HALF * s, ROAD_LIFT, cb, w, v0)
			_strip(curb, t0, t1, SH_IN * s, SH_IN * s, _sh_h(SH_IN), cb, w, v0)
			# gravel runoff, then an embankment skirt down into the sunk terrain
			if s > 0.0:
				_strip(shld, t0, t1, SH_IN, SH_OUT, _sh_h(SH_IN), _sh_h(SH_OUT), w, v0)
				_strip(skirt, t0, t1, SH_OUT, SKIRT_OUT, _sh_h(SH_OUT), skirt_foot, w, v0)
			else:
				_strip(shld, t0, t1, -SH_OUT, -SH_IN, _sh_h(SH_OUT), _sh_h(SH_IN), w, v0)
				_strip(skirt, t0, t1, -SKIRT_OUT, -SH_OUT, skirt_foot, _sh_h(SH_OUT), w, v0)
			# solid edge lines
			_strip(mark, t0, t1, minf((ROAD_HALF - 0.6) * s, (ROAD_HALF - 0.2) * s), maxf((ROAD_HALF - 0.6) * s, (ROAD_HALF - 0.2) * s), ROAD_LIFT + 0.025, ROAD_LIFT + 0.025, w, v0)
		_skid_strip(skid, i, t0, t1)
	var dashes := int(TAU * ROAD_R / 12.0) # whole number of 12 m periods so the pattern closes evenly
	for k in dashes:
		var ta := TAU * k / dashes
		_strip(mark, ta, ta + TAU / dashes / 3.0, -0.15, 0.15, ROAD_LIFT + 0.025, ROAD_LIFT + 0.025, w, 0.0)

	var at := _asphalt_textures()
	var asp_mat := StandardMaterial3D.new()
	asp_mat.albedo_texture = at[0]
	asp_mat.normal_enabled = true
	asp_mat.normal_texture = at[1]
	asp_mat.normal_scale = 0.45
	asp_mat.metallic_specular = 0.3 # dielectric F0 below default: kills the white grazing-angle band toward the sun
	asp_mat.roughness = 1.0
	asp_mat.roughness_texture = at[2]
	asp_mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE
	asp_mat.uv1_scale = Vector3(1.0 / 3.0, 1.0 / 3.0, 1.0)  # UVs are metres: one tile per 3 m
	asp_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	asp_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var gt := _gravel_textures()
	var gravel_mat := StandardMaterial3D.new()
	gravel_mat.albedo_texture = gt[0]
	gravel_mat.normal_enabled = true
	gravel_mat.normal_texture = gt[1]
	gravel_mat.roughness = 0.95
	gravel_mat.uv1_scale = Vector3(0.5, 0.5, 1.0)
	gravel_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	gravel_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var curb_mat := StandardMaterial3D.new()
	curb_mat.albedo_texture = _curb_tex()
	curb_mat.uv1_scale = Vector3(1.0, 0.5, 1.0)
	curb_mat.roughness = 0.6
	curb_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mark_mat := StandardMaterial3D.new()
	mark_mat.albedo_color = Color(0.93, 0.93, 0.9)
	mark_mat.roughness = 0.65
	mark_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var skid_mat := StandardMaterial3D.new()
	skid_mat.vertex_color_use_as_albedo = true
	skid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	skid_mat.roughness = 0.5
	skid_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	# Drivable surfaces (asphalt, curbs, runoff) share one static body.
	var ground := StaticBody3D.new()
	add_child(ground)
	for pair in [[asp, asp_mat, true], [curb, curb_mat, false], [shld, gravel_mat, true]]:
		var mesh := _commit(pair[0], pair[1], pair[2])
		var mi := MeshInstance3D.new(); mi.mesh = mesh; ground.add_child(mi)
		var cs := CollisionShape3D.new()
		var shp := mesh.create_trimesh_shape(); shp.backface_collision = true
		cs.shape = shp; ground.add_child(cs)
	for pair in [[skirt, gravel_mat, true], [mark, mark_mat, false], [skid, skid_mat, false]]:
		var mi2 := MeshInstance3D.new(); mi2.mesh = _commit(pair[0], pair[1], pair[2])
		mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi2)

# Faint rubber left on the racing line: two tyre-width strips weaving across the road, patchy alpha.
func _skid_alpha(i: int) -> float:
	return clampf(dnoise.get_noise_1d(i * 9.0) * 1.8 + 0.15, 0.0, 1.0) * 0.4

func _skid_line(t: float) -> float:
	return 5.5 * sin(3.0 * t + 0.7)

func _skid_strip(st: SurfaceTool, i: int, t0: float, t1: float) -> void:
	var a0 := _skid_alpha(i)
	var a1 := _skid_alpha(i + 1)
	if a0 < 0.02 and a1 < 0.02:
		return
	var r0 := _radial(t0); var r1 := _radial(t1)
	var g0 := _ground(t0) + Vector3.UP * (ROAD_LIFT + 0.012)
	var g1 := _ground(t1) + Vector3.UP * (ROAD_LIFT + 0.012)
	var c0 := Color(0.02, 0.02, 0.02, a0)
	var c1 := Color(0.02, 0.02, 0.02, a1)
	for tyre in [-0.8, 0.8]:
		var o0: float = _skid_line(t0) + tyre
		var o1: float = _skid_line(t1) + tyre
		_quad4(st,
			[g0 + r0 * (o0 - 0.14), g0 + r0 * (o0 + 0.14), g1 + r1 * (o1 + 0.14), g1 + r1 * (o1 - 0.14)],
			[Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO],
			[c0, c0, c1, c1])

# ---------------- Guardrails (both sides, with collision) ----------------
func _build_rails() -> void:
	var rail := _new_st()
	var col := Color(0.86, 0.88, 0.9)
	var base := _sh_h(RAIL_OFF)
	var y0 := base + 0.45
	var y1 := base + 0.85
	var body := StaticBody3D.new()
	var pm := PhysicsMaterial.new()
	pm.friction = 0.05  # slick: the car slides along the rail instead of snagging
	pm.bounce = 0.05
	body.physics_material_override = pm
	body.add_to_group(&"rail") # car.gd turns rail contacts into a clean slide
	add_child(body)
	var post_xf: Array[Transform3D] = []
	for s in [1.0, -1.0]:
		var face: float = RAIL_OFF * s
		var back: float = (RAIL_OFF + 0.12) * s
		for i in ROAD_SEG:
			var t0 := TAU * i / ROAD_SEG
			var t1 := TAU * (i + 1) / ROAD_SEG
			# box-section beam: road face, back face, top; shared end vertices keep the run gap-free
			_strip(rail, t0, t1, face, face, y0, y1, col, 0.0)
			_strip(rail, t0, t1, back, back, y0, y1, col, 0.0)
			_strip(rail, t0, t1, minf(face, back), maxf(face, back), y1, y1, col, 0.0)
		# collision: one thick box per two segments, overlapping so there are no seams to slip through
		for i in range(0, ROAD_SEG, 2):
			var ta := TAU * i / ROAD_SEG
			var tb := TAU * (i + 2) / ROAD_SEG
			var pa: Vector3 = _ground(ta) + _radial(ta) * ((RAIL_OFF + 0.3) * s)
			var pb: Vector3 = _ground(tb) + _radial(tb) * ((RAIL_OFF + 0.3) * s)
			var z := (pb - pa).normalized()
			var x := Vector3.UP.cross(z).normalized()
			var cs := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			# Invisible 6 m wall: a 1.8 m box let fast hits launch the car up and over (wheels caught its top edge).
			bx.size = Vector3(0.6, 6.0, pa.distance_to(pb) + 0.6)
			cs.shape = bx
			cs.transform = Transform3D(Basis(x, z.cross(x), z), (pa + pb) * 0.5 + Vector3.UP * (base + 2.9))
			body.add_child(cs)
			# posts sit on the runoff, inside the beam, every ~11 m
			post_xf.append(Transform3D(Basis.IDENTITY, _ground(ta) + _radial(ta) * ((RAIL_OFF + 0.06) * s) + Vector3.UP * (base + 0.45)))
	var rm := StandardMaterial3D.new()
	rm.vertex_color_use_as_albedo = true
	rm.metallic = 0.6
	rm.roughness = 0.4
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ri := MeshInstance3D.new(); ri.mesh = _commit(rail, rm, false); add_child(ri)

	var post := CylinderMesh.new()
	post.top_radius = 0.06; post.bottom_radius = 0.06; post.height = 0.9
	post.radial_segments = 6; post.rings = 0
	var pmat := StandardMaterial3D.new(); pmat.albedo_color = Color(0.62, 0.64, 0.66); pmat.metallic = 0.6; pmat.roughness = 0.45
	post.material = pmat
	_mm(post, post_xf, false)

# Street lamps behind the rail, alternating sides every ~65 m: post + arm + emissive head.
func _build_lamps() -> void:
	var lamp_off := SH_OUT - 0.15
	var base := _sh_h(lamp_off)
	var post_xf: Array[Transform3D] = []
	var arm_xf: Array[Transform3D] = []
	var head_xf: Array[Transform3D] = []
	for i in range(0, ROAD_SEG, 12):
		var t := TAU * i / ROAD_SEG
		var r := _radial(t) * (1.0 if (i / 12) % 2 == 0 else -1.0) # alternate outer / inner side
		var b := Basis(Vector3.UP.cross(r), Vector3.UP, r)  # local z points away from the road
		var g := _ground(t)
		post_xf.append(Transform3D(Basis.IDENTITY, g + r * lamp_off + Vector3.UP * (base + 3.5)))
		arm_xf.append(Transform3D(b, g + r * (lamp_off - 0.6) + Vector3.UP * (base + 7.0)))
		head_xf.append(Transform3D(b, g + r * (lamp_off - 1.2) + Vector3.UP * (base + 6.92)))
	var lpm := StandardMaterial3D.new(); lpm.albedo_color = Color(0.22, 0.22, 0.24); lpm.metallic = 0.6; lpm.roughness = 0.5
	var lp := CylinderMesh.new(); lp.top_radius = 0.08; lp.bottom_radius = 0.12; lp.height = 7.0
	lp.radial_segments = 6; lp.rings = 0; lp.material = lpm
	var arm := BoxMesh.new(); arm.size = Vector3(0.08, 0.08, 1.3); arm.material = lpm
	var head := BoxMesh.new(); head.size = Vector3(0.45, 0.14, 0.7)
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(1.0, 0.95, 0.8); hm.emission_enabled = true
	hm.emission = Color(1.0, 0.92, 0.7); hm.emission_energy_multiplier = 2.0
	head.material = hm
	_mm(lp, post_xf, false)
	_mm(arm, arm_xf, false)
	_mm(head, head_xf, false)

# Yellow/black chevrons on the outside of each corner + red-bordered 150/100/50 m boards before it.
func _chevron_tex() -> ImageTexture:
	var n := 96
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		for x in n:
			var u := x / float(n - 1)
			var d := absf(y / float(n - 1) - 0.5)
			var edge := minf(minf(u, 1.0 - u), minf(y / float(n - 1), 1.0 - y / float(n - 1))) < 0.05
			var arrow := d < 0.36 and absf(u - (0.78 - d * 1.0)) < 0.09
			img.set_pixel(x, y, Color(0.04, 0.04, 0.04) if (edge or arrow) else Color(1.0, 0.78, 0.05))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _board_tex() -> ImageTexture:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		for x in n:
			var e := minf(minf(x, n - 1 - x), minf(y, n - 1 - y)) / float(n)
			img.set_pixel(x, y, Color(0.82, 0.08, 0.08) if e < 0.07 else Color(0.97, 0.97, 0.95))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _build_signs() -> void:
	var off := SH_OUT - 0.1 # just behind the guardrail
	var base := _sh_h(off)
	var chev_xf: Array[Transform3D] = []
	var board_xf: Array[Transform3D] = []
	var post_xf: Array[Transform3D] = []
	var labels := Node3D.new(); add_child(labels)
	for c in CORNERS:
		var n := int((c.y - c.x) / (TAU / ROAD_SEG * 2.0))
		for k in n:
			var t: float = c.x + (c.y - c.x) * (k + 0.5) / n
			var r := _radial(t)
			var f := Vector3(-sin(t), 0.0, cos(t))
			var z := (-f - r * 0.6).normalized()  # faces the oncoming car; the arrow points into the bend (right-hand, toward the centre)
			var p := _ground(t) + r * off
			chev_xf.append(Transform3D(Basis(Vector3.UP.cross(z), Vector3.UP, z), p + Vector3.UP * (base + 1.9)))
			post_xf.append(Transform3D(Basis.IDENTITY, p + Vector3.UP * (base + 0.9)))
		for d in [150, 100, 50]:
			var t: float = c.x - d / ROAD_R
			var f := Vector3(-sin(t), 0.0, cos(t))
			var bs := Basis(Vector3.UP.cross(-f), Vector3.UP, -f)
			for s in [1.0, -1.0]:
				var p: Vector3 = _ground(t) + _radial(t) * (off * s)
				board_xf.append(Transform3D(bs, p + Vector3.UP * (base + 1.7)))
				post_xf.append(Transform3D(Basis.IDENTITY, p + Vector3.UP * (base + 0.9)))
				var l := Label3D.new()
				l.text = str(d)
				l.font_size = 140
				l.pixel_size = 0.0055
				l.modulate = Color(0.05, 0.05, 0.05)
				l.outline_size = 0
				l.shaded = false
				l.visibility_range_end = 260.0
				l.transform = Transform3D(bs, p + Vector3.UP * (base + 1.7) - f * 0.03)
				labels.add_child(l)
	var cq := QuadMesh.new(); cq.size = Vector2(1.5, 1.5)
	var cm := StandardMaterial3D.new()
	cm.albedo_texture = _chevron_tex(); cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.cull_mode = BaseMaterial3D.CULL_DISABLED
	cq.material = cm
	var bq := QuadMesh.new(); bq.size = Vector2(1.6, 1.15)
	var bm := StandardMaterial3D.new()
	bm.albedo_texture = _board_tex(); bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bq.material = bm
	var pm := CylinderMesh.new(); pm.top_radius = 0.05; pm.bottom_radius = 0.05; pm.height = 1.8; pm.radial_segments = 5; pm.rings = 0
	var pmat := StandardMaterial3D.new(); pmat.albedo_color = Color(0.3, 0.3, 0.32); pm.material = pmat
	_mm(cq, chev_xf, false)
	_mm(bq, board_xf, false)
	_mm(pm, post_xf, false)

func _mm(mesh: Mesh, xforms: Array[Transform3D], tint: bool, colors: Array[Color] = []) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = tint
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for k in xforms.size():
		mm.set_instance_transform(k, xforms[k])
		if tint:
			mm.set_instance_color(k, colors[k])
	var inst := MultiMeshInstance3D.new(); inst.multimesh = mm; add_child(inst)
	return inst

# ---------------- Props: instanced pines, broadleaf trees, bushes, rocks ----------------
# Bakes several low-poly primitives into one vertex-coloured mesh, so each tree type is one draw call.
func _add_part(st: SurfaceTool, m: PrimitiveMesh, xf: Transform3D, c: Color) -> void:
	var arr := m.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for k in idx:
		st.set_color(c)
		st.set_normal((xf.basis * norms[k]).normalized())
		st.add_vertex(xf * verts[k])

func _cone(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.0; c.bottom_radius = r; c.height = h
	c.radial_segments = 7; c.rings = 0
	return c

func _ball(r: float, seg: int = 7, rings: int = 4) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r; s.height = r * 2.0
	s.radial_segments = seg; s.rings = rings
	return s

func _trunk(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r * 0.7; c.bottom_radius = r; c.height = h
	c.radial_segments = 6; c.rings = 0
	return c

func _baked(parts: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		_add_part(st, p[0], Transform3D(Basis.IDENTITY, p[1]), p[2])
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	st.set_material(m)
	return st.commit()

func _pick(rng: RandomNumberGenerator, dmin: float, dmax: float, near: float, max_n: float) -> Vector3:
	for attempt in 24:
		var x: float
		var z: float
		if rng.randf() < near:
			var a := rng.randf() * TAU
			var rr := ROAD_R + rng.randf_range(dmin, dmax) * (1.0 if rng.randf() < 0.5 else -1.0)
			if rng.randf() < 0.7 and not _clusters.is_empty():
				var cl := _clusters[rng.randi() % _clusters.size()] # most roadside props grow in groves
				a = cl.x + rng.randf_range(-0.03, 0.03)
				rr = ROAD_R + clampf(absf(cl.y) + rng.randf_range(-6.0, 6.0), dmin, dmax) * signf(cl.y)
			x = rr * cos(a); z = rr * sin(a)
		else:
			x = rng.randf_range(-760, 760); z = rng.randf_range(-760, 760)
			if absf(Vector2(x, z).length() - ROAD_R) < dmin:
				continue
		var h := _terrain_height(x, z)
		if h / MAX_H > max_n:
			continue
		return Vector3(x, h, z)
	return Vector3.INF

func _build_props() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 5
	for k in 55:
		_clusters.append(Vector2(rng.randf() * TAU, rng.randf_range(21.0, 40.0) * (1.0 if rng.randf() < 0.5 else -1.0)))
	var bark := Color(0.30, 0.21, 0.13)
	var pine := _baked([
		[_trunk(0.2, 2.2), Vector3(0, 1.1, 0), bark],
		[_cone(2.1, 3.2), Vector3(0, 2.8, 0), Color(0.09, 0.22, 0.12)],
		[_cone(1.65, 2.8), Vector3(0, 4.3, 0), Color(0.10, 0.25, 0.13)],
		[_cone(1.1, 2.4), Vector3(0, 5.7, 0), Color(0.12, 0.28, 0.15)],
		[_cone(0.6, 1.6), Vector3(0, 6.9, 0), Color(0.13, 0.30, 0.16)],
	])
	var leaf := _baked([
		[_trunk(0.24, 2.8), Vector3(0, 1.4, 0), bark],
		[_ball(1.8), Vector3(0, 3.7, 0), Color(0.19, 0.35, 0.13)],
		[_ball(1.3), Vector3(1.1, 3.2, 0.4), Color(0.23, 0.40, 0.15)],
		[_ball(1.4), Vector3(-1.0, 3.3, -0.5), Color(0.21, 0.37, 0.14)],
		[_ball(1.15), Vector3(0.2, 4.7, -0.3), Color(0.25, 0.42, 0.16)],
		[_ball(1.2), Vector3(-0.3, 3.6, 1.1), Color(0.18, 0.33, 0.12)],
		[_ball(1.05), Vector3(0.9, 4.2, -1.0), Color(0.22, 0.39, 0.15)],
	])
	var bush := _baked([
		[_ball(0.75, 6, 3), Vector3(0, 0.45, 0), Color(0.17, 0.31, 0.12)],
		[_ball(0.6, 6, 3), Vector3(0.6, 0.35, 0.2), Color(0.20, 0.35, 0.14)],
		[_ball(0.55, 6, 3), Vector3(-0.5, 0.33, -0.3), Color(0.15, 0.29, 0.11)],
	])
	var rock := _baked([[_ball(0.8, 6, 3), Vector3.ZERO, Color(0.46, 0.44, 0.41)]])

	var groups := [
		# mesh, count, dmin, dmax, near-track share, max height/MAX_H, scale range, non-uniform (rocks)
		[pine, 340, 21.0, 170.0, 0.65, 0.62, Vector2(0.8, 1.5), false],
		[leaf, 290, 21.0, 140.0, 0.65, 0.40, Vector2(0.8, 1.3), false],
		[bush, 420, 19.5, 60.0, 0.85, 0.45, Vector2(0.7, 1.4), false],
		[rock, 150, 19.5, 45.0, 0.85, 0.65, Vector2(0.6, 1.6), true],
	]
	for g in groups:
		var xf: Array[Transform3D] = []
		var cols: Array[Color] = []
		for k in g[1]:
			var p := _pick(rng, g[2], g[3], g[4], g[5])
			if p == Vector3.INF:
				continue
			var s := rng.randf_range(g[6].x, g[6].y)
			var sc := Vector3(s * rng.randf_range(1.0, 1.6), s * rng.randf_range(0.5, 0.8), s * rng.randf_range(0.9, 1.3)) if g[7] else Vector3(s, s, s)
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(sc)
			var sink := 0.15 * sc.y if g[7] else 0.0
			xf.append(Transform3D(b, p - Vector3.UP * sink))
			var v := rng.randf_range(0.85, 1.12)
			cols.append(Color(v, v * rng.randf_range(0.96, 1.05), v))
		_mm(g[0], xf, true, cols)

# ---------------- Sky / atmosphere ----------------
const SKY_SHADER := """
shader_type sky;
uniform vec3 top_col : source_color = vec3(0.22, 0.42, 0.76);
uniform vec3 hor_col : source_color = vec3(0.72, 0.81, 0.90);
uniform vec3 gnd_col : source_color = vec3(0.45, 0.49, 0.50);
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform float cover = 0.5;

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	vec3 col = mix(hor_col, top_col, pow(clamp(h, 0.0, 1.0), 0.45));
	col = mix(col, gnd_col, smoothstep(0.0, -0.12, h));
	float sd = 0.0;
	if (LIGHT0_ENABLED) {
		sd = max(dot(d, LIGHT0_DIRECTION), 0.0);
		// sun disk + soft halo + wide warm glow
		col += LIGHT0_COLOR * LIGHT0_ENERGY * (pow(sd, 900.0) * 12.0 + pow(sd, 24.0) * 0.30 + pow(sd, 4.0) * 0.06);
	}
	if (h > 0.0) {
		vec2 uv = d.xz / (h + 0.12) * 0.18;
		float n = texture(clouds, uv).r * 0.7 + texture(clouds, uv * 2.3 + vec2(0.37, 0.11)).r * 0.3;
		float c = smoothstep(cover, cover + 0.22, n) * smoothstep(0.0, 0.2, h);
		vec3 ccol = vec3(0.97, 0.98, 1.0) * mix(0.82, 1.0, smoothstep(cover, cover + 0.4, n));
		ccol += LIGHT0_COLOR * pow(sd, 8.0) * 0.35;
		col = mix(col, ccol, c * 0.9);
	}
	COLOR = col;
}
"""

func _build_sky() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32, 40, 0) # a little lower, so the sun glow can show near the horizon
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.95, 0.88)
	sun.shadow_enabled = true
	sun.light_angular_distance = 1.0 # softer penumbra
	sun.shadow_blur = 1.6
	sun.directional_shadow_max_distance = 110.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL # single split, cheaper on mobile
	add_child(sun)

	# Static, tileable cloud noise sampled by the sky shader (no TIME, so the radiance map is baked once).
	var cn := FastNoiseLite.new()
	cn.seed = 3
	cn.frequency = 0.012
	cn.fractal_octaves = 4
	var cimg := cn.get_seamless_image(256, 256)
	cimg.generate_mipmaps()
	var sky_shader := Shader.new()
	sky_shader.code = SKY_SHADER
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = sky_shader
	sky_mat.set_shader_parameter("clouds", ImageTexture.create_from_image(cimg))

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky_mat
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.72, 0.81, 0.90)
	env.fog_density = 0.0016
	env.fog_sky_affect = 0.15
	env.fog_aerial_perspective = 0.6 # fog takes the sky colour behind each hill, so distant hills fade into it
	env.glow_enabled = false  # caused a Vulkan GPU fault + halved FPS on the Pixel 7a; taillights use a glow quad instead
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)

func _build_contact_shadow() -> void:
	# Projected onto the road as a Decal so it never shows edge-on as a line.
	contact_shadow = Decal.new()
	contact_shadow.texture_albedo = _soft_tex(1.4)
	contact_shadow.size = Vector3(2.7, 3.0, 5.2)
	contact_shadow.modulate = Color(0, 0, 0, 0.8)
	contact_shadow.albedo_mix = 1.0
	contact_shadow.upper_fade = 0.2
	contact_shadow.lower_fade = 0.2
	add_child(contact_shadow)

# ---------------- Tyre marks + smoke/dust ----------------
# Marks are a continuous ribbon per rear tyre: every instance is a quad stretched exactly from the previous
# contact sample to the current one, so consecutive quads share ends (one MultiMesh, one draw call).
func _build_fx() -> void:
	var quad := PlaneMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var sm := StandardMaterial3D.new()
	sm.vertex_color_use_as_albedo = true
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = sm
	skid_mm = MultiMesh.new()
	skid_mm.transform_format = MultiMesh.TRANSFORM_3D
	skid_mm.use_colors = true
	skid_mm.mesh = quad
	skid_mm.instance_count = SKID_MAX
	skid_mm.visible_instance_count = 0
	var si := MultiMeshInstance3D.new()
	si.multimesh = skid_mm
	si.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	si.custom_aabb = AABB(Vector3(-900, -100, -900), Vector3(1800, 600, 1800)) # skip AABB rebuilds as marks are added
	add_child(si)

	for i in 2:
		var p := _puffs(36, 0.9, 1.3, 3.0, 0.13) # faint, short-lived light-grey drift smoke
		p.color = Color(0.9, 0.9, 0.92)
		smoke.append(p)
	dust = _puffs(28, 1.2, 1.2, 3.0, 0.25)
	dust.color = Color(0.58, 0.47, 0.33)
	# Guardrail hit: a one-shot dust puff, plus sparks while scraping.
	impact_dust = _puffs(10, 0.8, 1.0, 3.0, 0.3)
	impact_dust.color = Color(0.72, 0.68, 0.6)
	impact_dust.one_shot = true
	impact_dust.explosiveness = 1.0
	impact_dust.initial_velocity_min = 1.5
	impact_dust.initial_velocity_max = 3.5
	impact_dust.spread = 80.0
	sparks = _spark_emitter(26)
	spark_burst = _spark_emitter(22)
	spark_burst.one_shot = true
	spark_burst.explosiveness = 1.0
	car.rail_hit.connect(func(pos: Vector3, power: float):
		if power > 3.0:
			impact_dust.global_position = pos
			impact_dust.restart()
			spark_burst.global_position = pos
			spark_burst.restart())

func _puffs(amount: int, life: float, size: float, grow_to: float, alpha: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_tex(1.8)
	# Fade out near the lens so a puff can never blot out the screen or the stopped car.
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 2.0
	m.distance_fade_max_distance = 5.0
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # no shadow smudges from smoke quads
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.4
	p.direction = Vector3.UP
	p.spread = 40.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.2
	p.gravity = Vector3(0, 0.25, 0)
	p.damping_min = 0.5
	p.damping_max = 1.0
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.2
	var grow := Curve.new()
	grow.max_value = grow_to
	grow.add_point(Vector2(0, 1.0))
	grow.add_point(Vector2(1, grow_to))
	p.scale_amount_curve = grow
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, alpha))
	ramp.set_color(1, Color(1, 1, 1, 0.0))
	p.color_ramp = ramp
	add_child(p)
	return p

func _spark_emitter(amount: int) -> CPUParticles3D:
	var p := _puffs(amount, 0.4, 0.09, 1.0, 1.0)
	p.color = Color(1.0, 0.75, 0.3)
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 8.0
	p.spread = 70.0
	p.gravity = Vector3(0, -9.0, 0)
	p.damping_min = 0.0
	p.damping_max = 0.0
	p.emission_sphere_radius = 0.05
	var m := p.mesh.material as StandardMaterial3D
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = null
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_DISABLED
	return p

func _update_fx() -> void:
	var b := car.global_transform.basis
	var v := car.linear_velocity
	var spd := v.length()
	var lat := absf(v.dot(b.x))   # sideways slide speed
	var fwd_v := v.dot(b.z)
	var hard_brake: bool = car.is_braking() and spd > 9.0
	var drift := lat > 3.0 and spd > 8.0
	var dirt_n := 0
	for i in car.rear_wheels.size():
		var w: VehicleWheel3D = car.rear_wheels[i]
		var cp := w.get_contact_point()
		var on_dirt := w.is_in_contact() and absf(_radial_off(cp)) > SH_IN
		dirt_n += int(on_dirt)
		var marking := w.is_in_contact() and not on_dirt and (drift or hard_brake)
		# Smoke only for a real slide (or a locked wheel at speed) -- not for launches or ordinary braking.
		var slide: bool = lat > 4.5 and spd > 10.0
		var locked: bool = hard_brake and spd > 18.0 and w.get_skidinfo() < 0.45
		smoke[i].emitting = marking and (slide or locked)
		if not marking:
			_skid_last[i] = Vector3.INF
			continue
		smoke[i].global_position = cp + Vector3.UP * 0.25
		if _skid_last[i] == Vector3.INF:
			_skid_last[i] = cp
			continue
		var d := cp - _skid_last[i]
		if d.length() < 0.35:
			continue
		var n := w.get_contact_normal()
		var z := d.normalized()
		var x := n.cross(z).normalized()
		var mid := (cp + _skid_last[i]) * 0.5 + n * 0.02
		var xf := Transform3D(Basis(x * 0.24, n, z * (d.length() + 0.03)), mid)
		skid_mm.set_instance_transform(skid_n % SKID_MAX, xf)
		skid_mm.set_instance_color(skid_n % SKID_MAX, Color(0.02, 0.02, 0.02, clampf(0.3 + lat / 12.0, 0.35, 0.65)))
		skid_n += 1
		skid_mm.visible_instance_count = mini(skid_n, SKID_MAX)
		_skid_last[i] = cp
	dust.emitting = dirt_n > 0 and spd > 4.0
	if dust.emitting:
		dust.global_position = car.global_transform * Vector3(0, 0.2, -1.9)
	sparks.emitting = car.rail_contact and spd > 6.0
	if sparks.emitting:
		sparks.global_position = car.rail_pos

# ---------------- Car placement ----------------
func _place_car_at_road_start() -> void:
	var p0 := _road_pts[0]
	var tangent := (_road_pts[1] - p0); tangent.y = 0.0; tangent = tangent.normalized()
	var z_axis := tangent
	var x_axis := Vector3.UP.cross(z_axis).normalized() # car's left (= outward radial here)
	var y_axis := z_axis.cross(x_axis)
	# Centre of the right-hand lane, on the asphalt, facing along the track.
	var lane := p0 - x_axis * (ROAD_HALF * 0.5)
	car.global_transform = Transform3D(Basis(x_axis, y_axis, z_axis), lane + Vector3.UP * 0.6)

# ---------------- UI ----------------
func _mk_btn(text: String, accent: Color, pos: Vector2, size_frac: Vector2, font_frac: float = 0.055) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(_ui_size.x * size_frac.x, _ui_size.y * size_frac.y)
	b.position = Vector2(_ui_size.x * pos.x, _ui_size.y * pos.y)
	b.size = b.custom_minimum_size
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		var sb := StyleBoxFlat.new()
		var down: bool = state == "pressed" or state == "hover_pressed"
		# Dark ~65% backing keeps labels readable against bright sky and dark road alike.
		sb.bg_color = Color(accent.r * 0.6, accent.g * 0.6, accent.b * 0.6, 0.92) if down else Color(0.04, 0.05, 0.07, 0.65)
		sb.set_corner_radius_all(int(_ui_size.y * 0.035))
		sb.set_border_width_all(8 if down else 3)  # thick bright ring while held, so touch state is obvious
		sb.border_color = accent.lerp(Color.WHITE, 0.6) if down else Color(accent.r, accent.g, accent.b, 0.95)
		if state == "focus":
			sb.draw_center = false
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_font_size_override("font_size", int(_ui_size.y * font_frac))
	for c in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, Color.WHITE)
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	b.add_theme_constant_override("outline_size", 6)
	b.focus_mode = Control.FOCUS_NONE
	return b

func _build_touch_ui() -> void:
	_ui_size = Vector2(DisplayServer.window_get_size())
	var ui := CanvasLayer.new(); add_child(ui)
	# Faint streaks at the screen edge that grow with speed (drawn first, so behind every button).
	speed_fx = ColorRect.new()
	speed_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	speed_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SPEED_LINES
	var smat := ShaderMaterial.new(); smat.shader = sh
	speed_fx.material = smat
	speed_fx.visible = false
	ui.add_child(speed_fx)
	fps_label = Label.new()
	fps_label.position = Vector2(_ui_size.x * 0.02, _ui_size.y * 0.03)
	fps_label.add_theme_font_size_override("font_size", int(_ui_size.y * 0.04))
	fps_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4))
	fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
	fps_label.add_theme_constant_override("outline_size", 6)
	ui.add_child(fps_label)
	var white := Color(0.4, 0.8, 1.0)
	var holds := [
		["\u25C0", "steer", 1.0, white, Vector2(0.025, 0.66), Vector2(0.11, 0.26), 0.09],
		["\u25B6", "steer", -1.0, white, Vector2(0.155, 0.66), Vector2(0.11, 0.26), 0.09],
		["GAS", "throttle", 1.0, Color(0.3, 0.9, 0.4), Vector2(0.875, 0.42), Vector2(0.10, 0.16), 0.055],
		["BRK", "brake", 1.0, Color(1.0, 0.3, 0.25), Vector2(0.875, 0.60), Vector2(0.10, 0.16), 0.055],
		["REV", "throttle", -1.0, Color(1.0, 0.75, 0.15), Vector2(0.875, 0.78), Vector2(0.10, 0.16), 0.055],
	]
	for d in holds:
		var b := _mk_btn(d[0], d[3], d[4], d[5], d[6])
		b.button_down.connect(func(): car.set(d[1] + "_override", d[2]))
		b.button_up.connect(func(): car.set(d[1] + "_override", 0.0))
		ui.add_child(b)

	# CAM cycles chase -> high chase -> hood -> free orbit (car held still while orbiting).
	var camb := _mk_btn("CHASE", Color(0.35, 0.65, 1.0), Vector2(0.885, 0.04), Vector2(0.1, 0.11), 0.045)
	camb.pressed.connect(func():
		cam_mode = (cam_mode + 1) % CAM_MODES.size()
		camb.text = CAM_MODES[cam_mode]
		free_cam = CAM_MODES[cam_mode] == "FREE"
		car.frozen = free_cam
		orbit_yaw = car.rotation.y + PI
		orbit_pitch = 0.3)
	ui.add_child(camb)

	# Compact digital speedo + gear, top-centre on a dark rounded panel.
	var panel := PanelContainer.new()
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.04, 0.05, 0.07, 0.65)
	psb.set_corner_radius_all(int(_ui_size.y * 0.03))
	psb.set_border_width_all(2)
	psb.border_color = Color(1, 1, 1, 0.25)
	psb.content_margin_left = _ui_size.y * 0.03; psb.content_margin_right = _ui_size.y * 0.03
	psb.content_margin_top = _ui_size.y * 0.005; psb.content_margin_bottom = _ui_size.y * 0.005
	panel.add_theme_stylebox_override("panel", psb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(_ui_size.y * 0.035))
	speed_label = _hud_label(0.075, HORIZONTAL_ALIGNMENT_RIGHT)
	speed_label.custom_minimum_size.x = _ui_size.y * 0.33
	gear_label = _hud_label(0.075, HORIZONTAL_ALIGNMENT_CENTER)
	gear_label.custom_minimum_size.x = _ui_size.y * 0.09
	gear_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.25))
	row.add_child(speed_label)
	row.add_child(gear_label)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", int(_ui_size.y * 0.008))
	col.add_child(row)
	rpm_bar = Control.new()
	rpm_bar.custom_minimum_size = Vector2(0, _ui_size.y * 0.02)
	rpm_bar.draw.connect(_draw_rpm)
	col.add_child(rpm_bar)
	panel.add_child(col)
	ui.add_child(panel)

	# Minimap under the FPS counter: the lap ring, corner zones (yellow) and the car.
	map_ctl = Control.new()
	map_ctl.position = Vector2(_ui_size.x * 0.02, _ui_size.y * 0.11)
	map_ctl.custom_minimum_size = Vector2.ONE * _ui_size.y * 0.27
	map_ctl.size = map_ctl.custom_minimum_size
	map_ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_ctl.draw.connect(_draw_map)
	ui.add_child(map_ctl)
	panel.position = Vector2(_ui_size.x * 0.5 - _ui_size.y * 0.3, _ui_size.y * 0.03)

const SPEED_LINES := """
shader_type canvas_item;
uniform float intensity = 0.0;
float h(float n) { return fract(sin(n * 127.1) * 43758.5); }
void fragment() {
	vec2 p = (UV - 0.5) * vec2(2.2, 1.0) * 2.0;
	float r = length(p);
	float a = atan(p.y, p.x) * 48.0 / 6.2832;
	float id = floor(a);
	float rnd = h(id);
	float line = 1.0 - smoothstep(0.0, 0.16, abs(fract(a) - 0.5));
	float flow = step(0.45, fract(rnd * 7.0 + r * 0.8 - TIME * (1.2 + rnd)));
	float edge = smoothstep(0.75, 1.5, r);
	COLOR = vec4(1.0, 1.0, 1.0, line * flow * edge * step(0.35, rnd) * intensity * 0.16);
}
"""

func _draw_rpm() -> void:
	var sz := rpm_bar.size
	rpm_bar.draw_rect(Rect2(Vector2.ZERO, sz), Color(0, 0, 0, 0.5))
	rpm_bar.draw_rect(Rect2(sz.x * 0.88, 0, sz.x * 0.12, sz.y), Color(1.0, 0.15, 0.1, 0.35)) # redline zone
	var col := Color(0.3, 0.9, 0.4).lerp(Color(1.0, 0.85, 0.2), smoothstep(0.5, 0.85, _rpm))
	if _rpm > 0.88:
		col = Color.WHITE if (_rpm > 0.94 and (Time.get_ticks_msec() / 70) % 2 == 0) else Color(1.0, 0.2, 0.15) # shift flash
	rpm_bar.draw_rect(Rect2(0, 0, sz.x * clampf(_rpm, 0.0, 1.0), sz.y), col)
	rpm_bar.draw_rect(Rect2(sz.x * 0.88 - 1.0, 0, 2.0, sz.y), Color(1.0, 0.3, 0.2))

func _draw_map() -> void:
	var s := map_ctl.size.x
	var c := Vector2(s, s) * 0.5
	var rad := s * 0.5 - 8.0
	var k := rad / (ROAD_R + 20.0)
	map_ctl.draw_circle(c, s * 0.5, Color(0.04, 0.05, 0.07, 0.55))
	map_ctl.draw_arc(c, ROAD_R * k, 0.0, TAU, 72, Color(0.8, 0.84, 0.92, 0.85), 4.0)
	for z in CORNERS: # same angle convention as the world: x = cos t, z = sin t
		map_ctl.draw_arc(c, ROAD_R * k, z.x, z.y, 12, Color(1.0, 0.8, 0.1), 6.0)
	var p := c + Vector2(car.global_position.x, car.global_position.z) * k
	var f := Vector2(car.global_transform.basis.z.x, car.global_transform.basis.z.z).normalized()
	var side := Vector2(-f.y, f.x)
	map_ctl.draw_colored_polygon(PackedVector2Array([p + f * 9.0, p - f * 6.0 + side * 6.0, p - f * 6.0 - side * 6.0]), Color(1.0, 0.25, 0.2))

func _hud_label(frac: float, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", int(_ui_size.y * frac))
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	return l

# Automatic 6-speed read-out from road speed (km/h upshift points); R when rolling backwards, N when parked.
func _gear(kmh: float, fwd_v: float) -> String:
	if fwd_v < -0.5:
		return "R"
	if kmh < 5.0 and car.throttle_override < 0.0:
		return "R"
	if kmh < 1.0 and car.throttle_override == 0.0:
		return "N"
	return str(_gear_n(kmh))

func _gear_n(kmh: float) -> int:
	var g := 1
	for k in range(1, 6):
		if kmh >= SPEED_SHIFTS[k]:
			g += 1
	return g

# Engine speed 0..1 from road speed within the current gear, with a throttle blip at standstill; redline at 0.88.
func _rpm_target(kmh: float) -> float:
	var g := _gear_n(kmh)
	var frac: float = (kmh - SPEED_SHIFTS[g - 1]) / (SPEED_SHIFTS[g] - SPEED_SHIFTS[g - 1])
	var r := lerpf(0.26 if g == 1 else 0.55, 0.98, clampf(frac, 0.0, 1.0))
	return maxf(r, 0.26 + 0.4 * absf(car.throttle_override))

# ---------------- Camera & per-frame updates ----------------
func _input(event: InputEvent) -> void:
	if not free_cam:
		return
	var rel := Vector2.ZERO
	if event is InputEventScreenDrag:
		rel = event.relative
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		rel = event.relative
	if rel != Vector2.ZERO:
		orbit_yaw -= rel.x * 0.006
		orbit_pitch = clampf(orbit_pitch - rel.y * 0.006, 0.05, 0.9) # never straight down onto the roof

func _process(delta: float) -> void:
	if fps_label:
		fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	if speed_label:
		var fwd_v := car.linear_velocity.dot(car.global_transform.basis.z)
		var kmh := absf(fwd_v) * 3.6
		speed_label.text = "%d km/h" % roundi(kmh)
		gear_label.text = _gear(kmh, fwd_v)
		_rpm = lerpf(_rpm, _rpm_target(kmh), 1.0 - exp(-9.0 * delta))
		rpm_bar.queue_redraw()
		map_ctl.queue_redraw()
		var si := smoothstep(110.0, 230.0, kmh)
		speed_fx.visible = si > 0.01
		(speed_fx.material as ShaderMaterial).set_shader_parameter("intensity", si)
	# keep the contact shadow projecting onto the road under the chassis
	if contact_shadow:
		contact_shadow.global_position = car.global_position + Vector3.UP * 0.4
		contact_shadow.global_rotation = Vector3(0, car.rotation.y, 0)
	_update_fx()

	if free_cam:
		cam.fov = lerp(cam.fov, 60.0, 1.0 - exp(-6.0 * delta))
		orbit_dist = clampf(orbit_dist - car.throttle_override * delta * 6.0, 2.5, 25.0)
		var focus := car.global_position + Vector3.UP * 0.6
		var off := Vector3(cos(orbit_pitch) * sin(orbit_yaw), sin(orbit_pitch), cos(orbit_pitch) * cos(orbit_yaw)) * orbit_dist
		cam.global_position = focus + off
		cam.look_at(focus)
		return

	var cb := car.global_transform.basis
	var flat := Vector3(cb.z.x, 0.0, cb.z.z).normalized() # heading without the car's roll/pitch, so the view stays level
	var spd := car.linear_velocity.length()
	var sp := clampf(spd / 62.0, 0.0, 1.0) # 62 m/s = 223 km/h
	cam.fov = lerp(cam.fov, 62.0 + 12.0 * sp * sp, 1.0 - exp(-4.0 * delta)) # speed kick 62 -> 74 deg
	if CAM_MODES[cam_mode] == "HOOD":
		# Bonnet cam: rigid to the car, just above the windscreen base, looking straight down the track.
		cam.global_position = car.global_transform * Vector3(0, 1.08, 0.55)
		cam.look_at(cam.global_position + cb.z * 20.0 - cb.y * 1.2, cb.y)
		return
	# Low racing chase cam / high chase cam, damped, aimed a little ahead of the car so the road stays in view.
	var high: bool = CAM_MODES[cam_mode] == "HIGH"
	# Only the heading is smoothed. Lerping the position itself trailed the car by speed/7 m (~10 m at 240 km/h),
	# which is what shrank it to a speck; now the distance is fixed with a <=12 % pullback at top speed.
	_cam_dir = flat if not _cam_ready else _cam_dir.slerp(flat, 1.0 - exp(-6.0 * delta)).normalized()
	var dist := (9.5 if high else 7.0) * (1.0 + 0.12 * sp)
	var target := car.global_position - _cam_dir * dist + Vector3.UP * (4.4 if high else 2.6)
	if not _cam_ready:
		cam.global_position = target
		_cam_ready = true
	cam.global_position = Vector3(target.x, lerpf(cam.global_position.y, target.y, 1.0 - exp(-10.0 * delta)), target.z)
	cam.look_at(car.global_position + _cam_dir * (6.0 if high else 2.0) + Vector3.UP * 0.9)

# ---------------- Headless self-check (godot --headless -- --selftest) ----------------
func _radial_off(p: Vector3) -> float:
	return Vector2(p.x, p.z).length() - ROAD_R

func _selftest() -> void:
	# 1) terrain stays under every road surface (the clipping bug)
	var rng := RandomNumberGenerator.new(); rng.seed = 99
	var worst := -INF
	for k in 3000:
		var t := rng.randf() * TAU
		var o := rng.randf_range(-SH_OUT, SH_OUT)
		var q := _ground(t) + _radial(t) * o
		var surf := ROAD_LIFT if absf(o) <= ROAD_HALF else (ROAD_LIFT + 0.04 if absf(o) <= SH_IN else _sh_h(absf(o)))
		worst = maxf(worst, terrain.data.get_height(q) - (q.y + surf))
	print("terrain_minus_surface_max=", worst)

	await get_tree().create_timer(2.0).timeout
	var p := car.global_position
	var spawn_off := _radial_off(p)
	print("spawn radial_off=", spawn_off, " (lane ", -ROAD_HALF * 0.5, ") above_asphalt=", p.y - (_ring_h(atan2(p.z, p.x)) + ROAD_LIFT))

	# 2) straight-line hard brake on asphalt -> continuous rubber ribbon (gravel gets dust instead)
	car.throttle_override = 1.0
	var launch_smoke := 0
	var launch_skids := skid_n
	for k in 210: # 3.5 s of full throttle: no smoke and no rubber while accelerating
		await get_tree().physics_frame
		launch_smoke += int(smoke[0].emitting or smoke[1].emitting)
	print("launch: smoke frames=", launch_smoke, " skid pieces=", skid_n - launch_skids, " speed km/h=", car.linear_velocity.length() * 3.6)
	car.throttle_override = 0.0
	car.brake_override = 1.0
	var brake_smoke := 0
	for k in 90:
		await get_tree().physics_frame
		brake_smoke += int(smoke[0].emitting or smoke[1].emitting)
	print("straight brake: smoke frames=", brake_smoke, "/90")
	car.brake_override = 0.0
	var brake_skids := skid_n
	print("asphalt brake skid pieces=", brake_skids, " at offset ", _radial_off(car.global_position))
	_place_car_at_road_start() # straight-line driving drifts outward on the 520 m ring; restart in lane
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO

	# 3) drive, then swerve hard into the inner guardrail
	car.throttle_override = 1.0
	await get_tree().create_timer(4.0).timeout
	car.steer_override = -1.0
	var min_off := 0.0
	for k in 300:
		await get_tree().physics_frame
		min_off = minf(min_off, _radial_off(car.global_position))
	car.steer_override = 0.0
	print("rail: deepest radial_off=", min_off, " rail face=", -RAIL_OFF, " speed=", car.linear_velocity.length())

	# 4) hard brake beside the rail -> must stay upright
	car.throttle_override = 0.0
	car.brake_override = 1.0
	await get_tree().create_timer(2.0).timeout
	var up := car.global_transform.basis.y.dot(Vector3.UP)
	print("skids=", skid_n, " upright=", up)
	# 5) reverse: gentle pull, nowhere near the old 0 -> 40 km/h in 1.5 s
	_place_car_at_road_start()
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	car.brake_override = 0.0
	car.throttle_override = -1.0
	await get_tree().create_timer(1.5).timeout
	var rev15 := absf(car.linear_velocity.dot(car.global_transform.basis.z)) * 3.6
	await get_tree().create_timer(6.0).timeout
	var revtop := absf(car.linear_velocity.dot(car.global_transform.basis.z)) * 3.6
	print("reverse km/h: 1.5 s=", rev15, " top=", revtop, " lights=", car._rev_on)
	car.throttle_override = 0.0
	var ok := worst < -0.3 and rev15 < 15.0 and revtop < 30.0 and launch_smoke == 0 and absf(spawn_off + ROAD_HALF * 0.5) < 1.5 and min_off > -(RAIL_OFF + 0.6) and brake_skids > 10 and up > 0.7
	print("PASS" if ok else "FAIL")
	get_tree().quit()
