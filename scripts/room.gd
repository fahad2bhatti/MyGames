extends Node
# One multiplayer room: who is in it, ready, start, results. The host decides, guests get a copy. Sits on the tree root, because
# starting a race reloads the scene.
# FREE ROAM is a race without a wait, a clock or an end: its phase is "race" from START on, and friends come and go meanwhile.
# It mends itself: nothing is said only once. Host and guests send all they know, numbered, TELL times a second, so whatever
# gets lost the next one puts right; a phone that loses the host calls again and gets its place back by its token.

const Net := preload("res://scripts/net.gd")
const Car := preload("res://scripts/car.gd")
const Tuning := preload("res://scripts/tuning.gd")
const Tracks := preload("res://scripts/net_tracks.gd")

const VERSION := 17      # raise when messages or the race change: only equal versions play together
const MAX := 8
const LAPS := [1, 2, 3, 5] # the host's choice, on a track that comes back to its start
const NAME_MAX := 12
const LOAD_TIME := 60000 # ms a phone may take to load the map
const LAST_CALL := 60000 # ms the others get after the first finish
const COUNTDOWN := 4000  # ms from everyone loaded to GO
const RACE_MAX := 600000 # ms: a race that nobody finishes ends too
const DRIVE_MAX := 86400000 # ms, the longest FREE ROAM whose clock is still right
const TELL := 4          # a second
const QUIET := 10000     # ms of silence that ends a phone's race...
const QUIET_HOST := 5000 # ...that make a guest call the host again...
const RETRY := 8000      # ...for so long, once every...
const RETRY_ROAM := 60000 # ...or for so long: nobody waits for it in FREE ROAM
const RETRY_EVERY := 2500
const QUIET_IDLE := 60000 # ...and in the room or loading, when the whole game stands still
const NO_PIN := Vector2i.MAX
const NAME_FILE := "user://name.cfg"
const LETTERS := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

static var current: Node # the room we are in, or null

signal state(slot: int, data: PackedByteArray) # another car moved

var net := Net.new()
var hosting := false
var me := 0              # my slot, 1 = host; 0 until the host let me in
var code := ""
var phase := "lobby"     # "lobby", "load", "race"
var players := {}        # slot -> {name, car, look (upgrades, see tuning.gd), ready, racing, loaded, gone, time, pin}; time in ms, 0 = not finished; pin: x and z on the map
var results: Array = []  # [slot, name, ms] in finishing order, 0 ms = did not finish
var round_n := 0         # races started
var track := 0           # of Tracks.NAMES, the host picks it
var laps := 1            # of LAPS, the host too
var sky := "DAY"         # of Tracks.skies(track), the host too
var go_at := 0           # our clock at GO, or at the START of a FREE ROAM; 0 = not known yet
var entered := 0         # the last race whose map we loaded (net_menu.gd)
var why := ""            # set when the room is over for us
var _name := ""
var _car := 0
var _look := 0
var _slots := {}         # host: peer -> slot
var _rtt := {}           # host: peer -> quickest round trip, ms
var _token := randi()    # guest: proves to the host that it is us again
var _tokens := {}        # host: slot -> token
var _seq := 0            # number of our last message
var _heard := {}         # peer -> number of its last message: an older one that comes late is dropped
var _ready_for := 0      # guest: the race we are ready for, the one we have loaded, and our time in _done_in
var _loaded := 0
var _done_in := 0
var _done_ms := 0
var _pin := NO_PIN
var _host_t := 0         # guest: the host's clock in its last message, and ours when it came
var _host_at := 0
var _address := ""
var _port := 0
var _lost := 0           # guest: our clock when the host went silent, 0 = connected
var _tried := 0
var _until := 0          # host: end of the wait for loading, or of the race
var _fresh := {}         # host: states to pass on
var _ticks := 0

static func enter(tree: SceneTree) -> Node:
	drop()
	current = load("res://scripts/room.gd").new()
	tree.root.add_child(current)
	return current

static func drop() -> void:
	if current:
		current.leave()
		current.queue_free()
		current = null

static func my_name() -> String:
	var c := ConfigFile.new()
	c.load(NAME_FILE)
	return clean(c.get_value("player", "name", "DRIVER"))

static func set_my_name(n: String) -> void:
	var c := ConfigFile.new()
	c.set_value("player", "name", clean(n))
	c.save(NAME_FILE)

