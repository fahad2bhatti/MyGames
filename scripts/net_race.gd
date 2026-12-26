extends Node3D
# One multiplayer race on a route of net_tracks.gd, driven by main.gd: the grid, the other cars, countdown, position and results.

const Room := preload("res://scripts/room.gd")
const Look := preload("res://scripts/look.gd")
const Ghost := preload("res://scripts/ghost_car.gd")
const Tracks := preload("res://scripts/net_tracks.gd")
const AHEAD := 20         # points: a phone that stands still for 2 s at full speed misses no gate
const FAR := 80.0         # m from the line that count as lost
const NEAR := 230.0       # m: another car this close is drawn without delay. Losing the delay takes 2 s: at 60 m a fast car was there before, and sat 2 m inside the other
const LOST := 6.0         # s until the car is put back on the route: lost, stuck, on its roof
const STUCK := 4.0
const ROOF := 2.0
const GREEN := Color(0.25, 0.9, 0.4)
const COLORS := [Color("ff5a4d"), Color("4da3ff"), Color("ffd23d"), Color("6be36b"), Color("ff8ad8"), Color("ff9c3d"), Color("b48aff"), Color("ffffff")]

var ghosts := {}         # slot -> Ghost
var line: PackedVector3Array # last row of the grid to the finish
var gates: Array[int] = []   # points of the line; the last one is the finish
var _track: Dictionary
var _main: Node
var _room: Node
var _t := 0.0            # ms of driving, the clock of the states we send
var _now := 0.0          # ms: the real clock as smooth as the physics steps, for crashes
var _ticks := 0
var _big: Label
var _ui := CanvasLayer.new()
var _done := 0           # my time
var _at := 0             # point of the line we have come to; only ever goes on, and only along the road
var _lost_t := 0.0       # s far from the line, not moving with the gas down, and on the roof
var _stuck_t := 0.0
var _roof_t := 0.0
var _shown := false
var _route := PackedVector2Array() # start to finish, on the map
var _mid := Vector2.ZERO           # world point in the middle of the map
var _crash_at := 0.0
var _stripes: StandardMaterial3D
var _scale := 1.0                  # map pixels per m

func setup(m: Node) -> void:
	_main = m
	_room = Room.current
	var grid: Array = _room.players.keys().filter(func(s): return _room.players[s].racing)
	grid.sort()
	var at := grid.find(_room.me)
	_track = Tracks.route(m, _room.track, _room.laps if Tracks.loops(_room.track) else 1)
	line = _track.line
	for k in _track.gates:
		gates.append(roundi(lerpf(Tracks.START, line.size() - 1, (k + 1.0) / _track.gates)))
	put_car(Tracks.START - 2 - 2 * (at / 2), _track.grid if at % 2 else -_track.grid, 0.0)
	_main._cam_ready = false
	_main._move_gate()
	for s in grid:
		if s != _room.me:
			var g := Ghost.new()
			g.tune = Ghost.Tuning.unpack(_room.players[s].look)
			g.spec = Ghost.Tuning.tuned(Ghost.spec_of(_room.players[s].car), g.tune)
			g.visible = false # until its first state
			add_child(g)
			g.label(_room.players[s].name)
			ghosts[s] = g
	_room.state.connect(func(s: int, data: PackedByteArray):
		if ghosts.has(s) and ghosts[s].push(data, Time.get_ticks_msec(), _room.me):
			ghosts[s].visible = true)
	if _track.lap: # one arch for both
		_arch(Tracks.START, "START / FINISH", GREEN, _track.start)
	else:
		_arch(Tracks.START, "START", GREEN, _track.start)
		_arch(line.size() - 1, "FINISH", Color.WHITE, _track.finish)
	_plan_map()
	_ui.layer = 9 # under the pause menu
	add_child(_ui)
	_big = _main._hud_label(0.2, HORIZONTAL_ALIGNMENT_CENTER)
	_big.size = Vector2(_main._ui_size.x, _main._ui_size.y * 0.3)
	_big.position.y = _main._ui_size.y * 0.22
	_ui.add_child(_big)
	for wall: Array in _track.get("closed", []):
		_close(wall[0], wall[1], wall[2])
	_main.car.frozen = true
	_main.car.bump = _bump
	_room.loaded()

func _physics_process(delta: float) -> void:
	_t += delta * 1000.0
	_ticks += 1
	var real := Time.get_ticks_usec() / 1000.0
	_now += delta * 1000.0
	_now = real if absf(_now - real) > 100.0 else lerpf(_now, real, 0.05)
	for g: Ghost in ghosts.values():
		g.live = g.global_position.distance_to(_main.car.global_position) < NEAR
	if since_go() > 0 and not _done and not _main.free_cam:
		_mend(delta)
	if _ticks % 3 == 0 and _room.phase == "race":
		var to := 0 # one car's sum fits a state: in turn, those we hit in the last second
		var hit := ghosts.keys().filter(func(s): return _now - ghosts[s].given_at < 1000.0)
		if not hit.is_empty():
			to = hit[_ticks / 3 % hit.size()]
		_room.send_state(Ghost.pack(int(_t), _main.car, _main._cp_next - 1, to, ghosts[to].given if to else Vector3.ZERO))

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

