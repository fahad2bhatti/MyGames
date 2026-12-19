extends Node3D

# ---- World ----
const WORLD_N := 512
const V_SPACING := 3.0
const MAX_H := 240.0

# ---- Road ring ----
const ROAD_R := 520.0
const ROAD_CORR := 24.0    # flattened corridor half-width (road + curb + shoulder)
const ROAD_HALF := 13.0    # asphalt half-width -> 26 m road (~2.6x the old 10 m)
const CURB_W := 0.9
const SHOULDER_W := 8.0
const ROAD_SEG := 600
const ROAD_LIFT := 0.35

var hnoise := FastNoiseLite.new()
var dnoise := FastNoiseLite.new()
var terrain: Terrain3D
var car: VehicleBody3D
var cam := Camera3D.new()
var contact_shadow: Decal
var fps_label: Label
var _road_pts: PackedVector3Array

# Free-orbit inspection camera
var free_cam := false
var orbit_yaw := 0.0
var orbit_pitch := 0.35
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
	_build_roadside()
	_build_props()
	_build_sky()

	car = load("res://scripts/car.gd").new()
	add_child(car)
	_place_car_at_road_start()
	_build_contact_shadow()

	cam.fov = 65.0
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
	var ang := atan2(z, x)
	var road_base := _ring_h(ang)
	var dr: float = abs(d - ROAD_R)
	if dr < ROAD_CORR:
		return road_base
	var n := hnoise.get_noise_2d(x, z) * 0.5 + 0.5
	n = pow(n, 1.6)
	n += (dnoise.get_noise_2d(x, z) * 0.5 + 0.5) * 0.12
	var mountain: float = clampf(n, 0.0, 1.0) * MAX_H
	var rise := smoothstep(ROAD_CORR, ROAD_CORR + 150.0, dr)
	return lerp(road_base, maxf(road_base + 6.0, mountain), rise)

func _height_color(n: float, x: float, z: float) -> Color:
	# n = height / MAX_H. Varied grass/rock/snow (break up flat green with noise).
	var v := dnoise.get_noise_2d(x * 2.3, z * 2.3) * 0.5 + 0.5
	if n < 0.03:
		return Color(0.50, 0.45, 0.34)
	if n < 0.34:
		return Color(0.20, 0.34, 0.14).lerp(Color(0.34, 0.47, 0.22), v)  # grass tones
	if n < 0.60:
		return Color(0.36, 0.34, 0.30).lerp(Color(0.46, 0.43, 0.39), v)  # rock
	if n < 0.74:
		return Color(0.50, 0.49, 0.46)
	return Color(0.93, 0.94, 0.97)                                       # snow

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
	for j in WORLD_N:
		for i in WORLD_N:
			var wx := i * V_SPACING - half
			var wz := j * V_SPACING - half
			var h := _terrain_height(wx, wz)
			himg.set_pixel(i, j, Color(h / MAX_H, 0, 0))
			var col := _height_color(h / MAX_H, wx, wz)
			cimg.set_pixel(i, j, Color(col.r, col.g, col.b, 1.0))
	terrain.data.import_images([himg, null, cimg], Vector3(-half, 0, -half), 0.0, MAX_H)

# ---------------- Road ----------------
func _radial(t: float) -> Vector3:
	return Vector3(cos(t), 0.0, sin(t))

func _ground(t: float) -> Vector3:
	return Vector3(ROAD_R * cos(t), _ring_h(t), ROAD_R * sin(t))

func _strip(st: SurfaceTool, g0: Vector3, g1: Vector3, rad: Vector3, a: float, b: float, h: float, col: Color, uvv: float) -> void:
	var pa := g0 + rad * a + Vector3.UP * h
	var pb := g0 + rad * b + Vector3.UP * h
	var pc := g1 + rad * b + Vector3.UP * h
	var pd := g1 + rad * a + Vector3.UP * h
	var quad := [[pa, Vector2(0, uvv)], [pb, Vector2(1, uvv)], [pc, Vector2(1, uvv + 0.5)],
		[pa, Vector2(0, uvv)], [pc, Vector2(1, uvv + 0.5)], [pd, Vector2(0, uvv + 0.5)]]
	for vd in quad:
		st.set_color(col)
		st.set_uv(vd[1])
		st.add_vertex(vd[0])

