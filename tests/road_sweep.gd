extends SceneTree
# Drives short bursts from many points, offsets and speeds on the valley road and counts sudden sideways/braking kicks
# (> 3 m/s in one tick with no rail or prop touched). Catches seam snags that a single autopilot lap can miss.
#   godot --headless --fixed-fps 60 --path . --script res://tests/road_sweep.gd
var main: Node
var car: VehicleBody3D
func _initialize() -> void:
	var cfg := ConfigFile.new(); cfg.set_value("map","name","open"); cfg.save("user://map.cfg")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main); _run.call_deferred()
func _run() -> void:
	await process_frame
	main.story.queue_free(); main.story = null; paused = false
	car = main.car
	for i in 60: await physics_frame
	main._hint = 0
	var hit: int = int(main._nearest(Vector3(-784,44,147.5)).x)
	print("hit idx ", hit, " road y ", main._trk_y[hit])
	var bad := 0
	var n := 0
	var fell := 0
	var worst := 0.0
	var shown := 0
	var cases := []
	for off in [-2.0,-1.5,-1.0,-0.5,0.0,0.2,0.5,1.0,1.5,2.0]:
		for v0 in [45.0, 55.0, 60.0, 64.0]:
			cases.append([hit - 25, off, v0, 150])
	for i in range(0, main._trk.size(), 8):
		for off in [-1.5, 0.0, 1.5]:
			cases.append([i, off, 55.0, 60])
	if true:
		for cc in cases:
			var off: float = cc[1]
			var v0: float = cc[2]
			main._cp_t = 60.0; main._cp_over = 0.0
			main._put_car(cc[0], off, 0.0, v0)
			var isbad := false
			var pv := car.linear_velocity
			var top := 0.0
			for f in cc[3]:
				var p := car.global_position
				var ni: Vector2 = main._nearest(p)
				var v := maxf(car.linear_velocity.length(), 5.0)
				var k: int = (int(ni.x) + int(clampf(v*0.7,9,45)/6.0) + 1) % main._trk.size()
				var tn: Vector2 = main._tangent(k)
				var tgt: Vector2 = main._trk[k] + Vector2(tn.y, -tn.x) * off
				var fwd := Vector2(car.global_transform.basis.z.x, car.global_transform.basis.z.z).normalized()
				var to := tgt - Vector2(p.x,p.z)
				var d := atan(6.2*sin(fwd.angle_to(to.normalized()))/to.length())
				car.steer_override = clampf(-d/car.steer_lock,-1,1)
				car.throttle_override = 0.6
				await physics_frame
				var nv := car.linear_velocity
				top = maxf(top, nv.length()*3.6)
				var dh := Vector2(nv.x-pv.x, nv.z-pv.z).length()
				var wallhit: bool = car.rail_contact
				for b in car.get_colliding_bodies():
					if b.is_in_group("rail") or b.is_in_group("solid"): wallhit = true
				if wallhit or absf(main._radial_off(car.global_position)) > 7.0: break
				if f > 5 and dh > 3.0 and not isbad:
					isbad = true
					worst = maxf(worst, dh)
					if shown < 6:
						shown += 1
						var st := PhysicsServer3D.body_get_direct_state(car.get_rid())
						var cs := []
						for c in st.get_contact_count(): cs.append([st.get_contact_collider_object(c).get_path() if st.get_contact_collider_object(c) else "", st.get_contact_local_normal(c), car.to_local(st.get_contact_collider_position(c))])
						print("  idx ", cc[0], " off ", off, " v0 ", v0, " f ", f, " p ", car.global_position, " dv ", nv-pv, " pv ", pv, " contacts ", cs)
				pv = nv
			n += 1
			if isbad: bad += 1
			if main._trk_y[int(main._nearest(car.global_position).x)] - car.global_position.y > 10.0: fell += 1
			if top > 320: print("  RUNAWAY top ", top)
	print("RESULT bad ", bad, "/", n, " fell ", fell, " worst dv ", worst)
	print("PASS" if bad == 0 and fell == 0 else "FAIL")
	quit()
