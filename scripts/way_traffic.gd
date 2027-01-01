extends "res://scripts/city_traffic.gd"
# Traffic in ISLAMABAD and on the road from there to HUNZA, driving by the rules of the city traffic but without police, and with lights in ISLAMABAD only:
# on the motorway three lanes each way with fast cars on the inside and lorries on the outside, in the mountains slow traffic both ways.
# One node for all the places: it follows the player over the borders. The lanes of the town come from tools/town_lanes.py, those of
# the other places are laid along the middle of their road, on a thread as soon as regions.gd has built one. And one can hear it.

const TownData := preload("res://scripts/islamabad_data.gd")
const Pak := preload("res://scripts/pak.gd")
const Long := preload("res://scripts/long.gd")
const Sound := preload("res://scripts/sound.gd")
# many: vehicles around the player with TRAFFIC: HIGH, for GRAPHICS HIGH and LOW; far: m to where they come and go, and plain: from where on in plain view; without: kinds not seen there;
# apart: s of driving they keep between them, and patience: see city_traffic.gd
const HERE := {
	islamabad = {many = [40, 24], far = 340.0, plain = 280.0, without = ["truck"]},
	motorway = {many = [22, 15], far = 560.0, plain = 470.0, without = [], apart = 2.0, patience = 0.9},
	other = {many = [16, 11], far = 420.0, plain = 330.0, without = []},
}
const SOME := ["car", "truck", "sedan", "van", "bus", "pickup", "saloon", "fastback", "truck", "hybrid", "van", "car"] # again and again
const TOP := [34.0, 30.0, 26.0] # m/s on the lanes of the motorway, from the middle outwards...
const PASS := 17.0              # ...and in the mountains
const BUMPY := 8.0              # ...and over a bad road (bad_road.gd)
const TOLL := 5.0               # m/s through the toll plaza: nobody but the player has to stop there
const PLAZA := 8                # points of the road that this goes for, on both sides of its middle
const GRIP := 3.2               # m/s^2 a driver puts up with in a bend
const PIECE := [24, 99]         # points of the road in one lane without a joint, there and on the motorway
const SLIDE_EDGE := 2.0         # m beyond from/to that debris may reach
const SLIDE_STOP := 10.0        # m before debris edge where a blocked driver waits (room to pull out)
const SLIDE_PULL := 12.0        # m over which a blocked driver returns to his lane
const SLIDE_PASS := 8.5         # m/s while going round a slide
const SLIDE_TURN := 6.0         # s a blocked driver lets the free lane go first before taking his turn
const SLIDE_MANY := 4           # so many blocked drivers go one behind the other in a turn: one at a time left a long queue at a road that had opened
const SLIDE_LOOK := 105.0       # m from debris attached to lanes so drivers see approaching traffic and brake in time
const SLIDE_SEE := 400.0        # m: slides farther away do no per-frame work
const VOICES := 6               # so many of them are heard
const HEARD := 130.0            # m
const NOISE := { # engine: recording, its rpm, rpm to change up at, dB
	car = ["car4_0_on", 2560.0, 3200.0, -9.0],
	big = ["i6_1_on", 1419.0, 2000.0, -4.0],
}
const GEARS := [0.0, 5.0, 10.0, 17.0, 26.0, 60.0] # m/s where the next one is due

class Slide: # one landslide on a two-lane mountain road
	var nm := ""
	var idx := 0                # index in slides.list (for slides.shut(idx))
	var d_from := 0.0           # m along the road where debris starts (<= d_to)
	var d_to := 0.0
	var side := 0.0             # sign of `off` blocked (+1.0 or -1.0)
	var falls := false
	var closed := false         # starts with both lanes blocked until cleared
	var shut := false           # slides.shut(idx): true while nobody can pass
	var out := 5.7              # m a blocked driver shifts left into the free lane
	var pts := PackedVector2Array() # road centreline around the slide (for player checks)
	var arc := PackedFloat32Array()
	var box := Rect2()          # grown for approaching player
	var debris_box := Rect2()   # grown around debris for falling rocks
	var y_span := Vector2.ZERO
	var half_max := 4.8
	var land: Node3D            # own (pak.gd), set on the main thread in _take()
	var ways: Array[Way] = []
	var passing: Array[Driver] = []
	var gone := 0               # blocked drivers let through in this turn
	var blocked_wait: Driver
	var wait_s := 0.0
	var turn := false
	var free_in := 0
	var player_in := false
	var rocks := []             # cached [{at: Vector3 (world), r: float}]
	var rock_near := false

	func span() -> float:
		return (d_to - d_from) + SLIDE_EDGE * 2.0

	func bdir() -> int: # way whose lane is blocked (pak.gd _lane(): way 1 keeps off < 0, way -1 off > 0)
		return -1 if side > 0.0 else 1

	func enter_edge() -> float:
		return d_from - SLIDE_EDGE if bdir() > 0 else d_to + SLIDE_EDGE

	func exit_edge() -> float:
		return d_to + SLIDE_EDGE if bdir() > 0 else d_from - SLIDE_EDGE

	func free_stop() -> float: # room for a returning bus (9 m) and a 2 m gap
		return -(SLIDE_PULL + 11.0)

	func blocked_u(d: float) -> float:
		return (d - enter_edge()) * bdir()

	func free_u(d: float) -> float:
		return (d - exit_edge()) * -bdir()

	func cover(d: float, half := 0.0) -> bool: # no spawning inside the slide or stop zones
		var margin := SLIDE_EDGE + SLIDE_PULL + 18.0 + half
		return d > d_from - margin and d < d_to + margin

	func forget() -> void:
		land = null
		ways.clear()
		passing.clear()
		blocked_wait = null
		rocks.clear()

class Hog: # oncoming mountain driver who takes the middle until honked or last moment
	var shift := 0.0            # target left offset (negative m), 0 if staying in own lane
	var now := 0.0              # current lateral offset (negative m)
	var yield_ := false
	var panic := false          # no horn: brake while pulling back
	var blink := false
	var rate := 0.0
	var done := false

