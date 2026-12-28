extends Node
# The MULTIPLAYER and ROOM pages, built from menu.gd's parts, and what must happen in the menu when the room changes.

const Room := preload("res://scripts/room.gd")
const Net := preload("res://scripts/net.gd")
const Car := preload("res://scripts/car.gd")

var pages := {}          # "mp" and "room" -> Control
var host_btn: Button
var start_btn: Button    # START for the host, READY for a guest
var list: VBoxContainer  # rooms nearby
var _menu: CanvasLayer
var _finder: Node        # asks for rooms while the page is open
var _name: LineEdit
var _status: Label
var _title: Label
var _map: Label
var _laps: Button # the host presses it, the others read it
var _map_btns: Array[Button] = [] # only the host has them
var _grid: GridContainer
var _car: Label
var _note: Label
var _seen := ""          # what the lists show now

func setup(menu: CanvasLayer) -> void:
	_menu = menu
	pages = {mp = _build_find(), room = _build_room()}

func show_page(p: String) -> void:
	for k in pages:
		pages[k].visible = p == k
	_seen = ""
	if _finder:
		_finder.queue_free()
		_finder = null
	if p == "mp":
		_finder = Net.new()
		add_child(_finder)
		_finder.look(true)
		_name.text = Room.my_name()
		host_btn.grab_focus()
	elif p == "room":
		start_btn.grab_focus()

func _process(_delta: float) -> void:
	var r := Room.current
	if r and r.why != "":
		_status.text = r.why
		_menu.open("mp") # drops the room
	elif r and r.phase != "lobby" and r.entered != r.round_n and r.players[r.me].racing:
		r.entered = r.round_n
		_menu._drive("net", Room.Tracks.map_of(r.track))
	elif r and _menu.page == "" and _menu.main.race and r.phase == "race" and not r.players[r.me].racing:
		r.entered = 0
		_menu.open("room") # the map loaded too late for this race; or away so long that the place in FREE ROAM was given away
	elif r and _menu.page == "mp" and r.me: # let in
		_status.text = ""
		_menu.open("room")
	elif r and _menu.page == "room":
		_fill_room(r)
		if r.roaming() and _menu.main.regions:
			_menu.main.regions.ahead()
	elif _finder:
		_fill_list()

# ---------------- Find a room ----------------
func _head(col: BoxContainer, back: String, text: String) -> Array: # [row, title]
	var top: BoxContainer = _menu._stack(false, 10)
	col.add_child(top)
	var b: Button = _menu._button(back, 18)
	b.custom_minimum_size = Vector2(_menu._px(110), _menu._px(44))
	b.pressed.connect(func(): _menu._back())
	top.add_child(b)
	var l: Label = _menu._label(text, 24)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(l)
	return [top, l]

