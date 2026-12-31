extends "res://scripts/north_stops.gd"
# What belongs to the M-1 only (three places of pak.gd): the toll plaza with bars that lift for who stops, the boards and bridges of the
# exits, what each city is known for, and the service areas. Where they are says tools/make_pak.py; all names of shops are invented.

const Gfx := preload("res://scripts/gfx.gd")
const STEP := 3.0           # m between two points of the road
const LANES := [3.0, 8.0, 13.0, 18.0, 23.0] # m from the middle: the ways through the plaza, the same in both directions
const HUT := 4.0            # m from the middle of the plaza to the bars, behind the booths
const REACH := 7.0          # m before a bar: here a car is asked to stop
const SLOW := 2.5           # m/s: that counts as stopping
const WAIT := 0.7           # s the man in the booth needs
const TOLL := 20            # of the score
const FINE := 200
const LIFT := 1.4           # rad
const RESTS := {hasan = "BHERA REST AREA", attock = "INDUS REST AREA", l05 = "MARGALLA REST AREA", l10 = "HAZARA REST AREA"}
const PUMPS := {hasan = ["SITARA PETROL", Color(0.04, 0.24, 0.13), "SITARA MART", "", "SULTAN CHAI"], attock = ["DARYA FUEL", Color(0.03, 0.09, 0.30), "DARYA STORE", "", "ATTOCK TIKKA"],
	l05 = ["SITARA PETROL", Color(0.04, 0.24, 0.13), "SITARA MART", "", "SULTAN CHAI"], l10 = ["DARYA FUEL", Color(0.03, 0.09, 0.30), "DARYA STORE", "", "HAZARA TIKKA"]}
const SHOPS := [["BURGER ADDA", Color(0.55, 0.05, 0.03)], ["KARAHI HOUSE", Color(0.50, 0.24, 0.02)], ["CHAI JUNCTION", Color(0.04, 0.22, 0.20)], ["MITHAI & BAKERS", Color(0.36, 0.05, 0.20)], ["PIZZA TANDOOR", Color(0.07, 0.22, 0.07)]]
const SIGHTS := {"TAXILA": "DHARMARAJIKA STUPA", "HASAN ABDAL": "GURDWARA PANJA SAHIB", "ATTOCK": "ATTOCK FORT", "HARIPUR": "HARKISHAN GARH FORT"}
const BLUE := Color(0.02, 0.10, 0.36)
const BROWN := Color(0.24, 0.10, 0.03) # boards to old places
const PALE := Color(0.62, 0.61, 0.58)

class Bar: # one of the plaza
	var arm: Node3D
	var x: float     # of its lane
	var way: float   # 1: for who drives north
	var wait := 0.0  # s a car has been standing before it
	var up := false
	var broken := false

var told := ""              # for the line at the top of the screen, see pak.gd loading()
var bars: Array[Bar] = []
var plaza := Transform3D.IDENTITY # its middle; who drives north goes to -z on the +x side
var _told_t := 0.0
var _cross: Array[int] = [] # points where a road crosses over, only to look at

# ---------------- Where no board may stand, and the boards to all of it ----------------
func plan() -> void:
	var busy: Array = land._busy
	for e: Dictionary in land._d.exits:
		busy.append([e.at - 142, e.at + 142, 0])
	for r: Array in land._d.rests:
		busy.append([r[0] - 120, r[0] + 120, r[1]])
	for d: Array in land._d.decks:
		busy.append([d[0] - 6, d[1] + 6, 0])
	if land._d.toll > 0:
		busy.append([land._d.toll - 48, land._d.toll + 48, 0])
	for f: float in [0.14, 0.30, 0.46, 0.62, 0.78, 0.90]:
		var i := int(lerpf(land._open[0], land._open[1], f))
		if _cross.size() < 3 and busy.all(func(b: Array) -> bool: return i < b[0] - 40 or i > b[1] + 40) and not land._beside(land.on(i, 90.0)) and not land._beside(land.on(i, -90.0)):
			_cross.append(i)
	for i in _cross:
		busy.append([i - 8, i + 8, 0])
	for way: int in [1, -1]: # before pak.gd puts up its own
		for e: Dictionary in land._d.exits:
			var begins: int = e.at - way * 146
			land.arch(begins, way, [["EXIT   " + e.name, ""], ["KEEP RIGHT", ""]], [], land.GREEN, -PI / 4)
			busy.append([begins - 50, begins + 50, -way])
			land.board(begins - way * 320, way, [[e.name, "1 km"], ["NEXT EXIT", ""]], land.GREEN, 1)
			land.board(begins - way * 155, way, [[e.name, "500 m"], [SIGHTS[e.name], ""]], land.GREEN, 1)
		if land._d.toll > 0:
			land.board(land._d.toll - way * 383, way, [["TOLL PLAZA", "1 km"]], BLUE, 1)
			land.board(land._d.toll - way * 216, way, [["TOLL PLAZA", "500 m"], ["TOLL", "%d" % TOLL]], BLUE, 1)
			land.board(land._d.toll - way * 90, way, [["SLOW DOWN", "40"], ["STOP AT THE BAR", ""]], Color(0.55, 0.03, 0.02))
	for r: Array in land._d.rests:
		var way: int = -r[1]
		var name_: String = RESTS[land.place]
		land.board(r[0] - way * (120 + 320), way, [[name_, "1 km"], ["PETROL  FOOD  MASJID", ""]], BLUE, 1)
		land.board(r[0] - way * (120 + 155), way, [[name_, "500 m"], ["PETROL  FOOD  MASJID", ""]], BLUE, 1)
		land.board(r[0] - way * 122, way, [[name_, ""], ["KEEP RIGHT", ""]], BLUE, 3)

