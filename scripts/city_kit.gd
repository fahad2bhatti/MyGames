extends Node3D
# What the parts of the city share. Flat pieces are collected by material and by part of town and drawn as one mesh each,
# so only what is near the camera costs anything. Positions are the plan's: m from its middle, height above the street.

const Plan := preload("res://scripts/city_plan.gd")
const Gfx := preload("res://scripts/gfx.gd")
const Light := preload("res://scripts/city_light.gd")
const CHUNK := 300.0
const CONCRETE := Color(0.52, 0.51, 0.48)
const HEDGE := Color(0.17, 0.33, 0.10)
const PAINTED := """
shader_type spatial;
uniform float rough = 0.9;
uniform sampler2D stripes : source_color, filter_nearest_mipmap, repeat_enable, hint_default_white;
void vertex() {
	COLOR.rgb = pow(COLOR.rgb, vec3(2.2));
}
void fragment() {
	ALBEDO = COLOR.rgb * texture(stripes, UV).rgb;
	ROUGHNESS = rough;
}
"""
const LOOSE := 8 # layer of what a loose thing falls on: ground and houses, but not the unseen walls that only hold cars

class Geo: # triangles of one material
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	var ink := Color.WHITE  # colour of the next pieces...
	var top := Color.WHITE  # ...and of their upper edge
	var tag := Vector2.ZERO # UV2 of the next pieces

	func paint(c: Color, foot := 1.0) -> void: # foot < 1: darker towards the ground
		top = c
		ink = Color(c.r * foot, c.g * foot, c.b * foot)

	# Corners in order round the edge, the lower two first; `out` is roughly the way it faces.
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, ua := Vector2.ZERO, ub := Vector2.ZERO, uc := Vector2.ZERO, ud := Vector2.ZERO) -> void:
		var i := v.size()
		var f := (c - a).cross(b - a)
		if f.length_squared() < 1e-9:
			f = (d - a).cross(c - a)
		var front := f.dot(out) >= 0.0
		f = (f if front else -f).normalized()
		v.append(a); v.append(b); v.append(c); v.append(d)
		uv.append(ua); uv.append(ub); uv.append(uc); uv.append(ud)
		for k in 4:
			n.append(f)
			uv2.append(tag)
			col.append(ink if k < 2 else top)
		if front:
			idx.append(i); idx.append(i + 1); idx.append(i + 2); idx.append(i); idx.append(i + 2); idx.append(i + 3)
		else:
			idx.append(i); idx.append(i + 2); idx.append(i + 1); idx.append(i); idx.append(i + 3); idx.append(i + 2)

	func flat(r: Rect2, y: float, up := Vector3.UP) -> void: # UV = position on the plan
		var a := r.position
		var c := r.end
		quad(Vector3(a.x, y, a.y), Vector3(c.x, y, a.y), Vector3(c.x, y, c.y), Vector3(a.x, y, c.y), up, a, Vector2(c.x, a.y), c, Vector2(a.x, c.y))

	func box(r: Rect2, y0: float, y1: float) -> void: # no underside
		prism([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)], y0, y1)

	func prism(p: PackedVector2Array, y0: float, y1: float) -> void: # convex; UV of the sides: m along the edge, height
		band(p, y0, p, y1)
		poly(p, y1)

	func poly(p: PackedVector2Array, y: float) -> void: # convex
		var was := ink
		ink = top
		for k in range(1, p.size() - 1, 2):
			var d := p[mini(k + 2, p.size() - 1)]
			quad(Vector3(p[0].x, y, p[0].y), Vector3(p[k].x, y, p[k].y), Vector3(p[k + 1].x, y, p[k + 1].y), Vector3(d.x, y, d.y), Vector3.UP, p[0], p[k], p[k + 1], d)
		ink = was

	# The strip between two outlines with the same number of points, p at height y0 and q at y1.
	func band(p: PackedVector2Array, y0: float, q: PackedVector2Array, y1: float, inward := false) -> void:
		var mid := Vector2.ZERO
		for e in p:
			mid += e / p.size()
		var run := 0.0
		for k in p.size():
			var j := (k + 1) % p.size()
			var e := p[j] - p[k]
			var out := Vector2(e.y, -e.x)
			out *= signf(out.dot((p[k] + p[j]) * 0.5 - mid)) * (-1.0 if inward else 1.0)
			var l := e.length()
			quad(Vector3(p[k].x, y0, p[k].y), Vector3(p[j].x, y0, p[j].y), Vector3(q[j].x, y1, q[j].y), Vector3(q[k].x, y1, q[k].y), Vector3(out.x, 0.01 * l, out.y),
				Vector2(run, y0), Vector2(run + l, y0), Vector2(run + l, y1), Vector2(run, y1))
			run += l

	func cube(lo: Vector3, hi: Vector3) -> void:
		var r := Rect2(lo.x, lo.z, hi.x - lo.x, hi.z - lo.z)
		box(r, lo.y, hi.y)
		var was := top
		top = ink
		flat(r, lo.y, Vector3.DOWN)
		top = was

	func tube(a: Vector3, ra: float, b: Vector3, rb: float, sides := 6) -> void: # open ends
		var d := (b - a).normalized()
		var x := d.cross(Vector3.BACK if absf(d.y) > 0.5 else Vector3.UP).normalized()
		var z := d.cross(x)
		for k in sides:
			var p := x * cos(TAU * k / sides) + z * sin(TAU * k / sides)
			var q := x * cos(TAU * (k + 1) / sides) + z * sin(TAU * (k + 1) / sides)
			quad(a + p * ra, a + q * ra, b + q * rb, b + p * rb, p + q)

	# Turned round an upright axis; `line` from the bottom up: (radius, height). Smooth.
	func lathe(c: Vector2, line: PackedVector2Array, sides := 10) -> void:
		var i0 := v.size()
		var last := line.size() - 1
		for k in last + 1:
			var t := (line[mini(k + 1, last)] - line[maxi(k - 1, 0)]).normalized()
			for e in sides + 1:
				var a := Vector2.from_angle(TAU * e / sides)
				v.append(Vector3(c.x + a.x * line[k].x, line[k].y, c.y + a.y * line[k].x))
				n.append(Vector3(a.x * t.y, -t.x, a.y * t.y))
				uv.append(Vector2(e, line[k].y))
				uv2.append(tag)
				col.append(ink.lerp(top, float(k) / last))
		for k in last:
			for e in sides:
				var i := i0 + k * (sides + 1) + e
				idx.append(i); idx.append(i + 1); idx.append(i + sides + 2); idx.append(i); idx.append(i + sides + 2); idx.append(i + sides + 1)

	func disc(c: Vector3, r: float, face: Vector3, sides := 12) -> void:
		var x := face.cross(Vector3.UP).normalized() if absf(face.y) < 0.9 else Vector3.RIGHT
		var y := face.cross(x)
		for k in range(1, sides - 1, 2):
			var e := []
			for i in [0, k, k + 1, mini(k + 2, sides - 1)]:
				e.append(c + (x * cos(TAU * i / sides) + y * sin(TAU * i / sides)) * r)
			quad(e[0], e[1], e[2], e[3], face)

	# A lumpy ball of leaves, lit softly: `shade` below to `sun` on top.
	func blob(c: Vector3, r: float, flat_: float, shade: Color, sun: Color, rng: RandomNumberGenerator, sides := 7, rings := 4) -> void:
		var i0 := v.size()
		for j in rings + 1:
			for i in sides:
				var t := PI * j / rings
				var a := TAU * (i + 0.5 * (j % 2)) / sides
				var d := Vector3(sin(t) * cos(a), cos(t), sin(t) * sin(a))
				v.append(c + d * Vector3(r, r * flat_, r) * rng.randf_range(0.84, 1.12))
				n.append((d + Vector3.UP * 0.25).normalized())
				uv.append(Vector2.ZERO)
				uv2.append(Vector2.ZERO)
				col.append(shade.lerp(sun, clampf(d.y * 0.6 + 0.45, 0.0, 1.0)))
		for j in rings:
			for i in sides:
				var a := i0 + j * sides + i
				var b := i0 + j * sides + (i + 1) % sides
				var tris := [[a, b, a + sides], [b, b + sides, a + sides]]
				if j == 0: # all meet in the first point at the top, and in one at the foot
					tris = [[i0, b + sides, a + sides]]
				elif j == rings - 1:
					tris = [[a, b, i0 + rings * sides]]
				for t: Array in tris:
					var front := (v[t[2]] - v[t[0]]).cross(v[t[1]] - v[t[0]]).dot(n[t[0]] + n[t[1]] + n[t[2]]) >= 0.0
					idx.append(t[0]); idx.append(t[1] if front else t[2]); idx.append(t[2] if front else t[1])

	func add(arr: Array, xf: Transform3D) -> void: # a ready mesh
		for i: int in arr[Mesh.ARRAY_INDEX]:
			idx.append(i + v.size())
		v.append_array(xf * (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array))
		n.append_array(Transform3D(xf.basis, Vector3.ZERO) * (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array))
		uv.append_array(arr[Mesh.ARRAY_TEX_UV])
		uv2.append_array(arr[Mesh.ARRAY_TEX_UV2])
		col.append_array(arr[Mesh.ARRAY_COLOR])

	func mesh(m := ArrayMesh.new()) -> ArrayMesh: # one more surface of m
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		arr[Mesh.ARRAY_COLOR] = col
		arr[Mesh.ARRAY_INDEX] = idx
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return m