static func clean(n: Variant) -> String:
	var s := str(n).strip_edges().strip_escapes().left(NAME_MAX)
	return s if s != "" else "DRIVER"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(net)
	net.came.connect(_came)
	net.gone.connect(_gone)
	net.got.connect(_got)

# ---------------- What the menu and the race call ----------------
func start_host(player_name: String, car: int) -> bool:
	if not net.host(MAX - 1):
		return false
	hosting = true
	me = 1
	for i in 5:
		code += LETTERS[randi() % LETTERS.length()]
	players[1] = _player(player_name, car, _my_look(car))
	net.about = func(): return [code + str(track), VERSION, players[1].name, count(), (phase == "lobby" or roaming()) and count() < MAX]
	return true

func join(address: String, player_name: String, car: int, port := Net.PORT) -> bool:
	_name = player_name
	_car = car
	_look = _my_look(car)
	_address = address
	_port = port
	return net.join(address, port)

func set_ready(on: bool) -> void:
	_ready_for = (round_n + 1 if phase == "lobby" else round_n) if on else 0
	_tell()

func set_car(i: int) -> void:
	_car = i
	_look = _my_look(i)
	if hosting:
		players[1].merge({car = i, look = _look}, true)
	_tell()

func _my_look(car: int) -> int:
	return Tuning.pack(Tuning.of(car))

func set_track(i: int) -> void:
	if hosting and phase == "lobby":
		var other := Tracks.roams(i) != roaming()
		track = posmod(i, Tracks.NAMES.size())
		if other:
			sky = Tracks.skies(track)[0]
		_tell()

func set_sky(to: String) -> void:
	if hosting and phase == "lobby" and to in Tracks.skies(track):
		sky = to
		_tell()

func set_laps(n: int) -> void:
	if hosting and phase == "lobby" and n in LAPS:
		laps = n
		_tell()

func roaming() -> bool:
	return Tracks.roams(track)

func count() -> int: # who is here
	return players.values().filter(func(p): return not p.gone).size()

func set_pin(at: Vector2i) -> void:
	_pin = at
	if hosting:
		players[1].pin = at
	_tell()

func loaded() -> void:
	_loaded = round_n
	if hosting:
		players[1].loaded = true
	_tell()

func finished(ms: int) -> void:
	_done_in = round_n
	_done_ms = ms
	if hosting:
		_finish(1, ms)
	_tell()

func leave() -> void:
	if hosting:
		for i in 3: # ahead of the goodbye of close(): what comes in one go with that is lost on the other side
			for peer in _slots:
				net.send(peer, var_to_bytes(["no", "The host left"]), false)
			net.flush()
			OS.delay_msec(40)
	net.close()

func away() -> bool: # the host is not answering, we are calling it
	return _lost > 0

func can_start() -> bool:
	return hosting and phase == "lobby" and (roaming() or players.size() > 1 and players.keys().all(func(s): return s == 1 or players[s].ready))

func start() -> void:
	if not can_start():
		return
	for p in players.values():
		p.merge({racing = not roaming(), loaded = false, time = 0, pin = NO_PIN}, true)
	round_n += 1
	if roaming(): # who is READY for this one gets on the road by _hear()
		players[1].racing = true
		phase = "race"
		go_at = Time.get_ticks_msec()
		_tell()
		return
	phase = "load"
	go_at = 0
	_until = Time.get_ticks_msec() + LOAD_TIME
	_tell()

func send_state(data: PackedByteArray) -> void:
	if hosting:
		_fresh[1] = data
	else:
		net.send(1, data, false)

# ---------------- Both ways, again and again ----------------
func _quiet() -> int: # ms of silence we bear: a phone that loads the map stands still
	if phase != "race" or players.values().any(func(p): return p.racing and not p.loaded and not p.gone):
		return QUIET_IDLE
	return QUIET if hosting else QUIET_HOST

func _tell() -> void:
	net.patience(_quiet())
	_seq += 1
	var now := Time.get_ticks_msec()
	if not hosting:
		if me:
			net.send(1, var_to_bytes(["me", _seq, _car, _ready_for, _loaded, _done_in, _done_ms, _host_t + now - _host_at, _look, _pin]), false)
		return
	var list := []
	for s in players:
		var p: Dictionary = players[s]
		list.append([s, p.name, p.car, int(p.ready) | int(p.racing) << 1 | int(p.loaded) << 2 | int(p.gone) << 3, p.time, p.look, p.pin])
	for peer in _slots:
		var to_go: int = go_at - now - mini(_rtt.get(peer, 0), 1000) / 2 if phase == "race" else 0
		net.send(peer, var_to_bytes(["room", _seq, now, _slots[peer], code, phase, round_n, track, to_go, list, results, laps, sky]), false)