func build(of: Node3D) -> void:
	set_physics_process(land._d.toll > 0)
	var concrete: ShaderMaterial = Gfx._surface_mat(PALE, 0.4, 0.15, 0.10, 0.0, 0.8, 1.0, 0.1, true)
	for d: Array in land._d.decks:
		_bridge(of.line_of(), land._rail, d[0], d[1], 10)
	for s: Dictionary in land._spurs:
		var a := 0
		while a < s.bits.size():
			var b := a
			while b + 1 < s.bits.size() and s.bits[a] & 4 and s.bits[b + 1] & 4:
				b += 1
			if b > a:
				_bridge(s.line, s.rail, a, b, 0)
			a = b + 1
	land._commit("Deck", concrete, 1800.0, null, true)
	_noses()
	for i in _cross:
		_overpass(i)
	if land._d.toll > 0:
		_plaza(land._d.toll)
	for k in land._d.exits.size():
		_exit(land._d.exits[k], 5 * k)
	for k in land._d.rests.size():
		_rest(land._d.rests[k], land._spurs[5 * land._d.exits.size() + k])

# ---------------- Bridges ----------------
func _bridge(line: PackedVector3Array, off: PackedFloat32Array, a: int, b: int, step: int) -> void: # off: m to its rails; piers every `step` points, 0: one in the middle
	var g: Object = land._piece("Deck", line[(a + b) / 2].x, line[(a + b) / 2].z)
	for s: float in [1.0, -1.0]: # a low wall under the rail, its outside, the underside
		for q: Array in [[Vector3(s, s * 0.45, 0.42), Vector3(s, s * 0.12, 0.42)], [Vector3(s, s * 0.45, -1.3), Vector3(s, s * 0.45, 0.42)], [Vector3(s, s * 0.12, 0.42), Vector3(s, s * 0.12, -0.1)]]:
			land._ribbon(g, line, off, a, b, q[int(s < 0.0)], q[int(s > 0.0)])
	land._ribbon(g, line, off, a, b, Vector3(-1, -0.45, -1.3), Vector3(1, 0.45, -1.3))
	var parts := []
	for i in range(a + step / 2, b, step) if step else [(a + b) / 2]:
		var t: Transform3D = _along(line, i)
		var foot := clampf(line[i].y - land.ground(line[i]), 3.0, 40.0) + 2.5
		if step:
			parts.append([life._box(2.0 * off[i] - 1.0, 1.2, 1.6), t * life._at(0, -1.8, 0), PALE * 0.9])
			for x: float in [-0.6, 0.0, 0.6]:
				parts.append([life._pole(0.8, 0.8, foot, 10), t * life._at(x * off[i], -2.0 - foot * 0.5, 0), PALE * 0.85])
		else:
			for x: float in [-3.4, 3.4]:
				parts.append([life._pole(0.3, 0.3, foot, 8), t * life._at(x, -1.2 - foot * 0.5, 0), PALE * 0.85])
	for i: int in [a, b]: # where it begins
		parts.append([life._box(2.0 * off[i] + 0.8, 7.5, 1.2), _along(line, i) * life._at(0, -4.4, 0), PALE * 0.8])
	life._one(life._baked(parts), Transform3D.IDENTITY, 1500.0).name = "Piers"

func _along(line: PackedVector3Array, i: int) -> Transform3D: # +x: to its left, +z: on along it
	var l: Vector3 = land.left_of(line, i)
	return Transform3D(Basis(l, Vector3.UP, l.cross(Vector3.UP)), line[i])

func _noses() -> void: # a cushion before the rail where two roads part
	var d: PackedFloat32Array = land._part("NOSES")
	var parts := [[life._box(1.3, 0.95, 2.6), life._at(0, 0.45, 0), Color(0.62, 0.42, 0.02)]]
	for k in 3:
		parts.append([life._box(1.34, 0.22, 2.64), life._at(0, 0.18 + 0.3 * k, 0), Color(0.04, 0.04, 0.04)])
	var mesh: ArrayMesh = life._baked(parts)
	for k in range(0, d.size(), 4):
		var t := Transform3D(Basis(Vector3.UP, d[k + 3]), Vector3(d[k], d[k + 1], d[k + 2]))
		life._one(mesh, t, 700.0).name = "Nose"
		_hard(t, Vector3(1.3, 1.4, 2.6))

