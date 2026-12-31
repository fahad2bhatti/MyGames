extends "res://scripts/traffic.gd"
# Traffic in the city: cars, vans, rickshaws, buses and lorries that keep their lane, queue, stop at red lights, let oncoming
# traffic pass before they turn left, go round the chowk and change lanes to get past something slow. As on the valley road
# only the surroundings of the player are populated. Whatever is hit becomes a loose body, and drives on if it can.
# The street plan is turned into lanes: one for every lane of a street from stop line to stop line, and one for every way
# across a crossing. A driver books a way before entering it, and only while no way that crosses it is booked: that keeps
# the crossings free of collisions and of jams, with or without lights. Whoever turns left at a light lets the oncoming traffic
# go first: he waits in the middle of the crossing until there is a gap, or until the light has stopped them.

const Base := preload("res://scripts/traffic.gd")
const Plan := preload("res://scripts/city_plan.gd")
const Kit := preload("res://scripts/city_kit.gd")
const Signals := preload("res://scripts/city_signals.gd")
const Police := preload("res://scripts/police.gd")
const TOWN := { # as KINDS; speed: share of what the street allows; pull: m/s^2; big: keeps to the wide streets
	car = {size = KINDS.car.size, mass = KINDS.car.mass, speed = [0.9, 1.1], pull = 2.6, big = false, lamps = KINDS.car.lamps, paint = KINDS.car.paint},
	sedan = {size = KINDS.sedan.size, mass = KINDS.sedan.mass, speed = [0.95, 1.15], pull = 2.8, big = false, lamps = KINDS.sedan.lamps, paint = KINDS.sedan.paint},
	fastback = {size = KINDS.fastback.size, mass = KINDS.fastback.mass, speed = [0.95, 1.15], pull = 3.0, big = false, lamps = KINDS.fastback.lamps, paint = KINDS.fastback.paint},
	saloon = {size = KINDS.saloon.size, mass = KINDS.saloon.mass, speed = [0.9, 1.1], pull = 2.7, big = false, lamps = KINDS.saloon.lamps, paint = KINDS.saloon.paint},
	hybrid = {size = KINDS.hybrid.size, mass = KINDS.hybrid.mass, speed = [0.9, 1.05], pull = 2.7, big = false, lamps = KINDS.hybrid.lamps, paint = KINDS.hybrid.paint},
	pickup = {size = KINDS.pickup.size, mass = KINDS.pickup.mass, speed = [0.95, 1.15], pull = 2.6, big = false, lamps = KINDS.pickup.lamps, paint = KINDS.pickup.paint},
	van = {size = KINDS.van.size, mass = KINDS.van.mass, speed = [0.8, 1.0], pull = 2.0, big = false, lamps = KINDS.van.lamps, paint = KINDS.van.paint},
	loader = {size = KINDS.loader.size, mass = KINDS.loader.mass, speed = [0.6, 0.75], pull = 1.5, big = false, lamps = KINDS.loader.lamps, paint = KINDS.loader.paint},
	rickshaw = {size = Vector3(1.3, 1.75, 2.7), mass = 420.0, speed = [0.65, 0.8], pull = 1.7, big = false, lamps = [Vector3(0.0, 0.80, 1.28), Vector3(0.52, 0.72, -1.39)],
		paint = [Color(0.10, 0.42, 0.18), Color(0.12, 0.33, 0.60)]},
	bus = {size = Vector3(2.4, 3.0, 9.0), mass = 9000.0, speed = [0.7, 0.85], pull = 1.2, big = true, lamps = [Vector3(0.86, 0.72, 4.56), Vector3(1.02, 0.92, -4.56)],
		paint = [Color(0.12, 0.22, 0.42), Color(0.10, 0.35, 0.24)]},
	truck = {size = KINDS.truck.size, mass = KINDS.truck.mass, speed = [0.65, 0.8], pull = 1.2, big = true, lamps = KINDS.truck.lamps, paint = KINDS.truck.paint},
}
const MIX := ["car", "rickshaw", "sedan", "van", "fastback", "bus", "loader", "saloon", "truck", "car", "pickup", "hybrid", "van", "rickshaw", "sedan"]
const MANY := 48
const MANY_LOW := 28
const NEAR := 85.0      # m: nothing appears closer than this to the player...
const FAR := 260.0      # ...and what is farther away is used again nearer by
const DIM := 110.0      # m: from here on a third of the steps is enough
const GRID := 75.0
const LIMIT := {"S": 13.5, "A": 16.5, "K": 14.5, "F": 13.0, "L": 7.0, "deck": 17.0} # m/s: 48, 60, 52, 47, 25 and 61 km/h
const BRAKE := 4.5      # m/s^2 a driver plans with
const PANIC := 9.0      # ...and what the tyres give if need be
const ROOM := 1.8       # m left to the one in front when standing...
const SIGN := 75         # ticks: so long he blinks before he changes lanes
const LOOK_S := 3.5     # s: nobody pulls out in front of a player who is there sooner
const HEADWAY := 0.6    # ...and s of driving on top of it
const HARD := 6.0       # m/s: whoever was knocked harder than this does not drive on
const TWIST := 0.35     # as in city_props.gd: share of the turning kick that gets past the player's tyres
const PLAIN := 75.0     # m: farther away a vehicle is only a simple model...
const PLAIN_LOW := 40.0 # ...on a weak phone from here on
const LOOK := 230.0     # ...and a parked one is not there at all
const BACK := 170.0     # m: a parked car that was hit stands in its place again when the player is this far away
const RING := 18.0      # radius of the way round the chowk
const FORK := 0.6       # rad from the middle of a street to where it joins the ring
enum {LEFT, AHEAD, RIGHT}

