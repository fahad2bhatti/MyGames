extends CanvasLayer
# Story mode ("Junoon Road"): a chapter card before each drive and a result card when the goal is met.
# Chapters 1-4 use the open-world gate race, 5-6 the circuit. main.gd still runs the race; this only tells the
# story, sets the goal and saves progress (user://story.cfg). Edit CHAPTERS to change text or goals.

const SAVE := "user://story.cfg"
const MAP_FILE := "user://map.cfg" # same file main.gd reads: "open" or "circuit"
const CHAPTERS := [
	{"map": "open", "kind": "gates", "goal": 3, "title": "CHAPTER 1 - THE RED ARROW",
		"lines": ["Noorabad Valley. One year since Abbu passed away.",
			"His last project, the Red Arrow, runs again. Ustad Rafiq rebuilt the engine. You rebuilt everything else.",
			"HINA (radio): Bhai, the valley gates are lit. Show this car what it was built for."],
		"goal_text": "Pass 3 gates before the clock runs out.",
		"done": "USTAD RAFIQ: Your father would have smiled. She pulls left under braking. We fix it tonight."},
	{"map": "open", "kind": "gates", "goal": 5, "title": "CHAPTER 2 - LAKE ROAD",
		"lines": ["A letter came this morning: the bank wants the garage loan paid by spring.",
			"Shahbaz 'Sheru' Khan wants to buy Mirza Motors. His company built the Noorabad Ring and wants our land for a hotel.",
			"HINA: Forget him for now. The lake road is fast and the bridge is narrow. Stay on the asphalt."],
		"goal_text": "Pass 5 gates.",
		"done": "HINA: A shop in the village saw that run. They will pay for our tyres this season!"},
	{"map": "open", "kind": "gates", "goal": 7, "title": "CHAPTER 3 - SUNSET RUN",
		"lines": ["The sun drops behind the peaks and the valley turns gold.",
			"SHERU (radio): Nice toy, Mirza. Sell me the garage and I will give you a real car.",
			"USTAD RAFIQ: Do not answer him. Answer with the stopwatch."],
		"goal_text": "Pass 7 gates.",
		"done": "SHERU: ...Not bad. See you at the Gate Run. Do not be late."},
	{"map": "open", "kind": "gates", "goal": 10, "title": "CHAPTER 4 - THE GATE RUN",
		"lines": ["Every winter the valley holds the Gate Run. Clear ten gates and you win a seat in the Noorabad Grand Prix.",
			"The prize money would clear the loan. Losing means signing Sheru's papers.",
			"HINA: The whole village is watching. No pressure, bhai."],
		"goal_text": "Pass 10 gates.",
		"done": "You cleared the Gate Run. The Noorabad Ring is open for the Red Arrow."},
	{"map": "circuit", "kind": "laps", "goal": 1, "title": "CHAPTER 5 - QUALIFYING",
		"lines": ["The Noorabad Ring: full stands, red and white kerbs, Sheru's banners everywhere.",
			"USTAD RAFIQ: Learn the braking boards. One clean lap puts us on the grid."],
		"goal_text": "Complete 1 lap.",
		"done": "HINA: We are on the grid! Tomorrow is race day."},
	{"map": "circuit", "kind": "race", "goal": 1, "title": "CHAPTER 6 - NOORABAD GRAND PRIX",
		"lines": ["Race day. Three laps for the garage, for Abbu, for the valley.",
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
			[["START", Color(0.3, 0.9, 0.4), _close]])
	else:
		_show(CHAPTERS[nxt]["title"], "This chapter is on the %s." % ("valley road" if CHAPTERS[nxt]["map"] == "open" else "Noorabad Ring circuit"), "",
			[["GO THERE", Color(0.3, 0.9, 0.4), _switch_map.bind(CHAPTERS[nxt]["map"])], ["FREE DRIVE", Color(0.4, 0.8, 1.0), _close]])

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
	var buttons := [["KEEP DRIVING", Color(0.4, 0.8, 1.0), _close]]
	if chapter + 1 < CHAPTERS.size():
		buttons.push_front(["NEXT CHAPTER", Color(0.3, 0.9, 0.4), _switch_map.bind(CHAPTERS[chapter + 1]["map"])])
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
	get_tree().paused = true
	var ui: Vector2 = main._ui_size
	var root := ColorRect.new()
	root.color = Color(0.02, 0.03, 0.05, 0.82)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	_card = root
	var t := _label(title, 0.07, Color(1.0, 0.8, 0.25))
	t.position = Vector2(ui.x * 0.1, ui.y * 0.08); t.size = Vector2(ui.x * 0.8, ui.y * 0.1)
	root.add_child(t)
	var b := _label(body, 0.042, Color(0.95, 0.96, 1.0))
	b.position = Vector2(ui.x * 0.12, ui.y * 0.21); b.size = Vector2(ui.x * 0.76, ui.y * 0.46)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(b)
	if goal != "":
		var g := _label(goal, 0.045, Color(0.45, 1.0, 0.6))
		g.position = Vector2(ui.x * 0.1, ui.y * 0.68); g.size = Vector2(ui.x * 0.8, ui.y * 0.07)
		root.add_child(g)
	for i in buttons.size():
		var d: Array = buttons[i]
		var x := 0.5 - 0.13 * buttons.size() + 0.26 * i + 0.01
		var btn: Button = main._mk_btn(d[0], d[1], Vector2(x, 0.8), Vector2(0.24, 0.13), 0.05)
		btn.pressed.connect(d[2])
		root.add_child(btn)

func _label(text: String, frac: float, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", int(main._ui_size.y * frac))
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	return l
