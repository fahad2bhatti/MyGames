extends Node3D
# ISLAMABAD, a region of its own: the great mosque, Faisal Avenue and the sectors beside it, and the mountain road over Daman-e-Koh
# up to Pir Sohawa. Streets, houses and hills lie where they are in the world; tools/make_islamabad.py makes them from open map
# data. main.gd's _trk is the mountain road; the streets are found by rescue(). No traffic, no gates. Faisal Avenue leads out of the
# town in the south, through a tunnel to the motorway: pak.gd, the places further north, is built with the tools of this file.

const Gfx := preload("res://scripts/gfx.gd")
const Data := preload("res://scripts/islamabad_data.gd")
const Land := preload("res://scripts/land.gd")
const Kit := preload("res://scripts/city_kit.gd")
const Walls := preload("res://scripts/city_walls.gd")
const Roadside := preload("res://scripts/roadside.gd")
const Tunnel := preload("res://scripts/tunnel.gd")
const Borders := preload("res://scripts/borders.gd")
const Look := preload("res://scripts/town_look.gd")
const CREDIT := "Map data © OpenStreetMap contributors" # the licence of the data asks for it: world_map.gd shows it
const HALF := Data.HALF
const RAIL := HALF + 1.4  # m from the middle of the mountain road to the face of its rail
const LOT := 300.0        # m: what is drawn as one piece
const RUN := 20           # points of a road that go into one piece
const STEP := 3.0         # m between the points of the mountain road, and of all roads in tunnels
const TUBE := 9.0         # half width of a tunnel
const BLUE := Color(0.02, 0.10, 0.34)  # of signs: places
const GREEN := Color(0.02, 0.22, 0.10) # ...and the way to them
const STOREY := 3.3       # as in the shader of the walls
const START := [Vector3(-745, 0, 6790), Vector2(-0.52, -0.85)] # on Faisal Avenue, towards the mosque
const MOSQUE_AT := Vector2(-1208, 6192)
const MOSQUE_FACE := Vector2(0.968, -0.25)
const PAINTS := [Color(0.86, 0.84, 0.78), Color(0.80, 0.76, 0.66), Color(0.74, 0.72, 0.68), Color(0.88, 0.87, 0.84), Color(0.70, 0.60, 0.48), Color(0.62, 0.36, 0.27), Color(0.78, 0.70, 0.58)]
const WOODS: Array[Color] = [Color(0.15, 0.33, 0.09), Color(0.21, 0.40, 0.10), Color(0.12, 0.27, 0.09), Color(0.27, 0.42, 0.12)]
const UNIFORMS := """
uniform sampler2D mask : filter_linear, repeat_disable; // r lawns, g woods, b built up
uniform vec4 box; // of the mask: its corner, and 1 / size
"""
const ZONES := """
	vec3 use = texture(mask, (wp.xz + (big.rb - 0.5) * 14.0 - box.xy) * box.zw).rgb;
	float rocky = 0.0;
	float snowy = 0.0;
	float tilled = 0.0;
	float steppe = 0.2 * (1.0 - use.r) * (1.0 - use.g);
	float sand = 0.0;
"""
const COLOURS := """	col = mix(col, vec3(0.27, 0.235, 0.18) * mix(0.75, 1.2, mid.g), use.b * 0.35 * (1.0 - use.r));
	col = mix(col, vec3(0.095, 0.175, 0.04) * mix(0.8, 1.15, mid.g), use.r * 0.7);
	col = mix(col, vec3(0.040, 0.072, 0.022) * mix(0.45, 1.6, mix(big.g, mid.g, 0.6)), use.g * (1.0 - 0.8 * steep) * 0.92); // crowns of trees too far to be drawn
	ALBEDO = col;"""
const LINES := """	float x = abs(UV.x);
	float aa = fwidth(UV.x) + 0.01;
	float one = step(UV2.y, -0.5); // one way: lines at the edges only
	float motor = step(12.5, UV2.x) * (1.0 - one); // three lanes on either side of a barrier
	float dash = step(mod(UV.y, 9.0), 3.0);
	if (motor > 0.5) { // where the wheels run it is worn smooth, and dust lies on the shoulder and along the barrier
		float in_lane = x < 5.0 ? x - 3.15 : x < 8.7 ? x - 6.85 : x - 10.5;
		col *= 1.0 + 0.16 * (1.0 - smoothstep(0.15, 0.55, abs(abs(in_lane) - 0.8)));
		col = mix(col, vec3(0.36, 0.29, 0.20), 0.6 * max(smoothstep(UV2.x - 2.3, UV2.x - 0.2, x + (big.g - 0.5) * 2.5), smoothstep(1.4, 0.5, x + (big.r - 0.5) * 0.8)));
	}
	float edge = (1.0 - smoothstep(0.07, 0.07 + aa, abs(x - UV2.x + 0.3 + 1.7 * motor))) * step(4.0, UV2.x);
	float paint = max(edge * (1.0 - motor), (1.0 - smoothstep(0.07, 0.07 + aa, x)) * dash * step(3.5, UV2.x) * (1.0 - one) * (1.0 - motor));
	edge = max(edge, 1.0 - smoothstep(0.07, 0.07 + aa, abs(x - 1.3))) * motor;
	col = mix(col, vec3(0.66, 0.40, 0.05), edge * (1.0 - smoothstep(0.3, 0.7, UV2.y)) * mix(0.6, 0.95, d.g));
	float lane = motor > 0.5 ? min(abs(x - 5.0), abs(x - 8.7)) : abs(x - UV2.x * 0.5) + 9.0 * step(UV2.x, 7.5);
	paint = max(paint, (1.0 - smoothstep(0.07, 0.07 + aa, lane)) * dash * (1.0 - one));
	col = mix(col, vec3(0.62), paint * (1.0 - smoothstep(0.3, 0.7, UV2.y)) * mix(0.6, 0.95, d.g));
	ALBEDO = col;"""

static var long := false # LONG DRIVE: the tunnel leads to the whole real road (long.gd), not to the short one (pak.gd)
static var drive := 0 # which LONG DRIVE this is, a new number for each: slides.gd picks its landslides by it; 0: all of them, for the tests