class Lane:
	var pts := PackedVector2Array()   # on the plan
	var run := PackedFloat32Array()   # m from the start to each of them
	var length := 0.0
	var fast := 0.0
	var off := 0.0                    # m from the middle of its street
	var kind := ""                    # of the street; "" = across a crossing
	var deck := false
	var narrow := false               # nothing for lorries and buses
	var turn := AHEAD
	var at := Vector2i(-1, -1)        # crossing at its end
	var lit := false                  # ...has lights
	var next: Array[Lane] = []
	var beside: Array[Lane] = []      # same street, same direction
	var foes: Array[Lane] = []        # ways across that must not be booked at the same time
	var clear: Lane                   # the piece of the ring that has to be empty before one joins it...
	var joins: Array[Lane] = []       # ...and for that piece: who may be joining right behind it
	var from: Lane                    # of a way across: where it begins
	var apart := 4.0                  # ...and from where on it is out of the way of those who go straight on
	var oncoming: Array[Lane] = []    # of a way to the left: those of its foes that go first
	var wait := 0.0                   # ...and how far into the crossing one drives to wait for them; 0: not at all
	var waiting := 0                  # so many of those who booked it stand there
	var cars: Array[Driver] = []
	var booked := 0

	func add(p: Vector2) -> void:
		if not pts.is_empty():
			length += pts[-1].distance_to(p)
		pts.append(p)
		run.append(length)

	func point(s: float, side := 0.0) -> Vector2: # `side` m to the right of it
		var i := clampi(run.bsearch(s), 1, pts.size() - 1)
		var d := (pts[i] - pts[i - 1]) / (run[i] - run[i - 1])
		return pts[i - 1] + d * (s - run[i - 1]) + Vector2(-d.y, d.x) * side

	func aside(p: Vector2, s: float) -> float: # m that p lies to the right of its place s
		return (point(s + 0.1) - point(s)).normalized().cross(p - point(s))

	func away(p: Vector2) -> float: # m from p to the middle of it
		return p.distance_to(point(find(p)))

	func find(p: Vector2) -> float: # m along it to the place next to p
		var least := INF
		var s := 0.0
		for i in pts.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])
			if p.distance_to(q) < least:
				least = p.distance_to(q)
				s = run[i] + pts[i].distance_to(q)
		return s

	func heading() -> Vector2: # at its end
		return (pts[-1] - pts[-2]).normalized()

class Driver extends Vehicle:
	var spec: Dictionary
	var home: Transform3D # of a parked one
	var lane: Lane
	var was: Lane         # the one before
	var then: Lane        # and after it
	var way: Lane         # the way across it has booked
	var waits := false    # ...but only as far as the middle
	var old: Lane         # the lane it is just leaving for the next one: its tail is still there
	var asks: Lane        # the one beside it that it wants to drive over into: it signals...
	var since := 0        # ...from this tick on...
	var asked := -99      # ...to this one
	var restless := 0     # tick from which on it would like to change lanes just so: see way_traffic.gd
	var s := 0.0          # m along the lane
	var want := 0.0       # m/s
	var pushed := 0.0     # s the player has been pushing it
	var broken := false
	var lost := false     # drives on after a knock, but is not quite where the others expect it
	var brake := BRAKE    # the police drive harder than the others...
	var headway := HEADWAY
	var sight := 45.0     # ...and look further ahead, m
	# driving over into its lane: `side` m to the right of it and pointing `lean` to the right when it began, `gone` of `over` m done
	var side := 0.0
	var lean := 0.0
	var gone := 0.0
	var over := 0.0

class Fleet: # draws all vehicles of one kind
	var full: MultiMesh   # with everything on it...
	var plain: MultiMesh  # ...and as seen from far away
	var glow: MultiMesh   # lit lamps
	var still := Vector2i.ZERO # so many of both are parked: they come first
	var n := Vector2i.ZERO
	var lit := 0

	func show(v: Driver, at: Transform3D, lamps: float, far: bool) -> void:
		var mm := plain if far else full
		var i := n.y if far else n.x
		mm.set_instance_transform(i, at)
		mm.set_instance_custom_data(i, Cars.state(v.paint, lamps, v.rolled, v.steer, v.tilt))
		n += Vector2i(0, 1) if far else Vector2i(1, 0)

	func done() -> void:
		full.visible_instance_count = n.x
		plain.visible_instance_count = n.y
		glow.visible_instance_count = lit

var lanes: Array[Lane] = []     # those of the streets first
var _streets := 0               # how many of them are streets
var _signals: Signals
var _here := false              # the player is in or near the city
var _tick := 0
var _loose: Array[Driver] = []
var _touching: Array[Node3D] = [] # what the player's car leans on
var _plan_at := Vector2.ZERO   # where 0 lies in the plan: see way_traffic.gd
var _near := {}                 # square of the plan -> the lanes through it
var _parked: Array[Driver] = []
var _close: Array[Driver] = []  # those of them the player could run into
var _knocked: Array[Driver] = [] # ...and has run into
var _fleet := {}                # kind -> Fleet
var _night: Array[Node3D] = []
var _plain := PLAIN if Kit.Gfx.high() else PLAIN_LOW
var _paints: Array[ShaderMaterial] = [] # one for each kind
var police: Police
var _far := FAR
var _patience := 0.7           # whoever is held up below this share of his speed looks for a way past
var _pops := 220.0             # m: from here on one may appear in plain view

func _ready() -> void:
	_main = get_parent()._main
	_car = _main.car
	if vehicles.is_empty():
		prepare()
	_car.collision_layer |= 4
	_car.collision_mask |= LAYER
	add_to_group(&"headlights")

func prepare() -> void:
	_main = get_parent()._main
	_add_horns()
	_signals = get_parent()._props.signals
	_make_lanes()
	var count := {}
	for i in ceili((MANY if Kit.Gfx.high() else MANY_LOW) * _share):
		vehicles.append(_hire(MIX[i % MIX.size()], count))
	for e: Array in get_parent()._props.parked:
		var v := _hire(e[2], count)
		v.home = Transform3D(Basis(Vector3(e[1].y, 0, -e[1].x), Vector3.UP, Kit.up(e[1])), Kit.up(e[0], e[3]))
		v.locked = true
		_parked.append(v)
		_go_home(v)
	_equip(count, get_parent().light)
	_sleep(true)
	police = Police.new()
	police.name = "Police"
	police.prepare(self)
	add_child(police)

func _equip(count: Dictionary, light: Object = null) -> void: # light: of the street lamps
	for kind: String in count:
		var mesh := Cars.model(kind)
		var paint := Cars.material(kind, mesh)
		if light:
			light.shine_on(paint)
		_paints.append(paint)
		var f := Fleet.new()
		f.full = _drawn(mesh, count[kind], paint)
		f.plain = _drawn(Cars.simple(kind, TOWN[kind].size, TOWN[kind].lamps), count[kind], paint)
		f.glow = _drawn(_beam(_glow(TOWN[kind].lamps), TOWN[kind].size.z * 0.5), count[kind], null)
		_fleet[kind] = f

func _exit_tree() -> void: # lanes hold each other: they would never be freed
	for l in lanes:
		for a: Array in [l.next, l.beside, l.foes, l.joins, l.oncoming, l.cars]:
			a.clear()
		l.clear = null
		l.from = null

func _hire(kind: String, count: Dictionary) -> Driver:
	var v := Driver.new()
	v.kind = kind
	v.spec = TOWN[kind]
	v.half = v.spec.size.z * 0.5
	v.wide = v.spec.size.x
	var n: int = count.get(kind, 0)
	count[kind] = n + 1
	v.paint = v.spec.paint[(n * 5 + n / 7) % v.spec.paint.size()]
	v.body = _make_body(v.spec, null)
	return v