var light: Light
var _main: Node
var _high := true
var _geo := {} # [material, part of town] -> Geo
var _part := {} # material -> size of its parts of town, if not CHUNK

func geo(mat: String, q: Vector2) -> Geo:
	var key := [mat, Vector2i((q / _part.get(mat, CHUNK)).floor())]
	if not _geo.has(key):
		_geo[key] = Geo.new()
	return _geo[key]

# mats: name -> [material, how far it is drawn (0 = always), casts a shadow]
func commit(mats: Dictionary) -> void:
	for nm: String in mats:
		if not nm in ["Water", "Sign"]:
			light.shine_on(mats[nm][0], 0.04 if nm in ["Road", "Lot"] else 0.0, {"Front": "0.5 * step(0.45, fract(UV2.y))", "Detail": "UV2.x"}.get(nm, "0.0"))
	for key: Array in _geo:
		var mi := MeshInstance3D.new()
		var m: Array = mats[key[0]]
		mi.name = key[0] + " " + str(key[1])
		mi.mesh = _geo[key].mesh()
		mi.material_override = m[0]
		mi.visibility_range_end = m[1]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if m[2] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	_geo.clear()

func shine(q: Vector2, reach: float, c: Color) -> void: # light on the ground at night; c.a: how strong
	light.add("town", q, reach, c)