class Way extends Lane:
	var up := PackedFloat32Array() # height of each point
	var squares: Array[Vector2i] = [] # of the plan it passes
	var box := Rect2()
	var ends := false      # it stops, whoever is on it has to get over
	var head := false      # it begins at a border...
	var tail := false      # ...or ends at one, or where the road is closed
	var turn_back: Way     # there
	var across := false    # with lights at its end: which of the two streets it belongs to
	var pos := 0.0         # m along the whole road at s = 0
	var dir := 0           # +1 north, -1 south; 0 for town/turn_back lanes
	var mountain := false  # LONG DRIVE l22..l39 two-lane mountain road
	var slides: Array[Slide] = []

	func put(p: Vector2, y: float, at: float) -> void:
		box = box.expand(p) if pts else Rect2(p, Vector2.ZERO)
		pts.append(p)
		up.append(y)
		run.append(at)
		length = at

	func height(s: float) -> float:
		var i := clampi(run.bsearch(s), 1, pts.size() - 1)
		return lerpf(up[i - 1], up[i], (s - run[i - 1]) / (run[i] - run[i - 1]))

	func survey(at: Vector2) -> void: # at: where 0 lies in the plan
		for k in ceili(length / 12.0) + 1:
			var c := Vector2i(((point(minf(k * 12.0, length)) + at) / GRID).floor())
			if not c in squares:
				squares.append(c)

	func forget() -> void: # lanes hold each other
		for a: Array in [next, beside, foes, oncoming, cars, slides]:
			a.clear()
		from = null
		turn_back = null

class Voice:
	var v: Driver
	var engine: AudioStreamPlayer3D
	var tyres: AudioStreamPlayer3D
	var loud := 0.0
	var gear := 1

var _sets := {}      # place -> its lanes
var _slides: Array[Slide] = [] # landslides of built places
var _hogs := {}      # oncoming mountain Driver -> Hog
var _hog_rest := 0.0 # s until another one may take the middle
var _yields := {}    # slow Driver -> [s left keeping right, current m right]
var _has_hog_road := false
var _squares := {}   # square of the plan -> all lanes through it
var _where := {}     # the player or a wreck -> [lane, m along it, m from its middle to the nearest side of it, speed that way] of the lanes near it
var _task := -1      # laying lanes for...
var _next := ""
var _fresh: Array[Way] = []
var _voices: Array[Voice] = []
var _audible: Array = []
var _seen_at := Vector3.INF

func _ready() -> void:
	_main = get_parent()
	_car = _main.car
	prepare()
	_car.collision_layer |= 4
	_car.collision_mask |= LAYER
	add_to_group(&"headlights")

func prepare() -> void:
	_add_horns()
	_take(_main.map_name, _lay.callv(_road_of(_main.map_name)))
	var count := {}
	for i in _hired(HERE.islamabad): # the most there are
		vehicles.append(_hire(SOME[i % SOME.size()], count))
	_equip(count)
	for i in VOICES:
		var a := Voice.new()
		a.engine = _speaker(14.0)
		a.tyres = _speaker(10.0)
		a.tyres.stream = Sound.loop("tyre_roll")
		_voices.append(a)

func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
	for l in lanes + _fresh:
		(l as Way).forget()
	for sl in _slides:
		sl.forget()
	_slides.clear()
	_hogs.clear()
	_yields.clear()

func _covers(_p: Vector2) -> bool:
	return true

# ---------------- Lanes ----------------
func _road_of(nm: String) -> Array: # what _lay() has to know
	var b: Variant = _main.regions.built[nm]
	if nm == "islamabad":
		return [nm, null, null, null, 0, -1, Vector2.ZERO, [], {}]
	var road: Node = b.own
	var snode: Node = road.get("slides")
	var raw: Variant = snode.get("list") if snode else null
	var list: Array = raw.duplicate() if raw is Array else []
	return [nm, b._trk, b._trk_y, road.half, road.half.size() - (13 if road._closed else 1), road._d.get("toll", -1), _flat(road.origin), list, road.bad.spot if road.get("bad") else {}] # in front of the block at the very end

static func _lay(nm: String, line: Variant, up: Variant, half: Variant, to: int, toll: int, at: Vector2, slide_list: Array, bad: Dictionary) -> Array[Way]: # also on a thread
	var out := _town() if nm == "islamabad" else _strip(nm, line, up, half, to, _motor(nm), toll, slide_list, bad)
	for l in out:
		l.survey(at)
	return out

static func _town() -> Array[Way]: # see the end of tools/town_lanes.py
	var out: Array[Way] = []
	var part: Array = TownData.PARTS.LANES
	var f := FileAccess.open("res://assets/islamabad_map.bin", FileAccess.READ)
	f.seek(part[0] * 4)
	var r := f.get_buffer(part[1] * 4).to_float32_array()
	for i in int(r[0]):
		out.append(Way.new())
	var at := 1
	for l in out:
		l.fast = r[at]
		l.kind = "" if r[at + 1] else "A"
		l.narrow = r[at + 2] > 0.0
		l.turn = int(r[at + 3])
		if r[at + 4] >= 0.0:
			l.from = out[int(r[at + 4])]
		l.tail = r[at + 5] > 0.0
		l.head = r[at + 6] > 0.0
		l.ends = r[at + 7] > 0.0
		at += 8
		for some: Array[Lane] in [l.next, l.beside, l.foes, l.oncoming]:
			for k in int(r[at]):
				some.append(out[int(r[at + 1 + k])])
			at += int(r[at]) + 1
		for k in int(r[at]):
			var q := at + 1 + 4 * k
			l.put(Vector2(r[q], r[q + 2]), r[q + 1], r[q + 3])
		at += 4 * int(r[at]) + 1
	for w in out:
		while w.from and w.turn != AHEAD and w.apart < w.length and absf(w.from.heading().cross(w.point(w.apart) - w.pts[0])) < 2.2:
			w.apart += 0.5
	part = TownData.PARTS.LIGHTS # see signals() in tools/town_lanes.py
	f.seek(part[0] * 4)
	r = f.get_buffer(part[1] * 4).to_float32_array()
	at = 0
	while at < r.size():
		for k in int(r[at + 10]):
			var l := out[int(r[at + 11 + k])]
			l.lit = true
			l.at = Vector2i(int(r[at]), 0)
			l.across = r[at + 1] > 0.0
		at += 11 + int(r[at + 10])
	return out