var origin := Vector3.ZERO # where this place's 0 lies in the world; only those of long.gd have one of their own
var seams := [] # borders in the open: {to, title, line (two points of the road, the last one is the border), bar}
var SKY := {} # what weather.gd asks every region for
var AIR := {fog_density = 0.00035}
var map_lines: Array[PackedVector2Array] = [] # for the minimap and the map of the world
var ends := [] # the ways out: {to, line (its last point is the border), mouth (which point of it), bar}
var land: Land
var _main: Node
var _d: Dictionary = (Data as GDScript).get_script_constant_map()
var _ways: Node3D # the tunnels: they stay when the rest is hidden, see regions.gd
var _all: PackedFloat32Array
var _held := PackedByteArray() # per point of the mountain road: is there a rail?
var _streets: Array[PackedVector3Array] = []
var _bounds: Array[Rect2] = [] # of each street
var _wide: Array[float] = []   # ...half its width
var _side: Roadside            # the boards and what else stands beside the roads
var _geo := {} # [name, piece] -> Geo
var _front: ShaderMaterial
var self_mapped := true # houses from the map, not made up by make_pak.py
var _look: Look # what is small on houses and beside streets
var _slopes: Array[PackedVector2Array] = [] # of each street: how it leans to the side, and is another road there

func build(main: Node) -> void:
	_begin(main)
	_all = FileAccess.get_file_as_bytes("res://assets/islamabad_map.bin").to_float32_array()
	var h := _part("HILL")
	for i in range(0, h.size(), 4):
		main._trk.append(Vector2(h[i], h[i + 1]))
		main._trk_y.append(h[i + 2])
		_held.append(int(h[i + 3]))
	var out := _part("EXIT")
	var line := PackedVector3Array()
	var half := PackedFloat32Array()
	for i in range(0, out.size(), 4):
		line.append(Vector3(out[i], out[i + 2], out[i + 1]))
		half.append(out[i + 3])
	ends.append({to = "l01" if long else "motorway", title = "MOTORWAY", line = line, mouth = Data.EXIT_MOUTH})
	_ground(FileAccess.get_file_as_bytes("res://assets/islamabad_land.bin").to_float32_array())
	_roads()
	_exit(line, half)
	_rails()
	_houses()
	_mosque()
	_signs()
	_beside_streets(_streets.size() - 1, true)
	_look.crossings(_part("LIGHTS"))
	_trees() # after the boards: none in front of them
	_look.finish()
	_all.clear()
	add_to_group(&"headlights")

func _begin(main: Node) -> void:
	_main = main
	Gfx._textures()
	_ways = Node3D.new()
	_ways.name = "Ways"
	main.add_child(_ways)
	_look = Look.new()
	_look.name = "Look"
	add_child(_look)
	_look.begin(self, 31)

func _part(nm: String) -> PackedFloat32Array:
	return _all.slice(_d.PARTS[nm][0], _d.PARTS[nm][0] + _d.PARTS[nm][1])

func set_headlights(on: bool) -> void: # called by weather.gd
	_front.set_shader_parameter("night", 1.0 if on else 0.0)
	_look.set_headlights(on)
	if _look.light:
		_look.light.turn(on)

# ---------------- Pieces ----------------
func _piece(nm: String, x: float, z: float) -> Kit.Geo:
	var key := [nm, Vector2i(floori(x / LOT), floori(z / LOT))]
	if not _geo.has(key):
		_geo[key] = Kit.Geo.new()
	return _geo[key]

# group: &"" = solid as it is, null = nothing to touch
func _commit(nm: String, mat: Material, reach: float, group: Variant, shade := false, to: Node = self) -> void:
	for key: Array in _geo.keys():
		if key[0] != nm:
			continue
		var g: Kit.Geo = _geo[key]
		var mi := MeshInstance3D.new()
		mi.name = "%s_%d_%d" % [nm, key[1].x, key[1].y] # car.gd reads the grip from it
		mi.mesh = g.mesh()
		mi.material_override = mat
		mi.visibility_range_end = reach
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shade else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		to.add_child(mi)
		if group != null:
			Gfx.solid(mi, g.v, g.idx)
			if group:
				mi.get_child(0).add_to_group(group)
		_geo.erase(key)

# ---------------- Land ----------------
func _ground(heights: PackedFloat32Array) -> void:
	land = Land.new(_d.AT, _d.SIZE, _d.CELL, heights)
	land.draw(self, _earth(false), _part("SPANS"), _hole)
	land.solid(self, _trenches())
	var y := _part("FAR_LAND") # the mountains around it, in pieces of 20 x 20 squares
	var s: Vector2i = _d.FAR_SIZE
	var cell: float = _d.FAR_CELL
	var near := Rect2(land.at, Vector2(land.size - Vector2i.ONE) * land.cell)
	for j in s.y - 1:
		for i in s.x - 1:
			var q: Vector2 = _d.FAR_AT + Vector2(i, j) * cell
			if near.has_point(q + Vector2.ONE) and _drawn(q + Vector2.ONE):
				continue
			var g := _far_piece(i / 20, j / 20)
			var k := j * s.x + i
			var n := g.v.size()
			for c: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var e := k + c.y * s.x + c.x
				var u := i + c.x
				var v := j + c.y
				g.v.append(Vector3(q.x + c.x * cell, y[e], q.y + c.y * cell))
				g.n.append(Vector3(y[e - mini(u, 1)] - y[e + mini(s.x - 1 - u, 1)], 2.0 * cell, y[e - s.x * mini(v, 1)] - y[e + s.x * mini(s.y - 1 - v, 1)]).normalized())
				g.uv.append(Vector2.ZERO)
				g.uv2.append(Vector2.ZERO)
				g.col.append(Color.WHITE)
			g.idx.append_array([n, n + 1, n + 2, n, n + 2, n + 3])
	_commit("Mountains", _earth(true), 0.0, null)

func _drawn(_q: Vector2) -> bool: # is the land itself drawn there?
	return true

func _far_piece(i: int, j: int) -> Kit.Geo:
	return _piece("Mountains", i * LOT + 1.0, j * LOT + 1.0)

func _earth(plain: bool) -> ShaderMaterial:
	var m := Land.material("islamabad", UNIFORMS, ZONES, plain)
	m.shader = Gfx._shader("islamabad earth%d%d" % [int(plain), int(Gfx.high())], m.shader.code.replace("	ALBEDO = col;", COLOURS))
	m.set_shader_parameter("mask", load("res://assets/islamabad_mask.png"))
	m.set_shader_parameter("box", _mask_box())
	return m

func _mask_box() -> Vector4:
	return Vector4(_d.AT.x, _d.AT.y, 1.0 / (_d.SIZE.x * _d.CELL), 1.0 / (_d.SIZE.y * _d.CELL))