func _physics_process(_delta: float) -> void:
	_ticks += 1
	if _ticks % (Engine.physics_ticks_per_second / TELL) == 0:
		_tell()
	if hosting:
		_lead()
	elif _lost:
		_call_again()

func _call_again() -> void:
	var now := Time.get_ticks_msec()
	if now - _lost > (RETRY_ROAM if roaming() else RETRY):
		why = "The host left"
	elif now - _tried > RETRY_EVERY:
		_tried = now
		net.close()
		_heard.clear()
		net.join(_address, _port)

func _came(_peer: int) -> void:
	if not hosting:
		net.send(1, var_to_bytes(["hi", VERSION, _name, _car, _token, _look]))

# ---------------- Host ----------------
func _player(n: Variant, car: Variant, look: int = 0) -> Dictionary:
	return {name = clean(n), car = Car.known(int(car)), look = Tuning.pack(Tuning.unpack(look)), ready = false, racing = false, loaded = false, gone = false, time = 0, pin = NO_PIN}

func _gone(peer: int) -> void:
	if not hosting:
		if why == "" and me == 0:
			why = "Could not connect"
		elif _lost == 0:
			_lost = Time.get_ticks_msec()
		return
	var slot: int = _slots.get(peer, 0)
	_forget(peer)
	if slot == 0:
		return
	if phase == "lobby":
		players.erase(slot)
		_tokens.erase(slot)
	else:
		players[slot].gone = true
	_tell()

func _forget(peer: int) -> void:
	_slots.erase(peer)
	_rtt.erase(peer)
	_heard.erase(peer)

func _greet(peer: int, m: Array) -> void:
	var no := ""
	var again = null # the slot it had
	if m.size() != 6 or m[0] != "hi" or not (m[1] is int and m[2] is String and m[3] is int and m[4] is int and m[5] is int) or m[1] != VERSION:
		no = "Update the game on both phones"
	else:
		again = _tokens.find_key(m[4])
		if again == null and phase != "lobby" and not roaming():
			no = "A race is running, try again soon"
		elif again == null and count() >= MAX:
			no = "The room is full"
	if no != "":
		net.send(peer, var_to_bytes(["no", no]))
		net.kick(peer)
		return
	if again != null:
		var old = _slots.find_key(again)
		if old != null: # we had not noticed yet that it was away
			_forget(old)
			net.kick(old)
		_slots[peer] = again
		players[again].gone = false
	else:
		var free := range(2, MAX + 1).filter(func(s): return not players.has(s) or players[s].gone)
		free.sort_custom(func(a, b): return int(players.has(a)) < int(players.has(b)) or players.has(a) == players.has(b) and a < b) # one who has gone may come back: his place last
		_slots[peer] = free[0]
		_tokens[free[0]] = m[4]
		players[free[0]] = _player(m[2], m[3], m[5])
	_tell()

# A guest's own account of itself.
func _hear(peer: int, slot: int, m: Array) -> void:
	if m.size() != 10 or m[0] != "me" or not m.slice(1, 9).all(func(v): return v is int) or not m[9] is Vector2i or m[1] <= _heard.get(peer, 0):
		return
	_heard[peer] = m[1]
	var now := Time.get_ticks_msec()
	if m[7] > 0 and m[7] <= now: # our own clock, back again with the time it lay there added
		_rtt[peer] = mini(now - m[7], _rtt.get(peer, 100000))
	var p: Dictionary = players[slot]
	var was := str(p)
	if phase == "lobby" or roaming() and not p.racing:
		p.car = Car.known(m[2])
		p.look = Tuning.pack(Tuning.unpack(m[8]))
		p.ready = m[3] == (round_n + 1 if phase == "lobby" else round_n)
		p.racing = p.ready and phase != "lobby"
	elif roaming():
		p.loaded = m[4] == round_n
		p.pin = m[9]
	elif phase == "load" and m[4] == round_n:
		p.loaded = true
	elif phase == "race" and m[5] == round_n:
		_finish(slot, m[6])
	if str(p) != was:
		_tell()

func _finish(slot: int, ms: int) -> void:
	var p: Dictionary = players[slot]
	var now := Time.get_ticks_msec()
	if phase == "race" and p.racing and p.time == 0 and ms > 0 and ms < now - go_at + 3000:
		p.time = ms
		_until = mini(_until, now + LAST_CALL)