func _overpass(i: int) -> void:
	var t: Transform3D = land._facing(i, 0.0, 0.0, 1)
	var rail: float = land._rail[i]
	var parts := [[life._box(110.0, 1.1, 9.0), life._at(0, 7.6, 0), PALE]]
	for z: float in [-4.4, 4.4]:
		parts.append([life._box(110.0, 1.0, 0.25), life._at(0, 8.6, z), PALE * 1.1])
	for x: float in [-1.0, 0.0, 1.0]:
		for z: float in [-3.0, 3.0]:
			parts.append([life._box(0.5, 9.0, 0.8), life._at(x * (rail + 2.4), 2.6, z), PALE * 0.9])
	life._one(life._baked(parts), t, 1800.0).name = "Overpass"
	var soil := SurfaceTool.new() # the banks that carry the crossing road down
	soil.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s: float in [1.0, -1.0]:
		var out := func(x: float, z: float, y: float) -> Vector3:
			var p := t * Vector3(x * s, 0, z)
			return Vector3(p.x, t.origin.y + y if y > 0.0 else land.ground(p) - 1.0, p.z)
		var rim: Array[Vector3] = [out.call(34.0, -5.0, 7.9), out.call(34.0, 5.0, 7.9), out.call(150.0, 5.0, 0.3), out.call(150.0, -5.0, 0.3)]
		var foot: Array[Vector3] = [out.call(24.0, -20.0, -1.0), out.call(24.0, 20.0, -1.0), out.call(152.0, 8.0, -1.0), out.call(152.0, -8.0, -1.0)]
		for q: Array in [[rim[0], rim[1], rim[2], rim[3]], [rim[0], foot[0], foot[1], rim[1]], [rim[1], foot[1], foot[2], rim[2]], [rim[3], foot[3], foot[0], rim[0]]]:
			var n: Vector3 = (q[2] - q[0]).cross(q[1] - q[0]).normalized()
			var turn := n.y < 0.0
			soil.set_normal(n * (-1.0 if turn else 1.0))
			for e: int in [0, 2, 1, 0, 3, 2] if turn else [0, 1, 2, 0, 2, 3]:
				soil.add_vertex(q[e])
		for x in range(34, 150, 8):
			var q: Vector3 = out.call(x, 0.0, 1.0)
			life._block(Vector2(q.x, q.z), 20.0)
	life._one(soil.commit(), Transform3D.IDENTITY, 1800.0).material_override = land._earth(true)

