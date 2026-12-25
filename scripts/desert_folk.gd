extends Node3D
# The people of SEHRABAD and the pigeons over its square. Some stand or sit, others walk along the streets. Nobody can be
# hit: whoever is in the way of the car jumps aside. Where they are comes from models/desert_town.py.

const Data := preload("res://scripts/desert_data.gd")
const SEEN := 110.0       # m: farther away they are not drawn
const NEAR := 30.0        # m: closer than this in full, with a shadow
const WALKERS := 54
const STEP := 4.0         # m between the points of a way
const ASIDE := 1.95       # m from the middle of the car to where they jump
const HURRY := 5.0        # m/s of that jump
const CLOTHES := [Color(0.80, 0.78, 0.72), Color(0.62, 0.56, 0.44), Color(0.30, 0.42, 0.50), Color(0.40, 0.30, 0.22), Color(0.62, 0.70, 0.72), Color(0.24, 0.34, 0.26), # men
	Color(0.62, 0.10, 0.08), Color(0.70, 0.36, 0.05), Color(0.05, 0.36, 0.38), Color(0.50, 0.08, 0.30), Color(0.14, 0.24, 0.52), Color(0.66, 0.55, 0.12)] # women
# UV.x: takes the clothes' colour, 0.5 the second one. UV.y: legs 0 and 1, arms 0.25 and 0.75. INSTANCE_CUSTOM: beat, how fast it walks, the second colour, which of `clothes`.
const PERSON := """shader_type spatial;
uniform vec3 clothes[12] : source_color;
varying vec3 tint;
void vertex() {
	float s = (UV.y - 0.5) * 2.0;
	float leg = step(0.75, abs(s));
	float walk = INSTANCE_CUSTOM.g;
	float beat = sin(TIME * mix(1.3, 7.5, walk) + INSTANCE_CUSTOM.r * 40.0);
	float pivot = mix(1.40, 0.92, leg);
	float reach = max(pivot - VERTEX.y, 0.0) * sign(s) * step(0.1, abs(s));
	VERTEX.z += reach * beat * mix(0.10 * (1.0 - leg), 0.55, walk);
	VERTEX.y += abs(beat) * 0.03 * walk;
	vec3 second = clothes[6 + int(INSTANCE_CUSTOM.b * 5.99)];
	tint = UV.x > 0.75 ? clothes[int(INSTANCE_CUSTOM.a + 0.5)] : (UV.x > 0.25 ? second : vec3(1.0));
}
void fragment() {
	ALBEDO = COLOR.rgb * tint;
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
}
"""
const PIGEON := """shader_type spatial;
render_mode cull_disabled;
void vertex() {
	float n = float(INSTANCE_ID);
	float a = TIME * 0.42 + n * 0.11 + sin(n * 3.7) * 0.25;
	float r = 21.0 + 5.0 * sin(n * 5.1 + TIME * 0.2);
	vec3 p = VERTEX;
	p.y += abs(p.x) * 1.1 * sin(TIME * 13.0 + n * 1.9);
	float c = cos(a);
	float s = sin(a);
	VERTEX = vec3(p.z * c + p.x * s, p.y, -p.z * s + p.x * c) + vec3(s * r, 3.0 * sin(TIME * 0.31 + n * 0.9) + sin(n * 2.3) * 1.5, c * r);
	NORMAL = vec3(0.0, 1.0, 0.0);
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.9;
}
"""

class Person:
	var kind := ""
	var at := Vector3.ZERO    # where they are without a car near
	var yaw := 0.0
	var size := 1.0
	var way := -1             # index in _ways, -1: stays
	var s := 0.0              # m along it
	var pace := 0.0           # m/s, < 0 the other way
	var aside := Vector3.ZERO # jumped out of the way by
	var custom := Color.BLACK

var people: Array[Person] = []
var _ways: Array[PackedVector3Array] = []
var _drawn := {}   # kind -> MultiMesh
var _pigeons: MultiMeshInstance3D
var _main: Node

func build(desert: Node3D, main: Node) -> void:
	_main = main
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	for a: PackedFloat32Array in Data.walks():
		var w := PackedVector3Array()
		for i in a.size() / 3:
			w.append(Vector3(a[3 * i], a[3 * i + 1], a[3 * i + 2]))
		_ways.append(w)
	var stand := Data.folk()
	for kind: String in stand:
		var a: PackedFloat32Array = stand[kind]
		for i in a.size() / 5:
			var p := Person.new()
			p.kind = kind
			p.at = Vector3(a[5 * i], a[5 * i + 1], a[5 * i + 2])
			p.yaw = a[5 * i + 3]
			p.size = a[5 * i + 4]
			people.append(p)
	for i in WALKERS:
		var p := Person.new()
		p.kind = "Man" if rng.randf() < 0.6 else "Woman"
		p.way = (i * 7) % _ways.size() if i % 3 else i % mini(12, _ways.size()) # more of them in the bazaar, whose ways come first
		p.s = rng.randf() * (_ways[p.way].size() - 1) * STEP
		p.pace = rng.randf_range(0.9, 1.5) * (1.0 if rng.randf() < 0.5 else -1.0)
		p.size = 0.68 if rng.randf() < 0.18 and p.kind == "Man" else rng.randf_range(0.93, 1.05) # some are children
		people.append(p)
	for p in people:
		p.custom = Color(rng.randf(), 0.0, rng.randf(), rng.randi() % 6 + (6 if p.kind == "Woman" else 0))
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = PERSON
	mat.set_shader_parameter("clothes", PackedColorArray(CLOTHES))
	for kind: String in ["Man", "Woman", "Sitter", "ManFar", "WomanFar", "SitterFar"]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = desert._lib[kind]
		mm.instance_count = people.filter(func(p): return p.kind == kind.trim_suffix("Far")).size()
		mm.visible_instance_count = 0
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		inst.material_override = mat
		if kind.ends_with("Far"):
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.custom_aabb = AABB(Vector3(-950, -5, -250), Vector3(700, 60, 650)) # they move
		add_child(inst)
		_drawn[kind] = mm
		main.Gfx.rest()
	_birds(desert)

