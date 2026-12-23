extends CanvasLayer
# Start screen and main menu, drawn over the loaded game (which stays paused underneath). Also owns the back button.

const Car := preload("res://scripts/car.gd")
const Story := preload("res://scripts/story.gd")
const Delivery := preload("res://scripts/delivery.gd")
const Room := preload("res://scripts/room.gd")
const NetMenu := preload("res://scripts/net_menu.gd")

const AMBER := Color("e0ac4c")
const SLATE := Color("141a29")
const EDGE := Color(1, 1, 1, 0.09)
const TEXT := Color("eef2f8")
const SUB := Color("aeb8ca")
const INK := Color("141021")

static var page := "start" # "start", "menu", "garage", "mp", "room" or "" (driving); static so it survives a scene reload
static var mode := "story" # what DRIVE started: "story", "delivery", "net" or "" (free drive)

var main: Node
var _k := 1.0 # the design is 390 high
var _start: Control
var _menu: Control
var _start_btn: Button
var _story_btn: Button
var _free_btn: Button
var _delivery_btn: Button
var _delivery_sub: Label
var _story_title: Label
var _story_sub: Label
var _progress: ProgressBar
var _progress_text: Label
var _car_name: Label
var _car_count: Label
var _stats: Array = [] # [value label, bar] for speed, grip, off-road
var _car_holder: Node3D
var _garage: Control
var _garage_btn: Button
var _garage_next: Button
var _garage_name: Label
var _garage_count: Label
var _garage_holder: Node3D
var net_menu := NetMenu.new()
var _net_btn: Button
var _bold := FontVariation.new()

func setup(m: Node) -> void:
	main = m
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	_bold.base_font = ThemeDB.fallback_font
	_bold.variation_embolden = 0.6
	_k = maxf(get_viewport().get_visible_rect().size.y, 360.0) / 390.0
	_start = _build_start()
	_menu = _build_menu()
	_garage = _build_garage()
	add_child(net_menu)
	net_menu.setup(self)
	open(page)

func open(p: String) -> void:
	page = p
	visible = p != ""
	_start.visible = p == "start"
	_menu.visible = p == "menu"
	_garage.visible = p == "garage"
	if p != "" and p != "room":
		Room.drop()
	main.end_race()
	net_menu.show_page(p)
	if p == "":
		main.roam = mode == "" and main.open_world
		main._restart()
		if mode == "net":
			main.start_race()
		elif mode != "":
			_add_story()
		return
	main._set_paused(true)
	main._pause_ui.visible = false
	if p == "menu":
		_refresh()
		(_free_btn if _story_btn.disabled else _story_btn).grab_focus()
	elif p == "garage":
		_refresh()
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
func _drive(what: String) -> void:
	var reload: bool = what == "net" or mode == "net" or main.car.spec.name != Car.CARS[Car.pick()].name
	mode = what
	var next := _next_chapter()
	if what != "story" or next < Story.CHAPTERS.size():
		var map_name: String = Story.CHAPTERS[next]["map"] if what == "story" else "open"
		if (map_name == "open") != main.open_world:
			var cfg := ConfigFile.new()
			cfg.set_value("map", "name", map_name)
			cfg.save(Story.MAP_FILE)
			reload = true
	if reload:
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
	elif page == "garage" or page == "mp":
		open("menu")
	elif page == "room":
		open("mp")
	elif main.story and main.story._card:
		open("menu")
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
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(maxi(1, _px(1)))
	s.set_corner_radius_all(_px(14))
	s.set_content_margin_all(_px(pad))
	return s

func _label(text: String, size: float, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _bold)
	l.add_theme_font_size_override("font_size", _px(size))
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _stack(vertical: bool, gap: float) -> BoxContainer:
	var b: BoxContainer = VBoxContainer.new() if vertical else HBoxContainer.new()
	b.add_theme_constant_override("separation", _px(gap))
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

func _button(text: String, size: float, solid: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", _bold)
	b.add_theme_font_size_override("font_size", _px(size))
	var bg := AMBER if solid else SLATE
	b.add_theme_stylebox_override("normal", _box(bg, AMBER if solid else EDGE))
	b.add_theme_stylebox_override("hover", _box(bg.lightened(0.08), AMBER))
	b.add_theme_stylebox_override("pressed", _box(bg.darkened(0.2), AMBER))
	b.add_theme_stylebox_override("disabled", _box(Color(SLATE, 0.6), EDGE))
	var focus := _box(Color.TRANSPARENT, TEXT)
	focus.draw_center = false
	b.add_theme_stylebox_override("focus", focus)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, INK if solid else TEXT)
	b.add_theme_color_override("font_disabled_color", SUB.darkened(0.2))
	return b

