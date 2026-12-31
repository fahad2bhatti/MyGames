extends Node
# Every sound in the game: engines and tyres from real CC0 recordings (tools/make_engines.py), the rest and the V8 of MUSCLE GT computed at start-up. main.gd calls update() each frame and one() for events.
# All loops are periodic by construction and never stop while audible: a loop with a bad join, or one that is restarted
# many times a second, is heard as ticking.

const MIX := 22050
const SILENT := 0.002
const STARTER := 0.8        # s the starter motor turns before the engine catches
const MUFFLED := {&"ENGINE": [1700.0, 0.0], &"WORLD": [900.0, -4.0]} # bus -> Hz above which a closed car keeps it out, dB
const IDLE_REF := 1.4      # the idle loop is made near idle speed: a fast loop slowed down is too deep for a phone speaker

# fire: when each cylinder fires, as a share of the two-turn cycle; uneven = the V8 burble.
# tone: exhaust resonances in Hz at `ref` rpm. rough: noise in each bang. turbo / pops: 0..1 loudness.
# soft: treble cut in Hz at `ref` rpm, for engines whose 2-5 kHz rasp hurt the ears on a phone (0 = none).
const V10 := {file = "f1", bands = [4200.0, 6814.0, 8696.0, 11000.0], idle = 3900.0, red = 11800.0, db = -1.5, turbo = 0.0, pops = 0.3, soft = 700.0} # the three F1s
const V8 := {fire = [0.0, 0.105, 0.25, 0.395, 0.5, 0.605, 0.77, 0.875], idle = 650.0, red = 6400.0, ref = 3200.0,
	tone = [85.0, 230.0, 620.0], ring = 0.012, rough = 0.3, db = -6.0, turbo = 0.0, pops = 0.5, soft = 0.0} # big V8
# Those with `file` are real recordings held at the engine speeds in `bands` (rpm), made by tools/make_engines.py; V8 is computed at start-up.
const ENGINES := {
	"NINJA H2R": {file = "bike_blown", bands = [1184.0, 2900.0, 5600.0, 8200.0, 11810.0], idle = 1250.0, red = 14000.0, db = -1.0, turbo = 0.5, pops = 0.9, soft = 900.0}, # supercharged: sighs on lift-off
	"BMW S 1000 RR": {file = "bike_litre", bands = [1141.0, 2703.0, 5295.0, 8885.0, 12717.0], idle = 1300.0, red = 14600.0, db = -1.0, turbo = 0.0, pops = 0.8, soft = 900.0},
	"HAYABUSA": {file = "bike_big", bands = [1184.0, 2703.0, 3886.0, 6466.0, 9800.0], idle = 1150.0, red = 11200.0, db = -1.0, turbo = 0.0, pops = 0.4, soft = 900.0}, # 1300: deeper and slower
	"PANIGALE V4": {file = "bike_v4", bands = [1990.0, 4418.0, 8000.0, 12500.0], idle = 1600.0, red = 14300.0, db = -1.0, turbo = 0.0, pops = 1.0, soft = 900.0}, # fires unevenly: a deep rasp
	"MUSCLE GT": V8,
	"SHAHEEN V12": {file = "v10", bands = [1221.0, 3092.0, 5060.0, 7228.0], idle = 1300.0, red = 8000.0, db = -1.0, turbo = 0.0, pops = 0.7, soft = 900.0},
	"SULTAN W16": {file = "w16", bands = [602.0, 2157.0, 3416.0, 6178.0], idle = 850.0, red = 6600.0, db = -2.5, turbo = 0.7, pops = 0.3, soft = 1000.0},
	"SEHRA 4X4": {file = "i6", bands = [757.0, 1419.0, 2964.0, 5000.0], idle = 700.0, red = 5200.0, db = -1.5, turbo = 0.3, pops = 0.0, soft = 900.0}, # big slow six
	"BAGOLA BUGGY": {file = "box4", bands = [1200.0, 2396.0, 3881.0, 7093.0], idle = 1100.0, red = 7400.0, db = -1.5, turbo = 0.0, pops = 0.7, soft = 1000.0}, # open pipes
	# Cars with the same `file` share an engine, each at its own revs.
	"SARDAR V8": {file = "v8c", bands = [602.0, 2028.0, 3856.0, 6200.0], idle = 650.0, red = 5800.0, db = -2.0, turbo = 0.3, pops = 0.0, soft = 700.0},
	"FAULAD 4X4": {file = "v8d", bands = [805.0, 2157.0, 3416.0, 6178.0], idle = 640.0, red = 5700.0, db = -1.5, turbo = 0.25, pops = 0.4, soft = 500.0},
	"NAWAB S": {file = "v8c", bands = [602.0, 2028.0, 3856.0, 6200.0], idle = 700.0, red = 6000.0, db = -5.0, turbo = 0.3, pops = 0.0, soft = 1800.0},
	"BADSHAH V12": {file = "v12", bands = [966.0, 2770.0, 5200.0], idle = 650.0, red = 5600.0, db = -6.0, turbo = 0.2, pops = 0.0, soft = 2000.0},
	"SHAHANSHAH GT": {file = "v8d", bands = [805.0, 2157.0, 3416.0, 6178.0], idle = 850.0, red = 7000.0, db = -1.0, turbo = 0.0, pops = 0.6, soft = 0.0},
	"TOOFAN": {file = "s6", bands = [757.0, 1419.0, 3370.0, 4518.0, 7734.0], idle = 800.0, red = 7300.0, db = -1.5, turbo = 0.35, pops = 0.6, soft = 1100.0},
	"NAFEES GT": {file = "v8a", bands = [723.0, 2204.0, 3856.0, 7190.0], idle = 1000.0, red = 7100.0, db = -1.5, turbo = 0.0, pops = 0.8, soft = 900.0},
	"BAAZ R": {file = "v8p", bands = [1089.0, 1630.0, 2761.0, 3700.0, 7000.0], idle = 1400.0, red = 8600.0, db = -0.5, turbo = 0.4, pops = 0.9, soft = 900.0},
	"SHIKRA F6": {file = "flat6", bands = [1195.0, 2374.0, 3392.0, 6800.0], idle = 900.0, red = 8400.0, db = -1.0, turbo = 0.2, pops = 0.7, soft = 1100.0},
}