func plain(c: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

func painted(rough := 0.9, thin := false) -> ShaderMaterial: # takes the colour of the pieces. thin: seen from both sides
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = PAINTED.replace("spatial;", "spatial;\nrender_mode cull_disabled;") if thin else PAINTED
	m.set_shader_parameter("rough", rough)
	return m

# For ground that lies on other ground: from far away the depth buffer cannot tell the two apart, so it rises a little there.
static func lifted(m: ShaderMaterial) -> ShaderMaterial:
	var out: ShaderMaterial = m.duplicate()
	out.shader = Shader.new()
	out.shader.code = m.shader.code.replace("void vertex() {", "void vertex() {\n\tvec3 away = CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;\n\tVERTEX.y += dot(away, away) * 1.2e-6;")
	return out

# A solid body for one kind of surface. car.gd takes the grip from the name of the holder: Road*, Curb* = asphalt, else grass.
func body(holder: String, group := &"") -> StaticBody3D:
	var h := Node3D.new()
	h.name = holder
	add_child(h)
	var b := StaticBody3D.new()
	b.name = "Body"
	if group != &"":
		b.add_to_group(group)
	if group != &"rail":
		b.collision_layer |= LOOSE
	b.physics_material_override = PhysicsMaterial.new()
	b.physics_material_override.friction = 0.05 if group == &"rail" else 0.6 # the car slides along rails
	h.add_child(b)
	return b

# One convex piece between two outlines: no joints for the car to catch on.
func hull(b: StaticBody3D, p: PackedVector2Array, y0: float, q: PackedVector2Array, y1: float) -> void:
	var at := Vector2.ZERO
	for e in p:
		at += e / p.size()
	var pts := PackedVector3Array()
	for e in p:
		pts.append(Vector3(e.x - at.x, y0, e.y - at.y))
	for e in q:
		pts.append(Vector3(e.x - at.x, y1, e.y - at.y))
	var cs := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts # before it goes into the node: an empty hull is an error
	cs.shape = shape
	cs.position = Vector3(at.x, 0, at.y)
	b.add_child(cs)

static func up(q: Vector2, y := 0.0) -> Vector3:
	return Vector3(q.x, y, q.y)

static func circle(at: Vector2, r: float, sides := 24) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in sides:
		out.append(at + Vector2.from_angle(TAU * k / sides) * r)
	return out

static func corners(r: Rect2) -> PackedVector2Array:
	return [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]

# Will box b run into box a within dt? from: the middle of b seen from a's; go: how fast b moves, seen from a; za, zb: where
# they point; ha, hb: half width and half length. Returns the direction in which a pushes b away, or zero.
static func sweep(from: Vector2, go: Vector2, za: Vector2, ha: Vector2, zb: Vector2, hb: Vector2, dt: float) -> Vector2:
	var best := Vector2.ZERO
	var last := -INF # of all the directions they have to close in, the last one is where they touch
	for n: Vector2 in [za, za.orthogonal(), zb, zb.orthogonal()]:
		var d := from.dot(n)
		if d < 0.0:
			d = -d
			n = -n
		var reach := ha.x * absf(za.cross(n)) + ha.y * absf(za.dot(n)) + hb.x * absf(zb.cross(n)) + hb.y * absf(zb.dot(n))
		var closing := -go.dot(n)
		if closing < 0.01:
			if d > reach:
				return Vector2.ZERO
			continue
		var t := (d - reach) / closing
		if t > dt:
			return Vector2.ZERO
		if t > last:
			last = t
			best = n
	return best