# A button with a title and a subtitle.
func _card(title: String, sub: String, solid: bool = false) -> Array:
	var b := _button("", 20, solid)
	var v := _stack(true, 2)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = _px(12) # side padding only: top and bottom padding pushed the text out of short cards
	v.offset_right = -_px(8)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var t := _label(title, 18 if solid else 21, INK if solid else TEXT)
	var s := _label(sub, 14, INK if solid else SUB)
	for l: Label in [t, s]:
		l.clip_text = true
		v.add_child(l)
	b.add_child(v)
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return [b, t, s]

func _bar(height: float) -> ProgressBar:
	var p := ProgressBar.new()
	p.show_percentage = false
	p.custom_minimum_size.y = _px(height)
	var back := _box(Color("05070c"), Color(1, 1, 1, 0.14), 0)
	var fill := _box(AMBER, AMBER, 0)
	for s: StyleBoxFlat in [back, fill]:
		s.set_corner_radius_all(_px(height * 0.5))
	p.add_theme_stylebox_override("background", back)
	p.add_theme_stylebox_override("fill", fill)
	return p

func _gradient(colors: PackedColorArray, radial: bool) -> TextureRect:
	var g := Gradient.new()
	g.colors = colors
	g.offsets = PackedFloat32Array([0.0, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL if radial else GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0.5, 0.5) if radial else Vector2.ZERO
	tex.fill_to = Vector2(1.0, 0.5) if radial else Vector2(0, 1)
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

# Full-screen page: navy gradient, amber glow at `glow` (screen fraction), faint speed lines. Returns [page, content].
func _screen(glow: Vector2) -> Array:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var bg := _gradient(PackedColorArray([Color("0b1020"), Color("070a12")]), false)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var warm := _gradient(PackedColorArray([Color(0.91, 0.55, 0.2, 0.28), Color(0.91, 0.55, 0.2, 0.0)]), true)
	warm.anchor_left = glow.x - 0.3
	warm.anchor_right = glow.x + 0.3
	warm.anchor_top = glow.y - 0.45
	warm.anchor_bottom = glow.y + 0.45
	root.add_child(warm)
	var lines := Control.new()
	lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.draw.connect(func():
		var h := lines.size.y
		for d: Array in [[0.0, 28.0], [0.08, 4.0], [0.62, 46.0], [0.71, 4.0]]:
			var x: float = lines.size.x * d[0]
			lines.draw_line(Vector2(x, h), Vector2(x + h * 0.82, 0), Color(1, 1, 1, 0.045), d[1] * _k, true))
	root.add_child(lines)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var safe := _safe_insets()
	for i in 4:
		margin.add_theme_constant_override(["margin_left", "margin_top", "margin_right", "margin_bottom"][i], _px(14) + int(safe[i]))
	root.add_child(margin)
	return [root, margin]

# Notches and rounded corners: only phones report a real safe area.
func _safe_insets() -> Array:
	if not OS.has_feature("mobile"):
		return [0, 0, 0, 0]
	var safe := DisplayServer.get_display_safe_area()
	var win := DisplayServer.window_get_size()
	return [maxi(safe.position.x, 0), maxi(safe.position.y, 0), maxi(win.x - safe.end.x, 0), maxi(win.y - safe.end.y, 0)]

# The real 3D car, turned to show its side, in its own little world.
func _car_view(fit: bool = true) -> Array:
	var box := SubViewportContainer.new()
	box.stretch = true
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_2X
	box.add_child(vp)
	var cam := Camera3D.new()
	# Keep the whole car in view: about 6.2 m across or 2.7 m high at this distance, whichever side is tighter.
	box.resized.connect(func():
		if not fit:
			return
		var wide := box.size.x > box.size.y * 2.3
		cam.keep_aspect = Camera3D.KEEP_HEIGHT if wide else Camera3D.KEEP_WIDTH
		cam.fov = 13.0 if wide else 29.0)
	cam.position = Vector3(9.0, 2.7, 5.6)
	cam.ready.connect(func(): cam.look_at(Vector3(0, 0.5, 0)))
	vp.add_child(cam)
	for d: Array in [[Vector3(-45, 40, 0), 1.6], [Vector3(-20, -120, 0), 0.8]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = d[0]
		light.light_energy = d[1]
		light.light_specular = 1.0 if d[1] > 1.0 else 0.0 # the low back light glares white off flat roofs
		vp.add_child(light)
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.6, 0.75)
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var holder := Node3D.new()
	vp.add_child(holder)
	return [box, holder, cam]

func _show_car(holder: Node3D, i: int) -> void:
	for c in holder.get_children():
		c.free()
	var spec: Dictionary = Car.spec_of(i)
	var model: Node3D = load(spec.model).instantiate()
	holder.add_child(model)
	if spec.paint == null:
		return
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as BaseMaterial3D
			if m and m.resource_name == "F1Red":
				m = m.duplicate()
				m.albedo_color = spec.paint
				mi.set_surface_override_material(s, m)

# ---------------- Pages ----------------
func _build_start() -> Control:
	var s := _screen(Vector2(0.5, 0.58))
	var col := _stack(true, 6)
	s[1].add_child(col)
	for d: Array in [["JUNOON ROAD", 62, TEXT], ["NOORABAD VALLEY", 18, AMBER]]:
		var l := _label(d[0], d[1], d[2])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(l)
	var view := _car_view()
	col.add_child(view[0])
	_show_car(view[1], Car.pick())
	_start_btn = _button("START ENGINE", 26, true)
	_start_btn.custom_minimum_size = Vector2(_px(240), _px(54))
	_start_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_start_btn.pressed.connect(open.bind("menu"))
	col.add_child(_start_btn)
	return s[0]

func _build_menu() -> Control:
	var s := _screen(Vector2(0.83, 0.45))
	var col := _stack(true, 12)
	s[1].add_child(col)

	var head := _stack(false, 8)
	head.custom_minimum_size.y = _px(46)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_child(_label("JUNOON", 28))
	head.add_child(_label("ROAD", 28, AMBER))
	col.add_child(head)

	var row := _stack(false, 12)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(row)
	var columns: Array[BoxContainer] = []
	for ratio in [268.0, 250.0, 270.0]:
		var c := _stack(true, 10)
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.size_flags_stretch_ratio = ratio
		columns.append(c)

	# left: modes. Settings is plan step 2.3.
	row.add_child(columns[0])
	var free := _card("SINGLE PLAYER", "Free drive · Noorabad city")
	_free_btn = free[0]
	_free_btn.pressed.connect(_drive.bind(""))
	columns[0].add_child(_free_btn)
	for d: Array in [["MULTIPLAYER", "Same Wi-Fi or hotspot"], ["GARAGE", "Zuki Motors"], ["SETTINGS", "Coming soon"]]:
		var card := _card(d[0], d[1])
		if d[0] == "GARAGE":
			_garage_btn = card[0]
			_garage_btn.pressed.connect(open.bind("garage"))
		elif d[0] == "MULTIPLAYER":
			_net_btn = card[0]
			_net_btn.pressed.connect(open.bind("mp"))
		else:
			card[0].disabled = true
			card[1].add_theme_color_override("font_color", SUB)
		columns[0].add_child(card[0])

	# middle: story
	row.add_child(columns[1])
	var cta := _card("CONTINUE STORY", "", true)
	_story_btn = cta[0]
	_story_title = cta[1]
	_story_sub = cta[2]
	_story_btn.size_flags_vertical = Control.SIZE_FILL
	_story_btn.custom_minimum_size.y = _px(110)
	_story_btn.pressed.connect(_drive.bind("story"))
	columns[1].add_child(_story_btn)
	var delivery := _card("DELIVERY", "")
	_delivery_btn = delivery[0]
	_delivery_sub = delivery[2]
	_delivery_btn.pressed.connect(_drive.bind("delivery"))
	columns[1].add_child(_delivery_btn)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(SLATE, EDGE))
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var pv := _stack(true, 8)
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	pv.add_child(_label("STORY PROGRESS", 17))
	_progress_text = _label("", 15, SUB)
	pv.add_child(_progress_text)
	_progress = _bar(8)
	_progress.max_value = Story.CHAPTERS.size()
	pv.add_child(_progress)
	panel.add_child(pv)
	columns[1].add_child(panel)

	# right: car picker
	var car_panel := PanelContainer.new()
	car_panel.add_theme_stylebox_override("panel", _box(SLATE, EDGE, 10))
	car_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	car_panel.size_flags_stretch_ratio = 270.0
	row.add_child(car_panel)
	car_panel.add_child(columns[2])
	columns[2].add_theme_constant_override("separation", _px(4))
	_car_name = _label("", 21)
	_car_name.clip_text = true
	columns[2].add_child(_car_name)
	var view := _car_view()
	_car_holder = view[1]
	columns[2].add_child(view[0])
	var pick := _picker()
	_car_count = pick[1]
	columns[2].add_child(pick[0])
	for n in ["Speed", "Grip", "Off-road"]:
		var line := _stack(false, 4)
		var name_l := _label(n, 13, SUB)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name_l)
		var value := _label("", 13)
		line.add_child(value)
		columns[2].add_child(line)
		var bar := _bar(6)
		columns[2].add_child(bar)
		_stats.append([value, bar])
	return s[0]

