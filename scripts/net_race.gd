extends Node3D
# One multiplayer race on the valley road, driven by main.gd: the grid, the other cars, countdown, position and results.

const Room := preload("res://scripts/room.gd")
const Ghost := preload("res://scripts/ghost_car.gd")
const GATES := 7           # 4.6 km: the road is a loop of 8, so start and finish are two places and the route never overlaps
const START_AT := 2        # road sample of the start line, just ahead of the first row
const GREEN := Color(0.25, 0.9, 0.4)
const GATE_REACH := 10.0  # m: the whole road between the rails, so nobody has to turn round for a missed gate
const COLORS := [Color("ff5a4d"), Color("4da3ff"), Color("ffd23d"), Color("6be36b"), Color("ff8ad8"), Color("ff9c3d"), Color("b48aff"), Color("ffffff")]

var ghosts := {}         # slot -> Ghost
var _main: Node
var _room: Node
var _t := 0.0            # ms of driving, the clock of the states we send
var _ticks := 0
var _big: Label
var _ui := CanvasLayer.new()
var _done := 0           # my time
var _shown := false
var _route := PackedVector2Array() # start to finish, on the map
var _loop := PackedVector2Array()  # the rest of the road
var _mid := Vector2.ZERO           # world point in the middle of the map
var _scale := 1.0                  # map pixels per m

func setup(m: Node) -> void:
	_main = m
	_room = Room.current
	var grid: Array = _room.players.keys().filter(func(s): return _room.players[s].racing)
	grid.sort()
	var at := grid.find(_room.me)
	_main._put_car(posmod(-2 * (at / 2), _main._trk.size()), 3.0 if at % 2 else -3.0, 0.0, 0.0)
	for s in grid:
		if s != _room.me:
			var g := Ghost.new()
			g.spec = Ghost.spec_of(_room.players[s].car)
			g.visible = false # until its first state
			add_child(g)
			g.label(_room.players[s].name)
			ghosts[s] = g
	_room.state.connect(func(s: int, data: PackedByteArray):
		if ghosts.has(s) and ghosts[s].push(data, Time.get_ticks_msec()):
			ghosts[s].visible = true)
	_arch(START_AT, "START", GREEN)
	_arch(GATES * _main.CP_STEP, "FINISH", Color.WHITE)
	_plan_map()
	_ui.layer = 9 # under the pause menu
	add_child(_ui)
	_big = _main._hud_label(0.2, HORIZONTAL_ALIGNMENT_CENTER)
	_big.size = Vector2(_main._ui_size.x, _main._ui_size.y * 0.3)
	_big.position.y = _main._ui_size.y * 0.22
	_ui.add_child(_big)
	_main.car.frozen = true
	_room.loaded()

func _physics_process(delta: float) -> void:
	_t += delta * 1000.0
	_ticks += 1
	if _ticks % 3 == 0 and _room.phase == "race":
		_room.send_state(Ghost.pack(int(_t), _main.car, _main._cp_next - 1))

func since_go() -> int: # ms, negative during the countdown
	return Time.get_ticks_msec() - _room.go_at if _room.go_at else -Room.COUNTDOWN

func tick() -> void: # from main._race_update
	var ms := since_go()
	_main.car.frozen = _main.free_cam or ms < 0
	for s in ghosts:
		if not _room.players.has(s) or _room.players[s].gone:
			ghosts[s].visible = false
	if _room.phase == "load" or _room.go_at == 0:
		_big.text = "WAITING..."
	elif ms < 0:
		_big.text = str(ceili(-ms / 1000.0)) if ms > -3000 else "GET READY"
	else:
		_big.text = "GO!" if ms < 1000 else ("FINISH!" if _done and ms - _done < 3000 else "")
	if ms >= 0 and not _done and _room.phase == "race":
		var g: Vector2 = _main._trk[_main._target()]
		if Vector2(_main.car.global_position.x, _main.car.global_position.z).distance_to(g) < GATE_REACH:
			_main._cp_next += 1
			_main.sfx.one("gate")
			_main._move_gate()
			if _main._cp_next > GATES:
				_done = maxi(ms, 1)
				_room.finished(_done)
			_main._gate.visible = _main._cp_next < GATES # the last one is the finish arch
	if _done:
		_main.lap_label.text = "FINISHED  %s   waiting for the others" % _main._fmt_time(_done / 1000.0)
	else:
		_main.lap_label.text = "P %d/%d   %s   %s" % [place(), ghosts.size() + 1, "GATE %d/%d" % [_main._cp_next, GATES] if _main._cp_next < GATES else "TO THE FINISH", _main._fmt_time(maxi(ms, 0) / 1000.0)]
	if _room.phase == "lobby" and not _shown:
		_shown = true
		_show_results()

func place() -> int:
	var mine := _progress(_main._cp_next - 1, _main.car.global_position)
	var n := 1
	for s in ghosts:
		var p: Dictionary = _room.players.get(s, {})
		if not p.is_empty() and not p.gone and (p.time > 0 or _progress(ghosts[s].gate, ghosts[s].global_position) > mine):
			n += 1
	return n

func _progress(gate: int, at: Vector3) -> float: # m, near enough to compare two cars
	var g: Vector2 = _main._trk[((gate + 1) * _main.CP_STEP) % _main._trk.size()]
	return gate * 1000.0 - minf(Vector2(at.x, at.z).distance_to(g), 999.0)

