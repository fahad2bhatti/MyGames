extends Node3D
# Noorabad, the city on the northern plain: a grid of double roads (two lanes each way with a hedge between), shops and
# flats, a park and a petrol station. A four-lane highway runs from it through a tunnel under the mountains to the ring
# road in the valley. Built from code, one mesh per block. main.gd asks where() / guard() so the car can leave the ring.
# LINKS, COLS and ROWS set the layout; _new_land() makes the ground north of the Blender map.

const MID := Vector2(-300, -3150)
const Y := 40.0
const COLS := [-225.0, -75.0, 75.0, 225.0] # street centrelines, m from MID
const ROWS := [-150.0, 0.0, 150.0]
const HALF := 8.0   # street centreline to kerb
const WALK := 3.0   # footpath
const FRONT := 11.3 # street centreline to the house fronts
const DEPTH := 16.0
const MEDIAN := 0.8 # half width
const RECT := Rect2(-300 - 225 - FRONT, -3150 - 150 - FRONT, 450 + 2 * FRONT, 300 + 2 * FRONT)
const TOWN := 9     # where(): in the grid (links are 0, 1, ...; -1 = the ring road)
const LINKS := [    # ring sample, points the highway runs through (heading north), the street end it joins and the way out of town there
	{ring = 229, via = [Vector2(60, -1000), Vector2(60, -2080)], gate = Vector2(-300 + 75, -3150 + 150 + FRONT), out = Vector2(0, 1)},
]
const TUNNEL_X := 60.0 # the highway is straight here, on a line of the 20 m terrain grid
const TUBE := 12.2      # half width of the tunnel
const LANE := 6.0   # half width where the highway meets the ring, same as the ring
const HWAY := 10.0  # ...and once it has opened out to two lanes each way
const RAIL := 8.0
const HRAIL := 11.6
const MERGE := 90.0 # m from the ring: from here on the two directions are split by a barrier
const MIDDLE := 0.5 # the car is held this far from the centreline there
const MOUTH := 24.0 # m from the ring's centreline (and to each side along it) that the junction opens
const FILLET := 16.0
const SHOPS := ["NOORABAD BAKERY", "CHAI DHABA", "CITY PHARMACY", "VALLEY TYRES", "BIRYANI HOUSE", "CLOTH MARKET",
	"MOBILE CORNER", "SWEET PALACE", "PAHAAR TRAVELS", "ROSHAN ELECTRIC", "BOOK CENTRE", "FRUIT SHOP"]

const FACADE := """
shader_type spatial;
uniform float night = 0.0;
// UV: metres along the wall and up it. UV2.x: 0 street front, 1 side or back, 2 plain colour. UV2.y: seed of the house.
float rnd(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float band(float x, float a, float b, float w) { return smoothstep(a - w, a + w, x) - smoothstep(b - w, b + w, x); }
void fragment() {
	vec3 col = COLOR.rgb;
	vec3 lit = vec3(0.0);
	float rough = 0.92;
	if (UV2.x < 1.5) {
		vec2 w = fwidth(UV) * 0.6 + 0.01;
		if (UV2.x < 0.5 && UV.y < 3.8) {
			float id = floor(UV.x / 3.6);
			float u = UV.x - id * 3.6;
			float k = rnd(vec2(id, UV2.y));
			float door = band(u, 0.25, 3.35, w.x) * band(UV.y, 0.12, 2.85, w.y);
			vec3 shut = mix(vec3(0.42, 0.44, 0.46), vec3(0.12, 0.26, 0.33), step(0.6, fract(k * 7.3)));
			shut *= 1.0 - 0.18 * step(0.5, fract(UV.y * 5.0)) * (1.0 - smoothstep(0.02, 0.12, w.y));
			float shop = step(0.4, k); // the rest have their shutter down
			vec3 inside = mix(vec3(0.05, 0.06, 0.07), vec3(0.30, 0.22, 0.13), band(UV.y, 0.5, 1.3, w.y));
			col = mix(col, mix(shut, inside, shop), door);
			lit += vec3(1.0, 0.78, 0.45) * door * shop * 1.1;
			vec3 sign_col = 0.12 + 0.5 * vec3(rnd(vec2(id, 1.0 + UV2.y)), rnd(vec2(id, 2.0 + UV2.y)), rnd(vec2(id, 3.0 + UV2.y)));
			float board = band(UV.y, 3.0, 3.65, w.y) * band(u, 0.1, 3.5, w.x);
			col = mix(col, sign_col, board);
			lit += sign_col * board * 0.5;
		} else {
			vec2 cell = vec2(3.0, 3.2);
			vec2 at = vec2(UV.x, UV.y - 3.8) / cell;
			vec2 id = floor(at);
			vec2 u = fract(at) * cell;
			float k = rnd(id + UV2.y);
			float some = UV2.x < 0.5 ? 1.0 : step(0.55, rnd(vec2(id.x, UV2.y))); // blank columns on the side walls
			float frame = band(u.x, 0.65, 2.35, w.x) * band(u.y, 0.75, 2.45, w.y) * some;
			float pane = band(u.x, 0.75, 2.25, w.x) * band(u.y, 0.85, 2.35, w.y) * some;
			col = mix(col, col * 0.55 + 0.25, frame);
			col = mix(col, mix(vec3(0.05, 0.08, 0.11), vec3(0.16, 0.22, 0.27), k), pane);
			col *= 1.0 - 0.25 * band(u.y, 0.0, 0.16, w.y); // floor line
			rough = mix(rough, 0.25, pane);
			lit += mix(vec3(1.0, 0.75, 0.42), vec3(0.75, 0.88, 1.0), step(0.8, k)) * pane * step(0.5, fract(k * 5.7)) * 0.8;
		}
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	EMISSION = lit * night;
}
"""

class Link:
	var ring: int
	var side: float          # +1: leaves the ring to the left of its direction
	var pts: PackedVector2Array # from the ring's centreline to the city, evenly spaced
	var step: float
	var length: float
	var y0: float
	var way: float           # +1: the ring runs to the left across the junction, -1: to the right
	var box: Rect2
	var bore: Vector2        # z of the tunnel's south and north mouth
	var gaps: Array[float] = [] # where the barrier is open for the mountain road's junctions, m along it

var links: Array[Link] = []
var map_lines: Array[PackedVector2Array] = [] # for the minimap
var _main: Node
var _facade: ShaderMaterial
var _night: Array[Node3D] = [] # lamp glows, lit with the headlights
var _rng := RandomNumberGenerator.new()
var _walls: StaticBody3D
var _lamp: OmniLight3D
var _land: PackedFloat32Array # the ground as drawn (the collider has the tunnel cut out of it)

# ---------------- Layout ----------------
func plan(m: Node) -> void: # before the terrain is shaped
	_main = m
	_rng.seed = 11
	for d: Dictionary in LINKS:
		var l := Link.new()
		l.ring = d.ring
		var p: Vector2 = m._trk[l.ring]
		var f: Vector2 = m._tangent(l.ring)
		var left := Vector2(f.y, -f.x)
		l.side = signf(left.dot(d.gate - p))
		var a := left * l.side
		var c := Curve2D.new()
		var stops := [[p, a]]
		for q: Vector2 in d.via:
			stops.append([q, Vector2(0, -1)])
		stops.append([d.gate, -d.out])
		for i in stops.size():
			var at: Vector2 = stops[i][0]
			var before: float = at.distance_to(stops[maxi(i - 1, 0)][0]) * 0.4
			var after: float = at.distance_to(stops[mini(i + 1, stops.size() - 1)][0]) * 0.4
			c.add_point(at, -stops[i][1] * before, stops[i][1] * after)
		c.bake_interval = 1.0
		l.length = c.get_baked_length()
		var n := roundi(l.length / 5.0)
		l.step = l.length / n
		for i in n + 1:
			l.pts.append(c.sample_baked(i * l.step, true))
		l.y0 = m._trk_y[l.ring]
		l.way = signf(Vector2(a.y, -a.x).dot(f))
		l.box = Rect2(p, Vector2.ZERO)
		for q in l.pts:
			l.box = l.box.expand(q)
		l.box = l.box.grow(80.0)
		links.append(l)
		map_lines.append(l.pts)
	for x: float in COLS:
		map_lines.append(_line(MID + Vector2(x, ROWS[0]), MID + Vector2(x, ROWS[-1])))
	for z: float in ROWS:
		map_lines.append(_line(MID + Vector2(COLS[0], z), MID + Vector2(COLS[-1], z)))

