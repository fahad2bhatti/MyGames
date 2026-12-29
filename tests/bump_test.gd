extends SceneTree
# Two phones, each with its own car and the other's as a ghost over a slow network: a crash must come out the same on both.
#   godot --headless --fixed-fps 60 --path . --script res://tests/bump_test.gd

const Car := preload("res://scripts/car.gd")
const Ghost := preload("res://scripts/ghost_car.gd")
const LATE := [25.0, 60.0] # ms a state is on its way, at random between these
var ok := true
var cars: Array = []
var ghosts: Array = [] # [i]: what phone i sees of the other car
var wire: Array = []   # [arrives, phone, state]
var got := [0.0, 0.0]  # m/s along the road the crash gave each car
var ms := 1000.0
var ticks := 0

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _start(kinds: Array, at: Array, speed: Array, yaw: Array) -> void:
	for n in cars + ghosts:
		n.queue_free()
	cars.clear()
	ghosts.clear()
	wire.clear()
	got = [0.0, 0.0]
	for i in 2:
		var c := Car.new()
		c.spec = Car.spec_of(kinds[i])
		root.add_child(c)
		c.collision_layer = 8 # the two real cars stand in for two phones: they must not touch
		c.collision_mask = 1
		c.global_transform = Transform3D(Basis(Vector3.UP, yaw[i]), at[i])
		cars.append(c)
		var g := Ghost.new()
		g.spec = Car.spec_of(kinds[1 - i])
		root.add_child(g)
		g.set_process(false)
		g.live = true
		g.delay = 0.0
		ghosts.append(g)
	await _go(40)
	for i in 2:
		cars[i].global_position += Vector3(0, 0, 5.0) # a jump, so the kick limit accepts the new speed
		cars[i].linear_velocity = cars[i].global_basis.z * speed[i]
		ghosts[i]._buf.clear() # where it stood before the jump
	wire.clear()
	await _go(8)
	for i in 2:
		var me: Node3D = cars[i]
		var g: Node3D = ghosts[i]
		me.bump = func(state: PhysicsDirectBodyState3D) -> Array:
			var h: Array = g.hit(state, me, ms)
			if h.is_empty():
				return [Vector3.ZERO, 0.0]
			got[i] += h[0].z
			return [h[0], h[1]]

func _go(frames: int) -> void:
	for f in frames:
		await physics_frame
		ms += 1000.0 / 60.0
		ticks += 1
		if ticks % 3 == 0:
			for i in 2:
				wire.append([ms + randf_range(LATE[0], LATE[1]), 1 - i, Ghost.pack(int(ms), cars[i], 0, 2 - i, ghosts[i].given)])
		for w in wire.filter(func(w): return w[0] <= ms):
			ghosts[w[1]].push(w[2], int(ms), w[1] + 1)
			wire.erase(w)
		for g in ghosts:
			g.advance(ms, 1.0 / 60.0)

func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)

func _low() -> bool: # on its wheels
	return cars.all(func(c): return c.global_basis.y.y > 0.95 and c.global_position.y < 0.6 and c.global_position.is_finite())

