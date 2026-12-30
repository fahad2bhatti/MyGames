extends SceneTree
# The WEATHER button goes round clear, rain, fog and night on both maps: lights, rain and wet road follow, clear comes
# back exactly, and the choice is remembered. The day has 24 hours: sun, moon and lamps follow the clock, which goes on from drive
# to drive. A tunnel is dark and echoes. Also: the clocks wait until the car really drives.
#   godot --headless --fixed-fps 60 --path . --script res://tests/weather_test.gd
var main: Node
var ok := true

func _initialize() -> void:
	_run.call_deferred()

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _load(map_name: String) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", map_name)
	cfg.save("user://map.cfg")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.story.queue_free()
	main.story = null
	paused = false
	await process_frame

func _look() -> Array:
	var w: Node = main.weather
	return [w._sky.get_shader_parameter("gleam"), main._env.fog_density, main._env.fog_sky_affect, w._sky.get_shader_parameter("top_col"), w._roads.map(func(r: Array) -> Variant:
		return r[0].get_shader_parameter("rough_lo") if r[0] is ShaderMaterial else r[0].roughness)]

func _hours() -> void:
	await _load("open")
	var w: Node = main.weather
	_check(absf(main.hour - 10.0) < 0.1, "a new player starts in the morning: %.2f h" % main.hour)
	for want: Array in [[12.0, false, 1.2, 1.3], [17.5, false, 0.7, 1.1], [22.0, true, 0.25, 0.35], [3.0, true, 0.25, 0.35], [6.6, false, 0.7, 1.1]]: # hour, lamps, the light's strength
		main.hour = want[0]
		for i in 40: # the lamps hear of it twice a second
			await process_frame
		var light: float = main._sun.light_energy
		_check(w._lamp.visible == want[1] and light > want[2] and light < want[3] and (main.night > 0.99) == want[1] and w._sky.get_shader_parameter("night") == main.night,
			"%.1f h: headlights %s, light %.2f, night %.2f" % [want[0], w._lamp.visible, light, main.night])
		_check(main._sun.global_basis.z.y > 0.1, "   it comes from above")
	main.hour = 18.0
	main.daylight()
	var last: float = main._sun.light_energy
	var jump := 0.0
	while main.hour < 19.2: # the sun goes and the moon comes without a flash
		main.hour += 0.002
		main.daylight()
		jump = maxf(jump, absf(main._sun.light_energy - last))
		last = main._sun.light_energy
	_check(jump < 0.02, "dusk: the light changes by %.3f at most" % jump)
	main.hour = 23.995
	for i in 60:
		await process_frame
	_check(main.hour < 0.1, "midnight: the clock goes on at %.3f h" % main.hour)
	main.hour = 21.0
	main.free()
	await _load("open")
	_check(absf(main.hour - 21.0) < 0.1 and main.weather._lamp.visible, "the next drive goes on at %.2f h, lamps %s" % [main.hour, main.weather._lamp.visible])

func _tunnel() -> void:
	var w: Node = main.weather
	var hw: RefCounted = main.city.links[0]
	var bus := AudioServer.get_bus_index(&"ENGINE")
	main.hour = 12.0
	for s: float in [300.0, 700.0, 1400.0]:
		main._set_car(main.city.point(hw, s, -5.0), main.city.dir_at(hw, s), 0.0)
		for i in 90:
			await process_frame
		var deep: bool = main.city.in_tunnel(main.car.global_position)
		_check(deep == (s == 700.0) and w._lamp.visible == deep and AudioServer.is_bus_effect_enabled(bus, 1) == deep and (main._env.background_energy_multiplier < 0.5) == deep and (main._env.ambient_light_sky_contribution < 0.5) == deep,
			"noon, highway %d m, tunnel %s: headlights %s, echo %s, light of the sky %.2f" % [s, deep, w._lamp.visible, AudioServer.is_bus_effect_enabled(bus, 1), main._env.background_energy_multiplier])

