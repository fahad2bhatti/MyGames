extends RefCounted
# Upgrades of one car: what is fitted, what it does to the car's numbers, and fitting the parts to the model.
# Parts come from models/parts.py (assets/parts/<model>.glb). Everything is unlocked for now; prices belong in PARTS (plan step 3.5).

const FILE := "user://tuning.cfg"
const ODO := "user://odo.cfg" # km driven, apart: it is written often, and a phone that dies meanwhile must not take the upgrades along
const PARTS := { # option 0 is always the car as it was built
	engine = ["STOCK", "STAGE 1", "STAGE 2", "STAGE 3"],
	brakes = ["STOCK", "STAGE 1", "STAGE 2", "STAGE 3"],
	paint = ["STOCK", "RED", "ORANGE", "YELLOW", "GREEN", "BLUE", "PURPLE", "WHITE", "BLACK"],
	spoiler = ["STOCK", "DUCKTAIL", "GT WING", "TWIN DECK"],
	rims = ["STOCK", "GOLD MESH", "BLACK FIVE", "TURBINE"],
	kit = ["STOCK", "STREET", "RACE"],
}
const PAINTS := [Color.TRANSPARENT, Color("b3090d"), Color("e2500a"), Color("e8a800"), Color("0b6b35"), Color("0b3fae"), Color("4a1a8c"), Color("dfe3e8"), Color("0c0d10")]
const POWER := [1.0, 1.06, 1.12, 1.18] # drive force
const TOP := [1.0, 1.02, 1.04, 1.06]   # top speed
const BRAKE := [1.0, 1.1, 1.2, 1.3]
const BODY_PAINT := ["F1Red", "Mat_SapphireClearcoat", "Mat_CoupePaint", "Mat_RubyCrimson", "Mat_GunmetalSatin", "Mat_GlacierWhite", "Mat_Paint"]
# What makes way for another spoiler. The carbon meshes hold more than the wing: the part "Rest" brings the remainder back.
const WINGS := ["Car_RearWingBlade", "Car_CarbonAero", "Car_Spoiler*", "JDM_RearWing", "JDM_CarbonAero", "Muscle_CarbonAero", "WRC_CarbonAero", "Body_Wing", "RW*"]

# ---------------- What is fitted ----------------
static func of(car: int) -> Dictionary:
	var c := ConfigFile.new()
	c.load(FILE)
	return unpack(int(c.get_value("cars", str(car), 0)))

static func fit(car: int, part: String, option: int) -> void:
	var tune := of(car)
	tune[part] = option
	var c := ConfigFile.new()
	c.load(FILE)
	c.set_value("cars", str(car), pack(tune))
	c.save(FILE)

static func km(car: int) -> float: # driven since it was new
	var c := ConfigFile.new()
	c.load(ODO)
	return float(c.get_value("km", str(car), 0.0))

static func set_km(car: int, driven: float) -> void:
	var c := ConfigFile.new()
	c.load(ODO)
	c.set_value("km", str(car), driven)
	c.save(ODO)

# One number, four bits a part: for the file and for the other phones.
static func pack(tune: Dictionary) -> int:
	var n := 0
	for i in PARTS.size():
		n |= int(tune[PARTS.keys()[i]]) << (4 * i)
	return n

static func unpack(n: int) -> Dictionary: # any number is safe
	var tune := {}
	for i in PARTS.size():
		var part: String = PARTS.keys()[i]
		tune[part] = mini(n >> (4 * i) & 15, PARTS[part].size() - 1)
	return tune

# ---------------- What it does ----------------
static func tuned(spec: Dictionary, tune: Dictionary) -> Dictionary:
	var s := spec.duplicate()
	s.force *= POWER[tune.engine]
	s.top_kmh *= TOP[tune.engine]
	s.brake *= BRAKE[tune.brakes]
	# More speed is more downforce. At top speed it may use up 13 of the springs' 16 cm: once they are flat the floor drags, catches a seam of the road and the car flies.
	if tune.engine:
		s.spring = maxf(s.spring, (9.8 + s.downforce * pow(s.top_kmh / 3.6, 2.0) / s.mass) / (4.0 * 0.13))
	s.ride += 0.005 * tune.engine # only the drawn body: more speed presses it closer to the road
	if tune.paint:
		s.paint = PAINTS[tune.paint]
	return s

# ---------------- The model ----------------
static func dress(model: Node3D, spec: Dictionary, tune: Dictionary) -> void:
	var body: BaseMaterial3D
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as BaseMaterial3D
			if m and (m.resource_name in BODY_PAINT or (spec.style == "BIKE" and m.resource_name.begins_with("Mat_Paint"))):
				if body == null:
					body = m
					if spec.paint != null:
						body = m.duplicate()
						body.albedo_color = spec.paint
						body.albedo_texture = null # RETRO GT's own colour is in its texture
				if spec.paint != null:
					mi.set_surface_override_material(s, body)
	if spec.style == "BIKE" or tune.engine + tune.brakes + tune.spoiler + tune.rims + tune.kit == 0:
		return
	var parts: Node3D = load("res://assets/parts/" + spec.model.get_file()).instantiate()
	if tune.spoiler:
		for n in WINGS:
			for old: Node3D in model.find_children(n, "", true, false):
				old.visible = false
		_add(model, parts, "Rest", body)
		_add(model, parts, "Spoiler_%d" % tune.spoiler, body)
	if tune.engine:
		_add(model, parts, "Engine_%d" % tune.engine, body)
	if tune.kit:
		_add(model, parts, "Kit_%d" % tune.kit, body)
	if tune.rims or tune.brakes:
		for old: Node3D in model.find_children("*Caliper*", "", true, false):
			old.visible = false
		_add(model, parts, "Caliper_%d" % tune.brakes, body)
		for key in ["FL", "FR", "RL", "RR"]:
			var wheel: Node3D = model.find_children("Wheel_%s*" % key, "", true, false)[0]
			var mi := wheel as MeshInstance3D
			if tune.rims:
				for c in wheel.get_children() + model.find_children("*Lugs_%s*" % key, "", true, false):
					c.visible = false
				if mi:
					mi.mesh = null
				_add(wheel, parts, "Rim_%d_%s" % [tune.rims, key], body, model)
			elif mi: # STREET COUPE's calipers are part of its wheels
				for s in mi.mesh.get_surface_count():
					if "Caliper" in str(mi.mesh.surface_get_material(s).resource_name):
						var none := StandardMaterial3D.new()
						none.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						none.albedo_color.a = 0.0
						mi.set_surface_override_material(s, none)
			_add(wheel, parts, "Disc_%d_%s" % [tune.brakes, key], body, model)
	parts.free()

# Move a part from the parts file to `to`, keeping its place on the car.
static func _add(to: Node3D, parts: Node3D, part: String, body: Material, model: Node3D = null) -> void:
	var p := parts.get_node_or_null(part) as MeshInstance3D
	if p == null:
		return
	parts.remove_child(p)
	p.owner = null
	for s in p.mesh.get_surface_count():
		if p.mesh.surface_get_material(s).resource_name == "Part_Paint":
			p.set_surface_override_material(s, body)
	var at := Transform3D.IDENTITY # of `to` in the model; works outside the tree too
	var n: Node3D = to
	while model and n != model:
		at = n.transform * at
		n = n.get_parent()
	to.add_child(p)
	p.transform = at.affine_inverse() * p.transform