func _lead() -> void:
	if _ticks % 3 == 0 and not _fresh.is_empty(): # 20 a second
		var b := PackedByteArray([0])
		for s in _fresh:
			b.append(s)
			b.append_array(_fresh[s])
		_fresh.clear()
		for peer in _slots:
			net.send(peer, b, false)
	if roaming():
		return
	var now := Time.get_ticks_msec()
	var here := players.values().filter(func(p): return p.racing and not p.gone)
	if phase == "load" and (here.all(func(p): return p.loaded) or (now > _until and players[1].loaded)):
		for p in players.values():
			p.racing = p.racing and p.loaded
		phase = "race"
		go_at = now + COUNTDOWN
		_until = go_at + RACE_MAX * (laps if Tracks.loops(track) else 1)
		_tell()
	elif phase == "race" and (here.all(func(p): return p.time > 0) or now > _until):
		var order := players.keys().filter(func(s): return players[s].racing)
		order.sort_custom(func(a, b): return (players[a].time if players[a].time else INF) < (players[b].time if players[b].time else INF))
		results = order.map(func(s): return [s, players[s].name, players[s].time])
		phase = "lobby"
		for s in players.keys():
			if players[s].gone:
				players.erase(s)
				_tokens.erase(s)
			else:
				players[s].merge({ready = false, racing = false}, true)
		_tell()

# ---------------- Packets: from other phones, so every field is checked ----------------
func _got(peer: int, data: PackedByteArray) -> void:
	var slot: int = _slots.get(peer, 0)
	if hosting and slot and data.size() == 46: # Ghost.SIZE; a message is never that short with its text
		if phase == "race":
			_fresh[slot] = data
			state.emit(slot, data)
		return
	if not hosting and not data.is_empty() and data.size() % 47 == 1 and data[0] == 0:
		for at in range(1, data.size(), 47):
			if data[at] != me:
				state.emit(data[at], data.slice(at + 1, at + 47))
		return
	var m = bytes_to_var(data) if data.size() >= 8 and data.size() % 4 == 0 else null
	if not m is Array or m.is_empty() or not m[0] is String:
		return
	if hosting:
		if slot == 0:
			_greet(peer, m)
		else:
			_hear(peer, slot, m)
		return
	match m:
		["no", var reason] when reason is String:
			why = reason.left(60)
		["room", var n, var t, var slot_n, var c, var ph, var rn, var tr, var to_go, var ps, var res, var lp, var sk] when [n, t, slot_n, rn, tr, to_go, lp].all(func(v): return v is int) and c is String and ph in ["lobby", "load", "race"] and ps is Array and res is Array and lp in LAPS and sk is String:
			if n > _heard.get(1, 0) and tr >= 0 and tr < Tracks.NAMES.size() and sk in Tracks.skies(tr) and _copy(slot_n, c, ph, rn, ps, res):
				_heard[1] = n
				_host_t = t
				_host_at = Time.get_ticks_msec()
				_lost = 0
				track = tr
				laps = lp
				sky = sk
				if ph == "race": # a late packet can only put GO later, so the earliest is the best
					var at := _host_at + clampi(to_go, -DRIVE_MAX, COUNTDOWN)
					go_at = at if go_at == 0 else mini(go_at, at)

func _copy(slot: int, c: String, ph: String, n: int, ps: Array, res: Array) -> bool:
	var theirs := {}
	for p in ps:
		if not (p is Array and p.size() == 7 and p[6] is Vector2i and p[5] is int and p[0] is int and p[0] >= 1 and p[0] <= MAX and p[2] is int and p[3] is int and p[4] is int):
			return false
		theirs[p[0]] = _player(p[1], p[2], p[5])
		theirs[p[0]].merge({ready = p[3] & 1 > 0, racing = p[3] & 2 > 0, loaded = p[3] & 4 > 0, gone = p[3] & 8 > 0, time = maxi(p[4], 0), pin = p[6]}, true)
	for r in res:
		if not (r is Array and r.size() == 3 and r[0] is int and r[2] is int):
			return false
	if not theirs.has(slot):
		return false
	me = slot
	code = c.left(5)
	if ph == "load" or n != round_n:
		go_at = 0
	phase = ph
	round_n = n
	players = theirs
	results = res.slice(0, MAX).map(func(r): return [r[0], clean(r[1]), r[2]])
	net.patience(_quiet())
	return true