func _line(a: Vector2, b: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 31:
		out.append(a.lerp(b, i / 30.0))
	return out

# (m along link l from the ring, m to the left of its centreline)
func along(l: Link, q: Vector2) -> Vector2:
	var best := 0
	var bd := INF
	for i in range(0, l.pts.size(), 10): # every 50 m, then every point near the best of those
		var d := q.distance_squared_to(l.pts[i])
		if d < bd:
			bd = d
			best = i
	for i in range(maxi(best - 10, 0), mini(best + 11, l.pts.size())):
		var d := q.distance_squared_to(l.pts[i])
		if d < bd:
			bd = d
			best = i
	var i := clampi(best, 1, l.pts.size() - 2)
	if best > 0 and best < l.pts.size() - 1 and (q - l.pts[best]).dot(l.pts[best + 1] - l.pts[best - 1]) < 0.0:
		i = best - 1
	elif best < l.pts.size() - 1:
		i = best
	var f := (l.pts[i + 1] - l.pts[i]).normalized()
	return Vector2(i * l.step + (q - l.pts[i]).dot(f), (q - l.pts[i]).dot(Vector2(f.y, -f.x)))

# x: link index, TOWN or -1 for the ring; y, z: along() on a link
func where(p: Vector3) -> Vector3:
	var q := Vector2(p.x, p.z)
	if RECT.has_point(q):
		return Vector3(TOWN, 0, 0)
	for k in links.size():
		if links[k].box.has_point(q):
			var s := along(links[k], q)
			if s.x > LANE and s.x < links[k].length + 1.0 and absf(s.y) < MOUTH:
				return Vector3(k, s.x, s.y)
	return Vector3(-1, 0, 0)

func dir_at(l: Link, s: float) -> Vector2:
	var i := clampi(int(s / l.step), 0, l.pts.size() - 2)
	var a := (l.pts[i + 1] - l.pts[i]).normalized()
	var b := (l.pts[mini(i + 2, l.pts.size() - 1)] - l.pts[mini(i + 1, l.pts.size() - 2)]).normalized()
	return a.lerp(b, clampf(s / l.step - i, 0.0, 1.0)).normalized()

func height(l: Link, s: float) -> float:
	return lerpf(l.y0, Y, smoothstep(30.0, 400.0, s)) # the ring is on a hilltop here

func point(l: Link, s: float, off: float) -> Vector3:
	var i := clampi(int(s / l.step), 0, l.pts.size() - 2)
	var f := dir_at(l, s)
	var c := l.pts[i].lerp(l.pts[i + 1], s / l.step - i) + Vector2(f.y, -f.x) * off
	var k := l.ring + off * l.way / 6.0 # beside the ring the surface follows it, up and down
	var y: Array = [_main._trk_y[posmod(floori(k), _main._trk.size())], _main._trk_y[posmod(floori(k) + 1, _main._trk.size())]]
	return Vector3(c.x, height(l, s) + (lerpf(y[0], y[1], k - floorf(k)) - l.y0) * (1.0 - smoothstep(12.0, 50.0, s)), c.y)

# Road surface height at a where() result that is not the ring.
func road_y(w: Vector3) -> float:
	return Y if w.x == TOWN else point(links[int(w.x)], w.y, w.z).y

# Half width of the asphalt: flared into the ring, then opening out to four lanes, and as wide as the street at the city gate.
func _wide(l: Link, s: float) -> float:
	var k := clampf((LANE + FILLET - s) / FILLET, 0.0, 1.0)
	return lerpf(lerpf(LANE, HWAY, smoothstep(30.0, 90.0, s)), HALF, smoothstep(l.length - 45.0, l.length - 8.0, s)) + FILLET * (1.0 - sqrt(1.0 - k * k))

func _rail_off(l: Link, s: float) -> float:
	return lerpf(lerpf(RAIL, HRAIL, smoothstep(30.0, 90.0, s)), HALF + WALK, smoothstep(l.length - 45.0, l.length, s))

# How far the middle barrier keeps the car from the centreline: it comes in over 30 m at either end, so a car on the wrong
# line is led aside. No barrier there: the whole road is free.
func _middle(l: Link, s: float) -> float:
	var k := minf(s - MERGE, l.length - 15.0 - s) / 30.0
	for g in l.gaps:
		k = minf(k, (absf(s - g) - 14.0) / 30.0)
	return lerpf(-3.0, MIDDLE, minf(k, 1.0)) if k > 0.0 else -_rail_off(l, s)

func in_tunnel(p: Vector3) -> bool:
	for l in links:
		if p.z < l.bore.x and p.z > l.bore.y and absf(p.x - TUNNEL_X) < TUBE + 1.0:
			return true
	return false

# Is ring sample i, on the side of `off`, inside a junction mouth?
func mouth(i: float, off: float) -> bool:
	var n: int = _main._trk.size()
	for l in links:
		if absf(wrapf(i - l.ring, -n * 0.5, n * 0.5)) < MOUTH / 6.0 and off * l.side > 0.0:
			return true
	return false

# Same answer as main._guard_at(). In town the walls below do the work.
func guard(w: Vector3) -> Array:
	if w.x == TOWN:
		return [Vector3.RIGHT, 0.0, INF]
	var l := links[int(w.x)]
	var f := dir_at(l, w.y)
	var out := _rail_off(l, w.y)
	var mid := _middle(l, w.y)
	var side := -1.0 if w.z < 0.0 else 1.0
	return [Vector3(f.y, 0.0, -f.x), w.z - side * (out + mid) * 0.5, (out - mid) * 0.5] # rail on one side, barrier on the other

# Back on the nearest street or link, in the right-hand lane, facing the way the car was. [position, direction]
func rescue(p: Vector3, facing: Vector2) -> Array:
	var w := where(p)
	var c: Vector3
	var f: Vector2
	var lane := 3.2
	if w.x == TOWN:
		var q := Vector2(p.x, p.z) - MID
		var x: float = COLS[0]
		for v: float in COLS:
			x = v if absf(q.x - v) < absf(q.x - x) else x
		var z: float = ROWS[0]
		for v: float in ROWS:
			z = v if absf(q.y - v) < absf(q.y - z) else z
		var on_col := absf(q.x - x) < absf(q.y - z)
		f = Vector2(0, 1) if on_col else Vector2(1, 0)
		var at := MID + (Vector2(x, clampf(q.y, ROWS[0], ROWS[-1])) if on_col else Vector2(clampf(q.x, COLS[0], COLS[-1]), z))
		c = Vector3(at.x, Y, at.y)
	else:
		var s := maxf(w.y, MOUTH)
		c = point(links[int(w.x)], s, 0.0)
		f = dir_at(links[int(w.x)], s)
		if s > MERGE:
			lane = 5.4
			facing = f * -signf(w.z + 0.001) # there is no turning round: each side has its direction
	if f.dot(facing) < 0.0:
		f = -f
	return [c + Vector3(-f.y, 0, f.x) * lane, f]

func start() -> Array: # outside the garage; the street to the highway is the next one on the right
	return [Vector3(MID.x - 45.0, Y, MID.y + 3.2), Vector2(1, 0)]

# ---------------- Terrain ----------------
# The ground north of the Blender map: its northern mountains once more from the other side, then a plain with a rim.
func _new_land(hd: PackedFloat32Array) -> void:
	var nz := FastNoiseLite.new()
	nz.seed = 5
	nz.frequency = 0.0016
	nz.fractal_octaves = 4
	for r in 150:
		var d := 3000.0 - r * 20.0 # m north of the old edge
		var back := 150.0 + minf(d * 0.7, 640.0) / 20.0
		var b := int(back)
		for c in 151:
			var x := c * 20.0 - 1500.0
			var n := nz.get_noise_2d(x, -d)
			var peak := (150.0 + 260.0 * n) * sin(PI * clampf(d / 420.0, 0.0, 1.0))
			var rim := smoothstep(0.0, 1.0, maxf(absf(x) - 1000.0, d - 2500.0) / 480.0)
			hd[r * 151 + c] = lerpf(lerpf(hd[b * 151 + c], hd[(b + 1) * 151 + c], back - b) + peak,
				Y - 2.0 + 22.0 * n + rim * (210.0 + 300.0 * n), smoothstep(300.0, 560.0, d))

# Lowest ground across the tunnel at z, measured from the road.
func _cover(hd: PackedFloat32Array, l: Link, z: float) -> float:
	var g: Vector2 = (Vector2(TUNNEL_X, z) - _main.GRID_AT) / 20.0
	var k := int(g.y) * 151 + int(g.x)
	return minf(hd[k], minf(hd[k - 1], hd[k + 1])) - height(l, along(l, Vector2(TUNNEL_X, z)).x)

# Levels the ground for the city and cuts the highway into the hills. hd: the heights on main.GRID; done: cells the ring
# road already lowered (they may only go further down).
func shape(hd: PackedFloat32Array, done: PackedByteArray) -> void:
	_new_land(hd)
	for l in links: # the tunnel starts where the hill has room for it
		l.bore = Vector2(-1000.0, -2080.0)
		while _cover(hd, l, l.bore.x - 20.0) < 16.0:
			l.bore.x -= 20.0
		while _cover(hd, l, l.bore.y + 20.0) < 16.0:
			l.bore.y += 20.0
	for k in hd.size():
		var q: Vector2 = Vector2(k % 151, k / 151) * 20.0 + _main.GRID_AT
		var h := hd[k]
		var d := (q - q.clamp(RECT.position, RECT.end)).length()
		if d < 130.0:
			h = lerpf(Y - 0.5, h, smoothstep(DEPTH + 8.0, 130.0, d))
		for l in links:
			if l.box.has_point(q) and not (q.y < l.bore.x and q.y > l.bore.y):
				var s := along(l, q)
				var past := maxf(-s.x, s.x - l.length)
				var off := maxf(absf(s.y), past)
				if off < 75.0:
					h = lerpf(point(l, clampf(s.x, 0.0, l.length), clampf(s.y, -29.0, 29.0)).y - 0.6, h, smoothstep(29.0, 75.0, off))
		if h != hd[k]:
			hd[k] = minf(h, hd[k]) if done[k] else h
			done[k] = 1
	_land = hd.duplicate()

# The two cells over each tunnel mouth would hang across the road: they are not drawn, _portal() closes the gap.
func hole(c: Vector3) -> bool:
	if _main.mountain.covers(c): # drawn there
		return true
	for l in links:
		if absf(c.x - TUNNEL_X) < 20.0 and ((c.z < l.bore.x and c.z > l.bore.x - 20.0) or (c.z > l.bore.y and c.z < l.bore.y + 20.0)):
			return true
	return false

# For the collider only: a trench where the tunnel runs. Nobody can drive on the mountain above it.
func open_tunnel(hd: PackedFloat32Array) -> void:
	for l in links:
		var z := l.bore.x
		while z >= l.bore.y:
			for x: float in [-20.0, 0.0, 20.0]:
				var g: Vector2 = (Vector2(TUNNEL_X + x, z) - _main.GRID_AT) / 20.0
				hd[int(g.y) * 151 + int(g.x)] = height(l, along(l, Vector2(TUNNEL_X, z)).x) - 0.6
			z -= 20.0

# Draws the new land, in three strips so that the ones out of sight cost nothing.
func draw_land(world: Node, mat: Material) -> void:
	for part in 3:
		var v := PackedVector3Array()
		var n := PackedVector3Array()
		var col := PackedColorArray()
		var idx := PackedInt32Array()
		for r in range(part * 50, part * 50 + 51):
			for c in 151:
				var k := r * 151 + c
				var p := Vector3(c * 20.0 + _main.GRID_AT.x, _land[k], r * 20.0 + _main.GRID_AT.y)
				var e := Vector3(_land[k - mini(c, 1)] - _land[k + mini(150 - c, 1)], 40.0, _land[k - mini(r, 1) * 151] - _land[k + 151]).normalized()
				v.append(p)
				n.append(e)
				col.append(Color(0.22, 0.418, 0.15).lerp(Color(0.42, 0.40, 0.37), smoothstep(0.12, 0.35, 1.0 - e.y)).lerp(Color(0.95, 0.957, 0.976), smoothstep(195.0, 225.0, p.y)))
				if c < 150 and r < part * 50 + 50:
					var i := v.size() - 1
					if not hole(p + Vector3(10, 0, 10)):
						idx.append_array([i, i + 1, i + 151, i + 1, i + 152, i + 151])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = col
		arr[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.name = "NorthLand%d" % part
		mi.mesh = mesh
		mi.visibility_range_end = 3300.0 # all of it from JUNOON PEAK
		world.add_child(mi)

# ---------------- Clearing what stood here ----------------
func _blocked(q: Vector2) -> bool:
	if RECT.grow(DEPTH + 10.0).has_point(q) or _main.mountain.close(q):
		return true
	for l in links:
		if l.box.has_point(q):
			var s := along(l, q)
			if s.x > LANE and s.x < l.length and absf(s.y) < (32.0 if s.x < 32.0 else 21.0) and not (q.y < l.bore.x - 10.0 and q.y > l.bore.y + 10.0):
				return true
	return false

# Trees, rocks and lamp posts are stored one after the other in one mesh (`chunk` vertices each; a tree top is two cones of 21): drop those in the way
# and move the rest with the ground.
func clear_props(world: Node, before: PackedFloat32Array, after: PackedFloat32Array) -> void:
	for job: Array in [["Trees", [36, 21]], ["Rocks", [60]], ["Lamps", [24]]]:
		var mi := world.find_child(job[0], true, false) as MeshInstance3D
		var mesh := ArrayMesh.new()
		for s in mi.mesh.get_surface_count():
			var chunk: int = job[1][s]
			var arr := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			assert(v.size() % chunk == 0)
			var gone := PackedByteArray()
			gone.resize(v.size() / chunk)
			for c in gone.size():
				var mid := Vector3.ZERO
				for i in chunk:
					mid += v[c * chunk + i] / chunk
				var q := Vector2(mid.x, mid.z)
				gone[c] = int(_blocked(q))
				var up := _ground(after, q) - _ground(before, q)
				if absf(up) > 0.05:
					for i in chunk:
						v[c * chunk + i].y += up
			var idx := PackedInt32Array()
			for i: int in arr[Mesh.ARRAY_INDEX]:
				if not gone[i / chunk]:
					idx.append(i)
			arr[Mesh.ARRAY_VERTEX] = v
			arr[Mesh.ARRAY_INDEX] = idx
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			mesh.surface_set_material(s, mi.mesh.surface_get_material(s))
		mi.mesh = mesh
	# The ring's edge line stops at the junction. Its shoulder and bank run on a little way under the new asphalt: no gap.
	for nm: String in ["ShoulderL", "ShoulderR", "SkirtL", "SkirtR", "EdgeL", "EdgeR"]:
		var mi := world.find_child(nm, true, false) as MeshInstance3D
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var old: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var idx := PackedInt32Array()
		for t in range(0, old.size(), 3):
			var c := mi.transform * ((v[old[t]] + v[old[t + 1]] + v[old[t + 2]]) / 3.0)
			var cut := false
			for l in links:
				if l.box.has_point(Vector2(c.x, c.z)):
					var s := along(l, Vector2(c.x, c.z))
					cut = cut or (s.x > LANE - 0.5 and s.x < 50.0 and absf(s.y) < _wide(l, maxf(s.x, LANE + 1.0)) + (2.0 if nm.begins_with("Edge") else -1.5))
			if not cut:
				idx.append_array([old[t], old[t + 1], old[t + 2]])
		if idx.size() == old.size():
			continue
		arr[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(0, mi.mesh.surface_get_material(0))
		mi.mesh = mesh
		for cs: CollisionShape3D in mi.find_children("*", "CollisionShape3D", true, false):
			cs.shape = mesh.create_trimesh_shape()

func _ground(hd: PackedFloat32Array, q: Vector2) -> float:
	var g: Vector2 = (q - _main.GRID_AT) / 20.0
	var i := clampi(int(g.x), 0, 149)
	var j := clampi(int(g.y), 0, 299)
	var f := Vector2(g.x - i, g.y - j)
	return lerpf(lerpf(hd[j * 151 + i], hd[j * 151 + i + 1], f.x), lerpf(hd[(j + 1) * 151 + i], hd[(j + 1) * 151 + i + 1], f.x), f.y)

# ---------------- Building it ----------------
func build(asphalt: Material, gravel: Material, grass: Material) -> void:
	add_to_group(&"headlights")
	var sh := Shader.new()
	sh.code = FACADE
	_facade = ShaderMaterial.new()
	_facade.shader = sh
	_walls = StaticBody3D.new()
	_walls.name = "CityWalls"
	_walls.add_to_group(&"rail") # the car slides along house fronts and hedges instead of stopping dead
	var pm := PhysicsMaterial.new()
	pm.friction = 0.05
	pm.bounce = 0.0
	_walls.physics_material_override = pm
	add_child(_walls)
	_streets(asphalt)
	_blocks()
	_lamps()
	for n in get_children():
		if n is MeshInstance3D:
			n.visibility_range_end = 2300.0 # from the valley the mountains hide the city
	for k in links.size():
		_link_road(k, asphalt, gravel)
		_tunnel(k, grass)
	_forest()

func set_headlights(on: bool) -> void: # called by weather.gd
	_facade.set_shader_parameter("night", 1.0 if on else 0.0)
	for n in _night:
		n.visible = on

func _mesh(st: SurfaceTool, mat: Material, nm: String, shadow := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

func _st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, uv := Rect2()) -> void:
	var v := [a, b, c, d]
	var t := [uv.position, Vector2(uv.end.x, uv.position.y), uv.end, Vector2(uv.position.x, uv.end.y)]
	var order := [0, 1, 2, 0, 2, 3]
	if (c - a).cross(b - a).dot(out) < 0.0:
		order = [0, 2, 1, 0, 3, 2]
	for i: int in order:
		st.set_normal(out)
		st.set_uv(t[i])
		st.add_vertex(v[i])

# Flat rectangle on the ground from corner a to corner b.
func _flat(st: SurfaceTool, a: Vector2, b: Vector2, y: float) -> void:
	_quad(st, Vector3(a.x, y, a.y), Vector3(b.x, y, a.y), Vector3(b.x, y, b.y), Vector3(a.x, y, b.y), Vector3.UP)

func _box(st: SurfaceTool, r: Rect2, y0: float, y1: float) -> void: # no underside
	_flat(st, r.position, r.end, y1)
	for e: Array in _edges(r):
		_quad(st, Vector3(e[0].x, y0, e[0].y), Vector3(e[1].x, y0, e[1].y), Vector3(e[1].x, y1, e[1].y), Vector3(e[0].x, y1, e[0].y), Vector3(e[2].x, 0, e[2].y))

func _edges(r: Rect2) -> Array: # [from, to, outward]
	var a := r.position
	var c := r.end
	return [[a, Vector2(c.x, a.y), Vector2(0, -1)], [Vector2(c.x, a.y), c, Vector2(1, 0)], [c, Vector2(a.x, c.y), Vector2(0, 1)], [Vector2(a.x, c.y), a, Vector2(-1, 0)]]

func _wall(r: Rect2, h := 6.0) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(r.size.x, h + 1.0, r.size.y)
	cs.position = Vector3(r.get_center().x, Y + (h - 1.0) * 0.5, r.get_center().y)
	_walls.add_child(cs)

func _colour(c: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

func _paving(c: Color, scale_: float, grass := false) -> Material:
	if not _main.Gfx.high():
		return _colour(c)
	return _main.Gfx._surface_mat(c, scale_, 0.3 if grass else 0.12, 0.2, 0.0 if grass else 0.15, 0.85, 1.0, 0.3 if grass else 0.1, false)

func _streets(asphalt: Material) -> void:
	# One slab carries the whole grid: a single flat box has no joints to snag the car. Its parent's name gives the grip.
	var ground := Node3D.new()
	ground.name = "RoadCity"
	add_child(ground)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(RECT.size.x, 2.0, RECT.size.y)
	cs.position = Vector3(RECT.get_center().x, Y - 1.0, RECT.get_center().y)
	body.add_child(cs)
	ground.add_child(body)
	var st := _st()
	_flat(st, RECT.position, RECT.end, Y)
	_mesh(st, asphalt, "City asphalt")

	var paint := _st()
	var hedge := _st()
	var kerb := _st()
	for along_x: bool in [false, true]:
		var cross: Array = COLS if along_x else ROWS
		for line: float in (ROWS if along_x else COLS):
			for i in cross.size() - 1:
				var at := func(u: float, v: float) -> Vector2: return MID + (Vector2(u, line + v) if along_x else Vector2(line + v, u))
				var a: float = cross[i] + 13.0
				var b: float = cross[i + 1] - 13.0
				for v: float in [-HALF + 0.35, -MEDIAN - 0.45, MEDIAN + 0.3, HALF - 0.5]:
					_flat(paint, at.call(a - 1.0, v), at.call(b + 1.0, v + 0.15), Y + 0.02)
				for k in int((b - a) / 9.0):
					for v: float in [-4.4, 4.4]:
						_flat(paint, at.call(a + 3.0 + k * 9.0, v - 0.08), at.call(a + 6.0 + k * 9.0, v + 0.08), Y + 0.02)
				for end: float in [cross[i] + 8.6, cross[i + 1] - 11.4]: # zebra crossings
					for k in 15:
						_flat(paint, at.call(end, -7.5 + k), at.call(end + 2.8, -7.0 + k), Y + 0.02)
				# hedge with pointed ends, so a clumsy car is turned aside instead of stopped
				var tip: float = MEDIAN * 2.5
				_box(kerb, _span(at.call(a + tip, -MEDIAN), at.call(b - tip, MEDIAN)), Y, Y + 0.22)
				_box(hedge, _span(at.call(a + tip + 0.3, -MEDIAN + 0.25), at.call(b - tip - 0.3, MEDIAN - 0.25)), Y + 0.2, Y + 0.85)
				_wall(_span(at.call(a + tip, -MEDIAN), at.call(b - tip, MEDIAN)), 2.0)
				for e: Array in [[a, a + tip], [b, b - tip]]:
					var wedge := CollisionShape3D.new()
					var hull := ConvexPolygonShape3D.new()
					var nose: Vector2 = at.call(e[0], 0.0)
					var pts := PackedVector3Array()
					for q: Vector2 in [nose, at.call(e[1], -MEDIAN), at.call(e[1], MEDIAN)]:
						for h: float in [-1.0, 2.0]:
							pts.append(Vector3(q.x - nose.x, h, q.y - nose.y))
					hull.points = pts # before it goes into the shape node: an empty hull is an error
					wedge.shape = hull
					wedge.position = Vector3(nose.x, Y, nose.y)
					_walls.add_child(wedge)
					for s: float in [-MEDIAN, MEDIAN]:
						var p0: Vector2 = at.call(e[0], 0.0)
						var p1: Vector2 = at.call(e[1], s)
						var p2: Vector2 = at.call(e[1], 0.0)
						var out := Vector2(p1.y - p0.y, p0.x - p1.x)
						out *= signf(out.dot(p1 - p2))
						_quad(kerb, Vector3(p0.x, Y, p0.y), Vector3(p1.x, Y, p1.y), Vector3(p1.x, Y + 0.22, p1.y), Vector3(p0.x, Y + 0.22, p0.y), Vector3(out.x, 0, out.y).normalized())
						_quad(kerb, Vector3(p0.x, Y + 0.22, p0.y), Vector3(p1.x, Y + 0.22, p1.y), Vector3(p2.x, Y + 0.22, p2.y), Vector3(p2.x, Y + 0.22, p2.y), Vector3.UP)
	_mesh(paint, _colour(Color(0.8, 0.8, 0.72), 0.8), "City road paint")
	_mesh(hedge, _colour(Color(0.17, 0.33, 0.10), 1.0), "Median hedge")
	_mesh(kerb, _colour(Color(0.62, 0.60, 0.55)), "Median kerb")

func _span(a: Vector2, b: Vector2) -> Rect2:
	return Rect2(a, b - a).abs()

# Sweeps a profile, points (m to the left, m up), along link l from a to b. Its visible side is to the right of the
# profile's own path: walk up a left-hand face, over the top and down the right-hand one.
func _sweep(st: SurfaceTool, l: Link, a: float, b: float, line: Array) -> void:
	var s := a
	while s < b - 0.01:
		var e := minf(s + 10.0, b)
		var f := dir_at(l, (s + e) * 0.5)
		for i in line.size() - 1:
			var p: Vector2 = line[i]
			var q: Vector2 = line[i + 1]
			var n := Vector2(q.y - p.y, p.x - q.x).normalized()
			_quad(st, point(l, s, p.x) + Vector3.UP * p.y, point(l, s, q.x) + Vector3.UP * q.y,
				point(l, e, q.x) + Vector3.UP * q.y, point(l, e, p.x) + Vector3.UP * p.y, Vector3(f.y * n.x, n.y, -f.x * n.x))
		s = e

const JERSEY := [Vector2(0.3, 0), Vector2(0.12, 0.9), Vector2(-0.12, 0.9), Vector2(-0.3, 0)] # concrete barrier

func _link_road(k: int, asphalt: Material, gravel: Material) -> void:
	var l := links[k]
	var bore := Vector2(along(l, Vector2(TUNNEL_X, l.bore.x)).x, along(l, Vector2(TUNNEL_X, l.bore.y)).x)
	var rows: Array[float] = []
	var s := LANE - 2.0 # laps over the edge of the ring, which bends away a little
	while s < l.length - 0.1:
		rows.append(s)
		s += 1.0 if s < 20.0 else (5.0 if s < 120.0 else 10.0)
	rows.append(l.length)
	var road := _st()
	var under := _st() # the part in the tunnel
	var side := _st()
	for i in rows.size() - 1:
		var a := rows[i]
		var b := rows[i + 1]
		var wa := _wide(l, a)
		var wb := _wide(l, b)
		var strips := 8 if a < 50.0 else 2 # beside the ring the surface is not flat
		for k2 in strips:
			var o := [k2 * 2.0 / strips - 1.0, (k2 + 1) * 2.0 / strips - 1.0]
			var up_a := Vector3.UP * 0.035 * (1.0 - smoothstep(10.0, 16.0, a)) # over the ring's shoulder
			var up_b := Vector3.UP * 0.035 * (1.0 - smoothstep(10.0, 16.0, b))
			_quad(under if a > bore.x and b < bore.y else road, point(l, a, wa * o[0]) + up_a, point(l, a, wa * o[1]) + up_a, point(l, b, wb * o[1]) + up_b, point(l, b, wb * o[0]) + up_b, Vector3.UP)
		if a < LANE + 0.5: # the ring's own shoulder
			continue
		for o: float in [-1.0, 1.0]:
			var drop := Vector3.DOWN
			var fa := wa + lerpf(7.0, 2.6, smoothstep(24.0, 40.0, a)) # flat right up to the rail in the junction's corners
			var fb := wb + lerpf(7.0, 2.6, smoothstep(24.0, 40.0, b))
			_quad(side, point(l, a, wa * o), point(l, a, fa * o) + drop * 0.12, point(l, b, fb * o) + drop * 0.12, point(l, b, wb * o), Vector3.UP)
			_quad(side, point(l, a, fa * o) + drop * 0.12, point(l, a, (fa + 4.4) * o) + drop * 1.6, point(l, b, (fb + 4.4) * o) + drop * 1.6, point(l, b, fb * o) + drop * 0.12, Vector3.UP)
	_mesh(road, asphalt, "RoadLink%d" % k).create_trimesh_collision()
	var um := _mesh(under, asphalt, "RoadTunnel%d" % k)
	um.create_trimesh_collision()
	um.layers = 2 # main's sun does not light layer 2
	_mesh(side, gravel, "ShoulderLink%d" % k).create_trimesh_collision()

	# Paint: edge lines, a double line down the middle until the barrier starts, lane dashes on each side of it.
	var paint := _st()
	s = LANE + FILLET
	while s < l.length - 6.0:
		var e := minf(s + 5.0, l.length - 6.0)
		var split := s >= MERGE + 25.0 and s < l.length - 45.0
		var gap := 1000.0
		for g in l.gaps:
			gap = minf(gap, absf(s + 2.5 - g))
		split = split and gap > 44.0
		for o: float in [-1.0, 1.0]:
			if gap < 17.0: # the lines stop at the mountain road's junctions
				break
			var w0 := (_wide(l, s) - 0.35) * o
			var w1 := (_wide(l, e) - 0.35) * o
			_quad(paint, point(l, s, w0) + Vector3.UP * 0.03, point(l, s, w0 + 0.16) + Vector3.UP * 0.03, point(l, e, w1 + 0.16) + Vector3.UP * 0.03, point(l, e, w1) + Vector3.UP * 0.03, Vector3.UP)
			var m := (0.95 if split else 0.18) * o
			_sweep(paint, l, s, e, [Vector2(m + 0.07, 0.03), Vector2(m - 0.07, 0.03)])
			if int(s / 5.0) % 3 == 0 and s > 60.0:
				_sweep(paint, l, s, s + 4.0, [Vector2(5.4 * o + 0.08, 0.03), Vector2(5.4 * o - 0.08, 0.03)])
		s += 5.0
	_mesh(paint, _colour(Color(0.8, 0.8, 0.72), 0.8), "Highway paint")

	# The barrier in the middle, with a yellow nose at either end.
	var parts := [[MERGE + 30.0, bore.x, 1], [bore.x, bore.y, 2], [bore.y, l.length - 45.0, 1]]
	var noses := [[MERGE + 27.0, MERGE + 30.0, MERGE + 27.0, -1.0], [l.length - 45.0, l.length - 42.0, l.length - 42.0, 1.0]]
	for g in l.gaps:
		for part: Array in parts:
			if part[0] < g and g < part[1]:
				parts.append([g + 44.0, part[1], part[2]])
				part[1] = g - 44.0
				break
		noses.append_array([[g - 44.0, g - 41.0, g - 41.0, 1.0], [g + 41.0, g + 44.0, g + 41.0, -1.0]])
	for part: Array in parts:
		var st := _st()
		_sweep(st, l, part[0], part[1], JERSEY)
		var mi := _mesh(st, _colour(Color(0.62, 0.61, 0.58)), "Barrier")
		mi.layers = part[2]
		mi.create_trimesh_collision() # only a backup: guard() already keeps the car off it
		mi.get_child(0).add_to_group(&"rail")
	var nose := _st()
	for e: Array in noses:
		_sweep(nose, l, e[0], e[1], JERSEY)
		var c := []
		for q: Vector2 in JERSEY:
			c.append(point(l, e[2], q.x) + Vector3.UP * q.y)
		var f: Vector2 = dir_at(l, e[2]) * e[3]
		_quad(nose, c[0], c[1], c[2], c[3], Vector3(f.x, 0, f.y))
	_mesh(nose, _colour(Color(0.85, 0.62, 0.05)), "Barrier nose")

	# City gate, signs over the highway, and a board on the mountain road from each direction.
	var green := Color(0.05, 0.28, 0.16)
	for g: Array in [[l.length - 14.0, 0.0, "NOORABAD", 1.0], [l.length - 14.0, 0.0, "MOUNTAIN ROAD", -1.0], [130.0, -5.4, "NOORABAD  %.1f km" % ((l.length - 130.0) / 1000.0), 1.0],
			[bore.x - 120.0, -5.4, "TUNNEL  120 m", 1.0], [bore.y + 120.0, 5.4, "TUNNEL  120 m", -1.0], [l.length - 220.0, 5.4, "MOUNTAIN ROAD  %.1f km" % ((l.length - 220.0) / 1000.0), -1.0]]:
		var f: Vector2 = dir_at(l, g[0])
		var c: Vector3 = point(l, g[0], g[1])
		_board(c + Vector3.UP * 7.4 - Vector3(f.x, 0, f.y) * 0.3 * g[3], -f * g[3], g[2], Vector2(24.0 if g[1] == 0.0 else 9.6, 2.2), green, Color(1, 0.95, 0.8))
		if g[1] != 0.0:
			_board(point(l, g[0], 0.0) + Vector3.UP * 7.4, f, "", Vector2(25.4, 0.35), Color(0.35, 0.37, 0.38), Color.WHITE)
		var posts := _st()
		for o: float in [-12.6, 12.6]:
			var p := point(l, g[0], o)
			var w := 0.7 if g[1] == 0.0 else 0.2
			_box(posts, Rect2(p.x - w, p.z - w, w * 2.0, w * 2.0), p.y - 1.5, p.y + (8.5 if g[1] == 0.0 else 7.6))
		_mesh(posts, _colour(Color(0.70, 0.62, 0.48) if g[1] == 0.0 else Color(0.35, 0.37, 0.38)), "Sign posts", true)
	var to := MID + Vector2(COLS[2] - 15.0, HALF + 0.5) # in town, before the turn to the highway
	_board(Vector3(to.x, Y + 5.6, to.y), Vector2(-1, 0), "HIGHWAY >>", Vector2(7.5, 1.9), green, Color.WHITE)
	var pole := _st()
	_box(pole, Rect2(to.x + 0.1, to.y - 0.1, 0.2, 0.2), Y, Y + 6.5)
	_mesh(pole, _colour(Color(0.35, 0.37, 0.38)), "Sign post", true)
	for way: int in [1, -1]:
		var i := posmod(l.ring - 11 * way, _main._trk.size())
		var t: Vector2 = _main._tangent(i) * way
		var at: Vector3 = _main._guard_point(i, l.side * 9.6)
		_board(at + Vector3.UP * 2.6, -t, "CITY >>" if l.side * way < 0.0 else "<< CITY", Vector2(4.4, 1.5), green, Color.WHITE)

# ---------------- Tunnel ----------------
func _tunnel(k: int, grass: Material) -> void:
	var l := links[k]
	var a := along(l, Vector2(TUNNEL_X, l.bore.x)).x
	var b := along(l, Vector2(TUNNEL_X, l.bore.y)).x
	var tube := _st()
	var strips := _st()
	var pools: Array[Transform3D] = []
	var s := a
	while s < b - 0.01:
		var e := minf(s + 20.0, b)
		var shade := 1.0 if int((s - a) / 20.0) % 2 == 0 else 0.9 # panels: they show the speed
		for part: Array in [[Color(0.66, 0.63, 0.55), [Vector2(-TUBE, -0.4), Vector2(-TUBE, 2.8)]], [Color(0.36, 0.36, 0.37), [Vector2(-TUBE, 2.8), Vector2(-TUBE, 4.8), Vector2(-8.5, 7.2), Vector2(8.5, 7.2), Vector2(TUBE, 4.8), Vector2(TUBE, 2.8)]],
				[Color(0.66, 0.63, 0.55), [Vector2(TUBE, 2.8), Vector2(TUBE, -0.4)]]]:
			tube.set_color(part[0] * shade)
			_sweep(tube, l, s, e, part[1])
		for o: float in [-5.4, 5.4]:
			_sweep(strips, l, s + 6.0, minf(s + 14.0, b), [Vector2(o - 0.25, 7.12), Vector2(o + 0.25, 7.12)])
			pools.append(Transform3D(Basis(Vector3.UP, PI * 0.5), point(l, minf(s + 10.0, b), o) + Vector3.UP * 0.07))
		s = e
	var tm := _colour(Color.WHITE, 0.7)
	tm.vertex_color_use_as_albedo = true
	tm.emission_enabled = true # its own lamps, day and night
	tm.emission = Color(0.30, 0.23, 0.13)
	var mi := _mesh(tube, tm, "Tunnel")
	mi.layers = 2
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED # keeps the sun off the car
	var lm := _colour(Color(1.0, 0.90, 0.68))
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mesh(strips, lm, "Tunnel lamps")
	var pool := PlaneMesh.new()
	pool.size = Vector2(17, 11)
	var gm := _glow()
	gm.albedo_color = Color(0.7, 0.7, 0.7)
	pool.material = gm
	_lamp = OmniLight3D.new()
	_lamp.light_color = Color(1.0, 0.85, 0.6)
	_lamp.omni_range = 26.0
	_lamp.visible = false
	add_child(_lamp)
	_main._mm(pool, pools, false).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_portal(l, l.bore.x, a, 1.0, grass)
	_portal(l, l.bore.y, b, -1.0, grass)

# One real light goes along with the car in the tunnel and swells at every lamp: a light for each would be too much for a phone.
func _process(_delta: float) -> void:
	var p: Vector3 = _main.car.global_position
	_lamp.visible = in_tunnel(p)
	if _lamp.visible:
		_lamp.global_position = p + Vector3.UP * 5.0
		_lamp.light_energy = 1.7 - 0.6 * cos((links[0].bore.x - p.z) / 20.0 * TAU)

# Concrete front of a tunnel mouth at z, facing `way`, and the slope from its top back to the hill.
func _portal(l: Link, z: float, s: float, way: float, grass: Material) -> void:
	var y := point(l, s, 0.0).y
	var top := y + 14.0
	var st := _st()
	var at := func(x: float, h: float) -> Vector3: return Vector3(TUNNEL_X + x, h, z)
	var out := Vector3(0, 0, way)
	for o: float in [-1.0, 1.0]:
		_quad(st, at.call(20.0 * o, y - 2.0), at.call(TUBE * o, y - 2.0), at.call(TUBE * o, top), at.call(20.0 * o, top), out)
		_quad(st, at.call(TUBE * o, y + 4.8), at.call(TUBE * o, y + 7.2), at.call(8.5 * o, y + 7.2), at.call(8.5 * o, y + 7.2), out)
	_quad(st, at.call(-TUBE, y + 7.2), at.call(TUBE, y + 7.2), at.call(TUBE, top), at.call(-TUBE, top), out)
	_box(st, Rect2(TUNNEL_X - 20.6, z - 0.6, 41.2, 1.2), top - 0.2, top + 0.7)
	var hill := _st()
	hill.set_color(Color(0.26, 0.41, 0.19))
	var back := z - 20.0 * way
	var up := []
	for x: float in [-20.0, 0.0, 20.0]:
		up.append(Vector3(TUNNEL_X + x, _ground(_land, Vector2(TUNNEL_X + x, back)), back))
	for i in 2:
		var p: Vector3 = at.call(-20.0 + 20.0 * i, top)
		var q: Vector3 = at.call(20.0 * i, top)
		var n: Vector3 = (up[i] - p).cross(q - p).normalized()
		_quad(hill, p, q, up[i + 1], up[i], n * signf(n.y))
	for o: float in [-1.0, 1.0]:
		var e: Vector3 = up[0] if o < 0.0 else up[2]
		_quad(st, at.call(20.0 * o, y - 2.0), at.call(20.0 * o, top), e, e, Vector3(o, 0, 0))
	_mesh(st, _paving(Color(0.50, 0.48, 0.45), 0.12), "Portal", true)
	_mesh(hill, grass, "Portal slope")
	_board(Vector3(TUNNEL_X, y + 10.4, z + 0.2 * way), Vector2(0, way), "PAHAAR TUNNEL", Vector2(17.0, 2.2), Color(0.10, 0.14, 0.30), Color(1, 0.95, 0.8))

# Pines and broadleaf trees along the highway north of the mountains. Rails keep the car away, so they are not solid.
func _forest() -> void:
	var nz := FastNoiseLite.new()
	nz.seed = 3
	nz.frequency = 0.006
	var kinds := [_main._baked([[_main._trunk(0.28, 2.4), Vector3(0, 1.2, 0), Color(0.22, 0.15, 0.09)], [_main._cone(2.4, 5.0), Vector3(0, 4.2, 0), Color(0.09, 0.21, 0.08)], [_main._cone(1.7, 4.0), Vector3(0, 6.8, 0), Color(0.11, 0.25, 0.09)]]),
		_main._baked([[_main._trunk(0.25, 3.0), Vector3(0, 1.5, 0), Color(0.22, 0.15, 0.09)], [_main._ball(2.3, 6, 3), Vector3(0, 4.4, 0), Color(0.14, 0.29, 0.08)]])]
	for band in 4: # by distance, so the far ones can be left out
		for kind in 2:
			var trees: Array[Transform3D] = []
			for i in 170:
				var q := Vector2(_rng.randf_range(-650.0, 450.0), -1900.0 - 420.0 * (band + _rng.randf()))
				if _blocked(q) or nz.get_noise_2dv(q) < 0.02:
					continue
				var h := _ground(_land, q)
				if h < 95.0:
					trees.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.8, 1.5)), Vector3(q.x, h - 0.3, q.y)))
			if not trees.is_empty():
				var mm: GeometryInstance3D = _main._mm(kinds[kind], trees, false)
				mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mm.visibility_range_end = 1100.0