static func _motor(nm: String) -> bool:
	return Pak.NUMBER.get(nm) == "M-1" or Long.Real.PLACES.has(nm) and Long.Real.PLACES[nm].motor

static func _aside(k: int, half: float) -> float: # m from the middle of the road to that of its k-th lane; tools/make_islamabad.py knows it too
	if half > 14.7: # to the booths: LANES in motorway.gd
		return remap(minf(half, 27.0), 14.7, 27.0, [3.15, 6.85, 10.6][k], [3.0, 8.0, 13.0][k])
	if k == 0:
		return half * 0.5 if half < 6.0 else remap(half, 6.0, 9.0, 3.0, 2.25) if half < 9.0 else remap(half, 9.0, 14.7, 2.25, 3.15)
	return remap(half, 9.0, 14.7, 6.75, 6.85) if k == 1 else 10.6

static func _strip(nm: String, line: PackedVector2Array, up: PackedFloat32Array, half: PackedFloat32Array, to: int, motor: bool, toll: int, slide_list: Array, bad: Dictionary) -> Array[Way]:
	var out: Array[Way] = []
	var last := line.size() - 1
	var built_slides: Array[Slide] = []
	var arc := PackedFloat32Array()
	if not slide_list.is_empty():
		arc.resize(line.size())
		for i in range(1, line.size()):
			arc[i] = arc[i - 1] + line[i].distance_to(line[i - 1])
		for idx in slide_list.size():
			var raw: Dictionary = slide_list[idx]
			var sl := Slide.new()
			sl.nm = nm
			sl.idx = idx
			var i0 := mini(clampi(int(raw.from), 0, last), clampi(int(raw.to), 0, last))
			var i1 := maxi(clampi(int(raw.from), 0, last), clampi(int(raw.to), 0, last))
			sl.d_from = arc[i0]
			sl.d_to = arc[i1]
			sl.side = float(raw.side)
			sl.falls = bool(raw.falls)
			sl.closed = bool(raw.get("closed", false))
			sl.shut = sl.closed
			var w_max := 0.0
			var y_min := INF
			var y_max := -INF
			for i in range(i0, i1 + 1):
				w_max = maxf(w_max, half[i])
				y_min = minf(y_min, up[i])
				y_max = maxf(y_max, up[i])
			sl.half_max = w_max
			sl.y_span = Vector2(y_min, y_max)
			sl.out = _aside(0, w_max) + clampf(w_max - 1.5, 2.4, 3.4) # hugs outer asphalt edge so buses clear debris
			var p0 := maxi(i0 - 40, 0)
			var p1 := mini(i1 + 40, last)
			var first_d := true
			for i in range(p0, p1 + 1):
				sl.pts.append(line[i])
				sl.arc.append(arc[i])
				sl.box = sl.box.expand(line[i]) if i > p0 else Rect2(line[i], Vector2.ZERO)
				if i >= i0 and i <= i1:
					sl.debris_box = Rect2(line[i], Vector2.ZERO) if first_d else sl.debris_box.expand(line[i])
					first_d = false
			sl.box = sl.box.grow(110.0)
			sl.debris_box = sl.debris_box.grow(24.0)
			built_slides.append(sl)
	for way: int in [1, -1]:
		var before: Array[Way] = []
		var chain: Array[Way] = []
		var a := 0 if way == 1 else to
		while (to - a if way == 1 else a) > 0:
			var b := clampi(a + way * PIECE[int(motor)], 0, to)
			var pay := false
			if toll > 0:
				for c: int in [toll - PLAZA, toll + PLAZA]:
					if signi(c - a) == way and signi(b - c) == way:
						b = c
				pay = absi((a + b) / 2 - toll) < PLAZA
			var fast := INF
			var wide := INF
			for i in range(a, b + way, way):
				wide = minf(wide, half[i])
				var p := line[i] - line[maxi(i - 4, 0)]
				var q := line[mini(i + 4, last)] - line[i]
				if p and q:
					fast = minf(fast, sqrt(GRIP * (p.length() + q.length()) * 0.5 / maxf(absf(p.angle_to(q)), 1e-4)))
			if bad and maxi(a, b) > bad.from and mini(a, b) < bad.to:
				fast = minf(fast, BUMPY)
			var row: Array[Way] = []
			for k in (3 if wide > 14.4 else 2) if motor else 1:
				var l := Way.new()
				l.narrow = k == 0 and motor
				l.fast = maxf(minf(TOP[k] if motor else PASS, fast), 5.0)
				if pay:
					l.fast = TOLL
				l.head = a == (0 if way == 1 else to)
				l.tail = b == (to if way == 1 else 0)
				row.append(l)
			var run := 0.0
			for i in range(a, b + way, way):
				if i != a:
					run += line[i].distance_to(line[i - way])
				if motor and i % 3 and i != a and i != b:
					continue # it hardly bends
				var t := (line[mini(i + 1, last)] - line[maxi(i - 1, 0)]).normalized() * way
				for k in row.size():
					row[k].put(line[i] + Vector2(-t.y, t.x) * _aside(k, half[i]), up[i], run)
			var hog_road := not motor and Long.Real.PLACES.has(nm) and nm >= "l22"
			for k in row.size():
				row[k].dir = way
				row[k].mountain = hog_road
			if not built_slides.is_empty():
				var w_lo := minf(arc[a], arc[b])
				var w_hi := maxf(arc[a], arc[b])
				for k in row.size():
					row[k].pos = arc[a]
					for sl in built_slides:
						if w_hi >= sl.d_from - SLIDE_LOOK and w_lo <= sl.d_to + SLIDE_LOOK:
							row[k].slides.append(sl)
							sl.ways.append(row[k])
			for k in row.size():
				if k > 0 and not pay: # there are booths between them
					row[k].beside.append(row[k - 1])
					row[k - 1].beside.append(row[k])
				if k < before.size():
					before[k].next.append(row[k])
			for k in range(row.size(), before.size()): # one lane less from here on
				before[k].ends = true
				before[k].next.append(row[-1])
			before = row
			chain.append_array(row)
			a = b
		for i in range(chain.size() - 1, -1, -1): # slow enough at the end for the bend that follows
			for o in chain[i].next:
				chain[i].fast = minf(chain[i].fast, sqrt(o.fast * o.fast + 5.0 * chain[i].length))
		out.append_array(chain)
	return out

