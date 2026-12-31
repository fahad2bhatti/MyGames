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
const TOLL := 5.0               # m/s through the toll plaza: nobody but the player has to stop there
const PLAZA := 8                # points of the road that this goes for, on both sides of its middle
const GRIP := 3.2               # m/s^2 a driver puts up with in a bend
const PIECE := [24, 99]         # points of the road in one lane without a joint, there and on the motorway
const VOICES := 6               # so many of them are heard
const HEARD := 130.0            # m
const NOISE := { # engine: recording, its rpm, rpm to change up at, dB
	car = ["car4_0_on", 2560.0, 3200.0, -9.0],
	big = ["i6_1_on", 1419.0, 2000.0, -4.0],
}
const GEARS := [0.0, 5.0, 10.0, 17.0, 26.0, 60.0] # m/s where the next one is due

class Way extends Lane:
	var up := PackedFloat32Array() # height of each point
	var squares: Array[Vector2i] = [] # of the plan it passes
	var box := Rect2()
	var ends := false      # it stops, whoever is on it has to get over
	var head := false      # it begins at a border...
	var tail := false      # ...or ends at one, or where the road is closed
	var turn_back: Way     # there
	var across := false    # with lights at its end: which of the two streets it belongs to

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
		for a: Array in [next, beside, foes, oncoming, cars]:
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

func _covers(_p: Vector2) -> bool:
	return true

# ---------------- Lanes ----------------
func _road_of(nm: String) -> Array: # what _lay() has to know
	var b: Variant = _main.regions.built[nm]
	if nm == "islamabad":
		return [nm, null, null, null, 0, -1, Vector2.ZERO]
	var road: Node = b.own
	return [nm, b._trk, b._trk_y, road.half, road.half.size() - (13 if road._closed else 1), road._d.get("toll", -1), _flat(road.origin)] # in front of the block at the very end

static func _lay(nm: String, line: Variant, up: Variant, half: Variant, to: int, toll: int, at: Vector2) -> Array[Way]: # also on a thread
	var out := _town() if nm == "islamabad" else _strip(line, up, half, to, _motor(nm), toll)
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

static func _strip(line: PackedVector2Array, up: PackedFloat32Array, half: PackedFloat32Array, to: int, motor: bool, toll: int) -> Array[Way]:
	var out: Array[Way] = []
	var last := line.size() - 1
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
	_move_lanes(some, _flat(_main.regions.built[nm].own.origin) - _plan_at)
	_join()

static func _move_lanes(some: Array, by: Vector2) -> void:
	if by:
		for l: Way in some:
			l.pts = Transform2D(0.0, by) * l.pts
			l.box.position += by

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
	_sets.erase(nm)
	_join()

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
func _physics_process(delta: float) -> void:
	if _tick % 3 == 0:
		_where.clear()
		for b: RigidBody3D in [_car] + _loose.map(func(o: Driver) -> RigidBody3D: return o.body):
			_where[b] = _lanes_of(b)
	super(delta)
	_hear(delta)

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
	return minf(want, sqrt(2.0 * BRAKE * maxf(l.length - v.s - v.half - 2.0, 0.0))) if l.ends else want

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