# Guardrail lines for main._build_guardrails: [points from the ring to the city, side]
func rails() -> Array:
	var out := []
	for l in links:
		for o: float in [1.0, -1.0]:
			var pts := PackedVector3Array()
			var end := l.ring + int(MOUTH / 6.0 * o * signf(Vector2(dir_at(l, 0).y, -dir_at(l, 0).x).dot(_main._tangent(l.ring))))
			pts.append(_main._guard_point(end, _main._guard_face[end] * l.side))
			for k in range(1, 5):
				var t := k * PI * 0.5 / 5.0
				pts.append(point(l, MOUTH - (MOUTH - RAIL) * cos(t), o * (MOUTH - (MOUTH - RAIL) * sin(t))))
			var s := MOUTH
			while s < l.length - 3.0:
				pts.append(point(l, s, o * _rail_off(l, s)))
				s += 6.0 if s < 100.0 else 10.0
			pts.append(point(l, l.length, o * _rail_off(l, l.length)))
			out.append([pts, o])
	return out

# A sign on a board, facing `face`.
func _board(at: Vector3, face: Vector2, text: String, size: Vector2, col: Color, ink: Color) -> void:
	var n := Node3D.new()
	var z := Vector3(face.x, 0, face.y).normalized()
	n.transform = Transform3D(Basis(Vector3.UP.cross(z), Vector3.UP, z), at)
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	mi.mesh.size = Vector3(size.x, size.y, 0.16)
	mi.material_override = _colour(col, 0.6)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(mi)
	add_child(n)
	mi.visibility_range_end = 60.0 + size.x * 25.0
	if text == "":
		return
	var l := Label3D.new()
	l.text = text
	l.font_size = 96
	l.pixel_size = minf(size.y * 0.0075, size.x * 1.35 / (96.0 * text.length()))
	l.modulate = ink
	l.outline_size = 0
	l.position.z = 0.1
	n.add_child(l)
	l.visibility_range_end = mi.visibility_range_end