func _to_red(l: Lane) -> float:
	return _signals.to_red(l.at, (l as Way).across)

func _take(nm: String, some: Array[Way]) -> void:
	if nm == "islamabad": # the only place with lights
		_signals = _main.regions.built[nm].own._look.signals
	_sets[nm] = some
	_plan_at = _flat(_main.own.origin)
	var own: Node3D = _main.regions.built[nm].own
	_move_lanes(some, _flat(own.origin) - _plan_at)
	for l in some:
		if l.mountain:
			_has_hog_road = true
		for sl in l.slides:
			if sl.land == null:
				sl.land = own
				_slides.append(sl)
	_join()

static func _move_lanes(some: Array, by: Vector2) -> void:
	if by:
		var moved := {}
		for l: Way in some:
			l.pts = Transform2D(0.0, by) * l.pts
			l.box.position += by
			for sl: Slide in l.slides:
				if not moved.has(sl):
					moved[sl] = true
					sl.pts = Transform2D(0.0, by) * sl.pts
					sl.box.position += by
					sl.debris_box.position += by

func carry(by: Vector3) -> void: # regions.gd: the player is in a place that counts from somewhere else
	_plan_at -= _flat(by)
	_move_lanes(lanes, _flat(by))
	for v in vehicles:
		_main.regions.jump(v.body, by, v.body.linear_velocity)
	if _prev_p != Vector3.INF: # nobody was put anywhere
		_prev_p += by
	_seen_at = Vector3.INF

func _drop(nm: String) -> void:
	for l: Way in _sets[nm]:
		for v in l.cars.duplicate():
			_leave(v)
		l.forget()
	for i in range(_slides.size() - 1, -1, -1):
		if _slides[i].nm == nm:
			_slides[i].forget()
			_slides.remove_at(i)
	_sets.erase(nm)
	_join()
	_has_hog_road = lanes.any(func(l: Way) -> bool: return l.mountain)

# The lanes of all places as one net. At a border they go on in the next place, or turn round if that is not there yet.
# shortcut: they do so where the bar is, seen only by who waits in front of it; stop them there if somebody minds
func _join() -> void:
	lanes.clear()
	_near.clear()
	_squares.clear()
	for some: Array in _sets.values():
		lanes.append_array(some)
	for l: Way in lanes:
		for c in l.squares:
			for e: Array in [[_squares, true], [_near, l.length > 50.0]]:
				if e[1]:
					if not e[0].has(c):
						e[0][c] = [] as Array[Lane]
					e[0][c].append(l)
	var heads := lanes.filter(func(l: Way) -> bool: return l.head)
	var tails := lanes.filter(func(l: Way) -> bool: return l.tail)
	for t: Way in tails:
		var back: Way = null
		t.next.clear()
		t.ends = false
		for h: Way in heads:
			var far := h.pts[0].distance_to(t.pts[-1])
			var same := (h.pts[1] - h.pts[0]).normalized().dot(t.heading())
			if far < 1.5 and same > 0.9:
				t.next.append(h)
			elif far < 7.5 and same < -0.9 and (back == null or far < back.pts[0].distance_to(t.pts[-1])):
				back = h
		if t.next.is_empty() and back:
			if t.turn_back == null:
				t.turn_back = _loop(t, back)
			t.next.append(t.turn_back)
		if t.turn_back:
			lanes.append(t.turn_back)
	for t: Way in tails:
		if t.next.is_empty():
			t.ends = true
			t.next.append_array(t.beside[0].next)

func _loop(from: Way, to: Way) -> Way: # out to the edge and round
	var l := Way.new()
	var d := from.heading()
	var r := Vector2(-d.y, d.x)
	var mid := (from.pts[-1] + to.pts[0]) * 0.5
	var near := from.pts[-1].distance_to(to.pts[0]) * 0.5
	var wide := 3.8
	var run := 0.0
	for k in 21:
		var q := Vector2(lerpf(near, wide, smoothstep(0.0, 6.0, k)), k * 1.3) if k < 7 else \
				Vector2(-lerpf(near, wide, smoothstep(0.0, 6.0, 20 - k)), (20 - k) * 1.3) if k > 13 else Vector2(0, 7.8) + Vector2.from_angle((k - 6) * PI / 8.0) * wide
		var p := mid + r * q.x + d * q.y
		if k:
			run += p.distance_to(l.pts[-1])
		l.put(p, from.up[-1], run)
	l.fast = 3.5
	l.next.append(to)
	return l

func _at(l: Lane, s: float, side := 0.0) -> Vector3:
	var q := l.point(s, side)
	return Vector3(q.x, (l as Way).height(s), q.y)

