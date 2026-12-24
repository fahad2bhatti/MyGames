extends SceneTree
# The loops must not tick: no jump where a loop joins, no restart while audible, no two car types with the same engine.
#   godot --headless --fixed-fps 60 --path . --script res://tests/sound_test.gd
func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(main)

func _run(main: Node) -> void:
	await process_frame
	main.story.queue_free()
	main.story = null
	paused = false
	var sfx: Node = main.sfx
	var bad := 0
	var seen := {}
	for i in main.car.CARS.size():
		var nm: String = main.car.spec_of(i).name
		sfx.spec = sfx.ENGINES.get(nm, sfx.V10)
		if sfx.spec.has("bands"):
			for k in sfx.spec.bands.size():
				for way in ["on", "off"]:
					if not _joins(_samples(load("res://assets/sound/%s_%d_%s.wav" % [sfx.spec.file, k, way]))):
						bad += 1
						print("  FAIL ", nm, " recording ", k, " ", way, " has a jump at its join")
			seen[str(sfx.spec)] = true
			continue
		for kind: Array in [[sfx.spec.ref, 1.0], [sfx.spec.ref, 0.4], [sfx.spec.idle * sfx.IDLE_REF, 0.7]]:
			var d: PackedFloat32Array = sfx.engine_loop(kind[0], kind[1])
			if not _joins(d):
				bad += 1
				print("  FAIL ", nm, " engine loop has a jump at its join")
		seen[str(sfx.spec)] = true
	if seen.size() != 11: # three F1 repaints share one
		bad += 1
		print("  FAIL ", seen.size(), " different engines, expected 11")
	sfx.spec = sfx.ENGINES.get(main.car.spec.name, sfx.V10)
	for i in main.car.CARS.size(): # reading one frame too far killed the game on the phone
		var other: Node = sfx.get_script().new()
		main.car.spec = main.car.spec_of(i)
		root.add_child(other)
		other.setup(main.car, true)
		for nm: String in other._loops:
			var w: AudioStreamWAV = other._loops[nm].stream
			if w.loop_end < 1000 or w.loop_end >= w.data.size() / 2:
				bad += 1
				print("  FAIL ", main.car.spec.name, " ", nm, " plays past its last frame")
		other.free()
	for nm: String in sfx._loops:
		var d := _samples(sfx._loops[nm].stream)
		if d[-1] == d[0]: # the first frame once more, for the engine: the join to check is the one before it
			d.resize(d.size() - 1)
		if not _joins(d):
			bad += 1
			print("  FAIL ", nm, " loop has a jump at its join")
	# rail contact flickering every frame must blend into one steady scrape
	main.set_process(false)
	var car: VehicleBody3D = main.car
	car.set_physics_process(false)
	car.guard = Callable()
	var starts := 0
	var was := false
	for f in 180:
		car.linear_velocity = Vector3(0, 0, 20)
		car.rail_contact = f % 2 == 0
		sfx.update(1.0 / 60.0, 0.5, 2, 0.0, false)
		var now: bool = sfx._loops.scrape.playing
		starts += int(now and not was)
		was = now
	if starts != 1:
		bad += 1
		print("  FAIL scrape started ", starts, " times in 3 s of rail contact")
	print("RESULT ", bad, " sound problems")
	print("PASS" if bad == 0 else "FAIL")
	quit()

func _samples(w: AudioStreamWAV) -> PackedFloat32Array:
	assert(w.format == AudioStreamWAV.FORMAT_16_BITS and not w.stereo) # what sound.gd counts on for the loop end
	var d := PackedFloat32Array()
	for k in w.data.size() / 2:
		d.append(w.data.decode_s16(k * 2))
	return d

func _joins(d: PackedFloat32Array) -> bool:
	var step := 0.0
	for i in range(1, d.size()):
		step = maxf(step, absf(d[i] - d[i - 1]))
	return absf(d[0] - d[-1]) <= step
