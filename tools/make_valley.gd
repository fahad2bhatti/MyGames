extends SceneTree
# Lays the ground of the first map: godot --headless --path . --script res://tools/make_valley.gd   (about half a minute)
# From: the land that came with the ring road (Terrain in assets/open_world.glb, 20 m cells), noise for the land north of it,
# the hills of FALCON PASS (tools/make_mountain.py), and the lines of all roads as the game itself lays them. Here the beds of
# the roads, the lake, the streams and the city's floor are cut, once, instead of on the phone at every start.
# To: assets/valley_land.bin (heights every 5 m; then the hills of FALCON PASS without its road, for the walls beside it; then
# how much of the land is fields, every 20 m) and scripts/valley_data.gd. Run it again when a road or the city's plan changes.

const Main := preload("res://scripts/main.gd")
const City := preload("res://scripts/city.gd")
const Mountain := preload("res://scripts/mountain.gd")
const Hills := preload("res://scripts/mountain_data.gd")
const Gfx := preload("res://scripts/gfx.gd")
const Land := preload("res://scripts/land.gd")
const Valley := preload("res://scripts/valley.gd")
const AT := Vector2(-1500, -4500)
const W := 601
const H := 1201
const CELL := 5.0
const CW := 151 # the same in 20 m cells
const CH := 301
const TOWN := Rect2(196, -761, 366, 204) # its houses stand on the 20 m ground
const BRIDGE := Rect2(-815, 128, 85, 112)
const FAR := 90.0 # m from the ring road that its distance is known
# Streams, from the spring down: they run through under the road.
const STREAMS := [
	[Vector2(-330, -40), Vector2(-420, -130), Vector2(-500, -215), Vector2(-560, -255), Vector2(-603, -316), Vector2(-640, -365), Vector2(-690, -410), Vector2(-730, -440)],
	[Vector2(-40, 230), Vector2(-85, 330), Vector2(-60, 420), Vector2(20, 460), Vector2(75, 480), Vector2(97, 490), Vector2(112, 530), Vector2(150, 610), Vector2(180, 690)],
]

var main: Node
var city: Node
var hill: Node
var land := PackedFloat32Array()  # 5 m
var ring := PackedFloat32Array()  # m from the middle of the ring road, FAR or more: far away
var ring_y := PackedFloat32Array() # its height there
var link := PackedFloat32Array()  # m from the nearest link
var bore: Vector2

func _initialize() -> void:
	main = Main.new()
	var wp: PackedFloat32Array = preload("res://scripts/world_data.gd").pts()
	for i in wp.size() / 3:
		main._trk.append(Vector2(wp[3 * i], wp[3 * i + 1]))
		main._trk_y.append(wp[3 * i + 2])
	city = City.new()
	main.city = city
	city.plan(main)
	hill = Mountain.new()
	main.mountain = hill
	hill.plan(main)
	var hd := _coarse()
	land = _smooth(hd)
	_distances()
	_detail()
	_lake()
	_links(hd)
	_ring()
	var streams := _streams()
	_floor(hd)
	var gate: Vector2 = city.north_mouth()
	for k in land.size(): # room for the tunnel to the northern road; it rises where city.gd's _north_gap() is not drawn, or it would stand in the tunnel
		var q := _at(k)
		land[k] = maxf(land[k], lerpf(City.Y + 10.0, land[k], maxf(_step(45.0, 110.0, absf(q.x - gate.x)), _step(gate.y - 49.0, gate.y - 29.0, q.y))))
	var wild := land.duplicate()
	_bench(wild)
	if not _check():
		printerr("the ground stands in a road: nothing written")
		quit(1)
		return
	var a := Vector2i((Mountain.AREA.position - AT) / CELL)
	var out := land.duplicate()
	for z in Mountain.FH:
		out.append_array(wild.slice((a.y + z) * W + a.x, (a.y + z) * W + a.x + Mountain.FW))
	out.append_array(_tilled(streams))
	FileAccess.open("res://assets/valley_land.bin", FileAccess.WRITE).store_buffer(out.to_byte_array())
	_write(streams)
	quit()

func _step(a: float, b: float, x: float) -> float:
	return smoothstep(a, b, x)

func _at(k: int) -> Vector2:
	return AT + Vector2(k % W, k / W) * CELL

