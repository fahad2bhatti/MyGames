extends SceneTree
# Throws the car at the valley guardrail all round the map, both sides, at several angles and speeds, throttle held.
# It must stay between the rails and above the road, never tip over, and drive on after a glancing hit.
#   godot --headless --fixed-fps 60 --path . --script res://tests/barrier_test.gd
func _initialize() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", "open")
	cfg.save("user://map.cfg")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(main)

func _run(main: Node) -> void:
	await process_frame
	main.story.queue_free()
	main.story = null
	paused = false
	var car: RigidBody3D = main.car
	for i in 60:
		await physics_frame
	var runs := 0
	var out := 0
	var fell := 0
	var tipped := 0
	var stuck := 0
	var glancing := 0
	var widest := 0.0
	var n: int = main._trk.size()
	var starts := range(0, n, 24)
	starts.append_array(range(444, 510, 4)) # bridge approach: the deep drops, and the end of its parapet
	for s: int in starts:
		for side: float in [1.0, -1.0]:
			for hit: Array in [[0.15, 60.0], [0.4, 45.0], [0.9, 30.0]]: # angle (rad), speed (m/s)
				main._cp_t = 60.0
				main._cp_over = 0.0
				main._put_car(s, 0.0, hit[0] * side, hit[1])
				car.throttle_override = 0.6
				var worst := 0.0
				var low := 0.0
				var up := 1.0
				for f in 150:
					await physics_frame
					var near: Vector2 = main._nearest(car.global_position)
					var side_road: Vector3 = main.city.where(car.global_position) # through a junction onto one of these: its own rails count
					if side_road.x < 0.0 or side_road.y > main.City.MOUTH and absf(side_road.z) > main.city._rail_off(main.city.links[int(side_road.x)], side_road.y):
						worst = maxf(worst, absf(near.y))
					low = maxf(low, main._trk_y[int(near.x) % n] - car.global_position.y)
					up = minf(up, car.global_transform.basis.y.y)
				runs += 1
				widest = maxf(widest, worst)
				var bad := ""
				if worst > main.GUARD_OFF: out += 1; bad += " OUT"
				if low > 3.0: fell += 1; bad += " FELL"
				if up < 0.7: tipped += 1; bad += " TIPPED"
				if hit[0] < 0.2:
					glancing += 1
					if car.linear_velocity.length() < 10.0: stuck += 1; bad += " STUCK"
				if bad != "":
					print("  sample %d side %d angle %.2f: off %.1f low %.1f up %.2f speed %.0f%s" % [s, side, hit[0], worst, low, up, car.linear_velocity.length() * 3.6, bad])
	print("RESULT %d hits: %d past the rail, %d fell, %d tipped, %d/%d stuck after a glancing hit, widest %.2f m" % [runs, out, fell, tipped, stuck, glancing, widest])
	print("PASS" if out + fell + tipped + stuck == 0 else "FAIL")
	quit()