# ---------------- Houses ----------------
func _blocks() -> void:
	var paving := _st()
	var line := _st()
	for i in 3:
		for j in 2:
			var a := MID + Vector2(COLS[i] + HALF, ROWS[j] + HALF)
			var r := _span(a, MID + Vector2(COLS[i + 1] - HALF, ROWS[j + 1] - HALF))
			_box(paving, r, Y - 0.1, Y + 0.05)
			for e: Array in _edges(r):
				_kerb(line, e[0], e[1], -e[2])
			if i == 1 and j == 0:
				_park(r)
			else:
				_houses(r.grow(HALF - FRONT), i == 1 and j == 1, "Block %d%d" % [i, j])
				_wall(r.grow(HALF - FRONT), 12.0)
	# Outside the grid: one row of houses, open where a link leaves.
	var inner := RECT.grow(HALF - FRONT)
	for e: Array in _edges(inner):
		var d: Vector2 = (e[1] - e[0]).normalized()
		var long: float = e[0].distance_to(e[1])
		var gaps := []
		for q: Dictionary in LINKS:
			if q.out == e[2]:
				gaps.append((q.gate - e[0]).dot(d))
		var from := -DEPTH - WALK
		var st := _st()
		gaps.append(INF)
		for g: float in gaps:
			var to := minf(g - HALF - WALK, long + DEPTH + WALK)
			var a: Vector2 = e[0] + d * from
			var b: Vector2 = e[0] + d * to
			_box(paving, _span(a, b + e[2] * (WALK + DEPTH + 1.0)), Y - 1.5, Y + 0.05)
			_kerb(line, e[0] + d * maxf(from, 0.0), e[0] + d * minf(to, long), e[2])
			var row_a: float = maxf(from, -WALK)
			var row_b: float = minf(to, long + WALK)
			_row(st, e[0] + d * row_a + e[2] * (FRONT - HALF), d, row_b - row_a, -e[2])
			_wall(_span(e[0] + d * row_a + e[2] * (FRONT - HALF), e[0] + d * row_b + e[2] * (FRONT - HALF + DEPTH)), 12.0)
			from = g + HALF + WALK
		_mesh(st, _facade, "Houses", true)
	_mesh(paving, _paving(Color(0.42, 0.40, 0.37), 0.5), "Footpaths")
	var stripes := Image.create(2, 1, false, Image.FORMAT_RGB8)
	stripes.set_pixel(0, 0, Color(0.85, 0.68, 0.10))
	stripes.set_pixel(1, 0, Color(0.08, 0.08, 0.08))
	var km := _colour(Color.WHITE)
	km.albedo_texture = ImageTexture.create_from_image(stripes)
	km.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	_mesh(line, km, "Kerb stripes")

