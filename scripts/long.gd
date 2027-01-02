extends "res://scripts/pak.gd"
# LONG DRIVE: the whole road from Islamabad to Babusar Top as it really is, a kilometre for a kilometre: Srinagar Highway, M-1,
# Hazara Motorway, Karakoram Highway, and from Mansehra through Balakot, Kaghan and Naran the N-15. tools/make_long.py cuts it into places of 7 to 11 km which regions.gd builds and frees on
# the way, like those of pak.gd; but here one goes over into the next without a tunnel. Two of them know the same ground where
# they meet, and each draws only its own squares of it (OWN).
# So far from 0 the numbers of the graphics chip are too coarse for a view from inside a car. So each place counts from its own
# origin, a multiple of 10 km (the pictures on the ground repeat evenly in that), and regions.gd moves the world at a border.

const Real := preload("res://scripts/long_data.gd")
const Winter := preload("res://scripts/winter.gd")
const CarStand := preload("res://scripts/car_stand.gd")
const FILE := "user://long.cfg" # how far one has come
const TOWNS := [["ISLAMABAD", 0.0, true], ["TAXILA", 28400.0, true], ["HASAN ABDAL", 44500.0, true], ["BURHAN", 58600.0, false], ["HARIPUR", 87900.0, true],
	["SHAH MAQSOOD", 119500.0, false], ["ABBOTTABAD", 130000.0, true], ["QALANDARABAD", 142000.0, false], ["MANSEHRA", 154800.0, true], ["ATTAR SHISHA", 170600.0, false],
	["BALAKOT", 190800.0, true], ["KAWAI", 210500.0, false], ["PARAS", 216500.0, false], ["MAHANDRI", 231500.0, false], ["KAGHAN", 246800.0, true], ["NARAN", 269400.0, true],
	["BATTAKUNDI", 283400.0, false], ["BURAWAI", 298300.0, false], ["BESAL", 311700.0, false], ["LULUSAR LAKE", 317400.0, false], ["BABUSAR TOP", 331900.0, true]] # name, m from Islamabad, a place to drive to and not only one on the way
const STARTS := ["ISLAMABAD", "ABBOTTABAD", "NARAN"] # where a drive can begin
const ROADS := [["BABUSAR ROAD  N-15", 155700.0], ["KARAKORAM HIGHWAY  N-35", 119500.0], ["HAZARA MOTORWAY  M-15", 58600.0], ["MOTORWAY  M-1", 20900.0], ["SRINAGAR HIGHWAY", -1e9]] # from where on

static var goal := "ABBOTTABAD" # where to
static var from := -1.0         # m from Islamabad where the drive begins; below 0: in the city itself
static var facing := 1.0        # there: 1 north, -1 south

var winter: Node3D               # null where no snow lies
var _own: PackedFloat32Array     # per square of the land: 1 if it is this place that draws it
var _earths: Array[ShaderMaterial] = []

static func order() -> Array: # of the places, from south to north
	return Real.PLACES.keys()

static func place_at(m: float) -> String: # the place that this part of the road is in
	var out := "l01"
	for nm: String in Real.PLACES:
		if Real.PLACES[nm].along <= m:
			out = nm
	return out

static func town(nm: String) -> float: # m from Islamabad
	return TOWNS.filter(func(t: Array) -> bool: return t[0] == nm)[0][1]

static func spot(m: float) -> Vector2: # there, on the map of the world
	var nm := place_at(m)
	var r: Array = Real.ROADS[nm]
	var i := clampi(int((m - Real.PLACES[nm].along) / (12.0 * STEP)), 0, r.size() / 2 - 1) # it has every 12th point
	return Vector2(r[2 * i], r[2 * i + 1])

static func kept() -> Dictionary: # what keep() wrote: {m, way, goal} or nothing
	var cfg := ConfigFile.new()
	if cfg.load(FILE) != OK:
		return {}
	var m: Variant = cfg.get_value("long", "m", -1.0)
	var to: Variant = cfg.get_value("long", "goal", "")
	if not m is float or m < 0.0 or m > TOWNS[-1][1] + 6000.0 or not TOWNS.any(func(t: Array) -> bool: return t[0] == to):
		return {}
	return {m = m, way = -1.0 if cfg.get_value("long", "way", 1.0) == -1.0 else 1.0, goal = to}

func keep() -> void: # where the car is, for the next time, and for a scene that is built anew on the way (GRAPHICS)
	var cfg := ConfigFile.new()
	var i := _here(_main.car.global_position)
	var z: Vector3 = _main.car.global_basis.z
	var l := _left(i)
	from = maxf(_shift + i * STEP, 0.0)
	facing = 1.0 if Vector2(-l.y, l.x).dot(Vector2(z.x, z.z)) >= 0.0 else -1.0
	cfg.set_value("long", "m", from)
	cfg.set_value("long", "way", facing)
	cfg.set_value("long", "goal", goal)
	cfg.save(FILE)

