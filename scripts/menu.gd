extends CanvasLayer
# Start screen and main menu, drawn over the loaded game (which stays paused underneath). Also owns the back button.

const Pak := preload("res://scripts/pak.gd")
const Islamabad := preload("res://scripts/islamabad.gd")
const Long := preload("res://scripts/long.gd")
const Car := preload("res://scripts/car.gd")
const Story := preload("res://scripts/story.gd")
const Delivery := preload("res://scripts/delivery.gd")
const Room := preload("res://scripts/room.gd")
const NetMenu := preload("res://scripts/net_menu.gd")
const SettingsMenu := preload("res://scripts/settings_menu.gd")

const Gfx := preload("res://scripts/gfx.gd")
const Look := preload("res://scripts/look.gd")
const Tuning := preload("res://scripts/tuning.gd")

const AMBER := Look.YELLOW
const SLATE := Look.COAL
const EDGE := Look.LINE
const TEXT := Look.TEXT
const SUB := Look.SUB
# Where the showroom camera stands: position, what it looks at, lens, how far the car sits off the middle (m), and how far the car is turned.
const SHOTS := {
	start = [Vector3(5.0, 0.8, 6.0), Vector3(0, 0.72, 0), 31.0, Vector2(-1.45, 0.32), 0.0],
	menu = [Vector3(-4.7, 1.35, 6.4), Vector3(0, 0.6, 0), 35.0, Vector2(-1.3, -0.4), 0.0],
	mp = [Vector3(0.0, 2.6, 8.6), Vector3(0, 1.2, 0), 40.0, Vector2.ZERO, 0.5],
	settings = [Vector3(0.0, 2.6, 8.6), Vector3(0, 1.2, 0), 40.0, Vector2.ZERO, 0.5],
	free = [Vector3(5.2, 1.5, 5.6), Vector3(0, 0.6, 0), 37.0, Vector2(-1.5, -0.2), 0.0],
	pak = [Vector3(5.2, 1.5, 5.6), Vector3(0, 0.6, 0), 37.0, Vector2(-1.5, -0.2), 0.0],
	long = [Vector3(5.2, 1.5, 5.6), Vector3(0, 0.6, 0), 37.0, Vector2(-1.5, -0.2), 0.0],
	room = [Vector3(0.0, 2.6, 8.6), Vector3(0, 1.2, 0), 40.0, Vector2.ZERO, 0.5],
	engine = [Vector3(-3.3, 2.5, 5.2), Vector3(0, 0.7, 0.4), 36.0, Vector2(-0.2, -0.3), 0.0],
	engine_rear = [Vector3(-3.4, 2.8, 5.2), Vector3(0, 0.6, 0.4), 36.0, Vector2(-0.2, -0.3), PI], # engine behind the seats
	brakes = [Vector3(-4.6, 0.75, 3.1), Vector3(-0.6, 0.42, 1.1), 27.0, Vector2(-0.1, -0.15), 0.0],
	rims = [Vector3(-5.4, 0.9, 3.4), Vector3(0, 0.5, 0), 38.0, Vector2(-0.3, -0.35), 0.0],
	paint = [Vector3(-5.4, 1.7, 5.2), Vector3(0, 0.55, 0), 36.0, Vector2(-0.3, -0.35), 0.0],
	spoiler = [Vector3(-3.5, 3.3, 5.6), Vector3(0, 0.65, 0.2), 36.0, Vector2(-0.3, -0.35), PI],
	kit = [Vector3(-4.4, 1.0, 5.8), Vector3(0, 0.45, 0), 36.0, Vector2(-0.3, -0.35), 0.0],
}
const FLOOR := "
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform sampler2D baked : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float lit = 1.0;
void fragment() { // polished: the flatter one looks along it, the more it shows of what stands on it (_build_stage)
	ALBEDO = texture(baked, UV).rgb * lit;
	ALPHA = mix(0.92, 0.5, pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5));
}"
const SWEEP := 0.9 # s the light runs over a car that comes in; shorter than STILL
const STILL := 1.0 # s after the last change; the reflections need a few frames
const TABS := {engine = "ENGINE", brakes = "BRAKES", paint = "PAINT", spoiler = "SPOILER", rims = "RIMS", kit = "BODY KIT"}

static var page := "start" # "start", "menu", "free", "pak" (from Islamabad to Passu), "long", "garage", "settings", "mp", "room" or "" (driving); static so it survives a scene reload
static var mode := "story" # what DRIVE started: "story", "delivery", "net" or "" (free drive)

