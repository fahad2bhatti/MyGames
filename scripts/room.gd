extends Node
# One multiplayer room: who is in it, ready, start, results. The host decides, guests get a copy. Sits on the tree root, because
# starting a race reloads the scene.

const Net := preload("res://scripts/net.gd")
const Car := preload("res://scripts/car.gd")

const VERSION := 2       # raise when messages or the race change: only equal versions play together
const MAX := 8
const NAME_MAX := 12
const LOAD_TIME := 60000 # ms a phone may take to load the map
const LAST_CALL := 60000 # ms the others get after the first finish
const COUNTDOWN := 4000  # ms from everyone loaded to GO
const QUIET := 10000     # ms of silence that ends a phone's race...
const QUIET_IDLE := 60000 # ...and in the room or loading, when the whole game stands still
const NAME_FILE := "user://name.cfg"
const LETTERS := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

static var current: Node # the room we are in, or null

signal state(slot: int, data: PackedByteArray) # another car moved

var net := Net.new()
var hosting := false
var me := 0              # my slot, 1 = host; 0 until the host let me in
var code := ""
var phase := "lobby"     # "lobby", "load", "race"
var players := {}        # slot -> {name, car, ready, racing, loaded, gone, time}; time in ms, 0 = not finished
var results: Array = []  # [slot, name, ms] in finishing order, 0 ms = did not finish
var round_n := 0         # races started
var go_at := 0           # our clock at GO, 0 = not known yet
var entered := 0         # the last race whose map we loaded (net_menu.gd)
var why := ""            # set when the room is over for us
var _name := ""
var _car := 0
var _slots := {}         # host: peer -> slot
var _rtt := {}           # host: peer -> quickest round trip, ms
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
		current.net.close()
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
	players[1] = _player(player_name, car)
	net.about = func(): return [code, VERSION, players[1].name, players.size(), phase == "lobby" and players.size() < MAX]
	return true

func join(address: String, player_name: String, car: int, port := Net.PORT) -> bool:
	_name = player_name
	_car = car
	return net.join(address, port)

func set_ready(on: bool) -> void:
	_ask(["ready", on])

func set_car(i: int) -> void:
	_car = i
	_ask(["car", i])

func loaded() -> void:
	_ask(["loaded"])

func finished(ms: int) -> void:
	_ask(["done", ms])

func can_start() -> bool:
	return hosting and phase == "lobby" and players.size() > 1 and players.keys().all(func(s): return s == 1 or players[s].ready)

func start() -> void:
	if not can_start():
		return
	for p in players.values():
		p.merge({racing = true, loaded = false, time = 0}, true)
	round_n += 1
	phase = "load"
	go_at = 0
	_until = Time.get_ticks_msec() + LOAD_TIME
	_tell()

func send_state(data: PackedByteArray) -> void:
	if hosting:
		_fresh[1] = data
	else:
		net.send(1, data, false)

# ---------------- Host ----------------
func _player(n: Variant, car: Variant) -> Dictionary:
	return {name = clean(n), car = clampi(int(car), 0, Car.CARS.size() - 1), ready = false, racing = false, loaded = false, gone = false, time = 0}

func _ask(m: Array) -> void: # a wish of mine: the host's own goes the same way as a guest's
	if hosting:
		_wish(1, m)
	elif me:
		net.send(1, var_to_bytes(m))

func _wish(slot: int, m: Array) -> void:
	var p: Dictionary = players[slot]
	match m:
		["ready", var on] when on is bool and phase == "lobby":
			p.ready = on
		["car", var i] when i is int and phase == "lobby":
			p.car = clampi(i, 0, Car.CARS.size() - 1)
		["loaded"] when phase == "load":
			p.loaded = true
		["done", var ms] when ms is int and phase == "race" and p.racing and p.time == 0 and ms > 0 and ms < Time.get_ticks_msec() - go_at + 3000:
			if players.values().all(func(o): return o.time == 0):
				_until = Time.get_ticks_msec() + LAST_CALL
			p.time = ms
		_:
			return
	_tell()

func _tell() -> void:
	net.patience(QUIET if phase == "race" else QUIET_IDLE)
	for peer in _slots:
		net.send(peer, var_to_bytes(["room", _slots[peer], code, phase, round_n, players, results]))

func _came(peer: int) -> void:
	if not hosting:
		net.send(1, var_to_bytes(["hi", VERSION, _name, _car]))

func _gone(peer: int) -> void:
	if not hosting:
		if why == "":
			why = "The host left" if me else "Could not connect"
		return
	var slot: int = _slots.get(peer, 0)
	_slots.erase(peer)
	_rtt.erase(peer)
	if slot == 0:
		return
	if phase == "lobby":
		players.erase(slot)
	else:
		players[slot].gone = true
	_tell()