func _kerb(st: SurfaceTool, a: Vector2, b: Vector2, inward: Vector2) -> void:
	var c := b + inward * 0.35
	var d := a + inward * 0.35
	_quad(st, Vector3(a.x, Y + 0.06, a.y), Vector3(b.x, Y + 0.06, b.y), Vector3(c.x, Y + 0.06, c.y), Vector3(d.x, Y + 0.06, d.y), Vector3.UP, Rect2(0, 0, a.distance_to(b) / 3.0, 1))

func _houses(r: Rect2, garage: bool, nm: String) -> void:
	var st := _st()
	for e: Array in _edges(r):
		var d: Vector2 = (e[1] - e[0]).normalized()
		var long: float = e[0].distance_to(e[1])
		var in_ := DEPTH if e[2].y == 0.0 else 0.0 # the side rows fit between the front and back rows
		if garage and e[2].y < 0.0:
			var w := 26.0
			var g0 := 8.0
			_row(st, e[0], d, g0, e[2])
			_garage(st, e[0] + d * g0, d, w, e[2])
			_row(st, e[0] + d * (g0 + w), d, long - g0 - w, e[2])
		else:
			_row(st, e[0] + d * in_, d, long - in_ * 2.0, e[2])
	_mesh(st, _facade, nm, true)