func _build_road() -> void:
	_road_pts = PackedVector3Array()
	for i in ROAD_SEG:
		var t := TAU * i / ROAD_SEG
		_road_pts.append(Vector3(ROAD_R * cos(t), _ring_h(t) + ROAD_LIFT, ROAD_R * sin(t)))

	var asp := SurfaceTool.new(); asp.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mark := SurfaceTool.new(); mark.begin(Mesh.PRIMITIVE_TRIANGLES)
	var curb := SurfaceTool.new(); curb.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shld := SurfaceTool.new(); shld.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in ROAD_SEG:
		var t0 := TAU * i / ROAD_SEG
		var t1 := TAU * (i + 1) / ROAD_SEG
		var g0 := _ground(t0); var g1 := _ground(t1)
		var rad := _radial((t0 + t1) * 0.5)
		var uvv := float(i)
		# asphalt
		_strip(asp, g0, g1, rad, -ROAD_HALF, ROAD_HALF, ROAD_LIFT, Color.WHITE, uvv)
		# gravel shoulders both sides
		_strip(shld, g0, g1, rad, ROAD_HALF + CURB_W, ROAD_HALF + CURB_W + SHOULDER_W, 0.02, Color(0.34, 0.30, 0.24), uvv)
		_strip(shld, g0, g1, rad, -(ROAD_HALF + CURB_W + SHOULDER_W), -(ROAD_HALF + CURB_W), 0.02, Color(0.34, 0.30, 0.24), uvv)
		# red/white curbs on both edges
		var cc := Color(0.85, 0.12, 0.1) if (i % 2 == 0) else Color(0.92, 0.92, 0.92)
		_strip(curb, g0, g1, rad, ROAD_HALF, ROAD_HALF + CURB_W, ROAD_LIFT + 0.03, cc, uvv)
		_strip(curb, g0, g1, rad, -(ROAD_HALF + CURB_W), -ROAD_HALF, ROAD_LIFT + 0.03, cc, uvv)
		# markings: edge lines + dashed centre
		_strip(mark, g0, g1, rad, ROAD_HALF - 0.6, ROAD_HALF - 0.2, ROAD_LIFT + 0.02, Color.WHITE, uvv)
		_strip(mark, g0, g1, rad, -(ROAD_HALF - 0.2), -(ROAD_HALF - 0.6), ROAD_LIFT + 0.02, Color.WHITE, uvv)
		if i % 8 < 4:
			_strip(mark, g0, g1, rad, -0.2, 0.2, ROAD_LIFT + 0.02, Color.WHITE, uvv)

	# asphalt: dark, textured, with collision
	asp.generate_normals()
	var asp_mat := StandardMaterial3D.new()
	asp_mat.albedo_color = Color(0.09, 0.09, 0.1)
	asp_mat.albedo_texture = _noise_tex(0.8, 0.14)
	asp_mat.uv1_scale = Vector3(6, 240, 1)
	asp_mat.roughness = 0.85
	asp_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	asp.set_material(asp_mat)
	var asp_mesh := asp.commit()
	var body := StaticBody3D.new()
	var mi := MeshInstance3D.new(); mi.mesh = asp_mesh; body.add_child(mi)
	var cs := CollisionShape3D.new()
	var shp := asp_mesh.create_trimesh_shape(); shp.backface_collision = true
	cs.shape = shp; body.add_child(cs); add_child(body)

	_add_vcol_mesh(mark, true)   # unshaded white markings
	_add_vcol_mesh(curb, false)  # shaded curbs
	_add_vcol_mesh(shld, false)  # shaded gravel

func _add_vcol_mesh(st: SurfaceTool, unshaded: bool) -> void:
	st.generate_normals()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		m.roughness = 0.9
	st.set_material(m)
	var inst := MeshInstance3D.new(); inst.mesh = st.commit(); add_child(inst)