# ---------------- Driving ----------------
func _leave(v: Driver) -> void:
	_hogs.erase(v)
	_yields.erase(v)
	if _slides and v.lane is Way:
		for sl: Slide in (v.lane as Way).slides:
			sl.passing.erase(v)
			if sl.blocked_wait == v:
				sl.blocked_wait = null
	super(v)

func _physics_process(delta: float) -> void:
	if _tick % 3 == 0:
		_where.clear()
		for b: RigidBody3D in [_car] + _loose.map(func(o: Driver) -> RigidBody3D: return o.body):
			_where[b] = _lanes_of(b)
	if _slides:
		_update_slides(delta)
	var honking: bool = _main.horn_on() if _has_hog_road or _hogs or _yields or not _motor(_main.map_name) else false
	if _has_hog_road or _hogs:
		_update_hogs(delta, honking)
	if honking or _yields:
		_update_yields(delta, honking)
	super(delta)
	_hear(delta)

func _update_hogs(delta: float, honking: bool) -> void:
	var p := _car.global_position
	var pf := _car.global_basis.z
	for v: Driver in _hogs.keys():
		var h: Hog = _hogs[v]
		if v.lane == null or v.hit:
			_hogs.erase(v)
			continue
		var to_v := v.body.global_position - p
		var dist := to_v.length()
		if dist > 190.0 or absf(to_v.y) > 20.0:
			_hogs.erase(v)
			continue
		if h.shift == 0.0:
			continue
		var w := v.lane as Way
		if not h.yield_:
			if to_v.dot(pf) < 0.0 or v.body.global_basis.z.dot(pf) > -0.4:
				h.yield_ = true
				h.blink = true
				h.rate = maxf(absf(h.now) / 1.0, 1.2)
			elif w == null or not w.mountain or not w.slides.is_empty() or w.fast < 12.5:
				h.yield_ = true
				h.blink = true
				h.rate = maxf(absf(h.now) / 1.0, 1.2)
			elif honking and dist <= 90.0:
				h.yield_ = true
				h.blink = true
				h.panic = false
				h.rate = maxf(absf(h.now) / 1.1, 1.2) # fully back within 1.5 s
			else:
				var closing := maxf((_car.linear_velocity - v.body.linear_velocity).dot(to_v / maxf(dist, 0.01)), 0.0)
				if dist < 38.0 or (closing > 5.0 and dist / closing < 2.2):
					h.yield_ = true
					h.blink = true
					h.panic = true
					h.rate = maxf(absf(h.now) / 0.85, 2.2)
				else:
					h.now = move_toward(h.now, h.shift, 1.4 * delta)
		if h.yield_:
			h.now = move_toward(h.now, 0.0, h.rate * delta)
			if h.now == 0.0:
				h.blink = false
				h.done = true
				if to_v.dot(pf) < 0.0 or dist < 12.0:
					h.panic = false
	_hog_rest = maxf(_hog_rest - delta, 0.0)
	if _has_hog_road:
		for v in vehicles:
			if v.hit or v.lane == null or v.speed < 2.0 or _hogs.has(v):
				continue
			var w := v.lane as Way
			if not w or not w.mountain or not w.slides.is_empty() or w.fast < 12.5:
				continue
			var to_v := v.body.global_position - p
			var dist := to_v.length()
			if dist > 140.0 or dist < 40.0 or absf(to_v.y) > 12.0:
				continue
			if to_v.dot(pf) > 0.0 and v.body.global_basis.z.dot(pf) < -0.5 and to_v.dot(v.body.global_basis.z) < 0.0:
				var h := Hog.new()
				if _hog_rest == 0.0 and _rng.randf() < 0.2:
					_hog_rest = _rng.randf_range(120.0, 300.0)
					h.shift = -_rng.randf_range(1.3, 1.6)
				_hogs[v] = h

func _update_yields(delta: float, honking: bool) -> void:
	if honking:
		var p := _car.global_position
		var pf := _car.global_basis.z
		var my_spd := _car.linear_velocity.length()
		for v in vehicles:
			if v.hit or v.lane == null:
				continue
			var w := v.lane as Way
			if not w or w.dir == 0 or not w.beside.is_empty() or not w.slides.is_empty():
				continue
			var d := v.body.global_position - p
			if d.length_squared() > 65.0 * 65.0 or absf(d.y) > 6.0:
				continue
			if d.dot(pf) > 2.0 and v.body.global_basis.z.dot(pf) > 0.6 and (v.speed < 15.0 or v.speed < my_spd + 2.0):
				var y: Array = _yields.get(v, [0.0, 0.0])
				y[0] = 5.0
				_yields[v] = y
	for v: Driver in _yields.keys():
		var y: Array = _yields[v]
		var w := v.lane as Way
		if v.lane == null or v.hit or w == null or not w.slides.is_empty():
			_yields.erase(v)
			continue
		y[0] = maxf(float(y[0]) - delta, 0.0)
		var target := minf(1.3, maxf(2.2 - v.wide * 0.5, 0.0)) if float(y[0]) > 0.0 else 0.0
		y[1] = move_toward(float(y[1]), target, 1.2 * delta)
		if float(y[0]) <= 0.0 and float(y[1]) == 0.0:
			_yields.erase(v)

