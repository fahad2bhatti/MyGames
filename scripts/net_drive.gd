extends Node3D
# What every drive with other players has: their cars, our own state for them, and crashes. net_race.gd and net_roam.gd build on it.

const Room := preload("res://scripts/room.gd")
const Look := preload("res://scripts/look.gd")
const Ghost := preload("res://scripts/ghost_car.gd")
const NEAR := 230.0       # m: another car this close is drawn without delay. Losing the delay takes 2 s: at 60 m a fast car was there before, and sat 2 m inside the other
const COLORS := [Color("ff5a4d"), Color("4da3ff"), Color("ffd23d"), Color("6be36b"), Color("ff8ad8"), Color("ff9c3d"), Color("b48aff"), Color("ffffff")]

var ghosts := {}         # slot -> Ghost
var _main: Node
var _room: Node
var _t := 0.0            # ms of driving, the clock of the states we send
var _now := 0.0          # ms: the real clock as smooth as the physics steps, for crashes
var _ticks := 0
var _crash_at := 0.0

func _begin(m: Node) -> void:
	_main = m
	_room = Room.current
	_main.hour = hour()
	_room.state.connect(func(s: int, data: PackedByteArray):
		if ghosts.has(s) and ghosts[s].push(data, Time.get_ticks_msec(), _room.me):
			ghosts[s].visible = true)
	_main.car.bump = _bump

func _add(s: int) -> Node3D:
	var g := Ghost.new()
	g.tune = Ghost.Tuning.unpack(_room.players[s].look)
	g.spec = Ghost.Tuning.tuned(Ghost.spec_of(_room.players[s].car), g.tune)
	g.visible = false # until its first state
	add_child(g)
	ghosts[s] = g
	return g

func hour() -> float: # the same on every phone, whatever its own clock says: a drive begins at 8 in the morning
	if _room.sky == Room.Tracks.CLOCK:
		return fmod(8.0 + (Time.get_ticks_msec() - _room.go_at) / 60000.0 * 24.0 / _main.DAY, 24.0)
	return 0.5 if _room.sky == "NIGHT" else 10.0

func _passed() -> int: # gates
	return 0

func _region() -> int:
	return 0

func _physics_process(delta: float) -> void:
	_t += delta * 1000.0
	_ticks += 1
	var real := Time.get_ticks_usec() / 1000.0
	_now += delta * 1000.0
	_now = real if absf(_now - real) > 100.0 else lerpf(_now, real, 0.05)
	for g: Ghost in ghosts.values():
		g.live = g.global_position.distance_to(_main.car.global_position) < NEAR
	if _ticks % 3 == 0 and _room.phase == "race":
		var to := 0 # one car's sum fits a state: in turn, those we hit in the last second
		var hit := ghosts.keys().filter(func(s): return _now - ghosts[s].given_at < 1000.0)
		if not hit.is_empty():
			to = hit[_ticks / 3 % hit.size()]
		_room.send_state(Ghost.pack(int(_t), _main.car, _passed(), to, ghosts[to].given if to else Vector3.ZERO, _region()))

func _bump(state: PhysicsDirectBodyState3D) -> Array: # from car.gd
	var dv := Vector3.ZERO
	var yaw := 0.0
	for g: Ghost in ghosts.values():
		var h: Array = g.hit(state, _main.car, _now) if g.visible else []
		if h.is_empty():
			continue
		dv += h[0]
		yaw += h[1]
		if h[2] > 1.0 and _now - _crash_at > 200.0: # cars that lean on each other do not bang in every step
			_crash_at = _now
			_main.car.rail_hit.emit(h[3], maxf(h[2], 3.1)) # sound and sparks
	return [dv, yaw]
