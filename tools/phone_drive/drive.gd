extends Node
# LONG DRIVE drives itself on the phone, in an app of its own (run.sh). Where it starts, the car, the graphics: the app's own user:// files,
# as the game writes them. user://drive.txt holds the view: 0 CHASE, 1 HIGH, 2 HOOD, 3 INSIDE; and words for a hunt (trial.sh):
# loop = stay in this place; span=<from>-<to> = only between these points of the road, at full speed from the first metre; jump=<s> = somewhere else in it every so often, from a standstill; hide=<node class>,<name begins with>,ui,sky,
# near (trees as models), cards (trees far away), skid, tree (near trees only), bits (the other near copies) = draw all but these; box, fresh = the near copies as plain boxes, or with their mesh built anew; more=<n> = every tree n times more; plain = trees in an ordinary
# material; alone = the next places are never built (no second thread); churn = they are built and dropped again and again; fps=<n> = no more pictures a second than that; lod=<px> = coarser models (1 = as the game has it); split=<n> = copies of a model in groups of at most n; apart = no MultiMesh at all, each copy an instance of its own (with alone: they stay when a place goes); edit=collapse,discard,inverse = the tree shaders without that. tests/pak_test.gd `_go` drives the same way on the laptop.
const Gfx := preload("res://scripts/gfx.gd")
const EDITS := {collapse = ["VERTEX = vec3(0.0);", "{}"], discard = ["discard;", "{}"], inverse = ["inverse(mat3(MODEL_MATRIX)) * gust", "gust"]}
var main: Node
var car: RigidBody3D
var still := 0.0
var said := 0.0
var t := 0.0
var rail := 0.0
var longest := 0.0
var puts := 0
var top := 0.0
var done := false
var words := PackedStringArray()
var swept := 0.0
var every := 0.0
var jumped := 0.0
var told := -1
var churned := 0
var _skids := 0
var _fx := ""
var _plain: Material

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100
	_start.call_deferred()

func _start() -> void:
	words = FileAccess.get_file_as_string("user://drive.txt").strip_edges().split(" ")
	await get_tree().create_timer(3.0).timeout
	while get_tree().current_scene == null or not "menu" in get_tree().current_scene: # the opening
		await get_tree().create_timer(0.5).timeout
	main = get_tree().current_scene
	if main.menu.page == "start":
		main.menu._start_btn.pressed.emit()
	await get_tree().create_timer(2.0).timeout
	main.menu._long_btn.pressed.emit()
	await get_tree().create_timer(1.0).timeout
	main.menu._go_on.pressed.emit()
	await get_tree().create_timer(2.0).timeout
	while main != get_tree().current_scene or main.car == null or main.own == null:
		main = get_tree().current_scene
		if words.has("alone") and main and main.get("regions"):
			main.regions.set_process(false) # before its first frame
		await get_tree().process_frame
	car = main.car
	var view := int(words[0])
	for w in words:
		if w.begins_with("jump="):
			every = float(w.trim_prefix("jump="))
	_hide()
	_trees()
	main.cam_mode = view
	main._show_inside(view == 3)
	print("DRIVE starts: %s at %.1f km" % [car.spec.name, _km()])

func _km() -> float:
	return (main.own._shift + main._nearest(car.global_position).x * 3.0) / 1000.0

func _hide() -> void:
	for w in words:
		if not w.begins_with("hide="):
			continue
		var parts := w.trim_prefix("hide=").split(",")
		for n: Node in main.find_children("*", "VisualInstance3D", true, false):
			for p in parts:
				var gi := n as MultiMeshInstance3D
				var tree := 0 if gi == null else 1 if gi.visibility_range_begin > 0.0 else 2 if gi.visibility_range_end > 0.0 else 3
				if n.get_class() == p or str(n.name).begins_with(p) or (tree and tree == ["", "cards", "near", "skid"].find(p)) or (tree == 2 and p == ("tree" if gi.multimesh.use_custom_data else "bits")):
					(n as Node3D).visible = false
		if "ui" in parts:
			main._hud.visible = false
		if "sky" in parts:
			main._env.background_mode = Environment.BG_COLOR

