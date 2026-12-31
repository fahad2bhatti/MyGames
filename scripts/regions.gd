extends Node
# The world has regions: home (the valley, FALCON PASS and the city), the northern road and the desert; and, not joined to them,
# Islamabad and the ten places north of it (pak.gd), each behind the next tunnel. A drive starts
# with one of them; in free drive the neighbours are built while the car is on the road, so that it drives on into them without
# a stop. The scripts of a region know nothing of this: they fill in a second main.gd that never enters the scene, on a thread
# of its own, and then its nodes move over to the real one, a few in every frame. main.gd's _enter() does the crossing; here is
# when it happens, and which region is seen and which one lives. Of the chain from Islamabad a place is built when the car comes
# near to its tunnel, and freed again when it is far behind: a phone could not hold them all.

const Gfx := preload("res://scripts/gfx.gd")
const Borders := preload("res://scripts/borders.gd")
const Islamabad := preload("res://scripts/islamabad.gd")
const Pak := preload("res://scripts/pak.gd")
const Long := preload("res://scripts/long.gd")
const NEXT := {open = ["north"], north = ["open", "desert"], desert = ["north"]}
const PER_MAP := ["_trk", "_trk_y", "_guard_face", "_gate", "_ring_mat", "valley", "city", "mountain", "north", "desert", "own"] # what main.gd knows of one
const SIGHT := {open = 700.0, north = 3200.0, desert = 3200.0} # m from its border: closer than this it can be seen from the next one
const TUNNEL := 400.0   # m from its border: the same for the chain from Islamabad, of which only the tunnel is seen
const SOON := 3000.0    # m from its border: here the next place of that chain is built; 36 s at 300 km/h
const PAST := 4000.0    # ...and here it is freed again
const PAST_LONG := 2800.0 # ...in LONG DRIVE, whose places are shorter: behind the haze
const OVER := 10.0      # m past a border: no going to and fro on it
const SLICE := 3000     # microseconds of a frame for moving nodes over
const LOT := 40         # nodes: a branch with more than this moves over bit by bit

var built := {}         # name -> what PER_MAP lists, and `nodes`
var want := ""          # one more to build, first and wherever the car is (net_roam.gd)
var slowest := 0.0      # ms the longest slice took, for the tests
var _main: Node
var _early: Resource
var _work: Build        # what is being built
var _shown := {}        # name -> 0 nothing of it, 1 its tunnels, 2 all
var _waste: Array[Node] = [] # of regions left behind: freed bit by bit
static var _left := []  # Builds of scenes that have gone
static var _ahead: Build # for the scene that is loaded next: begun on the page of a FREE ROAM room, or in the drive before

# One region in the making. An object of its own: a reload of the scene frees the node below, and the thread goes on. It knows
# nothing of the running game, which may be freed at any moment.
class Build extends RefCounted:
	const Gfx := preload("res://scripts/gfx.gd")
	var name := ""
	var high := Gfx.high() # GRAPHICS it is built for
	var thread := Thread.new()
	var other: Node     # the second main.gd
	var nodes := []     # what the region consists of
	var moves := []     # [node, its parent to be; null: main.gd]
	var points := []    # [node, its variable that has to point to the real main.gd]

	func run(traffic: bool) -> void: # on the thread; nothing here may touch a node that is in the scene
		Thread.set_thread_safety_checks_enabled(false)
		other._build_map()
		if other.north:
			other.north.life._sounds()
		if traffic:
			other._traffic(true)
			other.get_node("ValleyTraffic").prepare()
			other.city.get_node("Traffic").prepare()
		for n: Node in other.find_children("*", "", true, false):
			n.owner = null # whom a model file has given: it would complain when the branches are taken apart
			for v: String in ["_main", "main"]:
				if v in n and n.get(v) == other:
					points.append([n, v])
		nodes = other.get_children().filter(func(n: Node) -> bool: return n != other.sfx)
		for n: Node in nodes:
			steady(n, other)
			switch(n, "process_mode", false, Node.PROCESS_MODE_DISABLED)
			if n is Node3D:
				switch(n, "visible", false, false)
			other.remove_child(n)
			_unfold(n, null)

	func _unfold(n: Node, to: Node) -> void:
		moves.append([n, to])
		if n is CollisionObject3D or n.find_children("*", "", true, false).size() < LOT:
			return
		for c in n.get_children():
			n.remove_child(c)
			_unfold(c, n)

	func drop() -> void: # the second main.gd, and what has not moved out of it
		for m: Array in moves:
			m[0].free()
		other.cam.free()
		other.free()

	# A region whose scripts sleep keeps its ground: only what drives or lies about loose leaves the physics.
	# From Islamabad on the lands lie over each other where the road turns: there only the tunnels stay.
	static func steady(n: Node, of: Node) -> void:
		if of.own is Islamabad and n != of.own._ways:
			return
		for b: Node in [n] + n.find_children("*", "StaticBody3D", true, false):
			if b is StaticBody3D:
				b.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE

	static func switch(n: Node, what: String, on: bool, off_value: Variant) -> void: # off, or back to what it was
		if on:
			n.set(what, n.get_meta(what, n.get(what)))
			n.remove_meta(what)
		elif not n.has_meta(what):
			n.set_meta(what, n.get(what))
			n.set(what, off_value)