func _build_find() -> Control:
	var s: Array = _menu._screen([[Vector2(0.5, 1), Vector2(0.5, -0.6), 0.95]])
	var col: BoxContainer = _menu._stack(true, 12)
	s[1].add_child(col)
	var top: Array = _head(col, "◀ BACK", "MULTIPLAYER")
	top[0].add_child(_menu._label("Your name", 15, _menu.SUB))
	_name = LineEdit.new()
	_name.max_length = Room.NAME_MAX
	_name.custom_minimum_size.x = _menu._px(170)
	_name.add_theme_font_size_override("font_size", _menu._px(18))
	_name.add_theme_font_override("font", _menu.Look.font())
	for d: Array in [["normal", _menu.EDGE], ["focus", _menu.AMBER]]:
		_name.add_theme_stylebox_override(d[0], _menu._box(_menu.SLATE, d[1], 9))
	_name.text_changed.connect(Room.set_my_name)
	top[0].add_child(_name)
	var row: BoxContainer = _menu._stack(false, 12)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(row)
	var host: Array = _menu._card("HOST A ROOM", "Race or free roam, 2 to %d" % Room.MAX, true)
	host_btn = host[0]
	host_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN # a tall slab leans too far
	host_btn.custom_minimum_size.y = _menu._px(84)
	host_btn.pressed.connect(_host)
	row.add_child(host_btn)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _menu._box(_menu.SLATE, _menu.EDGE))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 1.8
	row.add_child(panel)
	var side: BoxContainer = _menu._stack(true, 8)
	panel.add_child(side)
	side.add_child(_menu._label("ROOMS NEARBY", 17))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(scroll)
	list = _menu._stack(true, 8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	_status = _menu._label("", 15, _menu.AMBER)
	col.add_child(_status)
	return s[0]

func _host() -> void:
	var r := Room.enter(get_tree())
	if r.start_host(Room.my_name(), Car.pick()):
		_status.text = ""
		_menu.open("room")
	else:
		Room.drop()
		_status.text = "Could not open a room. Close other copies of the game."

func join(address: String, port := Net.PORT) -> void:
	_status.text = "Joining..."
	if not Room.enter(get_tree()).join(address, Room.my_name(), Car.pick(), port):
		Room.drop()
		_status.text = "Could not connect"

func _fill_list() -> void:
	var rooms: Dictionary = _finder.found
	# The join button binds the IP. Refresh it on address changes, but ignore heartbeat times.
	var now := str(rooms.keys(), rooms.values().map(func(f): return [f[0], f[2]]))
	if now == _seen:
		return
	_seen = now
	for c in list.get_children():
		c.queue_free()
	if rooms.is_empty():
		var hint: Label = _menu._label("Searching...\nEveryone must be on the same Wi-Fi or on one phone's hotspot.", 15, _menu.SUB)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_child(hint)
	for code in rooms:
		var a: Array = rooms[code][2]
		var b: Button = _menu._button("%s    %d/%d%s" % [Room.clean(a[2]), a[3], Room.MAX, "" if a[4] else "    busy"], 19)
		b.custom_minimum_size.y = _menu._px(48)
		b.disabled = not a[4]
		b.pressed.connect(join.bind(rooms[code][0]))
		list.add_child(b)

# ---------------- In the room ----------------
func _build_room() -> Control:
	var s: Array = _menu._screen([[Vector2(0.5, 1), Vector2(0.5, -0.6), 0.95]])
	var col: BoxContainer = _menu._stack(true, 7)
	s[1].add_child(col)
	var top: Array = _head(col, "LEAVE", "ROOM")
	_title = top[1]
	_title.add_theme_font_size_override("font_size", _menu._px(19))
	for step: int in [-1, 1]:
		var b: Button = _menu._button("◀" if step < 0 else "▶", 18)
		b.custom_minimum_size = Vector2(_menu._px(52), _menu._px(44))
		b.pressed.connect(func(): Room.current.set_track(Room.current.track + step))
		top[0].add_child(b)
		_map_btns.append(b)
	_map = _menu._label("", 15, _menu.AMBER)
	_map.custom_minimum_size.x = _menu._px(180)
	_map.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top[0].add_child(_map)
	top[0].move_child(_map, _map_btns[1].get_index())
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side in ["h", "v"]:
		_grid.add_theme_constant_override(side + "_separation", _menu._px(5))
	col.add_child(_grid)
	_note = _menu._label("", 15, _menu.SUB)
	col.add_child(_note)
	var row: BoxContainer = _menu._stack(false, 10)
	col.add_child(row)
	for step: int in [-1, 1]:
		var b: Button = _menu._button("◀" if step < 0 else "▶", 20)
		b.custom_minimum_size = Vector2(_menu._px(52), _menu._px(52))
		b.pressed.connect(func():
			Car.set_pick(Car.next_pick(step))
			Room.current.set_car(Car.pick()))
		row.add_child(b)
	_car = _menu._label("", 20)
	_car.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_car.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(_car)
	row.move_child(_car, 1)
	_laps = _menu._button("", 18)
	_laps.custom_minimum_size = Vector2(_menu._px(120), _menu._px(52))
	_laps.pressed.connect(func():
		var r := Room.current
		r.set_laps(Room.LAPS[(Room.LAPS.find(r.laps) + 1) % Room.LAPS.size()]))
	row.add_child(_laps)
	start_btn = _menu._button("START", 24, true)
	start_btn.custom_minimum_size = Vector2(_menu._px(190), _menu._px(52))
	start_btn.pressed.connect(func():
		var r := Room.current
		if r.hosting:
			r.start()
		else:
			r.set_ready(not r.players[r.me].ready))
	row.add_child(start_btn)
	return s[0]

func _fill_room(r: Node) -> void:
	var now := str(r.players, r.phase, r.me, r.track, r.laps, Car.pick())
	if now == _seen:
		return
	_seen = now
	_title.text = "ROOM %s    %d/%d" % [r.code, r.players.size(), Room.MAX]
	_car.text = Car.CARS[Car.pick()].name
	_map.text = "MAP: " + Room.Tracks.NAMES[r.track]
	_laps.text = "LAPS: %d" % r.laps
	_laps.visible = Room.Tracks.loops(r.track)
	_laps.disabled = not r.hosting
	for b in _map_btns:
		b.visible = r.hosting
	for c in _grid.get_children():
		c.queue_free()
	var slots: Array = r.players.keys()
	slots.sort()
	for s in slots:
		var p: Dictionary = r.players[s]
		var line := PanelContainer.new()
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_theme_stylebox_override("panel", _menu._box(_menu.SLATE, _menu.AMBER if s == r.me else _menu.EDGE, 5))
		var h: BoxContainer = _menu._stack(false, 10)
		line.add_child(h)
		var who: Label = _menu._label("%s  ·  %s" % [p.name, Car.CARS[p.car].name], 14)
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		who.clip_text = true
		h.add_child(who)
		h.add_child(_menu._label("HOST" if s == 1 else ("READY" if p.ready else "..."), 14, _menu.AMBER if s == 1 or p.ready else _menu.SUB))
		_grid.add_child(line)
	if r.roaming() and not r.hosting and r.phase != "lobby":
		start_btn.text = "JOINING..." if r.players[r.me].ready else "JOIN"
		start_btn.disabled = false
		_note.text = "Your friends are on the road"
	elif r.hosting and r.roaming():
		start_btn.text = "START"
		start_btn.disabled = false
		_note.text = "No race: the whole map together. Friends can come in at any time"
	elif r.hosting:
		start_btn.text = "START"
		start_btn.disabled = not r.can_start()
		_note.text = "Waiting for friends to join" if r.players.size() < 2 else ("Everyone is ready" if r.can_start() else "Waiting for READY")
	else:
		start_btn.text = "NOT READY" if r.players[r.me].ready else "READY"
		start_btn.disabled = r.phase != "lobby"
		_note.text = "A race is running" if r.phase != "lobby" else "The whole map together: press READY to start with the host" if r.roaming() else "The host starts the race when everyone is ready"
