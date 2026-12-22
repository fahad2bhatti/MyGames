extends RefCounted
# The lettering of every sign in the city in one picture, so that all boards in a part of town are one mesh. A text gets its
# place when it is first asked for; material() draws them all, once everything is built.

const WIDE := 1024
const TALL := 2048
const SIZE := 40  # of the font
const ROW := 36   # px: a line of capitals with a little room
const BLANK := Vector2(0.999, 0.999)
enum {WHITE, CREAM, GOLD, RED, GREEN, NAVY, BLACK, SKY} # the inks, in the order of the shader

const SHADER := """
shader_type spatial;
// COLOR: the board. UV2.x: number of the ink, UV2.y: how much the board shines at night.
uniform sampler2D letters : filter_linear_mipmap, repeat_disable, hint_default_black;
uniform float night = 0.0;
const vec3 INK[8] = { vec3(0.86, 0.86, 0.84), vec3(0.85, 0.74, 0.50), vec3(0.74, 0.47, 0.06), vec3(0.42, 0.02, 0.02),
	vec3(0.01, 0.13, 0.05), vec3(0.01, 0.03, 0.14), vec3(0.01, 0.01, 0.012), vec3(0.20, 0.48, 0.68) };
void fragment() {
	vec3 col = mix(pow(COLOR.rgb, vec3(2.2)), INK[int(UV2.x + 0.5)], texture(letters, UV).r);
	ALBEDO = col;
	ROUGHNESS = 0.6;
	EMISSION = col * UV2.y * night;
}
"""

var _spots := {} # text -> its place in the picture, px
var _pen := Vector2i(4, 4)

func spot(text: String) -> Rect2: # UV
	if not _spots.has(text):
		var w := ceili(ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE).x) + 4
		if _pen.x + w > WIDE:
			_pen = Vector2i(4, _pen.y + ROW + 8)
		assert(_pen.y + ROW < TALL and w < WIDE, "no room for another sign")
		_spots[text] = Rect2(_pen, Vector2(w, ROW))
		_pen.x += w + 8
	var r: Rect2 = _spots[text]
	return Rect2(r.position / Vector2(WIDE, TALL), r.size / Vector2(WIDE, TALL))

func aspect(text: String) -> float:
	var r := spot(text)
	return r.size.x * WIDE / (r.size.y * TALL)

func material() -> ShaderMaterial:
	var ts := TextServerManager.get_primary_interface()
	var font: RID = ThemeDB.fallback_font.get_rids()[0]
	var size := Vector2i(SIZE, 0)
	var glyphs := {}
	for text: String in _spots:
		for c in text:
			if not glyphs.has(c):
				glyphs[c] = ts.font_get_glyph_index(font, SIZE, c.unicode_at(0), 0)
				ts.font_render_glyph(font, size, glyphs[c])
	var pages := {}
	var img := Image.create(WIDE, TALL, false, Image.FORMAT_RGBA8)
	img.fill(Color.BLACK)
	for text: String in _spots:
		var pen: Vector2 = _spots[text].position + Vector2(2, ROW - 4)
		for c in text:
			var g: int = glyphs[c]
			var page := ts.font_get_glyph_texture_idx(font, size, g)
			if page >= 0: # a blank has none
				if not pages.has(page):
					pages[page] = ts.font_get_texture_image(font, size, page)
					pages[page].convert(Image.FORMAT_RGBA8)
				img.blend_rect(pages[page], Rect2i(ts.font_get_glyph_uv_rect(font, size, g)), Vector2i(pen + ts.font_get_glyph_offset(font, size, g)))
			pen.x += ts.font_get_glyph_advance(font, SIZE, g).x
	img.convert(Image.FORMAT_L8)
	img.generate_mipmaps()
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SHADER
	m.set_shader_parameter("letters", ImageTexture.create_from_image(img))
	return m