func _update_slides(delta: float) -> void:
	var p := _flat(_car.global_position)
	for sl in _slides:
		var near := sl.box.grow(SLIDE_SEE).has_point(p)
		if not near and sl.passing.is_empty() and sl.blocked_wait == null:
			continue
		if sl.shut and sl.land and is_instance_valid(sl.land) and near:
			var snode: Node = sl.land.get("slides")
			if snode:
				sl.shut = snode.shut(sl.idx)
		var had := not sl.passing.is_empty()
		for i in range(sl.passing.size() - 1, -1, -1):
			var v := sl.passing[i]
			if v.lane == null or v.hit or not (v.lane in sl.ways) or sl.blocked_u((v.lane as Way).pos + (v.lane as Way).dir * v.s) > sl.span() + v.half + SLIDE_PULL:
				sl.passing.remove_at(i)
		if had and sl.passing.is_empty():
			sl.turn = false
			sl.wait_s = 0.0
		sl.free_in = 0
		sl.blocked_wait = null
		var best_u := -INF
		for w in sl.ways:
			for v in w.cars:
				if v.hit or v.lane != w:
					continue
				var d := w.pos + w.dir * v.s
				if w.dir == sl.bdir():
					var u := sl.blocked_u(d)
					var u_stop := -SLIDE_STOP - v.half
					if u <= u_stop + 3.0 and u > best_u and not (v in sl.passing):
						best_u = u
						sl.blocked_wait = v
				else:
					var uf := sl.free_u(d)
					var dist := sl.free_stop() - (uf + v.half)
					if uf - v.half < sl.span() + SLIDE_STOP:
						if dist < -1.0:
							sl.free_in += 1
						elif sl.turn or not sl.passing.is_empty():
							if not _can_stop(v, dist):
								sl.free_in += 1
						elif dist < minf(maxf(v.speed * 5.0 + 15.0, 28.0), 95.0):
							sl.free_in += 1
		if sl.shut:
			sl.wait_s = 0.0
			sl.turn = false
		elif sl.blocked_wait and sl.passing.is_empty():
			var w := sl.blocked_wait.lane as Way
			var u := sl.blocked_u(w.pos + w.dir * sl.blocked_wait.s)
			var u_stop := -SLIDE_STOP - sl.blocked_wait.half
			if u >= u_stop - 16.0 and sl.blocked_wait.speed < 2.5:
				sl.wait_s += delta
				if sl.wait_s >= SLIDE_TURN:
					sl.turn = true
			elif u < u_stop - 25.0:
				sl.wait_s = 0.0
				sl.turn = false
		elif sl.passing.is_empty():
			sl.wait_s = 0.0
			sl.turn = false
		sl.player_in = _player_in_slide(sl) if near else false
		sl.rocks.clear()
		sl.rock_near = false
		if sl.falls and sl.land and is_instance_valid(sl.land) and near:
			var snode: Node = sl.land.get("slides")
			if snode:
				var shift := sl.land.global_position
				for r: Dictionary in snode.rocks():
					var at: Vector3 = shift + r.at
					if sl.debris_box.has_point(_flat(at)):
						sl.rocks.append({at = at, r = float(r.r)})
						if at.y > sl.y_span.x - 3.0 and at.y < sl.y_span.y + 45.0:
							sl.rock_near = true

func _player_in_slide(sl: Slide) -> bool:
	var p3 := _car.global_position
	var q := _flat(p3)
	if not sl.box.has_point(q) or p3.y < sl.y_span.x - 10.0 or p3.y > sl.y_span.y + 12.0:
		return false
	var pts := sl.pts
	var least := INF
	var best_i := 0
	var best_t := 0.0
	for i in pts.size() - 1:
		var seg := pts[i + 1] - pts[i]
		var l2 := seg.length_squared()
		var t := clampf((q - pts[i]).dot(seg) / l2, 0.0, 1.0) if l2 > 0.0 else 0.0
		var d2 := q.distance_squared_to(pts[i] + seg * t)
		if d2 < least:
			least = d2
			best_i = i
			best_t = t
	if least > (sl.half_max + 1.0) * (sl.half_max + 1.0): # behind the rail
		return false
	var d_car := lerpf(sl.arc[best_i], sl.arc[best_i + 1], best_t)
	var dir_n := (pts[best_i + 1] - pts[best_i]).normalized()
	var off_car := (q - pts[best_i]).dot(Vector2(dir_n.y, -dir_n.x)) # matches islamabad.gd _left()
	var v_along := _flat(_car.linear_velocity).dot(dir_n) * sl.bdir()
	var u_car := sl.blocked_u(d_car)
	var end_u := sl.span() + SLIDE_PULL + 12.0
	var on_free := off_car * sl.side < 1.2
	if u_car > -SLIDE_STOP - 1.0 and u_car < end_u:
		if u_car > -2.0 or on_free or v_along > 3.0:
			return true
	if u_car >= end_u and v_along < -2.0 and u_car - end_u < minf(maxf(-v_along * 5.0 + 18.0, 30.0), 105.0):
		return true
	if u_car <= -SLIDE_STOP - 1.0 and v_along > 4.0 and on_free and (-SLIDE_STOP - 1.0) - u_car < minf(v_along * 4.0 + 15.0, 75.0):
		return true
	return false

static func _slide_side(v: Driver, sl: Slide, d: float) -> float:
	var u := sl.blocked_u(d)
	var span := sl.span()
	var pull0 := -SLIDE_STOP - v.half
	var pull1 := -v.half
	var back0 := span + v.half
	var back1 := span + v.half + SLIDE_PULL
	if u <= pull0 or u >= back1:
		return 0.0
	if u < pull1:
		return -sl.out * smoothstep(pull0, pull1, u)
	if u > back0:
		return -sl.out * (1.0 - smoothstep(back0, back1, u))
	return -sl.out

func _spot(v: Driver, ahead: float) -> Vector3:
	var w := v.lane as Way
	if w and (w.slides or _hogs.has(v) or _yields.has(v)) and (v.over == 0.0 or (v.side == 0.0 and v.lean == 0.0)):
		var side := 0.0
		if w.slides:
			var d := w.pos + w.dir * (v.s + ahead)
			for sl: Slide in w.slides:
				if w.dir == sl.bdir():
					side = minf(side, _slide_side(v, sl, d))
		var h: Hog = _hogs.get(v)
		if h:
			side += h.now
		var y: Variant = _yields.get(v)
		if y != null:
			side += float(y[1])
		var s := v.s + ahead
		var l := v.lane
		if s > l.length:
			s -= l.length
			l = v.then
		elif s < 0.0 and v.was:
			l = v.was
			s += l.length
		return _at(l, s, side)
	return super(v, ahead)

