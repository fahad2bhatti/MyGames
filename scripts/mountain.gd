extends Node3D
# FALCON PASS, the old road over the mountains. The way up leaves the valley road (link 1 of city.gd) and climbs in hairpins; just
# before the top a trail, dirt and stones, forks off to the peak. The road itself goes on over the top and comes down to the
# highway north of the tunnel, exit only. The lines of both and the hills under them are in mountain_data.gd. Metres (s) count
# along the road from its north end; the trail's start at TRAIL.
# Near the road the ground is drawn, and solid, in 5 m cells instead of 20 m, so rock walls and drops start right beside it.
# main.gd asks where() / guard() here before it asks city.gd.

const Data := preload("res://scripts/mountain_data.gd")
const Gfx := preload("res://scripts/gfx.gd")
const STEP := 3.0        # m between the road's points
const HALF := 5.0        # half width of the asphalt
const VERGE := 1.6       # gravel between the asphalt and the rail
const HWAY := 10.0       # half width of the highway, City.HWAY
const HRAIL := 11.6      # its rail
const MOUTH := 28.0      # m from the highway's middle: from here on this road's own rails hold the car
const SIDE := 23.0       # m to each side of the junction that the highway's rail is open
const FILLET := 16.0
const LANE := 2.6
const TRAIL := 20000.0   # s of the fork, for the trail: s below half of it is on the road
const THALF := 3.4       # half width of the trail
const TVERGE := 0.7      # from there to its bank
const TSIDE := 18.0      # m to each side of the fork that the road's rail is open: a multiple of STEP
const ROUND := 15.0      # radius of the turning place on the peak
const AREA := Rect2(-1200, -2400, 1300, 1600) # the land this script draws, except its last column, which is mostly the highway's
const TILE := 20         # cells of 5 m along one side of a tile (5 cells of main.GRID)
const CELL := 5.0
const TX := 13
const TZ := 16
const FW := TX * TILE + 1
const FH := TZ * TILE + 1
const NEAR := 420.0      # m: closer than this the ground is drawn in full detail...
const ROAD_NEAR := 520.0 # ...and the road
const PIECE := 300.0     # m of road in one mesh
const STONE := 250.0     # m: above this height stone walls take over from the steel rail
const SNOW := 325.0      # m: snow lies above this height
const DIRT := Color(0.17, 0.115, 0.07)
const OLD_SNOW := Color(0.62, 0.63, 0.66)

var pts: PackedVector3Array     # the road's middle, then the trail's
var first: int                  # the trail's first point
var left: PackedVector2Array    # unit vector to the left of it
var bend: PackedFloat32Array    # 1/m, + = to the left
var edge: PackedFloat32Array    # half width of the two lanes
var wide: Array[PackedFloat32Array] = [] # half width of the asphalt with the lay-bys, [left, right]
var roll: PackedFloat32Array    # cross slope, m up per m to the left
var length: float               # of the road
var peak_s: float               # s of the middle of the turning place on the peak
var fork: float                 # s of the fork, on the road
var brink: float                # m from the road's middle to its rail there
var horn: Vector2               # the rock with the flag beyond the turning place
var map_lines: Array[PackedVector2Array] = [] # for the minimap
var ends: Array[float] = []     # where the north end meets the highway, m along it
var _main: Node
var _paint: StandardMaterial3D  # vertex colours: rails, lines, signs, huts
var _lamps: Array[Node3D] = []  # lit with the headlights
var _used := PackedByteArray()  # tiles with fine ground
var _near := PackedInt32Array() # per fine vertex: the closest road point, -1 = far from the road
var _nat := PackedFloat32Array()  # the hill without the road, at the fine vertices
var _fine := PackedFloat32Array() # ...and with it: what is drawn and solid
var _hd: PackedFloat32Array     # main.GRID heights

# ---------------- Layout ----------------
func plan(m: Node) -> void: # after city.plan(), before the terrain is shaped
	_main = m
	var d := Data.road()
	first = d.size() / 3
	d.append_array(Data.trail())
	var n := d.size() / 3
	for i in n:
		pts.append(Vector3(d[3 * i], d[3 * i + 2], d[3 * i + 1]))
	length = (first - 1) * STEP
	peak_s = TRAIL + (n - 1 - first) * STEP
	fork = Data.FORK * STEP
	var dir := PackedVector2Array()
	for i in n:
		var a := pts[_next(i, -1)]
		var b := pts[_next(i, 1)]
		dir.append(Vector2(b.x - a.x, b.z - a.z).normalized())
		left.append(Vector2(dir[i].y, -dir[i].x))
	for i in n:
		bend.append((dir[_next(i, 1)] - dir[_next(i, -1)]).dot(left[i]) / (2.0 * STEP))
	var hw = m.city.links[0]
	ends.append(m.city.along(hw, Vector2(pts[0].x, pts[0].z)).x)
	for i in n:
		var s := i * STEP if i < first else TRAIL + (i - first) * STEP
		var tight := 0.0 # 1 in a hairpin: wider, and banked
		var lean := 0.0
		for k in range(-5, 6):
			var b := bend[_next(i, k)] * 18.0 / 11.0
			tight += absf(b)
			lean += b
		edge.append(HALF + 1.3 * minf(tight, 1.0) if i < first else THALF + 1.6 * minf(tight, 1.0))
		var j := 0 # near the highway the surface lies in its plane, and the trail's in the road's
		var f: Vector2 = m.city.dir_at(hw, ends[j]) if i < first else dir[Data.FORK]
		var hs: float = (m.city.height(hw, ends[j] + 5.0) - m.city.height(hw, ends[j] - 5.0)) / 10.0 if i < first else (pts[Data.FORK + 1].y - pts[Data.FORK - 1].y) / (2.0 * STEP)
		roll.append(hs * f.dot(left[i]) * (1.0 - smoothstep(12.0, 50.0, _end(s))) - 0.05 * clampf(lean, -1.0, 1.0))
	brink = edge[Data.FORK] + VERGE
	horn = Vector2(pts[-1].x, pts[-1].z) + dir[-1] * (ROUND + 15.0)
	wide = [edge.duplicate(), edge.duplicate()]
	for i in range(first, n):
		for side in 2:
			wide[side][i] = maxf(edge[i], lerpf(THALF, ROUND, smoothstep(26.0, 4.0, (n - 1 - i) * STEP)))
	_lay_by(1, Data.TOP, 22.0, 34.0, 12.0)
	for at: Vector2 in [Vector2(-290, -2088), Vector2(-95, -1075)]: # to look down on the city, and on the valley
		_lay_by(0, _closest(at), 12.0, 24.0, 6.0)
	hw.gaps.assign(ends)
	hw.gaps.sort()
	_raster()
	for part: Array in [range(0, first, 4), range(first, n, 4)]:
		map_lines.append(PackedVector2Array(part.map(func(i: int) -> Vector2: return Vector2(pts[i].x, pts[i].z))))

func _next(i: int, k: int) -> int: # k points further on, but not from the road into the trail
	return clampi(i + k, 0, first - 1) if i < first else clampi(i + k, first, pts.size() - 1)

# Where s is in pts: the point before it, and the share of the way to the next.
func _spot(s: float) -> Vector2:
	var k := s / STEP if s < TRAIL * 0.5 else minf(first + (s - TRAIL) / STEP, pts.size() - 1)
	var i := clampi(int(k), 0, first - 2) if s < TRAIL * 0.5 else clampi(int(k), first, pts.size() - 2)
	return Vector2(i, k - i)

func _end(s: float) -> float: # m from the junction with the highway, or for the trail from the road's middle
	return s if s < TRAIL * 0.5 else s - TRAIL

# Widens one side of the road (0 = left) round point i: `full` m to each side at full depth, then a taper.
func _lay_by(side: int, i: int, full: float, taper: float, depth: float) -> void:
	for k in range(-int((full + taper) / STEP), int((full + taper) / STEP) + 1):
		wide[side][i + k] += depth * (1.0 - smoothstep(full, full + taper, absf(k) * STEP))

func _closest(q: Vector2) -> int:
	var best := 0
	for i in pts.size():
		if q.distance_squared_to(Vector2(pts[i].x, pts[i].z)) < q.distance_squared_to(Vector2(pts[best].x, pts[best].z)):
			best = i
	return best