func _along(i: int) -> Vector3: # direction of the route at a point
	return (line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]).normalized()

func put_car(i: int, off: float, v: float) -> void: # `off` m to the left of the line
	_at = i
	var f := _along(i)
	var flat := Vector2(f.x, f.z).normalized()
	_main._set_car(line[i] + Vector3(flat.y, 0, -flat.x) * off, flat, v, f.y / Vector2(f.x, f.z).length())

func place_gate(gate: Node3D) -> void: # from main._move_gate()
	var k: int = _main._cp_next
	gate.visible = k < gates.size() # the last one is the finish arch
	if gate.visible:
		var f := _along(gates[k - 1])
		gate.position = line[gates[k - 1]]
		gate.rotation.y = atan2(f.x, f.z)

func _flat_dist(at: Vector3, i: int) -> float:
	return Vector2(at.x - line[i].x, at.z - line[i].z).length()

func _follow(at: Vector3) -> void: # nobody has to turn round for a missed gate: passing it anywhere on the road counts
	var best := _flat_dist(at, _at)
	for i in range(_at + 1, mini(_at + AHEAD, line.size() - 1) + 1):
		var d := _flat_dist(at, i)
		if d < best and d < _track.reach:
			best = d
			_at = i

func _through(gate: int, at: Vector3) -> bool:
	var g := gates[gate]
	if _at != g:
		return _at > g
	var f := _along(g)
	return Vector2(at.x - line[g].x, at.z - line[g].z).dot(Vector2(f.x, f.z)) > -1.0

# Whatever went wrong, the car comes back to where it had got to.
func _mend(delta: float) -> void:
	var car: Node3D = _main.car
	if not (car.global_position.is_finite() and car.linear_velocity.is_finite() and car.global_basis.is_finite()):
		_put_back()
		return
	_lost_t = _lost_t + delta if _flat_dist(car.global_position, _at) > FAR else 0.0
	_stuck_t = _stuck_t + delta if absf(car.throttle_override) > 0.1 and car.linear_velocity.length() < 1.0 else 0.0
	_roof_t = _roof_t + delta if car.global_basis.y.y < 0.3 else 0.0
	if _lost_t > LOST or _stuck_t > STUCK or _roof_t > ROOF:
		_put_back()

func _put_back() -> void:
	_lost_t = 0.0
	_stuck_t = 0.0
	_roof_t = 0.0
	put_car(_at, 0.0, 0.0)
	_main.car.gear = 0
	_main._cam_ready = false
	_main.sfx.one("respawn", -10.0)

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
	elif _room.away():
		_big.text = "RECONNECTING..."
	elif _lost_t > 1.0:
		_big.text = "BACK TO THE ROUTE  %d" % ceili(LOST - _lost_t)
	elif ms < 0:
		_big.text = str(ceili(-ms / 1000.0)) if ms > -3000 else "GET READY"
	else:
		_big.text = "GO!" if ms < 1000 else ("FINISH!" if _done and ms - _done < 3000 else "")
	if ms >= 0 and not _done and _room.phase == "race":
		_follow(_main.car.global_position)
		if _through(_main._cp_next - 1, _main.car.global_position):
			_main._cp_next += 1
			_main.sfx.one("gate")
			_main._move_gate()
			if _main._cp_next > gates.size():
				_done = maxi(ms, 1)
				_room.finished(_done)
	if _done:
		_main.lap_label.text = "FINISHED  %s   waiting for the others" % _main._fmt_time(_done / 1000.0)
	else:
		var lap := "" if _room.laps < 2 or not _track.lap else "LAP %d/%d   " % [clampi((_at - Tracks.START) / _track.lap + 1, 1, _room.laps), _room.laps]
		_main.lap_label.text = "P %d/%d   %s%s   %s" % [place(), ghosts.size() + 1, lap, "GATE %d/%d" % [_main._cp_next, gates.size()] if _main._cp_next < gates.size() else "TO THE FINISH", _main._fmt_time(maxi(ms, 0) / 1000.0)]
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
	return gate * 1000.0 - minf(at.distance_to(line[gates[mini(gate, gates.size() - 1)]]), 999.0)

# The whole race at once, instead of the 500 m radar of a drive alone.
func _plan_map() -> void:
	var all := PackedVector2Array()
	for p in line:
		all.append(Vector2(p.x, p.z))
	var box := Rect2(all[0], Vector2.ZERO)
	for p in all:
		box = box.expand(p)
	_mid = box.get_center()
	var far := 0.0
	for p in all:
		far = maxf(far, _mid.distance_to(p))
	_scale = (_main.map_ctl.size.x * 0.5 - 14.0) / far
	var end: int = Tracks.START + _track.lap if _track.lap else line.size() - 1 # one lap is enough
	for i in range(Tracks.START, end, 2):
		_route.append(_on_map(all[i]))
	_route.append(_on_map(all[end]))

func _on_map(p: Vector2) -> Vector2:
	var r: float = _main.map_ctl.size.x * 0.5
	return Vector2(r, r) + ((p - _mid) * _scale).limit_length(r - 6.0)

