extends SceneTree
# How much there is to draw: the camera goes along every road of a map, both ways, and lists the places over the budget of a phone.
# Needs a window (nothing is drawn with --headless); a minute for all maps, one at a time:
#   godot --path . --resolution 1280x720 --script res://tests/budget_test.gd -- murree [low] [every 80 m]
const DRAWS := 600         # calls in a frame
const TRIANGLES := 440000  # ...with the shadows; the Pixel 7a holds 60 to 90 FPS below this (measured in Islamabad)
var main: Node

func _initialize() -> void:
	var part := OS.get_cmdline_user_args()
	load("res://scripts/gfx.gd").set_high(not "low" in part)
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", part[0] if part else "open")
	cfg.save("user://map.cfg")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()

func _lines() -> Array: # of the map's roads: points 1 to 5 m apart
	var out := []
	var ring := PackedVector3Array()
	for i in main._trk.size():
		ring.append(Vector3(main._trk[i].x, main._trk_y[i] if i < main._trk_y.size() else 0.0, main._trk[i].y))
	out.append(ring)
	if main.own and main.own.get("_streets"):
		out.append_array(main.own._streets.filter(func(l: PackedVector3Array) -> bool: return l.size() > 30))
	if main.city:
		for l: PackedVector2Array in main.city.map_lines + main.mountain.map_lines:
			var line := PackedVector3Array()
			for q in l:
				var hit: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(q.x, 600, q.y), Vector3(q.x, -100, q.y)))
				if hit:
					line.append(hit.position)
			out.append(line)
	return out

func _run() -> void:
	await process_frame
	paused = false
	main.roam = true
	main._restart()
	for i in 30:
		await physics_frame
	main.set_process(false)
	main.set_physics_process(false)
	main.regions.set_process(false)
	main._hud.visible = false
	main.car.freeze = true
	var part := OS.get_cmdline_user_args()
	var every := float(part[-1]) if part and part[-1].is_valid_float() else 120.0
	var over := []
	var most := [0, 0]
	var sum := [0, 0]
	var views := 0
	for line: PackedVector3Array in _lines():
		var gone := every
		for i in range(1, line.size() - 1):
			gone += line[i].distance_to(line[i - 1])
			if gone < every:
				continue
			gone = 0.0
			var t := (line[i + 1] - line[i - 1]).normalized()
			if t.length() < 0.5 or absf(t.y) > 0.5:
				continue
			for way: float in [1.0, -1.0]:
				var at := line[i] + Vector3.UP * 2.6 + Vector3(-t.z, 0, t.x) * way * 2.5
				main.car.global_position = line[i] + Vector3.UP
				main.cam.look_at_from_position(at, at + t * way * 20.0 - Vector3.UP * 0.6)
				await process_frame
				await RenderingServer.frame_post_draw
				var seen := [RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)]
				views += 1
				for k in 2:
					most[k] = maxi(most[k], seen[k])
					sum[k] += seen[k]
				if seen[0] > DRAWS or seen[1] > TRIANGLES:
					over.append([seen[1] / 1000, seen[0], line[i].round(), int(way), i])
	over.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	print("%s %s: %d views, draws %d on average, at most %d; triangles %d k, at most %d k; over the budget: %d (%.0f %%)" % [main.map_name, "LOW" if "low" in part else "HIGH", views, sum[0] / views, most[0], sum[1] / views / 1000,
		most[1] / 1000, over.size(), 100.0 * over.size() / views])
	for o: Array in over.slice(0, 5):
		print("   %d k triangles, %d draws at %s, way %d, point %d" % o)
	print("textures %d MB, buffers %d MB" % [RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576])
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", "open")
	cfg.save("user://map.cfg")
	print("PASS" if over.is_empty() else "FAIL")
	quit()
