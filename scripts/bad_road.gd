extends Node3D
# A stretch of bad road now and then on the mountain half of LONG DRIVE, never in a place that has a landslide on the same
# drive: asphalt full of potholes, or no asphalt at all. The holes are real: the wheels drop into them, who goes slowly or
# round them feels little. way_traffic.gd slows down there. Test: tests/bad_road_test.gd

const Gfx := preload("res://scripts/gfx.gd")
const Kit := preload("res://scripts/city_kit.gd")
const FINE := 8          # rows of its surface to each point of the road (3 m)
const ACROSS := 0.4      # m between the points of a row
const LOOK := """	float deep = COLOR.r + (d.r - 0.5) * 0.30 + (d.g - 0.5) * 0.22; // ragged edges, finer than the mesh
	col *= 1.0 - 0.35 * smoothstep(0.50, 0.66, texture(detail, wp.xz * 0.11).r); // worn in patches
	col = mix(col, vec3(0.115, 0.094, 0.070) * mix(0.6, 1.3, d.g), smoothstep(0.08, 0.28, deep) * 0.8 * step(0.01, COLOR.r)); // crumbled
	col = mix(col, vec3(0.024, 0.019, 0.014) * mix(0.6, 1.5, d.g), smoothstep(0.34, 0.56, deep));
	ALBEDO = col;"""

var land: Node3D
var spot := {} # {from, to: points of the road, dirt, holes: [[m from its beginning, m to the left, radius, depth]]}
var _main: Node: # regions.gd gives the land another one when it joins the drive
	get:
		return land._main
var _in := {} # wheel -> it is in a hole

static func plan(land: Node, slides: Array) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([land.drive, land.place, "bad road"])
	if land.drive and (slides or rng.randf() > 0.75):
		return {}
	var dirt: bool = rng.randf() < 0.5 if land.drive else int(land.place.right(2)) % 2 == 1
	for k in 60:
		var long := rng.randi_range(40, 70) if dirt else rng.randi_range(28, 46)
		var from := rng.randi_range(land._open[0] + 80, maxi(land._open[1] - 80 - long, land._open[0] + 80))
		if _free(land, from, from + long, slides):
			return {from = from, to = from + long, dirt = dirt, holes = _holes(land, from, from + long, dirt, rng)}
	return {}

static func _free(land: Node, from: int, to: int, slides: Array) -> bool:
	for s: Dictionary in slides:
		if from < s.to + 90 and to > s.from - 90:
			return false
	for b: Array in land._d.get("decks", []):
		if from < b[1] + 12 and to > b[0] - 12:
			return false
	for i in range(from - 10, to + 11, 5):
		if i > land._open[1] - 60 or land._beside(land.on(i, 0.0)):
			return false
	return true

static func _holes(land: Node, from: int, to: int, dirt: bool, rng: RandomNumberGenerator) -> Array:
	var out := []
	var m: float = (to - from) * land.STEP
	for k in int(m / (9.0 if dirt else 4.5)):
		var s := rng.randf_range(4.0, m - 4.0)
		var r := rng.randf_range(0.6, 1.05)
		var room: float = land.half[from + int(s / land.STEP)] - r - 0.5
		out.append([s, rng.randf_range(-room, room), r, rng.randf_range(0.05, 0.10) * (0.7 if dirt else 1.0)])
	return out