# ---------------- Toll plaza ----------------
func _plaza(at: int) -> void:
	plaza = land._facing(at, 0.0, 0.0, 1)
	var wide: float = land._rail[at] + 1.6
	var green := Color(0.05, 0.22, 0.13)
	var parts := [[life._box(wide * 2.0, 1.3, 15.0), life._at(0, 7.4, 0), green], [life._box(wide * 2.0 + 0.6, 0.25, 15.6), life._at(0, 8.1, 0), PALE]]
	for z: float in [-5.5, 5.5]:
		parts.append([life._box(0.5, 8.0, 0.7), life._at(0, 3.0, z), PALE])
	var signs := []
	var arm: ArrayMesh = _arm()
	for way: float in [1.0, -1.0]: # north on the +x side, towards -z
		for k in LANES.size():
			var last := k == LANES.size() - 1
			var x: float = way * (26.9 if last else LANES[k] + 2.5) # the island right of this lane, for the last one up to the rail
			var size := 3.0 if last else 1.5
			parts.append([life._box(size, 0.25, 22.0), life._at(x, 0.12, 0), PALE * 0.9])
			for e: float in [-1.0, 1.0]: # striped cushions at its ends
				for j in 4:
					parts.append([life._box(minf(size, 1.3), 0.25, 1.4), life._at(x, 0.37 + 0.25 * j, e * 10.0), Color(0.62, 0.42, 0.02) if j % 2 else Color(0.04, 0.04, 0.04)])
				parts.append([life._box(0.45, 6.7, 0.45), life._at(x, 3.4, e * 5.5), PALE])
			parts.append([life._box(1.2, 1.2, 2.6), life._at(x, 0.85, 0), Color(0.05, 0.16, 0.34)]) # the booth
			parts.append([life._box(1.16, 0.95, 2.5), life._at(x, 1.92, 0), Color(0.03, 0.05, 0.06)])
			parts.append([life._box(1.5, 0.16, 3.0), life._at(x, 2.48, 0), PALE])
			_hard(plaza * life._at(x, 0, 0), Vector3(size, 3.0, 22.0))
			_lamp(plaza * life._at(way * LANES[k], 6.7, 0), 0.5, 6.0, 700.0)
			for s: float in [1.0, -1.0]: # over the lane: green for who may drive in, red for who comes the wrong way
				var there: Transform3D = life._at(way * LANES[k], 6.0, 7.6 * s, Vector3(0, 0.0 if s > 0.0 else PI, 0))
				signs.append([life._box(1.3, 1.3, 0.1), there, Color(0.02, 0.02, 0.02)])
				var mark := []
				if s == way:
					land._arrow(mark, Vector3(0, 0, 0.07), 0.8, PI, Color(0.05, 0.85, 0.20))
				else:
					for turn: float in [PI / 4, -PI / 4]:
						mark.append([life._box(0.16, 1.1, 0.03), life._at(0, 0, 0.07, Vector3(0, 0, turn)), Color(0.85, 0.05, 0.04)])
				for m: Array in mark:
					signs.append([m[0], there * m[1], m[2]])
			var b := Bar.new()
			b.x = way * LANES[k]
			b.way = way
			b.arm = Node3D.new()
			b.arm.transform = plaza * life._at(way * (LANES[k] + 1.75), 1.0, -way * HUT, Vector3(0, 0.0 if way > 0.0 else PI, 0)) # it points at the middle of the road
			var mi := MeshInstance3D.new()
			mi.mesh = arm
			mi.visibility_range_end = 500.0
			b.arm.add_child(mi)
			add_child(b.arm)
			bars.append(b)
	life._one(life._baked(parts), plaza, 1500.0).name = "Toll plaza"
	life._one(life._baked(signs), plaza, 600.0).name = "Toll lanes"
	for s: float in [1.0, -1.0]:
		life._words(plaza * life._at(0, 7.45, 7.56 * s, Vector3(0, 0.0 if s > 0.0 else PI, 0)), "ISLAMABAD  TOLL PLAZA", Vector2(24.0, 1.1), Color(1.0, 0.95, 0.8), green, 900.0)
		var office: Transform3D = plaza * life._at(s * (wide + 5.0), 0, 0)
		office.origin.y = maxf(land.ground(office.origin), plaza.origin.y - 2.0)
		life._one(life._baked([[life._box(6.0, 6.4, 12.0), life._at(0, 0.7, 0), Color(0.70, 0.66, 0.56)], [life._box(6.04, 1.1, 10.6), life._at(0, 2.3, 0), Color(0.05, 0.09, 0.11)], [life._box(6.6, 0.3, 12.6), life._at(0, 4.0, 0), PALE]]), office, 900.0).name = "Office"
		_glow(plaza * Vector3(s * 13.5, 6.0, 0), 30.0, 6.0)
	life._block(Vector2(plaza.origin.x, plaza.origin.z), 44.0)

func _glow(at: Vector3, reach: float, energy: float) -> void: # a light for the night
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = Color(1.0, 0.92, 0.78)
	light.light_energy = energy
	light.omni_range = reach
	light.distance_fade_enabled = true
	light.distance_fade_begin = 160.0
	light.visible = false
	add_child(light)
	_lights.append(light)

func _arm() -> ArrayMesh:
	var parts := [[life._box(0.3, 1.1, 0.3), life._at(0.05, -0.45, 0), Color(0.62, 0.42, 0.02)]]
	for j in 6:
		parts.append([life._box(0.57, 0.22, 0.07), life._at(-0.35 - 0.57 * j, 0, 0), Color(0.62, 0.05, 0.03) if j % 2 == 0 else Color(0.75, 0.75, 0.72)])
	parts.append([life._pole(0.38, 0.38, 0.1, 16), life._at(-1.75, 0, 0, Vector3(PI / 2, 0, 0)), Color(0.62, 0.03, 0.02)]) # no entry
	parts.append([life._box(0.5, 0.13, 0.12), life._at(-1.75, 0, 0), Color(0.85, 0.85, 0.82)])
	return life._baked(parts)