# For every fine vertex within reach of the road its closest point, and the tiles that need fine ground.
func _raster() -> void:
	_used.resize(TX * TZ)
	_near.resize(FW * FH)
	_near.fill(-1)
	var best := PackedFloat32Array()
	best.resize(FW * FH)
	best.fill(INF)
	for i in range(0, pts.size(), 2):
		if i == first: # it lies in the middle of the road, which has the say there
			continue
		var p := pts[i]
		var r := maxf(wide[0][i], wide[1][i]) + 16.0
		var x0 := maxi(ceili((p.x - r - AREA.position.x) / CELL), 0)
		var x1 := mini(floori((p.x + r - AREA.position.x) / CELL), FW - 1)
		var z0 := maxi(ceili((p.z - r - AREA.position.y) / CELL), 0)
		var z1 := mini(floori((p.z + r - AREA.position.y) / CELL), FH - 1)
		for tz in range(z0 / TILE, mini(z1 / TILE, TZ - 1) + 1):
			for tx in range(x0 / TILE, mini(x1 / TILE, TX - 1) + 1):
				_used[tz * TX + tx] = 1
		for z in range(z0, z1 + 1):
			var dz := z * CELL + AREA.position.y - p.z
			var k := z * FW + x0
			for x in range(x0, x1 + 1):
				var dx := x * CELL + AREA.position.x - p.x
				var dd := dx * dx + dz * dz
				if dd < best[k]:
					best[k] = dd
					_near[k] = i
				k += 1

func _is_fine(tx: int, tz: int) -> bool:
	return tx >= 0 and tz >= 0 and tx < TX and tz < TZ and _used[tz * TX + tx] == 1

# x: 0 on this road, -1 off it; y: m along it; z: m to the left of its middle. The junctions' mouths belong to the highway.
func where(p: Vector3) -> Vector3:
	var w := _find(p)
	return w if w.x >= 0.0 and (w.y > TRAIL * 0.5 or w.y > 20.0 and w.y <= length) else Vector3(-1, 0, 0)

func _find(p: Vector3) -> Vector3:
	var gx := roundi((p.x - AREA.position.x) / CELL)
	var gz := roundi((p.z - AREA.position.y) / CELL)
	if gx < 0 or gz < 0 or gx >= FW or gz >= FH or _near[gz * FW + gx] < 0:
		return Vector3(-1, 0, 0)
	var q := Vector2(p.x, p.z)
	var i := _near[gz * FW + gx]
	var bd := INF
	for k in range(_next(i, -3), _next(i, 3) + 1):
		var d := q.distance_squared_to(Vector2(pts[k].x, pts[k].z))
		if d < bd:
			bd = d
			i = k
	if _next(i, 1) == i:
		i -= 1
	var a := Vector2(pts[i].x, pts[i].z)
	var f := Vector2(pts[i + 1].x, pts[i + 1].z) - a
	if (q - a).dot(f) < 0.0 and _next(i, -1) < i:
		i -= 1
		a = Vector2(pts[i].x, pts[i].z)
		f = Vector2(pts[i + 1].x, pts[i + 1].z) - a
	var t := (q - a).dot(f) / f.length_squared()
	if i == pts.size() - 2 and t > 1.0: # the far half of the turning place, see _out()
		var e := q - a - f
		var off := e.dot(left[i + 1])
		return Vector3(0, peak_s + atan2(e.dot(f.normalized()), absf(off)) / (PI * 0.5) * ROUND, e.length() * (1.0 if off > 0.0 else -1.0))
	return Vector3(0, (i + t) * STEP if i < first else TRAIL + (i - first + t) * STEP, (q - a - f * t).dot(left[i].lerp(left[i + 1], clampf(t, 0.0, 1.0)).normalized()))

func dir_at(s: float) -> Vector2:
	var l := _left_at(s)
	return Vector2(-l.y, l.x)

func _left_at(s: float) -> Vector2:
	var k := _spot(s)
	return left[int(k.x)].lerp(left[int(k.x) + 1], clampf(k.y, 0.0, 1.0)).normalized()

# Straight away from the middle, to the left (side 0) or the right. Past the middle of the turning place the rows of points
# fan out round it, a quarter turn on each side, so that they close the circle.
func _out(s: float, side: int) -> Vector2:
	var l := _left_at(s)
	var a := maxf(s - peak_s, 0.0) / ROUND * PI * 0.5
	return l * (1.0 - 2.0 * side) * cos(a) + Vector2(-l.y, l.x) * sin(a)

func point(s: float, off: float) -> Vector3:
	var k := _spot(s)
	var i := int(k.x)
	var l := _out(s, 0 if off > 0.0 else 1) * absf(off)
	var p := pts[i].lerp(pts[i + 1], k.y) + Vector3(l.x, lerpf(roll[i], roll[i + 1], k.y) * off, l.y)
	var e := _end(s)
	if s > TRAIL * 0.5:
		p.y += _rough(s, off)
		if e < brink + TSIDE: # beside the road it lies in its surface
			p = p.lerp(point(fork + off * signf(_left_at(s).dot(dir_at(fork))), -e), smoothstep(brink + TSIDE - THALF, brink, e))
	elif e < MOUTH: # beside the highway it follows that road's bend and slope
		var hw = _main.city.links[0]
		var way := signf(_left_at(s).dot(_main.city.dir_at(hw, ends[0])))
		p = p.lerp(_main.city.point(hw, ends[0] + off * way, e), smoothstep(MOUTH, HRAIL, e))
	return p

# The trail is rough: humps, and hollows that tilt the car. Level at the fork and on the peak.
func _rough(s: float, off: float) -> float:
	var k := smoothstep(TRAIL + 24.0, TRAIL + 48.0, s) * smoothstep(peak_s - 20.0, peak_s - 35.0, s)
	return k * (0.08 * sin(s * 0.53) + 0.05 * sin(s * 0.87 + off * 0.5) + 0.02 * off * sin(s * 0.31 + 2.0))

func road_y(w: Vector3) -> float:
	return point(w.y, w.z).y

# Half width of the asphalt (or dirt) on one side (0 = left), flared into the highway at the north end, and the trail into the road.
func _wide(s: float, side: int) -> float:
	var i := _spot(s)
	var trail := s > TRAIL * 0.5
	var r := 8.0 if trail else FILLET
	var k := clampf(((brink - VERGE if trail else HWAY) + r - _end(s)) / r, 0.0, 1.0)
	return lerpf(wide[side][int(i.x)], wide[side][int(i.x) + 1], i.y) + r * (1.0 - sqrt(1.0 - k * k))

# The rail (or bank) on that side: a quarter circle round each corner of the junctions.
func _rail(s: float, side: int) -> float:
	var trail := s > TRAIL * 0.5
	var from := brink if trail else HRAIL
	var open := TSIDE if trail else SIDE
	var r := open - (THALF + TVERGE if trail else HALF + VERGE)
	var e := _end(s)
	if e >= from + r:
		return _wide(s, side) + (TVERGE if trail else VERGE)
	return open - sqrt(maxf(r * r - pow(from + r - maxf(e, from), 2.0), 0.0))

# Same answer as main._guard_at(), or nothing when this road has no say.
func guard(p: Vector3) -> Array:
	var w := _find(p)
	if w.x < 0.0 or w.y > length and w.y < TRAIL * 0.5: # past its end in the valley the link has the say
		return []
	var side := 0 if w.z > 0.0 else 1
	var l := _out(w.y, side) * (1.0 - 2.0 * side)
	if w.y > TRAIL * 0.5 and _end(w.y) < brink + TSIDE - THALF - TVERGE:
		return [Vector3(l.x, 0, l.y), w.z, INF] # in the fork only the walls hold it
	if _end(w.y) < MOUTH and w.y < TRAIL * 0.5: # beside the highway
		var hw = _main.city.links[0]
		var h: Vector2 = _main.city.along(hw, Vector2(p.x, p.z))
		if h.y < 0.0 or absf(h.x - ends[0]) > SIDE:
			return []
		return [Vector3(l.x, 0, l.y), w.z, INF] if h.y > HRAIL - 0.5 or _turns(_main.city.dir_at(hw, h.x), 1.0) else []
	var a := _rail(w.y, 0)
	var b := _rail(w.y, 1)
	if absf(w.y - fork) < TSIDE and (w.z < 0.5 - b or _turns(dir_at(w.y), -1.0)):
		b = 60.0
	return [Vector3(l.x, 0, l.y), w.z - (a - b) * 0.5, (a + b) * 0.5]

# A junction is open to a car that turns off the road along f, to its left (side 1) or right (-1): main._guard_at() has the same
# rule for the ring.
func _turns(f: Vector2, side: float) -> bool:
	var v: Vector3 = _main.car.linear_velocity
	return absf(v.x * f.y - v.z * f.x) > 0.42 * v.length() or v.length() < (30.0 if _main.car.steering * v.dot(Vector3(f.x, 0, f.y)) * side > 0.1 else 17.0)

# Back in the right-hand lane (the trail has only one), facing the way the car was. [position, direction, slope]
func rescue(p: Vector3, facing: Vector2) -> Array:
	var s := _find(p).y
	var trail := s > TRAIL * 0.5
	s = clampf(s, TRAIL + 24.0, peak_s) if trail else clampf(s, MOUTH + 12.0, length - 12.0)
	var way := 1.0 if dir_at(s).dot(facing) >= 0.0 and s > 50.0 else -1.0 # out of the closed end, not into the barrier
	return [point(s, 0.0 if trail else -LANE * way), dir_at(s) * way, (point(s + 2.0, 0).y - point(s - 2.0, 0).y) / 4.0 * way]

