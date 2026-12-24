extends Node
# Drives by itself to find the crash on the phone. Only in the test app, never in the game.
# user://variant.txt holds words: no* switches a suspect off, s_* asks for much more of it (s_tris=4), only=city|valley picks the road,
# plain: no game at all, only the engine's own balls; map=north|desert another map (its whole road), loop=190-215 drives only those points of it again and again,
# hide=Traffic,Houses,Props,Streets,Lamplight,ui,sky,car hides parts of the map by name (all of them: hide=map),
# hide=Decal,CPUParticles3D,... all nodes of a kind.
var words: PackedStringArray
var main: Node
var car: RigidBody3D
var way := PackedVector2Array()
var at := 0
var leg := -1
var still := 0.0
var secs := 0.0
var said := 0.0
var puts := 0
var frames := 0
var extra: Array[MultiMesh] = []
var began := 0
var made: Array = [] # pipelines built so far: canvas, mesh, surface, draw, specialization

class Lines extends Control: # new lines and shapes every frame, as the little map does
	func _process(_d: float) -> void:
		queue_redraw()
	func _draw() -> void:
		for i in 150:
			var p := PackedVector2Array()
			for k in 12:
				p.append(Vector2(randf() * 300.0, randf() * 200.0) + Vector2(400, 200))
			draw_polyline(p, Color(1, 1, 1, 0.05), 2.0, true)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100 # after the game, so its settings do not come back
	if FileAccess.file_exists("user://variant.txt"):
		words = FileAccess.get_file_as_string("user://variant.txt").strip_edges().split(" ", false)
	print("GPUTEST variant ", words)
	began = Time.get_ticks_msec()
	if words.has("auto"): # otherwise a person drives and this only writes down where the car is
		_start.call_deferred()

func _start() -> void:
	car = null
	await get_tree().create_timer(1.0).timeout
	if words.has("plain"):
		_plain()
		return
	main = get_tree().current_scene
	main.menu._start_btn.pressed.emit()
	await get_tree().create_timer(0.4).timeout
	main.menu._free_btn.pressed.emit()
	{"north": main.menu._north_btn, "desert": main.menu._desert_btn}.get(_word("map="), main.menu._city_btn).pressed.emit()
	for i in 4:
		await get_tree().process_frame
	main = get_tree().current_scene
	_apply()
	leg = -1
	car = main.car
	_next_leg()
	if words.has("list"): # what is left to draw besides the map
		for n in main.find_children("*", "VisualInstance3D", true, false):
			if n.is_visible_in_tree() and not (main.own if main.own else main.city).is_ancestor_of(n):
				print("GPUTEST draws ", main.get_path_to(n), " ", n.get_class())
	print("GPUTEST driving after %.1f s, roam %s" % [(Time.get_ticks_msec() - began) / 1000.0, main.roam])
	if words.has("s_reload"):
		await get_tree().create_timer(12.0).timeout
		car = null
		get_tree().reload_current_scene()
		await get_tree().process_frame
		await get_tree().process_frame
		_start()

# Nothing of the game: the engine's own balls, sun, sky and shadow at about the same load. If this faults too, it is not our game.
func _plain() -> void:
	get_tree().current_scene.free()
	var world := Node3D.new()
	get_tree().root.add_child(world)
	get_tree().current_scene = world
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	env.environment.sky.sky_material = ProceduralSkyMaterial.new()
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.6, 0.0)
	sun.shadow_enabled = not words.has("noshadow")
	world.add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 6, 22)
	cam.rotation.x = -0.2
	world.add_child(cam)
	get_tree().root.msaa_3d = Viewport.MSAA_2X
	get_tree().root.disable_3d = false # the menu had switched it off
	for i in 150:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color.from_hsv(i / 150.0, 0.6, 0.8)
		mat.roughness = (i % 10) / 10.0
		var ball := MeshInstance3D.new()
		ball.mesh = SphereMesh.new()
		(ball.mesh as SphereMesh).radial_segments = 32
		(ball.mesh as SphereMesh).rings = 16
		ball.material_override = mat
		ball.position = Vector3((i % 15 - 7) * 2.0, 0.0, -(i / 15) * 3.0)
		world.add_child(ball)
	print("GPUTEST plain scene")