const Settings := preload("res://scripts/settings.gd")

signal shifted # up, with the foot on the gas

var car: VehicleBody3D
var rain := 0.0             # set by weather.gd
var storm := 0.0            # so is this: a desert wind, however slow the car is
var tunnel := false         # set by weather.gd: the walls throw every sound back
var cabin := 0.0            # set by main.gd: 0 heard from outside, 1 from a closed car
var outdoors := false       # valley: breeze and birds
var spec: Dictionary
var _rng := RandomNumberGenerator.new()
var _loops := {}            # name -> player
var _vol := {}              # name -> eased loudness 0..1
var _shots := {}            # name -> player
var _quick := 1.0           # a motorbike answers the gas this many times faster than a car
var _gear := 1
var _shift_kmh := -99.0
var _cut := 0.0             # s of throttle cut left during a gear change
var _load := 0.0
var _boost := 0.0
var _was_on := false
var _pop_left := 0
var _pop_wait := 0.0
var _air := 0.0
var _prev_v := Vector3.ZERO
var _prev_p := Vector3.ZERO
var _bird := 3.0
var _muffled := 0.0
var _echo := 0.0
var _cool := {}             # name -> s until the same one-shot may play again

func setup(c: VehicleBody3D, open_world: bool) -> void:
	car = c
	outdoors = open_world
	spec = ENGINES.get(car.spec.name, V10)
	_quick = 3.0 if car.spec.style == "BIKE" else 1.0
	_rng.seed = 5
	if AudioServer.get_bus_effect_count(0) == 0: # the bus outlives a scene reload
		AudioServer.add_bus_effect(0, AudioEffectHardLimiter.new())
	Settings.apply_volume()
	for b: StringName in MUFFLED:
		if AudioServer.get_bus_effect_count(AudioServer.get_bus_index(b)) == 0:
			AudioServer.add_bus_effect(AudioServer.get_bus_index(b), AudioEffectLowPassFilter.new())
			var hall := AudioEffectReverb.new()
			hall.room_size = 0.85
			hall.damping = 0.35 # bare concrete
			hall.predelay_msec = 70.0
			hall.predelay_feedback = 0.45 # the slap from wall to wall
			hall.hipass = 0.15
			AudioServer.add_bus_effect(AudioServer.get_bus_index(b), hall)
	_muffle(0.0)
	_resound(0.0)
	if spec.has("bands"):
		for k in spec.bands.size():
			for way in ["on", "off"]:
				_file("engine_%s_%d" % [way, k], "%s_%d_%s" % [spec.file, k, way])
	else:
		_loop("engine_on", engine_loop(spec.ref, 1.0))
		_loop("engine_off", engine_loop(spec.ref, 0.4))
		_loop("engine_idle", engine_loop(spec.idle * IDLE_REF, 0.7))
	if spec.turbo > 0.0 and not spec.has("bands"): # the player disliked its whistle; the others keep the sigh on lift-off
		_loop("turbo", _tone_loop([2400.0, 4810.0], [0.7, 0.2], 0.05))
	_loop("gravel", _crunch())
	_loop("rain", _noise(1.7, 0.3, 0.08))
	_loop("wind", _noise(1.5, 0.22, 0.03))
	if spec.has("bands"):
		_file("road", "tyre_roll")
		_file("squeal", "tyre_squeal")
	else:
		_loop("road", _noise(1.0, 0.07, 0.0))
		_loop("squeal", _tone_loop([930.0, 1410.0, 1870.0], [0.5, 0.25, 0.12], 0.25))
	_loop("brake", _noise(0.7, 0.55, 0.35))
	_loop("scrape", _scrape())
	_shot("shift", _hit(0.09, 520.0, 260.0, 60.0, 0.8, 0.7))
	if spec.has("bands"):
		_shots["pop"] = _player(load("res://assets/sound/backfire.wav"))
	else:
		_shot("pop", _hit(0.16, 480.0, 170.0, 34.0, 1.8, 0.55))
	_shot("blowoff", _whoosh(0.32, 0.75, 26.0))
	_shot("thud", _hit(0.3, 330.0, 110.0, 16.0, 1.3, 0.5))
	_shot("crash", _crash())
	_shot("land", _hit(0.22, 340.0, 140.0, 24.0, 0.7, 0.3))
	_shot("respawn", _whoosh(0.45, 0.3, 0.0))
	_shot("starter", _starter())
	_shot("gate", _notes([784.0, 1175.0], 0.12, 0.45))
	_shot("close", _notes([988.0, 1319.0], 0.06, 0.16))
	_shot("time_up", _notes([392.0, 311.0, 233.0], 0.2, 0.6))
	_shot("click", _notes([620.0], 0.0, 0.07))
	_shots.click.process_mode = PROCESS_MODE_ALWAYS # menus run while the game is paused
	if outdoors:
		_shot("bird", _chirp())
	for players: Dictionary in [_loops, _shots]:
		for nm: String in players:
			players[nm].bus = &"ENGINE" if nm.begins_with("engine_") or nm in ["turbo", "shift", "pop", "blowoff", "starter"] else &"EFFECTS" if nm in ["gate", "close", "time_up", "click", "respawn"] else &"WORLD"
	get_tree().node_added.connect(_hook_button)
	for b in get_tree().root.find_children("*", "BaseButton", true, false):
		_hook_button(b)