# Where a tunnel begins the land is not drawn: tunnel.gd closes the gap over its portal. 1: nothing, 2: no skirts that would hang into it.
func _hole(c: Vector2) -> int:
	for e: Dictionary in ends:
		var p := Vector2(e.line[e.mouth].x, e.line[e.mouth].z)
		if absf(c.x - p.x) > 260.0 or absf(c.y - p.y) > 260.0:
			continue
		var way: Vector2 = (Vector2(e.line[e.mouth + 1].x, e.line[e.mouth + 1].z) - p).normalized()
		var s := (c - p).dot(way)
		if s > 0.0 and s < 20.0 and absf((c - p).dot(way.orthogonal())) < 20.0:
			return 1
		for i in range(e.mouth, e.line.size(), 5):
			if c.distance_to(Vector2(e.line[i].x, e.line[i].z)) < 34.0:
				return 2
	return 0

func _trenches() -> PackedFloat32Array: # for the collider only: nobody can drive on the hill above
	var hd := land.h.duplicate()
	for e: Dictionary in ends:
		for i in range(e.mouth, e.line.size()):
			var p: Vector3 = e.line[i]
			var g := Vector2i(((Vector2(p.x, p.z) - land.at) / land.cell).round())
			for z in range(maxi(g.y - 3, 0), mini(g.y + 4, land.size.y)):
				for x in range(maxi(g.x - 3, 0), mini(g.x + 4, land.size.x)):
					hd[z * land.size.x + x] = minf(hd[z * land.size.x + x], p.y - 0.6)
	return hd

func ground(p: Vector3) -> float:
	return land.ground(Vector2(p.x, p.z))

# ---------------- Roads ----------------
func _left(i: int) -> Vector2:
	var t: Vector2 = (_main._trk[mini(i + 1, _main._trk.size() - 1)] - _main._trk[maxi(i - 1, 0)]).normalized()
	return Vector2(t.y, -t.x)

func point(i: int, off: float, up := 0.0) -> Vector3: # off m to the left of the mountain road's point i
	var q: Vector2 = _main._trk[i] + _left(i) * off
	return Vector3(q.x, _main._trk_y[i] + up, q.y)

# The band along points a to b of a road, from o0 to o1 m left of its middle and as far above it. more: per point how much the
# road rises to its left, and 1 where another road crosses. UV: m from the middle, m along; UV2: half width, that 1.
func _band(g: Kit.Geo, line: PackedVector3Array, half: float, more: PackedVector2Array, a: int, b: int, step: float, o0: Vector2, o1: Vector2) -> void:
	var last := line.size() - 1
	var first := g.v.size()
	for i in range(a, b + 1):
		var t := line[mini(i + 1, last)] - line[maxi(i - 1, 0)]
		var l := Vector3(t.z, 0, -t.x).normalized()
		var how := more[i] if more else Vector2.ZERO
		var under := 0.4 * how.y if o0.y != o1.y else 0.0 # a verge must not lie on the other road
		var p := line[i] + l * o0.x + Vector3.UP * (o0.y + how.x * o0.x - under)
		var q := line[i] + l * o1.x + Vector3.UP * (o1.y + how.x * o1.x - under)
		var n := (q - p).cross(t).normalized()
		g.v.append(p); g.v.append(q)
		g.n.append(n); g.n.append(n)
		g.uv.append(Vector2(o0.x, i * step)); g.uv.append(Vector2(o1.x, i * step))
		var tag := Vector2(half, how.y)
		g.uv2.append(tag); g.uv2.append(tag)
		g.col.append(Color.WHITE); g.col.append(Color.WHITE)
	for k in range(first, g.v.size() - 2, 2):
		g.idx.append_array([k, k + 2, k + 3, k, k + 3, k + 1])

# The same for a road that changes its width: each edge is [times half the width, plus m to the left, m up]. tags: the UV2.y of its points.
func _ribbon(g: Kit.Geo, line: PackedVector3Array, half: PackedFloat32Array, a: int, b: int, o0: Vector3, o1: Vector3, tags := PackedFloat32Array()) -> void:
	var last := line.size() - 1
	var first := g.v.size()
	for i in range(a, b + 1):
		var t := line[mini(i + 1, last)] - line[maxi(i - 1, 0)]
		var l := Vector3(t.z, 0, -t.x).normalized()
		for o: Vector3 in [o0, o1]:
			var off := o.x * half[i] + o.y
			g.v.append(line[i] + l * off + Vector3.UP * o.z)
			g.uv.append(Vector2(off, i * STEP))
			g.uv2.append(Vector2(half[i], tags[i] if tags else 0.0))
			g.col.append(Color.WHITE)
		var k := g.v.size()
		var n := (g.v[k - 1] - g.v[k - 2]).cross(t).normalized()
		g.n.append(n); g.n.append(n)
	for k in range(first, g.v.size() - 2, 2):
		g.idx.append_array([k, k + 2, k + 3, k, k + 3, k + 1])

# A road of changing width with its verge, in pieces. bad: from which point to which only the verge, bad_road.gd makes the rest.
func _wide_road(line: PackedVector3Array, half: PackedFloat32Array, tags := PackedFloat32Array(), bad := Vector2i.ZERO) -> void:
	var a := 0
	while a < line.size() - 1:
		var b := mini(a + RUN, line.size() - 1)
		if a < bad.y:
			b = mini(b, bad.x if a < bad.x else bad.y)
		var mid := line[(a + b) / 2]
		if a < bad.x or a >= bad.y:
			_ribbon(_piece("Road", mid.x, mid.z), line, half, a, b, Vector3(1, 0, 0), Vector3(-1, 0, 0), tags)
		var g := _piece("Shoulder", mid.x, mid.z)
		_ribbon(g, line, half, a, b, Vector3(1, 1.5, -0.42), Vector3(1, 0, -0.02))
		_ribbon(g, line, half, a, b, Vector3(-1, 0, -0.02), Vector3(-1, -1.5, -0.42))
		a = b

