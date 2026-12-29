extends SceneTree
# Upgrades: saved per car, every part exists for every car and sits on it, stock changes nothing, wild numbers are safe.
#   godot --headless --path . --script res://tests/tuning_test.gd

const Car := preload("res://scripts/car.gd")
const Tuning := preload("res://scripts/tuning.gd")

var ok := true

func _check(good: bool, what: String) -> void:
	print(("  ok   " if good else "  FAIL ") + what)
	ok = ok and good

func _initialize() -> void:
	_run.call_deferred()

func _meshes(n: Node) -> Array:
	return n.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.mesh and m.is_visible_in_tree())

func _run() -> void:
	var stock := Tuning.unpack(0)
	for i in Car.garage():
		var spec := Car.spec_of(i)
		_check(Tuning.of(i) == stock and Tuning.tuned(spec, stock) == spec, "%s: stock is the car as it was" % spec.name)
	Tuning.fit(6, "engine", 3)
	Tuning.fit(6, "paint", 8)
	Tuning.fit(2, "kit", 1)
	_check(Tuning.of(6).engine == 3 and Tuning.of(6).paint == 8 and Tuning.of(6).kit == 0 and Tuning.of(2).kit == 1 and Tuning.of(0) == stock, "saved for each car on its own")
	for n: int in [-1, 1 << 62, -(1 << 60), 0x777777]:
		var t := Tuning.unpack(n)
		_check(Tuning.PARTS.keys().all(func(p): return t[p] >= 0 and t[p] < Tuning.PARTS[p].size()) and Tuning.unpack(Tuning.pack(t)) == t, "a wild number from another phone is safe: %d" % n)
	for i in Car.garage():
		if i in [1, 2]: # repaints of car 0
			continue
		var bad := []
		for part: String in Tuning.PARTS:
			for option in range(1, Tuning.PARTS[part].size()):
				var tune := stock.duplicate()
				tune[part] = option
				var spec := Tuning.tuned(Car.spec_of(i), tune)
				var model: Node3D = load(spec.model).instantiate()
				root.add_child(model)
				var before := _meshes(model).size()
				Tuning.dress(model, spec, tune)
				var fitted := _meshes(model).filter(func(m): return str(m.name).get_slice("_", 0) in ["Spoiler", "Kit", "Rim", "Disc", "Caliper", "Rest"] and str(m.name).get_slice("_", 1).left(1).is_valid_int() or m.name == "Rest")
				var want: int = 0 if spec.style == "BIKE" else {engine = 0, brakes = 5, paint = 0, spoiler = 1, rims = 9, kit = 1}[part] # the engine is not seen, a bike keeps its own parts
				if fitted.filter(func(m): return m.name != "Rest").size() != want:
					bad.append("%s %d: %d parts of %d" % [part, option, fitted.size(), want])
				for m: MeshInstance3D in fitted:
					var box: AABB = m.global_transform * m.get_aabb()
					if not AABB(Vector3(-1.35, -0.03, -2.9), Vector3(2.7, 2.23, 6.1)).encloses(box):
						bad.append("%s sticks out: %s" % [m.name, box])
				if part == "rims" and want:
					for key in ["FL", "FR", "RL", "RR"]: # each new wheel stands where the old one was
						var w: Node3D = model.find_children("Wheel_%s*" % key, "", true, false)[0]
						var rim: Node3D = w.get_node("Rim_%d_%s" % [option, key])
						if rim.global_position.distance_to(w.global_position) > 0.01:
							bad.append("%s is off its hub" % rim.name)
				model.free()
		_check(bad.is_empty(), "%s: all parts fit %s" % [Car.CARS[i].name, "; ".join(bad.slice(0, 4))])
	print("PASS" if ok else "FAIL")
	quit()
