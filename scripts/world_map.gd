extends CanvasLayer
# The map of the whole world, opened by a tap on the minimap: a tap sets the pin, which the friends of a FREE ROAM see too. Also
# draws over the road how far it is to the pins and the friends. North is on the left: the world is 28 km long and 2 km wide.
# The roads come from the data files, so a region that is not built yet is on the map too.

const Look := preload("res://scripts/look.gd")
const City := preload("res://scripts/city.gd")
const Desert := preload("res://scripts/desert.gd")
const Borders := preload("res://scripts/borders.gd")
const NetDrive := preload("res://scripts/net_drive.gd")
const NorthData := preload("res://scripts/north_data.gd")
const DesertData := preload("res://scripts/desert_data.gd")
const MountainData := preload("res://scripts/mountain_data.gd")
const Plan := City.Plan
const WORLD := Rect2(-1050, -26850, 2050, 27700) # x, z
const ZOOM := 1.6        # px per m, the closest
const SNAP := 22.0       # design px: a pin this near to a road goes onto it
const THERE := 40.0      # m: here the pin has done its work
const ROAD := Color(0.86, 0.89, 0.95)
const STREET := Color(1.0, 0.86, 0.6)
const DIRT := Color(0.78, 0.58, 0.36)
const LAND := [[-26850, Color(0.42, 0.31, 0.17)], [-22500, Color(0.42, 0.31, 0.17)], [-18000, Color(0.27, 0.27, 0.15)], [-15300, Color(0.36, 0.42, 0.47)],
	[-13200, Color(0.36, 0.42, 0.47)], [-11800, Color(0.25, 0.26, 0.25)], [-9400, Color(0.13, 0.24, 0.14)], [850, Color(0.13, 0.24, 0.14)]] # z, colour
const PLACES := [["DESERT", Vector2(100, -25900)], ["SEHRABAD", Vector2(-880, -25620)], ["LARKHAVEN", Vector2(-300, -3150)], ["BARFANI TOP", Vector2(-118, -14015)],
	["SHEESHA PASS", Vector2(88, -11864)], ["CHEENAR PASS", Vector2(-212, -9370)], ["VALLEY", Vector2(70, 0)], ["FALCON PEAK", Vector2(-800, -1650)]]

const ISB := preload("res://scripts/islamabad.gd") # Islamabad and the places north of it are a world of their own
const Pak := preload("res://scripts/pak.gd")
const Long := preload("res://scripts/long.gd") # LONG DRIVE: another one instead
const ISB_LAND := [[2600, Color(0.13, 0.23, 0.10)], [7400, Color(0.13, 0.23, 0.10)]]
const ISB_PLACES := [["FAISAL MASJID", Vector2(-1208, 6192)], ["FAISAL AVENUE", Vector2(-640, 6950)], ["DAMAN-E-KOH", Vector2(450, 5050)], ["PIR SOHAWA", Vector2(760, 2950)], ["F-7", Vector2(300, 6600)], ["E-7", Vector2(-250, 6280)]]

var pin := Vector2.INF   # x, z; INF = none
var marks := Control.new() # on the HUD
var _main: Node
var _world := WORLD
var _bands := LAND
var _places := PLACES
var _u := 1.0            # px per design unit
var _lines := []         # [points as on the map: (z, -x), colour, m wide]
var _centre := Vector2.ZERO
var _k := 1.0            # px per m
var _free := Rect2()     # the part of the screen that no button covers
var _land := Control.new()
var _over := Control.new()
var _list: VBoxContainer
var _unpin: Button
var _who := ""           # what _list was filled for
var _fingers := {}
var _down := Vector2.ZERO
var _moved := false      # this touch is no tap