func _apply() -> void:
	extra.clear()
	if _word("s_tris="): # so many sheets of 320,000 small triangles before the camera: fills the chip's memory for geometry
		var sheet := PlaneMesh.new()
		sheet.size = Vector2(60, 28)
		sheet.subdivide_width = 399
		sheet.subdivide_depth = 399
		sheet.orientation = PlaneMesh.FACE_Z
		var mat := StandardMaterial3D.new()
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.albedo_color = Color(0.5, 0.6, 0.7)
		sheet.material = mat
		for i in int(_word("s_tris=")):
			var mi := MeshInstance3D.new()
			mi.mesh = sheet
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = Vector3(0, 0, -30.0 - i * 0.2)
			get_viewport().get_camera_3d().add_child(mi)
	for w in words:
		match w:
			"noshadow":
				main._sun.shadow_enabled = false
			"s_shadow":
				main._sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				main._sun.directional_shadow_max_distance = 260.0
			"s_sky": # all of the light map every frame
				main._env.sky.process_mode = Sky.PROCESS_MODE_QUALITY
			"s_decal":
				for i in 7:
					var d := Decal.new()
					d.texture_albedo = main.contact_shadow.texture_albedo
					d.size = Vector3(4, 3, 4)
					d.modulate = Color(0, 0, 0, 0.3)
					main.car.add_child(d)
					d.position = Vector3((i % 3 - 1) * 3.0, 0, (i / 3 - 1) * 5.0)
			"s_mm":
				for i in 40:
					var mm := MultiMesh.new()
					mm.transform_format = MultiMesh.TRANSFORM_3D
					mm.use_colors = true
					mm.mesh = main.skid_mm.mesh
					mm.instance_count = 300
					var mi := MultiMeshInstance3D.new()
					mi.multimesh = mm
					mi.custom_aabb = AABB(Vector3(-900, -100, -900), Vector3(1800, 600, 1800))
					main.add_child(mi)
					extra.append(mm)
			"s_ui":
				var layer := CanvasLayer.new()
				main.add_child(layer)
				layer.add_child(Lines.new())
			"s_smoke":
				for i in 12:
					var q: CPUParticles3D = main._puffs(60, 1.2, 1.3, 3.0, 0.1)
					q.emitting = true
					extra.append(null)
					q.set_meta("follow", true)

func _word(start: String) -> String:
	for w in words:
		if w.begins_with(start):
			return w.trim_prefix(start)
	return ""

func _next_leg() -> void:
	leg += 1
	var where := "city" if leg % 2 == 0 else "valley"
	if _word("only="):
		where = _word("only=")
	if main.own: # its road, on the left lane
		where = _word("map=")
		way = PackedVector2Array()
		for i in main._trk.size() - (8 if main.north else 0): # the last points are the gate to the next map
			var p: Vector3 = main.north.on(i, -minf(main.north._half[i] * 0.5, 5.0), 0.0) if main.north else main._guard_point(i, -2.4)
			way.append(Vector2(p.x, p.z))
	else:
		way = _city() if where == "city" else PackedVector2Array(main._trk)
	for w in words:
		if w.begins_with("loop="):
			var ends := w.trim_prefix("loop=").split("-")
			way = way.slice(int(ends[0]), int(ends[1]))
	at = 0
	_put(main.north.START if main.north else 2, 0.0)
	print("GPUTEST leg %d %s, %d points" % [leg, where, way.size()])

