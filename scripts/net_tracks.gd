extends RefCounted
# The routes of the multiplayer races. A route is a line of points STEP m apart from the last row of the grid to the finish;
# net_race.gd puts the grid, gates and map on it. "+" = to the left of travel.

const Plan := preload("res://scripts/city_plan.gd")
const NAMES := ["VALLEY", "CITY", "MOUNTAIN PEAK", "HIGHWAY"] # the order goes over the network: a change needs a new Room.VERSION
const STEP := 6.0
const START := 8         # point of the start line; the rows stand on 6, 4, 2 and 0
const VALLEY_END := 770  # road sample: the road is a loop of 884, so start and finish are apart and the route never overlaps
const STREETS := [ # crossings (column, row) of city_plan.gd, and how far right of the centreline to drive from each to the next
	[Vector2i(1, 5), 4.4], [Vector2i(7, 5), 4.4], [Vector2i(7, 1), 12.9], [Vector2i(0, 1), 4.4], [Vector2i(0, 3), 5.0], [Vector2i(3, 3), 4.4], [Vector2i(3, 5), 0.0]]
const RING := 26         # road sample of the last row: the valley road leads to the highway
const HIGHWAY_END := 1960.0 # m along the highway: 340 m are left to stop before the city
const CLIMB := 2431.0    # m of asphalt before the trail: the start is on a fairly straight piece

# {line, gates: count with the finish, reach: m to each side of the line that a gate counts, grid: m from the line to the two
# columns of cars, start/finish: half width of the arches, closed: walls across other streets, [place, direction, half width]}
static func route(main: Node, track: int) -> Dictionary:
	match track:
		1:
			return {line = _city(), gates = 9, reach = 30.0, grid = 1.8, start = 4.4, finish = 4.4, closed = _closed()} # the reach takes in both roads along the canal
		2:
			return {line = _peak(main.mountain), gates = 8, reach = 10.0, grid = 2.5, start = 6.2, finish = 5.0}
		3:
			return {line = _highway(main), gates = 7, reach = 18.0, grid = 3.0, start = 7.0, finish = 4.8} # the reach takes in both directions
	var line := PackedVector3Array()
	for i in range(2 - START, VALLEY_END + 1):
		var k := posmod(i, main._trk.size())
		line.append(Vector3(main._trk[k].x, main._trk_y[k], main._trk[k].y))
	return {line = line, gates = 7, reach = 10.0, grid = 3.0, start = 7.0, finish = 7.0}

static func _city() -> PackedVector3Array:
	var at := PackedVector2Array() # the corners, in the driving lane
	for k in STREETS.size():
		var here := Plan.node(STREETS[k][0])
		var out := (Plan.node(STREETS[k + 1][0]) - here).normalized() if k < STREETS.size() - 1 else Vector2.ZERO
		var come := (here - Plan.node(STREETS[k - 1][0])).normalized() if k > 0 else Vector2.ZERO
		if k > 0:
			here += Vector2(-come.y, come.x) * STREETS[k - 1][1]
		if out != Vector2.ZERO:
			here += Vector2(-out.y, out.x) * STREETS[k][1]
		at.append(here)
	at[0].x += 20.0 # clear of the crossings at both ends
	at[-1].y -= 30.0
	var fine := PackedVector2Array([at[0]])
	for k in range(1, at.size() - 1):
		_corner(fine, at[k] + (at[k - 1] - at[k]).normalized() * 16.0, at[k], at[k] + (at[k + 1] - at[k]).normalized() * 16.0)
	fine.append(at[-1])
	var line := PackedVector3Array()
	for p in _even(fine):
		var up := Plan.deck(p.x) if absf(p.y - Plan.FLY_Z) < Plan.FLY_HALF else 0.0
		line.append(Vector3(Plan.MID.x + p.x, Plan.Y + up, Plan.MID.y + p.y))
	return line