func _beam(m: ArrayMesh, front: float) -> ArrayMesh: # what the headlights throw on the road
	var g := Kit.Geo.new()
	g.quad(Vector3(-2.4, 0.07, front - 1.0), Vector3(2.4, 0.07, front - 1.0), Vector3(2.4, 0.1, front + 13.0), Vector3(-2.4, 0.1, front + 13.0), Vector3.UP,
			Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0))
	var look: StandardMaterial3D = m.surface_get_material(0).duplicate()
	look.albedo_color = Color(0.30, 0.27, 0.21)
	g.mesh(m)
	m.surface_set_material(m.get_surface_count() - 1, look)
	return m

# One draw call for all the vehicles of a kind.
func _drawn(mesh: Mesh, count: int, paint: Material) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = paint != null
	mm.mesh = mesh
	mm.instance_count = count
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = paint
	mi.custom_aabb = AABB(Vector3(-600, -5, -850), Vector3(1200, 30, 1100)) # the town: no need to work it out every frame
	if paint == null:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		_night.append(mi)
	add_child(mi)
	return mm

func set_headlights(on: bool) -> void: # called by weather.gd
	for n in _night:
		n.visible = on
	for m in _paints:
		m.set_shader_parameter("night", 1.0 if on else 0.0)

func _process(delta: float) -> void:
	if not _here:
		return
	var night := _night[0].visible
	var p := _car.global_position - global_position
	for f: Fleet in _fleet.values():
		f.n = f.still
		f.lit = 0
	for some: Array in [vehicles, _knocked]:
		for v: Driver in some:
			if v.lane == null and not v.hit:
				continue
			var f: Fleet = _fleet[v.kind]
			var at := v.body.get_global_transform_interpolated()
			at.origin -= global_position
			var far := v.body.position.distance_squared_to(p) > _plain * _plain
			if not far:
				_ride(v, delta)
			f.show(v, at, (1.0 if v.red > 0.0 else 0.0) + _blinks(v), far)
			if night:
				f.glow.set_instance_transform(f.lit, at)
				f.lit += 1
	for f: Fleet in _fleet.values():
		f.done()

func _blinks(v: Driver) -> float: # see the shader in city_cars.gd
	if v.hit:
		return 6.0
	if v.lane == null:
		return 0.0
	if v.over > 0.0:
		return 2.0 if v.side > 0.0 else 4.0
	if v.asks and _tick - v.asked < 20:
		return 2.0 if v.asks.aside(v.lane.point(v.s), v.s) > 0.0 else 4.0
	var turn := v.lane.turn if v.lane.kind == "" else (v.then.turn if v.lane.length - v.s < 45.0 else AHEAD)
	return [2.0, 0.0, 4.0][turn]

# ---------------- Lanes ----------------
func _make_lanes() -> void:
	var into := {} # [crossing, side of it: 0 north, 1 east, 2 south, 3 west] -> lanes that end there, from the middle outwards
	var out := {}  # ...and lanes that begin there
	var lay := func(a: Vector2i, b: Vector2i, side_a: int, from: Vector2, to: Vector2, off: float, kind: String) -> void:
		var l := Lane.new()
		l.add(from)
		l.add(to)
		l.off = off
		l.kind = "F" if kind == "deck" else kind
		l.narrow = kind == "L"
		l.deck = kind == "deck"
		l.fast = LIMIT[kind]
		l.at = b
		l.lit = Plan.lights(b)
		lanes.append(l)
		for e: Array in [[out, [a, side_a]], [into, [b, (side_a + 2) % 4]]]:
			if not e[0].has(e[1]):
				e[0][e[1]] = [] as Array[Lane]
			e[0][e[1]].append(l)
	var back := func(c: Vector2i) -> float: return 0.8 if c == Plan.CHOWK else Plan.STOP
	# the flyover: straight from crossing to crossing over the one below
	var w := Vector2i(1, 3)
	var e := Vector2i(3, 3)
	var x0: float = Plan.COLS[w.x] + Plan.box(w).x + Plan.STOP
	var x1: float = Plan.COLS[e.x] - Plan.box(e).x - Plan.STOP
	for o: float in [2.7, 6.75]:
		lay.call(w, e, 1, Vector2(x0, Plan.FLY_Z + o), Vector2(x1, Plan.FLY_Z + o), o, "deck")
		lay.call(e, w, 3, Vector2(x1, Plan.FLY_Z - o), Vector2(x0, Plan.FLY_Z - o), o, "deck")
	for s in Plan.streets():
		var a: float = back.call(s.a)
		var b: float = s.length - back.call(s.b)
		for o: float in s.spec.lanes:
			lay.call(s.a, s.b, 1 if s.dir.x > 0.0 else 2, s.at(a, o), s.at(b, o), o, s.kind)
			lay.call(s.b, s.a, 3 if s.dir.x > 0.0 else 0, s.at(b, -o), s.at(a, -o), o, s.kind)
	_streets = lanes.size()
	for l in lanes:
		for k in 5:
			var c := Vector2i((l.point(l.length * (k + 0.5) / 5.0) / GRID).floor())
			if not _near.has(c):
				_near[c] = [] as Array[Lane]
			if not l in _near[c]:
				_near[c].append(l)
	for group: Array in out.values():
		for l: Lane in group:
			for o: Lane in group:
				if o != l and o.deck == l.deck and absf(o.off - l.off) < 5.0:
					l.beside.append(o)
	for j in Plan.ROWS.size():
		for i in Plan.COLS.size():
			var c := Vector2i(i, j)
			if c == Plan.CHOWK:
				_round(into, out)
			else:
				_across(c, into, out)