# ---------------- Tunnels to the next place ----------------
# The half of a tunnel from the mouth to the border with the place `to`, which builds the other half. Its road, walls and the bar.
func _tunnel(e: Dictionary, asphalt: Material) -> void:
	var line: PackedVector3Array = e.line
	var m: int = e.mouth
	var last := line.size() - 1
	var wide := PackedFloat32Array()
	wide.resize(line.size())
	wide.fill(TUBE)
	_ribbon(_piece("RoadTube", line[m].x, line[m].z), line, wide, m, last, Vector3(1, 0, 0), Vector3(-1, 0, 0))
	_commit("RoadTube", asphalt, 0.0, &"", false, _ways)
	var g := _piece("Walls", line[m].x, line[m].z)
	_ribbon(g, line, wide, m, last, Vector3(1, 0, 6.0), Vector3(1, 0, -1.0))
	_ribbon(g, line, wide, m, last, Vector3(-1, 0, -1.0), Vector3(-1, 0, 6.0))
	_commit("Walls", null, 0.0, &"rail", false, _ways) # behind the line that guard() gives
	_ways.get_child(-1).visible = false
	var place := func(s: float, off: float, up: float) -> Vector3:
		var f := clampf(m + s / STEP, 0.0, last - 0.001)
		var i := int(f)
		var t := (line[mini(i + 1, last)] - line[maxi(i - 1, 0)]).lerp(line[mini(i + 2, last)] - line[i], f - i)
		var before := minf(m + s / STEP, 0.0) * STEP # the line of the northern places begins at the mouth, and the portal looks at a point in front of it
		return line[i].lerp(line[i + 1], f - i) + t.normalized() * before + Vector3(t.z, 0, -t.x).normalized() * off + Vector3.UP * up
	var tube := Tunnel.new()
	tube.name = "Tunnel"
	tube.ground = ground
	tube.beyond = (last - m) * STEP
	_ways.add_child(tube)
	tube.build(_main, place, 0.0, (last - m) * STEP, TUBE, e.title, [2.2, 6.4], _earth(true), [true, false])
	e.bar = Borders.bar(TUBE - 0.6, true)
	var way := (line[last] - line[last - 1]).normalized()
	e.bar.transform = Transform3D(Basis(Vector3.UP, atan2(way.x, way.z)), line[last] - way * 1.5)
	_ways.add_child(e.bar)

func _exit(line: PackedVector3Array, half: PackedFloat32Array) -> void:
	var asphalt := _asphalt()
	_wide_road(line.slice(0, Data.EXIT_MOUTH + 1), half)
	_look.road(line, half)
	_commit("Road", asphalt, 0.0, &"")
	_commit("Shoulder", _gravel(), 700.0, &"")
	_tunnel(ends[0], asphalt)
	_streets.append(line)
	_wide.append(half[0])
	var flat := PackedVector2Array()
	var box := Rect2(line[0].x, line[0].z, 0, 0)
	for p in line:
		flat.append(Vector2(p.x, p.z))
		box = box.expand(flat[-1])
	_bounds.append(box)
	map_lines.append(flat)

func title() -> String:
	return "ISLAMABAD"

func deep(p: Vector3) -> float: # m from the mouth of the tunnel that p is in; -1: in none
	for e: Dictionary in ends:
		var line: PackedVector3Array = e.line
		if absf(p.x - line[e.mouth].x) > 260.0 or absf(p.z - line[e.mouth].z) > 260.0 or absf(p.y - line[-1].y) > 9.0:
			continue
		for i in range(e.mouth, line.size(), 2):
			if Vector2(p.x - line[i].x, p.z - line[i].z).length() < TUBE + 1.0:
				return (i - e.mouth) * STEP
	return -1.0

func next(p: Vector3, by := 0.0) -> String: # the place p is in when it is more than `by` m past a border; else ""
	for e: Dictionary in ends + seams:
		var way: Vector3 = (e.line[-1] - e.line[-2]).normalized()
		var past: Vector3 = p - e.line[-1]
		if past.length() < 60.0 and past.dot(way) > by:
			return e.to
	return ""

func to_border(p: Vector3, to: String) -> float: # m, as the crow flies
	for e: Dictionary in ends + seams:
		if e.to == to:
			return p.distance_to(e.line[-1])
	return INF

func gate(to: String, on: bool) -> void: # regions.gd: the place behind that bar is ready, or gone
	for e: Dictionary in ends:
		if e.to == to:
			Borders.lift(e.bar, on)

func loading(p: Vector3) -> String: # what to tell who comes to a bar that is still down
	for e: Dictionary in ends + seams:
		if not Borders.shut(e.bar).disabled and p.distance_to(e.line[-1]) < 250.0:
			return e.title + " IS LOADING..."
	return ""

func floor_at(p: Vector3) -> float: # what a car stands on; ground() is the hill above a tunnel
	return p.y if deep(p) >= 0.0 or next(p) else ground(p)

func _road(line: PackedVector3Array, half: float, more: PackedVector2Array, step: float) -> void:
	for a in range(0, line.size() - 1, RUN):
		var b := mini(a + RUN, line.size() - 1)
		var mid := line[(a + b) / 2]
		_band(_piece("Road", mid.x, mid.z), line, half, more, a, b, step, Vector2(half, 0), Vector2(-half, 0))
		var g := _piece("Shoulder", mid.x, mid.z) # falls below the asphalt at once: where another road crosses, that one lies on top
		_band(g, line, half, more, a, b, step, Vector2(half + 1.5, -0.42), Vector2(half, -0.02))
		_band(g, line, half, more, a, b, step, Vector2(-half, -0.02), Vector2(-half - 1.5, -0.42))

func _lay_streets() -> void:
	var r := _part("ROADS")
	var at := 0
	while at < r.size():
		var half := r[at]
		var line := PackedVector3Array()
		var more := PackedVector2Array()
		var flat := PackedVector2Array()
		var n := int(r[at + 2])
		for i in n:
			var k := at + 3 + 5 * i
			line.append(Vector3(r[k], r[k + 2], r[k + 1]))
			more.append(Vector2(r[k + 3], r[k + 4]))
			if i % 2 == 0 or i == n - 1:
				flat.append(Vector2(r[k], r[k + 1]))
		at += 3 + 5 * n
		_road(line, half, more, 5.0)
		_look.road(line, half)
		_streets.append(line)
		_slopes.append(more)
		_wide.append(half)
		var box := Rect2(flat[0], Vector2.ZERO)
		for q in flat:
			box = box.expand(q)
		_bounds.append(box)
		if half > 2.7:
			map_lines.append(flat)

func _round_ends() -> void:
	var bars := _part("BARS")
	for k in _slopes.size(): # a street that just stops gets a round end
		var line := _streets[k]
		for e in 2:
			var p := line[-1] if e else line[0]
			if ends and p.distance_to(ends[0].line[0]) < 24.0:
				continue
			var d := p - (line[-2] if e else line[1])
			var way := Vector2(d.x, d.z).normalized()
			if _look._crossed(Vector2(p.x, p.z), k, line.size() if e else 0, 2.0) or range(0, bars.size(), 5).any(func(i: int) -> bool: return Vector2(bars[i] - p.x, bars[i + 2] - p.z).length() < 16.0):
				continue
			_look.cap(_piece("Road", p.x, p.z), p, way, _wide[k], _slopes[k][-1 if e else 0].x * (1.0 if e else -1.0))

func _beside_streets(count: int, gardens: bool) -> void: # of the first `count` streets
	for k in count:
		var big := _wide[k] >= 4.0
		_look.street(k, _streets[k], _wide[k], _slopes[k], 1.9 if gardens else 2.2 if big else 1.0, big, gardens and not big)
	_commit("Curb", _look.paving(), 300.0, &"")
	_commit("TOWNWALL", _front, 420.0, &"rail")

