extends RefCounted
# The player's choices from the SETTINGS page. Kept in static vars: the car reads them every physics step.

const FILE := "user://settings.cfg"

static var _tilt: bool
static var _sensitivity: float
static var _engine: float
static var _effects: float
static var _fps: bool
static var _vibration: bool
static var _traction: bool
static var _sim: bool
static var _manual: bool

static func _static_init() -> void:
	load_file()

static func load_file() -> void:
	_tilt = _read("tilt", false)
	_sensitivity = clampf(_read("sensitivity", 1.0), 0.5, 1.5)
	_engine = clampf(_read("engine_volume", 1.0), 0.0, 1.0)
	_effects = clampf(_read("effects_volume", 1.0), 0.0, 1.0)
	_fps = _read("show_fps", false)
	_vibration = _read("vibration", true)
	_traction = _read("traction", false)
	_sim = _read("simulator", false)
	_manual = _read("manual_gears", false)

static func _read(key: String, default: Variant) -> Variant:
	var c := ConfigFile.new()
	c.load(FILE)
	var v: Variant = c.get_value("settings", key, default)
	return v if typeof(v) == typeof(default) else default # a damaged file must not stop the game

static func _write(key: String, value: Variant) -> void:
	var c := ConfigFile.new()
	c.load(FILE) # keep the other choices
	c.set_value("settings", key, value)
	c.save(FILE)

static func tilt() -> bool:
	return _tilt

static func set_tilt(on: bool) -> void:
	_tilt = on
	_write("tilt", on)
	Engine.get_main_loop().call_group(&"steer_button", &"set_visible", not on) # the arrows of main.gd

static func sensitivity() -> float:
	return _sensitivity

static func set_sensitivity(v: float) -> void:
	_sensitivity = clampf(v, 0.5, 1.5)
	_write("sensitivity", _sensitivity)

static func engine_volume() -> float:
	return _engine

static func set_engine_volume(v: float) -> void:
	_engine = clampf(v, 0.0, 1.0)
	_write("engine_volume", _engine)
	apply_volume()

static func effects_volume() -> float:
	return _effects

static func set_effects_volume(v: float) -> void:
	_effects = clampf(v, 0.0, 1.0)
	_write("effects_volume", _effects)
	apply_volume()

static func show_fps() -> bool:
	return _fps

static func set_show_fps(on: bool) -> void:
	_fps = on
	_write("show_fps", on)

static func vibration() -> bool:
	return _vibration

static func set_vibration(on: bool) -> void:
	_vibration = on
	_write("vibration", on)

static func traction() -> bool: # traction control, a switch in the car
	return _traction

static func set_traction(on: bool) -> void:
	_traction = on
	_write("traction", on)
	if on:
		Input.vibrate_handheld(60, 0.6) # so that one knows what one has chosen

static func sim() -> bool: # LONG DRIVE: steering wheel, pedals and gears
	return _sim

static func set_sim(on: bool) -> void:
	_sim = on
	_write("simulator", on)

static func manual() -> bool: # its gears are changed by hand
	return _manual

static func set_manual(on: bool) -> void:
	_manual = on
	_write("manual_gears", on)

static func apply_volume() -> void: # also makes the buses; they outlive a scene reload
	for b: Array in [[&"ENGINE", _engine, &"Master"], [&"EFFECTS", _effects, &"Master"], [&"WORLD", 1.0, &"EFFECTS"]]: # WORLD: those effects that a closed car keeps out, see sound.gd
		if AudioServer.get_bus_index(b[0]) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, b[0])
			AudioServer.set_bus_send(AudioServer.bus_count - 1, b[2])
		AudioServer.set_bus_volume_linear(AudioServer.get_bus_index(b[0]), b[1])