var main: Node
var _k := 1.0 # pixels per design unit: the design is 390 high and at least 705 wide
var _stage: SubViewportContainer
var _car_holder: Node3D
var _env: Environment
var _lamps := {}   # light -> its full strength
var _room: Array[Material] = []
var _shown := -1   # the car on the plate
var _sweep: Tween
var _cam: Camera3D
var _move: Tween
var _loaded: Array # the car on show and its parts, so a tap in the garage does not read them from disk again
var _awake := 0.0 # s the showroom is still drawn: nothing moves there most of the time, so the picture just stays
var _start: Control
var _menu: Control
var _free: Control
var _pak: Control
var _long: Control
var _long_btn: Button
var _go_on: Button # CONTINUE...
var _go_on_sub: Label
var _goal_btns := {} # city -> its button
var _goal_text := {} # ...and its two labels
var _begin := 0      # which of Long.STARTS a LONG DRIVE begins in
var _begin_btn: Button
var _pak_btns := {} # map -> its button
var _garage: Control
var _start_btn: Button
var _story_btn: Button
var _free_btn: Button
var _city_btn: Button
var _desert_btn: Button
var _isb_btn: Button
var _north_btn: Button
var _delivery_btn: Button
var _garage_btn: Button
var _net_btn: Button
var _settings_btn: Button
var _vehicle_switch: Button
static var _last_car := 0
static var _last_bike := -1
var _garage_next: Button
var _story_title: Label
var _story_sub: Label
var _delivery_sub: Label
var _names: Array[Label] = []  # the chosen car, on the menu and in the garage
var _counts: Array[Label] = []
var _stats: Array = []         # [value label, bar] per line of _stat_panel
var _tab := "engine"
var _trial := {}               # the upgrades on show that SAVE has not kept yet; empty = none
var _save: Button
var _tabs := {}                # part -> its button
var _options: BoxContainer
var _effect: Label
var net_menu := NetMenu.new()
var settings_menu := SettingsMenu.new()

func setup(m: Node) -> void:
	main = m
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	var screen := get_viewport().get_visible_rect().size
	_k = minf(maxf(screen.y, 360.0) / 390.0, maxf(screen.x, 640.0) / 705.0) # old phones and tablets are too narrow for the full height
	_build_stage()
	_start = _build_start()
	_menu = _build_menu()
	_free = _build_free()
	_pak = _build_pak()
	_long = _build_long()
	_garage = _build_garage()
	add_child(net_menu)
	net_menu.setup(self)
	add_child(settings_menu)
	settings_menu.setup(self)
	open(page)

func open(p: String) -> void:
	page = p
	_trial = {}
	visible = p != ""
	_start.visible = p == "start"
	_menu.visible = p == "menu"
	_free.visible = p == "free"
	_pak.visible = p == "pak"
	_long.visible = p == "long"
	_garage.visible = p == "garage"
	if p != "" and p != "room":
		Room.drop()
	main.end_race()
	get_viewport().disable_3d = visible # the showroom covers the game: do not draw both
	var vp: SubViewport = _stage.get_child(0) # below screen resolution like the game itself (Gfx.apply)
	vp.scaling_3d_scale = maxf(Gfx.scale(get_window().size), 0.8) if Gfx.high() else 0.55
	vp.msaa_3d = Viewport.MSAA_2X if Gfx.high() else Viewport.MSAA_DISABLED
	net_menu.show_page(p)
	settings_menu.show_page(p)
	if p == "":
		main.roam = main.open_world and (mode == "" or mode == "net" and Room.current.roaming())
		main._restart()
		main.ready_inside()
		if mode == "net":
			main.start_race()
		elif mode != "":
			_add_story()
		return
	main._set_paused(true)
	main._pause_ui.visible = false
	_refresh()
	_look_at(_tab_shot() if p == "garage" else p)
	if p == "menu":
		(_free_btn if _story_btn.disabled else _story_btn).grab_focus()
	elif p == "free":
		(_isb_btn if main.map_name in _pak_btns else _north_btn if main.north else _desert_btn if main.desert else _city_btn).grab_focus()
	elif p == "pak":
		_pak_btns.get(main.map_name, _pak_btns.islamabad).grab_focus()
	elif p == "long":
		var was := Long.kept()
		_go_on.visible = not was.is_empty()
		if was:
			_go_on_sub.text = "Km %d, %s %s" % [was.m / 1000.0, was.goal, Long.far(absf(Long.town(was.goal) - was.m))]
		(_go_on if was else _goal_btns[Long.goal]).grab_focus()
	elif p == "garage":
		_garage_next.grab_focus()
	elif p == "start":
		_start_btn.grab_focus()

func _add_story() -> void:
	if main.story == null:
		main.story = Delivery.new() if mode == "delivery" else Story.new()
		main.add_child(main.story)
		main.story.setup(main, main.open_world)

func _next_chapter() -> int:
	var cfg := ConfigFile.new()
	cfg.load(Story.SAVE)
	return cfg.get_value("story", "next", 0)