func _here(p: Vector3) -> int: # the point of the road next to p
	return clampi(int(_main._nearest(p).x), _open[0], _open[1])

# ---------------- What is different from the places of pak.gd ----------------
func build(main: Node) -> void:
	long = true
	super(main)
	if not motor:
		AIR = {fog_density = 0.0006, fog_sky_affect = 0.2} # as the next place comes into sight 3 km away
	if _cold():
		winter = Winter.new()
		winter.name = "Winter"
		winter.land = self
		add_child(winter)

func _data() -> Dictionary:
	var d: Dictionary = Real.PLACES[place]
	motor = d.motor
	origin = Vector3(d.origin.x, 0, d.origin.y)
	return d

func _file(kind: String) -> String:
	return "res://assets/long_%s.%s" % [place, kind]

func _way_out(line: PackedVector3Array) -> int:
	var all := order()
	var no := all.find(place)
	_shift = _d.along
	_closed = no == all.size() - 1
	_own = _part("OWN")
	if no:
		_seam(all[no - 1], PackedVector3Array([line[1], line[0]]))
	else:
		var back := line.slice(0, _open[0] + 1)
		back.reverse()
		ends.append({to = "islamabad", title = "ISLAMABAD", line = back, mouth = 0})
	if not _closed:
		_seam(all[no + 1], line.slice(-2))
	for k: int in [no - 1, no + 1]: # the small map goes on over the border
		if k >= 0 and k < all.size():
			var r: Array = Real.ROADS[all[k]]
			var l := PackedVector2Array()
			for i in range(0, r.size(), 2):
				l.append(Vector2(r[i] - origin.x, r[i + 1] - origin.z))
			map_lines.append(l)
	return no

func _seam(to: String, line: PackedVector3Array) -> void:
	var way := (line[1] - line[0]).normalized()
	var bar := Borders.bar(half[-1] + 0.9 if line[1] == Vector3(_main._trk[-1].x, _main._trk_y[-1], _main._trk[-1].y) else half[0] + 0.9, false)
	bar.transform = Transform3D(Basis(Vector3.UP, atan2(way.x, way.z)), line[1] - way * 1.5)
	add_child(bar)
	seams.append({to = to, title = "THE ROAD", line = line, bar = bar})

func gate(to: String, on: bool) -> void: # so far off that nobody sees the bar go
	super(to, on)
	for e in seams:
		if e.to == to:
			e.bar.visible = not on
			Borders.shut(e.bar).disabled = on

func _mine(q: Vector2) -> bool:
	var c := Vector2i(((q - _d.AT) / (Land.TILE * _d.CELL)).floor())
	var n: Vector2i = (_d.SIZE - Vector2i.ONE) / Land.TILE
	return c.x >= 0 and c.y >= 0 and c.x < n.x and c.y < n.y and _own[c.y * n.x + c.x] > 0.0

func _drawn(q: Vector2) -> bool:
	return _mine(q)

func _hole(c: Vector2) -> int:
	return super(c) if _mine(c) else 1

func _earth(plain: bool) -> ShaderMaterial:
	var m := super(plain)
	m.set_shader_parameter("frame", Vector2(origin.x, origin.z))
	m.set_shader_parameter("snow", minf(_d.snow, Winter.LINE + 90.0 - _d.sea))
	_earths.append(m)
	return m

func _asphalt() -> ShaderMaterial:
	var m := super()
	m.set_shader_parameter("photo_scale", 0.5) # see origin
	return Winter.road(m, _d.sea) if _cold() else m

func _gravel() -> ShaderMaterial:
	return Winter.road(super(), _d.sea, false) if _cold() else super()

func _cold() -> bool: # does it reach up to where the snow lies?
	return not motor and _high(maxf) > Winter.LINE - 150.0

func _high(pick: Callable) -> float: # m above the sea: maxf or minf of its road
	return Array(_main._trk_y).reduce(pick) + _d.sea

func _frost() -> float:
	return Winter.lies((_high(maxf) + _high(minf)) * 0.5) if _cold() else 0.0

func moved(to: Vector3, seen_from: Vector3) -> void: # regions.gd has put the nodes there, for the place that counts from seen_from
	var by := Vector2(to.x, to.z)
	var box := _mask_box()
	for m in _earths:
		m.set_shader_parameter("at", land.at + by)
		m.set_shader_parameter("box", Vector4(box.x + by.x, box.y + by.y, box.z, box.w))
		m.set_shader_parameter("frame", Vector2(seen_from.x, seen_from.z))

func wide(on: bool) -> void: # the land far around it: only of the place that one is in
	for n in get_children():
		if n.name.begins_with("Mountains"):
			n.visible = on

func start() -> Array:
	var i := roundi((from - _shift) / STEP)
	return _lane(clampi(i, _open[0] + 26, _open[1] - 12), facing) if from >= 0.0 and i >= 0 and i < half.size() else super()