func setup(m: Node) -> void:
	_main = m
	if m.own is ISB:
		_world = Rect2(ISB.Data.AT, Vector2(ISB.Data.SIZE) * ISB.Data.CELL)
		_bands = ISB_LAND
		_places = Long.TOWNS.filter(func(t: Array) -> bool: return t[2]).map(func(t: Array) -> Array: return [t[0], Long.spot(t[1])]) if ISB.long else ISB_PLACES.duplicate()
		var roads: Dictionary = Long.Real.ROADS if ISB.long else Pak.Places.ROADS
		for nm: String in roads:
			var r: Array = roads[nm]
			for i in range(0, r.size(), 2):
				_world = _world.expand(Vector2(r[i], r[i + 1]))
			if ISB.long:
				continue
			var k := r.size() / 4 * 2
			var exits: Array = Pak.Places.PLACES[nm].get("exits", [])
			for e: Dictionary in exits:
				_places.append([e.name, Vector2(e.sight.x, e.sight.z)])
			if not exits.any(func(e: Dictionary) -> bool: return e.name == Pak.Places.PLACES[nm].title): # HASAN ABDAL and ATTOCK are cities
				_places.append([Pak.Places.PLACES[nm].title, Vector2(r[k], r[k + 1])])
		_world = _world.grow(600.0)
		if ISB.long: # Babusar Top below the title
			_world = _world.grow_side(SIDE_RIGHT, 36000.0)
	_u = m._ui_size.y / 390.0
	layer = 9 # under the pause menu
	visible = false
	process_mode = PROCESS_MODE_ALWAYS
	marks.set_anchors_preset(Control.PRESET_FULL_RECT)
	marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marks.draw.connect(_draw_marks)
	m._hud.add_child(marks)
	m._hud.move_child(marks, 1) # under every button
	for c: Control in [_land, _over]:
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(c)
	_land.draw.connect(_draw_land)
	_land.gui_input.connect(_touch)
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.draw.connect(_draw_over)
	var margin := Look.margin(_u, 14.0)
	add_child(margin)
	var all := Control.new()
	all.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(all)
	var top := _row(all, Control.PRESET_TOP_LEFT)
	_button(top, "◀ BACK", 110.0, close)
	top.add_child(Look.label("MAP", 24, Look.TEXT, _u))
	var hint := Look.label("Tap to set a pin, drag to move", 14, Look.SUB, _u) # below, not beside: on a tablet the list is there
	hint.position.y = 50.0 * _u
	all.add_child(hint)
	var low := _row(all, Control.PRESET_BOTTOM_LEFT)
	_button(low, "–", 52.0, zoom.bind(0.5))
	_button(low, "+", 52.0, zoom.bind(2.0))
	_button(low, "ALL", 70.0, fit)
	_unpin = _button(all, "REMOVE PIN", 140.0, set_pin.bind(Vector2.INF))
	_unpin.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_unpin.position.y -= 54.0 * _u # above the others: on a tablet the list is beside them
	_list = VBoxContainer.new()
	_list.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_list.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_list.add_theme_constant_override("separation", roundi(5 * _u))
	all.add_child(_list)

func _row(to: Control, where: Control.LayoutPreset) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", roundi(10 * _u))
	r.set_anchors_and_offsets_preset(where)
	r.grow_vertical = Control.GROW_DIRECTION_BEGIN if where == Control.PRESET_BOTTOM_LEFT else Control.GROW_DIRECTION_END
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	to.add_child(r)
	return r

func _button(to: Control, text: String, wide: float, act: Callable) -> Button:
	var b := Look.button(text, 17, false, _u)
	b.custom_minimum_size = Vector2(wide, 44.0) * _u
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	b.pressed.connect(act)
	to.add_child(b)
	return b

# ---------------- Opening ----------------
func open() -> void:
	if _main.race and not _main.roam:
		return
	if _lines.is_empty():
		_roads()
	_who = "?"
	_fingers.clear()
	_moved = true
	visible = true
	_main._hud.visible = false
	get_tree().paused = _main.race == null # friends drive on
	_main.car.throttle_override = 0.0
	_main.car.brake_override = 0.0
	_main.car.steer_override = 0.0
	_fill_list()
	fit()

func close() -> void:
	if visible:
		visible = false
		_main._hud.visible = true
		get_tree().paused = false

func set_pin(q: Vector2) -> void:
	pin = q
	if _main.race and _main.roam:
		_main.race.set_pin(q)

func _process(_delta: float) -> void:
	marks.visible = _main.race == null or _main.roam
	marks.queue_redraw()
	if pin != Vector2.INF and _flat(_main.car.global_position).distance_to(pin) < THERE:
		set_pin(Vector2.INF)
	if visible:
		_unpin.visible = pin != Vector2.INF
		_over.queue_redraw()
		if Engine.get_process_frames() % 15 == 0:
			_fill_list()

func _fill_list() -> void:
	var all := friends()
	var now := str(all.map(func(f): return [f[0], f[3]]))
	if now != _who:
		_who = now
		for b in _list.get_children():
			_list.remove_child(b)
			b.queue_free()
		for f: Array in all:
			_button(_list, "", 190.0, func():
				_main.race.go_to(f[3])
				close())
	for i in all.size():
		_list.get_child(i).text = "GO TO %s  %s" % [all[i][0], how_far(_flat(all[i][1]))]
		_list.get_child(i).add_theme_color_override("font_color", all[i][2])