const WALLS := [Color(0.72, 0.62, 0.46), Color(0.66, 0.60, 0.53), Color(0.60, 0.45, 0.34), Color(0.75, 0.70, 0.60), Color(0.47, 0.55, 0.55), Color(0.70, 0.52, 0.42), Color(0.56, 0.60, 0.48)]

# Houses wall to wall from `a` along `d`, facing `out`.
func _row(st: SurfaceTool, a: Vector2, d: Vector2, length: float, out: Vector2) -> void:
	while length > 0.5:
		var w := minf(_rng.randf_range(9.0, 17.0), length)
		if length - w < 8.0:
			w = length
		var floors := _rng.randi_range(2, 5) if _rng.randf() < 0.88 else _rng.randi_range(7, 10)
		_house(st, a, d, w, out, 3.8 + (floors - 1) * 3.2, WALLS[_rng.randi() % WALLS.size()] * _rng.randf_range(0.8, 1.05))
		a += d * w
		length -= w

func _house(st: SurfaceTool, a: Vector2, d: Vector2, w: float, out: Vector2, h: float, tint: Color, shops := true) -> void:
	var id := float(_rng.randi() % 97)
	var b := a + d * w
	var c := b - out * DEPTH
	var e := a - out * DEPTH
	st.set_color(tint)
	for s: Array in [[a, b, out, 0.0 if shops else 2.0], [b, c, d, 1.0], [c, e, -out, 1.0], [e, a, -d, 1.0]]:
		st.set_uv2(Vector2(s[3], id))
		_quad(st, Vector3(s[0].x, Y, s[0].y), Vector3(s[1].x, Y, s[1].y), Vector3(s[1].x, Y + h + 0.8, s[1].y), Vector3(s[0].x, Y + h + 0.8, s[0].y), Vector3(s[2].x, 0, s[2].y), Rect2(0, 0, s[0].distance_to(s[1]), h + 0.8))
	st.set_uv2(Vector2(2, id))
	st.set_color(Color(0.42, 0.40, 0.38))
	_flat(st, a, c, Y + h)
	# stair room and water tank on the roof
	var m := a + d * w * _rng.randf_range(0.3, 0.6) - out * DEPTH * 0.6
	st.set_color(tint * 0.9)
	_box(st, Rect2(m - Vector2(1.8, 1.8), Vector2(3.6, 3.6)), Y + h, Y + h + 2.6)
	st.set_color([Color(0.10, 0.18, 0.42), Color(0.12, 0.12, 0.13), Color(0.75, 0.75, 0.72)][_rng.randi() % 3])
	m += d * 2.7
	_box(st, Rect2(m - Vector2(0.7, 0.7), Vector2(1.4, 1.4)), Y + h, Y + h + 1.7)
	if not shops:
		return
	# awning, and balconies on some of the flats
	st.set_color([Color(0.55, 0.12, 0.10), Color(0.10, 0.32, 0.20), Color(0.12, 0.20, 0.42), Color(0.62, 0.42, 0.10)][_rng.randi() % 4])
	var p0 := a + d * 0.4
	var p1 := b - d * 0.4
	var lip := out * 1.5
	for up: float in [1.0, -1.0]:
		_quad(st, Vector3(p0.x, Y + 3.0, p0.y), Vector3(p1.x, Y + 3.0, p1.y), Vector3(p1.x + lip.x, Y + 2.5, p1.y + lip.y), Vector3(p0.x + lip.x, Y + 2.5, p0.y + lip.y), Vector3(out.x * 0.3, 1, out.y * 0.3).normalized() * up)
	if _rng.randf() < 0.45:
		st.set_color(tint * 1.1)
		var f := 3.8
		while f < h - 1.0:
			_box(st, _span(a + d * 1.0, b - d * 1.0 + out * 1.0), Y + f - 0.1, Y + f + 0.75)
			f += 3.2
	if _rng.randf() < 0.3 and not _names.is_empty():
		var mid := a + d * w * 0.5 + out * 0.15
		_board(Vector3(mid.x, Y + 4.3, mid.y) + Vector3(out.x, 0, out.y), out, _names.pop_front(), Vector2(minf(w - 1.0, 9.0), 1.1), Color(0.10, 0.14, 0.30), Color(1, 0.92, 0.7))