func _hook_button(n: Node) -> void:
	if n is BaseButton and not n.pressed.is_connected(_click):
		n.pressed.connect(_click)

func _click() -> void:
	one("click", -14.0)

func one(nm: String, db := -6.0, pitch := 1.0, cooldown := 0.0) -> void:
	if not is_inside_tree() or not _shots.has(nm) or _cool.get(nm, 0.0) > 0.0: # a button that reloads the scene has already removed us
		return
	_cool[nm] = cooldown
	var p: AudioStreamPlayer = _shots[nm]
	p.volume_db = db
	p.pitch_scale = pitch
	p.play()

func _muffle(how: float) -> void:
	_muffled = how
	for b: StringName in MUFFLED:
		var i := AudioServer.get_bus_index(b)
		AudioServer.set_bus_effect_enabled(i, 0, how > 0.01)
		(AudioServer.get_bus_effect(i, 0) as AudioEffectLowPassFilter).cutoff_hz = 20000.0 * pow(MUFFLED[b][0] / 20000.0, how)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(&"WORLD"), MUFFLED[&"WORLD"][1] * how)

func _resound(how: float) -> void:
	_echo = how
	for b: StringName in MUFFLED:
		var i := AudioServer.get_bus_index(b)
		AudioServer.set_bus_effect_enabled(i, 1, how > 0.0)
		(AudioServer.get_bus_effect(i, 1) as AudioEffectReverb).wet = 0.45 * how

