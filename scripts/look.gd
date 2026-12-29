extends RefCounted
# One look for every screen: leaning letters and slabs, road yellow on near-black. `k` = pixels per design unit (the design is 390 high).

const YELLOW := Color("ffb61e")
const COAL := Color(0.045, 0.05, 0.065, 0.86)
const LINE := Color(1, 1, 1, 0.13)
const TEXT := Color("f3f5f8")
const SUB := Color("b3bbc8")
const INK := Color("14100a")
const LEAN := 0.16

static var _font: FontVariation

static func font() -> Font:
	if _font == null:
		_font = FontVariation.new()
		_font.base_font = ThemeDB.fallback_font
		_font.variation_embolden = 0.75
		_font.variation_transform = Transform2D(Vector2(1.0, LEAN), Vector2(0.0, 1.0), Vector2.ZERO)
	return _font

static func box(bg: Color, edge: Color, k: float, pad: float = 10.0, lean: bool = true) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.set_border_width_all(maxi(1, roundi(k)))
	s.set_corner_radius_all(roundi(3 * k))
	s.set_content_margin_all(pad * k)
	if lean:
		s.skew = Vector2(LEAN, 0)
	return s

static func label(text: String, size: float, color: Color, k: float) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font())
	l.add_theme_font_size_override("font_size", roundi(size * k))
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# JUNOON ROAD over the middle line of a road.
static func logo(size: float, k: float) -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", roundi(2 * k))
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(size * 0.28 * k))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label("JUNOON", size, TEXT, k))
	row.add_child(label("ROAD", size, YELLOW, k))
	col.add_child(row)
	var lane := Control.new()
	lane.custom_minimum_size.y = roundi(size * 0.09 * k)
	lane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lane.draw.connect(func():
		var h := lane.size.y
		for i in 7:
			var x := h * 9.0 * i
			lane.draw_colored_polygon(PackedVector2Array([Vector2(x + h, 0), Vector2(x + h * 6.0, 0), Vector2(x + h * 5.0, h), Vector2(x, h)]), YELLOW if i < 5 else Color(YELLOW, 0.75 - 0.3 * (i - 4))))
	col.add_child(lane)
	return col

static func button(text: String, size: float, solid: bool, k: float) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", font())
	b.add_theme_font_size_override("font_size", roundi(size * k))
	b.add_theme_stylebox_override("focus", _focus(k))
	b.add_theme_stylebox_override("disabled", box(Color(COAL, 0.5), LINE, k))
	b.add_theme_color_override("font_disabled_color", SUB.darkened(0.3))
	paint(b, solid, k)
	return b

static func _focus(k: float) -> StyleBoxFlat:
	var f := box(Color.TRANSPARENT, TEXT, k)
	f.draw_center = false
	f.set_border_width_all(maxi(2, roundi(1.6 * k)))
	return f

static func paint(b: Button, solid: bool, k: float) -> void: # yellow = the one thing to press, or what is chosen
	var bg := YELLOW if solid else COAL
	b.add_theme_stylebox_override("normal", box(bg, YELLOW if solid else LINE, k))
	b.add_theme_stylebox_override("hover", box(bg.lightened(0.08), YELLOW, k))
	b.add_theme_stylebox_override("pressed", box(YELLOW.darkened(0.15), YELLOW, k))
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		b.add_theme_color_override(c, INK if solid else TEXT)
	for c in ["font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, INK)

# Notches and rounded corners: left, top, right, bottom in pixels. Only phones report a real safe area.
static func insets() -> Array:
	if not OS.has_feature("mobile"):
		return [0, 0, 0, 0]
	var safe := DisplayServer.get_display_safe_area()
	var win := DisplayServer.window_get_size()
	return [maxi(safe.position.x, 0), maxi(safe.position.y, 0), maxi(win.x - safe.end.x, 0), maxi(win.y - safe.end.y, 0)]

# A full-screen container that keeps its children off the edges.
static func margin(k: float, pad: float = 16.0) -> MarginContainer:
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var safe := insets()
	for i in 4:
		m.add_theme_constant_override(["margin_left", "margin_top", "margin_right", "margin_bottom"][i], roundi(pad * k) + int(safe[i]))
	return m

# Dark on one side, clear on the other, so text reads over the picture.
static func shade(from: Vector2, to: Vector2, strength: float) -> TextureRect:
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0.02, 0.025, 0.035, strength), Color(0.02, 0.025, 0.035, 0.0)])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill_from = from
	tex.fill_to = to
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r