func lay(road: Node3D, what: Dictionary) -> void:
	land = road
	spot = what
	var rows: int = (spot.to - spot.from) * FINE + 1
	var wide := 0.0
	for i in range(spot.from, spot.to + 1):
		wide = maxf(wide, land.half[i])
	var cols := ceili(2.0 * wide / ACROSS) + 1
	var m: float = (spot.to - spot.from) * land.STEP
	var g := Kit.Geo.new()
	var down := PackedFloat32Array() # 0..1, how deep each point lies in a hole
	down.resize(rows * cols)
	var dip := down.duplicate()
	for h: Array in spot.holes:
		for j in range(maxi(int((h[0] - h[2]) / land.STEP * FINE), 0), mini(ceili((h[0] + h[2]) / land.STEP * FINE), rows - 1) + 1):
			var half := _half(j)
			for c in cols:
				var d: float = Vector2(j * land.STEP / FINE - h[0], (1.0 - 2.0 * c / (cols - 1)) * half - h[1]).length() / h[2]
				var share := 1.0 - smoothstep(0.35, 1.0, d)
				down[j * cols + c] = maxf(down[j * cols + c], share)
				dip[j * cols + c] = maxf(dip[j * cols + c], share * h[3])
	for j in rows:
		Gfx.rest()
		var s: float = j * land.STEP / FINE
		var i: int = mini(spot.from + j / FINE, spot.to - 1)
		var f: float = float(j) / FINE - (i - spot.from)
		var half := _half(j)
		var left: Vector3 = land.on(i, land.half[i]).lerp(land.on(i + 1, land.half[i + 1]), f) # the same edge as the asphalt before and after it
		var right: Vector3 = land.on(i, -land.half[i]).lerp(land.on(i + 1, -land.half[i + 1]), f)
		for c in cols:
			var off := (1.0 - 2.0 * c / (cols - 1)) * half
			var even := smoothstep(0.0, 3.0, s) * smoothstep(0.0, 3.0, m - s) * smoothstep(0.0, 0.6, half - absf(off)) # at its edges it meets the rest
			var wave := 0.5 * sin(s * 2.1 + off * 0.7) + 0.5 * sin(s * 0.9 - off * 1.3)
			g.v.append(left.lerp(right, float(c) / (cols - 1)) + Vector3.DOWN * even * (dip[j * cols + c] + (0.5 + 0.5 * wave) * (0.035 if spot.dirt else 0.015)))
			g.uv.append(Vector2(99.0, s)) # nobody has painted lines here
			g.uv2.append(Vector2.ZERO)
			g.col.append(Color(down[j * cols + c], 0.0, 0.0))
	for j in rows:
		for c in cols:
			var k := j * cols + c
			var along := g.v[mini(j + 1, rows - 1) * cols + c] - g.v[maxi(j - 1, 0) * cols + c]
			var over := g.v[j * cols + maxi(c - 1, 0)] - g.v[j * cols + mini(c + 1, cols - 1)]
			g.n.append(along.cross(over).normalized())
			if j < rows - 1 and c < cols - 1:
				g.idx.append_array([k, k + cols, k + cols + 1, k, k + cols + 1, k + 1])
	var mi := MeshInstance3D.new()
	mi.name = "GravelRoad" if spot.dirt else "RoadBroken" # car.gd reads the grip from it
	mi.mesh = g.mesh()
	mi.material_override = surface(land, spot.dirt)
	mi.visibility_range_end = 2600.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	Gfx.solid(mi, g.v, g.idx)

static func surface(land: Node, dirt: bool) -> ShaderMaterial: # road_works.gd too
	var mat: ShaderMaterial = land._gravel() if dirt else land._asphalt()
	mat.shader = Gfx._shader("bad road%d%d" % [int(dirt), int(land._cold())], mat.shader.code.replace("	ALBEDO = col;", LOOK))
	return mat

func _half(j: int) -> float:
	var i: int = mini(spot.from + j / FINE, spot.to - 1)
	return lerpf(land.half[i], land.half[i + 1], float(j) / FINE - (i - spot.from))

func hole_at(p: Vector3, i: int) -> float: # how deep the hole is under this point of the place, near point i of the road, in m
	if i < spot.from - 1 or i > spot.to + 1:
		return 0.0
	var most := 0.0
	for h: Array in spot.holes:
		var at: float = spot.from + h[0] / land.STEP
		if absf(at - i) < 2.0 and Vector2(p.x, p.z).distance_to(_flat(at, h[1])) < h[2] * 0.7:
			most = maxf(most, h[3])
	return most

func _flat(at: float, off: float) -> Vector2:
	var p: Vector3 = land.on(int(at), off).lerp(land.on(int(at) + 1, off), at - int(at))
	return Vector2(p.x, p.z)

func _physics_process(_delta: float) -> void:
	if _main.own != land or _main.car == null:
		return
	var car: VehicleBody3D = _main.car
	var i := int(_main._nearest(car.global_position).x)
	if i < spot.from - 2 or i > spot.to + 2:
		return
	var speed := car.linear_velocity.length()
	for w: VehicleWheel3D in car._hub_y:
		var deep := hole_at(land.to_local(w.global_position), i) if speed > 2.0 else 0.0
		if deep > 0.0 and not _in.get(w, false):
			var hard := clampf(speed / 14.0 * deep / 0.08, 0.3, 1.5)
			car.feel.joint.emit(hard)
			car.feel.buzz(30, minf(0.5 * hard, 1.0))
		_in[w] = deep > 0.0