# ---------------- Who and where ----------------
func friends() -> Array: # [name, place, colour, slot] of everyone on the road with us
	if not (_main.race and _main.roam):
		return []
	return _main.race.ghosts.keys().filter(_main.race.here).map(func(s): return [_main.race._room.players[s].name, _main.race.ghosts[s].global_position, NetDrive.COLORS[s - 1], s])

func pins() -> Array: # [text, x and z, colour]
	var all := []
	if pin != Vector2.INF:
		all.append(["PIN", pin, NetDrive.COLORS[_main.race._room.me - 1] if _main.race and _main.roam else Look.YELLOW])
	for f: Array in friends():
		var at: Vector2i = _main.race._room.players[f[3]].pin
		if at != _main.race.Room.NO_PIN:
			all.append([f[0] + "'S PIN", Vector2(at), f[2]])
	return all

func dots() -> Array: # [x and z, colour] for the minimap
	return pins().map(func(p): return [p[1] - _origin(), p[2]]) + friends().map(func(f): return [_flat(f[1]), f[2]])

func how_far(q: Vector2) -> String:
	var d := _flat(_main.car.global_position).distance_to(q)
	return "%d m" % (roundi(d / 10.0) * 10) if d < 995.0 else "%.1f km" % (d / 1000.0)

func _origin() -> Vector2: # where the car's place counts from, see long.gd
	return Vector2(_main.own.origin.x, _main.own.origin.z) if _main.own is ISB else Vector2.ZERO

func _flat(p: Vector3) -> Vector2: # on the map
	return Vector2(p.x, p.z) + _origin()

# ---------------- The view ----------------
func to_map(q: Vector2) -> Vector2:
	return _free.get_center() + Vector2(q.y - _centre.y, _centre.x - q.x) * _k

func to_world(at: Vector2) -> Vector2:
	var d := (at - _free.get_center()) / _k
	return Vector2(_centre.x - d.y, _centre.y + d.x)

func fit() -> void: # the whole world
	var size := _land.get_viewport_rect().size
	var safe := Look.insets()
	_free = Rect2(Vector2(safe[0], 0), size - Vector2(safe[0] + safe[2] + (210.0 * _u if _list.get_child_count() else 0.0), 0))
	_centre = _world.get_center()
	_k = _least()
	_land.queue_redraw()

func _least() -> float:
	return minf((_free.size.x - 80.0 * _u) / _world.size.y, (_free.size.y - 130.0 * _u) / _world.size.x)

func zoom(by: float, about := Vector2.INF) -> void: # about a place on the screen; the buttons: the car, if it can be seen
	var car := _flat(_main.car.global_position)
	if about == Vector2.INF:
		about = _free.get_center()
		if by > 1.0 and _free.has_point(to_map(car)):
			_centre = car
	var q := to_world(about)
	_k = clampf(_k * by, _least(), ZOOM)
	_look(_centre + q - to_world(about))

func _look(q: Vector2) -> void:
	_centre = q.clamp(_world.position, _world.end) if _k > _least() * 1.01 else _world.get_center()
	_land.queue_redraw()

func _touch(e: InputEvent) -> void: # the first finger is a mouse too: taps and drags; two fingers zoom
	if e is InputEventScreenTouch:
		if e.pressed:
			_fingers[e.index] = e.position
		else:
			_fingers.erase(e.index)
		_moved = _moved or _fingers.size() > 1
	elif e is InputEventScreenDrag and _fingers.has(e.index):
		var was: Array = _fingers.values()
		_fingers[e.index] = e.position
		var now: Array = _fingers.values()
		if now.size() == 2 and was[0].distance_to(was[1]) > 1.0:
			var mid: Vector2 = (now[0] + now[1]) * 0.5
			zoom(now[0].distance_to(now[1]) / was[0].distance_to(was[1]), mid)
			_look(_centre + to_world((was[0] + was[1]) * 0.5) - to_world(mid))
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		zoom(1.25 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8, e.position)
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_down = e.position
			_moved = false
		elif not _moved:
			set_pin(_snap(to_world(e.position)))
	elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT and _fingers.size() < 2:
		if not _moved and e.position.distance_to(_down) > 9.0 * _u:
			_moved = true
			_look(_centre + to_world(_down) - to_world(e.position))
		elif _moved:
			_look(_centre + to_world(e.position - e.relative) - to_world(e.position))