# The whole race at once, instead of the 500 m radar of a drive alone.
func _plan_map() -> void:
	var box := Rect2(_main._trk[0], Vector2.ZERO)
	for p in _main._trk:
		box = box.expand(p)
	_mid = box.get_center()
	var far := 0.0
	for p in _main._trk:
		far = maxf(far, _mid.distance_to(p))
	_scale = (_main.map_ctl.size.x * 0.5 - 14.0) / far
	for i in range(START_AT, GATES * _main.CP_STEP + 1, 4):
		_route.append(_on_map(_main._trk[i]))
	for i in range(GATES * _main.CP_STEP, _main._trk.size() + START_AT + 1, 4):
		_loop.append(_on_map(_main._trk[i % _main._trk.size()]))

func _on_map(p: Vector2) -> Vector2:
	var r: float = _main.map_ctl.size.x * 0.5
	return Vector2(r, r) + ((p - _mid) * _scale).limit_length(r - 6.0)

func draw_map(map: Control) -> void:
	var r := map.size.x * 0.5
	map.draw_circle(Vector2(r, r), r, Color(0.04, 0.05, 0.07, 0.7))
	map.draw_polyline(_loop, Color(0.8, 0.84, 0.92, 0.3), 3.0)
	map.draw_polyline(_route, Color(1.0, 0.72, 0.2), 6.0)
	var font := ThemeDB.fallback_font
	var px := int(r * 0.2)
	for m: Array in [[_route[0], "START", GREEN], [_route[-1], "FINISH", Color.WHITE]]:
		map.draw_circle(m[0], 9.0, Color.BLACK)
		map.draw_circle(m[0], 7.0, m[2])
		var w := font.get_string_size(m[1], HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var at := Vector2(clampf(m[0].x - w * 0.5, 0.0, map.size.x - w), m[0].y + (-14.0 if m[1] == "START" else px + 10.0)) # apart: the two are neighbours
		map.draw_string_outline(font, at, m[1], HORIZONTAL_ALIGNMENT_LEFT, -1, px, 6, Color.BLACK)
		map.draw_string(font, at, m[1], HORIZONTAL_ALIGNMENT_LEFT, -1, px, m[2])
	for s in ghosts:
		if ghosts[s].visible:
			var p := _on_map(Vector2(ghosts[s].global_position.x, ghosts[s].global_position.z))
			map.draw_circle(p, 8.0, Color.BLACK)
			map.draw_circle(p, 6.0, COLORS[s - 1])
	var car: Node3D = _main.car
	var me := _on_map(Vector2(car.global_position.x, car.global_position.z))
	var f := Vector2(car.global_basis.z.x, car.global_basis.z.z).normalized()
	var side := Vector2(-f.y, f.x)
	map.draw_colored_polygon(PackedVector2Array([me + f * 14.0, me - f * 9.0 + side * 9.0, me - f * 4.0, me - f * 9.0 - side * 9.0]), Color(0.2, 1.0, 1.0))

# A banner over the road with a chequered line under it. Drawn only: nothing to crash into.
func _arch(i: int, text: String, color: Color) -> void:
	var t: Vector2 = _main._tangent(i)
	var z := Vector3(t.x, _main._slope(i), t.y).normalized() # along the road
	var x := Vector3.UP.cross(z).normalized()
	var root := Node3D.new()
	root.transform = Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), Vector3(_main._trk[i].x, _main._trk_y[i], _main._trk[i].y))
	add_child(root)
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = color
	var dark := paint.duplicate()
	dark.albedo_color = Color(0.06, 0.07, 0.1)
	for b: Array in [[Vector3(-7.0, 3.5, 0), Vector3(0.6, 7.0, 0.6), paint], [Vector3(7.0, 3.5, 0), Vector3(0.6, 7.0, 0.6), paint], [Vector3(0, 7.0, 0), Vector3(14.6, 2.2, 0.5), dark]]:
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = b[1]
		box.material = b[2]
		mi.mesh = box
		mi.position = b[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	for back: bool in [false, true]:
		var l := Label3D.new()
		l.text = text
		l.font_size = 200
		l.pixel_size = 0.009
		l.outline_size = 0
		l.modulate = color
		l.position = Vector3(0, 7.0, 0.3 if back else -0.3)
		l.rotation.y = 0.0 if back else PI # the front faces the cars that come
		root.add_child(l)
	var img := Image.create(12, 2, false, Image.FORMAT_RGB8)
	for px in 12:
		for py in 2:
			img.set_pixel(px, py, Color.WHITE if (px + py) % 2 else Color(0.05, 0.05, 0.05))
	var check := StandardMaterial3D.new()
	check.albedo_texture = ImageTexture.create_from_image(img)
	check.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	var line := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(12.0, 2.0)
	plane.material = check
	line.mesh = plane
	line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(line)
	line.transform = Transform3D(Basis(x, z.cross(x), z), root.position + Vector3.UP * 0.06)

func _show_results() -> void:
	_big.text = ""
	var size: Vector2 = _main._ui_size
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.04, 0.07, 0.93)
	dim.size = size
	_ui.add_child(dim)
	var l: Label = _main._hud_label(0.055, HORIZONTAL_ALIGNMENT_CENTER)
	l.text = "RESULTS\n"
	for i in _room.results.size():
		var r: Array = _room.results[i]
		l.text += "\n%s%d.  %s   %s" % ["> " if r[0] == _room.me else "", i + 1, r[1], _main._fmt_time(r[2] / 1000.0) if r[2] else "did not finish"]
	l.size = Vector2(size.x, size.y * 0.75)
	l.position.y = size.y * 0.06
	_ui.add_child(l)
	var b: Button = _main._mk_btn("BACK TO ROOM", Color(0.3, 0.9, 0.4), Vector2(0.35, 0.82), Vector2(0.3, 0.13), 0.05)
	b.pressed.connect(func(): _main.menu.open("room"))
	_ui.add_child(b)