func _roads() -> void:
	_lay_streets()
	var hill := PackedVector3Array()
	for i in _main._trk.size():
		hill.append(point(i, 0.0))
	_road(hill, HALF, PackedVector2Array(), 3.0)
	_look.road(hill, HALF)
	_round_ends()
	_commit("Road", _asphalt(), 2600.0, &"")
	_commit("Shoulder", _gravel(), 700.0, &"")
	var bars := _part("BARS")
	var last: int = _main._trk.size() - 3
	var way: Vector2 = _main._trk[last] - _main._trk[last - 1]
	bars.append_array([_main._trk[last].x, _main._trk_y[last], _main._trk[last].y, atan2(way.x, way.y), HALF])
	_blocks(bars)

func _blocks(bars: PackedFloat32Array) -> void: # where the map ends: a concrete block across the road; [x, y, z, turn, half its width] each
	var body := StaticBody3D.new()
	body.name = "Blocks"
	body.add_to_group(&"solid")
	add_child(body)
	var block := BoxMesh.new()
	block.size = Vector3(1.9, 0.95, 0.6)
	block.material = StandardMaterial3D.new()
	block.material.albedo_color = Color(0.62, 0.60, 0.56)
	var spots: Array[Transform3D] = []
	for i in range(0, bars.size(), 5):
		var t := Transform3D(Basis(Vector3.UP, bars[i + 3]), Vector3(bars[i], bars[i + 1] + 0.45, bars[i + 2]))
		var cs := CollisionShape3D.new()
		cs.shape = BoxShape3D.new()
		cs.shape.size = Vector3(bars[i + 4] * 2.0 + 1.6, 1.0, 0.6)
		cs.transform = t
		body.add_child(cs)
		var n := ceili((bars[i + 4] * 2.0 + 1.0) / 2.1)
		for k in n:
			spots.append(t * Transform3D(Basis.IDENTITY, Vector3((k - (n - 1) * 0.5) * 2.1, 0, 0)))
	_main._mm(block, spots, false).visibility_range_end = 700.0

func _asphalt() -> ShaderMaterial:
	var m: ShaderMaterial = Gfx.asphalt()
	m.shader = Gfx._shader("islamabad road", Gfx.SURFACE_SHADER.replace("	ALBEDO = col;", LINES))
	return m

func _gravel() -> ShaderMaterial:
	return Gfx._surface_mat(Color(0.36, 0.32, 0.26), 0.35, 0.30, 0.18, 0.3, 0.85, 1.0, 0.35, false)

func _steel() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.60, 0.59, 0.56) # galvanised, dull with dust
	m.metallic = 0.25
	m.roughness = 0.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _rails() -> void:
	var steel := _steel()
	var line := PackedVector3Array()
	for i in _main._trk.size():
		line.append(point(i, 0.0))
	var posts: Array[Transform3D] = []
	var a := 0
	while a < line.size() - 1:
		var b := a
		while b < mini(a + RUN, line.size() - 1) and _held[b + 1] == _held[a]:
			b += 1
		if b == a: # the rail begins or ends between two points
			a += 1
			continue
		if _held[a]:
			var mid := line[(a + b) / 2]
			for side: float in [1.0, -1.0]:
				_band(_piece("Rail", mid.x, mid.z), line, HALF, PackedVector2Array(), a, b, 3.0, Vector2(RAIL * side, 0.75), Vector2(RAIL * side, 0.40))
				var up := [Vector2((RAIL + 0.5) * side, 3.0), Vector2((RAIL + 0.5) * side, -1.0)] # solid from the road's side only
				_band(_piece("Stop", mid.x, mid.z), line, HALF, PackedVector2Array(), a, b, 3.0, up[int(side < 0.0)], up[int(side > 0.0)])
				for i in range(a, b):
					posts.append(Transform3D(Basis(Vector3.UP, -_left(i).angle()), point(i, side * (RAIL + 0.09), 0.05)))
		a = b
	_commit("Rail", steel, 420.0, null)
	_commit("Stop", null, 1.0, &"rail") # only behind the rail that guard() works out
	for mi in find_children("Stop_*", "MeshInstance3D", false, false):
		mi.visible = false
	var post := BoxMesh.new()
	post.size = Vector3(0.12, 1.3, 0.14)
	post.material = steel
	for from in range(0, posts.size(), 240):
		var mm: MultiMeshInstance3D = _main._mm(post, posts.slice(from, from + 240), false)
		mm.visibility_range_end = 430.0
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# ---------------- Houses ----------------
func _houses() -> void:
	_front = ShaderMaterial.new()
	_front.shader = Gfx._shader("islamabad front", Walls.FRONT)
	_front.set_shader_parameter("detail", Gfx._detail)
	_front.set_shader_parameter("fine", 1.0 if Gfx.high() else 0.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for nm: String in ["TOWN", "AROUND"]:
		var d := _part(nm)
		var at := 0
		while at < d.size():
			var n := int(d[at + 3])
			var p := PackedVector2Array()
			for k in n:
				p.append(Vector2(d[at + 4 + 2 * k], d[at + 5 + 2 * k]))
			var shop := d[at] > 0.0
			if self_mapped and nm == "TOWN" and not shop and p[0].distance_to(p[n / 2]) > 26.0: # the map seldom tells what is in a large house
				shop = rng.randf() < 0.45
			_house(_piece(nm, p[0].x, p[0].y), p, shop, int(d[at + 1]) + int(shop and d[at + 1] < 3.0), d[at + 2], rng)
			at += 4 + 2 * n
	_commit("TOWN", _front, 0.0, &"rail", true)
	_commit("AROUND", _front, 2200.0, null) # behind the last street: nobody gets there

func _house(g: Kit.Geo, p: PackedVector2Array, shop: bool, floors: int, y: float, rng: RandomNumberGenerator, title := "", look := []) -> void: # title: of the shop, look: colours of its board
	var glass := shop and floors > 3 and rng.randf() < 0.45
	var paint: Color = Walls.TINTS[rng.randi() % Walls.TINTS.size()] if glass else PAINTS[rng.randi() % PAINTS.size()] if rng.randf() < 0.75 else Walls.WALLS[rng.randi() % Walls.WALLS.size()]
	if look:
		paint = Color(0.86, 0.84, 0.78)
	var no := rng.randi() % 89 + (0.25 if paint.r - paint.g > 0.2 else 0.0) # red ones are of brick
	paint *= rng.randf_range(0.92, 1.05)
	var foot := y + 0.9
	var top := foot + floors * STOREY + 0.7
	var bay := 1.8 if glass else rng.randf_range(2.8, 4.2)
	var open := rng.randf_range(0.42, 0.66)
	for k in p.size():
		var a := p[k]
		var b := p[(k + 1) % p.size()]
		var l := a.distance_to(b)
		if l > 0.05:
			_wall(g, a, b, y, foot, foot + STOREY if shop else top, Walls.SHOP if shop else Walls.ROOMS, l, 3.4 if shop else bay, open, paint, no)
			if shop:
				_wall(g, a, b, foot + STOREY, foot + STOREY, top, Walls.GLASS if glass else Walls.ROOMS, l, bay, open, paint, no)
	_flat_roof(g, p, top, paint, no, rng)
	if g != _geo.get(["AROUND", Vector2i(floori(p[0].x / LOT), floori(p[0].y / LOT))]): # nobody comes near those
		_look.dress(p, foot, top, floors, shop, paint, no, bay, 0, INF, title, look)

func _flat_roof(g: Kit.Geo, p: PackedVector2Array, top: float, paint: Color, no: float, rng: RandomNumberGenerator, stone := false) -> void: # behind a parapet
	g.paint(paint * 0.8)
	g.tag = Vector2(0, no)
	for k in p.size():
		var a := p[k]
		var b := p[(k + 1) % p.size()]
		if a.distance_to(b) > 0.05:
			g.quad(Vector3(b.x, top - 0.7, b.y), Vector3(a.x, top - 0.7, a.y), Vector3(a.x, top, a.y), Vector3(b.x, top, b.y), Vector3(a.y - b.y, 0, b.x - a.x))
	g.paint(Color(0.47, 0.40, 0.31) if stone else Color(0.50, 0.48, 0.44) * rng.randf_range(0.85, 1.1))
	g.tag = Vector2(0, floorf(no))
	var tris := Geometry2D.triangulate_polygon(p)
	for k in range(0, tris.size(), 3):
		_tri(g, p[tris[k]], p[tris[k + 1]], p[tris[k + 2]], top - 0.7)
	var mid := Vector2.ZERO
	for q in p:
		mid += q / p.size()
	if not stone and tris.size() and p[0].distance_to(mid) > 4.5 and Geometry2D.is_point_in_polygon(mid, p): # the head of the stairs
		var u := (p[1] - p[0]).normalized() * 1.7
		var v := u.orthogonal() * 0.8
		g.paint(paint)
		g.prism(PackedVector2Array([mid - u - v, mid + u - v, mid + u + v, mid - u + v]), top - 0.7, top + 1.8)

func _wall(g: Kit.Geo, a: Vector2, b: Vector2, y0: float, foot: float, y1: float, kind: int, l: float, bay: float, open: float, paint: Color, no: float) -> void:
	if foot > y0 + 0.01: # what it stands on
		g.paint(paint * 0.62)
		g.tag = Vector2(0, floorf(no) + 0.25) # laid stones
		g.quad(Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, foot, b.y), Vector3(a.x, foot, a.y), Vector3(b.y - a.y, 0, a.x - b.x), Vector2(0, y0 - foot), Vector2(l, y0 - foot), Vector2(l, 0), Vector2.ZERO)
		y0 = foot
	g.paint(Color(paint, open))
	g.ink.a = open
	g.tag = Vector2(kind + minf(l / maxf(roundf(l / bay), 1.0), 15.9) / 16.0, no)
	g.quad(Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y), Vector3(b.y - a.y, 0, a.x - b.x),
		Vector2(0, y0 - foot), Vector2(l, y0 - foot), Vector2(l, y1 - foot), Vector2(0, y1 - foot))