func draw_map(map: Control) -> void:
	var r := map.size.x * 0.5
	map.draw_circle(Vector2(r, r), r, Color(0.04, 0.05, 0.07, 0.7))
	map.draw_polyline(_route, Color(1.0, 0.72, 0.2), 6.0)
	var font := ThemeDB.fallback_font
	var px := int(r * 0.2)
	for m: Array in [[_route[0], "START / FINISH", GREEN]] if _track.lap else [[_route[0], "START", GREEN], [_route[-1], "FINISH", Color.WHITE]]:
		map.draw_circle(m[0], 9.0, Color.BLACK)
		map.draw_circle(m[0], 7.0, m[2])
		var w := font.get_string_size(m[1], HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var at := Vector2(clampf(m[0].x - w * 0.5, 0.0, map.size.x - w), clampf(m[0].y + (px + 10.0 if m[1] == "FINISH" else -14.0), px, map.size.y - 4.0)) # apart: the two are neighbours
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

# A street that is not on the route: a striped wall across it, `half` m to each side.
func _close(at: Vector3, out: Vector2, half: float) -> void:
	var b := StaticBody3D.new()
	b.add_to_group(&"rail") # car.gd: slide along it
	b.transform = Transform3D(Basis(Vector3.UP, atan2(out.x, out.y)), at)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(half * 2.0, 4.0, 0.6) # higher than it looks: nobody jumps it
	shape.position.y = 2.0
	b.add_child(shape)
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	mi.mesh.size = Vector3(half * 2.0, 1.1, 0.5)
	mi.position.y = 0.55
	if _stripes == null:
		var img := Image.create(16, 16, true, Image.FORMAT_RGB8)
		for x in 16:
			for y in 16:
				img.set_pixel(x, y, Color(0.8, 0.05, 0.04) if (x + y) % 16 < 8 else Color.WHITE)
		img.generate_mipmaps()
		_stripes = StandardMaterial3D.new()
		_stripes.albedo_texture = ImageTexture.create_from_image(img)
		_stripes.uv1_triplanar = true
		_stripes.uv1_scale = Vector3.ONE * 0.7
	mi.material_override = _stripes
	b.add_child(mi)
	add_child(b)
	_main.city._board(at + Vector3(-out.x, 0, -out.y) * 0.1 + Vector3.UP * 1.6, -out, "ROAD CLOSED", Vector2(4.4, 0.9), Color(0.75, 0.05, 0.04), Color.WHITE)

# A banner over the road, `half` m to each side, with a chequered line under it. Drawn only: nothing to crash into.
func _arch(i: int, text: String, color: Color, half: float) -> void:
	var z := _along(i)
	var x := Vector3.UP.cross(z).normalized()
	var root := Node3D.new()
	root.transform = Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), line[i])
	add_child(root)
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = color
	var dark := paint.duplicate()
	dark.albedo_color = Color(0.06, 0.07, 0.1)
	for b: Array in [[Vector3(-half, 3.5, 0), Vector3(0.6, 7.0, 0.6), paint], [Vector3(half, 3.5, 0), Vector3(0.6, 7.0, 0.6), paint], [Vector3(0, 7.0, 0), Vector3(half * 2.0 + 0.6, 2.2, 0.5), dark]]:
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
		l.pixel_size = 0.009 * minf(half / 5.0, 1.0)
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
	var strip := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(half * 2.0 - 1.4, 2.0)
	plane.material = check
	strip.mesh = plane
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(strip)
	strip.transform = Transform3D(Basis(x, z.cross(x), z), root.position + Vector3.UP * 0.06)

func _show_results() -> void:
	_big.text = ""
	_main._hud.visible = false
	var k: float = _main._ui_size.y / 390.0
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.035, 0.05, 0.9)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(dim)
	var margin := Look.margin(k, 18.0)
	_ui.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", roundi(4 * k))
	margin.add_child(col)
	col.add_child(Look.label("RESULTS", 30, Look.TEXT, k))
	for i in _room.results.size():
		var r: Array = _room.results[i]
		var mine: bool = r[0] == _room.me
		var line := PanelContainer.new()
		line.add_theme_stylebox_override("panel", Look.box(Look.YELLOW if mine else Look.COAL, Look.LINE, k, 3.0))
		var row := HBoxContainer.new()
		line.add_child(row)
		for d: Array in [["%d" % (i + 1), 46.0], [r[1], 0.0], [_main._fmt_time(r[2] / 1000.0) if r[2] else "did not finish", 130.0]]:
			var l := Look.label(d[0], 16, Look.INK if mine else Look.TEXT, k)
			l.custom_minimum_size.x = d[1] * k
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if d[1] == 46.0 else HORIZONTAL_ALIGNMENT_LEFT
			if d[1] == 0.0:
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
		col.add_child(line)
	var b := Look.button("BACK TO ROOM", 20, true, k)
	b.custom_minimum_size = Vector2(220, 46) * k
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_END
	b.pressed.connect(func(): _main.menu.open("room"))
	col.add_child(b)