func _physics_process(delta: float) -> void:
	_told_t -= delta
	if _told_t < 0.0:
		told = ""
	var car: RigidBody3D = land._main.car
	var q := plaza.affine_inverse() * car.global_position
	if absf(q.z) > 300.0 or absf(q.x) > 40.0 or absf(q.y) > 6.0:
		for b in bars:
			b.up = false
			b.wait = 0.0
			if b.broken: # mended by the time one comes back
				b.broken = false
				b.arm.get_child(0).rotation = Vector3.ZERO
		return
	var nose: float = car.spec.hull.z
	var speed := car.linear_velocity.length()
	var others := [] # the traffic pays while it rolls through
	var traffic: Node = land._main.get_node_or_null("WayTraffic")
	if traffic:
		for v: Object in traffic.vehicles:
			var at: Vector3 = plaza.affine_inverse() * v.body.global_position
			if absf(at.z) < 24.0 and absf(at.y) < 6.0:
				others.append([at, v.half])
	for b in bars:
		var to := q.z * b.way + HUT # m from the car's middle on to the bar; below 0 it is behind
		var here := absf(q.x - b.x) < 2.4
		if b.broken:
			continue
		if here and to > 0.0 and to < nose + REACH and not b.up:
			if _told_t <= 0.0:
				told = "STOP AND PAY THE TOLL"
			b.wait = b.wait + delta if speed < SLOW else 0.0
			if b.wait > WAIT:
				b.up = true
				land._main.score = maxi(land._main.score - TOLL, 0)
				_tell("TOLL PAID  -%d   HAVE A SAFE JOURNEY" % TOLL, 4.0)
				land._main.sfx.one("gate")
		if here and absf(to) < nose + speed * delta and b.arm.get_child(0).rotation.z > -0.8: # through it, from either side
			b.broken = true
			b.arm.get_child(0).rotation = Vector3(0, 1.5 * signf(car.linear_velocity.dot(-plaza.basis.z)) * b.way, 0)
			land._main.score = maxi(land._main.score - FINE, 0)
			_tell("TOLL NOT PAID   FINE  %d" % FINE, 4.0)
			land._main.sfx.one("thud", -4.0, 1.4)
			continue
		if not here or to < -nose - 1.5 or to > nose + REACH + 4.0:
			b.up = false
			b.wait = 0.0
		var arm: Node3D = b.arm.get_child(0)
		var lift: bool = b.up or others.any(func(o: Array) -> bool: return absf(o[0].x - b.x) < 1.5 and o[0].z * b.way + HUT > -o[1] - 1.0 and o[0].z * b.way + HUT < o[1] + 8.0)
		arm.rotation.z = move_toward(arm.rotation.z, -LIFT if lift else 0.0, 2.2 * delta)

func _tell(what: String, secs: float) -> void:
	told = what
	_told_t = secs

# ---------------- Exits ----------------
func _sign(line: PackedVector3Array, i: int, on_: float, half: float, rows: Array, back: Color, arrow := 0, big := 1.2) -> void: # right of a spur for who drives along it (on_ 1) or back (-1)
	var t := _along(line, clampi(i, 1, line.size() - 2))
	if on_ > 0.0:
		t = t.rotated_local(Vector3.UP, PI)
	t = t * life._at((half + 2.4 + land.sign_size(rows, arrow, big).x * 0.5), 0, 0)
	land.sign_at(t, rows, back, arrow, Color.WHITE, big)

func _exit(e: Dictionary, first: int) -> void:
	var spurs: Array = land._spurs
	var road: Dictionary = spurs[first] # from beyond the motorway to the city
	var name_: String = e.name
	var to := {-1: land.toward(-1), 1: land.toward(1)}
	var here: String = land.road_name()
	for way: int in [1, -1]:
		for k in range(first + 1, first + 5): # left of the motorway behind and before the crossroad, then right; their lines begin at the motorway
			var v: int = [1, 1, -1, -1][k - first - 1]
			if v != -way:
				continue
			var s: Dictionary = spurs[k]
			var after := (k - first - 1) % 2 == 0 # behind the crossroad for who drives north
			if after == (way > 0): # one drives up here: against its points
				_sign(s.line, s.line.size() - 30, -1.0, s.half[-30], [[to[way], ""], [here, ""]], BLUE, 1)
			else:
				_sign(s.line, 78, 1.0, s.half[78], [["SPEED LIMIT", "60"]], BLUE)
				_sign(s.line, s.line.size() - 14, 1.0, s.half[-14], [[name_, ""], [SIGHTS[name_], ""]], land.GREEN, 3 if v == e.side else 2) # to the other side it goes over the bridge
	var line: PackedVector3Array = road.line
	var over := 34 # its point over the middle of the motorway: 104 m from its beginning
	var near := over + 32
	_sign(line, near + 14, -1.0, 5.0, [[to[-e.side], ""], [here, ""]], BLUE, 3)
	_sign(line, near + 24, -1.0, 5.0, [[to[e.side], ""], [here, ""]], BLUE, 1)
	_sign(line, over - 18, -1.0, 5.0, [[to[e.side], ""], [here, ""]], BLUE, 2)
	_sign(line, near + 20, 1.0, 5.0, [["WELCOME TO", ""], [name_, ""]], land.GREEN)
	_sight(name_, Transform3D(Basis(Vector3.UP, e.face), e.sight), e.size)