func _blinks(v: Driver) -> float:
	var own := super(v)
	if own != 0.0 or v.lane == null:
		return own
	var h: Hog = _hogs.get(v)
	if h and h.blink:
		return 4.0
	var w := v.lane as Way
	if w and w.slides:
		var d := w.pos + w.dir * v.s
		for sl: Slide in w.slides:
			if w.dir != sl.bdir():
				continue
			var u := sl.blocked_u(d)
			var span := sl.span()
			if not sl.shut and u >= -SLIDE_STOP - v.half - 6.0 and u < -v.half and (v in sl.passing or v == sl.blocked_wait):
				return 2.0
			if u > span + v.half and u < span + v.half + SLIDE_PULL:
				return 4.0
	return 0.0

func _lanes_of(b: RigidBody3D) -> Array:
	var out := []
	var q := _flat(b.global_position)
	var half := _half_of(b)
	var reach := half.y + 1.6
	var near := {}
	for d: Vector2 in [Vector2.ZERO, Vector2(reach, reach), Vector2(-reach, reach), Vector2(reach, -reach), Vector2(-reach, -reach)]:
		for l: Way in _squares.get(Vector2i(((q + d + _plan_at) / GRID).floor()), []):
			near[l] = true
	for l: Way in near:
		if l.box.grow(reach).has_point(q):
			var s := l.find(q)
			var away := q.distance_to(l.point(s))
			if away < reach and absf(l.height(s) - b.global_position.y) < 2.5:
				var along := (l.point(s + 0.1) - l.point(s - 0.1)).normalized()
				var turned := absf(_flat(b.global_basis.z).dot(along)) # 1: along the lane, 0: across it
				out.append([l, s, away - lerpf(half.y, half.x, turned), _flat(b.linear_velocity).dot(along)])
	return out

func _want(v: Driver) -> float:
	var l := v.lane as Way
	if v.over == 0.0 and (l.ends or v.spec.big and l.narrow):
		for o in l.beside:
			if not (v.spec.big and o.narrow) and _free(o, v.s, v) and _over_to(v, o):
				return v.speed
	elif v.over == 0.0 and l.beside and v.way == null and l.length - v.s > 25.0 + _swing(v) and _tick > v.restless: # now and then just so
		var o: Lane = l.beside[v.restless % l.beside.size()]
		var ahead := _behind(o, v.s, v)
		if not (v.spec.big and o.fast > l.fast) and _free(o, v.s, v) and (ahead == null or ahead.s - v.s > 70.0) and _over_to(v, o):
			v.restless = _tick + _rng.randi_range(600, 2400)
			return v.speed
	var want := super(v)
	var h: Hog = _hogs.get(v)
	if h and h.panic and not h.done:
		want = minf(want, 6.0)
	if l.ends:
		want = minf(want, sqrt(2.0 * BRAKE * maxf(l.length - v.s - v.half - 2.0, 0.0)))
	return _slide_want(v, l, want) if l.slides else want

static func _can_stop(v: Driver, dist: float) -> bool: # at a line; half a metre over it still counts, or who rolls up to it drives on
	return v.speed < 0.5 or dist > v.speed * v.speed / (2.0 * PANIC) - 0.5

func _slide_want(v: Driver, l: Way, want: float) -> float:
	var d := l.pos + l.dir * v.s
	for sl: Slide in l.slides:
		var span := sl.span()
		if l.dir == sl.bdir():
			var u := sl.blocked_u(d)
			var u_stop := -SLIDE_STOP - v.half
			var u_done := span + v.half + SLIDE_PULL
			if u > u_done:
				continue
			if v in sl.passing:
				if u < u_done - 4.0:
					want = minf(want, SLIDE_PASS)
				if sl.rocks:
					want = minf(want, _dodge_rocks(v, sl))
				continue
			var gap := u_stop - u
			if gap > 45.0:
				continue
			if not sl.shut and (sl.passing.is_empty() or sl.gone < SLIDE_MANY) and sl.free_in == 0 and not sl.player_in and not sl.rock_near and gap <= 6.0 and gap >= -3.0 and v.speed < 5.0 and sl.blocked_wait == v:
				sl.gone = 1 if sl.passing.is_empty() else sl.gone + 1
				sl.passing.append(v)
				want = minf(want, SLIDE_PASS)
			else:
				want = minf(want, sqrt(2.0 * BRAKE * maxf(gap, 0.0))) if gap > 0.0 else 0.0
		else:
			var uf := sl.free_u(d)
			var stop_at := sl.free_stop()
			if uf + v.half <= stop_at + 1.0 and (sl.shut or not sl.passing.is_empty() or sl.turn):
				var dist := stop_at - (uf + v.half)
				if _can_stop(v, dist):
					want = minf(want, sqrt(2.0 * BRAKE * maxf(dist, 0.0))) if dist > 0.0 else 0.0
	return want if want > 0.3 else 0.0

func _dodge_rocks(v: Driver, sl: Slide) -> float:
	var want := INF
	var z := v.body.global_basis.z
	var x := v.body.global_basis.x
	for r: Dictionary in sl.rocks:
		var d: Vector3 = r.at - v.body.global_position
		if absf(d.y) > 25.0 or d.length_squared() > v.sight * v.sight:
			continue
		var ahead := d.dot(z)
		var rad: float = r.r
		if ahead > v.half + rad + 1.0 and absf(d.dot(x)) < v.wide * 0.5 + rad + 1.8:
			want = minf(want, _follow(v, ahead - v.half - rad - 2.0, 0.0, 1.5))
	return want

