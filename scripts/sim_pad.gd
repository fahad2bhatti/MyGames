extends Control
# SIMULATOR's controls on the screen: a steering wheel turned with the finger (-1..1, + = left), or a pedal that gives more the
# higher the finger is on it (0..1).

signal moved(value: float)

const Hud := preload("res://scripts/hud.gd")
const Feel := preload("res://scripts/feel.gd")
const TURN := deg_to_rad(150.0) # of the wheel for full lock
const SOFT := 1.4               # power: little happens around the middle, so the car runs straight under a live thumb
const REACH := 1.15             # a thumb beside the rim still holds it
const BACK := 7.0               # 1/s: how fast a wheel let go comes back
const LEAST := 0.15             # of a pedal that is touched at all
const MOUSE := 1000             # stands for a finger on the laptop

var wheel := false
var part := "gas"  # or "brake"
var value := 0.0   # of the wheel: how far it is turned
var _pic: Texture2D # kept: a picture only drawn is thrown away and comes out white
var _finger := -1
var _was := 0.0

func _ready() -> void:
	_pic = Hud.tex("wheel" if wheel else part)
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	process_mode = Node.PROCESS_MODE_ALWAYS # let go on the pause screen
	visibility_changed.connect(func():
		if not is_visible_in_tree() and (_finger >= 0 or value != 0.0):
			_finger = -1
			_give(0.0))

func _has_point(p: Vector2) -> bool:
	return p.distance_to(size * 0.5) < size.x * 0.5 * REACH if wheel else Rect2(Vector2.ZERO, size).has_point(p)

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouse and e.device == InputEvent.DEVICE_ID_EMULATION: # the same finger once more
		return
	var id: int = e.index if e is InputEventScreenTouch or e is InputEventScreenDrag else MOUSE
	if e is InputEventScreenTouch or (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT):
		if e.pressed and _finger < 0:
			_finger = id
			_was = (e.position - size * 0.5).angle()
			if not wheel:
				_press(e.position)
		elif not e.pressed and id == _finger:
			_finger = -1
			if not wheel:
				_give(0.0)
		accept_event()
	elif (e is InputEventScreenDrag or e is InputEventMouseMotion) and id == _finger:
		if wheel:
			var from: Vector2 = e.position - size * 0.5
			if from.length() > size.x * 0.08: # at the hub a hair's breadth is half a turn
				_give(clampf(value - wrapf(from.angle() - _was, -PI, PI) / TURN, -1.0, 1.0))
				_was = from.angle()
		else:
			_press(e.position)
		accept_event()

func _press(p: Vector2) -> void: # full a little below the upper edge
	_give(clampf(remap(p.y, size.y * 0.85, size.y * 0.2, LEAST, 1.0), LEAST, 1.0))

func _give(v: float) -> void:
	if wheel and absf(v) == 1.0 and absf(value) < 1.0:
		Feel.buzz(15, 0.35) # the end of the lock
	value = v
	moved.emit(signf(v) * pow(absf(v), SOFT) if wheel else v)
	queue_redraw()

func _process(delta: float) -> void:
	if wheel and _finger < 0 and value != 0.0:
		_give(move_toward(value * exp(-BACK * delta), 0.0, delta * 0.2))

func _draw() -> void:
	if wheel:
		draw_set_transform(size * 0.5, -value * TURN)
		draw_texture_rect(_pic, Rect2(-size * 0.5, size), false, Color(1, 1, 1, 0.95))
		return
	var at := Hud.fit(_pic, size, value)
	draw_texture_rect(_pic, at, false, Color(Color.WHITE.darkened(0.3 * value), Hud.SEEN))
	Hud.plate(self, part.to_upper(), at, Color.WHITE)
