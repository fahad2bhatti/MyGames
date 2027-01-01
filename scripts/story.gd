extends CanvasLayer
# Story mode ("Junoon Road"): a chapter card before each drive and a result card when the goal is met.
# Chapters 1-4 use the open-world gate race, 5-6 the circuit. main.gd still runs the race; this only tells the
# story, sets the goal and saves progress (user://story.cfg). Edit CHAPTERS to change text or goals.

const Look := preload("res://scripts/look.gd")
const SAVE := "user://story.cfg"
const MAP_FILE := "user://map.cfg" # same file main.gd reads: "open" or "circuit"
const CHAPTERS := [
	{"map": "open", "kind": "gates", "goal": 3, "title": "CHAPTER 1 - THE RED ARROW",
		"lines": ["Larkhaven Valley. One year since Dad passed away.",
			"His last project, the Red Arrow, runs again. Old Rafiq rebuilt the engine. You rebuilt everything else.",
			"HINA (radio): Okay, the valley gates are lit. Show this car what it was built for."],
		"goal_text": "Pass 3 gates before the clock runs out.",
		"done": "RAFIQ: Your father would have smiled. She pulls left under braking. We fix it tonight."},
	{"map": "open", "kind": "gates", "goal": 5, "title": "CHAPTER 2 - LAKE ROAD",
		"lines": ["A letter came this morning: the bank wants the garage loan paid by spring.",
			"Shahbaz 'Sheru' Khan wants to buy Mirza Motors. His company built the Larkhaven Ring and wants our land for a hotel.",
			"HINA: Forget him for now. The lake road is fast and the bridge is narrow. Stay on the asphalt."],
		"goal_text": "Pass 5 gates.",
		"done": "HINA: A shop in the village saw that run. They will pay for our tyres this season!"},
	{"map": "open", "kind": "gates", "goal": 7, "title": "CHAPTER 3 - SUNSET RUN",
		"lines": ["The sun drops behind the peaks and the valley turns gold.",
			"SHERU (radio): Nice toy, Mirza. Sell me the garage and I will give you a real car.",
			"RAFIQ: Do not answer him. Answer with the stopwatch."],
		"goal_text": "Pass 7 gates.",
		"done": "SHERU: ...Not bad. See you at the Gate Run. Do not be late."},
	{"map": "open", "kind": "gates", "goal": 10, "title": "CHAPTER 4 - THE GATE RUN",
		"lines": ["Every winter the valley holds the Gate Run. Clear ten gates and you win a seat in the Larkhaven Grand Prix.",
			"The prize money would clear the loan. Losing means signing Sheru's papers.",
			"HINA: The whole village is watching. No pressure, brother."],
		"goal_text": "Pass 10 gates.",
		"done": "You cleared the Gate Run. The Larkhaven Ring is open for the Red Arrow."},
	{"map": "circuit", "kind": "laps", "goal": 1, "title": "CHAPTER 5 - QUALIFYING",
		"lines": ["The Larkhaven Ring: full stands, red and white kerbs, Sheru's banners everywhere.",
			"RAFIQ: Learn the braking boards. One clean lap puts us on the grid."],
		"goal_text": "Complete 1 lap.",
		"done": "HINA: We are on the grid! Tomorrow is race day."},
	{"map": "circuit", "kind": "race", "goal": 1, "title": "CHAPTER 6 - LARKHAVEN GRAND PRIX",
		"lines": ["Race day. Three laps for the garage, for Dad, for the valley.",
			"SHERU: Last chance, Mirza. Sign now and walk away.",
			"AYAAN: The Red Arrow does not walk."],
		"goal_text": "Finish all 3 laps.",
		"done": "The Red Arrow crosses the line. Mirza Motors stays open, and the valley has a new driver. Season 2 coming soon."},
]

var main: Node
var chapter := -1 # chapter being played this drive; -1 = free drive
var _done := false
var drop := -1 # delivery.gd: road sample of the destination; -1 = normal gate race
var _card: Control