# Start a fresh run. The scene is only reloaded when the car or the map differs from what is already built.
func _drive(what: String, map := "open", far := false) -> void: # far: LONG DRIVE, on roads of its own
	var reload: bool = far != Islamabad.long or what == "net" or mode == "net" or main.car.spec.name != Car.CARS[Car.pick()].name or main.car.tune != Tuning.of(Car.pick())
	Islamabad.long = far
	mode = what
	var next := _next_chapter()
	if what != "story" or next < Story.CHAPTERS.size():
		var map_name: String = Story.CHAPTERS[next]["map"] if what == "story" else map
		if map_name != main.map_name:
			var cfg := ConfigFile.new()
			cfg.set_value("map", "name", map_name)
			cfg.save(Story.MAP_FILE)
			reload = true
	if reload:
		Islamabad.drive = randi_range(1, 1 << 30) # only now: what stays built keeps its landslides
		page = ""
		get_tree().paused = false
		get_tree().reload_current_scene()
		return
	if main.story:
		main.story.free()
		main.story = null
	open("")

func _back() -> void:
	if page == "start":
		get_tree().quit()
	elif page == "menu":
		open("start")
	elif page in ["garage", "settings", "mp", "free", "long"]:
		open("menu")
	elif page == "pak":
		open("free")
	elif page == "room":
		open("mp")
	elif main.story and main.story._card:
		open("menu")
	elif main.world_map and main.world_map.visible:
		main.world_map.close()
	else:
		main._set_paused(not main._pause_ui.visible)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_back()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_back()

# ---------------- Building blocks ----------------
func _px(v: float) -> int:
	return roundi(v * _k)

func _box(bg: Color, border: Color, pad: float = 12.0) -> StyleBoxFlat:
	return Look.box(bg, border, _k, pad, false)

func _label(text: String, size: float, color: Color = TEXT) -> Label:
	return Look.label(text, size, color, _k)

func _stack(vertical: bool, gap: float) -> BoxContainer:
	var b: BoxContainer = VBoxContainer.new() if vertical else HBoxContainer.new()
	b.add_theme_constant_override("separation", _px(gap))
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

func _button(text: String, size: float, solid: bool = false) -> Button:
	return Look.button(text, size, solid, _k)

# A button with a title and a subtitle.
func _card(title: String, sub: String, solid: bool = false) -> Array:
	var b := _button("", 20, solid)
	var v := _stack(true, -2)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = _px(16) # side padding only: top and bottom padding pushed the text out of short cards
	v.offset_right = -_px(10)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var t := _label(title, 19, Look.INK if solid else TEXT)
	var s := _label(sub, 13, Look.INK if solid else SUB)
	for l: Label in [t, s]:
		l.clip_text = true
		v.add_child(l)
	b.add_child(v)
	return [b, t, s]

func _gap() -> Control:
	var c := Control.new()
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

# A page over the showroom: shades = [from corner, to corner, strength]. Returns [page, content].
func _screen(shades: Array) -> Array:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	for d: Array in shades:
		root.add_child(Look.shade(d[0], d[1], d[2]))
	var margin := Look.margin(_k)
	root.add_child(margin)
	return [root, margin]

# ---------------- The showroom behind every page ----------------
func _build_stage() -> void:
	_stage = SubViewportContainer.new()
	_stage.stretch = true
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.gui_input.connect(func(e: InputEvent): # swipe to turn the car
		if page == "garage" and _move and not _move.is_running() and e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_car_holder.rotation.y += e.relative.x * 4.0 / _stage.size.x
			_awake = STILL)
	add_child(_stage)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.handle_input_locally = false
	_stage.add_child(vp)
	_stage.resized.connect(func(): _awake = STILL)
	var room: Node3D = load("res://assets/garage.glb").instantiate() # models/garage.py; its light is in the texture
	for mi: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
		var m := mi.get_active_material(0) as BaseMaterial3D
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if mi.name == "Floor" and Gfx.high():
			var glass := ShaderMaterial.new()
			glass.shader = Shader.new()
			glass.shader.code = FLOOR
			glass.set_shader_parameter("baked", m.albedo_texture)
			mi.material_override = glass
			_room.append(glass)
		else:
			_room.append(m)
	vp.add_child(room)
	if Gfx.high(): # the room once more, upside down under the floor
		var under: Node3D = room.duplicate()
		under.find_child("Floor", true, false).free()
		under.scale.y = -1.0
		vp.add_child(under)
	for d: Array in [[Vector3(-50, -35, 0), 1.9], [Vector3(-40, 140, 0), 1.3]]:
		for side: int in ([1, -1] if Gfx.high() else [1]): # -1: from below, for the mirrored car
			var light := DirectionalLight3D.new()
			light.rotation_degrees = d[0] * Vector3(side, 1, 1)
			light.light_energy = d[1]
			light.light_cull_mask = 1 if side > 0 else 2
			_lamps[light] = d[1]
			vp.add_child(light)
	var env := Environment.new()
	_env = env
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0b0d12")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.64, 0.75)
	env.ambient_light_energy = 0.4
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.sky = _studio()
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var shadow := MeshInstance3D.new() # the baked room knows nothing of the car
	var q := PlaneMesh.new()
	q.size = Vector2(3.0, 6.2)
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0, 0, 0, 0.85), Color(0, 0, 0, 0.7), Color(0, 0, 0, 0)])
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_texture = tex
	sm.render_priority = 1 # over the floor, which is see-through too
	q.material = sm
	shadow.mesh = q
	shadow.position.y = 0.015
	_car_holder = Node3D.new()
	_car_holder.add_child(shadow)
	vp.add_child(_car_holder)
	_cam = Camera3D.new()
	vp.add_child(_cam)
	_light(1.0) # the room's material outlives a scene: it may have been left dark