func _across(c: Vector2i, into: Dictionary, out: Dictionary) -> void:
	var ways := [] # [way, where it enters and where it leaves on the way round the crossing, lane it leads to]
	for i in 4:
		var from: Array = into.get([c, i], [])
		var there := range(4).map(func(k: int) -> bool: return k != i and out.has([c, k]))
		for k in from.size():
			for t in [1, 2, 3]: # left, ahead, right
				var arm: int = (i + t) % 4
				if not there[arm]:
					continue
				var to: Array = out[[c, arm]]
				var goal := 0
				if t == 2:
					for m in to.size():
						if absf(to[m].off - from[k].off) < absf(to[goal].off - from[k].off):
							goal = m
				elif t == 1: # from the lane by the middle; from all but the last if one cannot go ahead
					if k > 0 and (there[(i + 2) % 4] or (k == from.size() - 1 and there[(i + 3) % 4])):
						continue
					goal = mini(k, to.size() - 1)
				else:
					if k < from.size() - 1 and (there[(i + 2) % 4] or there[(i + 1) % 4]):
						continue
					goal = maxi(to.size() - from.size() + k, 0)
				ways.append([_way(from[k], to[goal], [LEFT, AHEAD, RIGHT][t - 1]), i * 2, arm * 2 + 1, to[goal]])
	for a: Array in ways: # two ways are in each other's way if they end in the same lane, or if their ends alternate round the crossing
		for b: Array in ways:
			var lo := mini(a[1], a[2])
			var hi := maxi(a[1], a[2])
			if a != b and (a[3] == b[3] or (a[1] != b[1] and (b[1] > lo and b[1] < hi) != (b[2] > lo and b[2] < hi))):
				(a[0] as Lane).foes.append(b[0])
	for a: Array in ways:
		var w: Lane = a[0]
		while w.turn != AHEAD and absf(w.from.heading().cross(w.point(w.apart) - w.pts[0])) < 2.2:
			w.apart += 0.5
		if w.turn == LEFT:
			w.oncoming = w.foes.filter(func(f: Lane) -> bool: return f.from.heading().dot(w.from.heading()) < -0.9)
			while w.from.lit and w.wait < w.length and not w.oncoming.is_empty() and w.oncoming.all(func(f: Lane) -> bool: return f.away(w.point(w.wait + 0.5)) > 2.8):
				w.wait += 0.5

func _way(from: Lane, to: Lane, turn: int) -> Lane:
	var l := Lane.new()
	_curve(l, from.pts[-1], from.heading(), to.pts[0], (to.pts[1] - to.pts[0]).normalized())
	l.turn = turn
	l.fast = minf(from.fast, to.fast) if turn == AHEAD else (5.5 if turn == RIGHT else 7.5)
	l.from = from
	l.next.append(to)
	from.next.append(l)
	lanes.append(l)
	return l

func _curve(l: Lane, p: Vector2, d: Vector2, q: Vector2, e: Vector2) -> void:
	var h := absf((q - p).dot(d)) * 0.55
	var k := absf((q - p).dot(e)) * 0.55
	var n := 2 if absf(d.cross(q - p)) < 0.2 and d.dot(e) > 0.99 else 10
	for i in n:
		l.add(p.bezier_interpolate(p + d * h, q - e * k, q, float(i) / (n - 1)))

# One lane round the island; whoever is on it goes first. The outer lane of each street turns right without joining it.
func _round(into: Dictionary, out: Dictionary) -> void:
	var c := Plan.CHOWK
	var mid := Plan.node(c)
	var pass_: Array[Lane] = [] # in front of each street, from where one leaves the ring to where one joins it
	var link: Array[Lane] = []  # ...and from there to the next street
	for i in 4:
		var a := (i - 1) * PI * 0.5
		for e: Array in [[pass_, a + FORK, a - FORK], [link, a - FORK, a - PI * 0.5 + FORK]]:
			var l := Lane.new()
			for k in 7:
				l.add(mid + Vector2.from_angle(lerpf(e[1], e[2], k / 6.0)) * RING)
			l.fast = 8.0
			e[0].append(l)
			lanes.append(l)
	for i in 4:
		var on := (i + 3) % 4 # the street one meets next
		pass_[i].next.append(link[i])
		link[i].next.append(pass_[on])
		for o in 2:
			var leave := Lane.new()
			var to: Lane = out[[c, on]][o]
			_curve(leave, link[i].pts[-1], link[i].heading(), to.pts[0], (to.pts[1] - to.pts[0]).normalized())
			leave.fast = 8.0
			leave.turn = RIGHT
			leave.next.append(to)
			link[i].next.append(leave)
			lanes.append(leave)
			var join := Lane.new()
			var from: Lane = into[[c, i]][o]
			_curve(join, from.pts[-1], from.heading(), link[i].pts[0], (link[i].pts[1] - link[i].pts[0]).normalized())
			join.from = from
			join.fast = 6.5
			join.clear = pass_[i]
			join.next.append(link[i])
			from.next.append(join)
			lanes.append(join)
			pass_[i].joins.append(join)
		pass_[i].joins[0].foes.append(pass_[i].joins[1])
		pass_[i].joins[1].foes.append(pass_[i].joins[0])
		_way(into[[c, i]][2], out[[c, on]][2], RIGHT).fast = 8.0

# ---------------- Driving ----------------
func _physics_process(delta: float) -> void:
	_blow(delta)
	var p := _flat(_car.global_position - global_position)
	var here := _covers(p)
	if here != _here:
		_sleep(not here)
	if not here:
		return
	if _prev_p == Vector3.INF or _prev_p.distance_to(_car.global_position) > 1.0 + _car.linear_velocity.length() * delta * 1.5:
		for v: Driver in vehicles: # the player was put here: nobody close by, and it does not matter who is seen to appear
			_leave(v)
		for v: Driver in vehicles:
			_enter(v, p, 30.0, false)
		for v in _knocked:
			_go_home(v)
		_look_round(p)
	_prev_p = _car.global_position
	_tick += 1
	if _tick % 15 == 0:
		_look_round(p)
	_recycle(vehicles[_tick % vehicles.size()], p)
	_loose.clear()
	for v: Driver in vehicles:
		if v.hit or v.lost:
			_loose.append(v)
	_loose.append_array(_knocked)
	if police:
		for c in police.cops: # they do not keep to the lanes either
			if c.out:
				_loose.append(c.unit)
	_touching = _car.get_colliding_bodies()
	for v in _close:
		if not v.hit and (_run_into(v, delta) or _shoved(v, delta)):
			_knocked.append(v)
			_look_round(p)
			break # the others have changed
	for i in vehicles.size():
		var v: Driver = vehicles[i]
		var turn := (i + _tick) % 3 == 0 # nobody makes up his mind faster than that
		if v.hit:
			_lie(v, delta)
		elif v.lane == null:
			continue
		elif _flat(v.body.position).distance_squared_to(p) > DIM * DIM: # the physics engine moves it on in between
			if turn:
				v.want = _want(v)
				_drive(v, delta * 3.0)
		elif not _run_into(v, delta) and not _shoved(v, delta):
			_passed(v)
			if turn:
				v.want = _want(v)
			_drive(v, delta)

func _covers(p: Vector2) -> bool: # is the player where this traffic is?
	return Rect2(Plan.COLS[0], Plan.ROWS[0], Plan.COLS[-1] - Plan.COLS[0], Plan.ROWS[-1] - Plan.ROWS[0]).grow(FAR).has_point(p)