# The valley's trees and rocks go where the ground is fine, and where it rose into the snow: _plant() puts others there.
func close(q: Vector2) -> bool:
	return _is_fine(floori((q.x - AREA.position.x) / 100.0), floori((q.y - AREA.position.y) / 100.0)) or AREA.has_point(q) and ground(q) > 300.0

# ---------------- Ground ----------------
# Heights on main.GRID: the hills from the data file, and the rest of the range lowered so that nothing stands above the top.
func shape(hd: PackedFloat32Array, done: PackedByteArray) -> void:
	var w: int = _main.GRID.x
	var old := hd.duplicate()
	for r in range(110, 176): # z -2300 to -1000
		for c in w:
			var h := hd[r * w + c]
			if h > 150.0:
				hd[r * w + c] = lerpf(h, 150.0 + (h - 150.0) * 0.42, clampf((1150.0 - absf(c * 20.0 - 1500.0)) / 150.0, 0.0, 1.0))
	var new := Data.hills()
	var link = _main.city.links[1]
	for r in Data.BOX.size.y:
		for c in Data.BOX.size.x:
			var k: int = (r + Data.BOX.position.y) * w + c + Data.BOX.position.x
			var q: Vector2 = Vector2(k % w, k / w) * 20.0 + _main.GRID_AT
			var t := 1.0 # beside the link the ground stays as it was levelled for it
			if link.box.has_point(q):
				var s: Vector2 = _main.city.along(link, q)
				t = smoothstep(29.0, 75.0, maxf(absf(s.y), s.x - link.length))
			hd[k] = lerpf(old[k], new[r * Data.BOX.size.x + c], t)
	for k in range(100 * w, 190 * w):
		if absf(hd[k] - old[k]) > 0.01:
			done[k] = 1
	_hd = hd.duplicate()
	_main.city._land = _hd # as drawn
	_carve()

# The land is drawn here, not by the coarse meshes.
func covers(c: Vector3) -> bool:
	var tx := floori((c.x - AREA.position.x) / 100.0)
	var tz := floori((c.z - AREA.position.y) / 100.0)
	return tx >= 0 and tz >= 0 and tx < TX and tz < TZ and (tx < TX - 1 or _used[tz * TX + tx] == 1)

# For the colliders: the coarse ground sinks out of the way under the fine tiles, which get their own.
func cut(hd: PackedFloat32Array) -> void:
	for z in TZ * 5 + 1:
		for x in TX * 5 + 1:
			var fine := true
			for tz in [(z + 4) / 5 - 1, z / 5]: # the tiles this node belongs to
				for tx in [(x + 4) / 5 - 1, x / 5]:
					fine = fine and _is_fine(tx, tz)
			if fine:
				hd[_node(0, 0, x, z)] -= 250.0
	var body := StaticBody3D.new()
	body.name = "MountainGround"
	add_child(body)
	for t in _used.size():
		if _used[t] == 0:
			continue
		var h := PackedFloat32Array()
		for z in TILE + 1:
			var k := (t / TX * TILE + z) * FW + t % TX * TILE
			h.append_array(_fine.slice(k, k + TILE + 1))
		var hs := HeightMapShape3D.new()
		hs.map_width = TILE + 1
		hs.map_depth = TILE + 1
		hs.map_data = h
		var cs := CollisionShape3D.new()
		cs.shape = hs
		cs.scale = Vector3(CELL, 1, CELL)
		cs.position = Vector3(AREA.position.x + (t % TX + 0.5) * 100.0, 0, AREA.position.y + (t / TX + 0.5) * 100.0)
		body.add_child(cs)

func _node(tx: int, tz: int, x: int, z: int) -> int: # index on main.GRID of a tile's 20 m node
	return (tz * 5 + z + int((AREA.position.y - _main.GRID_AT.y) / 20.0)) * _main.GRID.x + tx * 5 + x + int((AREA.position.x - _main.GRID_AT.x) / 20.0)

# Fine heights: a smooth surface through the 20 m nodes with some roughness, then the bench for the road cut into it.
func _carve() -> void:
	var nz := FastNoiseLite.new()
	nz.seed = 21
	nz.frequency = 0.045
	nz.fractal_octaves = 3
	var nat := PackedFloat32Array()
	nat.resize(FW * FH)
	nat.fill(0.0)
	var wt := []
	for i in 4: # Catmull-Rom
		var t := i / 4.0
		wt.append([-0.5 * t + t * t - 0.5 * t * t * t, 1.0 - 2.5 * t * t + 1.5 * t * t * t, 0.5 * t + 2.0 * t * t - 1.5 * t * t * t, -0.5 * t * t + 0.5 * t * t * t])
	var gw: int = _main.GRID.x
	for tz in TZ:
		for tx in TX:
			if _used[tz * TX + tx] == 0:
				continue
			var k0 := _node(tx, tz, 0, 0)
			var flat := tx == TX - 1 # the highway's bed: straight lines between the nodes, nothing may swell through the asphalt
			var rows := []
			for j in range(-1, 8):
				var row := PackedFloat32Array()
				for x in TILE + 1:
					var c := k0 + j * gw + x / 4
					var u: Array = wt[x % 4]
					row.append(lerpf(_hd[c], _hd[c + 1], (x % 4) / 4.0) if flat else _hd[c - 1] * u[0] + _hd[c] * u[1] + _hd[c + 1] * u[2] + _hd[c + 2] * u[3])
				rows.append(row)
			for z in TILE + 1:
				var u: Array = wt[z % 4]
				var a: PackedFloat32Array = rows[z / 4]
				var b: PackedFloat32Array = rows[z / 4 + 1]
				var c: PackedFloat32Array = rows[z / 4 + 2]
				var d: PackedFloat32Array = rows[mini(z / 4 + 3, 8)]
				var k := (tz * TILE + z) * FW + tx * TILE
				var pz := AREA.position.y + (tz * TILE + z) * CELL
				for x in TILE + 1:
					if flat:
						nat[k + x] = lerpf(b[x], c[x], (z % 4) / 4.0)
					else:
						var q := Vector2(AREA.position.x + (tx * TILE + x) * CELL, pz)
						nat[k + x] = a[x] * u[0] + b[x] * u[1] + c[x] * u[2] + d[x] * u[3] + (0.0 if _near[k + x] >= 0 else 1.7 * nz.get_noise_2dv(q)) \
							+ maxf(1.0 - q.distance_to(horn) / 16.0, 0.0) * (20.0 + 12.0 * nz.get_noise_2dv(q * 3.0))
	# Along coarse ground the edge follows the straight lines between its nodes: no cracks.
	for tz in TZ:
		for tx in TX:
			if _used[tz * TX + tx] == 0:
				continue
			for e: Array in [[tx - 1, tz, 0, 0, 0, 1], [tx + 1, tz, 5, 0, 0, 1], [tx, tz - 1, 0, 0, 1, 0], [tx, tz + 1, 0, 5, 1, 0]]:
				if _is_fine(e[0], e[1]):
					continue
				for i in TILE + 1:
					var n: int = mini(i / 4, 4)
					var h := lerpf(_hd[_node(tx, tz, e[2] + e[4] * n, e[3] + e[5] * n)], _hd[_node(tx, tz, e[2] + e[4] * (n + 1), e[3] + e[5] * (n + 1))], i / 4.0 - n)
					nat[(tz * TILE + e[3] * 4 + e[5] * i) * FW + tx * TILE + e[2] * 4 + e[4] * i] = h
	_nat = nat
	# The bench: below the road, and below the walls beside it, which _build_road() draws.
	var fine := nat.duplicate()
	for k in FW * FH:
		var i := _near[k]
		if i < 0:
			continue
		var q := Vector2(AREA.position.x + (k % FW) * CELL - pts[i].x, AREA.position.y + (k / FW) * CELL - pts[i].z)
		var off := q.dot(left[i])
		var s := clampf(i * STEP + q.dot(Vector2(-left[i].y, left[i].x)), 0.0, length)
		if i >= first:
			var w := _find(Vector3(q.x + pts[i].x, 0, q.y + pts[i].z))
			s = maxf(w.y, TRAIL)
			off = w.z
		var o := _rail(s, 0 if off > 0.0 else 1)
		var t := smoothstep(o + 7.4, o + 10.8, absf(off))
		if t < 1.0 and (k < FW * (FH - 1) or i >= first): # along the last row the coarse land joins it, already level
			fine[k] = lerpf(minf(point(s, off).y - 0.5, nat[k] - 1.0), nat[k], t)
	_fine = fine