func _ready() -> void:
	if not get_tree().root.tree_exiting.is_connected(_end):
		get_tree().root.tree_exiting.connect(_end)

func start(main: Node) -> void: # with the region that main.gd has just built itself
	_main = main
	_keep(main.map_name, main, main.get_children())
	for n in built[main.map_name].nodes:
		Build.steady(n, main)
	if main.map_name in ["north", "desert"]:
		_early = load("res://assets/open_world.glb") # its large collision shapes would hold up a frame of the drive

func _keep(nm: String, from: Node, nodes: Array) -> void:
	built[nm] = {nodes = nodes}
	for v: String in PER_MAP:
		built[nm][v] = from.get(v)
	_shown[nm] = 2

# ---------------- Crossing ----------------
func _physics_process(_delta: float) -> void:
	var p: Vector3 = _main.car.global_position
	_main.borders.light(p)
	var to := _at(p)
	if to != _main.map_name and built.has(to):
		cross(to)
		p = _main.car.global_position
	for nm: String in built:
		var here: bool = nm == _main.map_name
		_show(nm, 2 if here else 3 if joined(nm, _main.map_name) else int(_far(nm, p) < TUNNEL) if chained(nm) else 2 * int(_far(nm, p) < SIGHT[nm]))
		var far: ShaderMaterial = built[nm]._ring_mat
		if far and not here and _shown[nm]: # weather.gd tends only the mountains of the region the car is in
			var look: Dictionary = _main.weather._look
			far.set_shader_parameter("dim", _main.weather.dim())
			far.set_shader_parameter("mist", look.get("mist", 0.0))
			far.set_shader_parameter("haze", _main._env.fog_light_color) # a clear desert sets its own below
	if _main.desert == null and _shown.get("desert", 0):
		built.desert.desert.light(_delta)

func cross(to: String) -> void: # into a region that is built
	var was: String = _main.map_name
	if to != was:
		var by: Vector3 = _main.own.origin if chained(was) else Vector3.ZERO
		_main._enter(to)
		_live(was, false)
		_live(to, true)
		if chained(to):
			by -= _main.own.origin
			_place()
		if by:
			_carry(by)
		if _main.own is Long: # should the game not live to the end of the drive
			_main.own.keep()

# LONG DRIVE: every place counts from an origin of its own. Here the others are put where they are seen from the one the car is in, and
# those that lie beside it in the open are solid, though their scripts sleep.
func _place() -> void:
	for nm: String in built:
		if not chained(nm):
			continue
		var land: Node3D = built[nm].own
		var to: Vector3 = land.origin - _main.own.origin
		var by: Vector3 = to - built[nm].get("at", Vector3.ZERO)
		built[nm].at = to
		for n: Node in _nodes(nm):
			if by and n is Node3D:
				n.position += by
			if land is Long and n != land._ways:
				for b: Node in n.find_children("*", "StaticBody3D", true, false):
					b.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE if joined(nm, _main.map_name) else CollisionObject3D.DISABLE_MODE_REMOVE
		if land._look.light:
			land._look.light.moved(to)
		if land is Long:
			land.moved(to, _main.own.origin)