# What the paint mirrors: a dark hall, one long softbox along each side of the car, thinner tubes above them.
func _studio() -> Sky:
	var img := Image.create(256, 128, false, Image.FORMAT_RGBF)
	img.fill(Color(0.045, 0.05, 0.065))
	img.fill_rect(Rect2i(0, 54, 256, 10), Color(0.15, 0.125, 0.1))
	for x: int in [64, 192]: # left and right of the car; 0 and 128 are its tail and its nose
		img.fill_rect(Rect2i(x - 38, 30, 76, 7), Color(4.2, 4.4, 4.8))
		img.fill_rect(Rect2i(x - 30, 14, 60, 3), Color(2.4, 2.4, 2.5))
	for x: int in [18, 110, 134, 226]:
		img.fill_rect(Rect2i(x, 34, 5, 22), Color(2.6, 2.7, 3.0))
	for y in range(64, 128): # the polished floor shows it all again, darker
		for x in 256:
			img.set_pixel(x, y, img.get_pixel(x, 127 - y) * 0.3)
	var mat := PanoramaSkyMaterial.new()
	mat.panorama = ImageTexture.create_from_image(img)
	var sky := Sky.new()
	sky.sky_material = mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256 if Gfx.high() else Sky.RADIANCE_SIZE_128
	return sky

func _light(v: float) -> void: # 0 dark, 1 all lamps on
	_awake = STILL
	for m in _room:
		if m is ShaderMaterial:
			m.set_shader_parameter("lit", v)
		else:
			(m as BaseMaterial3D).albedo_color = Color(v, v, v)
	for l: DirectionalLight3D in _lamps:
		l.light_energy = _lamps[l] * v
	_env.ambient_light_energy = 0.4 * v
	_env.background_energy_multiplier = v

func lights_on() -> void: # intro.gd, as it fades: the tubes catch at the second try
	_light(0.02)
	_start.modulate.a = 0.0 # its name would show through the opening's own
	var t := create_tween()
	t.tween_property(_start, "modulate:a", 1.0, 0.5).set_delay(0.55)
	t = create_tween()
	t.tween_interval(0.35)
	var from := 0.02
	for d: Array in [[0.55, 0.04], [0.08, 0.1], [0.7, 0.05], [0.25, 0.09], [1.0, 0.45]]:
		t.tween_method(_light, from, d[0], d[1])
		from = d[0]

func _process(delta: float) -> void:
	_awake -= delta
	var vp: SubViewport = _stage.get_child(0)
	var mode := SubViewport.UPDATE_WHEN_VISIBLE if visible and _awake > 0.0 else SubViewport.UPDATE_DISABLED
	if vp.render_target_update_mode != mode:
		vp.render_target_update_mode = mode

func _look_at(shot: String) -> void:
	_awake = STILL
	var d: Array = SHOTS[shot]
	var bike: bool = Car.spec_of(Car.pick()).style == "BIKE"
	if bike and shot == "menu":
		d = [Vector3(-5.2, 1.55, 6.85), Vector3(0, 0.87, 0), 35.0, Vector2(-0.99, -0.22), 0.0]
	elif bike and shot in TABS:
		d = [Vector3(-5.8, 2.05, 3.6), Vector3(0, 1.0, 0), 38.0, Vector2(0.08, -0.28), 0.0]
	var at := Transform3D(Basis.IDENTITY, d[0]).looking_at(d[1])
	if _move:
		_move.kill()
	if _cam.transform == Transform3D.IDENTITY: # the first page: no flight
		_cam.transform = at
		_cam.fov = d[2]
		_cam.h_offset = d[3].x
		_cam.v_offset = d[3].y
		_car_holder.rotation.y = d[4]
		return
	_move = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_move.tween_property(_cam, "transform", at, 0.7)
	_move.tween_property(_cam, "fov", d[2], 0.7)
	_move.tween_property(_cam, "h_offset", d[3].x, 0.7)
	_move.tween_property(_cam, "v_offset", d[3].y, 0.7)
	_move.tween_property(_car_holder, "rotation:y", d[4], 0.7)

func _tab_shot() -> String:
	return "engine_rear" if _tab == "engine" and Car.spec_of(Car.pick()).model.get_file() in ["f1_car.glb", "baaz.glb", "shikra.glb"] else _tab