# The city looks straight ahead; here somebody may stand round a bend, or beside it, and it takes longer to stop.
func _dodge(v: Driver, b: RigidBody3D, left: float) -> float:
	var want := super(v, b, left) if v.over > 0.0 else INF
	for e: Array in _where.get(b, []):
		if e[2] > v.wide * 0.5 + 0.3:
			continue
		var gap: float = e[1] - v.s if e[0] == v.lane else left + e[1] if e[0] == v.then else left + v.then.length + e[1] if e[0] in v.then.next else -1.0
		if gap > 0.0:
			want = minf(want, _follow(v, gap - v.half - _half_of(b).y, maxf(e[3], 0.0), 5.0))
	return want

# ---------------- Coming and going ----------------
func _here_now() -> Dictionary:
	return HERE.motorway if _motor(_main.map_name) else HERE.get(_main.map_name, HERE.other)

func _hired(here: Dictionary) -> int: # a kind that is not seen there is two in twelve of them
	return ceili(here.many[0 if Kit.Gfx.high() else 1] * _share) * SOME.size() / (SOME.size() - 2 * here.without.size())

func _enter(v: Driver, p: Vector2, near: float, looking: bool) -> void:
	var here := _here_now()
	if v.kind in here.without or vehicles.find(v) >= _hired(here):
		v.hit = false # it does not drive here
		v.body.gravity_scale = 0.0
		v.body.position = Vector3(0, -2, 0)
		v.body.linear_velocity = Vector3.ZERO
		return
	v.headway = here.get("apart", HEADWAY)
	v.restless = _tick + _rng.randi_range(0, 1800)
	super(v, p, near, looking)

func _free(l: Lane, s: float, v: Driver) -> bool: # and nobody pulls in right in front of a fast one
	var w := l as Way
	if w and w.slides:
		var d := w.pos + w.dir * s
		for sl: Slide in w.slides:
			if sl.cover(d, v.half):
				return false
	return super(l, s, v) and l.cars.all(func(o: Driver) -> bool: return absf(o.s - s) > v.headway * v.speed * 0.6)

func _sunk(v: Driver) -> bool: # down the mountain
	return v.hit and v.body.position.y < _car.global_position.y - 80.0

func _look_round(p: Vector2) -> void: # four times a second
	super(p)
	var here := _here_now()
	_far = here.far
	_pops = here.plain
	_patience = here.get("patience", 0.7)
	if _seen_at.distance_to(_car.global_position) > 100.0:
		_seen_at = _car.global_position
		for n in get_children():
			if n is MultiMeshInstance3D:
				n.custom_aabb = AABB(_seen_at - Vector3.ONE * 700.0, Vector3.ONE * 1400.0)
	var built: Dictionary = _main.regions.built
	for nm: String in _sets.keys():
		if not built.has(nm):
			_drop(nm)
	if _task >= 0:
		if WorkerThreadPool.is_task_completed(_task):
			WorkerThreadPool.wait_for_task_completion(_task)
			_task = -1
			if built.has(_next):
				_take(_next, _fresh)
			_fresh = []
	else:
		for nm: String in built:
			if not _sets.has(nm):
				_next = nm
				var road := _road_of(nm)
				_task = WorkerThreadPool.add_task(func() -> void: _fresh = _lay.callv(road))
				return

# ---------------- Sound ----------------
func _speaker(size: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.bus = &"WORLD"
	p.unit_size = size
	p.max_db = -8.0 # right beside the ear it is a little louder than the own engine, and several together do not clip
	p.max_distance = HEARD * 1.5
	add_child(p)
	return p

func _hear(delta: float) -> void: # the nearest ones: engine, and tyres on the road
	var me := _car.global_position
	if _tick % 10 == 0:
		_audible = vehicles.filter(func(v: Driver) -> bool: return v.lane != null and v.body.position.distance_squared_to(me) < HEARD * HEARD)
		_audible.sort_custom(func(a: Driver, b: Driver) -> bool: return a.body.position.distance_squared_to(me) < b.body.position.distance_squared_to(me))
		_audible.resize(mini(_audible.size(), VOICES))
	for a in _voices:
		if a.v == null:
			for v: Driver in _audible:
				if _voices.all(func(o: Voice) -> bool: return o.v != v):
					a.v = v
					a.engine.stream = Sound.loop(_noise(v)[0])
					a.engine.play(_rng.randf() * 2.0)
					a.tyres.play(_rng.randf() * 1.5)
					a.gear = 1
					break
			if a.v == null:
				continue
		a.loud = move_toward(a.loud, float(a.v in _audible and a.v.lane != null), delta * 4.0)
		if a.loud == 0.0 and not a.v in _audible:
			a.v = null
			a.engine.stop()
			a.tyres.stop()
			continue
		var noise := _noise(a.v)
		var at := a.v.body.global_position + Vector3.UP * 0.6
		var speed := a.v.body.linear_velocity.length()
		while speed > GEARS[a.gear] and a.gear < GEARS.size() - 1:
			a.gear += 1
		while a.gear > 1 and speed < GEARS[a.gear - 1] * 0.85:
			a.gear -= 1
		var revs := maxf(noise[2] * speed / minf(GEARS[a.gear], 38.0), noise[2] * 0.3)
		var leaves := (a.v.body.linear_velocity - _car.linear_velocity).dot((at - me).normalized())
		var pitch := 343.0 / (343.0 + clampf(leaves, -150.0, 150.0)) # higher while it comes, lower once it is past
		a.engine.position = at
		a.engine.pitch_scale = lerpf(a.engine.pitch_scale, revs / noise[1] * pitch, 0.2 if a.loud > 0.05 else 1.0)
		a.engine.volume_db = noise[3] + linear_to_db(maxf(a.loud, 0.001))
		a.tyres.position = at
		a.tyres.pitch_scale = (0.7 + 0.5 * minf(speed / 34.0, 1.0)) * pitch
		a.tyres.volume_db = -11.0 + linear_to_db(maxf(a.loud * minf(speed / 30.0, 1.0), 0.001)) + (3.0 if a.v.spec.big else 0.0)

static func _noise(v: Driver) -> Array:
	return NOISE.big if v.spec.big else NOISE.car
