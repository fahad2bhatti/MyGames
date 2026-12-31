extends Node
# The SETTINGS page, built from menu.gd's parts. Every choice is saved and works at once (settings.gd, gfx.gd).

const Settings := preload("res://scripts/settings.gd")
const Gfx := preload("res://scripts/gfx.gd")

const PERCENT := {"OFF": 0.0, "25%": 0.25, "50%": 0.5, "75%": 0.75, "100%": 1.0}

var page: Control
var rows := {}                 # title -> [getter, {value: its button}]
var engine := AudioStreamPlayer.new() # lets the player hear ENGINE VOLUME
var _menu: CanvasLayer
var _fade: Tween
var _shake: Button             # VIBRATION

func setup(menu: CanvasLayer) -> void:
	_menu = menu
	engine.bus = &"ENGINE"
	add_child(engine)
	var s: Array = menu._screen([[Vector2(0.5, 1), Vector2(0.5, -0.6), 0.95]])
	page = s[0]
	var col: BoxContainer = menu._stack(true, 12)
	s[1].add_child(col)
	var head: Array = menu.net_menu._head(col, "◀ BACK", "SETTINGS")
	_shake = menu._button("", 16) # up here: a fourth row does not fit, nor two buttons beside FRAME RATE
	_shake.custom_minimum_size.y = menu._px(52)
	_shake.pressed.connect(func():
		Settings.set_vibration(not Settings.vibration())
		_paint())
	head[0].add_child(_shake)
	if Gfx.top_rate() > 60:
		_row(head[0], "FRAME RATE", {"NORMAL": false, "%d FPS" % Gfx.top_rate(): true}, Gfx.fast, func(on: bool):
			Gfx.set_fast(on)
			Gfx.apply(menu.main)
			Gfx.ask_rate())
	var sides: BoxContainer = menu._stack(false, 28)
	sides.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(sides)
	var left := _side(sides)
	var first: BoxContainer = menu._stack(false, 14)
	left.add_child(first)
	_row(_side(first), "STEERING", {"BUTTONS": false, "TILT": true}, Settings.tilt, Settings.set_tilt)
	_row(_side(first), "SHOW FPS", {"ON": true, "OFF": false}, Settings.show_fps, Settings.set_show_fps)
	left.add_child(menu._label("Tilt: hold the phone like a steering wheel and turn it", 13, menu.SUB))
	left.add_child(menu._gap())
	_row(left, "SENSITIVITY", {"50%": 0.5, "75%": 0.75, "100%": 1.0, "125%": 1.25, "150%": 1.5}, Settings.sensitivity, Settings.set_sensitivity)
	left.add_child(menu._gap())
	_row(left, "GRAPHICS", {"AUTO": null, "HIGH": true, "LOW": false}, Gfx.choice, _set_high)
	var right := _side(sides)
	_row(right, "ENGINE VOLUME", PERCENT, Settings.engine_volume, func(v: float):
		Settings.set_engine_volume(v)
		_rev())
	right.add_child(menu._label(" ", 13)) # as high as the line about tilt, so the rows stay level
	right.add_child(menu._gap())
	_row(right, "EFFECTS VOLUME", PERCENT, Settings.effects_volume, Settings.set_effects_volume) # heard in the button's own click
	right.add_child(menu._gap())
	_row(right, "TRAFFIC", Gfx.TRAFFIC, Gfx.traffic, menu.main.set_traffic)

func show_page(p: String) -> void:
	page.visible = p == "settings"
	if page.visible:
		_paint()
		var first: Array = rows["STEERING"]
		first[1][first[0].call()].grab_focus()

func _side(to: BoxContainer) -> BoxContainer:
	var side: BoxContainer = _menu._stack(true, 5)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	to.add_child(side)
	return side

func _row(to: BoxContainer, title: String, choices: Dictionary, now: Callable, choose: Callable) -> void:
	to.add_child(_menu._label(title, 15, _menu.AMBER))
	var line: BoxContainer = _menu._stack(false, 7)
	to.add_child(line)
	var buttons := {}
	for text: String in choices:
		var b: Button = _menu._button(text, 16)
		b.custom_minimum_size.y = _menu._px(52)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			choose.call(choices[text])
			_paint())
		line.add_child(b)
		buttons[choices[text]] = b
	rows[title] = [now, buttons]

func _paint() -> void:
	_shake.text = "VIBRATION " + ("ON" if Settings.vibration() else "OFF")
	_menu.Look.paint(_shake, Settings.vibration(), _menu._k)
	rows["GRAPHICS"][1][null].text = "AUTO: " + ("HIGH" if Gfx.high() else "LOW") if Gfx.choice() == null else "AUTO"
	for title: String in rows:
		var now: Variant = rows[title][0].call()
		for v: Variant in rows[title][1]:
			_menu.Look.paint(rows[title][1][v], v == now, _menu._k)

func _set_high(on: Variant) -> void:
	var was := Gfx.high()
	Gfx.set_high(on) # also when it is the same: now it is the player's choice and a slow phone keeps it
	if Gfx.high() != was: # the materials are made with the map; menu.page is static, so this page comes back
		get_tree().paused = false
		get_tree().reload_current_scene()

func _rev() -> void: # a second of the chosen car's engine, as loud as at full throttle
	var sfx: Node = _menu.main.sfx
	engine.stream = (sfx._loops.engine_on_1 if sfx.spec.has("bands") else sfx._loops.engine_on).stream
	engine.volume_db = sfx.spec.db
	engine.play()
	if _fade:
		_fade.kill()
	_fade = create_tween()
	_fade.tween_property(engine, "volume_db", -60.0, 0.5).set_delay(0.6)
	_fade.tween_callback(engine.stop)