func _tune() -> Dictionary: # of the car on show
	return _trial if _trial else Tuning.of(Car.pick())

func _show_car(i: int) -> void:
	_awake = STILL
	if _shown != i: # another car: the lights run over it once, nose to tail
		_shown = i
		if _sweep:
			_sweep.kill()
		_env.sky_rotation.y = 1.5
		_sweep = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_sweep.tween_property(_env, "sky_rotation:y", 0.0, SWEEP)
	if _car_holder.get_child_count() > 1:
		_car_holder.get_child(1).free()
	var tune := _tune()
	var spec := Tuning.tuned(Car.spec_of(i), tune)
	_loaded = [load(spec.model)]
	if spec.style != "BIKE":
		_loaded.append(load("res://assets/parts/" + spec.model.get_file()))
	var model: Node3D = _loaded[0].instantiate()
	_car_holder.add_child(model)
	var bike: bool = spec.style == "BIKE"
	_car_holder.get_child(0).scale = Vector3(0.46, 1, 0.76) if bike else Vector3.ONE
	if bike:
		model.find_child("Rider*", true, false).visible = false
		model.find_child("Gloves*", true, false).visible = false
		model.scale *= 1.84
	Tuning.dress(model, spec, tune)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count() if mi.mesh else 0:
			var m := mi.get_active_material(s) as BaseMaterial3D
			if m and m.resource_name in Tuning.BODY_PAINT:
				Car.shine(m, false, spec.metal)
	if Gfx.high(): # its image in the floor
		var twin: Node3D = model.duplicate()
		for mi: MeshInstance3D in twin.find_children("*", "MeshInstance3D", true, false):
			mi.layers = 2
			for s in mi.mesh.get_surface_count() if mi.mesh else 0:
				var m := mi.get_active_material(s) as BaseMaterial3D
				if m and m.metallic > 0.3: # metal only mirrors, and from down there it sees a dark floor
					m = m.duplicate()
					m.metallic = 0.3
					mi.set_surface_override_material(s, m)
		var flip := Transform3D(Basis.from_scale(Vector3(1, -1, 1)), Vector3.ZERO)
		twin.transform = model.transform.affine_inverse() * flip * model.transform
		model.add_child(twin)

# ---------------- Pages ----------------
func _build_start() -> Control:
	var s := _screen([[Vector2(0, 0), Vector2(0.62, 0.62), 0.95], [Vector2(0, 1), Vector2(0.5, 0.5), 0.8]])
	var col := _stack(true, 14) # the name at the top, the button at the bottom: the car stands between them
	s[1].add_child(col)
	col.add_child(Look.logo(56, _k))
	col.add_child(_gap())
	col.add_child(_label("From the desert to the snows of Hunza", 17))
	_start_btn = _button("START ENGINE", 25, true)
	_start_btn.custom_minimum_size = Vector2(_px(250), _px(58))
	_start_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_start_btn.pressed.connect(open.bind("menu"))
	col.add_child(_start_btn)
	return s[0]

func _build_menu() -> Control:
	var s := _screen([[Vector2(0, 0.5), Vector2(0.55, 0.5), 0.88], [Vector2(0, 0), Vector2(0.4, 0.45), 0.9], [Vector2(1, 1), Vector2(0.75, 0.6), 0.8]])
	var row := _stack(false, 12)
	s[1].add_child(row)
	var left := _stack(true, 8)
	left.custom_minimum_size.x = _px(262)
	row.add_child(left)
	left.add_child(Look.logo(25, _k))
	left.add_child(_gap())
	var road := _card("LONG DRIVE", "The real road, as far as you like", true)
	_long_btn = road[0]
	_long_btn.custom_minimum_size.y = _px(50)
	_long_btn.pressed.connect(open.bind("long"))
	left.add_child(_long_btn)
	var cards: Array[Button] = []
	for d: Array in [["STORY", "", false, 48], ["FREE DRIVE", "City, desert, north, Islamabad", false, 44], ["DELIVERY", "", false, 44], ["MULTIPLAYER", "Same Wi-Fi or hotspot", false, 44], ["GARAGE", "Cars, bikes and upgrades", false, 44]]:
		var c := _card(d[0], d[1], d[2])
		c[0].custom_minimum_size.y = _px(d[3])
		left.add_child(c[0])
		cards.append(c[0])
		if d[0] == "STORY":
			_story_title = c[1]
			_story_sub = c[2]
		elif d[0] == "DELIVERY":
			_delivery_sub = c[2]
	_story_btn = cards[0]
	_free_btn = cards[1]
	_delivery_btn = cards[2]
	_net_btn = cards[3]
	_garage_btn = cards[4]
	_story_btn.pressed.connect(_drive.bind("story"))
	_free_btn.pressed.connect(open.bind("free"))
	_delivery_btn.pressed.connect(_drive.bind("delivery"))
	_net_btn.pressed.connect(open.bind("mp"))
	_garage_btn.pressed.connect(open.bind("garage"))
	row.add_child(_gap())
	var right := _stack(true, 6)
	right.alignment = BoxContainer.ALIGNMENT_END
	right.custom_minimum_size.x = _px(205)
	row.add_child(right)
	_settings_btn = _button("SETTINGS", 16)
	_settings_btn.custom_minimum_size = Vector2(_px(120), _px(44))
	_settings_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_settings_btn.pressed.connect(open.bind("settings"))
	right.add_child(_settings_btn)
	_vehicle_switch = _button("BIKES", 16, true)
	_vehicle_switch.custom_minimum_size = Vector2(_px(120), _px(44))
	_vehicle_switch.size_flags_horizontal = Control.SIZE_SHRINK_END
	_vehicle_switch.pressed.connect(func():
		if Car.spec_of(Car.pick()).style == "BIKE":
			_last_bike = Car.pick()
			Car.set_pick(_last_car)
		else:
			_last_car = Car.pick()
			Car.set_pick(_last_bike if _last_bike >= 0 else Car.garage().back())
		_refresh()
		_look_at("menu"))
	right.add_child(_vehicle_switch)
	right.add_child(_gap())
	_car_title(right, 26)
	right.add_child(_picker()[0])
	return s[0]