func _carry(by: Vector3) -> void: # what goes along with the player into the numbers of the next place
	var car: RigidBody3D = _main.car
	jump(car, by, car.linear_velocity)
	car._prev_p += by
	_main.sfx._prev_p += by
	var traffic := _main.get_node_or_null("WayTraffic")
	if traffic:
		traffic.carry(by)

# Moves it by so much between two steps of the physics, and what is drawn between those steps moves along: with nothing but
# reset_physics_interpolation() the car, and with it the camera, would be one step further for one frame.
static func jump(n: Node3D, by: Vector3, speed: Vector3) -> void:
	var step := speed / Engine.physics_ticks_per_second
	n.global_position += by - step
	n.reset_physics_interpolation()
	n.global_position += step

static func joined(a: String, b: String) -> bool: # two places without a tunnel between them
	return a in Long.Real.PLACES and b in Long.Real.PLACES

static func chained(nm: String) -> bool: # one of the places from Islamabad to the north
	return nm == "islamabad" or nm in Pak.ORDER or nm in Long.Real.PLACES

static func beside(nm: String) -> Array: # where one can drive on to
	if not chained(nm):
		return NEXT.get(nm, [])
	var all: Array = ["islamabad"] + (Long.order() if Islamabad.long else Pak.ORDER)
	var i := all.find(nm)
	return all.slice(maxi(i - 1, 0), i) + all.slice(i + 1, i + 2)

static func of(p: Vector3) -> String:
	return "open" if p.z > Borders.BORDER[0] else "north" if p.z > Borders.BORDER[1] else "desert"

func _at(p: Vector3) -> String:
	if _main.own is Islamabad:
		var to: String = _main.own.next(p, OVER)
		return to if to else _main.map_name
	match _main.map_name:
		"open":
			return "north" if p.z < Borders.BORDER[0] - OVER else "open"
		"north":
			return "open" if p.z > Borders.BORDER[0] + OVER else "desert" if p.z < Borders.BORDER[1] - OVER else "north"
	return "north" if p.z > Borders.BORDER[1] + OVER else "desert"

func _far(nm: String, p: Vector3) -> float: # m from p to the region
	if chained(nm):
		return _main.own.to_border(p, nm)
	if nm == "desert":
		return p.z - Borders.BORDER[1]
	return Borders.BORDER[0] - p.z if nm == "open" else maxf(p.z - Borders.BORDER[0], Borders.BORDER[1] - p.z)

func _nodes(nm: String) -> Array:
	var all: Array = built[nm].nodes
	return (all + [_main.get_node_or_null("ValleyTraffic")] if nm == "open" else all).filter(func(n: Variant) -> bool: return is_instance_valid(n))

func _live(nm: String, on: bool) -> void:
	for n: Node in _nodes(nm):
		Build.switch(n, "process_mode", on, Node.PROCESS_MODE_DISABLED)

func _show(nm: String, how: int) -> void:
	if _shown[nm] == how:
		return
	_shown[nm] = how
	var ways: Node = built[nm].own._ways if chained(nm) else null
	for n: Node in _nodes(nm):
		if n is Node3D:
			Build.switch(n, "visible", how >= 2 or how == 1 and n == ways, false)
	if how and built[nm].own is Long:
		built[nm].own.wide(how == 2)

