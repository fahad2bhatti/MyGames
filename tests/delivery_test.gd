extends "res://tests/traffic_test.gd"
# Delivery missions: every job can be done in time through traffic; knocks cost cargo; you must stop; late or broken fails.
#   godot --headless --fixed-fps 60 --path . --script res://tests/delivery_test.gd
const Delivery := preload("res://scripts/delivery.gd")
var d: Node

func _title() -> String:
	return d._card.find_children("*", "Label", true, false)[0].text if d._card else ""

func _run() -> void:
	await process_frame
	main.story.free()
	paused = false
	car = main.car
	traffic = Traffic.new()
	traffic._rng.seed = 7
	main.add_child(traffic)
	d = Delivery.new()
	main.story = d
	main.add_child(d)
	d.setup(main, true)
	_check("offer", paused and d.job == 0 and d._card != null, _title())
	d._close()
	await _frames(120)
	_check("clock waits for the first gas", d.time == d.JOBS[0].time, "%.1f" % d.time)

	main._put_car(d.drop, 0.0, 0.0, 25.0)
	await _frames(2)
	_check("driving through is not delivering", not d._done, "%.0f km/h" % (car.linear_velocity.length() * 3.6))

	main._restart()
	await _frames(2)
	var v = traffic.vehicles.filter(func(x) -> bool: return x.kind == "truck" and x.dir > 0.0)[0]
	main._put_car(100, v.off, 0.0, 30.0)
	await _frames(2)
	for i in traffic.vehicles.size():
		traffic.vehicles[i].u = 200.0 + i * 5.0
	v.u = 100.0 + 25.0 / traffic._step
	v.speed = 10.0
	v.cruise = 10.0
	await _frames(90)
	_check("hitting a truck costs cargo once", v.hit and d.cargo < 90.0 and d.cargo > 40.0, "%.0f%% left" % d.cargo)

	main._restart()
	await _frames(2)
	main._put_car(60, 0.0, 0.5, 30.0)
	await _frames(90)
	_check("hitting the guardrail costs cargo", d.cargo < 100.0 and d.cargo > 20.0, "%.0f%% left" % d.cargo)

	d.hit(1000.0)
	await _frames(2)
	_check("broken cargo fails", paused and _title() == "CARGO DESTROYED" and d.next_job() == 0, _title())
	main._restart()
	_check("try again starts clean", not paused and d._card == null and d.cargo == 100.0 and d.time == d.JOBS[0].time and not d._done, "")
	d._run = true
	d.time = 0.01
	await _frames(3)
	_check("late fails", paused and _title() == "TOO LATE" and d.next_job() == 0, _title())

	for i in d.JOBS.size():
		d._offer()
		d._close()
		hits = 0
		var r: Array = await _autopilot(func() -> bool: return d._done, func() -> float: return d.time, d.metres_left)
		_check("job %d %s" % [i + 1, d.JOBS[i].name], d.job == i and d.next_job() == (i + 1) % d.JOBS.size() and _title().contains("DELIVER"), "%s in %.0f s of %.0f, cargo %.0f%%, touched %d" % [_title(), r[0], d.JOBS[i].time, d.cargo, hits])
	print("PASS" if ok else "FAIL")
	quit()