# FREE DRIVE: which map.
func _build_free() -> Control:
	var s := _screen([[Vector2(0, 0.5), Vector2(0.6, 0.5), 0.88], [Vector2(0, 0), Vector2(0.4, 0.45), 0.9]])
	var col := _stack(true, 10)
	s[1].add_child(col)
	col.add_child(_label("FREE DRIVE", 34))
	col.add_child(_gap())
	var cards: Array[Button] = []
	for d: Array in [["CITY", "Streets, highway and mountain"], ["DESERT", "Old town, dunes, canyon, oasis"], ["NORTHERN ROAD", "Highway, three mountains, desert road"], ["ISLAMABAD TO HUNZA", "Motorway, Murree, Naran, Babusar, Passu"]]:
		var c := _card(d[0], d[1], d[0] == "DESERT")
		c[0].custom_minimum_size = Vector2(_px(300), _px(52))
		c[0].size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		col.add_child(c[0])
		cards.append(c[0])
	_city_btn = cards[0]
	_desert_btn = cards[1]
	_city_btn.pressed.connect(_drive.bind(""))
	_desert_btn.pressed.connect(_drive.bind("", "desert"))
	_north_btn = cards[2]
	_north_btn.pressed.connect(_drive.bind("", "north"))
	_isb_btn = cards[3]
	_isb_btn.pressed.connect(open.bind("pak"))
	col.add_child(_gap())
	var back := _button("BACK", 17)
	back.custom_minimum_size = Vector2(_px(120), _px(44))
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(_back)
	col.add_child(back)
	return s[0]

func _build_pak() -> Control: # where on the way from Islamabad to the north to begin
	var s := _screen([[Vector2(0, 0.5), Vector2(0.6, 0.5), 0.88], [Vector2(0, 0), Vector2(0.4, 0.45), 0.9]])
	var col := _stack(true, 10)
	s[1].add_child(col)
	col.add_child(_label("ISLAMABAD TO HUNZA", 30))
	col.add_child(_label("One road, 113 km. Start anywhere, drive on through the tunnels.", 14, SUB))
	col.add_child(_gap())
	var grid := GridContainer.new()
	grid.columns = 3
	for side in ["h_separation", "v_separation"]:
		grid.add_theme_constant_override(side, _px(8))
	col.add_child(grid)
	for nm: String in ["islamabad"] + Pak.ORDER:
		var b := _button(Pak.Places.PLACES[nm].title if nm in Pak.ORDER else "ISLAMABAD", 16)
		b.custom_minimum_size = Vector2(_px(148), _px(48))
		b.pressed.connect(_drive.bind("", nm))
		grid.add_child(b)
		_pak_btns[nm] = b
	col.add_child(_gap())
	var back := _button("BACK", 17)
	back.custom_minimum_size = Vector2(_px(120), _px(44))
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(_back)
	col.add_child(back)
	return s[0]