func _build_roadside() -> void:
	# Metal guardrail (posts + rail) and lamp posts along the outer edge.
	var rail := SurfaceTool.new(); rail.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rail_r := ROAD_HALF + CURB_W + SHOULDER_W
	for i in ROAD_SEG:
		var t0 := TAU * i / ROAD_SEG
		var t1 := TAU * (i + 1) / ROAD_SEG
		var g0 := _ground(t0); var g1 := _ground(t1)
		var rad := _radial((t0 + t1) * 0.5)
		var b0 := g0 + rad * rail_r; var b1 := g1 + rad * rail_r
		# vertical double-sided rail band 0.55..0.95 m
		for pair in [[0.55, 0.95], [0.95, 0.55]]:
			for v in [b0 + Vector3.UP * pair[0], b1 + Vector3.UP * pair[0], b1 + Vector3.UP * pair[1],
					  b0 + Vector3.UP * pair[0], b1 + Vector3.UP * pair[1], b0 + Vector3.UP * pair[1]]:
				rail.set_color(Color(0.7, 0.72, 0.75)); rail.add_vertex(v)
	rail.generate_normals()
	var rm := StandardMaterial3D.new()
	rm.vertex_color_use_as_albedo = true; rm.metallic = 0.9; rm.roughness = 0.35
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED
	rail.set_material(rm)
	var ri := MeshInstance3D.new(); ri.mesh = rail.commit(); add_child(ri)

	# Guardrail posts (MultiMesh)
	var post := CylinderMesh.new(); post.top_radius = 0.07; post.bottom_radius = 0.07; post.height = 1.0
	post.radial_segments = 6; post.rings = 0
	post.material = rm
	_scatter_along(post, rail_r, 10, 0.5, Vector3.ZERO)

	# Street lamps every ~45 m: tall post + emissive head
	var lp := CylinderMesh.new(); lp.top_radius = 0.09; lp.bottom_radius = 0.12; lp.height = 7.0
	lp.radial_segments = 6; lp.rings = 0
	var lpm := StandardMaterial3D.new(); lpm.albedo_color = Color(0.2, 0.2, 0.22); lpm.metallic = 0.6; lpm.roughness = 0.5
	lp.material = lpm
	_scatter_along(lp, rail_r + 1.0, 36, 3.5, Vector3.ZERO)
	var head := BoxMesh.new(); head.size = Vector3(1.2, 0.2, 0.4)
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(1.0, 0.95, 0.8); hm.emission_enabled = true
	hm.emission = Color(1.0, 0.92, 0.7); hm.emission_energy_multiplier = 2.5
	head.material = hm
	_scatter_along(head, rail_r + 0.4, 36, 7.0, Vector3.ZERO)

func _scatter_along(mesh: Mesh, radial_off: float, step: int, y_off: float, _nudge: Vector3) -> void:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = mesh
	var xf: Array[Transform3D] = []
	var i := 0
	while i < ROAD_SEG:
		var t := TAU * i / ROAD_SEG
		var p := _ground(t) + _radial(t) * radial_off + Vector3.UP * y_off
		xf.append(Transform3D(Basis.IDENTITY, p))
		i += step
	mm.instance_count = xf.size()
	for k in xf.size():
		mm.set_instance_transform(k, xf[k])
	var inst := MultiMeshInstance3D.new(); inst.multimesh = mm; add_child(inst)

# ---------------- Props (GPU instanced) ----------------
func _on_road(x: float, z: float) -> bool:
	return abs(Vector2(x, z).length() - ROAD_R) < ROAD_CORR + 6.0

func _build_props() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 5
	# Trees: trunk + canopy as one mesh via two multimeshes sharing transforms
	var trunk := CylinderMesh.new(); trunk.top_radius = 0.18; trunk.bottom_radius = 0.28; trunk.height = 2.2
	trunk.radial_segments = 6; trunk.rings = 0
	var tm := StandardMaterial3D.new(); tm.albedo_color = Color(0.3, 0.22, 0.14); tm.roughness = 1.0
	trunk.material = tm
	var canopy := SphereMesh.new(); canopy.radius = 2.4; canopy.height = 6.0
	canopy.radial_segments = 10; canopy.rings = 5
	var cm := StandardMaterial3D.new(); cm.albedo_color = Color(0.12, 0.3, 0.14); cm.roughness = 1.0
	canopy.material = cm
	var bush := SphereMesh.new(); bush.radius = 0.9; bush.height = 1.1
	bush.radial_segments = 6; bush.rings = 3
	var bm := StandardMaterial3D.new(); bm.albedo_color = Color(0.16, 0.33, 0.16); bm.roughness = 1.0
	bush.material = bm
	var rock := BoxMesh.new(); rock.size = Vector3(1.6, 1.1, 1.4)
	var rkm := StandardMaterial3D.new(); rkm.albedo_color = Color(0.42, 0.4, 0.37); rkm.roughness = 1.0
	rock.material = rkm

	var tree_xf: Array[Transform3D] = []
	var bush_xf: Array[Transform3D] = []
	var rock_xf: Array[Transform3D] = []
	var tries := 0
	while tries < 9000 and (tree_xf.size() < 500 or bush_xf.size() < 350 or rock_xf.size() < 200):
		tries += 1
		var x := rng.randf_range(-760, 760)
		var z := rng.randf_range(-760, 760)
		if _on_road(x, z):
			continue
		var h := _terrain_height(x, z)
		var nrm := h / MAX_H
		if nrm < 0.02 or nrm > 0.7:
			continue
		var s := rng.randf_range(0.7, 1.5)
		var yaw := rng.randf() * TAU
		var b := Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s))
		if nrm < 0.42 and tree_xf.size() < 500:
			tree_xf.append(Transform3D(b, Vector3(x, h, z)))
		elif nrm < 0.55 and rock_xf.size() < 200:
			rock_xf.append(Transform3D(b, Vector3(x, h + 0.3, z)))
		elif bush_xf.size() < 350:
			bush_xf.append(Transform3D(b, Vector3(x, h + 0.4, z)))

	_mm(trunk, tree_xf, Vector3(0, 1.1, 0))
	_mm(canopy, tree_xf, Vector3(0, 3.6, 0))
	_mm(bush, bush_xf, Vector3.ZERO)
	_mm(rock, rock_xf, Vector3.ZERO)