# What a city is known for, on a square of 2 r x 2 r m, its front to +z.
func _sight(name_: String, t: Transform3D, r: float) -> void:
	var parts := []
	var stone := Color(0.50, 0.43, 0.32)
	match name_:
		"TAXILA": # the great stupa, round it small ones and the walls of what were cells of monks
			parts += [[life._pole(17.0, 16.5, 2.4, 28), life._at(0, 1.2, -4), stone], [life._pole(13.2, 12.8, 3.4, 28), life._at(0, 4.0, -4), stone * 0.9]]
			var dome := _dome(12.0, 9.0)
			parts.append([dome, life._at(0, 5.6, -4), stone * 1.05])
			for k in 4: # steps up to it
				var side: Transform3D = life._at(0, 0, -4) * life._at(0, 0, 0, Vector3(0, k * PI / 2, 0))
				for j in 5:
					parts.append([life._box(5.0, 0.5, 1.0), side * life._at(0, 0.25 + 0.48 * j, 20.6 - j), stone * 0.95])
			for k in 14:
				var a := (k + 0.5) * TAU / 14.0
				if absf(cos(a)) < 0.97 or cos(a) < 0.0:
					var at: Transform3D = life._at(sin(a) * 24.0, 0, -4 + cos(a) * 24.0)
					parts.append([life._box(4.0, 1.2, 4.0), at * life._at(0, 0.6, 0), stone * 0.85])
					parts.append([_dome(1.5, 1.3 if k % 3 else 0.7), at * life._at(0, 1.2, 0), stone])
			for k in 9: # cells
				for z: float in [-r + 1.5]:
					parts.append([life._box(0.7, _rng.randf_range(0.8, 2.0), 5.0), life._at(-r + 4.0 + k * (2.0 * r - 8.0) / 8.0, 0.6, z + 2.5), stone * 0.8])
			parts.append([life._box(2.0 * r - 6.0, 1.9, 0.8), life._at(0, 0.9, -r + 1.5), stone * 0.8])
			_hard(t * life._at(0, 0, -4), Vector3(28.0, 8.0, 28.0))
			_hard(t * life._at(0, 0, -r + 3.5), Vector3(2.0 * r - 6.0, 2.0, 5.0))
		"HASAN ABDAL": # white and gold in the middle of the water, arcades round it
			var white := Color(0.80, 0.78, 0.72)
			var gold := Color(0.75, 0.48, 0.08)
			parts += [[life._box(44.0, 0.5, 44.0), life._at(0, 0.25, -6), Color(0.60, 0.58, 0.52)], [life._box(30.0, 0.1, 30.0), life._at(0, 0.52, -6), Color(0.03, 0.20, 0.20)], [life._box(4.0, 0.3, 14.0), life._at(0, 0.6, 5), white]]
			parts += [[life._box(12.0, 6.0, 12.0), life._at(0, 3.4, -6), white], [life._box(12.8, 0.5, 12.8), life._at(0, 6.5, -6), gold], [life._box(8.0, 3.0, 8.0), life._at(0, 8.0, -6), white], [life._box(8.6, 0.4, 8.6), life._at(0, 9.6, -6), gold], [_dome(3.4, 3.6), life._at(0, 9.8, -6), gold], [life._pole(0.1, 0.02, 2.0, 6), life._at(0, 14.2, -6), gold]]
			for x: float in [-1.0, 1.0]:
				for z: float in [-1.0, 1.0]:
					parts += [[life._pole(0.9, 0.9, 1.6, 8), life._at(x * 5.2, 7.5, -6 + z * 5.2), white], [_dome(1.1, 1.2), life._at(x * 5.2, 8.3, -6 + z * 5.2), gold]]
			for side in 4: # its windows, and the arcade
				var f: Transform3D = life._at(0, 0, -6) * life._at(0, 0, 0, Vector3(0, side * PI / 2, 0))
				for x: float in [-3.6, 0.0, 3.6]:
					parts.append([life._box(1.7, 3.0, 0.1), f * life._at(x, 2.4, 6.0), Color(0.05, 0.05, 0.05)])
				parts += [[life._box(52.0, 1.0, 4.0), f * life._at(0, 4.7, 24.0), gold], [life._box(52.0, 0.4, 4.4), f * life._at(0, 5.3, 24.0), white]]
				if side:
					parts.append([life._box(52.0, 4.0, 0.4), f * life._at(0, 2.0, 25.8), white * 0.9])
				for k in 14:
					if side or absf(k - 6.5) > 1.0:
						parts.append([life._box(0.7, 4.2, 0.7), f * life._at(-24.7 + 3.8 * k, 2.1, 22.4), white])
				_hard(t * f * life._at(0, 0, 24.0), Vector3(52.0, 5.0, 4.0))
			parts += [[life._box(9.0, 8.5, 5.0), life._at(0, 4.2, 18.4), white], [life._box(4.0, 5.0, 5.1), life._at(0, 2.5, 18.4), Color(0.06, 0.05, 0.04)], [_dome(2.4, 2.6), life._at(0, 8.4, 18.4), gold]]
			parts.append([life._pole(0.16, 0.1, 17.0, 8), life._at(9.0, 8.5, 20.0), Color(0.80, 0.42, 0.03)])
			parts.append([life._box(3.4, 2.0, 0.05), life._at(10.8, 15.6, 20.0), Color(0.85, 0.42, 0.02)])
		"ATTOCK", "HARIPUR": # the fort on the river: walls with round towers, battlements, a gate
			var wall := Color(0.46, 0.35, 0.24)
			var w := r - 7.0
			for side in 4:
				var f: Transform3D = life._at(0, 0, 0, Vector3(0, side * PI / 2, 0))
				parts.append([life._box(2.0 * w, 8.0, 2.4), f * life._at(0, 4.0, w), wall])
				for k in int(2.0 * w / 2.2):
					parts.append([life._box(1.3, 1.1, 0.7), f * life._at(-w + 1.1 + 2.2 * k, 8.5, w + 0.85), wall * 1.08])
				for x: float in [-1.0, -0.34, 0.34] if side else [-1.0, -0.22, 0.22]:
					parts += [[life._pole(4.0, 3.4, 10.5, 14), f * life._at(x * w, 5.25, w), wall * 0.95], [life._pole(3.8, 3.8, 1.0, 14), f * life._at(x * w, 10.8, w), wall * 1.1]]
				_hard(t * f * life._at(0, 0, w), Vector3(2.0 * w + 7.0, 9.0, 7.4))
			parts += [[life._box(7.0, 10.0, 3.0), life._at(0, 5.0, w + 0.6), wall * 1.05], [life._box(3.8, 6.0, 3.1), life._at(0, 3.0, w + 0.65), Color(0.10, 0.06, 0.03)], [life._box(7.8, 0.5, 3.6), life._at(0, 10.2, w + 0.6), wall * 1.15]]
			for x: float in [-2.4, 2.4]:
				parts += [[life._pole(0.9, 0.9, 1.4, 8), life._at(x, 11.1, w + 0.6), wall * 1.1], [_dome(1.1, 1.2), life._at(x, 11.8, w + 0.6), wall * 1.2]]
			parts += [[life._box(18.0, 7.0, 12.0), life._at(-4, 3.5, -8), wall * 1.1], [life._box(10.0, 11.0, 9.0), life._at(12, 5.5, 4), wall], [_dome(3.6, 3.4), life._at(12, 11.0, 4), Color(0.70, 0.66, 0.58)]]
	life._one(life._baked(parts), t, 1600.0).name = "Sight"
	land.sign_at(t * life._at(r * 0.62, 0, r - 1.6), [[SIGHTS[name_], ""]], BROWN)