# rpm 0..1 is main's needle (idle 0.26, 0 = engine off); squeal 0..1 how hard the tyres slide; dirt = a driven wheel is off the asphalt.
func update(delta: float, rpm: float, gear: int, squeal: float, dirt: bool) -> void:
	for k in _cool:
		_cool[k] -= delta
	if _muffled != cabin:
		_muffle(move_toward(_muffled, cabin, delta * 5.0))
	if _echo != float(tunnel):
		_resound(move_toward(_echo, float(tunnel), delta * 2.0))
	var v := car.linear_velocity
	var spd := v.length()
	var kmh := spd * 3.6
	var grounded: bool = car.rear_wheels[0].is_in_contact() or car.rear_wheels[1].is_in_contact()
	var on: bool = car.throttle != 0.0
	var alive := clampf(rpm / 0.24, 0.0, 1.0) # below idle the engine dies away, or catches
	var revs := clampf((rpm - 0.26) / 0.72, 0.0, 1.0)
	# gear change: a short dip in the drive and a clunk; the speed must have moved on, or hovering at a shift point would chatter
	if gear != _gear and absf(kmh - _shift_kmh) > 4.0:
		if on and gear > _gear:
			_cut = 0.09
			one("shift", -13.0, _rng.randf_range(0.95, 1.05))
			shifted.emit()
			if spec.pops > 0.3:
				one("pop", -17.0 + 5.0 * spec.pops, _rng.randf_range(0.9, 1.15), 0.3)
		_gear = gear
		_shift_kmh = kmh
	_cut = maxf(_cut - delta, 0.0)
	# lift-off: the turbo sighs, and a lively exhaust crackles a few times
	if _was_on and not on and revs > 0.45 and car.cruise == 0.0:
		if spec.turbo > 0.0 and _boost > 0.4:
			one("blowoff", -14.0 + 5.0 * spec.turbo, _rng.randf_range(0.92, 1.08), 0.6)
		_pop_left = roundi(spec.pops * _rng.randf_range(1.5, 4.0))
		_pop_wait = 0.12
	_was_on = on
	if on:
		_pop_left = 0
	elif _pop_left > 0:
		_pop_wait -= delta
		if _pop_wait <= 0.0:
			_pop_left -= 1
			_pop_wait = _rng.randf_range(0.09, 0.3)
			one("pop", _rng.randf_range(-19.0, -11.0), _rng.randf_range(0.8, 1.25))
	_load = move_toward(_load, 0.0 if _cut > 0.0 else absf(car.throttle), delta * (14.0 if _cut > 0.0 else 7.0) * _quick)
	_boost = move_toward(_boost, _load * revs, delta * (1.2 if on else 4.0))
	var turning := lerpf(spec.idle, spec.red, revs) * lerpf(0.4, 1.0, alive) # rpm
	var loud := lerpf(0.55, 1.0, revs) * alive * alive
	if spec.has("bands"):
		_mix_bands(turning, loud, delta)
	else:
		_mix_loops(turning, revs, loud, delta)
	if _loops.has("turbo"):
		_mix("turbo", _boost * spec.turbo, -23.0, 0.7 + 0.9 * _boost, delta)
	# ground, air and brakes
	var roll := clampf(kmh / 200.0, 0.0, 1.0) if grounded else 0.0
	_mix("road", 0.0 if dirt else roll, -13.0, 0.7 + 0.8 * roll, delta)
	_mix("gravel", clampf(kmh / 90.0, 0.0, 1.0) if dirt and grounded else 0.0, -9.0, 0.75 + 0.5 * roll, delta)
	_mix("rain", rain, -24.0, 1.0, delta)
	_mix("wind", maxf(pow(clampf(kmh / 260.0, 0.0, 1.0), 2.0), maxf(0.9 * storm, 0.05 if outdoors else 0.0)), -13.0 if spec.soft > 0.0 else -9.0, 0.7 + 0.6 * clampf(kmh / 260.0, 0.0, 1.0), delta)
	_mix("squeal", squeal, -15.0, 0.9 + 0.25 * squeal, delta)
	_mix("brake", clampf(kmh / 120.0, 0.0, 1.0) if car.is_braking() and grounded and spd > 1.0 else 0.0, -22.0, 0.8 + 0.3 * roll, delta)
	_mix("scrape", clampf(spd / 25.0, 0.3, 1.0) if car.rail_contact and spd > 4.0 else 0.0, -11.0, 0.8 + spd / 150.0, delta)
	# landings and crashes, read from the motion; a jump in position is a respawn
	var moved := car.global_position.distance_to(_prev_p)
	if moved < 4.0 + spd * delta * 2.0:
		var hit := (_prev_v - v).length()
		if grounded and _air > 0.25:
			one("land", clampf(-20.0 + _air * 14.0, -20.0, -6.0), 1.0, 0.4)
		if hit > 7.0 and not car.rail_contact:
			one("crash", clampf(-16.0 + hit * 0.7, -12.0, -2.0), _rng.randf_range(0.9, 1.1), 0.6)
	_air = 0.0 if grounded else _air + delta
	_prev_v = v
	_prev_p = car.global_position
	if outdoors and kmh < 70.0 and rain == 0.0 and storm == 0.0:
		_bird -= delta
		if _bird <= 0.0:
			_bird = _rng.randf_range(3.0, 9.0)
			one("bird", _rng.randf_range(-30.0, -22.0), _rng.randf_range(0.8, 1.3))