func _run() -> void:
	seed(3)
	var road := Node3D.new()
	road.name = "Road"
	root.add_child(road)
	var b := StaticBody3D.new()
	var s := CollisionShape3D.new()
	s.shape = WorldBoundaryShape3D.new()
	b.add_child(s)
	road.add_child(b)

	await _start([0, 0], [Vector3(0, 0.3, 0), Vector3(0, 0.3, 12)], [35.0, 25.0], [0.0, 0.0])
	await _go(90)
	var v := [cars[0].linear_velocity.z, cars[1].linear_velocity.z]
	_check(v[1] > v[0] and got[0] < -4.0 and got[1] > 4.0, "from behind, 126 into 90 km/h: the crash gives %+.1f and %+.1f m/s" % got)
	_check(absf(got[0] + got[1]) < 1.0, "what one loses the other gets, though only one phone may see them touch")
	var light: float = got[1]
	_check(cars[1].global_position.z - cars[0].global_position.z > 5.0 and _low(), "the cars do not end up in each other: %.1f m" % (cars[1].global_position.z - cars[0].global_position.z))

	await _start([0, 10], [Vector3(0, 0.3, 0), Vector3(0, 0.3, 12)], [35.0, 25.0], [0.0, 0.0])
	await _go(60)
	_check(got[1] > 1.0 and got[1] < light - 0.5 and got[0] < -light - 0.5, "a heavy car is pushed less: %+.1f and %+.1f m/s" % got)

	await _start([0, 3], [Vector3(-1.7, 0.3, 0), Vector3(1.7, 0.3, 0)], [40.0, 40.0], [0.15, -0.0])
	var near := INF
	var push := 0.0
	var speed := INF
	for f in 90:
		await _go(1)
		near = minf(near, cars[1].global_position.x - cars[0].global_position.x)
		push = maxf(push, cars[1].linear_velocity.x)
		speed = minf(speed, minf(_flat(cars[0].linear_velocity).length(), _flat(cars[1].linear_velocity).length()))
	_check(push > 1.0 and near > 1.6, "from the side: pushed over at %.1f m/s, never closer than %.1f m (the bodies are 2.2 m wide)" % [push, near])
	_check(speed > 30.0 and _low(), "...and both drive on, %.0f km/h at least" % (speed * 3.6))

	await _start([0, 0], [Vector3(-0.4, 0.3, 0), Vector3(0.4, 0.3, 30)], [30.0, 30.0], [0.0, PI])
	var high := 0.0
	var fast := 0.0
	for f in 120:
		await _go(1)
		for c in cars:
			high = maxf(high, c.global_position.y)
			if f > 40:
				fast = maxf(fast, c.linear_velocity.length())
	_check(high < 0.8 and fast < 25.0 and _low(), "head-on at 108 km/h each: nobody flies (%.1f m up, %.0f km/h after)" % [high, fast * 3.6])

	# MUSCLE GT: its body is 2.44 m long behind the middle and 2.46 m in front. It must touch where it is seen to touch, not sooner.
	await _start([6, 6], [Vector3(0, 0.3, 0), Vector3(0, 0.3, 12)], [0.0, 0.0], [0.0, 0.0])
	var still := PhysicsServer3D.body_get_direct_state(cars[0].get_rid())
	var meet: Array = [5.06, 4.76].map(func(d): return not ghosts[0]._touch(still, cars[0], ms, [cars[0].global_position + cars[0].global_basis.z * d, cars[0].quaternion, Vector3.ZERO], cars[0].global_basis.z * d).is_empty())
	_check(meet == [false, true], "bumpers meet where the bodies are: 16 cm apart, then 14 cm in: %s" % str(meet))

	# A corner of one into the tail of the other turns it round its own middle.
	await _start([0, 0], [Vector3(-1.4, 0.3, 0), Vector3(0, 0.3, 9)], [30.0, 15.0], [0.0, 0.0])
	var turn := 0.0
	for f in 60:
		await _go(1)
		turn = maxf(turn, absf(cars[1].global_basis.z.signed_angle_to(Vector3.BACK, Vector3.UP)))
	_check(turn > 0.03 and turn < 1.5, "a hit on the corner turns the car %.0f deg" % rad_to_deg(turn))

	# Put down on top of another car, and a phone that says nothing any more.
	await _start([0, 0], [Vector3(0, 0.3, 0), Vector3(0.3, 0.3, 1)], [0.0, 0.0], [0.0, 0.0])
	fast = 0.0
	for f in 240:
		await _go(1)
		for c in cars:
			fast = maxf(fast, c.linear_velocity.length())
	_check(fast < 6.0 and _low(), "one inside the other: they part gently, %.1f m/s at most, %.1f m apart" % [fast, _flat(cars[0].global_position - cars[1].global_position).length()])
	var state := PhysicsServer3D.body_get_direct_state(cars[0].get_rid())
	_check(ghosts[0].hit(state, cars[0], ms + 1000.0).is_empty(), "a phone silent for a second is not in the way")
	print("PASS" if ok else "FAIL")
	quit()
