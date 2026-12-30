extends SceneTree
# The host's rules of a room, without a network: FREE ROAM starts at once and lets friends in and out; a race stays as strict as
# it was.   godot --headless --path . --script res://tests/room_test.gd

const Room := preload("res://scripts/room.gd")
const Tracks := preload("res://scripts/net_tracks.gd")
var ok := true
var room: Node

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _host(track: int) -> void: # a room with us in it
	room = Room.enter(self)
	room.set_physics_process(false)
	room.hosting = true
	room.me = 1
	room.players[1] = room._player("HOST", 9)
	room.set_track(track)

func _call(peer: int, token: int) -> int: # a phone says hi; its slot, 0 = sent away
	room._greet(peer, ["hi", Room.VERSION, "P%d" % peer, 0, token, 0])
	return room._slots.get(peer, 0)

func _say(peer: int, ready_for := 0, loaded := 0, car := 0, pin: Variant = Room.NO_PIN) -> void: # a guest's own account
	room._heard[peer] = room._heard.get(peer, 0) + 1
	room._hear(peer, room._slots[peer], ["me", room._heard[peer] + 1, car, ready_for, loaded, 0, 0, 0, 0, pin])

func _run() -> void:
	_host(Tracks.ROAM)
	_check(room.roaming() and room.can_start() and Tracks.map_of(Tracks.ROAM) == "open" and not Tracks.loops(Tracks.ROAM), "FREE ROAM: the host can start alone")
	_check(_call(11, 111) == 2 and _call(12, 222) == 3, "two friends come in")
	_say(11, 1)
	_check(room.players[2].ready and not room.players[3].ready and room.can_start(), "one is READY, the other is not: the host can start")
	room.start()
	_check(room.sky == Tracks.CLOCK and absi(room.go_at - Time.get_ticks_msec()) < 1000, "its day begins with the START")
	_check(room.phase == "race" and room.round_n == 1 and room.players[1].racing and not room.players[2].racing and not room.players[3].racing, "it starts at once, without a wait for loading")
	_say(11, 1, 0, 6)
	_say(12, 0, 0, 9)
	_check(room.players[2].racing and not room.players[3].racing, "who was READY comes along")
	_check(room.players[3].car == 9, "who still stands in the room can choose a car")
	_say(11, 1, 0, 10)
	_check(room.players[2].car == 6, "...on the road it stays")
	_check(room._quiet() == Room.QUIET_IDLE, "a map is loading: silence is no reason to throw anyone out")
	room.loaded()
	_say(11, 1, 1)
	_check(room._quiet() == Room.QUIET, "all have loaded: silence counts again")
	_check(_call(13, 333) == 4, "a friend comes in the middle of the drive")
	_say(13, 1)
	_check(room.players[4].racing and not room.players[4].loaded, "...and joins it")
	_say(13, 1, 1)
	room._until = 1
	room.finished(5)
	for i in 6:
		room._ticks = i
		room._lead()
	_check(room.phase == "race" and room.results.is_empty(), "no clock and no finish end it")

	_say(11, 1, 1, 0, Vector2i(300, -3150))
	_check(room.players[2].pin == Vector2i(300, -3150) and room.players[4].pin == Room.NO_PIN, "a pin gets to the host")
	_say(11, 1, 1, 0, "x")
	_check(room.players[2].pin == Vector2i(300, -3150), "junk is no pin")
	room.set_pin(Vector2i(5, 6))
	_check(room.players[1].pin == Vector2i(5, 6), "the host's own pin")

	room._gone(12)
	_check(room.count() == 3 and room.players[3].gone, "one leaves: three are left")
	_check(_call(14, 222) == 3 and not room.players[3].gone, "the same phone gets its place back")
	for i in 4:
		_check(_call(20 + i, 900 + i) == 5 + i, "place %d is taken" % (5 + i))
	_check(room.count() == 8 and _call(30, 999) == 0, "eight are full")
	room._gone(20)
	_check(_call(31, 998) == 5 and not room.players[5].gone and room.players[5].name == "P31" and room.players[5].pin == Room.NO_PIN, "the place of one who has gone is given away")
	_check(_call(32, 900) == 0, "...and he cannot take it back")

	# What a guest makes of it
	var list := [[1, "HOST", 9, 2 | 4, 0, 0, Vector2i(5, 6)], [2, "ME", 0, 2, 0, 0, Room.NO_PIN]]
	room = Room.enter(self)
	room.set_physics_process(false)
	room.track = Tracks.ROAM
	_check(room._copy(2, "ABCDE", "race", 1, list, []) and room.players[1].pin == Vector2i(5, 6) and room.me == 2, "a guest gets the pins")
	_check(room._quiet() == Room.QUIET_IDLE, "a guest is patient too while someone loads")
	list[1][3] = 2 | 4
	_check(room._copy(2, "ABCDE", "race", 1, list, []) and room._quiet() == Room.QUIET_HOST, "...and not after that")
	list[1][6] = "x"
	_check(not room._copy(2, "ABCDE", "race", 1, list, []), "a list with junk is refused")
	room.set_ready(true)
	_check(room._ready_for == 1, "JOIN means the drive that is on")

	for i in Tracks.NAMES.size():
		_check(Tracks.step(Tracks.step(i, 1), -1) == i and Tracks.roams(Tracks.step(i, 1)) == Tracks.roams(i), "%s: the arrows stay among %s" % [Tracks.NAMES[i], "the places" if Tracks.roams(i) else "the races"])
	_check(Tracks.NAMES.size() == Tracks.MAPS.size() and Tracks.MAPS.slice(Tracks.ROAM + 3) == load("res://scripts/net_roam.gd").CHAIN and Tracks.MAPS.slice(Tracks.ROAM + 4) == load("res://scripts/pak.gd").ORDER, "every place has its map")
	room.hosting = false # what the host says about the sky
	for say: Array in [["RAIN", 0, "RAIN"], [Tracks.CLOCK, 0, "RAIN"], [Tracks.CLOCK, Tracks.ROAM + 10, Tracks.CLOCK], [7, 0, Tracks.CLOCK], ["PINK", 0, Tracks.CLOCK]]:
		list = [[1, "HOST", 9, 0, 0, 0, Room.NO_PIN], [2, "ME", 0, 0, 0, 0, Room.NO_PIN]]
		room._got(1, var_to_bytes(["room", room._heard.get(1, 0) + 1, 1, 2, "ABCDE", "lobby", 1, say[1], 0, list, [], 1, say[0]]))
		_check(room.sky == say[2], "the host says %s on %s: %s" % [say[0], Tracks.NAMES[say[1]], room.sky])
	list[1][3] = 2
	room._got(1, var_to_bytes(["room", 99, 1, 2, "ABCDE", "race", 2, Tracks.ROAM, -7200000, list, [], 1, Tracks.CLOCK]))
	_check(absi(room.go_at - Time.get_ticks_msec() + 7200000) < 1000, "who comes in after two hours gets the same clock")

	_host(0) # a race on VALLEY
	room.set_sky(Tracks.CLOCK)
	_check(room.sky == "DAY", "race: no clock")
	room.set_sky("FOG")
	_check(room.sky == "FOG", "race: the host chooses the sky")
	_check(not room.can_start(), "race: not alone")
	_call(11, 111)
	_check(not room.can_start(), "race: not before all are READY")
	_say(11, 1)
	room.start()
	_check(room.phase == "load" and room.players[2].racing, "race: waits until all have loaded")
	_check(_call(12, 222) == 0, "race: nobody comes in late")
	Room.drop()
	print("PASS" if ok else "FAIL")
	quit()