func _snap(q: Vector2) -> Vector2:
	var at := Vector2(q.y, -q.x)
	var best := at
	var bd := SNAP * _u / _k
	for l: Array in _lines:
		for i in l[0].size() - 1:
			var p := Geometry2D.get_closest_point_to_segment(at, l[0][i], l[0][i + 1])
			if p.distance_to(at) < bd:
				bd = p.distance_to(at)
				best = p
	return Vector2(-best.y, best.x)

# ---------------- Roads ----------------
func _roads() -> void:
	if _main.own is ISB:
		var town := ISB.streets()
		for l in town:
			_line(l, 1 if l != town[-1] else 3, STREET if l != town[-1] else ROAD, 8.0)
		var roads: Dictionary = Long.Real.ROADS if ISB.long else Pak.Places.ROADS
		for nm: String in roads:
			_line(_points(PackedFloat32Array(roads[nm]), 2), 1, ROAD, 12.0)
		for l: Array in Long.Real.STREETS if ISB.long else Pak.Places.STREETS: # exits of the motorway, and the cities they lead to
			_line(_points(PackedFloat32Array(l), 2), 1, STREET, 8.0)
		return
	var ring := _points(preload("res://scripts/world_data.gd").pts(), 3)
	for d: Dictionary in City.LINKS:
		var p := ring[d.ring]
		var f := (ring[d.ring + 1] - p).normalized()
		var left := Vector2(f.y, -f.x)
		_line(City.curve(d, p, left * signf(left.dot(d.gate - p))).get_baked_points(), 8, STREET, 12.0)
	_line(_points(DesertData.line(), 4, Vector2(Desert.AT.x, Desert.AT.z)), 2, ROAD, 10.0, true)
	for s: Array in DesertData.streets():
		var a := PackedVector2Array()
		for i in s[1].size() / 3:
			a.append(Vector2(s[1][3 * i] + Desert.AT.x, s[1][3 * i + 2] + Desert.AT.z))
		_line(a, 1, STREET, 6.0)
	for l in _main.borders.map_lines:
		_line(l, 4, STREET, 12.0)
	_line(_points(NorthData.road(), 3), 4, ROAD, 11.0)
	_line(_points(MountainData.road(), 3), 4, ROAD, 9.0)
	_line(_points(MountainData.trail(), 3), 4, DIRT, 7.0)
	for i in Plan.COLS.size():
		for j in Plan.ROWS.size():
			var c: Vector2 = Plan.MID + Vector2(Plan.COLS[i], Plan.ROWS[j])
			if Plan.ew(i, j) != ".":
				_line(PackedVector2Array([c, Plan.MID + Vector2(Plan.COLS[i + 1], Plan.ROWS[j])]), 1, STREET, 9.0)
			if Plan.ns(i, j) != ".":
				_line(PackedVector2Array([c, Plan.MID + Vector2(Plan.COLS[i], Plan.ROWS[j + 1])]), 1, STREET, 9.0)
	_line(ring, 1, ROAD, 11.0, true)

static func _points(a: PackedFloat32Array, of: int, at := Vector2.ZERO) -> PackedVector2Array: # x, z and what else a data file has
	var out := PackedVector2Array()
	for i in a.size() / of:
		out.append(Vector2(a[of * i], a[of * i + 1]) + at)
	return out

func _line(pts: PackedVector2Array, every: int, colour: Color, wide: float, closed := false) -> void:
	var out := PackedVector2Array()
	for i in range(0, pts.size(), every):
		out.append(Vector2(pts[i].y, -pts[i].x))
	out.append(out[0] if closed else Vector2(pts[-1].y, -pts[-1].x))
	_lines.append([out, colour, wide])