# ---------------- 20 m ----------------
func _coarse() -> PackedFloat32Array:
	var hd := PackedFloat32Array()
	hd.resize(CW * CH)
	var world := (load("res://assets/open_world.glb") as PackedScene).instantiate()
	for v: Vector3 in (world.find_child("Terrain", true, false) as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		hd[roundi((v.z - AT.y) / 20.0) * CW + roundi((v.x - AT.x) / 20.0)] = v.y
	world.free()
	_new_land(hd)
	var hw = city.links[0] # the tunnel starts where the hill has room for it
	hw.bore = Vector2(-1000.0, -2080.0)
	while _cover(hd, hw, hw.bore.x - 20.0) < 16.0:
		hw.bore.x -= 20.0
	while _cover(hd, hw, hw.bore.y + 20.0) < 16.0:
		hw.bore.y += 20.0
	bore = hw.bore
	for k in hd.size():
		var q := Vector2(k % CW, k / CW) * 20.0 + AT
		hd[k] = _link_bed(q, lerpf(City.Y - 0.5, hd[k], _step(City.DEPTH + 8.0, 130.0, _from_city(q))))
	_hills(hd)
	return hd

func _from_city(q: Vector2) -> float:
	return (q - q.clamp(City.RECT.position, City.RECT.end)).length()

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
		for c in CW:
			var x := c * 20.0 - 1500.0
			var n := nz.get_noise_2d(x, -d)
			var peak := (150.0 + 260.0 * n) * sin(PI * clampf(d / 420.0, 0.0, 1.0))
			var rim := smoothstep(0.0, 1.0, maxf(absf(x) - 1000.0, d - 2500.0) / 480.0)
			hd[r * CW + c] = lerpf(lerpf(hd[b * CW + c], hd[(b + 1) * CW + c], back - b) + peak,
				City.Y - 2.0 + 22.0 * n + rim * (210.0 + 300.0 * n), smoothstep(300.0, 560.0, d))

# Lowest ground across the tunnel at z, measured from the road.
func _cover(hd: PackedFloat32Array, l, z: float) -> float:
	var g := (Vector2(City.TUNNEL_X, z) - AT) / 20.0
	var k := int(g.y) * CW + int(g.x)
	return minf(hd[k], minf(hd[k - 1], hd[k + 1])) - city.height(l, city.along(l, Vector2(City.TUNNEL_X, z)).x)

# The hills of the pass from their file, and the rest of the range lowered so that nothing stands above its top.
func _hills(hd: PackedFloat32Array) -> void:
	var old := hd.duplicate()
	for r in range(110, 176): # z -2300 to -1000
		for c in CW:
			var h := hd[r * CW + c]
			if h > 150.0:
				hd[r * CW + c] = lerpf(h, 150.0 + (h - 150.0) * 0.42, clampf((1150.0 - absf(c * 20.0 - 1500.0)) / 150.0, 0.0, 1.0))
	var new := Hills.hills()
	var l = city.links[1]
	for r in Hills.BOX.size.y:
		for c in Hills.BOX.size.x:
			var k: int = (r + Hills.BOX.position.y) * CW + c + Hills.BOX.position.x
			var q := Vector2(k % CW, k / CW) * 20.0 + AT
			var t := 1.0 # beside the link the ground stays as it was levelled for it
			if l.box.has_point(q):
				var s: Vector2 = city.along(l, q)
				t = smoothstep(29.0, 75.0, maxf(absf(s.y), s.x - l.length))
			hd[k] = lerpf(old[k], new[r * Hills.BOX.size.x + c], t)

# ---------------- 5 m ----------------
# Where the 20 m ground has to stay as it is, straight lines between its points: round the tunnel's mouths, whose slopes meet
# it (City._portal), and in the village.
func _straight(q: Vector2) -> float:
	var out := 0.0
	for z: float in [bore.x, bore.y]:
		out = maxf(out, 1.0 - _step(30.0, 60.0, maxf(absf(q.x - City.TUNNEL_X), absf(q.y - z))))
	return maxf(out, 1.0 - _step(20.0, 60.0, (q - q.clamp(TOWN.position, TOWN.end)).length()))

func _smooth(hd: PackedFloat32Array) -> PackedFloat32Array: # Catmull-Rom
	var wt := []
	for i in 4:
		var t := i / 4.0
		wt.append([-0.5 * t + t * t - 0.5 * t * t * t, 1.0 - 2.5 * t * t + 1.5 * t * t * t, 0.5 * t + 2.0 * t * t - 1.5 * t * t * t, -0.5 * t * t + 0.5 * t * t * t])
	var rows := PackedFloat32Array()
	rows.resize(W * CH)
	for r in CH:
		for x in W:
			var c := mini(x / 4, CW - 2)
			var u: Array = wt[x - c * 4] if x - c * 4 < 4 else [0.0, 0.0, 1.0, 0.0]
			var k := r * CW
			rows[r * W + x] = hd[k + maxi(c - 1, 0)] * u[0] + hd[k + c] * u[1] + hd[k + c + 1] * u[2] + hd[k + mini(c + 2, CW - 1)] * u[3]
	var out := PackedFloat32Array()
	out.resize(W * H)
	for z in H:
		var r := mini(z / 4, CH - 2)
		var u: Array = wt[z - r * 4] if z - r * 4 < 4 else [0.0, 0.0, 1.0, 0.0]
		for x in W:
			out[z * W + x] = rows[maxi(r - 1, 0) * W + x] * u[0] + rows[r * W + x] * u[1] + rows[(r + 1) * W + x] * u[2] + rows[mini(r + 2, CH - 1) * W + x] * u[3]
	for k in out.size():
		var s := _straight(_at(k))
		if s > 0.0:
			out[k] = lerpf(out[k], Land.height(hd, Vector2i(CW, CH), Vector2(k % W, k / W) / 4.0), s)
	return out

func _distances() -> void:
	ring.resize(W * H)
	ring.fill(FAR)
	ring_y.resize(W * H)
	link.resize(W * H)
	link.fill(FAR)
	var n: int = main._trk.size()
	for i in n:
		var a: Vector2 = main._trk[i]
		var b: Vector2 = main._trk[(i + 1) % n]
		var f := b - a
		var c := (a - AT) / CELL
		for z in range(maxi(int(c.y) - 19, 0), mini(int(c.y) + 20, H)):
			for x in range(maxi(int(c.x) - 19, 0), mini(int(c.x) + 20, W)):
				var q := AT + Vector2(x, z) * CELL
				var t := clampf((q - a).dot(f) / f.length_squared(), 0.0, 1.0)
				var d := q.distance_to(a + f * t)
				if d < ring[z * W + x]:
					ring[z * W + x] = d
					ring_y[z * W + x] = lerpf(main._trk_y[i], main._trk_y[(i + 1) % n], t)
	for l in city.links:
		var r := Rect2i(((l.box.position - AT) / CELL).floor(), (l.box.size / CELL).ceil())
		for z in range(maxi(r.position.y, 0), mini(r.end.y, H)):
			for x in range(maxi(r.position.x, 0), mini(r.end.x, W)):
				var s: Vector2 = city.along(l, AT + Vector2(x, z) * CELL)
				link[z * W + x] = minf(link[z * W + x], maxf(absf(s.y), maxf(-s.x, s.x - l.length)))

func _noise(seed_: int, size: float) -> FastNoiseLite: # -1 to 1, hills about `size` m apart
	var nz := FastNoiseLite.new()
	nz.noise_type = FastNoiseLite.TYPE_PERLIN
	nz.seed = seed_
	nz.frequency = 1.0 / size
	nz.fractal_type = FastNoiseLite.FRACTAL_NONE
	return nz

# What 20 m cells could not show: crags and gullies on the mountains, knolls in the valley, unevenness everywhere; none of it
# where something stands on the ground or a road crosses it.
func _detail() -> void:
	var from_pass := PackedFloat32Array()
	from_pass.resize(W * H)
	from_pass.fill(FAR)
	for i in range(0, hill.pts.size(), 4):
		var c := (Vector2(hill.pts[i].x, hill.pts[i].z) - AT) / CELL
		for z in range(maxi(int(c.y) - 15, 0), mini(int(c.y) + 16, H)):
			for x in range(maxi(int(c.x) - 15, 0), mini(int(c.x) + 16, W)):
				from_pass[z * W + x] = minf(from_pass[z * W + x], c.distance_to(Vector2(x, z)) * CELL)
	var crag := [[1.0, _noise(1, 230.0)], [0.5, _noise(2, 110.0)], [0.25, _noise(3, 52.0)]]
	var knoll := _noise(4, 75.0)
	var rough := _noise(5, 24.0)
	var small := _noise(6, 11.0)
	var horn := _noise(21, 16.0)
	for k in land.size():
		var q := _at(k)
		var free := _step(18.0, 62.0, ring[k]) * _step(32.0, 85.0, link[k]) * (1.0 - _straight(q)) * _step(20.0, 100.0, _from_city(q)) * _step(24.0, 58.0, from_pass[k])
		free *= _step(20.0, 160.0, q.y - AT.y) # the northern road's land begins there
		if free > 0.0:
			var high := _step(95.0, 210.0, land[k])
			var up := 2.2 * rough.get_noise_2dv(q) + 1.1 * small.get_noise_2dv(q) + 3.2 * knoll.get_noise_2dv(q) * (1.0 - high)
			if high > 0.0:
				var c := 0.0
				for e: Array in crag:
					c += e[0] * (1.0 - 2.4 * minf(absf(e[1].get_noise_2dv(q)) * 1.5, 1.0))
				up += high * 34.0 * (c - 0.2)
			land[k] += up * free
		var e2: float = q.distance_to(hill.horn)
		if e2 < 16.0:
			land[k] += (1.0 - e2 / 16.0) * (20.0 + 12.0 * horn.get_noise_2dv(q * 3.0))

# The lake lies higher than the land north and south of it: a bank holds it, with an uneven shore. Its sheet of water ends under
# the bank (Gfx.fix_lake).
func _lake() -> void:
	var shore := _noise(41, 70.0)
	var fine := _noise(42, 21.0)
	for k in land.size():
		var q := _at(k)
		if not Gfx.LAKE.grow(130.0).has_point(q):
			continue
		var r: Rect2 = Gfx.LAKE.grow(-40.0)
		var d := (q - q.clamp(r.position, r.end)).length() - 44.0 + 22.0 * shore.get_noise_2dv(q) + 7.0 * fine.get_noise_2dv(q)
		if ring[k] < 46.0 and ring_y[k] < Gfx.WATER_Y + 2.0 and q.y > 250.0: # south of the bridge the road dips below the water
			d = maxf(d, 8.0)
		if d > 0.0:
			land[k] = maxf(land[k], Gfx.WATER_Y - 0.6 + minf(d * 0.16, 1.5) - 0.25 * maxf(d - 52.0, 0.0))

func _link_bed(q: Vector2, h: float) -> float:
	for l in city.links:
		if l.box.has_point(q) and not (q.y < l.bore.x and q.y > l.bore.y):
			var s: Vector2 = city.along(l, q)
			var off := maxf(absf(s.y), maxf(-s.x, s.x - l.length))
			if off < 75.0:
				h = lerpf(city.point(l, clampf(s.x, 0.0, l.length), clampf(s.y, -29.0, 29.0)).y - 0.6, h, smoothstep(29.0, 75.0, off))
	return h

func _links(hd: PackedFloat32Array) -> void:
	for k in land.size():
		if link[k] < 75.0:
			var q := _at(k)
			land[k] = lerpf(_link_bed(q, land[k]), Land.height(hd, Vector2i(CW, CH), Vector2(k % W, k / W) / 4.0), _straight(q) if q.y < -900.0 else 0.0)

# The ring road's own bed: flat under its banks, then a slope up to higher ground or down to lower.
func _ring() -> void:
	for k in land.size():
		if ring[k] < 60.0:
			var past := maxf(ring[k] - 12.5, 0.0)
			var top := ring_y[k] - 0.35
			land[k] = minf(land[k], top + 0.6 * past)
			if link[k] > 40.0 and not BRIDGE.has_point(_at(k)):
				land[k] = maxf(land[k], top - 0.45 * past)

func _streams() -> Array:
	var out := []
	for s: Array in STREAMS:
		var c := Curve2D.new()
		for i in s.size():
			var t: Vector2 = (s[mini(i + 1, s.size() - 1)] - s[maxi(i - 1, 0)]) / 6.0
			c.add_point(s[i], -t, t)
		c.bake_interval = 4.0
		var line := c.get_baked_points()
		var low := INF
		var level := PackedFloat32Array()
		for q in line: # it never runs uphill
			var g := (q - AT) / CELL
			low = minf(low, Land.height(land, Vector2i(W, H), g) - 0.7)
			var near := ring[roundi(g.y) * W + roundi(g.x)]
			if near < 14.0:
				low = minf(low, ring_y[roundi(g.y) * W + roundi(g.x)] - 1.9)
			level.append(low)
		var done := {}
		for i in line.size():
			var g := Vector2i(((line[i] - AT) / CELL).round())
			for z in range(-5, 6):
				for x in range(-5, 6):
					var k := (g.y + z) * W + g.x + x
					var d := _at(k).distance_to(line[i])
					if d < 24.0 and d < done.get(k, [INF])[0]:
						done[k] = [d, level[i]]
		for k: int in done:
			if ring[k] > 13.0:
				land[k] = minf(land[k], done[k][1] - 0.4 + 0.75 * maxf(done[k][0] - 6.5, 0.0)) # wider than the water, or the 5 m cells would cut its edges to a zigzag
		var pts := PackedVector3Array()
		for i in line.size():
			pts.append(Vector3(line[i].x, level[i], line[i].y))
		out.append(pts)
	return out

func _floor(hd: PackedFloat32Array) -> void: # of the city
	for k in land.size():
		var d := _from_city(_at(k))
		if d < 130.0:
			var h := Land.height(hd, Vector2i(CW, CH), Vector2(k % W, k / W) / 4.0)
			land[k] = lerpf(h, land[k], _step(40.0, 130.0, d))

# The pass: below its road, and below the walls beside it, which Mountain._build_road() draws.
func _bench(wild: PackedFloat32Array) -> void:
	var a := Vector2i((Mountain.AREA.position - AT) / CELL)
	for j in Mountain.FW * Mountain.FH:
		var i: int = hill._near[j]
		if i < 0:
			continue
		var k := (a.y + j / Mountain.FW) * W + a.x + j % Mountain.FW
		var p: Vector3 = hill.pts[i]
		var l: Vector2 = hill.left[i]
		var q := _at(k) - Vector2(p.x, p.z)
		var off := q.dot(l)
		var s := clampf(i * Mountain.STEP + q.dot(Vector2(-l.y, l.x)), 0.0, hill.length)
		if i >= hill.first:
			var w: Vector3 = hill._find(Vector3(q.x + p.x, 0, q.y + p.z))
			s = maxf(w.y, Mountain.TRAIL)
			off = w.z
		var o: float = hill._rail(s, 0 if off > 0.0 else 1)
		var t := smoothstep(o + 7.4, o + 10.8, absf(off))
		if t < 1.0 and (j < Mountain.FW * (Mountain.FH - 1) or i >= hill.first): # along the last row the valley's land joins it, already level
			land[k] = lerpf(minf(hill.point(s, off).y - 0.5, wild[k] - 1.0), wild[k], t)

# Fields: beside the ring where Valley.STRETCHES has farms, and on the plain along the highway.
func _tilled(streams: Array) -> PackedFloat32Array:
	var kinds := PackedByteArray()
	var n: int = main._trk.size()
	for i in n:
		var kind := 0
		for s: Array in Valley.STRETCHES:
			if i >= s[0]:
				kind = s[1]
		kinds.append(int(kind == Valley.FARM or kind == Valley.VILLAGE))
	var out := PackedFloat32Array()
	for k in CW * CH:
		var q := AT + Vector2(k % CW, k / CW) * 20.0
		var best := INF
		var who := 0
		if q.y > -1050.0:
			for i in range(0, n, 4):
				var d := q.distance_squared_to(main._trk[i])
				if d < best:
					best = d
					who = i
			out.append(kinds[who] * (1.0 - _step(300.0, 420.0, sqrt(best))))
		else:
			var d: float = absf(city.along(city.links[0], q).y) if q.y < -2150.0 and q.y > -3150.0 else INF
			var town := _from_city(q)
			out.append(maxf(1.0 - _step(330.0, 520.0, d), 1.0 - _step(170.0, 330.0, town)) * _step(16.0, 40.0, town)) # and all round the city
	for pass_ in 4: # no hard borders between the stretches
		var was := out.duplicate()
		for k in CW * CH:
			var x := k % CW
			var z := k / CW
			out[k] = (was[k] + was[z * CW + maxi(x - 1, 0)] + was[z * CW + mini(x + 1, CW - 1)] + was[maxi(z - 1, 0) * CW + x] + was[mini(z + 1, CH - 1) * CW + x]) / 5.0
	for k in CW * CH: # none on the banks of the road over the pass
		var q := AT + Vector2(k % CW, k / CW) * 20.0
		if out[k] > 0.0 and Mountain.AREA.has_point(q):
			var d := INF
			for i in range(0, hill.first, 4):
				d = minf(d, q.distance_squared_to(Vector2(hill.pts[i].x, hill.pts[i].z)))
			out[k] *= _step(40.0, 90.0, sqrt(d))
	for k in CW * CH: # meadows along the streams; wide, because the shader moves the fields' edge about
		var q := AT + Vector2(k % CW, k / CW) * 20.0
		var d := INF
		for s: PackedVector3Array in streams:
			for p in s:
				d = minf(d, q.distance_squared_to(Vector2(p.x, p.z)))
		out[k] *= _step(50.0, 95.0, sqrt(d))
	return out

# ---------------- Check, write ----------------
func _check() -> bool:
	var worst := -INF
	var over := -INF # of the ground above a road's surface
	var n: int = main._trk.size()
	for i in n:
		var side := Vector2(main._tangent(i).y, -main._tangent(i).x)
		for t: float in [0.0, 0.5]:
			for o in range(-9, 10):
				var q: Vector2 = main._trk[i].lerp(main._trk[(i + 1) % n], t) + side * o
				over = maxf(over, Land.height(land, Vector2i(W, H), (q - AT) / CELL) - lerpf(main._trk_y[i], main._trk_y[(i + 1) % n], t))
	print("ring: highest ground under the road %.2f m from its surface" % over)
	worst = over
	for l in city.links:
		over = -INF
		var s := 10.0
		while s < l.length - 1.0:
			for o in range(-14, 15, 2) if l.half == 0.0 else range(-7, 8):
				var p: Vector3 = city.point(l, s, o)
				if not (p.z < l.bore.x + 1.0 and p.z > l.bore.y - 1.0):
					over = maxf(over, Land.height(land, Vector2i(W, H), (Vector2(p.x, p.z) - AT) / CELL) - p.y)
			s += 3.0
		print("%s: %.2f m" % [l.name, over])
		worst = maxf(worst, over)
	print("tunnel from z %.0f to %.0f, ground %.1f to %.1f m" % [bore.x, bore.y, Array(land).min(), Array(land).max()])
	return worst < -0.15

func _write(streams: Array) -> void:
	var spans := PackedStringArray()
	for j in (H - 1) / Land.TILE:
		for i in (W - 1) / Land.TILE:
			var lo := INF
			var hi := -INF
			for z in Land.TILE + 1:
				var row := land.slice((j * Land.TILE + z) * W + i * Land.TILE, (j * Land.TILE + z) * W + (i + 1) * Land.TILE + 1)
				for h in row:
					lo = minf(lo, h)
					hi = maxf(hi, h)
			spans.append("%.1f,%.1f" % [lo, hi])
	var lines := PackedStringArray()
	for s: PackedVector3Array in streams:
		lines.append("[" + ", ".join(Array(s).map(func(p: Vector3) -> String: return "Vector3(%.1f, %.2f, %.1f)" % [p.x, p.y, p.z])) + "]")
	FileAccess.open("res://scripts/valley_data.gd", FileAccess.WRITE).store_string("""# The ground of the first map, made by tools/make_valley.gd: change it there, not here.
# assets/valley_land.bin: 32 bit floats, row by row from the north-west corner: SIZE heights every CELL m, then the same for
# Mountain.AREA without the road over the pass, then TILLED values every 20 m: 1 = fields.
const AT := Vector2(%d, %d)
const SIZE := Vector2i(%d, %d)
const CELL := %.1f
const TILLED := Vector2i(%d, %d)
const BORE := Vector2(%.1f, %.1f) # z of the tunnel's south and north mouth
const STREAMS := [ # the water's middle, every 4 m, from the spring down
	%s]
static func spans() -> PackedFloat32Array: # lowest and highest point of every drawn square
	return PackedFloat32Array([%s])
""" % [AT.x, AT.y, W, H, CELL, CW, CH, bore.x, bore.y, ",\n\t".join(lines), ",".join(spans)])
