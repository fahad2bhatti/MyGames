extends CanvasLayer
# What the app opens with: black, "Presented by FAHAD APPS" (the game loads behind it), then the car of the icon comes out of the
# dark, headlights first, and waits for a tap. Its pictures come from tools/make_logo.py.

const MAIN := "res://scenes/main.tscn"
const Look := preload("res://scripts/look.gd")
const Gfx := preload("res://scripts/gfx.gd")
const WET := "
shader_type canvas_item;
const float GROUND = 0.838; // where the car's lowest edge is in the pictures of make_logo.py
void fragment() { // below the car: the same picture upside down, fading out
	float deep = (UV.y - GROUND) / (1.0 - GROUND);
	if (deep > 0.0) {
		vec4 c = texture(TEXTURE, vec2(UV.x + sin(UV.y * 420.0) * 0.0015, GROUND - deep * 0.42)); // pressed flat, so the headlights get in
		COLOR = vec4(c.rgb, c.a * 0.5 * (1.0 - deep));
	}
}"

var credit: Control
var car: Control
var lights: TextureRect
var body: TextureRect
var glow: TextureRect
var tap: Label
var title: Control
var open := false # a tap starts the game
var _all := Control.new()
var _show: Tween

func _ready() -> void:
	if not OS.get_cmdline_user_args().is_empty(): # --selftest and the phone's test drives
		get_tree().change_scene_to_file.call_deferred(MAIN)
		return
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS # the menu pauses the game
	_build()
	_play()

func _build() -> void:
	var screen := get_viewport().get_visible_rect().size
	var k := minf(screen.y / 390.0, screen.x / 705.0)
	_full(_all, self)
	var black := ColorRect.new()
	black.color = Color.BLACK
	_full(black, _all)
	credit = Control.new()
	_full(credit, _all)
	var box := CenterContainer.new()
	_full(box, credit)
	var col := VBoxContainer.new()
	box.add_child(col)
	for d: Array in [["Presented by", 17, Look.SUB], ["FAHAD APPS", 40, Look.TEXT]]:
		var l := Look.label(d[0], d[1], d[2], k)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(l)
	if not Gfx._read("started", false): # the shaders are translated for this phone once: 40 s on a Mali-G52
		var l := Look.label("The first start takes longer: getting ready for your phone", 14, Look.SUB, k)
		_full(l, credit)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		l.offset_bottom = -30.0 * k - Look.insets()[3]
	car = Control.new()
	_full(car, _all)
	car.pivot_offset = screen * 0.5
	glow = _picture(_red())
	body = _picture(load("res://assets/logo/intro_car.png"))
	lights = _picture(load("res://assets/logo/intro_lights.png"))
	var wet := ShaderMaterial.new()
	wet.shader = Shader.new()
	wet.shader.code = WET
	for c: TextureRect in [body, lights]: # under the name, over the words
		c.material = wet
		c.anchor_top = 0.17
		c.anchor_bottom = 0.97
	title = CenterContainer.new()
	_all.add_child(title)
	title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 22.0 * k + Look.insets()[1]
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_child(Look.logo(44, k))
	tap = Look.label("TAP TO START", 22, Look.TEXT, k)
	_full(tap, _all)
	tap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tap.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	tap.offset_bottom = -30.0 * k - Look.insets()[3]
	for c: Control in [credit, glow, body, lights, title, tap]:
		c.modulate.a = 0.0

func _full(c: Control, to: Node) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	to.add_child(c)

func _picture(t: Texture2D) -> TextureRect:
	var r := TextureRect.new()
	r.texture = t
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_full(r, car)
	return r

func _red() -> Texture2D: # the light behind the car, as on the icon
	var g := Gradient.new()
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	g.colors = PackedColorArray([Color(0.66, 0.06, 0.08, 0.9), Color(0.32, 0.03, 0.04, 0.5), Color(0, 0, 0, 0)])
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 512
	t.height = 330
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.42)
	t.fill_to = Vector2(0.98, 0.42)
	return t

func _play() -> void:
	var tree := get_tree()
	await _fade(credit, 1.0, 0.9).finished
	var from := Time.get_ticks_msec()
	tree.current_scene = null # this one stays, over the game
	load("res://scripts/islamabad.gd").drive = randi_range(1, 1 << 30) # before the place of the last drive is built, for CONTINUE
	tree.change_scene_to_file(MAIN) # stands still for seconds: only words are on the screen
	while tree.current_scene == null or tree.current_scene.get("menu") == null or Time.get_ticks_msec() - from < 1300:
		await tree.process_frame
	for i in 20: # the first frames are slow, a fade would jump
		await tree.process_frame
	Gfx._write("started", true)
	await _fade(credit, 0.0, 0.8).finished
	open = true
	car.scale = Vector2.ONE * 1.07
	_show = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_show.tween_property(lights, "modulate:a", 1.0, 1.1).set_delay(0.3)
	_show.tween_property(glow, "modulate:a", 1.0, 2.8).set_delay(1.1)
	_show.tween_property(body, "modulate:a", 1.0, 2.6).set_delay(1.1)
	_show.tween_property(title, "modulate:a", 1.0, 1.2).set_delay(2.2)
	_show.tween_property(car, "scale", Vector2.ONE, 3.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await _show.finished
	_show = create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	_show.tween_property(tap, "modulate:a", 1.0, 0.9)
	_show.tween_property(tap, "modulate:a", 0.25, 0.9)

func _fade(c: Control, to: float, time: float) -> Tween:
	var t := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_property(c, "modulate:a", to, time)
	return t

func _input(event: InputEvent) -> void: # nothing gets through to the menu below
	if event.is_action(&"ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if open and event.is_pressed() and (event is InputEventScreenTouch or event is InputEventMouseButton or event is InputEventKey or event is InputEventJoypadButton):
		open = false
		get_tree().current_scene.menu.lights_on()
		_fade(_all, 0.0, 0.7).finished.connect(queue_free)