func _drive(v: Driver, delta: float) -> void:
	if v.minds:
		_grumble(v, v.want)
	if v.want == 0.0 and v.speed == 0.0:
		v.held += delta
		v.felt = Vector2.ZERO
		return
	var before := v.speed
	var slower := v.want < v.speed
	v.red = 0.3 if v.want < v.speed - 0.3 or v.speed < 0.3 else v.red - delta
	v.speed = move_toward(v.speed, v.want, (PANIC if slower else v.spec.pull) * delta)
	if v.speed < 0.02:
		v.speed = 0.0
	v.felt = Vector2(v.bend * v.speed * v.speed, (v.speed - before) / delta)
	v.held = v.held + delta if v.speed < 0.3 else 0.0
	v.s += v.speed * delta
	v.gone += v.speed * delta
	if v.gone - v.half > v.over:
		v.over = 0.0
	if v.old and (v.gone - v.half > v.over * 0.65 or v.s > v.lane.length):
		v.old.cars.erase(v)
		v.old = null
	if v.s > v.lane.length:
		v.s -= v.lane.length
		v.lane.cars.erase(v)
		v.was = v.lane
		v.lane = v.then
		v.lane.cars.append(v)
		_choose(v)
	if v.was == v.way and v.s > v.half: # its tail has left the crossing
		_unbook(v)
	if v.over == 0.0 and v.way == null:
		v.lost = false
	_place(v)

# The speed this driver goes for now.
func _want(v: Driver) -> float:
	var l := v.lane
	var left := l.length - v.s # m to its end
	var wish := l.fast * v.cruise
	var want := wish
	var lead := _behind(l, v.s, v)
	var gap := lead.s - v.s if lead else 0.0
	if lead == null:
		lead = _behind(v.then, -INF, v)
		gap = left + (lead.s if lead else 0.0)
		if lead == null:
			lead = _behind(v.then.next[0], -INF, v)
			gap = left + v.then.length + (lead.s if lead else 0.0)
	if lead:
		want = _follow(v, gap - lead.half - v.half, lead.speed)
	for w in (l.next if l.next.size() > 1 or v.was == null else v.was.next): # whoever turns off in front of him is in the way until his tail is gone
		if w != l and w != v.then:
			for o in w.cars:
				gap = o.s + left if w in l.next else o.s - v.s
				if gap > 0.0 and o.s - o.half < (w.apart + 2.0 if o.spec.big else (4.0 if o.speed > 4.0 else w.apart)): # the tail of a long one swings wide
					want = minf(want, _follow(v, gap - o.half - v.half, o.speed))
	for b: RigidBody3D in [_car] + _loose.map(func(o: Driver) -> RigidBody3D: return o.body):
		if b != v.body:
			var past := _dodge(v, b, left)
			if b == _car: # in the queue at a red light he has nothing to say
				v.minds = past < minf(want, wish * 0.5) and not (l.lit and left < 40.0 and _to_red(l) < 0.0)
			want = minf(want, past)
	if want < wish * _patience and v.over == 0.0 and v.way == null and v.s > 8.0 and left > 25.0 + _swing(v) and (lead == null or gap - lead.half - v.half > 5.0):
		for o in l.beside:
			if _free(o, v.s, v) and _over_to(v, o):
				return v.speed
	want = minf(want, sqrt(pow(v.then.fast * v.cruise, 2.0) + 6.0 * left)) # slow down for the bend
	if l.kind != "":
		var line := left - v.half - 0.4
		if v.way and l.lit and ((_to_red(l) < Signals.YELLOW and line > (3.0 if v.way.turn == LEFT else v.speed * v.speed / 12.0)) or (_to_red(l) < 0.0 and v.speed < 0.3 and line > -1.0)):
			_unbook(v) # somebody slow or standing in front, and now it is too late
		if v.way:
			pass
		elif _may_go(v, line):
			_book(v, v.then)
			v.waits = v.way.wait > 0.0
			v.way.waiting += int(v.waits)
		else:
			want = minf(want, sqrt(2.0 * BRAKE * maxf(line, 0.0)))
	if v.waits:
		if _gap(v.way) and _room(v, v.way) and not _coming(v, v.way):
			v.waits = false
			v.way.waiting -= 1
		else:
			want = minf(want, sqrt(2.0 * BRAKE * maxf(v.way.wait - v.half + (-v.s if l == v.way else left), 0.0)))
	for j in l.joins: # somebody is joining the ring in front
		if j.booked > 0:
			want = minf(want, sqrt(2.0 * BRAKE * maxf(left - v.half - 8.0, 0.0)))
	return minf(want, wish) if want > 0.3 else 0.0

# Speed that keeps the distance to somebody `gap` m ahead who does `speed`.
func _follow(v: Driver, gap: float, speed: float, room := ROOM) -> float:
	return sqrt(maxf(speed * speed + 2.0 * v.brake * (gap - room - v.headway * v.speed), 0.0))

# The next one in lane l after s.
func _behind(l: Lane, s: float, me: Driver) -> Driver:
	var best: Driver = null
	for o in l.cars:
		if o != me and o.s > s and (best == null or o.s < best.s):
			best = o
	return best

# The player or a wreck: whatever stands in the way ahead, in lane or not.
func _dodge(v: Driver, b: RigidBody3D, left: float) -> float:
	var d := b.global_position - v.body.global_position
	if d.length_squared() > v.sight * v.sight or absf(d.y) > 3.0:
		return INF
	var z := v.body.global_basis.z
	var ahead := d.dot(z)
	var half := _half_of(b)
	var turned := absf(b.global_basis.z.dot(z)) # 1: along the lane, 0: across it
	if ahead < 0.0 or absf(d.dot(v.body.global_basis.x)) > v.wide * 0.5 + lerpf(half.y, half.x, turned) + 0.3:
		return INF
	var room := 1.2 if v.over > 0.0 else (3.0 if left < 35.0 else (11.0 if v.spec.big else 7.0)) # enough to pull out, unless he waits at the crossing
	return _follow(v, ahead - v.half - lerpf(half.x, half.y, turned), maxf(b.linear_velocity.dot(z), 0.0), room)

func _half_of(b: RigidBody3D) -> Vector2:
	if b == _car:
		return Vector2(CAR_WIDE * 0.5, CAR_HALF)
	for o in _loose:
		if o.body == b:
			return Vector2(o.wide * 0.5, o.half)
	return Vector2.ZERO