func _tri(g: Kit.Geo, a: Vector2, b: Vector2, c: Vector2, y: float) -> void:
	if (c - a).cross(b - a) > 0.0:
		var t := b
		b = c
		c = t
	var i := g.v.size()
	for q: Vector2 in [a, b, c]:
		g.v.append(Vector3(q.x, y, q.y))
		g.n.append(Vector3.UP)
		g.uv.append(q)
		g.uv2.append(g.tag)
		g.col.append(g.top)
		g.idx.append(i)
		i += 1

func _mosque() -> void:
	var p := PackedVector2Array(Data.MOSQUE)
	var g := _piece("Terrace", p[0].x, p[0].y)
	var y := Data.MOSQUE_Y + 2.2
	for k in p.size():
		var a := p[k]
		var b := p[(k + 1) % p.size()]
		var out := Vector2(b.y - a.y, a.x - b.x) * (-1.0 if Geometry2D.is_polygon_clockwise(p) else 1.0)
		g.quad(Vector3(a.x, y - 9.0, a.y), Vector3(b.x, y - 9.0, b.y), Vector3(b.x, y, b.y), Vector3(a.x, y, a.y), Vector3(out.x, 0, out.y))
	var tris := Geometry2D.triangulate_polygon(p)
	for k in range(0, tris.size(), 3):
		_tri(g, p[tris[k]], p[tris[k + 1]], p[tris[k + 2]], y)
	_commit("Terrace", Gfx._surface_mat(Color(0.74, 0.72, 0.68), 0.3, 0.10, 0.06, 0.0, 0.5, 0.75, 0.04, true), 0.0, &"rail") # too high for a car: nobody drives on it
	var hall: Node3D = (load("res://assets/faisal_masjid.glb") as PackedScene).instantiate()
	hall.name = "Mosque"
	hall.transform = Transform3D(Basis(Vector3.UP, atan2(MOSQUE_FACE.x, MOSQUE_FACE.y)), Vector3(MOSQUE_AT.x, y, MOSQUE_AT.y))
	add_child(hall)

# ---------------- Trees and signs ----------------
func _trees() -> void:
	var trees := Roadside.Fantasy.new()
	trees.name = "Trees"
	add_child(trees)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 2:
		var d := _part(["WOODS", "TREES"][k])
		var at: Array[Transform3D] = []
		for i in range(0, d.size(), 2):
			var p := Vector3(d[i], 0, d[i + 1])
			if not _side._free(Vector2(p.x, p.z)): # a board stands here
				continue
			p.y = ground(p) - 0.25
			var s := rng.randf_range(0.85, 1.35)
			at.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.2, s * rng.randf_range(1.0, 1.4), s * 1.2)), p))
		trees.grove(at, WOODS, false, 0.0, 800.0 if k == 0 else 500.0, "Wood" if k == 0 else "Tree")