# Height of the drawn ground.
func ground(q: Vector2, natural := false) -> float:
	var g := (q - AREA.position) / CELL
	var h := _nat if natural else _fine
	var w := FW
	if not _is_fine(floori(g.x / TILE), floori(g.y / TILE)):
		g = (q - _main.GRID_AT) / 20.0
		h = _hd
		w = _main.GRID.x
	var i := clampi(int(g.x), 0, w - 2)
	var j := clampi(int(g.y), 0, h.size() / w - 2)
	var f := g - Vector2(i, j)
	var k := j * w + i
	if f.x + f.y < 1.0: # the two triangles of a cell
		return h[k] + (h[k + 1] - h[k]) * f.x + (h[k + w] - h[k]) * f.y
	return h[k + w + 1] + (h[k + w] - h[k + w + 1]) * (1.0 - f.x) + (h[k + 1] - h[k + w + 1]) * (1.0 - f.y)

# Colour of the ground by height and steepness (up = y of its normal); near the edges of the area as the land beyond has it.
func _tint(x: float, y: float, z: float, up: float) -> Color:
	var line := lerpf(210.0, SNOW, smoothstep(0.0, 160.0, minf(x - AREA.position.x, -x))) + 26.0 * sin(x * 0.031 + z * 0.017) + 14.0 * sin(z * 0.06 - x * 0.02)
	var c := Color(0.22, 0.418, 0.15).lerp(Color(0.36, 0.37, 0.19), smoothstep(150.0, 290.0, y))
	c = c.lerp(Color(0.42, 0.40, 0.37), smoothstep(0.14, 0.36, 1.0 - up))
	return c.lerp(Color(0.95, 0.957, 0.976), smoothstep(line - 14.0, line + 14.0, y) * smoothstep(0.35, 0.65, up))

func _draw_ground(mat: Material) -> void:
	for cz in TZ / 2:
		for cx in (TX + 1) / 2:
			var near := _arrays()
			var far := _arrays()
			var fine := false
			for tz in range(cz * 2, cz * 2 + 2):
				for tx in range(cx * 2, mini(cx * 2 + 2, TX)):
					if tx == TX - 1 and not _is_fine(tx, tz):
						continue
					fine = fine or _is_fine(tx, tz)
					_grid(near, tx, tz, 1)
					_grid(far, tx, tz, 2)
			if near[0].is_empty():
				continue
			var mi := _surface(near, mat, "Mountain%d_%d" % [cx, cz])
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # the walls beside the road do that
			if fine:
				_swap(mi, _surface(far, mat, "MountainFar%d_%d" % [cx, cz]), NEAR)

func _arrays() -> Array: # points, normals, colours, triangles
	return [PackedVector3Array(), PackedVector3Array(), PackedColorArray(), PackedInt32Array()]

# Beyond `dist` b is drawn instead of a. Both go by the same point, or there would be a gap or an overlap where they change over.
func _swap(a: MeshInstance3D, b: MeshInstance3D, dist: float) -> void:
	var box := a.get_aabb().merge(b.get_aabb())
	a.custom_aabb = box
	b.custom_aabb = box
	a.visibility_range_end = dist
	b.visibility_range_begin = dist

# One tile: fine ground with every `skip`th point, or else the 20 m land.
func _grid(out: Array, tx: int, tz: int, skip: int) -> void:
	var fine := _is_fine(tx, tz)
	var n := TILE / skip if fine else 5
	if not fine:
		skip = 1
	var cell := 100.0 / n
	var h := _fine if fine else _hd
	var w: int = FW if fine else _main.GRID.x
	var k0 := tz * TILE * FW + tx * TILE if fine else _node(tx, tz, 0, 0)
	var from: int = out[0].size()
	var v := PackedVector3Array()
	var nn := PackedVector3Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()
	var open := [not fine or _is_fine(tx - 1, tz), not fine or _is_fine(tx + 1, tz), not fine or _is_fine(tx, tz - 1), not fine or _is_fine(tx, tz + 1)]
	for z in n + 1:
		for x in n + 1:
			var k := k0 + (z * w + x) * skip
			var y := h[k]
			var l := h[k - skip] if x > 0 or open[0] else 2.0 * y - h[k + skip]
			var r := h[k + skip] if x < n or open[1] else 2.0 * y - h[k - skip]
			var u := h[k - skip * w] if z > 0 or open[2] else 2.0 * y - h[k + skip * w]
			var d := h[k + skip * w] if z < n or open[3] else 2.0 * y - h[k - skip * w]
			var e := Vector3(l - r, 2.0 * cell, u - d).normalized()
			var p := Vector3(AREA.position.x + tx * 100.0 + x * cell, y, AREA.position.y + tz * 100.0 + z * cell)
			v.append(p)
			nn.append(e)
			c.append(_tint(p.x, y, p.z, e.y))
			if x < n and z < n:
				var i := from + z * (n + 1) + x
				idx.append_array([i, i + 1, i + n + 1, i + 1, i + n + 2, i + n + 1])
	out[0].append_array(v)
	out[1].append_array(nn)
	out[2].append_array(c)
	out[3].append_array(idx)

func _surface(a: Array, mat: Material, nm: String) -> MeshInstance3D:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = a[0]
	arr[Mesh.ARRAY_NORMAL] = a[1]
	arr[Mesh.ARRAY_COLOR] = a[2]
	arr[Mesh.ARRAY_INDEX] = a[3]
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = ArrayMesh.new()
	mi.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mi.mesh.surface_set_material(0, mat)
	add_child(mi)
	Gfx.rest()
	return mi

# ---------------- Road ----------------
func build(asphalt: Material, gravel: Material, rock: Material) -> void:
	add_to_group(&"headlights")
	_paint = StandardMaterial3D.new()
	_paint.vertex_color_use_as_albedo = true
	_paint.roughness = 0.75
	_paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	_draw_ground(rock)
	_build_road(0, asphalt, gravel, rock)
	_build_road(1, Gfx.dirt(gravel), gravel, rock)
	_plant()
	_signs()
	_no_entry()
	_build_top()
	_build_peak()

# A band along the road: the same number of points in every row, from left to right, neighbours joined.
class Band:
	var per: int
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	func _init(points: int) -> void:
		per = points
	func row(side: int, p: PackedVector3Array, col: PackedColorArray) -> void: # given from the road outwards
		if side == 0:
			p.reverse()
			col.reverse()
		v.append_array(p)
		c.append_array(col)
	func finish() -> void:
		for i in v.size():
			var x := i % per
			var l := v[i - 1] if x > 0 else v[i]
			var r := v[i + 1] if x < per - 1 else v[i]
			n.append((r - l).cross(v[mini(i + per, v.size() - per + x)] - v[maxi(i - per, x)]).normalized())
	func piece(out: Array, a: int, b: int, step := 1) -> void: # rows a to b
		var i: int = out[0].size()
		for r in Array(range(a, b, step)) + [b]:
			out[0].append_array(v.slice(r * per, (r + 1) * per))
			out[1].append_array(n.slice(r * per, (r + 1) * per))
			out[2].append_array(c.slice(r * per, (r + 1) * per))
			if r > a:
				for x in per - 1:
					out[3].append_array([i - per + x, i + x, i + x + 1, i - per + x, i + x + 1, i - per + x + 1])
			i += per

enum {ROCK, STEEL, STONE_WALL, BANK, OPEN} # what stands beside a row; BANK: of earth and snow, along the trail; OPEN: the fork
var _rows: Array[PackedFloat32Array] = [] # s of every row of points, of the road and of the trail
var _kind: Array[Array] = [] # of each of them [left, right]: a byte per row

func _lay_rows() -> void:
	var s := HRAIL
	var rows := PackedFloat32Array([HWAY - 2.0, HWAY - 1.0, HWAY, HWAY + 1.0])
	while s < length - 1.0:
		rows.append(s)
		var i := clampi(int(s / STEP), 0, first - 4)
		s = s + 1.0 if s < MOUTH + 2.0 else snappedf(s, STEP) + (STEP if maxf(absf(bend[i]), absf(bend[i + 3])) > 0.012 else STEP * 2.0)
	rows.append(length)
	rows.append(length + 0.5) # laps over the link's end
	_rows.append(rows)
	rows = PackedFloat32Array([TRAIL + brink - 3.0, TRAIL + brink - 2.0, TRAIL + brink - 1.0])
	s = TRAIL + brink
	while s < peak_s + ROUND - 0.5:
		rows.append(s)
		s += 1.0 if _end(s) < 20.0 or s > peak_s - 5.0 else 1.5
	rows.append(peak_s + ROUND)
	_rows.append(rows)
	for line in 2:
		var sides := []
		for side in 2:
			var kind := PackedByteArray()
			var rock := 0 # rows since the last rail
			for r in _rows[line].size():
				var at := _rows[line][r]
				var y := point(at, 0.0).y
				if _side(at, (_rail(at, side) + 1.6) * (1.0 - 2.0 * side)).y > y + 0.9:
					kind.append(ROCK)
					rock += 1
					continue
				kind.append(BANK if line == 1 else (STEEL if y < STONE else STONE_WALL))
				if rock < 5: # no short breaks
					for k in range(r - rock, r):
						kind[k] = kind[r]
				rock = 0
			sides.append(kind)
		_kind.append(sides)
	for r in _rows[0].size():
		if absf(_rows[0][r] - fork) < TSIDE - 0.5:
			_kind[0][1][r] = OPEN