# May he drive on over the crossing at the end of his lane, `line` m ahead?
func _may_go(v: Driver, line: float) -> bool:
	if line > v.speed * v.speed / (2.0 * BRAKE) + 5.0:
		return false # no need to decide yet
	var w := v.then
	if v.lane.lit:
		var time := _to_red(v.lane)
		if time < (1.0 if w.turn == LEFT and v.held > 1.0 else (0.0 if line < v.speed * v.speed / 12.0 and v.speed > 4.0 else Signals.YELLOW)):
			return false # at yellow only those go who cannot stop any more, or have waited to turn left
	var lead := _behind(v.lane, v.s, v)
	if (lead and (lead.way == null or lead.waits)) or v.lane.next.any(func(o: Lane) -> bool: return o.waiting > 0):
		return false # he would have to stop behind somebody on the crossing
	for f in w.foes:
		if f.booked > (f.waiting if w in f.oncoming else 0) and not (w.wait > 0.0 and f in w.oncoming):
			return false
		if f.turn == AHEAD and w.turn == AHEAD and f.next[0] == w.next[0]: # two lanes become one: in turn
			for o in f.from.cars:
				if o.then == f and o.held > v.held + 2.0 and f.from.length - o.s - o.half < 2.0:
					return false
	if (w.wait == 0.0 and not _gap(w)) or (w.clear and not w.clear.cars.is_empty()) or _coming(v, w):
		return false
	return _room(v, w)

# The player, and the police behind him, keep to no lane and book no way, so drivers look for them before they pull out: is one of them about to
# cross w, light or no light?
func _coming(v: Driver, w: Lane) -> bool:
	for b: RigidBody3D in [_car] + _loose.map(func(o: Driver) -> RigidBody3D: return o.body):
		var q := _flat(b.global_position - global_position)
		var go := _flat(b.linear_velocity)
		if b == v.body or go.length_squared() < 9.0 or q.distance_squared_to(w.pts[0]) > 10000.0 or absf(b.global_position.y - v.body.global_position.y) > 4.0:
			continue
		for f: Lane in w.foes + ([w.clear] if w.clear else []):
			for l: Lane in [f, f.from]:
				if l == null or l == v.lane:
					continue
				var s := l.find(q)
				var fast := go.dot((l.point(s + 0.1) - l.point(s - 0.1)).normalized())
				if fast < 3.0 or l.away(q) > 2.5:
					continue
				var left := l.length - s if l == f.from else 0.0 # m he has to the crossing
				if left > CAR_HALF + fast * LOOK_S or (b == _car and left > fast * fast / 12.0 and l.lit and _to_red(l) < 0.0): # far off, or it is red and the player can still stop
					continue
				return true
	return false

# Is there room for v behind the crossing, and for all who are on their way there before him? Never stop on a crossing.
func _room(v: Driver, w: Lane) -> bool:
	var to := w.next[0]
	var end := INF # where the first one stands
	for o in to.cars:
		if o.speed < 3.0:
			end = minf(end, o.s - o.half)
	for b: RigidBody3D in [_car] + _loose.map(func(o: Driver) -> RigidBody3D: return o.body):
		var q := _flat(b.global_position - global_position) - to.pts[0]
		var z := (to.pts[1] - to.pts[0]).normalized()
		if absf(q.cross(z)) < 2.2 and q.dot(z) > 0.0 and q.dot(z) < to.length and b.linear_velocity.length_squared() < 9.0:
			end = minf(end, q.dot(z) - _half_of(b).y)
	if end == INF:
		return true
	var need := v.half * 2.0 + ROOM
	for o in to.cars + w.cars + v.lane.cars:
		if o != v and (o.way == w or (o.lane == to and o.s < end)):
			need += o.half * 2.0 + ROOM
	return need < end

# Does the oncoming traffic leave time to turn left into w?
func _gap(w: Lane) -> bool:
	for f in w.oncoming:
		if f.booked > 0:
			return false
		if (f.from.lit and _to_red(f.from) < Signals.YELLOW) or f.from.next.any(func(o: Lane) -> bool: return o.waiting > 0):
			continue # they cannot go: the light, or one of them who turns left as well
		for o in f.from.cars:
			if o.then == f and f.from.length - o.s - o.half < 12.0 + o.speed * 4.0:
				return false
	return true

func _to_red(l: Lane) -> float:
	return _signals.to_red(l.at, absf(l.heading().x) > 0.5)

func _choose(v: Driver) -> void:
	var weights := PackedFloat32Array()
	for w in v.lane.next:
		var k := 1.0 if w.next[0].kind != "" else 1.6 # on the ring: out here, or on
		if v.lane.kind != "":
			k = 5.0 if w.turn == AHEAD else 2.0
			if v.spec.big and (w.next[0].narrow or (w.turn == RIGHT and "S" in [w.next[0].kind, v.lane.kind])): # too tight
				k = 0.001
		weights.append(k)
	v.then = v.lane.next[_rng.rand_weighted(weights)]

# Is there room for v in lane l, at s?
func _free(l: Lane, s: float, v: Driver) -> bool:
	for o in l.cars:
		var closing := v.speed - o.speed if o.s > s else o.speed - v.speed
		if absf(o.s - s) < o.half + v.half + 3.0 + maxf(closing, 0.0) * 2.5:
			return false
	var at := l.point(s)
	var z := (l.point(s + 0.1) - at).normalized()
	for b: RigidBody3D in [_car] + _loose.map(func(o: Driver) -> RigidBody3D: return o.body):
		if b != v.body and _beside(b, at, z, v):
			return false
	return true

# Is b beside v, or about to be, if v were at that place of a lane that leads along z?
func _beside(b: RigidBody3D, at: Vector2, z: Vector2, v: Driver) -> bool:
	var q := _flat(b.global_position - global_position) - at
	var d := q.dot(z)
	var speed := _flat(b.linear_velocity).dot(z)
	var closing := v.speed - speed if d > 0.0 else speed - v.speed
	return absf(q.cross(z)) < v.wide * 0.5 + 1.4 and absf(b.global_position.y - v.body.global_position.y) < 3.0 and absf(d) < _half_of(b).y + v.half + 4.0 + maxf(closing, 0.0) * 2.5

# v belongs to lane l from now on, though it stands `side` m to the right of it and points `lean` to the right.
func _onto(v: Driver, l: Lane, s: float, side: float, lean: float) -> void:
	v.old = v.lane
	v.lane = l
	l.cars.append(v)
	v.s = s
	v.side = side
	v.lean = lean
	v.gone = 0.0
	v.over = _swing(v)
	_choose(v)