func _build_long() -> Control: # LONG DRIVE: which city to drive to, or on from where one was
	var s := _screen([[Vector2(0, 0.5), Vector2(0.6, 0.5), 0.88], [Vector2(0, 0), Vector2(0.4, 0.45), 0.9]])
	var col := _stack(true, 10)
	s[1].add_child(col)
	col.add_child(_label("LONG DRIVE", 34))
	col.add_child(_label("Every kilometre is a real one. Stop anywhere and go on from there next time.", 14, SUB))
	var on := _card("CONTINUE", "", true)
	_go_on = on[0]
	_go_on_sub = on[2]
	_go_on.custom_minimum_size = Vector2(_px(256), _px(50))
	_go_on.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_go_on.pressed.connect(func() -> void:
		var was := Long.kept()
		_far_drive(was.goal, was.m, was.way))
	var first := _stack(false, 8)
	col.add_child(first)
	first.add_child(_go_on)
	_begin_btn = _button("", 16)
	_begin_btn.custom_minimum_size = Vector2(_px(256), _px(50))
	_begin_btn.pressed.connect(func() -> void: _begin_in((_begin + 1) % Long.STARTS.size()))
	first.add_child(_begin_btn)
	var grid := GridContainer.new()
	grid.columns = 3
	for side in ["h_separation", "v_separation"]:
		grid.add_theme_constant_override(side, _px(8))
	col.add_child(grid)
	for t: Array in Long.TOWNS:
		if t[1] > 0.0 and t[2]:
			var c := _card(t[0], "")
			c[0].custom_minimum_size = Vector2(_px(168), _px(45))
			c[0].pressed.connect(func() -> void:
				var a := Long.town(Long.STARTS[_begin])
				var b := Long.town(_goal_text[t[0]][0].text)
				_far_drive(_goal_text[t[0]][0].text, a if a > 0.0 else -1.0, signf(b - a)))
			grid.add_child(c[0])
			_goal_btns[t[0]] = c[0]
			_goal_text[t[0]] = [c[1], c[2]]
	_begin_in(0)
	col.add_child(_gap())
	var back := _button("BACK", 17)
	back.custom_minimum_size = Vector2(_px(120), _px(44))
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(_back)
	col.add_child(back)
	return s[0]

func _begin_in(k: int) -> void:
	_begin = k
	var here: String = Long.STARTS[k]
	_begin_btn.text = "START IN: %s  >" % here
	for nm: String in _goal_text: # who starts there can go back to Islamabad instead
		var to := "ISLAMABAD" if nm == here else nm
		_goal_text[nm][0].text = to
		_goal_text[nm][1].text = Long.far(absf(Long.town(to) - Long.town(here)))

func _far_drive(to: String, m: float, way: float) -> void: # m from Islamabad, below 0: from the city itself
	Long.goal = to
	Long.from = m
	Long.facing = way
	_drive("", Long.place_at(m) if m >= 0.0 else "islamabad", true)

func _car_title(to: BoxContainer, size: float) -> void:
	var count := _label("", 14, AMBER)
	to.add_child(count)
	_counts.append(count)
	var l := _label("", size)
	to.add_child(l)
	_names.append(l)

func _stat_panel() -> Control:
	var col := _stack(true, 3)
	for n in ["Speed", "Power", "Brakes", "Grip", "Off-road"]:
		var line := _stack(false, 4)
		var name_l := _label(n, 12, SUB)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name_l)
		var value := _label("", 12)
		line.add_child(value)
		col.add_child(line)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size.y = _px(4)
		for d: Array in [["background", Color(1, 1, 1, 0.16)], ["fill", AMBER]]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = d[1]
			bar.add_theme_stylebox_override(d[0], sb)
		col.add_child(bar)
		_stats.append([value, bar])
	return col

# "<" and ">": returns [row, ">" button].
func _picker() -> Array:
	var row := _stack(false, 8)
	var buttons: Array[Button] = []
	for step: int in [-1, 1]:
		var b := _button("◀" if step < 0 else "▶", 18)
		b.custom_minimum_size = Vector2(_px(58), _px(44))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			_trial = {}
			Car.set_pick(Car.next_pick(step))
			_refresh()
			if page == "garage":
				_look_at(_tab_shot()))
		row.add_child(b)
		buttons.append(b)
	return [row, buttons[1]]

func _build_garage() -> Control:
	var s := _screen([[Vector2(0, 0.5), Vector2(0.38, 0.5), 0.85], [Vector2(0.5, 1), Vector2(0.5, 0.6), 0.85], [Vector2(0.5, 0), Vector2(0.5, 0.3), 0.8]])
	var row := _stack(false, 14)
	s[1].add_child(row)
	var left := _stack(true, 6)
	left.custom_minimum_size.x = _px(140)
	row.add_child(left)
	var back := _button("◀ BACK", 16)
	back.custom_minimum_size.y = _px(42)
	back.pressed.connect(open.bind("menu"))
	left.add_child(back)
	left.add_child(_gap())
	for part: String in TABS:
		var b := _button(TABS[part], 16)
		b.custom_minimum_size.y = _px(42)
		b.pressed.connect(func():
			_tab = part
			_refresh()
			_look_at(_tab_shot()))
		left.add_child(b)
		_tabs[part] = b
	var mid := _stack(true, 8)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(mid)
	var top := _stack(false, 12)
	mid.add_child(top)
	var pick := _picker()
	_garage_next = pick[1]
	for b: Button in pick[0].get_children():
		b.custom_minimum_size.x = _px(50)
	var plate := PanelContainer.new() # between the arrows and always as wide, so they stay under the thumb
	plate.add_theme_stylebox_override("panel", Look.box(SLATE, EDGE, _k, 6))
	plate.custom_minimum_size.x = _px(204)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := _stack(true, -4)
	_car_title(title, 21)
	for l: Label in title.get_children():
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plate.add_child(title)
	pick[0].add_child(plate)
	pick[0].move_child(plate, 1)
	pick[0].size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top.add_child(pick[0])
	top.add_child(_gap())
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(SLATE, EDGE, 8))
	panel.custom_minimum_size.x = _px(168)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_stat_panel())
	top.add_child(panel)
	mid.add_child(_gap())
	var line := _stack(false, 12)
	mid.add_child(line)
	_effect = _label("", 15, SUB)
	_effect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_effect)
	_save = _button("SAVE", 16, true)
	_save.custom_minimum_size = Vector2(_px(110), _px(42))
	_save.pressed.connect(func():
		for part: String in _trial:
			Tuning.fit(Car.pick(), part, _trial[part])
		_trial = {}
		_refresh()
		_garage_next.grab_focus())
	line.add_child(_save)
	_options = _stack(false, 7)
	_options.custom_minimum_size.y = _px(54)
	mid.add_child(_options)
	return s[0]