# ---------------- Boards, and the line at the top of the screen ----------------
func _names() -> Array:
	return TOWNS.map(func(t: Array) -> Array: return [t[0], t[1], t[1], t[2]])

func road_name() -> String:
	return ROADS.filter(func(r: Array) -> bool: return _shift + 900.0 >= r[1])[0][0]

func toward(way: int) -> String:
	return "ISLAMABAD" if way < 0 else "ABBOTTABAD" if _shift < town("ABBOTTABAD") - 5000.0 else "BABUSAR TOP"

func loading(p: Vector3) -> String:
	var work: String = slides.call("loading") if slides else ""
	if work:
		return work
	var bar := super(p)
	if bar:
		return bar
	return told(_shift + _here(p) * STEP)

static func told(m: float) -> String: # to who is m from Islamabad
	var left := absf(town(goal) - m)
	return "%s  %s" % [goal, far(left)] if left > 700.0 else "WELCOME TO " + goal

func _slide_boards() -> void: # first of all, and nothing else close to them
	var slide_list: Array = slides.get("list")
	for n in slide_list.size():
		var slide: Dictionary = slide_list[n]
		var labels: Array[Label3D] = []
		for way: int in [1, -1]:
			var edge: int = slide.from if way > 0 else slide.to
			var before := _side.get_child_count()
			if slide.closed:
				board(edge - 34 * way, way, [["ROAD CLOSED", ""], ["LANDSLIDE", ""], ["PLEASE WAIT", ""]], Color(0.58, 0.04, 0.02))
			else:
				board(edge - 34 * way, way, [["ROAD WORKS" if slide.has("work") else "LANDSLIDE", ""], ["KEEP RIGHT" if slide.side * way > 0.0 else "KEEP LEFT", ""]], Color(0.72, 0.34, 0.02))
			for node: Node in _side.get_children().slice(before):
				if node is Label3D:
					labels.append(node)
		slides.call("bind_board", n, labels)
		_busy.append([slide.from - 45, slide.to + 45, 0])
	if bad:
		for way: int in [1, -1]:
			board((bad.spot.from if way > 0 else bad.spot.to) - 30 * way, way, [["NO ASPHALT" if bad.spot.dirt else "POTHOLES", ""], ["GO SLOW", ""]], Color(0.72, 0.34, 0.02))
		_busy.append([bad.spot.from - 41, bad.spot.to + 41, 0])

func _boards() -> void:
	if slides:
		_slide_boards()
	if place in ["l32", "l38"]:
		var stand := CarStand.new()
		stand.name = "CarStand"
		add_child(stand)
		stand.begin(self)
		_busy.append([stand.road_i - 24, stand.road_i + 24, 0]) # no other board before its own
	for way: int in [1, -1]:
		var a := _open[0] if way > 0 else _open[1]
		var b := _open[1] if way > 0 else _open[0]
		if way < 0 and _closed:
			a -= 12
		arch(a + 22 * way, way, [[road_name(), ""], ["%d m ABOVE THE SEA" % height(a + 22 * way), ""]], [], BLUE)
		var i := a + 90 * way
		while (b - i) * way > 90 and ahead(i, way):
			if motor:
				var j := room_at(i, way)
				arch(j, way, ahead(j, way), [], GREEN)
				if (b - i) * way > 420:
					board(i + 190 * way, way, [["SPEED LIMIT", "120"], ["KEEP RIGHT", ""]], BLUE)
					board(i + 290 * way, way, ahead(i + 290 * way, way).slice(0, 2), GREEN, 1)
			else:
				board(i, way, ahead(i, way), GREEN, 1)
				if (b - i) * way > 250:
					board(i + 120 * way, way, [["SPEED LIMIT", "80" if half[i] > 5.0 else "50"], ["KEEP RIGHT", ""]], BLUE)
			i += (390 if motor else 230) * way
		for t: Array in TOWNS:
			var k := roundi((t[1] - _shift) / STEP)
			if not motor and (k - a) * way > 40 and (b - k) * way > 40:
				board(k - 8 * way, way, [[t[0], ""], ["%d m" % height(k), ""]], BLUE)
		if way < 0 and ends:
			board(b - 105 * way, way, [["TUNNEL", "300 m"], ["TO ISLAMABAD", ""]], YELLOW, 1, Color(0.03, 0.03, 0.03))
			board(b - 48 * way, way, [["HEADLIGHTS ON", ""]], BLUE)
		elif way > 0 and _closed:
			board(b - 100 * way, way, [["CHILAS", ""], ["ROAD CLOSED", "300 m"]], Color(0.55, 0.03, 0.02))
	if not motor:
		_bends()
		for t in _side._places(_open[0] + 60, _open[1] - 60, 9.5, 16.0, 3.5, 3):
			_side._tea_house(t, ["CHAI KHANA", "HIGHWAY HOTEL", "CHAI PARATHA"][randi() % 3]).visible = false
	_side._arrows(_open[0] + 8, _open[1] - 8)