# Nobody pulls out without a sign: he blinks, and goes if the lane is still free after that.
func _over_to(v: Driver, o: Lane) -> bool:
	if v.asks != o or _tick - v.asked > 20:
		if v.asks != o and _tick - v.asked < 20: # he has made up his mind for the other side
			return false
		v.asks = o
		v.since = _tick
	v.asked = _tick
	if _tick - v.since < SIGN:
		return false
	v.asks = null
	_onto(v, o, v.s, o.aside(v.lane.point(v.s), v.s), 0.0)
	return true

func _swing(v: Driver) -> float: # m it takes to drive over into the next lane
	return maxf(18.0 if v.spec.big else 11.0, v.speed * 2.4)

static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)

func _spot(v: Driver, ahead: float) -> Vector3:
	var side := 0.0
	if v.over > 0.0 and v.gone + ahead < v.over: # a smooth curve that begins where it stands, the way it points
		var t := maxf(v.gone + ahead, 0.0) / v.over
		side = (v.side * (1.0 + 2.0 * t) + v.lean * v.over * t) * (1.0 - t) * (1.0 - t) + v.lean * minf(v.gone + ahead, 0.0)
	var s := v.s + ahead
	var l := v.lane
	if s > l.length:
		s -= l.length
		l = v.then
	elif s < 0.0 and v.was:
		l = v.was
		s += l.length
	return _at(l, s, side)

func _at(l: Lane, s: float, side := 0.0) -> Vector3: # that place on the road
	var q := l.point(s, side)
	return Vector3(q.x, Plan.deck(q.x) if l.deck else 0.0, q.y)

func _place(v: Vehicle) -> void:
	var a := _spot(v, -v.half * 0.6) # the two axles, so it follows bends and slopes
	var b := _spot(v, v.half * 0.6)
	var z := (b - a).normalized()
	_turned(v, z, (a + b) * 0.5)
	var x := Vector3.UP.cross(z).normalized()
	v.body.transform = Transform3D(Basis(x, z.cross(x), z), (a + b) * 0.5)
	v.body.linear_velocity = z * v.speed
	v.body.angular_velocity = Vector3.ZERO

# ---------------- Coming and going ----------------
func _recycle(v: Driver, p: Vector2) -> void: # one a tick is looked at for being out of the way
	var at := _flat(v.body.position)
	var d := at.distance_to(p)
	var back := (at - p).dot(_flat(_car.global_basis.z)) < 0.0
	if (v.lane == null and not v.hit) or d > _far or _sunk(v) or \
			(d > 60.0 and (v.held > (12.0 if v.hit else 45.0) or (back and d > 120.0)) and _hidden(at)):
		_leave(v)
		_enter(v, p, NEAR, true)

func _sunk(v: Driver) -> bool:
	return v.body.position.y < -3.0

func _leave(v: Driver) -> void:
	if v.lane:
		v.lane.cars.erase(v)
	if v.old:
		v.old.cars.erase(v)
	_unbook(v)
	v.lane = null
	v.old = null
	v.was = null

func _book(v: Driver, w: Lane) -> void:
	v.way = w
	w.booked += 1

func _unbook(v: Driver) -> void:
	if v.way:
		v.way.booked -= 1
		v.way.waiting -= int(v.waits)
	v.way = null
	v.waits = false

# Puts v into a free stretch of street around p, out of sight if somebody is looking.
func _enter(v: Driver, p: Vector2, near: float, looking: bool) -> void:
	_settle(v)
	v.broken = false
	v.lost = false
	v.over = 0.0
	v.gap = INF
	v.cruise = _rng.randf_range(v.spec.speed[0], v.spec.speed[1])
	v.body.gravity_scale = 0.0
	v.body.collision_mask = 4
	var go := _flat(_car.global_basis.z).normalized()
	for tries in 60:
		# most of them on the street the player looks along and those that cross it
		var at := p + (go.rotated(_rng.randf_range(-0.2, 0.2)) if _rng.randf() < 0.65 else Vector2.from_angle(_rng.randf() * TAU)) * _rng.randf_range(near, _far - 10.0)
		var some: Array = _near.get(Vector2i(((at + _plan_at) / GRID).floor()), [])
		if some.is_empty():
			continue
		var l: Lane = some[_rng.randi() % some.size()]
		var s := clampf((at - l.pts[0]).dot(l.heading()) + _rng.randf_range(-15.0, 15.0), v.half + 15.0, l.length - v.half - 30.0) # clear of the crossings at both ends
		var q := l.point(s)
		var d := q.distance_to(p)
		v.speed = l.fast * v.cruise * 0.7
		if d < near or d > _far - 5.0 or s < v.half or (v.spec.big and l.narrow) or not _free(l, s, v) or (looking and d < _pops and not _hidden(q)):
			continue
		v.want = v.speed
		_onto(v, l, s, 0.0, 0.0)
		_place(v)
		v.body.reset_physics_interpolation()
		return
	v.body.position = Vector3(0, -2, 0) # no room: under the street until its turn comes again
	v.body.reset_physics_interpolation()
	v.body.linear_velocity = Vector3.ZERO

func _hidden(q: Vector2) -> bool: # behind houses, seen from the camera
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return true
	var ray := PhysicsRayQueryParameters3D.create(cam.global_position, global_position + Vector3(q.x, 1.5, q.y), 1)
	ray.exclude = [_car.get_rid()]
	return not cam.is_position_in_frustum(ray.to) or not get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _sleep(yes: bool) -> void:
	_here = not yes
	_prev_p = Vector3.INF
	visible = not yes or (police and police.out) # a chase goes on outside
	for v: Driver in vehicles + _parked:
		_leave(v)
		v.body.process_mode = Node.PROCESS_MODE_DISABLED if yes else Node.PROCESS_MODE_INHERIT # no physics either
	for n in _main.get_children(): # the valley road is far away meanwhile
		if n.get_script() == Base:
			n.visible = yes
			n.process_mode = Node.PROCESS_MODE_INHERIT if yes else Node.PROCESS_MODE_DISABLED

# ---------------- Parked cars ----------------
func _look_round(p: Vector2) -> void: # which of them can be hit and seen from here
	_close.clear()
	for f: Fleet in _fleet.values():
		f.n = Vector2i.ZERO
	for v in _parked:
		var d := _flat(v.body.position).distance_squared_to(p)
		if v.hit and d > BACK * BACK:
			_go_home(v)
		if v.hit:
			continue
		if d < 40.0 * 40.0:
			_close.append(v)
		if d < LOOK * LOOK:
			(_fleet[v.kind] as Fleet).show(v, v.body.transform, 0.0, d > _plain * _plain)
	for f: Fleet in _fleet.values():
		f.still = f.n
	_knocked = _knocked.filter(func(v: Driver) -> bool: return v.hit)

