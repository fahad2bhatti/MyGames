extends RefCounted
# How the buttons of the drive look: parts of a real car (assets/hud, made by models/hud.py) with dashboard signs (tools/make_hud.py).

const Look := preload("res://scripts/look.gd")

static func tex(what: String) -> Texture2D:
	return load("res://assets/hud/%s.png" % what)

# The picture as large as fits, in its own shape, on the lower edge of the button: pedals and levers stand on something.
static func fit(t: Texture2D, room: Vector2, press := 0.0) -> Rect2:
	var s := t.get_size() * minf(room.x / t.get_width(), room.y / t.get_height()) * (1.0 - 0.07 * press)
	return Rect2(Vector2((room.x - s.x) * 0.5, room.y - s.y), s)

const SEEN := 0.85 # of a button that is not held: the road shows through

# word: what is written on it. "" nothing, "all" the text, "under" its last line below the sign, "knob" the text on a gear knob,
# "plate" the text on a plate across a pedal.
# The button keeps its text, drawn by nobody: main.gd sets it, and the tests find the button by it.
static func dress(b: Button, base: String, sign_: String, word: String, accent: Color) -> void:
	b.clip_text = true
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, Color.TRANSPARENT)
	b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var part := tex(base)
	var mark: Texture2D = tex("i_" + sign_) if sign_ else null
	b.draw.connect(func():
		var on := b.button_pressed
		var at := fit(part, b.size, float(on and not b.toggle_mode))
		b.draw_texture_rect(part, at, false, Color(0.72, 0.72, 0.72) if on and not b.toggle_mode else Color(Color.WHITE, SEEN))
		var ink := accent.lightened(0.25) if on else Color(0.93, 0.95, 0.98)
		var mid := at.get_center()
		if on and base == "push": # its ring lights up
			b.draw_arc(mid, at.size.y * 0.405, 0.0, TAU, 40, accent, at.size.y * 0.035, true)
		if mark:
			var s := at.size.y * (0.40 if word == "under" else 0.52)
			b.draw_texture_rect(mark, Rect2(mid - Vector2(s, s) * 0.5 - Vector2(0, at.size.y * 0.09 if word == "under" else 0.0), Vector2(s, s)), false, ink)
		if word == "under":
			_write(b, b.text.get_slice("\n", b.text.get_slice_count("\n") - 1), mid + Vector2(0, at.size.y * 0.23), at.size.y * 0.19, at.size.x * 0.66, ink)
		elif word == "knob":
			_write(b, b.text.get_slice("\n", b.text.get_slice_count("\n") - 1).left(1), at.position + at.size * Vector2(0.5, 0.29), at.size.y * 0.27, at.size.x, ink)
		elif word == "plate":
			plate(b, "BRAKE" if b.text == "BRK" else b.text, at, ink)
		elif word == "all":
			var lines := b.text.split("\n")
			var high := at.size.y * (0.19 if lines.size() > 1 else 0.5)
			for k in lines.size():
				_write(b, lines[k], mid + Vector2(0, (k - (lines.size() - 1) * 0.5) * high * 1.15), high, at.size.x * 0.68, ink))

static func plate(b: Control, text: String, at: Rect2, ink: Color) -> void: # across the middle of a pedal
	var high := minf(at.size.x, at.size.y) * 0.26
	b.draw_rect(Rect2(at.get_center() - Vector2(at.size.x * 0.36, high * 0.62), Vector2(at.size.x * 0.72, high * 1.24)), Color(0.06, 0.07, 0.09, 0.92))
	_write(b, text, at.get_center(), high, at.size.x * 0.64, ink)

static func _write(b: Control, text: String, mid: Vector2, high: float, wide: float, ink: Color) -> void:
	var font := Look.font()
	var fs := maxi(int(high), 1)
	var long := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if long > wide:
		fs = maxi(int(fs * wide / long), 1)
		long = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	b.draw_string(font, mid + Vector2(-long * 0.5, fs * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