func setup(m: Node, open_world: bool) -> void:
	main = m
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	var nxt := _next()
	if nxt >= CHAPTERS.size():
		return # story finished: free drive
	var here := "open" if open_world else "circuit"
	if CHAPTERS[nxt]["map"] == here:
		chapter = nxt
		_show(CHAPTERS[nxt]["title"], "\n\n".join(CHAPTERS[nxt]["lines"]), "GOAL: " + CHAPTERS[nxt]["goal_text"],
			[["START", _close]])
	else:
		_show(CHAPTERS[nxt]["title"], "This chapter is on the %s." % ("valley road" if CHAPTERS[nxt]["map"] == "open" else "Larkhaven Ring circuit"), "",
			[["GO THERE", _switch_map.bind(CHAPTERS[nxt]["map"])], ["FREE DRIVE", _close]])

# Called by main.gd.
func gate_passed(gates: int) -> void:
	_check("gates", gates)

func lap_done(laps: int) -> void:
	_check("laps", laps)

func race_finished() -> void:
	_check("race", 1)

func restarted() -> void: # the next three are for delivery.gd
	pass

func hit(_damage: float) -> void: # also called by traffic.gd
	pass

func tick(_delta: float) -> void:
	pass

func _check(kind: String, value: int) -> void:
	if chapter < 0 or _done or CHAPTERS[chapter]["kind"] != kind or value < CHAPTERS[chapter]["goal"]:
		return
	_done = true
	var cfg := ConfigFile.new()
	cfg.load(SAVE)
	cfg.set_value("story", "next", maxi(_next(), chapter + 1))
	cfg.save(SAVE)
	var buttons := [["KEEP DRIVING", _close]]
	if chapter + 1 < CHAPTERS.size():
		buttons.push_front(["NEXT CHAPTER", _switch_map.bind(CHAPTERS[chapter + 1]["map"])])
	_show("CHAPTER COMPLETE", CHAPTERS[chapter]["done"], "", buttons)

func _next() -> int:
	var cfg := ConfigFile.new()
	cfg.load(SAVE)
	return cfg.get_value("story", "next", 0)

func _switch_map(map_name: String) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("map", "name", map_name)
	cfg.save(MAP_FILE)
	get_tree().paused = false
	get_tree().reload_current_scene()

func _close() -> void:
	if _card:
		_card.queue_free()
		_card = null
	if not main._pause_ui.visible: # app was backgrounded under the card: stay on the pause menu
		get_tree().paused = false

func _show(title: String, body: String, goal: String, buttons: Array) -> void:
	if _card:
		_card.queue_free()
	if not main._cam_ready: # right after the start the camera still lies under the ground, and the pause would leave it there
		main._process(0.0)
	get_tree().paused = true
	var k: float = main._ui_size.y / 390.0
	var root := ColorRect.new()
	root.color = Color(0.02, 0.025, 0.035, 0.4)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	_card = root
	main._hud.visible = false
	root.tree_exiting.connect(func():
		if _card == null or _card == root: # not when another card took its place
			main._hud.visible = not main._pause_ui.visible)
	root.add_child(Look.shade(Vector2(0, 1), Vector2(0.55, -0.4), 0.95))
	var margin := Look.margin(k, 26.0)
	root.add_child(margin)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_END
	col.add_theme_constant_override("separation", roundi(10 * k))
	margin.add_child(col)
	if " - " in title: # "CHAPTER 1 - THE RED ARROW"
		col.add_child(Look.label(title.get_slice(" - ", 0), 17, Look.YELLOW, k))
	col.add_child(Look.label(title.get_slice(" - ", 1) if " - " in title else title, 34, Look.TEXT, k))
	var b := Look.label(body, 15.5, Look.TEXT, k)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_constant_override("line_spacing", 0)
	col.add_child(b)
	if goal != "":
		col.add_child(Look.label(goal, 18, Look.YELLOW, k))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(12 * k))
	col.add_child(row)
	for d: Array in buttons:
		var btn := Look.button(d[0], 21, d == buttons[0], k)
		btn.custom_minimum_size = Vector2(190, 52) * k
		btn.pressed.connect(d[1])
		row.add_child(btn)
	(row.get_child(0) as Button).grab_focus()