func _go_home(v: Driver) -> void: # it costs the physics engine nothing there
	_settle(v)
	v.broken = false
	v.body.freeze = true
	v.body.transform = v.home
	v.body.reset_physics_interpolation()

# ---------------- Crashes ----------------
func _run_into(v: Driver, delta: float) -> bool: # by the player or by a wreck
	return _struck(v, _car, Vector2(CAR_WIDE * 0.5, CAR_HALF), delta) \
			or _loose.any(func(o: Driver) -> bool: return o != v and o.body.linear_velocity.length_squared() > 4.0 and _struck(v, o.body, Vector2(o.wide * 0.5, o.half), delta))

# Is b (the player or a wreck) about to run into v, or v into b? Then they get now what the blow does to them, and v becomes a
# loose body. Left to the physics engine, a fast hit is metres deep before it is noticed.
func _struck(v: Driver, b: RigidBody3D, half: Vector2, delta: float) -> bool:
	var d := b.global_position - v.body.global_position
	if d.length_squared() > 200.0 or absf(d.y) > 3.0:
		return false
	var z := v.body.global_basis.z
	var speed := _flat(b.linear_velocity - v.body.linear_velocity)
	var blow := Kit.sweep(_flat(d), speed, _flat(z).normalized(), Vector2(v.wide * 0.5, v.half), _flat(b.global_basis.z).normalized(), half, delta * 1.5)
	var closing := -speed.dot(blow)
	if closing < 2.0:
		return false # a touch: the physics engine sorts it out
	if b == _car and police:
		police.crashed(v.body.global_position, closing)
	var n := Vector3(blow.x, 0, blow.y)
	var x := v.body.global_basis.x
	var at := x * clampf(d.dot(x), -v.wide * 0.5, v.wide * 0.5) + z * clampf(d.dot(z), -v.half, v.half) # where they meet, from the middle of v
	var turn_v := at.cross(n).y
	var turn_b := (at - d).cross(n).y
	var spin_v := v.body.mass * (v.wide * v.wide * 0.25 + v.half * v.half) / 3.0
	var spin_b := b.inertia.y if b == _car else b.mass * half.length_squared() / 3.0
	var push := 1.15 * closing / (1.0 / v.body.mass + 1.0 / b.mass + turn_v * turn_v / spin_v + turn_b * turn_b / spin_b) # a little of it springs back
	_let_go(v)
	v.broken = push / v.body.mass > HARD
	if not v.locked:
		v.quiet = 0
		_honk(v, 1.4 if v.broken else 0.7)
	v.body.linear_velocity -= n * push / v.body.mass
	v.body.angular_velocity.y -= clampf(turn_v * push / spin_v, -4.0, 4.0)
	b.linear_velocity += n * push / b.mass
	if b == _car:
		b.angular_velocity.y += clampf(turn_b * push / spin_b * TWIST, -0.9, 0.9)
		_car._prev_h = _car.linear_velocity * Vector3(1, 0, 1) # or car.gd undoes it as a physics glitch
		_car.rail_hit.emit(v.body.global_position + at + Vector3.UP * 0.6, clampf(push / b.mass * 1.6, 3.1, 14.0)) # sound, sparks, damage
	else:
		b.angular_velocity.y += clampf(turn_b * push / spin_b, -4.0, 4.0)
	return true

func _let_go(v: Driver) -> void:
	var on := v.way if v.way and v.way in [v.lane, v.was] else null # the way across that he blocks now
	_leave(v)
	if on:
		_book(v, on)
	v.pushed = 0.0
	v.hit = true
	v.held = 0.0
	v.loose = 0.0
	v.red = 1e9 # brakes on
	v.body.freeze = false
	v.body.gravity_scale = 1.0
	v.body.collision_mask = 1 | LAYER | 4

# A touch moves nobody, but a push that goes on does.
func _shoved(v: Driver, delta: float) -> bool:
	# It wears off and is not wiped: a strong car's contact breaks for a frame again and again.
	v.pushed = v.pushed + delta if v.body in _touching and _car.engine_force != 0.0 else maxf(v.pushed - delta, 0.0)
	if v.pushed < 0.5:
		return false
	_let_go(v)
	return true

func _passed(v: Driver) -> void: # points for a close pass, as on the valley road
	var d := v.body.global_position - _car.global_position
	var z := _car.global_basis.z
	v.dir = signf(z.dot(v.body.global_basis.z))
	if d.length_squared() > 200.0 or absf(d.y) > 3.0 or absf(z.dot(v.body.global_basis.z)) < 0.9:
		v.gap = INF
		return
	v.off = d.dot(_car.global_basis.x)
	_score_pass(v, d.dot(z), 0.0)

# A loose one drives on after a light knock, if it still stands more or less along a lane.
func _lie(v: Driver, delta: float) -> void:
	_skid(v, delta)
	v.held = v.held + delta if v.body.linear_velocity.length_squared() < 0.1 else 0.0
	if v.held < 2.0 or fmod(v.held, 0.5) > delta:
		return
	var q := _flat(v.body.position)
	if v.way and v.way.away(q) > 3.5:
		_unbook(v) # one can pass
	if v.broken or v.body.global_basis.y.y < 0.97:
		return
	var z := _flat(v.body.basis.z).normalized()
	var best: Lane = null
	var s := 0.0
	var least := 3.0
	for l in lanes: # also those across a crossing: standing there it would block everybody
		if q.distance_to(l.pts[0]) > l.length + 3.0:
			continue
		var at := l.find(q)
		if absf(v.body.position.y - _at(l, at).y) > 1.0:
			continue
		var side := q.distance_to(l.point(at))
		if side < least and at > 0.0 and at < l.length and z.dot(l.point(at + 0.1) - l.point(at)) > 0.075:
			least = side
			best = l
			s = at
	if best == null or best.cars.any(func(o: Driver) -> bool: return absf(o.s - s) < o.half + v.half + 1.0) \
			or best.foes.any(func(f: Lane) -> bool: return f.cars.any(func(o: Driver) -> bool: return o.speed > 1.0)):
		return
	var e := (best.point(s + 0.1) - best.point(s)).normalized()
	v.speed = 0.0
	if _car.linear_velocity.length_squared() > 9.0 and _beside(_car, best.point(s), e, v):
		return # he lets the player pass first
	_settle(v)
	v.want = 0.0
	v.body.gravity_scale = 0.0
	v.body.collision_mask = 4
	_onto(v, best, s, e.cross(q - best.point(s)), e.cross(z) / e.dot(z))
	v.lost = true
	_unbook(v)
	if best.kind == "":
		_book(v, best)
	_place(v)