func _dome(r: float, h: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = h
	m.is_hemisphere = true
	m.radial_segments = 24 if r > 3.0 else 10
	m.rings = 8 if r > 3.0 else 4
	return m

# ---------------- Service areas ----------------
# u m on along a service area from its middle, v m to the right from the edge that is nearest to the motorway; +z looks back at it.
func _there(u: float, v: float, s: Dictionary) -> Transform3D:
	var line: PackedVector3Array = s.line
	var at := line.size() / 2 + u / STEP
	var i := clampi(floori(at), 0, line.size() - 2)
	var l: Vector3 = land.left_of(line, i)
	var p: Vector3 = line[i].lerp(line[i + 1], at - i) + l * (s.half[i] - v)
	return Transform3D(Basis(Vector3.UP.cross(l), Vector3.UP, l), p)

func _rest(r: Array, s: Dictionary) -> void:
	var name_: String = RESTS[land.place]
	var k := int(r[1] > 0)
	station(PUMPS[land.place], k, func(u: float, v: float) -> Transform3D: return _there(66.0 + u, v + 9.0, s))
	# a row of places to eat
	var row := _there(-56.0, 31.0, s)
	var parts := [[life._box(62.0, 0.3, 6.0), life._at(0, 0.12, 8.0), GREY * 1.3]]
	var flat := func(x: float, z: float) -> Vector2: return Vector2((row * Vector3(x, 0, z)).x, (row * Vector3(x, 0, z)).z)
	for j in SHOPS.size():
		var x := -24.0 + 12.0 * j
		var paint: Color = SHOPS[(j + k) % SHOPS.size()][1]
		var hue := Color(sqrt(paint.r), sqrt(paint.g), sqrt(paint.b)) # those of the houses are not linear
		var outline: PackedVector2Array = [flat.call(x + 6.0, 5.0), flat.call(x - 6.0, 5.0), flat.call(x - 6.0, -5.0), flat.call(x + 6.0, -5.0)]
		land._house(land._piece("Eats", row.origin.x, row.origin.z), outline, true, [2, 3, 2, 1][(j + k) % 4], row.origin.y - 0.62, _rng, SHOPS[(j + k) % SHOPS.size()][0], [hue, 0])
		for d: float in [-2.8, 2.8]: # tables before it
			parts += [[life._pole(0.55, 0.55, 0.05, 10), life._at(x + d, 1.0, 9.2), life.WOOD * 1.5], [life._pole(0.05, 0.05, 0.75, 6), life._at(x + d, 0.62, 9.2), IRON], [life._pole(1.5, 0.1, 0.6, 8), life._at(x + d, 2.7, 9.2), paint * 1.4], [life._pole(0.04, 0.04, 2.4, 5), life._at(x + d, 1.4, 9.2), GREY]]
			for f: float in [-0.95, 0.95]:
				parts.append([life._box(0.45, 0.5, 0.45), life._at(x + d + f, 0.5, 9.2), paint])
		_lamp(row * life._at(x, 3.0, 6.0), 8.0, 0.3, 500.0)
	for x: float in [-29.0, -18.0, -6.0, 6.0, 18.0, 29.0]: # green between the tables
		parts += [[life._box(1.5, 0.5, 0.7), life._at(x, 0.45, 10.2), Color(0.40, 0.20, 0.13)], [life._main_ball(0.55), life._at(x, 1.0, 10.2), Color(0.07, 0.17, 0.04)]]
	life._one(life._baked(parts), row, 1000.0).name = "Food%d" % k
	land._commit("Eats", land._front, 1200.0, null, true)
	_hard(row * life._at(0, 0, 2.6), Vector3(61.0, 4.0, 15.6))
	for x: float in [-17.0, 17.0]:
		_glow(row * Vector3(x, 4.6, 11.0), 24.0, 5.0)
	for u: float in [-112.0, -56.0, 0.0]: # lamps along the lane
		var at := _there(u, 0.9, s)
		life._one(life._baked([[life._pole(0.14, 0.09, 9.0, 6), life._at(0, 4.5, 0), GREY], [life._box(0.12, 0.12, 2.2), life._at(0, 8.9, -0.9), GREY]]), at, 500.0)
		_lamp(at * life._at(0, 8.8, -1.8), 0.4, 0.9, 700.0)
		_hard(at, Vector3(0.4, 5.0, 0.4))
	# the mosque
	var hall := _there(-104.0, 28.0, s)
	var white := Color(0.76, 0.75, 0.70)
	var teal := Color(0.08, 0.33, 0.28)
	parts = [[life._box(15.0, 5.0, 11.0), life._at(0, 2.5, 0), white], [life._box(15.5, 0.5, 11.5), life._at(0, 5.1, 0), teal], [life._pole(3.6, 3.6, 0.9, 20), life._at(0, 5.7, 0), white], [_dome(3.7, 3.9), life._at(0, 6.1, 0), teal], [life._pole(0.09, 0.02, 1.4, 6), life._at(0, 10.6, 0), Color(0.75, 0.52, 0.12)]]
	for x: float in [-4.8, 0.0, 4.8]:
		for z: float in [-5.5, 5.5]:
			parts.append([life._box(2.4, 3.2, 0.1), life._at(x, 1.7, z), Color(0.05, 0.09, 0.08)])
	for x: float in [-7.5, 7.5]:
		for z: float in [-3.2, 0.0, 3.2]:
			parts.append([life._box(0.1, 2.4, 1.6), life._at(x, 2.3, z), Color(0.05, 0.09, 0.08)])
	for x: float in [-1.0, 1.0]:
		parts += [[life._pole(0.8, 0.65, 13.0, 10), life._at(x * 7.9, 6.5, 5.6), white], [life._pole(1.1, 1.1, 0.3, 10), life._at(x * 7.9, 11.0, 5.6), teal], [_dome(0.8, 1.2), life._at(x * 7.9, 13.0, 5.6), teal]]
	life._one(life._baked(parts), hall, 1200.0).name = "Mosque%d" % k
	_hard(hall, Vector3(17.6, 5.0, 12.6))
	# parking: its lines, and who has stopped
	parts = []
	var bays := _there(-56.0, 13.5, s)
	for j in 21:
		parts.append([life._box(0.12, 0.02, 5.2), life._at(-30.0 + 3.0 * j, 0.012, 0), Color(0.62, 0.62, 0.60)])
	life._one(life._baked(parts), bays, 260.0).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var maker := Traffic.new() # only for its models
	maker._main = land._main
	for c: Array in [["sedan", 1], ["car", 4], ["saloon", 5], ["pickup", 9], ["fastback", 13], ["hybrid", 14], ["van", 18]]:
		var kind: Dictionary = Traffic.KINDS[c[0]]
		var bay: int = (c[1] + 3 * k) % 20
		var at: Transform3D = bays * life._at(-28.5 + 3.0 * bay, 0, 0, Vector3(0, PI if (bay + k) % 3 else 0.0, 0))
		life._one(maker._model(c[0], kind.paint[(bay + k) % kind.paint.size()]), at, 500.0)
		_hard(at * life._at(0, 0.15, 0), kind.size)
	maker.free()
	# its name, high up, for both directions
	var mast := _there(112.0, 33.0, s)
	life._one(life._baked([[life._box(0.5, 15.0, 0.5), life._at(-2.6, 7.5, 0), GREY], [life._box(0.5, 15.0, 0.5), life._at(2.6, 7.5, 0), GREY]]), mast * life._at(0, 0, 0, Vector3(0, PI / 2, 0)), 1500.0).name = "Mast%d" % k
	_hard(mast, Vector3(1.0, 5.0, 6.0))
	for turn: float in [PI / 2, -PI / 2]:
		life._words(mast * life._at(signf(turn) * 0.32, 12.8, 0, Vector3(0, turn, 0)), name_.replace(" REST", "\nREST"), Vector2(9.0, 4.2), Color(0.95, 0.92, 0.82), PUMPS[land.place][1], 1500.0)
