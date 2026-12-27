extends "res://scripts/net_drive.gd"
# FREE ROAM: the players of a room drive the whole world together, driven by main.gd. No route, no clock, no end. Who comes into
# the room later joins on the road; names, distances and pins are drawn by world_map.gd.

const Regions := preload("res://scripts/regions.gd")
const APART := 10.0  # m between two cars at the start
const BEHIND := 14.0 # m behind a friend that GO TO puts the car

var goal := 0        # slot of the friend whose region is still being built
var _who := {}       # slot -> what his car was built from

func setup(m: Node) -> void:
	_begin(m)
	var at: Array = _main.city.start()
	var f := Vector3(at[1].x, 0, at[1].y)
	_main._set_car(at[0] + f * APART * (_room.me - 1), at[1], 0.0) # the street is free ahead: nobody lands on another
	_main._cam_ready = false
	_room.loaded()

func tick() -> void: # from main._race_update
	for s: int in ghosts.keys() + _room.players.keys():
		var p: Dictionary = _room.players.get(s, {})
		var who := "" if s == _room.me or p.is_empty() or p.gone or not p.racing else str(p.name, p.car, p.look)
		if who == _who.get(s, ""):
			continue
		if ghosts.has(s):
			ghosts[s].queue_free()
			ghosts.erase(s)
		_who[s] = who
		if who != "":
			_add(s)
	if goal:
		if not here(goal):
			goal = 0
		elif _main.regions.built.has(Regions.of(ghosts[goal].global_position)):
			_hop(ghosts[goal])
			goal = 0
	_main.regions.want = Regions.of(ghosts[goal].global_position) if goal else ""
	_main.lap_label.text = "RECONNECTING..." if _room.away() else "LOADING THE ROAD TO %s..." % _room.players[goal].name if goal else ""

func here(s: int) -> bool: # do we know where that friend is?
	return ghosts.has(s) and ghosts[s].visible

func go_to(s: int) -> void: # by world_map.gd; tick() does it as soon as that region is there
	goal = s

func set_pin(q: Vector2) -> void:
	_room.set_pin(Vector2i(q.round()) if q.is_finite() else Room.NO_PIN)

func _hop(g: Node3D) -> void:
	var f := Vector3(g.global_basis.z.x, 0, g.global_basis.z.z).normalized()
	var at := g.global_position - f * BEHIND
	var to := Regions.of(at)
	_main.regions.cross(to if _main.regions.built.has(to) else Regions.of(g.global_position)) # 14 m can be on the other side of a border
	var best := INF
	for i: int in _main._trk.size(): # with the height: on a mountain one bend lies over the other
		var d := at.distance_squared_to(Vector3(_main._trk[i].x, _main._trk_y[i], _main._trk[i].y))
		if d < best:
			best = d
			_main._hint = i
	_main._set_car(at, Vector2(f.x, f.z), 0.0)
	_main._respawn(Vector2(f.x, f.z))