# Every way off the route: the other streets at each crossing it touches, and the two roads beside the flyover.
static func _closed() -> Array:
	var on := {} # [crossing, direction] of the streets the route drives
	for k in STREETS.size() - 1:
		var c: Vector2i = STREETS[k][0]
		var to: Vector2i = STREETS[k + 1][0]
		var d := (to - c).sign()
		while c != to:
			on[[c, d]] = true
			c += d
			on[[c, -d]] = true
	var out := []
	var done := {}
	for key: Array in on:
		var c: Vector2i = key[0]
		if done.has(c):
			continue
		done[c] = true
		var arms := Plan.arms(c)
		for k in 4:
			var d: Vector2i = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)][k]
			if arms[k] == "." or on.has([c, d]):
				continue
			var at := Plan.node(c) + Vector2(d) * (Plan.box(c) + Vector2.ONE * 7.0) # clear of the round kerbs
			out.append([_street(at), Vector2(d), Plan.KINDS[arms[k]].half + Plan.KINDS[arms[k]].walk])
	var f: Dictionary = Plan.KINDS.F
	var beside: float = (f.half + f.walk - Plan.FLY_HALF) * 0.5
	for end: Array in [[Plan.FLY_X[0] + 2.0, Vector2(1, 0)], [Plan.FLY_X[3] - 2.0, Vector2(-1, 0)]]:
		for side in [-1.0, 1.0]:
			out.append([_street(Vector2(end[0], Plan.FLY_Z + side * (Plan.FLY_HALF + beside))), end[1], beside])
	return out

static func _street(p: Vector2) -> Vector3:
	return Vector3(Plan.MID.x + p.x, Plan.Y, Plan.MID.y + p.y)

# The valley road, right onto the highway, through the tunnel and on towards the city, in the right-hand half.
static func _highway(main: Node) -> PackedVector3Array:
	var l = main.city.links[0]
	var fine := PackedVector2Array()
	for i in range(RING, l.ring - 2):
		fine.append(main._trk[i])
	_corner(fine, main._trk[l.ring - 3], main._trk[l.ring], _flat(main.city.point(l, 20.0, 0.0)))
	var s := 23.0
	while s <= HIGHWAY_END:
		fine.append(_flat(main.city.point(l, s, -5.4 * smoothstep(24.0, 110.0, s))))
		s += 3.0
	var line := PackedVector3Array()
	for p in _even(fine):
		var w: Vector3 = main.city.where(Vector3(p.x, 0.0, p.y))
		var y: float
		if w.x >= 0.0:
			y = main.city.road_y(w)
		else:
			var i: float = main._nearest(Vector3(p.x, 0.0, p.y)).x
			y = lerpf(main._trk_y[int(i)], main._trk_y[(int(i) + 1) % main._trk.size()], i - int(i))
		line.append(Vector3(p.x, y, p.y))
	return line

static func _peak(hill: Node) -> PackedVector3Array:
	var fine := PackedVector2Array()
	var s: float = hill.fork + CLIMB + START * STEP
	while s > hill.fork + 20.0:
		fine.append(_flat(hill.point(s, 0.0)))
		s -= 3.0
	_corner(fine, _flat(hill.point(hill.fork + 18.0, 0.0)), _flat(hill.point(hill.fork, 0.0)), _flat(hill.point(hill.TRAIL + 18.0, 0.0)))
	s = hill.TRAIL + 21.0
	while s < hill.peak_s - 8.0:
		fine.append(_flat(hill.point(s, 0.0)))
		s += 3.0
	var line := PackedVector3Array()
	for p in _even(fine):
		var w: Vector3 = hill._find(Vector3(p.x, 0.0, p.y))
		line.append(Vector3(p.x, hill.road_y(w), p.y))
	return line

static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)

static func _corner(out: PackedVector2Array, a: Vector2, c: Vector2, b: Vector2) -> void:
	for k in 9:
		var t := k / 8.0
		out.append(a.lerp(c, t).lerp(c.lerp(b, t), t))

static func _even(fine: PackedVector2Array) -> PackedVector2Array: # the same line in steps of STEP
	var out := PackedVector2Array([fine[0]])
	var need := STEP
	for k in fine.size() - 1:
		var d := fine[k].distance_to(fine[k + 1])
		var at := 0.0
		while d - at >= need:
			at += need
			need = STEP
			out.append(fine[k].lerp(fine[k + 1], at / d))
		need -= d - at
	return out