# ---------------- Building ----------------
func _process(_delta: float) -> void:
	for w: Build in _left:
		if not w.thread.is_alive():
			w.thread.wait_to_finish()
			w.drop()
			_left.erase(w)
			return
	if _ahead and not (_main.menu and _main.menu.visible): # a drive has begun
		if _main.roam and _work == null and not built.has(_ahead.name) and _ahead.high == Gfx.high():
			_work = _ahead
		else:
			_left.append(_ahead)
		_ahead = null
	if _work and _work.thread.is_started():
		if not _work.thread.is_alive():
			_work.thread.wait_to_finish()
			for p: Array in _work.points:
				p[0].set(p[1], _main)
	elif _work:
		_move()
	elif _main.roam and _left.is_empty() and _waste.is_empty():
		var p: Vector3 = _main.car.global_position
		var past := TUNNEL if chained(want) and not built.has(want) else PAST_LONG if Islamabad.long else PAST # out of sight is enough when a place far away is due
		for nm: String in built.keys(): # before the next one is built: never three of them in the memory
			if nm != _main.map_name and nm != want and chained(nm) and _far(nm, p) > past:
				_drop(nm)
				return
		for nm: String in [want] + beside(_main.map_name):
			if nm != "" and not built.has(nm) and (nm == want or not chained(nm) or _far(nm, p) < SOON):
				_work = _begin(nm)
				return
	if _waste:
		_sweep()

func _drop(nm: String) -> void:
	for other: String in built:
		if other != nm and chained(other):
			built[other].own.gate(nm, false)
	_waste.assign(_nodes(nm))
	built.erase(nm)
	_shown.erase(nm)

func _sweep() -> void: # from the last leaf up: a whole branch at once would hold up a frame
	var from := Time.get_ticks_usec()
	while _waste and Time.get_ticks_usec() - from < SLICE:
		var n: Node = _waste.back()
		if n.get_child_count():
			_waste.append(n.get_child(-1))
		else:
			_waste.pop_back()
			n.free()
	slowest = maxf(slowest, (Time.get_ticks_usec() - from) / 1000.0)

func _begin(nm: String) -> Build:
	var w := Build.new()
	w.name = nm
	w.other = _main.get_script().new()
	w.other.map_name = nm
	w.other.roam = true # only free drive builds neighbours: no checkpoint gate on their road
	w.other.sfx = _main.Sound.new() # some regions make their own sounds with it
	w.other.add_child(w.other.sfx)
	w.thread.start(w.run.bind(nm == "open" and _main.menu != null and _main.race == null and Gfx.traffic() > 0), Thread.PRIORITY_LOW)
	return w

func ahead() -> void: # net_menu.gd, every frame on the page of a FREE ROAM room: the way north is the first one a drive needs
	if _ahead == null and _work == null and _left.is_empty() and built.size() == 1: # with more regions here the memory is for them
		_ahead = _begin("north")

func _move() -> void:
	var from := Time.get_ticks_usec()
	while not _work.moves.is_empty() and Time.get_ticks_usec() - from < SLICE:
		var m: Array = _work.moves.pop_front()
		(m[1] if m[1] else _main).add_child(m[0])
	slowest = maxf(slowest, (Time.get_ticks_usec() - from) / 1000.0)
	if _work.moves.is_empty():
		_ready_now()

func _ready_now() -> void:
	var nm := _work.name
	_keep(nm, _work.other, _work.nodes.filter(func(n: Node) -> bool: return n.name != &"ValleyTraffic"))
	_shown[nm] = 0
	if built[nm].desert:
		built[nm].desert.dress()
	_work.drop()
	_work = null
	if chained(nm):
		_place()
	for other: String in built:
		if chained(nm) and other in beside(nm):
			built[nm].own.gate(other, true)
			built[other].own.gate(nm, true)
	for k in 2:
		if built.has(["open", "desert"][k]) and built.has("north"):
			_main.borders.open(k)
	if built.has("north") and built.has("desert"): # its mesas would stand on the northern road
		built.desert._ring_mat.set_shader_parameter("cut", Borders.BORDER[1])

func _exit_tree() -> void: # waiting for the thread here would stop the game: it needs the main thread to draw for it
	if _work and _work.thread.is_started():
		if _work.name == "north" and _ahead == null: # the next scene may go on with it
			_ahead = _work
		else:
			_left.append(_work)
	elif _work:
		_work.drop()

static func _end() -> void: # the game quits, after _exit_tree(): a thread that went on would run into scripts that are gone
	if _ahead:
		_left.append(_ahead)
	Gfx.ending = Semaphore.new()
	for ms in 3000:
		if Gfx.stopped or not _left.any(func(w: Build) -> bool: return w.thread.is_alive()):
			return
		RenderingServer.force_sync() # it may be waiting for an answer
		OS.delay_msec(1)