func _mix_loops(turning: float, revs: float, loud: float, delta: float) -> void:
	var turns: float = turning / spec.ref
	var low := 1.0 - smoothstep(0.05, 0.4, revs) # how much of the idle loop is heard
	_mix("engine_idle", low * (0.6 + 0.4 * _load) * minf(loud / 0.55, 1.0), spec.db - 1.0, turns * spec.ref / (spec.idle * IDLE_REF), delta)
	_mix("engine_on", (1.0 - low) * _load * loud, spec.db, turns, delta)
	_mix("engine_off", (1.0 - low) * (1.0 - 0.75 * _load) * loud * 0.8, spec.db - 1.0, turns, delta)

func _mix_bands(turning: float, loud: float, delta: float) -> void: # the two recordings nearest to this engine speed, by equal power
	var at := 0.0
	for k in range(1, spec.bands.size()):
		at += clampf(inverse_lerp(spec.bands[k - 1], spec.bands[k], turning), 0.0, 1.0)
	for k in spec.bands.size():
		var near := cos(minf(absf(at - k), 1.0) * PI / 2.0)
		var pitch: float = turning / spec.bands[k]
		_mix("engine_on_%d" % k, near * _load * loud, spec.db, pitch, delta * _quick)
		_mix("engine_off_%d" % k, near * (1.0 - 0.75 * _load) * loud * 0.8, spec.db - 1.0, pitch, delta * _quick)

func rail_hit(power: float) -> void:
	one("thud", clampf(-16.0 + power * 0.9, -16.0, -2.0), _rng.randf_range(0.9, 1.1), 0.5)
	if power > 9.0:
		one("crash", clampf(-18.0 + power * 0.6, -14.0, -4.0), _rng.randf_range(0.9, 1.1), 0.8)

# ---------------- players ----------------
func _loop(nm: String, data: PackedFloat32Array) -> void:
	data.append(data[0]) # the engine plays the frame at loop_end and goes on at the second one: this keeps the loop its full length
	var w := _wav(data)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = data.size() - 1 # the last frame, see _file
	_loops[nm] = _player(w)
	_vol[nm] = 0.0

func _file(nm: String, file: String) -> void:
	_loops[nm] = _player(loop(file))
	_vol[nm] = 0.0

static func loop(file: String) -> AudioStreamWAV:
	var w: AudioStreamWAV = load("res://assets/sound/%s.wav" % file)
	if w.loop_mode == AudioStreamWAV.LOOP_DISABLED:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = w.data.size() / 2 - 1 # 16 bit, one channel; the engine plays this frame too: one more is outside the memory and crashed the phone
	return w

func _shot(nm: String, data: PackedFloat32Array) -> void:
	_shots[nm] = _player(_wav(data))

func _player(w: AudioStreamWAV) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = w
	add_child(p)
	return p

