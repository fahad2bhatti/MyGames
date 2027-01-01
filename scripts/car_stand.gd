extends Node3D
# A 4x4 stand beside the mountain road in LONG DRIVE: a board, and when the player stops beside it (within 25 m, slower
# than 2 m/s), a button to swap his car for an all-wheel-drive 4x4, or to take his own car back. The old number is kept
# in user://stand.cfg for the reload.

const Look := preload("res://scripts/look.gd")
const Car := preload("res://scripts/car.gd")
const FILE := "user://stand.cfg"
const RANGE := 25.0
const SLOW := 2.0
const OFFROAD := ["OFF-ROAD", "SUV"]

var road_i := 0                 # point of the road the stand stands beside
var button: Button              # TAKE A 4X4 / TAKE MY CAR BACK
var next_btn: Button            # NEXT: the other 4x4s
var _land: Node3D
var _main: Node
var _choices: Array[int] = []
var _choice := 0
var _built := false
var _taken := false             # the player drives a 4x4 he took here
var _old := -1
var _seen_pick := -1
var _was_here := false

func _init() -> void:
	# The buttons belong to main's HUD, not to this place: keep tending them even while another place is built.
	process_mode = Node.PROCESS_MODE_ALWAYS

func begin(land: Node3D) -> void:
	_land = land
	_main = land._main
	var a: int = land._open[0]
	var b: int = land._open[1]
	var at: int = clampi(a + (b - a) / 2, a + 10, b - 10)
	road_i = land._clear_view(land.room_at(at, 1), 1) # the same place board() picks for this `at`
	position = land.on(road_i, -(land._rail[road_i] + 3.0)) # off the right-hand side, clear of the road
	land.board(at, 1, [["4X4 STAND", ""], ["CHANGE CAR", ""]], Color(0.62, 0.36, 0.03))
	_choices = _offroad()

func _offroad() -> Array[int]:
	var all: Array[int] = []
	for raw: int in Car.garage():
		var i: int = Car.known(raw)
		var spec: Dictionary = Car.spec_of(i)
		if spec.get("awd", false) and spec.get("style", "") in OFFROAD:
			all.append(i)
	var sehra: Array[int] = []
	var rest: Array[int] = []
	for i: int in all:
		if Car.spec_of(i).get("name", "") == "SEHRA 4X4":
			sehra.append(i)
		else:
			rest.append(i)
	sehra.append_array(rest)
	return sehra

static func _saved() -> Dictionary:
	var c := ConfigFile.new()
	if c.load(FILE) != OK:
		return {}
	var old: int = int(c.get_value("stand", "old", -1))
	var taken: int = int(c.get_value("stand", "taken", -1))
	if old < 0 or old >= Car.CARS.size() or taken < 0 or taken >= Car.CARS.size():
		return {}
	if Car.CARS[taken].is_empty():
		return {}
	return {old = Car.known(old), taken = Car.known(taken)}

func _refresh() -> void:
	_seen_pick = Car.pick()
	var s := _saved()
	_taken = not s.is_empty() and _seen_pick == int(s.taken)
	_old = int(s.old) if not s.is_empty() else -1

func _build_ui() -> void:
	_built = true
	var size: Vector2 = _main._ui_size
	var h: float = size.y
	var k: float = h / 390.0
	button = Look.button("TAKE A 4X4", 22, true, k)
	button.focus_mode = Control.FOCUS_NONE
	button.position = Vector2(size.x * 0.5 - h * 0.33, h * 0.68)
	button.size = Vector2(h * 0.50, h * 0.13)
	button.visible = false
	button.pressed.connect(_take)
	_main._hud.add_child(button)
	next_btn = Look.button("NEXT", 15, false, k)
	next_btn.focus_mode = Control.FOCUS_NONE
	next_btn.position = Vector2(button.position.x + button.size.x - h * 0.17, button.position.y - h * 0.09) # beside it lies REV
	next_btn.size = Vector2(h * 0.17, h * 0.08)
	next_btn.visible = false
	next_btn.pressed.connect(_next)
	_main._hud.add_child(next_btn)

func _process(_delta: float) -> void:
	if _land == null or not is_instance_valid(_main) or _main.car == null:
		return
	if not _built:
		_build_ui()
	if _choices.is_empty():
		_choices = _offroad()
	if Car.pick() != _seen_pick:
		_refresh()
	var here := false
	if _main.map_name == _land.place and _main.own == _land:
		var car: VehicleBody3D = _main.car
		here = car.global_position.distance_to(global_position) <= RANGE and car.linear_velocity.length() < SLOW
	if here and not _was_here:
		_refresh()
	if here:
		if _taken:
			button.text = "TAKE MY CAR BACK"
			next_btn.visible = false
		else:
			button.text = "TAKE " + Car.spec_of(_choices[_choice]).name
			next_btn.visible = _choices.size() > 1
		button.visible = true
	else:
		button.visible = false
		next_btn.visible = false
	_was_here = here

func _next() -> void:
	if _choices.is_empty() or _taken:
		return
	_choice = (_choice + 1) % _choices.size()

func _take() -> void:
	if _land == null or _main == null:
		return
	if _choices.is_empty():
		_choices = _offroad()
	if _taken:
		_refresh()
		var old: int = _old if _old >= 0 else 0
		if FileAccess.file_exists(FILE):
			DirAccess.remove_absolute(FILE)
		_land.keep()
		Car.set_pick(Car.known(old))
	else:
		if _choices.is_empty():
			return
		var old_i: int = Car.pick()
		var new_i: int = Car.known(_choices[_choice % _choices.size()])
		var cfg := ConfigFile.new()
		cfg.set_value("stand", "old", old_i)
		cfg.set_value("stand", "taken", new_i)
		cfg.save(FILE)
		_land.keep()
		Car.set_pick(new_i)
	if button:
		button.visible = false
	if next_btn:
		next_btn.visible = false
	get_tree().paused = false
	if get_tree().current_scene:
		get_tree().reload_current_scene()

func _exit_tree() -> void:
	if is_instance_valid(button):
		button.queue_free()
	if is_instance_valid(next_btn):
		next_btn.queue_free()