func _birds(desert: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for t: Array in [[Vector3(0, 0, 0.17), Vector3(0, 0, -0.10), Vector3(0.36, 0, -0.06)], [Vector3(0, 0, 0.17), Vector3(-0.36, 0, -0.06), Vector3(0, 0, -0.10)], [Vector3(0, 0.02, 0.22), Vector3(0.07, 0, -0.26), Vector3(-0.07, 0, -0.26)]]:
		for v: Vector3 in t:
			st.set_color(Color(0.62, 0.62, 0.66) if absf(v.x) < 0.1 else Color(0.30, 0.31, 0.36))
			st.add_vertex(v)
	var at: Array[Transform3D] = []
	for i in 34:
		at.append(Transform3D(Basis.IDENTITY, Vector3(-622, 26, 74))) # between the mosque and the square
	_pigeons = desert._mm(st.commit(), at)
	_pigeons.name = "Pigeons"
	_pigeons.material_override = ShaderMaterial.new()
	_pigeons.material_override.shader = Shader.new()
	_pigeons.material_override.shader.code = PIGEON
	_pigeons.custom_aabb = AABB(Vector3(-652, 18, 44), Vector3(60, 16, 60))
	_pigeons.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pigeons.visibility_range_end = 260.0
	add_to_group(&"headlights")

func set_headlights(on: bool) -> void: # called by weather.gd: they sleep at night and hide from the storm
	_pigeons.visible = not on

func _process(delta: float) -> void:
	if _main.car == null:
		return
	var eye: Vector3 = _main.cam.global_position - global_position
	var look: Vector3 = -_main.cam.global_basis.z
	var n := {}
	for kind in _drawn:
		n[kind] = 0
	for p in people:
		if p.way >= 0:
			_walk(p, delta)
		if p.at.distance_squared_to(eye) > SEEN * SEEN:
			p.aside = Vector3.ZERO
			continue
		var pace := absf(p.pace)
		if p.kind != "Sitter":
			var want := _dodge(p)
			var was := p.aside
			p.aside = p.aside.move_toward(want, delta * (HURRY if want != Vector3.ZERO else 1.2))
			if p.aside != was:
				pace = 1.5
		var to := p.at - eye
		var kind := p.kind
		if to.length_squared() > NEAR * NEAR:
			if to.dot(look) < 0.0: # behind the camera
				continue
			kind += "Far"
		var mm: MultiMesh = _drawn[kind]
		var k: int = n[kind]
		n[kind] += 1
		mm.set_instance_transform(k, Transform3D(Basis(Vector3.UP, p.yaw).scaled(Vector3.ONE * p.size), p.at + p.aside))
		mm.set_instance_custom_data(k, Color(p.custom.r, minf(pace, 1.0), p.custom.b, p.custom.a))
	for kind in n:
		_drawn[kind].visible_instance_count = n[kind]

func _walk(p: Person, delta: float) -> void:
	var w := _ways[p.way]
	var end := (w.size() - 1) * STEP
	p.s += p.pace * delta
	if p.s <= 0.0 or p.s >= end: # and back again
		p.s = clampf(p.s, 0.0, end)
		p.pace = -p.pace
	var i := mini(int(p.s / STEP), w.size() - 2)
	p.at = w[i].lerp(w[i + 1], p.s / STEP - i)
	var d := (w[i + 1] - w[i]) * signf(p.pace)
	p.yaw = lerp_angle(p.yaw, atan2(d.x, d.z), minf(delta * 6.0, 1.0))

func _dodge(p: Person) -> Vector3: # how far to be from their place, so that the car passes
	var car: VehicleBody3D = _main.car
	var to := p.at + global_position - car.global_position
	if absf(to.y) > 3.0:
		return Vector3.ZERO
	var v := Vector3(car.linear_velocity.x, 0, car.linear_velocity.z)
	var f := v.normalized() if v.length() > 1.0 else Vector3(car.global_basis.z.x, 0, car.global_basis.z.z).normalized()
	var ahead := to.dot(f)
	if ahead < -3.6 or ahead > 4.2 + v.length() * 0.9:
		return Vector3.ZERO
	var side := Vector3(f.z, 0, -f.x)
	var off := to.dot(side)
	if absf(off) >= ASIDE:
		return Vector3.ZERO
	var want := side * ((ASIDE if off >= 0.0 else -ASIDE) - off)
	if absf(ahead) < 3.2 and absf(off + p.aside.dot(side)) < 1.35: # the car is there already
		p.aside = want
	return want