func _split(most: int) -> void: # every group of copies as several of at most that many
	var n := 0
	for mi: MultiMeshInstance3D in main.find_children("*", "MultiMeshInstance3D", true, false):
		var mm := mi.multimesh
		if mm == null or not mi.visible or mm.visible_instance_count >= 0 or mm.instance_count <= most:
			continue
		var all := mm.buffer
		var step := all.size() / mm.instance_count
		for from in range(0, mm.instance_count, most):
			var part := MultiMesh.new()
			part.transform_format = mm.transform_format
			part.use_colors = mm.use_colors
			part.use_custom_data = mm.use_custom_data
			part.mesh = mm.mesh
			part.instance_count = mini(most, mm.instance_count - from)
			part.buffer = all.slice(from * step, (from + part.instance_count) * step)
			var two: MultiMeshInstance3D = mi.duplicate()
			two.multimesh = part
			mi.add_sibling(two)
			n += 1
		mi.visible = false
	if n:
		print("DRIVE split: %d groups of at most %d" % [n, most])

func _mesh_as(how: String) -> void: # the near copies with another mesh: box = a plain box of its size, fresh = the same triangles, neither packed nor with coarser levels
	var made := {}
	var n := 0
	for mi: MultiMeshInstance3D in main.find_children("*", "MultiMeshInstance3D", true, false):
		var mm := mi.multimesh
		if mm == null or not mm.mesh is ArrayMesh or mi.visibility_range_end == 0.0 or mi.visibility_range_begin > 0.0 or mm.mesh.has_meta("other"):
			continue
		if not made.has(mm.mesh):
			var new := ArrayMesh.new()
			for k in 1 if how == "box" else mm.mesh.get_surface_count():
				var arr: Array = mm.mesh.surface_get_arrays(k)
				if how == "box":
					var box := BoxMesh.new()
					box.size = mm.mesh.get_aabb().size
					arr = box.get_mesh_arrays()
				new.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
				new.surface_set_material(k, mm.mesh.surface_get_material(k))
			new.set_meta("other", true)
			made[mm.mesh] = new
		mm.mesh = made[mm.mesh]
		n += 1
	if n:
		print("DRIVE %s: %d groups, %d meshes" % [how, n, made.size()])