# ---------------- Drawing ----------------
func _draw_land() -> void:
	var size := _land.size
	_land.draw_rect(Rect2(Vector2.ZERO, size), _bands[0][1])
	for i in _bands.size() - 1:
		var a := to_map(Vector2(0, _bands[i][0])).x
		var b := to_map(Vector2(0, _bands[i + 1][0])).x
		_land.draw_polygon(PackedVector2Array([Vector2(a, 0), Vector2(b, 0), Vector2(b, size.y), Vector2(a, size.y)]), PackedColorArray([_bands[i][1], _bands[i + 1][1], _bands[i + 1][1], _bands[i][1]]))
	var end := to_map(Vector2(0, _bands[-1][0])).x
	_land.draw_rect(Rect2(end, 0, maxf(size.x - end, 0.0), size.y), _bands[-1][1])
	_land.draw_set_transform_matrix(Transform2D(Vector2(_k, 0), Vector2(0, _k), _free.get_center() - Vector2(_centre.y, -_centre.x) * _k))
	for edge: bool in [true, false]: # a dark rim under all of them first
		for l: Array in _lines:
			_land.draw_polyline(l[0], Color(0, 0, 0, 0.55) if edge else l[1], maxf(l[2], (0.5 + l[2] * 0.07) * _u / _k) + (1.4 * _u / _k if edge else 0.0))
	_land.draw_set_transform_matrix(Transform2D.IDENTITY)
	var taken: Array[Rect2] = []
	for p: Array in _places:
		var size_px := roundi(13 * _u)
		var w := Look.font().get_string_size(p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		for dy: float in [-26.0, 38.0, -46.0, 58.0]:
			var box := Rect2(to_map(p[1]) + Vector2(-w * 0.5, dy * _u - size_px), Vector2(w, size_px * 1.2))
			if not taken.any(func(r): return r.intersects(box)):
				taken.append(box)
				_text(_land, box.position + Vector2(0, size_px), p[0], 13.0, Color(1, 1, 1, 0.85))
				break
	if _main.own is ISB:
		var w := Look.font().get_string_size(ISB.CREDIT, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(11 * _u)).x
		_text(_land, Vector2(_free.end.x - w - 14.0 * _u, size.y - 10.0 * _u), ISB.CREDIT, 11.0, Color(1, 1, 1, 0.8))

func _text(on: Control, at: Vector2, text: String, size: float, colour: Color) -> void:
	on.draw_string_outline(Look.font(), at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(size * _u), roundi(3 * _u), Color(0, 0, 0, 0.8))
	on.draw_string(Look.font(), at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(size * _u), colour)

func _diamond(on: Control, tip: Vector2, colour: Color, r: float) -> void: # a pin: its point is the place
	for d: Array in [[r * 1.25, Color.BLACK], [r, colour]]:
		var c := tip - Vector2(0, r * 1.6)
		on.draw_colored_polygon(PackedVector2Array([c + Vector2(0, d[0] * 1.5), c + Vector2(-d[0], 0), c - Vector2(0, d[0]), c + Vector2(d[0], 0)]), d[1])

func _draw_over() -> void:
	for p: Array in pins():
		_diamond(_over, to_map(p[1]), p[2], 8.0 * _u)
		_text(_over, to_map(p[1]) + Vector2(11, -8) * _u, how_far(p[1]), 12.0, p[2])
	for f: Array in friends():
		var at := to_map(_flat(f[1]))
		_over.draw_circle(at, 7.0 * _u, Color.BLACK)
		_over.draw_circle(at, 5.0 * _u, f[2])
		_text(_over, at + Vector2(9, 16) * _u, f[0], 12.0, f[2])
	var z: Vector3 = _main.car.global_basis.z
	var fo := Vector2(z.z, -z.x).normalized() * _u
	var sd := Vector2(-fo.y, fo.x)
	var c := to_map(_flat(_main.car.global_position))
	_over.draw_circle(c, 14.0 * _u, Color(0, 0, 0, 0.45))
	_over.draw_colored_polygon(PackedVector2Array([c + fo * 11.0, c - fo * 7.0 + sd * 7.0, c - fo * 3.5, c - fo * 7.0 - sd * 7.0]), Color(0.2, 1.0, 1.0))

func _draw_marks() -> void: # over the road: who and how far
	var cam: Camera3D = _main.cam
	for f: Array in friends():
		var at: Vector3 = f[1] + Vector3.UP * 2.1
		if not cam.is_position_behind(at):
			var near: bool = _main.car.global_position.distance_to(f[1]) < 60.0
			_mark(cam.unproject_position(at), f[0] if near else "%s  %s" % [f[0], how_far(_flat(f[1]))], f[2])
	for p: Array in pins():
		var at := Vector3(p[1].x - _origin().x, _main.car.global_position.y + 1.0, p[1].y - _origin().y) # shortcut: as high as the car; ask the ground there if it looks wrong on a slope
		if not cam.is_position_behind(at):
			var to := cam.unproject_position(at)
			_diamond(marks, to, p[2], 7.0 * _u)
			_mark(to - Vector2(0, 22) * _u, "%s  %s" % [p[0], how_far(p[1])], p[2])

func _mark(at: Vector2, text: String, colour: Color) -> void:
	var w := Look.font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(13 * _u)).x
	_text(marks, at - Vector2(w * 0.5, 4.0 * _u), text, 13.0, colour)