func _mm(mesh: Mesh, xforms: Array[Transform3D], local_off: Vector3) -> void:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = mesh
	mm.instance_count = xforms.size()
	for k in xforms.size():
		var tf := xforms[k]
		mm.set_instance_transform(k, tf.translated_local(local_off))
	var inst := MultiMeshInstance3D.new(); inst.multimesh = mm; add_child(inst)

# ---------------- Sky / atmosphere ----------------
func _build_sky() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 40, 0)
	sun.light_energy = 1.2
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.shadow_enabled = true
	sun.light_angular_distance = 0.6 # softens shadow edges
	sun.directional_shadow_max_distance = 110.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL # single split, cheaper on mobile
	add_child(sun)

	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.28, 0.46, 0.78)
	sky_mat.sky_horizon_color = Color(0.72, 0.80, 0.88)
	sky_mat.ground_horizon_color = Color(0.68, 0.74, 0.76)
	sky_mat.ground_bottom_color = Color(0.4, 0.44, 0.44)
	sky_mat.sun_angle_max = 8.0
	sky_mat.sky_energy_multiplier = 1.0

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new(); env.sky.sky_material = sky_mat
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.72, 0.8, 0.88)
	env.fog_density = 0.0013
	env.fog_sky_affect = 0.4
	env.fog_aerial_perspective = 0.5
	env.glow_enabled = false  # caused a Vulkan GPU fault + halved FPS on the Pixel 7a; taillights still emit bright
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)

func _build_contact_shadow() -> void:
	# Projected onto the road as a Decal so it never shows edge-on as a line.
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in 128:
		for x in 128:
			var d := Vector2(x - 64, y - 64).length() / 64.0
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = pow(a, 1.6) * 0.6
			img.set_pixel(x, y, Color(0, 0, 0, a))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	contact_shadow = Decal.new()
	contact_shadow.texture_albedo = tex
	contact_shadow.size = Vector3(3.4, 3.0, 6.0)
	contact_shadow.modulate = Color(0, 0, 0)
	contact_shadow.albedo_mix = 1.0
	contact_shadow.upper_fade = 0.2
	contact_shadow.lower_fade = 0.2
	add_child(contact_shadow)

# ---------------- Car placement ----------------
func _place_car_at_road_start() -> void:
	var p0 := _road_pts[0]
	var tangent := (_road_pts[1] - p0); tangent.y = 0.0; tangent = tangent.normalized()
	var z_axis := tangent
	var x_axis := Vector3.UP.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis)
	car.global_transform = Transform3D(Basis(x_axis, y_axis, z_axis), p0 + Vector3.UP * 0.6)

# ---------------- UI ----------------
func _mk_btn(text: String, accent: Color, pos: Vector2, size_frac: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(_ui_size.x * size_frac.x, _ui_size.y * size_frac.y)
	b.position = Vector2(_ui_size.x * pos.x, _ui_size.y * pos.y)
	b.size = b.custom_minimum_size
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(accent.r, accent.g, accent.b, 0.5) if state == "pressed" else Color(accent.r, accent.g, accent.b, 0.16)
		sb.set_corner_radius_all(int(_ui_size.y * 0.04))
		sb.set_border_width_all(2)
		sb.border_color = Color(1, 1, 1, 0.45)
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_font_size_override("font_size", int(_ui_size.y * 0.055))
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.96))
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	return b