func _run() -> void:
	var car_script: GDScript = load("res://scripts/car.gd")
	var picked: int = car_script.pick()
	car_script.set_pick(19) # NAFEES GT: has headlights, the F1 has none
	for map_name in ["open", "circuit"]:
		await _load(map_name)
		var w: Node = main.weather
		for i in 240:
			await physics_frame
		var clock: float = 60.0 - main._cp_t if main.open_world else main._lap_time
		_check(clock == 0.0, "%s: clock waits for the car (%.2f s gone after 4 s standing)" % [map_name, clock])
		main.car.throttle_override = 1.0
		for i in 60:
			await physics_frame
		main.car.throttle_override = 0.0
		_check(main._cp_run if main.open_world else main._lap_run, "%s: clock starts once it drives" % map_name)
		var traffic: Node = null
		if main.open_world:
			traffic = load("res://scripts/traffic.gd").new()
			main.add_child(traffic)
		var button: Button = main._pause_ui.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text.begins_with("WEATHER"))[0]
		_check(w.mode == "CLEAR" and w._roads.size() > 0, "%s: starts clear, %d road materials" % [map_name, w._roads.size()])
		var clear := _look()
		var sun: float = main._sun.light_energy
		for want in ["RAIN", "FOG", "NIGHT", "CLEAR"]:
			button.pressed.emit()
			await process_frame
			await process_frame
			var lit: bool = w._lamp.visible and (traffic == null or traffic.vehicles.all(func(v) -> bool: return v.glow.visible))
			var cfg := ConfigFile.new()
			cfg.load(w.FILE)
			_check(w.mode == want and button.text.ends_with(want) and cfg.get_value("weather", "name") == want and lit == (want != "CLEAR") and w._rain.visible == (want == "RAIN") and (main.sfx.rain > 0.0) == (want == "RAIN"),
				"%s: %s, headlights %s" % [map_name, want, "on" if lit else "off"])
			_check(w._halos.size() == 2 and w._halos.all(func(h: Node3D) -> bool: return h.visible == (want != "CLEAR") and h.position.z > 1.0), "%s: %s, glow on the player's two headlights" % [map_name, want])
			_check(w._roads.all(func(r: Array) -> bool: return not r[0] is ShaderMaterial or (r[0].get_shader_parameter("wet") == 1.0) == (want == "RAIN")), "%s: %s, road wet only in the rain" % [map_name, want])
			main.car.linear_velocity = main.car.global_basis.z * 20.0
			for i in 3:
				await physics_frame
				await process_frame
			_check(w._spray.size() == 2 and w._spray.all(func(p: CPUParticles3D) -> bool: return p.emitting == (want == "RAIN")), "%s: %s, spray behind the wheels only in the rain" % [map_name, want])
			if want == "RAIN":
				var slant := rad_to_deg((w._rain.multimesh.mesh.material.get_shader_parameter("streak") as Vector3).angle_to(Vector3.DOWN))
				_check(slant > 5.0 and slant < 25.0, "%s: at %.0f km/h the rain still falls, %.0f deg from straight down" % [map_name, main.car.linear_velocity.length() * 3.6, slant])
			_check((_look() == clear) == (want == "CLEAR") and (absf(main._sun.light_energy - sun) < 0.02) == (want == "CLEAR"), "%s: %s sky, fog and road" % [map_name, want])
		if map_name == "open":
			w.next()
		main.free()
		if map_name == "open": # RAIN was saved: the next start must pick it up; then back to clear
			await _load("open")
			_check(main.weather.mode == "RAIN" and main.weather._rain.visible, "remembered after a restart")
			main.free()
			DirAccess.remove_absolute("user://weather.cfg")
	await _hours()
	await _tunnel()
	main.free()
	car_script.set_pick(picked)
	print("PASS" if ok else "FAIL")
	quit()