func _city() -> PackedVector2Array: # the lap of tests/city_test.gd
	var c: Node3D = main.city
	var w := PackedVector2Array()
	var go := func(a: Vector2, b: Vector2) -> void:
		var n := int(a.distance_to(b) / 5.0)
		for k in n:
			w.append(c.MID + a.lerp(b, float(k) / n))
	var turn := func(m: Vector2, r: float, a0: float, a1: float) -> void:
		var n := int(absf(a1 - a0) * r / 4.0)
		for k in n:
			w.append(c.MID + m + Vector2.from_angle(lerpf(a0, a1, float(k) / n)) * r)
	go.call(Vector2(-373, 130), Vector2(-373, -283))
	turn.call(Vector2(-361, -283.5), 12.0, PI, PI * 1.5)
	go.call(Vector2(-361, -295.5), Vector2(-90, -295.5))
	go.call(Vector2(-90, -294), Vector2(48, -292))
	turn.call(c.Plan.node(c.Plan.CHOWK), 21.5, PI * 0.85, -PI * 0.38)
	go.call(Vector2(82, -326), Vector2(82, -590))
	turn.call(Vector2(61, -591), 21.0, 0.0, -PI * 0.5)
	go.call(Vector2(62, -612), Vector2(-357, -612))
	turn.call(Vector2(-356.7, -591), 21.0, -PI * 0.5, -PI)
	go.call(Vector2(-377.7, -590), Vector2(-377.7, -320))
	go.call(Vector2(-377, -310), Vector2(-377, 100))
	for pass_n in 3:
		var soft := PackedVector2Array([w[0]])
		for k in range(1, w.size() - 1):
			soft.append((w[k - 1] + w[k] * 2.0 + w[k + 1]) * 0.25)
		soft.append(w[-1])
		w = soft
	return w

func _put(i: int, v: float) -> void:
	i = mini(i, way.size() - 3)
	if main.own:
		main._put_car(i + int(_word("loop=").get_slice("-", 0)), 0.0, 0.0, v)
		at = i
		still = 0.0
		puts += 1
		return
	var p := way[i]
	var top := Vector3(p.x, 300.0, p.y)
	var q := PhysicsRayQueryParameters3D.create(top, top + Vector3.DOWN * 600.0)
	q.exclude = [car.get_rid()]
	var hit := car.get_world_3d().direct_space_state.intersect_ray(q)
	var y: float = hit.position.y if hit else 0.0
	main._set_car(Vector3(p.x, y + 0.5, p.y), (way[i + 1] - p).normalized(), v)
	at = i
	still = 0.0
	puts += 1

func _physics_process(delta: float) -> void:
	if car == null or not is_instance_valid(car) or get_tree().paused:
		return
	var p := Vector2(car.global_position.x, car.global_position.z)
	while at < way.size() - 2 and p.distance_squared_to(way[at + 1]) < p.distance_squared_to(way[at]):
		at += 1
	if at >= way.size() - 6:
		_next_leg()
		return
	var v := car.linear_velocity.length()
	still = still + delta if v < 1.0 else 0.0
	if still > 3.0 or p.distance_to(way[at]) > 20.0:
		_put(at + 8, 8.0)
		return
	var aim := at
	var d := 0.0
	while aim < way.size() - 1 and d < clampf(v * 0.45, 6.0, 22.0):
		d += way[aim].distance_to(way[aim + 1])
		aim += 1
	var to := Vector3(way[aim].x - p.x, 0, way[aim].y - p.y)
	var turn := car.global_basis.z.signed_angle_to(to, Vector3.UP)
	car.steer_override = clampf(atan(6.2 * sin(turn) / to.length()) / car.steer_lock, -1.0, 1.0)
	var vmax := 60.0 if main.own else 32.0
	var j := at + 1
	d = 0.0
	while j < way.size() - 3 and d < v * v / 14.0 + 30.0:
		var a := (way[j + 1] - way[j - 1]).angle_to(way[mini(j + 3, way.size() - 1)] - way[j + 1])
		var curv := absf(a) / maxf(way[j].distance_to(way[j + 2]), 1.0)
		vmax = minf(vmax, sqrt(5.0 / maxf(curv, 0.0005) + 14.0 * maxf(d - 6.0, 0.0)))
		d += way[j].distance_to(way[j + 1])
		j += 1
	car.brake_override = clampf((v - vmax) / 5.0, 0.0, 1.0) if v > vmax + 1.0 else 0.0
	car.throttle_override = 0.0 if v > vmax else 0.9

