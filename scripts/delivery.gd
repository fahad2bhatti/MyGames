extends "res://scripts/story.gd"
# Delivery missions on the valley road: bring the cargo to the yellow gate in time and stop there. Every knock against
# the traffic or the guardrail breaks some of it. Uses story.gd's card; started from the menu. Edit JOBS to change them.

const STOP_ZONE := 14.0 # m before or after the gate that still counts as there
const STOP_KMH := 8.0
const JOBS := [ # dist: m from the start (the road is a 5.3 km ring: at most 4.7 km), time: s, frail: how easily it breaks
	{"name": "Vegetables", "dist": 1200.0, "time": 55.0, "frail": 0.6, "text": "Fresh vegetables for the village market. A small knock will not hurt them."},
	{"name": "Glassware", "dist": 2000.0, "time": 80.0, "frail": 1.3, "text": "Tea glasses for the lake hotel. They break easily, so keep away from the trucks."},
	{"name": "Medicine", "dist": 2900.0, "time": 105.0, "frail": 1.0, "text": "The clinic is waiting for this box. There is little time to spare."},
	{"name": "Wedding cake", "dist": 3800.0, "time": 140.0, "frail": 2.0, "text": "Three floors of cream. One hard knock and there is no cake."},
	{"name": "Race engine", "dist": 4600.0, "time": 160.0, "frail": 1.0, "text": "Ustad Rafiq needs this engine today. It is a long way, so keep the speed up."},
]

var job := 0
var cargo := 100.0
var time := 0.0
var _run := false
var _hit_t := 0.0 # s the last loss stays on the HUD
var _lost := 0

static func next_job() -> int:
	var cfg := ConfigFile.new()
	cfg.load(SAVE)
	return clampi(cfg.get_value("delivery", "next", 0), 0, JOBS.size() - 1)

func setup(m: Node, _open_world: bool) -> void:
	main = m
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_offer()

func _offer() -> void:
	job = next_job()
	main._restart()
	var j: Dictionary = JOBS[job]
	_show("DELIVERY %d OF %d - %s" % [job + 1, JOBS.size(), j.name.to_upper()], j.text + "\n\nStop at the yellow gate. Every knock breaks some of the cargo.",
		"%.1f km in %d seconds" % [j.dist / 1000.0, j.time], [["START", Color(0.3, 0.9, 0.4), _close]])

# Called by main.gd at the end of every restart.
func restarted() -> void:
	_close()
	cargo = 100.0
	time = JOBS[job].time
	_run = false
	_done = false
	_hit_t = 0.0
	drop = roundi(JOBS[job].dist / _step())
	main._move_gate()

func hit(damage: float) -> void:
	if _done:
		return
	_lost = ceili(minf(damage * JOBS[job].frail, cargo))
	cargo = maxf(cargo - _lost, 0.0)
	_hit_t = 1.5

# Called by main.gd every frame in place of the gate race.
func tick(delta: float) -> void:
	if _done:
		return
	_run = _run or main.car.gear != 0
	if _run:
		time = maxf(time - delta, 0.0)
	_hit_t -= delta
	var left := metres_left()
	var here := absf(left) < STOP_ZONE
	var where := "STOP HERE" if here else ("%.1f km" % (left / 1000.0) if left > 0.0 else "GO BACK %d m" % -left)
	main.lap_label.text = "%s   TIME %d   CARGO %d%%" % [where, ceili(time), cargo] + ("  -%d" % _lost if _hit_t > 0.0 else "")
	if _hit_t > 0.0:
		main.lap_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.25))
	if cargo <= 0.0:
		_end(false, "CARGO DESTROYED", "Too many knocks. Nothing is left of it.")
	elif here and main.car.linear_velocity.length() * 3.6 < STOP_KMH:
		_end(true, "PERFECT DELIVERY" if cargo >= 100.0 else "DELIVERED", "Cargo %d%%, with %d seconds to spare.\n\nClose pass points: %d" % [cargo, time, main.score])
	elif time <= 0.0:
		_end(false, "TOO LATE", "The time ran out %.1f km from the gate." % (absf(left) / 1000.0))

func _end(good: bool, title: String, body: String) -> void:
	_done = true
	main._set_paused(true) # lets go of held buttons
	main._pause_ui.visible = false
	main.sfx.one("gate" if good else "time_up")
	if good:
		var cfg := ConfigFile.new()
		cfg.load(SAVE)
		cfg.set_value("delivery", "next", (job + 1) % JOBS.size())
		cfg.save(SAVE)
	_show(title, body, "", [["NEXT JOB", Color(0.3, 0.9, 0.4), _offer] if good else ["TRY AGAIN", Color(0.3, 0.9, 0.4), main._restart],
		["MENU", Color(0.4, 0.8, 1.0), func() -> void: main.menu.open("menu")]])

# Negative once past the gate. The road is a ring, so the last tenth of it counts as "past" and the rest as "ahead".
func metres_left() -> float:
	var n: int = main._trk.size()
	return wrapf(drop - main._nearest(main.car.global_position).x, -n * 0.1, n * 0.9) * _step()

func _step() -> float: # m between road samples
	return main._trk[0].distance_to(main._trk[1])