func _build_touch_ui() -> void:
	_ui_size = Vector2(DisplayServer.window_get_size())
	var ui := CanvasLayer.new(); add_child(ui)
	fps_label = Label.new()
	fps_label.position = Vector2(_ui_size.x * 0.02, _ui_size.y * 0.03)
	fps_label.add_theme_font_size_override("font_size", int(_ui_size.y * 0.04))
	fps_label.add_theme_color_override("font_color", Color(0, 1, 0))
	ui.add_child(fps_label)
	var white := Color(0.9, 0.93, 1.0)
	var holds := [
		["\u25C0", "steer", 1.0, white, Vector2(0.025, 0.66), Vector2(0.11, 0.26)],
		["\u25B6", "steer", -1.0, white, Vector2(0.155, 0.66), Vector2(0.11, 0.26)],
		["GAS", "throttle", 1.0, Color(0.25, 0.8, 0.35), Vector2(0.875, 0.42), Vector2(0.10, 0.16)],
		["BRK", "brake", 1.0, Color(0.9, 0.25, 0.2), Vector2(0.875, 0.60), Vector2(0.10, 0.16)],
		["REV", "throttle", -1.0, Color(0.95, 0.7, 0.1), Vector2(0.875, 0.78), Vector2(0.10, 0.16)],
	]
	for d in holds:
		var b := _mk_btn(d[0], d[3], d[4], d[5])
		b.button_down.connect(func(): car.set(d[1] + "_override", d[2]))
		b.button_up.connect(func(): car.set(d[1] + "_override", 0.0))
		ui.add_child(b)

	var camb := _mk_btn("CAM", Color(0.3, 0.6, 0.95), Vector2(0.9, 0.04), Vector2(0.085, 0.11))
	camb.toggle_mode = true
	camb.toggled.connect(func(on):
		free_cam = on
		car.frozen = on
		orbit_yaw = car.rotation.y + PI)
	ui.add_child(camb)

# ---------------- Camera & shadow update ----------------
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
		orbit_pitch = clampf(orbit_pitch - rel.y * 0.006, -0.3, 1.3)

func _process(delta: float) -> void:
	if fps_label:
		fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	# keep the contact shadow projecting onto the road under the chassis
	if contact_shadow:
		contact_shadow.global_position = car.global_position + Vector3.UP * 0.4
		contact_shadow.global_rotation = Vector3(0, car.rotation.y, 0)

	if free_cam:
		cam.fov = lerp(cam.fov, 60.0, 1.0 - exp(-6.0 * delta))
		orbit_dist = clampf(orbit_dist - car.throttle_override * delta * 6.0, 2.5, 25.0)
		var focus := car.global_position + Vector3.UP * 0.6
		var off := Vector3(cos(orbit_pitch) * sin(orbit_yaw), sin(orbit_pitch), cos(orbit_pitch) * cos(orbit_yaw)) * orbit_dist
		cam.global_position = focus + off
		cam.look_at(focus)
		return

	# Low racing chase cam behind the rear bumper with damping + FOV kick.
	var behind := -car.global_transform.basis.z
	var target := car.global_position + behind * 7.0 + Vector3.UP * 2.6
	cam.global_position = cam.global_position.lerp(target, 1.0 - exp(-7.0 * delta))
	cam.look_at(car.global_position + Vector3.UP * 0.9)
	var spd := car.linear_velocity.length()
	var kick := 65.0 + clampf(car.throttle_override, 0.0, 1.0) * clampf(spd / 28.0, 0.0, 1.0) * 9.0
	cam.fov = lerp(cam.fov, kick, 1.0 - exp(-4.0 * delta))

func _selftest() -> void:
	await get_tree().create_timer(2.0).timeout
	print("regions=", terrain.data.get_region_count(), " settled_y=", car.global_position.y)
	car.throttle_override = 1.0
	car.steer_override = -0.35
	await get_tree().create_timer(6.0).timeout
	var up := car.global_transform.basis.y.dot(Vector3.UP)
	print("after 6s: speed=", car.linear_velocity.length(), " upright=", up, " fov=", cam.fov)
	print("PASS" if car.linear_velocity.length() > 5.0 and up > 0.7 else "FAIL")
	get_tree().quit()