func _signs() -> void:
	_side = Roadside.new()
	_side.name = "Signs"
	add_child(_side)
	_side.begin(self, 3, Data.AT, Data.SIZE, Data.CELL)
	var n: int = _main._trk.size()
	_side._board(24, -1.0, "DAMAN-E-KOH 3 km\nPIR SOHAWA 7 km", GREEN)
	_side._board(n / 2, -1.0, "PIR SOHAWA 4 km", GREEN)
	_side._board(n - 60, -1.0, "PIR SOHAWA", GREEN)
	for k in 3: # and down again
		_side._board([n - 90, n / 2 + 40, 420][k], 1.0, ["ISLAMABAD 7 km\nMOTORWAY M-1  10 km", "ISLAMABAD 4 km\nMOTORWAY M-1  7 km", "ISLAMABAD 1 km\nMOTORWAY M-1  4 km"][k], GREEN, Color.WHITE, 6)
	_side._arrows(40, n - 20)
	for t in _side._places(n - 70, n - 12, 10.0, 18.0, 3.5, 1):
		_side._tea_house(t, "CHAI KHANA").visible = false
	# in the town: [near here, the way one drives, rows, colour, arrow]
	var hill := Vector2(_main._trk[0].x, _main._trk[0].y)
	var exit: Vector3 = ends[0].line[0]
	var south := Vector2(0.53, 0.85)
	for b: Array in [
			[Vector2(-745, 6790), -south, [["FAISAL MASJID", far_from(Vector2(-745, 6790), MOSQUE_AT)], ["DAMAN-E-KOH", far_from(Vector2(-745, 6790), hill)], ["PIR SOHAWA", "9 km"]], GREEN, 1],
			[Vector2(-900, 6530), -south, [["FAISAL MASJID", far_from(Vector2(-900, 6530), MOSQUE_AT)]], BLUE, 1],
			[Vector2(-860, 6590), south, [["MOTORWAY M-1", far_from(Vector2(-860, 6590), Vector2(exit.x, exit.z))], ["MURREE", "18 km"], ["HUNZA", "70 km"]], GREEN, 1],
			[Vector2(-620, 6980), south, [["MOTORWAY M-1", far_from(Vector2(-620, 6980), Vector2(exit.x, exit.z))], ["MURREE", "17 km"], ["NARAN", "54 km"], ["HUNZA", "69 km"]], GREEN, 1],
			[Vector2(-520, 7130), south, [["MOTORWAY M-1", ""], ["ALL NORTHERN AREAS", ""]], BLUE, 1],
			[Vector2(-560, 7075), -south, [["WELCOME TO", ""], ["ISLAMABAD", ""]], BLUE, 0],
			[Vector2(-200, 6330), Vector2(-1, 0), [["FAISAL MASJID", far_from(Vector2(-200, 6330), MOSQUE_AT)]], BLUE, 1]]:
		var rows: Array = b[2]
		if long and rows[-1][0] == "HUNZA":
			rows = [rows[0], ["HASAN ABDAL", "45 km"], ["ABBOTTABAD", "130 km"]]
		_street_sign(b[0], b[1], rows, b[3], b[4])
	for k: float in [16.0, 34.0]: # on the way to the tunnel
		var line: PackedVector3Array = ends[0].line
		var way := (line[int(k) + 1] - line[int(k)]).normalized()
		var t := Transform3D(Basis(Vector3.UP, atan2(-way.x, -way.z)), line[int(k)] + Vector3(-way.z, 0, way.x) * 18.5)
		sign_at(t, [["TUNNEL", far_from(Vector2.ZERO, Vector2((Data.EXIT_MOUTH - k) * STEP * 0.8, 0))], ["TO MOTORWAY M-1", ""]] if k < 20.0 else [["HEADLIGHTS ON", ""]], Color(0.80, 0.52, 0.02) if k < 20.0 else BLUE, 1 if k < 20.0 else 0, Color(0.03, 0.03, 0.03) if k < 20.0 else Color.WHITE)

static func far_from(a: Vector2, b: Vector2) -> String: # shortcut: as the crow flies, a quarter more for the streets; ask a route if a board is wrong
	var m := a.distance_to(b) * 1.25
	return "%d km" % roundi(m / 1000.0) if m > 950.0 else "%d m" % (roundi(m / 50.0) * 50)

func _street_sign(at: Vector2, way: Vector2, rows: Array, back: Color, arrow: int) -> void: # right of the street nearest to `at`, for who drives `way`
	var best := INF
	var t := Transform3D.IDENTITY
	for k in _streets.size():
		if not _bounds[k].grow(60.0).has_point(at):
			continue
		var line := _streets[k]
		for i in line.size() - 1:
			var d := Vector2(line[i + 1].x - line[i].x, line[i + 1].z - line[i].z).normalized()
			if absf(d.dot(way.normalized())) < 0.8:
				continue
			if d.dot(way) < 0.0:
				d = -d
			var far := at.distance_to(Vector2(line[i].x, line[i].z))
			if far < best:
				best = far
				var p := line[i] + Vector3(-d.y, 0, d.x) * (_wide[k] + 1.6 + sign_size(rows, arrow, 1.2).x * 0.5)
				t = Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.y)), Vector3(p.x, ground(p), p.z))
	if best < 60.0:
		for k in range(6, 60, 6):
			_side._block(Vector2(t.origin.x, t.origin.z) + Vector2(t.basis.z.x, t.basis.z.z) * k, 5.0)
		sign_at(t, rows, back, arrow)

# ---------------- Boards ----------------
static func sign_size(rows: Array, arrow: int, big: float) -> Vector2:
	var wide := [0, 0]
	for r: Array in rows:
		for k in 2:
			wide[k] = maxi(wide[k], r[k].length() + (2 if k and r[k] else 0))
	return Vector2((wide[0] + wide[1]) * 0.30 + 0.7 + (1.1 if arrow else 0.0), rows.size() * 0.62 + 0.36) * big

# A board on two posts, seen from +z of t, which is the ground under it. rows: [text, what stands at the right edge]. arrow: 1 straight
# on, 2 left, 3 right.
func sign_at(t: Transform3D, rows: Array, back: Color, arrow := 0, ink := Color.WHITE, big := 1.2) -> void:
	var size := sign_size(rows, arrow, big)
	_side._block(Vector2(t.origin.x, t.origin.z), 7.0) # nothing may hide it
	var mid := 1.75 + size.y * 0.5
	var parts := []
	for x: float in [-0.32, 0.32]:
		parts.append([_side._box(0.13, 6.25 + size.y, 0.13), _side._at(x * size.x, mid - 2.75, -0.12), Color(0.4, 0.42, 0.43)]) # deep: on a slope one of them stands lower
	_plate(parts, Vector3(0, mid, 0), size, back, ink)
	if arrow:
		_arrow(parts, Vector3((size.x * 0.5 - 0.68 * big) * (-1.0 if arrow == 2 else 1.0), mid, 0.05), 0.5 * big, [0.0, PI * 0.5, -PI * 0.5][arrow - 1], ink)
	_side._one(_side._baked(parts), t, 300.0 * big).name = "Board"
	var x0 := -size.x * 0.5 + (0.32 + (1.1 if arrow == 2 else 0.0)) * big
	var x1 := size.x * 0.5 - (0.32 + (1.1 if arrow in [1, 3] else 0.0)) * big
	_rows(t * _side._at(0, mid, 0.06), rows, x0, x1, 0.62 * big, ink, 300.0 * big)