# line 0: the road, 1: the trail; `top`: its surface
func _build_road(line: int, top: Material, gravel: Material, rock: Material) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var rows := _rows[line]
	var road := Band.new(7 if line else 3)
	var far := Band.new(2)
	var verge := [Band.new(2), Band.new(2)]
	var ditch := [Band.new(2), Band.new(2)]
	var wall := [Band.new(4), Band.new(4)]
	var cap := [Band.new(4), Band.new(4)] # over the hollow that _carve() left behind the wall
	var far_wall := [Band.new(2), Band.new(2)]
	var beam := [Band.new(3), Band.new(3)]
	var stone := [Band.new(2), Band.new(2), Band.new(2), Band.new(2), Band.new(2), Band.new(2)] # inside, top and outside of either wall
	var white := PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	var steel := PackedColorArray([Color(0.60, 0.62, 0.64), Color(0.74, 0.76, 0.78), Color(0.60, 0.62, 0.64)])
	for r in rows.size():
		var at := rows[r]
		var e := _end(at)
		var i := int(_spot(at).x)
		var lift := Vector3.UP * 0.02 * (1.0 - smoothstep(14.0, 20.0, e)) # over the highway's edge, or the road's
		var y := point(at, 0.0).y
		var dark := Color(0.13, 0.13, 0.14)
		var edges := white.slice(0, 2)
		if line == 0:
			road.row(1, PackedVector3Array([point(at, _wide(at, 0)) + lift, point(at, 0.0) + lift, point(at, -_wide(at, 1)) + lift]), white)
			at = maxf(at, HWAY) # nothing but asphalt on the highway itself
		else: # two ruts that wander about, snow left between and beside them
			dark = DIRT
			var worn := DIRT.lerp(Color(0.05, 0.034, 0.022), smoothstep(peak_s - 12.0, peak_s - 26.0, at) * smoothstep(8.0, 24.0, e))
			var mid := DIRT.lerp(OLD_SNOW, rng.randf_range(0.0, 0.5))
			edges = PackedColorArray([DIRT.lerp(OLD_SNOW, rng.randf_range(0.2, 0.8)), DIRT.lerp(OLD_SNOW, rng.randf_range(0.7, 1.0))])
			var across := PackedVector3Array()
			for o: float in [_wide(at, 0), 1.45, 0.85, 0.0, -0.85, -1.45, -_wide(at, 1)]:
				across.append(point(at, o + (0.35 * sin(at * 0.09) if absf(o) < 1.5 else 0.0)) + lift)
			road.row(1, across, PackedColorArray([edges[0], DIRT, worn, mid, worn, DIRT, edges[0]]))
			at = maxf(at, TRAIL + brink - VERGE) # nothing but dirt on the road itself
		far.row(1, PackedVector3Array([point(at, _wide(at, 0)), point(at, -_wide(at, 1))]), PackedColorArray([dark, dark]))
		for side in 2:
			var sg := 1.0 - 2.0 * side
			var o := _rail(at, side)
			var room := 1.0 / absf(bend[i]) - 1.5 if bend[i] * sg > 0.02 else INF # the inside of a hairpin has only so much
			var a := minf(o + 1.6, room - 4.0)
			var b := minf(o + 5.4, room - 2.0)
			var c := minf(o + 16.0, room)
			var brim := point(at, _wide(at, side) * sg) + lift
			var rail := point(at, o * sg) + Vector3.DOWN * 0.08
			var ga := _side(at, a * sg)
			var gb := _side(at, b * sg)
			var gm := _side(at, (b + c) * 0.5 * sg)
			var gc := _side(at, c * sg)
			var foot := point(at, (o + 0.5) * sg) + Vector3.DOWN * (0.35 if ga.y > y else 0.15)
			var tall := absf(ga.y - foot.y)
			var away := _out(at, side)
			var out := Vector3(away.x, 0, away.y)
			var k: int = _kind[line][side][r]
			ga += out * rng.randf_range(-0.3, 0.3) * clampf(tall - 0.5, 0.0, 1.0) + Vector3.UP * rng.randf_range(-0.1, 0.1) * tall
			var m1 := foot.lerp(ga, rng.randf_range(0.2, 0.45)) + out * rng.randf_range(-0.2, 0.3) * clampf(tall * 0.4, 0.0, 1.0)
			var m2 := foot.lerp(ga, rng.randf_range(0.55, 0.8)) + out * rng.randf_range(-0.35, 0.35) * clampf(tall * 0.4, 0.0, 1.0)
			var up := 1.0 / sqrt(1.0 + pow((gc.y - ga.y) / maxf(c - a, 1.0), 2.0))
			gc.y -= 0.7
			if k == OPEN: # out of the way under the trail
				foot.y -= 3.0; ga.y -= 3.0; gb.y -= 3.0; gm.y -= 3.0; gc.y -= 3.0; m1.y -= 3.0; m2.y -= 3.0
			var soil := _tint(brim.x, y, brim.z, 1.0).lerp(Color(0.36, 0.33, 0.28), 0.0 if y > SNOW + 30.0 else 0.8)
			verge[side].row(side, PackedVector3Array([brim, rail]), edges.duplicate())
			ditch[side].row(side, PackedVector3Array([rail, foot]), PackedColorArray([soil, soil]))
			var g := rng.randf_range(0.8, 1.12)
			var grey := Color(0.42 * g, 0.40 * g, 0.37 * g).lerp(Color(0.95, 0.957, 0.976), smoothstep(3.0, 1.6, tall) * smoothstep(SNOW, SNOW + 40.0, y)) # snow stays where it is not steep
			wall[side].row(side, PackedVector3Array([foot, m1, m2, ga]), PackedColorArray([grey, grey, grey, grey]))
			cap[side].row(side, PackedVector3Array([ga, gb, gm, gc]), PackedColorArray([ga, gb, gm, gc].map(func(p: Vector3) -> Color: return _tint(p.x, p.y, p.z, up))))
			far_wall[side].row(side, PackedVector3Array([brim, ga]), PackedColorArray([soil, _tint(ga.x, ga.y, ga.z, up)]))
			var at_rail := rail + Vector3.UP * (0.08 if k == STEEL and e >= HRAIL else -0.9) # where there is none it runs on underground
			beam[side].row(side, PackedVector3Array([at_rail + Vector3.UP * 0.42, at_rail + Vector3.UP * 0.6 + out * 0.08, at_rail + Vector3.UP * 0.78]), steel.duplicate())
			var low := rail + Vector3.DOWN * 0.7
			var crown := low + Vector3.UP * (1.5 if k == STONE_WALL else 0.2)
			g = rng.randf_range(0.85, 1.1)
			grey = Color(0.50 * g, 0.47 * g, 0.42 * g)
			var back := out * 0.45
			if k == BANK and e > brink - 0.1:
				crown = low + Vector3.UP * (rng.randf_range(0.95, 1.35) if at < peak_s - 20.0 else rng.randf_range(0.9, 1.1)) + out * 0.3 # lower where people stop to look
				back = out * rng.randf_range(0.5, 0.9)
				grey = DIRT.lerp(OLD_SNOW, rng.randf_range(0.55, 1.0))
			for f: Array in [[0, low, crown], [2, crown, crown + back], [4, crown + back, low + out * 0.45 + back]]:
				stone[f[0] + side].row(side, PackedVector3Array([f[1], f[2]]), PackedColorArray([grey, grey]))
	var near := [[road], [verge[0], verge[1]], [ditch[0], ditch[1], wall[0], wall[1], cap[0], cap[1]], [beam[0], beam[1]] + stone]
	if line == 1:
		near = [[road, verge[0], verge[1]], [], near[2], stone]
	for b: Band in near[0] + near[1] + near[2] + near[3] + [far, far_wall[0], far_wall[1]]:
		b.finish()
	var from := 0
	var names: Array = [["RoadPass%d", "ShoulderPass%d", "PassWalls%d", "PassRails%d", "PassFar%d"], ["ShoulderTrail%d", "", "PassWallsTrail%d", "PassRailsTrail%d", "PassFarTrail%d"]][line] # car.gd grips by them
	for k in ceili((rows[-1] - line * TRAIL) / PIECE):
		var to := from + 1
		while to < rows.size() - 1 and rows[to] < line * TRAIL + (k + 1) * PIECE:
			to += 1
		var m := []
		for j in 4:
			var a := _arrays()
			for b: Band in near[j]:
				b.piece(a, from, to)
			if near[j].is_empty():
				m.append(null)
				continue
			if j == 3 and line == 0:
				_extras(a, from, to)
			m.append(_surface(a, [top, gravel, rock, _paint][j], names[j] % k))
			if j < 2:
				Gfx.solid(m[j], a[0], a[3])
			if j != 2:
				m[j].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var a := _arrays()
		for b: Band in [far, far_wall[0], far_wall[1], cap[0], cap[1]]:
			b.piece(a, from, to, 2)
		var fm := _surface(a, rock, names[4] % k)
		_swap(m[2], fm, ROAD_NEAR)
		for j in [0, 1, 3]:
			if m[j]:
				_swap(m[j], fm, ROAD_NEAR)
		m[2].custom_aabb = fm.custom_aabb
		from = to