func _greet(peer: int, m: Array) -> void:
	var no := ""
	if m.size() != 4 or m[0] != "hi" or not (m[1] is int and m[2] is String and m[3] is int) or m[1] != VERSION:
		no = "Update the game on both phones"
	elif phase != "lobby":
		no = "A race is running, try again soon"
	elif players.size() >= MAX:
		no = "The room is full"
	if no != "":
		net.send(peer, var_to_bytes(["no", no]))
		net.kick(peer)
		return
	for s in range(2, MAX + 1):
		if not players.has(s):
			_slots[peer] = s
			players[s] = _player(m[2], m[3])
			break
	_tell()

func _physics_process(_delta: float) -> void:
	if not hosting:
		return
	_ticks += 1
	if _ticks % 3 == 0 and not _fresh.is_empty(): # 20 a second
		var b := PackedByteArray([0])
		for s in _fresh:
			b.append(s)
			b.append_array(_fresh[s])
		_fresh.clear()
		for peer in _slots:
			net.send(peer, b, false)
	if _ticks % 30 == 0:
		for peer in _slots:
			net.send(peer, var_to_bytes(["ping", Time.get_ticks_msec()]))
	var now := Time.get_ticks_msec()
	var here := players.values().filter(func(p): return p.racing and not p.gone)
	if phase == "load" and (here.all(func(p): return p.loaded) or (now > _until and players[1].loaded)):
		for p in here:
			p.racing = p.loaded
		phase = "race"
		go_at = now + COUNTDOWN
		_until = 0
		_tell()
		for peer in _slots:
			net.send(peer, var_to_bytes(["go", COUNTDOWN - mini(_rtt.get(peer, 0), 1000) / 2]))
	elif phase == "race" and (here.all(func(p): return p.time > 0) or (_until and now > _until)):
		var order := players.keys().filter(func(s): return players[s].racing)
		order.sort_custom(func(a, b): return (players[a].time if players[a].time else INF) < (players[b].time if players[b].time else INF))
		results = order.map(func(s): return [s, players[s].name, players[s].time])
		phase = "lobby"
		for s in players.keys():
			if players[s].gone:
				players.erase(s)
			else:
				players[s].merge({ready = false, racing = false}, true)
		_tell()

# ---------------- Packets: from other phones, so every field is checked ----------------
func _got(peer: int, data: PackedByteArray) -> void:
	var slot: int = _slots.get(peer, 0)
	if hosting and slot and data.size() == 33: # Ghost.SIZE; a message is never that short with its text
		if phase == "race":
			_fresh[slot] = data
			state.emit(slot, data)
		return
	if not hosting and not data.is_empty() and data.size() % 34 == 1 and data[0] == 0:
		for at in range(1, data.size(), 34):
			if data[at] != me:
				state.emit(data[at], data.slice(at + 1, at + 34))
		return
	var m = bytes_to_var(data) if data.size() >= 8 and data.size() % 4 == 0 else null
	if not m is Array or m.is_empty() or not m[0] is String:
		return
	if hosting:
		if slot == 0:
			_greet(peer, m)
		elif m[0] == "pong" and m.size() == 2 and m[1] is int:
			_rtt[peer] = clampi(Time.get_ticks_msec() - m[1], 0, _rtt.get(peer, 100000))
		else:
			_wish(slot, m)
		return
	match m:
		["ping", var t]:
			net.send(1, var_to_bytes(["pong", t]))
		["no", var reason] when reason is String:
			why = reason.left(60)
		["go", var wait] when wait is int:
			go_at = Time.get_ticks_msec() + clampi(wait, 0, COUNTDOWN)
		["room", var slot_n, var c, var ph, var n, var ps, var res] when slot_n is int and c is String and ph in ["lobby", "load", "race"] and n is int and ps is Dictionary and res is Array:
			_copy(slot_n, c, ph, n, ps, res)

func _copy(slot: int, c: String, ph: String, n: int, ps: Dictionary, res: Array) -> void:
	var mine := {}
	for s in ps:
		var p = ps[s]
		if not (s is int and s >= 1 and s <= MAX and p is Dictionary and p.get("car") is int and p.get("time") is int):
			return
		mine[s] = _player(p.get("name"), p.car)
		for k in ["ready", "racing", "loaded", "gone"]:
			mine[s][k] = p.get(k) == true
		mine[s].time = maxi(p.time, 0)
	for r in res:
		if not (r is Array and r.size() == 3 and r[0] is int and r[2] is int):
			return
	if not mine.has(slot):
		return
	me = slot
	code = c.left(5)
	if ph == "load":
		go_at = 0
	phase = ph
	round_n = n
	players = mine
	results = res.slice(0, MAX).map(func(r): return [r[0], clean(r[1]), r[2]])
	net.patience(QUIET if phase == "race" else QUIET_IDLE)