# "<  03 / 09  >": returns [row, count label, ">" button].
func _picker() -> Array:
	var row := _stack(false, 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var buttons: Array[Button] = []
	for step: int in [-1, 1]:
		var b := _button("<" if step < 0 else ">", 20)
		b.custom_minimum_size = Vector2(_px(44), _px(40))
		b.pressed.connect(func():
			Car.set_pick(posmod(Car.pick() + step, Car.CARS.size()))
			_refresh())
		row.add_child(b)
		buttons.append(b)
	var count := _label("", 15, SUB)
	count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(count)
	row.move_child(count, 1)
	return [row, count, buttons[1]]

# The baked Zuki Motors room (models/garage.py) with the chosen car in its 6 x 3 m space.
func _build_garage() -> Control:
	var s := _screen(Vector2(0.5, 0.5))
	var view := _car_view(false)
	var box: SubViewportContainer = view[0]
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	s[0].add_child(box)
	s[0].move_child(box, s[1].get_index()) # behind the buttons
	_garage_holder = view[1]
	_garage_holder.rotation_degrees.y = 62.0
	var room: Node3D = load("res://assets/garage.glb").instantiate()
	for mi: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
		(mi.get_active_material(0) as BaseMaterial3D).shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED # light is in the texture
	_garage_holder.get_parent().add_child(room)
	var cam: Camera3D = view[2] # same framing as the Blender preview at 16:9; wider phones see more of the sides
	cam.fov = 35.1
	cam.look_at_from_position(Vector3(0, 2.7, 9.2), Vector3(0, 1.25, -0.6)) # the camera is already in the tree here

	var col := _stack(true, 6)
	s[1].add_child(col)
	var top := _stack(false, 8)
	col.add_child(top)
	var back := _button("BACK", 18)
	back.custom_minimum_size = Vector2(_px(90), _px(44))
	back.pressed.connect(open.bind("menu"))
	top.add_child(back)
	_garage_name = _label("", 24)
	_garage_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_garage_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_garage_name)
	var balance := Control.new() # as wide as BACK, so the name sits in the middle
	balance.custom_minimum_size.x = back.custom_minimum_size.x
	top.add_child(balance)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(gap)
	var pick := _picker()
	_garage_count = pick[1]
	_garage_next = pick[2]
	col.add_child(pick[0])
	return s[0]