func _quad(out: Array, p: Array, n: Vector3, col: Color) -> void:
	var i: int = out[0].size()
	out[0].append_array(p)
	out[1].append_array([n, n, n, n])
	out[2].append_array([col, col, col, col])
	out[3].append_array([i, i + 1, i + 2, i, i + 2, i + 3])

func _box(out: Array, at: Transform3D, size: Vector3, col: Color) -> void: # centred on `at`
	var h := size * 0.5
	for f in 6:
		var n := Vector3.ZERO
		n[f % 3] = 1.0 if f < 3 else -1.0
		var u := Vector3.ZERO
		u[(f + 1) % 3] = 1.0
		var v := n.cross(u)
		_quad(out, [at * ((n + u + v) * h), at * ((n + u - v) * h), at * ((n - u - v) * h), at * ((n - u + v) * h)], at.basis * n, col)

func _stand(at: Vector3, face: Vector2) -> Transform3D: # upright, front (+z) towards `face`
	var z := Vector3(face.x, 0, face.y).normalized()
	return Transform3D(Basis(Vector3.UP.cross(z), Vector3.UP, z), at)

# A line on the road from s to e, `width` m wide, between the given distances from its middle.
func _line(out: Array, s: float, e: float, a: float, b: float, width: float, col: Color) -> void:
	var up := Vector3.UP * 0.035
	_quad(out, [point(s, a + width) + up, point(e, b + width) + up, point(e, b) + up, point(s, a) + up], Vector3.UP, col)

# The road's lines, the posts of its steel rail and the chevrons round the hairpins, for rows a to b.
func _extras(out: Array, a: int, b: int) -> void:
	var white := Color(0.80, 0.80, 0.74)
	var yellow := Color(0.86, 0.64, 0.10)
	for r in range(a, b):
		var s := _rows[0][r]
		var e := _rows[0][r + 1]
		var i := clampi(int(s / STEP), 0, first - 3)
		if minf(s, length - e) > HWAY + FILLET:
			for side in 2:
				var sg := 1.0 - 2.0 * side
				var bay: bool = wide[side][i] > edge[i] + 0.5
				if (not bay or r % 2 == 0) and _kind[0][side][r] != OPEN: # broken where cars pull off
					_line(out, s, e, (edge[i] - 0.35) * sg - 0.07, (edge[mini(int(e / STEP), first - 1)] - 0.35) * sg - 0.07, 0.14, white)
			if maxf(absf(bend[i]), absf(bend[i + 2])) > 0.012: # no overtaking
				for o: float in [-0.21, 0.09]:
					_line(out, s, e, o, o, 0.12, yellow)
			elif int(s / STEP) % 4 < 2:
				_line(out, s, s + STEP, -0.06, -0.06, 0.12, yellow)
		if r % 2 == 0:
			for side in 2:
				if _kind[0][side][r] == STEEL and minf(s, length - s) >= HRAIL:
					var o := (_rail(s, side) + 0.17) * (1.0 - 2.0 * side)
					_box(out, _stand(point(s, o) + Vector3.UP * 0.25, dir_at(s)), Vector3(0.1, 1.1, 0.14), Color(0.55, 0.57, 0.59))
	# chevrons: every other board faces the other way
	var k := ceili(_rows[0][a] / 5.0)
	while k * 5.0 < _rows[0][b]:
		var s := k * 5.0
		var i := int(s / STEP)
		if absf(bend[i]) > 0.034:
			var side := 1 if bend[i] > 0.0 else 0
			var sg := 1.0 - 2.0 * side
			var way := 1.0 if k % 2 == 0 else -1.0 # the way the driver who reads it goes
			var at := _stand(point(s, (_rail(s, side) + 0.42) * sg) + Vector3.UP * 1.4, -dir_at(s) * way - _left_at(s) * sg * 0.9)
			_box(out, at * Transform3D(Basis.IDENTITY, Vector3(0, -0.6, -0.06)), Vector3(0.09, 1.9, 0.07), Color(0.4, 0.42, 0.43))
			_box(out, at, Vector3(1.0, 0.8, 0.05), Color(0.95, 0.72, 0.05))
			var m := -way * signf(bend[i]) # -1: points to the left
			for h: float in [0.33, -0.33]:
				_quad(out, [at * Vector3(0.36 * m, 0, 0.03), at * Vector3(-0.02 * m, h, 0.03), at * Vector3(-0.36 * m, h, 0.03), at * Vector3(0.02 * m, 0, 0.03)], at.basis.z, Color(0.04, 0.04, 0.05))
		k += 1
	# where the road ends: a line to stop at
	for end in 2:
		if (end == 0 and a == 0) or (end == 1 and b == _rows[0].size() - 1):
			var at := 12.6 if end == 0 else length - 13.2
			var o := 0.3 if end == 0 else -0.3 - _wide(at, 1) + 1.0
			_line(out, at, at + 0.6, o, o, _wide(at, end) - 1.0, white)

# ---------------- Trees, rocks and signs ----------------
func _plant() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var nz := FastNoiseLite.new()
	nz.seed = 4
	nz.frequency = 0.009
	var hw = _main.city.links[0]
	var pine: ArrayMesh = _main._baked([[_main._trunk(0.26, 2.2), Vector3(0, 1.1, 0), Color(0.22, 0.15, 0.09)], [_main._cone(2.3, 4.2), Vector3(0, 3.6, 0), Color(0.08, 0.20, 0.09)],
		[_main._cone(1.7, 3.6), Vector3(0, 5.7, 0), Color(0.10, 0.24, 0.10)], [_main._cone(1.0, 2.8), Vector3(0, 7.7, 0), Color(0.12, 0.27, 0.11)]])
	var ball: Array = _main._ball(1.0, 7, 4).get_mesh_arrays()
	var st := SurfaceTool.new() # a lump of rock
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for i: int in ball[Mesh.ARRAY_INDEX]:
		var v: Vector3 = ball[Mesh.ARRAY_VERTEX][i]
		st.set_color(Color(0.34, 0.32, 0.29))
		st.add_vertex(v * Vector3(1.0, 0.75, 0.85) * (0.86 + 0.24 * sin(v.x * 5.0 + v.y * 9.0) * cos(v.z * 6.0 - v.y * 4.0)))
	st.generate_normals()
	st.set_material(_paint)
	var boulder := st.commit()
	for cz in TZ / 2:
		for cx in (TX + 1) / 2:
			var trees: Array[Transform3D] = []
			var green: Array[Color] = []
			var rocks: Array[Transform3D] = []
			var grey: Array[Color] = [] # none: the material has its own
			for i in 110:
				var q := AREA.position + Vector2(cx + rng.randf(), cz + rng.randf()) * 200.0
				if not AREA.has_point(q) or (q.x > -20.0 and _main.city.along(hw, q).y < 34.0):
					continue
				var w := _find(Vector3(q.x, 0, q.y))
				var beside := INF if w.x < 0.0 else absf(w.z) - _rail(w.y, 0 if w.z > 0.0 else 1)
				var big := rng.randf_range(0.75, 1.35)
				if beside < 4.0:
					continue
				var y := ground(q, beside < 11.0)
				var steep := Vector2(ground(q + Vector2(3, 0), beside < 11.0) - y, ground(q + Vector2(0, 3), beside < 11.0) - y).length() / 3.0
				if i < 75:
					if steep < 1.0 and nz.get_noise_2dv(q) > -0.12 + 0.9 * smoothstep(190.0, 320.0, y):
						trees.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(big, big * rng.randf_range(0.9, 1.2), big)), Vector3(q.x, y - 0.4 - steep, q.y)))
						green.append(Color.WHITE * rng.randf_range(0.75, 1.2))
				elif y > 90.0 or steep > 0.5:
					rocks.append(Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, 0)).scaled(Vector3.ONE * big * big * 1.3), Vector3(q.x, y, q.y)))
			_scatter(pine, trees, green, 700.0)
			_scatter(boulder, rocks, grey, 450.0)
	# stones that came down the rock walls, and on the trail's banks
	for line in 2:
		var rows := _rows[line]
		for from in range(0, rows.size(), 50):
			var stones: Array[Transform3D] = []
			for r in range(from, mini(from + 50, rows.size())):
				for side in 2:
					var bank: bool = _kind[line][side][r] == BANK
					if (bank or _kind[line][side][r] == ROCK) and rng.randf() < 0.3:
						var p := point(rows[r], (_rail(rows[r], side) + rng.randf_range(0.25, 0.6) + 0.4 * int(bank)) * (1.0 - 2.0 * side))
						stones.append(Transform3D(Basis.from_euler(Vector3(rng.randf(), rng.randf() * TAU, 0)).scaled(Vector3.ONE * rng.randf_range(0.12, 0.4)), p + Vector3.UP * (0.3 if bank else -0.15)))
			_scatter(boulder, stones, [], 200.0)