func _plate(parts: Array, at: Vector3, size: Vector2, back: Color, rim: Color) -> void:
	parts.append([_side._box(size.x, size.y, 0.05), _side._at(at.x, at.y, at.z - 0.03), rim])
	parts.append([_side._box(size.x - 0.02, size.y - 0.02, 0.04), _side._at(at.x, at.y, at.z - 0.06), Color(0.30, 0.32, 0.33)]) # bare metal behind
	parts.append([_side._box(size.x - 0.14, size.y - 0.14, 0.05), _side._at(at.x, at.y, at.z), back])

func _arrow(parts: Array, at: Vector3, size: float, turn: float, ink: Color) -> void: # turn: 0 up, a quarter: to the left
	var b := Transform3D(Basis(Vector3.BACK, turn), at)
	parts.append([_side._box(size * 0.26, size * 1.1, 0.02), b * _side._at(0, -size * 0.22, 0), ink])
	for s: float in [1.0, -1.0]:
		parts.append([_side._box(size * 0.24, size * 0.82, 0.02), b * _side._at(s * size * 0.26, size * 0.18, 0, Vector3(0, 0, s * 0.75)), ink])

func _rows(t: Transform3D, rows: Array, x0: float, x1: float, step: float, ink: Color, reach: float) -> void:
	for right in 2:
		var texts := rows.map(func(r: Array) -> String: return r[right])
		if texts.all(func(s: String) -> bool: return s.is_empty()):
			continue
		var l := Label3D.new()
		l.text = "\n".join(texts)
		l.font_size = 72
		l.line_spacing = 0.0
		l.pixel_size = step / 100.0 # one line of this font is that many pixels high
		l.modulate = ink
		l.outline_size = 0
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT
		l.transform = t * _side._at(x1 if right else x0, 0, 0)
		l.visibility_range_end = reach
		_side.add_child(l)

# For world_map.gd, also while the car is elsewhere: the larger streets, and last the mountain road.
static func streets() -> Array[PackedVector2Array]:
	var all := FileAccess.get_file_as_bytes("res://assets/islamabad_map.bin").to_float32_array()
	var out: Array[PackedVector2Array] = []
	var at: int = Data.PARTS.ROADS[0]
	while at < Data.PARTS.ROADS[0] + Data.PARTS.ROADS[1]:
		var line := PackedVector2Array()
		for i in int(all[at + 2]):
			line.append(Vector2(all[at + 3 + 5 * i], all[at + 4 + 5 * i]))
		if all[at] > 2.7:
			out.append(line)
		at += 3 + 5 * int(all[at + 2])
	for part: Array in [Data.PARTS.EXIT, Data.PARTS.HILL]:
		var line := PackedVector2Array()
		for i in range(part[0], part[0] + part[1], 4):
			line.append(Vector2(all[i], all[i + 1]))
		out.append(line)
	return out

# ---------------- Questions main.gd asks ----------------
func hint(q: Vector2) -> int: # about where the mountain road is nearest
	var best := 0
	for i in range(0, _main._trk.size(), 16):
		if q.distance_squared_to(_main._trk[i]) < q.distance_squared_to(_main._trk[best]):
			best = i
	return best

func _off(p: Vector3) -> float: # m to the middle of the mountain road, also past its ends
	return Vector2(p.x, p.z).distance_to(_main._trk[int(_main._nearest(p).x)])

func guard(p: Vector3) -> Array: # car.gd: [left, m from the centreline, m to the rail]
	var near: Vector2 = _main._nearest(p)
	var last: int = _main._trk.size() - 1
	var i := mini(int(near.x), last)
	var j := mini(i + 1, last)
	var l := _left(i).lerp(_left(j), fposmod(near.x, 1.0)).normalized()
	var held := _held[i] and _held[j] and i < last and absf(near.y) < RAIL + 3.0 and absf(p.y - _main._trk_y[i]) < 6.0
	return [Vector3(l.x, 0, l.y), near.y, RAIL if held else INF]

func lost(p: Vector3) -> bool: # past the last street, or over the rail and down the mountain
	return not Data.BOX.grow(6.0).has_point(Vector2(p.x, p.z)) and _off(p) > RAIL + 7.0 and not _on_exit(p)

func _on_exit(p: Vector3) -> bool: # between the town and the border
	var line: PackedVector3Array = ends[0].line
	for i in range(0, line.size(), 4):
		if Vector2(p.x - line[i].x, p.z - line[i].z).length() < 24.0:
			return true
	return not next(p).is_empty()

func start() -> Array:
	return _street(START[0], -START[1] if long else START[1]) # LONG DRIVE: towards the motorway

func rescue(p: Vector3, face: Vector2) -> Array: # [place, direction, slope] on the nearest road, facing the way the car was
	var near: Vector2 = _main._nearest(p)
	var to := _street(p, face)
	if Vector2(p.x - to[0].x, p.z - to[0].z).length() < _off(p):
		return to
	var i := clampi(int(near.x), 2, _main._trk.size() - 8) # this side of the block at its end
	var l := _left(i)
	var on := 1.0 if Vector2(-l.y, l.x).dot(face) >= 0.0 else -1.0
	return [point(i, -on * HALF * 0.5), Vector2(-l.y, l.x) * on, (_main._trk_y[i + 1] - _main._trk_y[i - 1]) / 6.0 * on]

func _street(p: Vector3, face: Vector2) -> Array:
	var best := INF
	var out := []
	for k in _streets.size():
		if not _bounds[k].grow(minf(best, 1e6)).has_point(Vector2(p.x, p.z)):
			continue
		var line := _streets[k]
		for i in range(mini(2, line.size() - 2), maxi(line.size() - 3, 1)): # not into the block at its end
			var d := Vector2(line[i].x - p.x, line[i].z - p.z).length()
			if d < best:
				best = d
				out = [line[i], line[i + 1] - line[i]]
	var way: Vector3 = out[1].normalized()
	if Vector2(way.x, way.z).dot(face) < 0.0:
		way = -way
	return [out[0], Vector2(way.x, way.z).normalized(), way.y]