func _apart() -> void: # the same models at the same places with no MultiMesh at all: each copy an instance of its own
	var n := 0
	if _plain == null:
		_plain = StandardMaterial3D.new()
	for mi: MultiMeshInstance3D in main.find_children("*", "MultiMeshInstance3D", true, false):
		var mm := mi.multimesh
		if mm == null or mm.mesh == null or not mi.visible or mm.visible_instance_count >= 0:
			continue
		var tree := mi.visibility_range_end > 0.0 and mm.use_custom_data # its shader wants the data of a MultiMesh
		for i in mm.instance_count:
			var r := RenderingServer.instance_create2(mm.mesh.get_rid(), car.get_world_3d().scenario)
			RenderingServer.instance_set_transform(r, mi.global_transform * mm.get_instance_transform(i))
			RenderingServer.instance_geometry_set_visibility_range(r, mi.visibility_range_begin, mi.visibility_range_end, 0.0, 0.0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
			RenderingServer.instance_geometry_set_cast_shadows_setting(r, mi.cast_shadow as RenderingServer.ShadowCastingSetting)
			if tree or mi.material_override:
				RenderingServer.instance_geometry_set_material_override(r, (_plain if tree else mi.material_override).get_rid())
			n += 1
		mi.visible = false
	if n:
		print("DRIVE apart: %d copies" % n)

func _trees() -> void:
	var more := 0
	for w in words:
		if w.begins_with("fps="):
			Engine.max_fps = int(w.trim_prefix("fps="))
		if w.begins_with("lod="):
			get_viewport().mesh_lod_threshold = float(w.trim_prefix("lod="))
		if w.begins_with("split="):
			_split(int(w.trim_prefix("split=")))
		if w.begins_with("more="):
			more = int(w.trim_prefix("more="))
		for e: String in w.trim_prefix("edit=").split(",") if w.begins_with("edit=") else PackedStringArray():
			for key: String in Gfx._shaders:
				var sh: Shader = Gfx._shaders[key]
				if key.begins_with("hero tree") and EDITS[e][0] in sh.code:
					sh.code = sh.code.replace(EDITS[e][0], EDITS[e][1])
					print("DRIVE edits %s: no %s" % [key, e])
	for how: String in ["box", "fresh"]:
		if words.has(how):
			_mesh_as(how)
	if words.has("apart"):
		_apart()
	if more == 0 and not words.has("plain"):
		return
	var n := 0
	for mi: MultiMeshInstance3D in main.find_children("*", "MultiMeshInstance3D", true, false):
		if mi.visibility_range_end == 0.0 or mi.has_meta("seen"):
			continue
		mi.set_meta("seen", true)
		n += 1
		if words.has("plain"):
			mi.material_override = StandardMaterial3D.new() if _plain == null else _plain
			_plain = mi.material_override
		for k in more:
			var two: MultiMeshInstance3D = mi.duplicate()
			two.position += Vector3(2.0 + k * 2.0, 0, 1.0)
			mi.add_sibling(two)
	if n:
		print("DRIVE trees: %d groups, %d times more, plain %s" % [n, more, _plain != null])

func _physics_process(delta: float) -> void:
	if car == null or done:
		return
	if get_tree().paused: # something took the focus away
		main._set_paused(false)
		return
	var here: Node3D = main.own
	if here == null:
		return
	if words.has("churn") and main.regions._work == null and main.regions._waste.is_empty():
		for nm: String in main.regions.built.keys():
			if nm != main.map_name:
				churned += 1
				print("DRIVE churn %d: %s" % [churned, nm])
				main.regions._drop(nm)
				break
	t += delta
	var n: int = here.half.size()
	var i := int(main._nearest(car.global_position).x)
	var now := "%s%s" % ["marks " if main.skid_n != _skids else "", "smoke" if main.smoke.any(func(p: CPUParticles3D) -> bool: return p.emitting) else ""]
	_skids = main.skid_n
	if now != _fx: # the tyres begin or stop to mark the road or to smoke
		_fx = now
		print("DRIVE tyres at %d, %.2f s: %s, %d marks" % [i, t, now if now else "quiet", _skids])
	var speed := car.linear_velocity.length()
	top = maxf(top, speed)
	var trk: PackedVector2Array = main._trk
	var limit := 75.0 if here.motor else 34.0
	var soft := lerpf(5.0, 4.0, car.snow)
	for k in range(2, 60): # a bend within braking distance decides
		var a := clampi(i + k, 2, n - 3)
		var bend: float = absf((trk[a] - trk[a - 2]).angle_to(trk[a + 2] - trk[a])) / 6.0
		limit = minf(limit, sqrt(soft / maxf(bend, 0.0004) + 2.0 * soft * maxf(k * 3.0 - 8.0, 0.0)))
	var j := i + 3 + int(speed * 0.16)
	var aim: Vector3 = here.on(clampi(j, 0, n - 1), -here.half[clampi(j, 0, n - 1)] * 0.45)
	if here.motor and here._d.toll > 0: # keep to a lane of the plaza, and pay
		if absi(j - here._d.toll) < 60:
			aim = here.on(j, -13.0)
		limit = minf(limit, _pay(here._more))
	var waits := limit < 1.0
	if here.slides: # a landslide: wait while the road is closed, then past it in the free lane
		for s: int in here.slides.list.size():
			var sl: Dictionary = here.slides.list[s]
			var before: int = sl.from - i
			if before < 45 and i - sl.to < 5:
				limit = minf(limit, sqrt(81.0 + 8.0 * maxf(before * 3.0 - 30.0, 0.0)))
				if before < 9:
					aim = here.on(j, -sl.side * here.half[j] * 0.55)
				if here.slides.shut(s):
					limit = minf(limit, sqrt(8.0 * maxf(before * 3.0 - 36.0, 0.0)))
					waits = limit < 1.0
	if here.bad and i > here.bad.spot.from - 30 and i < here.bad.spot.to:
		limit = minf(limit, 14.0)
	jumped += delta
	if every > 0.0 and jumped > every:
		jumped = 0.0
		var to_: Array = here._lane(randi_range(here._open[0] + 170, n - 400), 1)
		main._set_car(to_[0], to_[1], 0.0, to_[2])
		return
	if i != told and t > 1.0: # where exactly it dies
		told = i
		if i % 8 == 0:
			print("DRIVE at %d, %.2f s" % [i, t])
	for w in words:
		if w.begins_with("span="):
			var ab := w.trim_prefix("span=").split("-")
			if i > int(ab[1]) or i < int(ab[0]) - 20:
				var a_: Array = here._lane(int(ab[0]), 1)
				main._set_car(a_[0], a_[1], 62.0, a_[2])
				return
	if words.has("loop") and i > n - 130:
		var back: Array = here._lane(here._open[0] + 170, 1)
		main._set_car(back[0], back[1], 0.0, back[2])
		return
	if j >= n: # into the next place
		var ways: Array = here.ends + here.seams
		if ways.is_empty() or here == null or main.map_name == "l39":
			limit = 0.0
		else:
			aim = ways[-1].line[-1] + (ways[-1].line[-1] - ways[-1].line[-2]).normalized() * 14.0
	var to: Vector3 = car.global_transform.affine_inverse() * aim
	car.steer_override = clampf(atan2(to.x, to.z) * 2.2, -1.0, 1.0)
	car.throttle_override = 1.0 if speed < limit - 1.0 else 0.0
	car.brake_override = clampf((speed - limit) * 0.25, 0.0, 1.0)
	if car.rail_contact:
		rail += delta
	still = still + delta if speed < 1.0 and not waits else 0.0
	if main.map_name == "l39" and i > here._open[1] - 14:
		done = true
		car.throttle_override = 0.0
		car.brake_override = 1.0
		print("DRIVE ARRIVED at %.1f km after %.0f s, top %.0f km/h, rail %.0f s, put back %d times" % [_km(), t, top * 3.6, rail, puts])
	elif still > 6.0 or main._off_t > 2.0 or car.global_basis.y.y < 0.3:
		puts += 1
		print("DRIVE STUCK %d: %s point %d at %.2f km, %.0f km/h, off %.1f, up %.1f, snow %.1f, %s" % [puts, main.map_name, i, _km(), speed * 3.6, main._off_t, car.global_basis.y.y, car.snow, car.global_position.snappedf(0.1)])
		var at: Array = here._lane(clampi(i + 6, here._open[0], here._open[1]), 1)
		main._set_car(at[0], at[1], 0.0, at[2])
		still = 0.0

func _pay(more: Node3D) -> float: # how fast one may come to the bar
	for b: Object in more.bars:
		if b.way == 1 and is_equal_approx(b.x, 13.0):
			var to: float = (more.plaza.affine_inverse() * car.global_position).z + more.HUT
			return INF if b.up or to < 0.0 else maxf(sqrt(8.0 * maxf(to - car.spec.hull.z - 2.0, 0.0)), 1.5 if to > car.spec.hull.z + 3.0 else 0.0)
	return INF

func _process(delta: float) -> void:
	if car == null or main.own == null:
		return
	longest = maxf(longest, delta)
	swept += delta
	if swept > 1.0: # the next place arrives bit by bit
		swept = 0.0
		_hide()
		_trees()
	said += delta
	if said < 5.0:
		return
	print("DRIVE t %.0f s, %s %.1f km, %.0f km/h, %d FPS, longest frame %.0f ms, snow %.1f, hour %.1f, rail %.0f s, put %d, memory %.0f MB, video %.0f MB, %d k triangles, %d draws, scale %.2f" % [t, main.map_name, _km(), car.linear_velocity.length() * 3.6, Engine.get_frames_per_second(), longest * 1000.0, car.snow, main.hour, rail, puts,
		OS.get_static_memory_usage() / 1048576.0, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), get_viewport().scaling_3d_scale])
	said = 0.0
	longest = 0.0