func _scatter(mesh: Mesh, at: Array[Transform3D], tint: Array[Color], reach: float) -> void:
	if at.is_empty():
		return
	var mm: GeometryInstance3D = _main._mm(mesh, at, not tint.is_empty(), tint)
	mm.visibility_range_end = reach
	if mesh.get_aabb().size.y < 3.0:
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# A board on posts. `at`: the middle of its foot; it faces `face`.
func _sign(at: Vector3, face: Vector2, text: String, size: Vector2, height := 2.2, col := Color(0.05, 0.28, 0.16), ink := Color.WHITE) -> void:
	var out := _arrays()
	var t := _stand(at, face)
	_box(out, t * Transform3D(Basis.IDENTITY, Vector3(0, height + size.y * 0.5, 0)), Vector3(size.x, size.y, 0.1), col)
	for x: float in ([-0.36, 0.36] if size.x > 2.0 else [0.0]):
		_box(out, t * Transform3D(Basis.IDENTITY, Vector3(x * size.x, height * 0.5 - 0.6, -0.12)), Vector3(0.14, height + 1.2 + size.y, 0.12), Color(0.4, 0.42, 0.43))
	var mi := _surface(out, _paint, "PassSign")
	mi.visibility_range_end = 80.0 + size.x * 25.0
	var l := Label3D.new()
	l.text = text
	l.font_size = 96
	var lines := text.split("\n")
	var longest := 0
	for line in lines:
		longest = maxi(longest, line.length())
	l.pixel_size = minf(size.y / lines.size() * 0.0075, size.x * 1.45 / (96.0 * longest))
	l.modulate = ink
	l.outline_size = 0
	l.transform = t * Transform3D(Basis.IDENTITY, Vector3(0, height + size.y * 0.5, 0.07))
	l.visibility_range_end = mi.visibility_range_end
	add_child(l)

func _signs() -> void:
	var c: Node = _main.city
	var hw = c.links[0]
	var top := Data.TOP * STEP
	for l in c.links: # on the valley road, 80 m before every turn from either side
		for way: int in [1, -1]:
			var i := posmod(l.ring - 14 * way, _main._trk.size())
			var wide_ := maxf(4.4, l.name.length() * 0.52)
			_sign(_main._guard_point(i, l.side * (8.8 + wide_ * 0.5)) + Vector3.DOWN * 0.4, -_main._tangent(i) * way, l.name + " >>" if l.side * way < 0.0 else "<< " + l.name, Vector2(wide_, 1.5), 2.2)
	_sign(c.point(hw, ends[0] + 90.0, 14.2) + Vector3.DOWN * 0.8, c.dir_at(hw, ends[0] + 90.0), "FALCON PASS\nFROM THE VALLEY", Vector2(5.2, 1.9), 2.6) # no way up there
	_sign(c.point(hw, ends[0], -14.2) + Vector3.DOWN * 0.8, _left_of_highway(ends[0]), "<< LARKHAVEN     TUNNEL >>", Vector2(8.0, 1.5), 1.8)
	var up = c.links[1]
	_sign(c.point(up, 40.0, -10.6), -c.dir_at(up, 40.0), "FALCON PASS\n%.1f km" % ((length - top + up.length) / 1000.0), Vector2(4.2, 1.8), 2.0)
	var across: Vector3 = _main._guard_point(up.ring, -up.side * 10.4) # over the valley road, for those who come down
	_sign(across, c.dir_at(up, 0.0), "<< LARKHAVEN\nNORTHERN ROAD", Vector2(7.0, 2.2), 1.6)
	# on the way up: how far to the top, on the right-hand side
	for d in range(500, int(length - top) - 60, 500):
		_beside(top + d, -1.0, "TOP\n%.1f km" % (d / 1000.0), Vector2(1.5, 1.1))
	_beside(length - 50.0, -1.0, _name(), Vector2(3.6, 1.6))
	# the trail: a board from either side of the fork, one at its mouth, and how far to the peak
	var brown := Color(0.24, 0.13, 0.05)
	var far := (peak_s - TRAIL) / 1000.0
	_beside(fork + 42.0, -1.0, "<< PEAK, OFF-ROAD %.1f km\nCAR PARK, LARKHAVEN >>" % far, Vector2(5.0, 1.5), brown)
	_beside(fork - 42.0, 1.0, "PEAK >>\nOFF-ROAD %.1f km" % far, Vector2(3.2, 1.4), brown)
	_beside(TRAIL + 28.0, 1.0, "FALCON PEAK  %d m\nOFF-ROAD, SLOW" % roundi(pts[-1].y), Vector2(3.6, 1.4), brown)
	for d in [1000, 500]:
		_beside(peak_s - d, 1.0, "PEAK\n%.1f km" % (d / 1000.0), Vector2(1.5, 1.1), brown)
	for way: float in [1.0, -1.0]:
		_beside(top + 90.0 * way, way, "STEEP DESCENT\nLOW GEAR", Vector2(3.0, 1.4), Color(0.95, 0.72, 0.05), Color(0.05, 0.05, 0.05))

# Nobody drives up from the city's side: the way there is the highway first. A barrier across that lane, open for those who come down.
func _no_entry() -> void:
	var out := _arrays()
	var at := _stand(point(42.0, -3.5), -dir_at(42.0)) # faces the highway
	for k in 8:
		for h: float in [0.55, 1.0]:
			_box(out, at * Transform3D(Basis.IDENTITY, Vector3(-2.45 + k * 0.7, h, 0)), Vector3(0.7, 0.3, 0.06), Color(0.72, 0.06, 0.04) if k % 2 == int(h > 0.8) else Color(0.85, 0.85, 0.82))
	for x: float in [-2.4, 0.0, 2.4]:
		_box(out, at * Transform3D(Basis.IDENTITY, Vector3(x, 0.45, -0.08)), Vector3(0.1, 1.5, 0.1), Color(0.4, 0.42, 0.43))
	_surface(out, _paint, "PassSignBarrier").visibility_range_end = 250.0
	_sign(at.origin, -dir_at(42.0), "NO ENTRY", Vector2(2.8, 0.8), 1.35, Color(0.72, 0.06, 0.04))
	var body := StaticBody3D.new()
	body.name = "NoEntry"
	body.add_to_group(&"rail")
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(5.6, 3.0, 0.4)
	body.add_child(cs)
	add_child(body)
	body.transform = at

func _name() -> String:
	return "FALCON PASS\n%d m" % roundi(pts[Data.TOP].y)

func _left_of_highway(s: float) -> Vector2:
	var f: Vector2 = _main.city.dir_at(_main.city.links[0], s)
	return Vector2(f.y, -f.x)

func _beside(s: float, way: float, text: String, size: Vector2, col := Color(0.05, 0.28, 0.16), ink := Color.WHITE) -> void:
	var side := 1 if way > 0.0 else 0
	var line := int(s > TRAIL * 0.5)
	var o := _rail(s, side) + (0.35 if _kind[line][side][clampi(_rows[line].bsearch(s), 0, _rows[line].size() - 1)] == ROCK else 0.75 + size.x * 0.5)
	_sign(point(s, -o * way), -dir_at(s) * way + _left_at(s) * way * 0.25, text, size, 1.5, col, ink)