func _hide(parts: PackedStringArray) -> void: # every frame: the game may show them again
	for part in parts:
		if part == "ui":
			for c in main.get_children():
				if c is CanvasLayer:
					c.visible = false
		elif part == "sky":
			main._env.background_mode = Environment.BG_COLOR
		elif part == "car":
			car.visible = false
		elif part in ["CPUParticles3D", "MultiMeshInstance3D", "Decal", "MeshInstance3D", "Label3D", "SpotLight3D", "OmniLight3D"]: # all of one kind
			if frames % 60 == 1:
				for n in main.find_children("*", part, true, false):
					n.layers = 0 if n is not Decal and n is not Light3D else n.layers
					n.visible = false
		else:
			var land: Node3D = main.own if main.own else main.city
			var n := land if part == "map" else land.get_node_or_null(part) as Node3D
			if n:
				n.visible = false
			elif frames % 600 == 0:
				print("GPUTEST nothing to hide called ", part)

func _process(delta: float) -> void:
	secs += delta
	frames += 1
	var built := range(Performance.PIPELINE_COMPILATIONS_CANVAS, Performance.PIPELINE_COMPILATIONS_SPECIALIZATION + 1).map(func(k): return int(Performance.get_monitor(k)))
	if built != made: # until the last kind is ready the thing is drawn with the engine's ubershader
		print("GPUTEST shaders frame %d, point %d, %s" % [frames, at, built])
		made = built
	if not words.has("auto"):
		if secs - said >= 2.0:
			said = secs
			var m := get_tree().current_scene
			if m and "car" in m and m.car:
				var sky := "?"
				for c in m.get_children():
					if "mode" in c and c.has_method("apply"):
						sky = str(c.mode)
				print("GPUTEST by hand t %.0f s, %d FPS, at %s, %.0f km/h, weather %s, car %s, paused %s, in menu %s, video %.0f MB" % [(Time.get_ticks_msec() - began) / 1000.0, Engine.get_frames_per_second(), m.car.global_position.snappedf(1.0), m.car.linear_velocity.length() * 3.6, sky, m.car.spec.name if "spec" in m.car else "?", get_tree().paused, m.menu != null and is_instance_valid(m.menu), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0])
		return
	if words.has("plain") and get_viewport().get_camera_3d() and not main:
		get_viewport().get_camera_3d().position.x = 5.0 * sin(secs)
	if car and is_instance_valid(car):
		main._fps_t = 0.0 # the game must not change its picture by itself: that would switch the shadow on or off
		main._sun.shadow_enabled = not words.has("noshadow")
		if words.has("stillsun"):
			main._day = 0.0
		for w in words:
			if w.begins_with("hide="):
				_hide(w.trim_prefix("hide=").split(","))
		if words.has("nodecal"):
			main.contact_shadow.visible = false
		if words.has("s_resize") and frames % 10 == 0:
			get_viewport().scaling_3d_scale = 0.6 if frames % 20 == 0 else 0.63
		if words.has("s_smoke"):
			for q in main.get_children():
				if q.has_meta("follow"):
					q.global_position = car.global_position
		for n in extra.size():
			if extra[n]:
				var o := car.global_position + Vector3(0, 0.1, 0)
				for k in 60:
					extra[n].set_instance_transform((frames * 7 + k) % 300, Transform3D(Basis().scaled(Vector3.ONE * 0.1), o + Vector3(k * 0.1 - 3.0, 0, n * 0.2 - 4.0)))
	if secs - said >= 5.0:
		said = secs
		if words.has("plain"):
			print("GPUTEST t %.0f s, plain, %d FPS, triangles %d k" % [(Time.get_ticks_msec() - began) / 1000.0, Engine.get_frames_per_second(), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000])
			return
		print(("GPUTEST t %.0f s, %s, %d FPS, frame %d, at %s, leg %d point %d, put back %d times, video %.0f MB, triangles %d k in %d draws, shadow " + str(is_instance_valid(main) and main._sun.shadow_enabled) + ", picture %.2f") % [(Time.get_ticks_msec() - began) / 1000.0, main.map_name if is_instance_valid(main) and "map_name" in main else "?", Engine.get_frames_per_second(), frames, car.global_position.snappedf(1.0) if car and is_instance_valid(car) else Vector3.ZERO, leg, at, puts, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), get_viewport().scaling_3d_scale])