var _names := SHOPS.duplicate()

func _garage(st: SurfaceTool, a: Vector2, d: Vector2, w: float, out: Vector2) -> void:
	_house(st, a, d, w, out, 7.0, Color(0.16, 0.20, 0.30), false)
	for k in 3:
		var p := a + d * (1.5 + k * 8.0) + out * 0.08
		var q := p + d * 7.0
		st.set_uv2(Vector2(2, 0))
		st.set_color(Color(0.62, 0.10, 0.08) if k == 1 else Color(0.58, 0.60, 0.62))
		_quad(st, Vector3(p.x, Y, p.y), Vector3(q.x, Y, q.y), Vector3(q.x, Y + 4.4, q.y), Vector3(p.x, Y + 4.4, p.y), Vector3(out.x, 0, out.y))
	var m := a + d * w * 0.5 + out * 0.2
	_board(Vector3(m.x, Y + 6.1, m.y), out, "MIRZA MOTORS", Vector2(20.0, 2.2), Color(0.55, 0.06, 0.05), Color(1, 0.95, 0.85))

# Park on the west of the block, petrol station on its east edge.
func _park(r: Rect2) -> void:
	var p := Rect2(r.position + Vector2(3.3, 3.3), Vector2(r.size.x - 48.0, r.size.y - 6.6))
	_wall(p, 5.0)
	var hedge := _st()
	for e: Array in _edges(p):
		_box(hedge, _span(e[0], e[1] - e[2] * 1.2), Y, Y + 1.1)
	_mesh(hedge, _colour(Color(0.17, 0.33, 0.10), 1.0), "Park hedge")
	var grass := _st()
	_flat(grass, p.position, p.end, Y + 0.07)
	_mesh(grass, _paving(Color(0.13, 0.25, 0.07), 0.12, true), "Park grass")
	var trees: Array[Transform3D] = []
	for i in 34:
		var q := p.grow(-6.0)
		var at := q.position + Vector2(_rng.randf(), _rng.randf()) * q.size
		trees.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.8, 1.35)), Vector3(at.x, Y, at.y)))
	_main._mm(_main._baked([[_main._trunk(0.22, 3.0), Vector3(0, 1.5, 0), Color(0.22, 0.15, 0.09)],
		[_main._ball(2.0), Vector3(0, 4.2, 0), Color(0.12, 0.27, 0.07)], [_main._ball(1.4), Vector3(0.9, 5.3, 0.4), Color(0.15, 0.32, 0.09)]]), trees, false)
	# petrol station: canopy over two islands, small shop behind
	var s := Rect2(p.end.x + 4.0, r.get_center().y - 22.0, r.end.x - p.end.x - 8.0, 44.0)
	var st := _st()
	st.set_uv2(Vector2(2, 0))
	st.set_color(Color(0.85, 0.85, 0.82))
	var roof := s.grow_individual(-10.0, -8.0, -4.0, -8.0)
	_box(st, roof, Y + 5.2, Y + 6.2)
	_quad(st, Vector3(roof.position.x, Y + 5.2, roof.position.y), Vector3(roof.end.x, Y + 5.2, roof.position.y), Vector3(roof.end.x, Y + 5.2, roof.end.y), Vector3(roof.position.x, Y + 5.2, roof.end.y), Vector3.DOWN)
	for o: float in [-7.0, 7.0]:
		var isle := Rect2(roof.get_center().x - 6.0, roof.get_center().y + o - 0.6, 12.0, 1.2)
		_wall(isle, 4.0)
		st.set_color(Color(0.6, 0.6, 0.58))
		_box(st, isle, Y, Y + 0.25)
		for x: float in [0.4, 11.0]:
			_box(st, Rect2(isle.position + Vector2(x, 0.3), Vector2(0.6, 0.6)), Y, Y + 5.2)
		st.set_color(Color(0.70, 0.12, 0.08))
		for x: float in [3.2, 7.4]:
			_box(st, Rect2(isle.position + Vector2(x, 0.2), Vector2(1.3, 0.8)), Y + 0.25, Y + 2.0)
	st.set_color(Color(0.72, 0.68, 0.60))
	var shop := Rect2(p.end.x, s.get_center().y - 9.0, 5.0, 18.0)
	_box(st, shop, Y, Y + 3.6)
	_wall(shop, 4.0)
	_mesh(st, _facade, "Petrol station", true)
	_board(Vector3(roof.end.x + 0.1, Y + 5.7, roof.get_center().y), Vector2(1, 0), "NOOR PETROL", Vector2(14.0, 0.9), Color(0.05, 0.30, 0.18), Color.WHITE)