# ---------------- The top ----------------
# A car park with the city below on one side; behind its wall a tea stall, benches and the sign with the height.
func _build_top() -> void:
	var s0 := Data.TOP * STEP
	var out := _arrays()
	var wood := Color(0.42, 0.27, 0.14)
	var here := func(s: float, off: float) -> Transform3D: return _stand(point(s0 + s, -off), _left_at(s0 + s)) # front to the road
	for k in 9: # bays
		_line(out, s0 - 20.0 + k * 5.0, s0 - 19.86 + k * 5.0, -16.8, -16.8, 5.2, Color(0.80, 0.80, 0.74))
	# tea stall
	var hut: Transform3D = here.call(-15.0, 21.9)
	for b: Array in [[Vector3(0, 0.0, 0), Vector3(5.6, 0.4, 3.4), Color(0.45, 0.43, 0.40)], [Vector3(0, 1.4, -1.5), Vector3(5.2, 2.6, 0.14), Color(0.10, 0.42, 0.45)],
			[Vector3(-2.55, 1.4, 0), Vector3(0.14, 2.6, 3.0), Color(0.10, 0.42, 0.45)], [Vector3(2.55, 1.4, 0), Vector3(0.14, 2.6, 3.0), Color(0.10, 0.42, 0.45)],
			[Vector3(0, 0.7, 1.35), Vector3(5.2, 1.0, 0.45), wood], [Vector3(0, 1.22, 1.4), Vector3(5.4, 0.06, 0.65), Color(0.75, 0.72, 0.66)],
			[Vector3(0, 1.6, -1.25), Vector3(4.8, 0.06, 0.4), wood], [Vector3(0, 2.1, -1.25), Vector3(4.8, 0.06, 0.4), wood]]:
		_box(out, hut * Transform3D(Basis.IDENTITY, b[0]), b[1], b[2])
	_box(out, hut * Transform3D(Basis(Vector3.RIGHT, 0.12), Vector3(0, 2.85, 0.35)), Vector3(6.2, 0.1, 4.6), Color(0.62, 0.16, 0.10))
	for k in 11: # striped awning, jars and packets on the shelves, cups
		_box(out, hut * Transform3D(Basis.IDENTITY, Vector3(-2.8 + k * 0.56, 2.38, 2.62)), Vector3(0.56, 0.36, 0.05), Color(0.90, 0.86, 0.78) if k % 2 else Color(0.80, 0.20, 0.12))
		for y: float in [1.76, 2.26]:
			_box(out, hut * Transform3D(Basis.IDENTITY, Vector3(-2.1 + k * 0.42, y, -1.25)), Vector3(0.24, 0.26, 0.2), Color.from_hsv(fmod(k * 0.37 + y, 1.0), 0.7, 0.75))
		if k % 3 == 0:
			_box(out, hut * Transform3D(Basis.IDENTITY, Vector3(-2.2 + k * 0.4, 1.31, 1.45)), Vector3(0.12, 0.13, 0.12), Color(0.95, 0.95, 0.92))
	for x: float in [-9.0, -5.8, 4.5, 8.0]: # benches, two with a table
		var seat: Transform3D = here.call(x, 20.4 if x > 0.0 else 21.6)
		_box(out, seat * Transform3D(Basis.IDENTITY, Vector3(0, 0.45, 0)), Vector3(1.9, 0.07, 0.42), wood)
		for l: float in [-0.75, 0.75]:
			_box(out, seat * Transform3D(Basis.IDENTITY, Vector3(l, 0.2, 0)), Vector3(0.1, 0.45, 0.36), wood)
		if x < 0.0:
			_box(out, seat * Transform3D(Basis.IDENTITY, Vector3(0, 0.72, 0.75)), Vector3(1.5, 0.06, 0.6), Color(0.15, 0.45, 0.62))
			_box(out, seat * Transform3D(Basis.IDENTITY, Vector3(0, 0.35, 0.75)), Vector3(0.12, 0.7, 0.12), wood)
	# masts with strings of little flags from one to the next
	var masts := [here.call(-19.5, 20.6), here.call(-10.5, 20.6), here.call(12.0, 20.6), here.call(20.0, 20.6)]
	for m: Transform3D in masts:
		_box(out, m * Transform3D(Basis.IDENTITY, Vector3(0, 2.9, 0)), Vector3(0.12, 6.2, 0.12), Color(0.85, 0.85, 0.82))
	for k in 3:
		var a: Vector3 = masts[k].origin + Vector3.UP * 5.9
		var b: Vector3 = masts[k + 1].origin + Vector3.UP * 5.9
		var n := int(a.distance_to(b) / 0.8)
		for i in n:
			var p := a.lerp(b, (i + 0.1) / n) + Vector3.DOWN * 4.0 * 0.9 * (float(i) / n) * (1.0 - float(i) / n)
			var q := a.lerp(b, (i + 0.9) / n) + Vector3.DOWN * 4.0 * 0.9 * ((i + 1.0) / n) * (1.0 - (i + 1.0) / n)
			_quad(out, [p, q, p.lerp(q, 0.6) + Vector3.DOWN * 0.55, p.lerp(q, 0.4) + Vector3.DOWN * 0.55], masts[k].basis.z, [Color(0.85, 0.2, 0.1), Color(0.95, 0.75, 0.1), Color(0.1, 0.5, 0.3), Color(0.15, 0.4, 0.7), Color(0.92, 0.9, 0.85)][i % 5])
	var mi := _surface(out, _paint, "JunoonTop")
	mi.visibility_range_end = 700.0
	var board: Transform3D = here.call(1.0, 21.6)
	_sign(board.origin, Vector2(board.basis.z.x, board.basis.z.z), _name(), Vector2(8.0, 2.6), 1.3, Color(0.10, 0.20, 0.34))
	var name_board := hut * Vector3(0, 2.75, 2.5)
	_sign(name_board, Vector2(hut.basis.z.x, hut.basis.z.z), "MOUNTAIN TEA", Vector2(3.6, 0.7), 0.0, Color(0.95, 0.80, 0.20), Color(0.55, 0.08, 0.05))
	var lamp := OmniLight3D.new()
	lamp.position = hut * Vector3(0, 2.3, 1.0)
	lamp.light_color = Color(1.0, 0.75, 0.45)
	lamp.light_energy = 3.0
	lamp.omni_range = 16.0
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 150.0
	lamp.visible = false
	add_child(lamp)
	_lamps.append(lamp)

# The peak: beyond the turning place the horn with a flag, the board with the height, and benches to look at it all.
func _build_peak() -> void:
	var out := _arrays()
	var s := peak_s + ROUND # straight ahead
	var ahead := dir_at(peak_s)
	var foot := Vector3(horn.x, 0, horn.y)
	for i in 169: # its highest spot
		var q := horn + Vector2(i % 13 - 6, i / 13 - 6)
		if ground(q) > foot.y:
			foot = Vector3(q.x, ground(q), q.y)
	_box(out, Transform3D(Basis.IDENTITY, foot + Vector3.UP * 2.5), Vector3(0.14, 6.0, 0.14), Color(0.85, 0.85, 0.82))
	var wind := Vector3(0.95, 0, 0.3)
	for k in 6: # it flies in waves
		var a := foot + Vector3.UP * 5.4 + wind * k * 0.6 + Vector3(0, -0.05 * k, 0.16 * sin(k * 1.7))
		var b := foot + Vector3.UP * 5.4 + wind * (k + 1) * 0.6 + Vector3(0, -0.05 * (k + 1), 0.16 * sin((k + 1) * 1.7))
		_quad(out, [a, b, b + Vector3.DOWN * 2.0, a + Vector3.DOWN * 2.0], Vector3(-0.3, 0, 0.95), Color(0.90, 0.35, 0.08))
	for x: float in [-1.0, 1.0]: # benches, to look over the edge
		var at := point(peak_s, x * (ROUND + 1.5))
		var seat := _stand(at, Vector2(at.x - pts[-1].x, at.z - pts[-1].z))
		_box(out, seat * Transform3D(Basis.IDENTITY, Vector3(0, 0.45, 0)), Vector3(1.9, 0.07, 0.42), Color(0.42, 0.27, 0.14))
		for l: float in [-0.75, 0.75]:
			_box(out, seat * Transform3D(Basis.IDENTITY, Vector3(l, 0.1, 0)), Vector3(0.1, 0.7, 0.36), Color(0.42, 0.27, 0.14))
	_surface(out, _paint, "JunoonTopPeak").visibility_range_end = 900.0
	_sign(point(s, ROUND + 1.0), -ahead, "FALCON PEAK\n%d m" % roundi(pts[-1].y), Vector2(6.0, 2.2), 1.2, Color(0.10, 0.20, 0.34))

func set_headlights(on: bool) -> void: # called by weather.gd
	for l in _lamps:
		l.visible = on

# The hill `off` m to the left of the road at s, as it was without the road.
func _side(s: float, off: float) -> Vector3:
	var p := point(s, off)
	p.y = ground(Vector2(p.x, p.z), true)
	return p

# main._build_guardrails(): the highway's rails with an opening at the junction, and walls along this road. [points, side, no beam]
func rails(runs: Array) -> Array:
	var c: Node = _main.city
	var hw = c.links[0]
	var gaps: Array[float] = hw.gaps
	var out := runs.slice(1)
	for run: Array in [runs[0]]: # the highway's left side
		var part := PackedVector3Array()
		var g := 0
		for p: Vector3 in run[0]:
			var s: float = c.along(hw, Vector2(p.x, p.z)).x
			if g < gaps.size() and s > gaps[g] - SIDE:
				part.append(c.point(hw, gaps[g] - SIDE, HRAIL))
				out.append([part, run[1]])
				part = PackedVector3Array([c.point(hw, gaps[g] + SIDE, HRAIL)])
				g += 1
			if g == 0 or s > gaps[g - 1] + SIDE:
				part.append(p)
		out.append([part, run[1]])
	_lay_rows()
	for line in 2:
		for side in 2:
			var run := PackedVector3Array()
			for r in _rows[line].size():
				var at := _rows[line][r]
				if _kind[line][side][r] == OPEN and not run.is_empty():
					out.append([run, 1.0 - 2.0 * side, true])
					run = PackedVector3Array()
				elif _kind[line][side][r] != OPEN and _end(at) > [HRAIL, brink][line] - 0.5 and (line == 1 or at <= length):
					run.append(point(at, _rail(at, side) * (1.0 - 2.0 * side)))
			out.append([run, 1.0 - 2.0 * side, true])
	return out