func _wav(data: PackedFloat32Array) -> AudioStreamWAV:
	var top := 0.001
	for x in data:
		top = maxf(top, absf(x))
	var b := PackedByteArray()
	b.resize(data.size() * 2)
	for i in data.size():
		b.encode_s16(i * 2, int(data[i] / top * 29000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = MIX
	w.data = b
	return w

# Eases a loop's loudness: quick to rise, slower to fade, so contacts that flicker on and off blend instead of ticking.
func _mix(nm: String, amount: float, db: float, pitch: float, delta: float) -> void:
	_vol[nm] = move_toward(_vol[nm], amount, delta * (9.0 if amount > _vol[nm] else 4.0))
	var p: AudioStreamPlayer = _loops[nm]
	if _vol[nm] > SILENT:
		p.volume_db = db + linear_to_db(_vol[nm])
		p.pitch_scale = maxf(pitch, 0.05)
		if not p.playing:
			p.play()
	elif p.playing:
		p.stop() # already inaudible

# ---------------- synthesis ----------------
# Each cylinder adds one ringing bang, wrapped round the end of the buffer, so the loop has no join to hear.
# bite 0..1 is how open and raspy it is: full throttle 1, coasting low.
func engine_loop(ref: float, bite: float) -> PackedFloat32Array:
	var cycle: float = MIX * 120.0 / ref
	var cycles := maxi(roundi(MIX * 0.9 / cycle), 8)
	var n := roundi(cycle * cycles)
	var out := PackedFloat32Array()
	out.resize(n)
	var ring: float = spec.ring * lerpf(1.6, 1.0, bite)
	var bang := PackedFloat32Array()
	bang.resize(int(ring * 6.0 * MIX))
	for i in bang.size():
		var t := float(i) / MIX
		var x := 0.0
		for k in 3:
			x += sin(TAU * spec.tone[k] * t) * [0.7, lerpf(0.5, 1.0, bite), lerpf(0.1, 0.8, bite)][k]
		bang[i] = x * exp(-t / ring) * minf(t * 4000.0, 1.0)
	for c in cycles:
		for f: float in spec.fire:
			var at := int((c + f) * cycle + _rng.randf_range(-0.004, 0.004) * cycle)
			var level := _rng.randf_range(0.9, 1.1)
			var noise: float = spec.rough * bite
			for i in bang.size():
				out[posmod(at + i, n)] += bang[i] * level * (1.0 + noise * _rng.randf_range(-1.0, 1.0))
	var top := 0.001
	for x in out:
		top = maxf(top, absf(x))
	for i in n: # overdrive: the added harmonics are what a small speaker can play
		out[i] = tanh(out[i] / top * (1.5 + 3.0 * bite))
	if spec.soft > 0.0:
		for twice in 2:
			out = _filter(out, 1.0 - exp(-TAU * spec.soft / MIX), 0.0)
	return out

# Noise between two one-pole filters. The filters run round the same samples twice, so the end leads into the start.
func _noise(secs: float, lowpass: float, highpass: float) -> PackedFloat32Array:
	var src := PackedFloat32Array()
	src.resize(int(secs * MIX))
	for i in src.size():
		src[i] = _rng.randf_range(-1.0, 1.0)
	return _filter(src, lowpass, highpass)

func _filter(src: PackedFloat32Array, lowpass: float, highpass: float) -> PackedFloat32Array:
	var out := src.duplicate()
	var lo := 0.0
	var base := 0.0
	for turn in 2:
		for i in src.size():
			lo += (src[i] - lo) * lowpass
			base += (lo - base) * highpass
			out[i] = lo - base
	return out

# Whole numbers of waves per second in a one-second loop, with a slow wobble and some noise.
func _tone_loop(hz: Array, amp: Array, noise: float) -> PackedFloat32Array:
	var hiss := _noise(1.0, 0.6, 0.2)
	var out := PackedFloat32Array()
	out.resize(MIX)
	for i in MIX:
		var t := float(i) / MIX
		var x := 0.0
		for k in hz.size():
			x += amp[k] * sin(TAU * hz[k] * t + 2.0 * sin(TAU * (5.0 + k) * t))
		out[i] = x + hiss[i] * noise
	return out

func _crunch() -> PackedFloat32Array: # stones: many small random knocks over a low rumble
	var src := PackedFloat32Array()
	src.resize(MIX)
	for i in MIX:
		src[i] = _rng.randf_range(-0.12, 0.12) + (_rng.randf_range(-1.0, 1.0) if _rng.randf() < 0.03 else 0.0)
	return _filter(src, 0.35, 0.02)

func _scrape() -> PackedFloat32Array: # steel on steel: noise with a metallic ring
	var out := _noise(1.0, 0.4, 0.08)
	for i in out.size():
		var t := float(i) / MIX
		out[i] *= 0.7 + 0.3 * sin(TAU * 37.0 * t)
		out[i] += 0.05 * sin(TAU * 1730.0 * t) + 0.04 * sin(TAU * 2610.0 * t)
	return out

# A knock: a falling tone plus a burst of noise.
func _hit(secs: float, from_hz: float, to_hz: float, decay: float, crack: float, bright: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(secs * MIX))
	var ph := 0.0
	var lo := 0.0
	for i in out.size():
		var t := float(i) / MIX
		ph += TAU * lerpf(from_hz, to_hz, minf(t * 5.0, 1.0)) / MIX
		lo += (_rng.randf_range(-1.0, 1.0) - lo) * bright
		out[i] = (sin(ph) * exp(-t * decay) + lo * crack * exp(-t * decay * 2.0)) * minf(t * 1500.0, 1.0) * _tail(i, out.size())
	return out

func _crash() -> PackedFloat32Array: # bodywork: a thump, crumpling metal, a scatter of glass
	var out := _hit(0.9, 300.0, 90.0, 9.0, 1.6, 0.55)
	for piece in 26:
		var at := int(_rng.randf_range(0.02, 0.6) * MIX)
		var hz := _rng.randf_range(1400.0, 5200.0)
		var amp := _rng.randf_range(0.04, 0.16)
		for i in mini(int(0.05 * MIX), out.size() - at):
			var t := float(i) / MIX
			out[at + i] += amp * sin(TAU * hz * t) * exp(-t * 90.0)
	return out

func _whoosh(secs: float, bright: float, flutter: float) -> PackedFloat32Array:
	var out := _noise(secs, bright, 0.12)
	for i in out.size():
		var t := float(i) / MIX
		out[i] *= minf(t * 60.0, 1.0) * exp(-t * 5.0 / secs) * (1.0 - 0.45 * float(flutter > 0.0) * (0.5 + 0.5 * sin(TAU * flutter * t))) * _tail(i, out.size())
	return out

func _notes(hz: Array, gap: float, length: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int((gap * (hz.size() - 1) + length) * MIX))
	for k in hz.size():
		var at := int(gap * k * MIX)
		for i in int(length * MIX):
			var t := float(i) / MIX
			out[at + i] += (sin(TAU * hz[k] * t) + 0.25 * sin(TAU * hz[k] * 2.0 * t)) * exp(-t * 4.0 / length) * minf(t * 300.0, 1.0) * _tail(i, int(length * MIX))
	return out

func _starter() -> PackedFloat32Array: # an electric motor turns the engine over: its whine sags at every compression
	var out := PackedFloat32Array()
	out.resize(int(STARTER * MIX))
	var ph := 0.0
	var lo := 0.0
	for i in out.size():
		var t := float(i) / MIX
		var push := 0.5 + 0.5 * sin(TAU * 9.0 * t)
		ph += TAU * (330.0 - 90.0 * push) * minf(0.5 + t * 5.0, 1.0) / MIX
		lo += (_rng.randf_range(-1.0, 1.0) - lo) * 0.3
		out[i] = (sin(ph) * 0.4 + sin(ph * 3.0) * 0.25 + lo * (0.5 + push)) * (0.55 + 0.45 * push) * minf(t * 60.0, 1.0) * _tail(i, out.size())
	return out

func _chirp() -> PackedFloat32Array: # three quick falling whistles
	var out := PackedFloat32Array()
	out.resize(int(0.6 * MIX))
	for k in 3:
		var ph := 0.0
		for i in int(0.13 * MIX):
			var u := i / (0.13 * MIX)
			ph += TAU * lerpf(4300.0, 2900.0, u) / MIX
			out[int(k * 0.19 * MIX) + i] = sin(ph) * sin(PI * u)
	return out

func _tail(i: int, n: int) -> float: # fade the last 10 ms so nothing ends with a click
	return minf((n - i) / (0.01 * MIX), 1.0)
