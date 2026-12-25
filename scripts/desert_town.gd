extends Node3D
# SEHRABAD, the walled town in the desert: what models/desert_town.py cannot put into the model. Walls that hold the car,
# signs, parked vehicles, the glow of the lanterns, and the way back to a street for RESET CAR.

const Data := preload("res://scripts/desert_data.gd")
const Look := preload("res://scripts/look.gd")
const Traffic := preload("res://scripts/traffic.gd")
const PARKED := [["rickshaw", Color(0.10, 0.45, 0.25), -622, 111, 2.3], ["rickshaw", Color(0.75, 0.15, 0.10), -619, 114, 2.3], ["truck", Color(0.75, 0.2, 0.1), -870, 87, 1.7],
	["rickshaw", Color(0.10, 0.45, 0.25), -582, 72, 0.7], ["car", Color(0.75, 0.72, 0.62), -372, 70, 0.4], ["truck", Color(0.1, 0.35, 0.5), -592, 300, 0.1]] # kind, paint, x, z, yaw

var map_lines: Array[PackedVector2Array] = [] # for the minimap
var _lines: Array[PackedVector3Array] = []

func build(desert: Node3D, main: Node) -> void:
	for l: Array in Data.streets():
		var a: PackedFloat32Array = l[1]
		var line := PackedVector3Array()
		var flat := PackedVector2Array()
		for i in a.size() / 3:
			line.append(Vector3(a[3 * i], a[3 * i + 1], a[3 * i + 2]))
			flat.append(Vector2(a[3 * i] + desert.AT.x, a[3 * i + 2] + desert.AT.z))
		_lines.append(line)
		map_lines.append(flat)
	var walls := StaticBody3D.new()
	walls.name = "TownWalls"
	walls.collision_layer |= 8 # LOOSE in city_kit.gd: things knocked over do not fall through
	walls.add_to_group(&"rail") # a car slides along the fronts instead of stopping dead
	walls.physics_material_override = PhysicsMaterial.new()
	walls.physics_material_override.friction = 0.05
	add_child(walls)
	var b := Data.blocks()
	for i in range(0, b.size(), 7):
		_box(walls, Vector3(b[i + 4], b[i + 5], b[i + 6]), Transform3D(Basis(Vector3.UP, b[i + 3]), Vector3(b[i], b[i + 1] + b[i + 5] * 0.5, b[i + 2])))
	for s: Array in Data.signs():
		var l := Label3D.new()
		l.text = s[0]
		l.font = Look.font()
		l.font_size = 96
		l.pixel_size = s[3] / 72.0
		l.modulate = Color(0.95, 0.86, 0.66)
		l.outline_modulate = Color(0.10, 0.05, 0.02)
		l.shaded = true
		l.double_sided = false
		l.visibility_range_end = 160.0 * maxf(s[3], 0.5)
		l.transform = Transform3D(Basis(Vector3.UP, s[2]), s[1])
		add_child(l)
		main.Gfx.rest(0) # its letters are drawn on the main thread
	_park(desert, main)
	_glow(desert, main)

func _box(body: StaticBody3D, size: Vector3, at: Transform3D) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = size
	cs.transform = at
	body.add_child(cs)

func _park(desert: Node3D, main: Node) -> void:
	var maker := Traffic.new() # only for its models
	maker._main = main
	var body := StaticBody3D.new()
	body.add_to_group(&"solid")
	add_child(body)
	for p: Array in PARKED:
		var mi := MeshInstance3D.new()
		mi.mesh = maker._model(p[0], p[1])
		mi.transform = Transform3D(Basis(Vector3.UP, p[4]), Vector3(p[2], 0, p[3]))
		mi.position.y = desert.ground(mi.position + desert.AT) + 0.07
		mi.visibility_range_end = 320.0
		add_child(mi)
		var box := mi.mesh.get_aabb()
		_box(body, box.size, mi.transform * Transform3D(Basis.IDENTITY, box.get_center()))
	maker.free()

func _glow(desert: Node3D, main: Node) -> void: # quads, because full-screen glow crashed the phone's graphics chip (see main.gd)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_texture = main._soft_tex(3.0)
	m.albedo_color = Color(1.0, 0.62, 0.25, 0.55)
	m.disable_fog = true
	var q := QuadMesh.new()
	q.size = Vector2(1.9, 1.9)
	q.material = m
	var at: Array[Transform3D] = []
	var l := Data.lamps()
	for i in range(0, l.size(), 3):
		at.append(Transform3D(Basis.IDENTITY, Vector3(l[i], l[i + 1], l[i + 2])))
	var mm: MultiMeshInstance3D = desert._mm(q, at)
	mm.name = "TownGlow"
	mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm.visible = false
	set_meta(&"glow", mm)
	add_to_group(&"headlights")

func set_headlights(on: bool) -> void: # called by weather.gd
	(get_meta(&"glow") as Node3D).visible = on

# ---------------- Questions main.gd asks ----------------
func _find(p: Vector3) -> Array: # [m to the middle of the nearest street, the point on it, its direction]
	var best := [INF, Vector3.ZERO, Vector3.FORWARD]
	p -= get_parent().AT
	for l in _lines:
		for i in l.size() - 1:
			var c := Geometry3D.get_closest_point_to_segment(p, l[i], l[i + 1])
			var d := Vector2(c.x - p.x, c.z - p.z).length()
			if d < best[0]:
				best = [d, c + get_parent().AT, (l[i + 1] - l[i]).normalized()]
	return best

func near(p: Vector3) -> bool: # is a street of the town closer than the ring road?
	return _find(p)[0] < absf(get_parent()._main._radial_off(p))

func rescue(p: Vector3, face: Vector2) -> Array: # [place, direction, slope]
	var f := _find(p)
	var dir: Vector3 = f[2]
	if Vector2(dir.x, dir.z).dot(face) < 0.0:
		dir = -dir
	return [f[1], Vector2(dir.x, dir.z).normalized(), dir.y]