func _refresh() -> void:
	var i: int = Car.pick()
	var spec: Dictionary = Car.spec_of(i)
	_car_name.text = spec.name
	_car_count.text = "%02d / %02d" % [i + 1, Car.CARS.size()]
	_show_car(_car_holder, i)
	_garage_name.text = spec.name
	_garage_count.text = _car_count.text
	_show_car(_garage_holder, i)
	var grip: float = (spec.grip_front + spec.grip_rear) * 0.5 / 3.15 # 3.15 = the F1 cars, the grippiest
	# top_kmh is where the drive fades to nothing; air drag settles every car about 6.5 % below it (drive_test measures it).
	var values := [["%d km/h" % roundi(spec.top_kmh * 0.935), spec.top_kmh / 320.0], ["%d / 5" % roundi(grip * 5.0), grip],
		["%d%%" % roundi(spec.gravel_grip * 100.0), spec.gravel_grip]]
	for k in 3:
		_stats[k][0].text = values[k][0]
		_stats[k][1].value = values[k][1] * 100.0
	var job := Delivery.next_job()
	_delivery_sub.text = "Job %d · %s" % [job + 1, Delivery.JOBS[job].name]
	var next := _next_chapter()
	var done := next >= Story.CHAPTERS.size()
	_story_btn.disabled = done
	_story_title.text = "STORY COMPLETE" if done else "▶  CONTINUE STORY"
	_story_sub.text = "Season 2 coming soon" if done else "Chapter %d · %s" % [next + 1, str(Story.CHAPTERS[next]["title"]).get_slice(" - ", 1).capitalize()]
	_progress.value = mini(next, Story.CHAPTERS.size())
	_progress_text.text = "%d of %d chapters done" % [mini(next, Story.CHAPTERS.size()), Story.CHAPTERS.size()]
