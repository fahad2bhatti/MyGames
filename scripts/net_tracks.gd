extends RefCounted
# The routes of the multiplayer races. A route is a line of points STEP m apart from the last row of the grid to the finish;
# net_race.gd puts the grid, gates and map on it. "+" = to the left of travel.

const Plan := preload("res://scripts/city_plan.gd")
const NAMES := ["VALLEY", "CITY", "FALCON PEAK", "HIGHWAY", "CIRCUIT", "FALCON PASS", "CHEENAR PASS", "SHEESHA PASS", "BARFANI TOP", "DESERT",
	"LARKHAVEN", "NORTHERN ROAD", "DESERT", "ISLAMABAD", "MOTORWAY", "HASAN ABDAL", "ATTOCK", "MURREE", "NATHIA GALI", "ABBOTTABAD", "NARAN", "BABUSAR TOP", "HUNZA", "PASSU CONES"] # the order goes over the network: a change needs a new Room.VERSION
const MAPS := ["open", "open", "open", "north", "circuit", "open", "north", "north", "north", "desert",
	"open", "north", "desert", "islamabad", "motorway", "hasan", "attock", "murree", "nathia", "abbott", "naran", "babusar", "hunza", "passu"] # main.map_name of each
const ROAM := 10         # from here on no races but FREE ROAM, and where it begins: net_roam.gd
const CLOCK := "24 HOURS" # the day goes round; with every other sky the hour stands still
const SKIES := [CLOCK, "DAY", "NIGHT", "RAIN", "FOG"]
const LOOPS := [0, 4, 9] # tracks that come back to their start: they have laps
const STEP := 6.0
const START := 8         # point of the start line; the rows stand on 6, 4, 2 and 0
const STREETS := [ # crossings (column, row) of city_plan.gd, and how far right of the centreline to drive from each to the next
	[Vector2i(1, 5), 4.4], [Vector2i(7, 5), 4.4], [Vector2i(7, 1), 12.9], [Vector2i(0, 1), 4.4], [Vector2i(0, 3), 5.0], [Vector2i(3, 3), 4.4], [Vector2i(3, 5), 0.0]]
const HIGHWAY := Vector2i(10300, 11900) # points of the northern road, 3 m apart: its long highway, grass turning to sand
const NORTH_CLIMB := 1500  # points: the longest climb to one of the northern passes
const CLIMB := 2431.0    # m of asphalt before the trail: the start is on a fairly straight piece
const PASS_CLIMB := 3600.0 # m of asphalt up to the top of FALCON PASS

static func loops(track: int) -> bool:
	return track in LOOPS

static func roams(track: int) -> bool:
	return track >= ROAM

static func skies(track: int) -> Array: # what the host can choose from; the first one is there when nobody does
	return SKIES if roams(track) else SKIES.slice(1)

static func step(track: int, by: int) -> int: # the next one of the same kind
	var from := ROAM if roams(track) else 0
	return from + posmod(track - from + by, NAMES.size() - ROAM if roams(track) else ROAM)

static func map_of(track: int) -> String: # main.map_name that the track is on
	return MAPS[track]

# {line, gates: count with the finish, reach: m to each side of the line that a gate counts, grid: m from the line to the two
# columns of cars, start/finish: half width of the arches, lap: points of one lap (0 = not a loop), closed: walls across other
# streets, [place, direction, half width]}
static func route(main: Node, track: int, laps := 1) -> Dictionary:
	match track:
		0:
			return _laps(_ring(main, 2), laps, {gates = 7, reach = 10.0, grid = 3.0, start = 7.0, finish = 7.0})
		9:
			return _laps(_ring(main, 0), laps, {gates = 7, reach = 10.0, grid = 2.5, start = 6.2, finish = 6.2})
		6, 7, 8:
			var feet: Array = main.own.Data.FEET
			var top: int = main.own.Data.PASSES[track - 6]
			return {line = _north(main.own, maxi(feet[track - 6], top - NORTH_CLIMB), top), gates = 7, reach = 10.0, grid = 2.5, start = 6.2, finish = 6.2, lap = 0}
		4:
			return _laps(_circuit(main), laps, {gates = 4, reach = 10.0, grid = 3.0, start = 7.0, finish = 7.0})
		5:
			return {line = _pass(main.mountain), gates = 6, reach = 10.0, grid = 2.5, start = 6.2, finish = 6.2, lap = 0}
		1:
			return {line = _city(), gates = 9, reach = 30.0, grid = 1.8, start = 4.4, finish = 4.4, lap = 0, closed = _closed()} # the reach takes in both roads along the canal
		2:
			return {line = _peak(main.mountain), gates = 8, reach = 10.0, grid = 2.5, start = 6.2, finish = 5.0, lap = 0}
		3:
			return {line = _north(main.own, HIGHWAY.x, HIGHWAY.y), gates = 7, reach = 18.0, grid = 3.0, start = 9.6, finish = 9.6, lap = 0} # the reach takes in both directions
	return {}

# The grid and then `laps` times round: `ring` is one lap from the last row of the grid. Every lap has its own gates.
static func _laps(ring: PackedVector3Array, laps: int, t: Dictionary) -> Dictionary:
	var line := PackedVector3Array()
	for i in START + laps * ring.size() + 1:
		line.append(ring[i % ring.size()])
	t.line = line
	t.lap = ring.size()
	t.gates *= laps
	return t

static func _ring(main: Node, at: int) -> PackedVector3Array: # a whole closed road, start line at its sample `at`
	var ring := PackedVector3Array()
	var n: int = main._trk.size()
	for i in n:
		var k := posmod(i + at - START, n)
		ring.append(Vector3(main._trk[k].x, main._trk_y[k], main._trk[k].y))
	return ring

static func _circuit(main: Node) -> PackedVector3Array: # flat, start line at its first point
	var fine: PackedVector2Array = main._trk.duplicate()
	fine.append(fine[0])
	var pts := _even(fine)
	if pts[-1].distance_to(pts[0]) < STEP * 0.5:
		pts.remove_at(pts.size() - 1)
	var ring := PackedVector3Array()
	for i in pts.size():
		var p := pts[posmod(i - START, pts.size())]
		ring.append(Vector3(p.x, 0.0, p.y))
	return ring

# Up the paved road from the valley side to the top (the road's s runs down on the way up).
static func _pass(hill: Node) -> PackedVector3Array:
	var top: float = hill.Data.TOP * hill.STEP
	var fine := PackedVector2Array()
	var s := top + PASS_CLIMB + START * STEP
	while s > top:
		fine.append(_flat(hill.point(s, 0.0)))
		s -= 3.0
	return _on_hill(hill, fine)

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

# North from the start line at point `from` of the northern road to the finish at point `to`.
static func _north(road: Node, from: int, to: int) -> PackedVector3Array:
	var line := PackedVector3Array()
	for i in range(from - START * 2, to + 1, 2):
		line.append(road.on(i, 0.0))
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
	return _on_hill(hill, fine)

static func _on_hill(hill: Node, fine: PackedVector2Array) -> PackedVector3Array:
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