func _fill_options() -> void:
	var bike: bool = Car.spec_of(Car.pick()).style == "BIKE"
	if bike and _tab not in ["engine", "brakes", "paint"]:
		_tab = "engine"
	for part in _tabs:
		_tabs[part].visible = not bike or part in ["engine", "brakes", "paint"]
		Look.paint(_tabs[part], part == _tab, _k)
	for c in _options.get_children():
		_options.remove_child(c)
		c.queue_free()
	var tune := _tune()
	for i in Tuning.PARTS[_tab].size():
		var swatch: bool = _tab == "paint" and i > 0
		var b := _button("" if swatch else Tuning.PARTS[_tab][i], 15, tune[_tab] == i)
		b.tooltip_text = Tuning.PARTS[_tab][i]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if swatch:
			var chip := Panel.new()
			chip.add_theme_stylebox_override("panel", _box(Tuning.PAINTS[i], Color(1, 1, 1, 0.35))) # the edge shows BLACK
			chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			chip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, _px(6))
			b.add_child(chip)
		b.pressed.connect(func():
			_trial = _tune().duplicate()
			_trial[_tab] = i
			if _trial == Tuning.of(Car.pick()):
				_trial = {}
			_refresh()
			_options.get_child(i).grab_focus())
		_options.add_child(b)
	var n: int = tune[_tab]
	var text: String = Tuning.PARTS[_tab][n]
	if n and _tab == "engine":
		text += "   +%d%% power   +%d%% top speed" % [roundi(Tuning.POWER[n] * 100 - 100), roundi(Tuning.TOP[n] * 100 - 100)]
	elif n and _tab == "brakes":
		text += "   +%d%% braking" % roundi(Tuning.BRAKE[n] * 100 - 100)
	elif _tab not in ["engine", "brakes"]:
		text += "   looks only"
	_effect.text = text
	_save.disabled = _trial.is_empty()
	_save.text = "SAVED" if _save.disabled else "SAVE"

func _refresh() -> void:
	var i: int = Car.pick()
	var spec := Tuning.tuned(Car.spec_of(i), _tune())
	_show_car(i)
	_vehicle_switch.text = "CARS" if spec.style == "BIKE" else "BIKES"
	for l in _names:
		l.text = spec.name
	for l in _counts:
		l.text = "%s  ·  %02d / %02d" % [spec.style, Car.garage().find(i) + 1, Car.garage().size()]
	# Full bars are the best car with everything fitted.
	# top_kmh is where the drive fades to nothing; the body's damping (0.1 /s) holds the car below that (drive_test measures it).
	var top: float = spec.top_kmh / (1.0 + 0.01 * spec.top_kmh / 3.6 / (2.0 * spec.force / spec.mass))
	var share := [top / 425.0, spec.force / spec.mass / 9.1, spec.brake / spec.mass / 0.056, (spec.grip_front + spec.grip_rear) * 0.5 / 3.15, spec.gravel_grip]
	for k in _stats.size():
		_stats[k][0].text = "%d km/h" % roundi(top) if k == 0 else "%.1f" % minf(share[k] * 10.0, 10.0)
		_stats[k][1].value = share[k] * 100.0
	_fill_options()
	var job := Delivery.next_job()
	_delivery_sub.text = "Job %d · %s" % [job + 1, Delivery.JOBS[job].name]
	var next := _next_chapter()
	var done := next >= Story.CHAPTERS.size()
	_story_btn.disabled = done
	_story_title.text = "STORY COMPLETE" if done else "▶ STORY  %d/%d" % [next + 1, Story.CHAPTERS.size()]
	_story_sub.text = "Season 2 coming soon" if done else str(Story.CHAPTERS[next]["title"]).get_slice(" - ", 1).capitalize()
	_story_title.add_theme_color_override("font_color", SUB if done else TEXT)
