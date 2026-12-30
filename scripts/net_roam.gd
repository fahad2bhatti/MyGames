extends "res://scripts/net_drive.gd"
# FREE ROAM: the players of a room drive the whole world together, driven by main.gd: the one round Larkhaven, or the road from
# Islamabad to the north; the host chooses where it begins. No route, no time limit, no end. Who comes into
# the room later joins on the road; names, distances and pins are drawn by world_map.gd.

const Regions := preload("res://scripts/regions.gd")
const APART := 14.0  # m between two cars at the start: more than twice the 6 m between the points of the desert's road
const BEHIND := 14.0 # m behind a friend that GO TO puts the car
const CHAIN := ["islamabad", "motorway", "hasan", "attock", "murree", "nathia", "abbott", "naran", "babusar", "hunza", "passu"] # these lie over each other: a car says where it is, 1 = the first

var goal := 0        # slot of the friend whose region is still being built
var _who := {}       # slot -> what his car was built from

func setup(m: Node) -> void:
	_begin(m)
	if _room.me > 1: # the road is free ahead: nobody lands on another
		var f: Vector3 = _main.car.global_basis.z
		var d := Vector2(f.x, f.z).normalized()
		_main._set_car(_main.car.global_position + Vector3(d.x, 0, d.y) * APART * (_room.me - 1) - Vector3.UP * 0.75, d, 0.0)
		if _main.city == null: # that road may bend and climb
			_main._respawn(d)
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
		elif _main.regions.built.has(_where(ghosts[goal])):
			_hop(ghosts[goal])
			goal = 0
	_main.regions.want = _where(ghosts[goal]) if goal else ""
	_main.lap_label.text = "RECONNECTING..." if _room.away() else "LOADING THE ROAD TO %s..." % _room.players[goal].name if goal else ""

func _region() -> int:
	return CHAIN.find(_main.map_name) + 1

func _where(g: Node3D) -> String:
	return CHAIN[mini(g.region, CHAIN.size()) - 1] if g.region else Regions.of(g.global_position)

func here(s: int) -> bool: # do we know where that friend is?
	return ghosts.has(s) and ghosts[s].visible

func go_to(s: int) -> void: # by world_map.gd; tick() does it as soon as that region is there
	goal = s

func set_pin(q: Vector2) -> void:
	_room.set_pin(Vector2i(q.round()) if q.is_finite() else Room.NO_PIN)

func _hop(g: Node3D) -> void:
	var f := Vector3(g.global_basis.z.x, 0, g.global_basis.z.z).normalized()
	var at := g.global_position - f * BEHIND
	var to := _where(g) if g.region else Regions.of(at)
	_main.regions.cross(to if _main.regions.built.has(to) else _where(g)) # 14 m can be on the other side of a border
	var best := INF
	for i: int in _main._trk.size(): # with the height: on a mountain one bend lies over the other
		var d := at.distance_squared_to(Vector3(_main._trk[i].x, _main._trk_y[i], _main._trk[i].y))
		if d < best:
			best = d
			_main._hint = i
	_main._set_car(at, Vector2(f.x, f.z), 0.0)
	_main._respawn(Vector2(f.x, f.z))