# ---------------- Street lamps ----------------
func _lamps() -> void:
	var poles: Array[Transform3D] = []
	for along_x: bool in [false, true]:
		var cross: Array = COLS if along_x else ROWS
		for line: float in (ROWS if along_x else COLS):
			for i in cross.size() - 1:
				for k in 4:
					var u: float = cross[i] + 30.0 + k * 30.0
					var q := MID + (Vector2(u, line) if along_x else Vector2(line, u))
					poles.append(Transform3D(Basis(Vector3.UP, 0.0 if along_x else PI * 0.5), Vector3(q.x, Y, q.y))) # arms across the street
	var st := _st()
	st.set_color(Color(0.30, 0.32, 0.33))
	_box(st, Rect2(-0.09, -0.09, 0.18, 0.18), 0.0, 8.0)
	for z: float in [-1.0, 1.0]:
		_box(st, _span(Vector2(-0.05, 0), Vector2(0.05, 2.6 * z)), 7.85, 7.97)
		_box(st, _span(Vector2(-0.16, 2.0 * z), Vector2(0.16, 3.0 * z)), 7.78, 7.92)
	var pm := _colour(Color(0.30, 0.32, 0.33), 0.6)
	st.set_material(pm)
	_main._mm(st.commit(), poles, false)
	# at night: a glow under each head and a pool of light on the road
	var gm := _glow()
	var pool := PlaneMesh.new()
	pool.size = Vector2(17, 13)
	pool.material = gm
	var bm := gm.duplicate() as StandardMaterial3D
	bm.albedo_color = Color.WHITE
	bm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	var bulb := QuadMesh.new()
	bulb.size = Vector2(1.6, 1.6)
	bulb.material = bm
	var pools: Array[Transform3D] = []
	var bulbs: Array[Transform3D] = []
	for t in poles:
		for z: float in [-1.0, 1.0]:
			pools.append(Transform3D(t.basis, t * Vector3(0, 0.07, 4.3 * z)))
			bulbs.append(Transform3D(Basis.IDENTITY, t * Vector3(0, 7.7, 2.5 * z)))
	for n: MultiMeshInstance3D in [_main._mm(pool, pools, false), _main._mm(bulb, bulbs, false)]:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.visible = false
		_night.append(n)

func _glow() -> StandardMaterial3D: # soft round light, added to what is behind it
	var g := GradientTexture2D.new()
	g.gradient = Gradient.new()
	g.gradient.colors = PackedColorArray([Color(1.0, 0.76, 0.42), Color.BLACK])
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(0.5, 0.0)
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	gm.albedo_texture = g
	gm.albedo_color = Color(0.32, 0.32, 0.32)
	return gm
