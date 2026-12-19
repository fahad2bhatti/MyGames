extends VehicleBody3D
# Wraps the Blender hypercar (assets/car.glb): glTF front faces +Z, and VehicleBody3D drives toward +Z too.

const MAX_FORCE := 9000.0
const MAX_STEER := 0.45

var throttle_override := 0.0 # touch/selftest; non-zero replaces the keyboard
var steer_override := 0.0
var brake_override := 0.0
var frozen := false # held still while the free camera inspects it

func _ready() -> void:
	mass = 1300.0
	# Keep the car planted: a low, custom centre of mass stops it rolling on slopes.
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -0.45, 0)
	var box := CollisionShape3D.new()
	box.shape = BoxShape3D.new()
	box.shape.size = Vector3(1.85, 0.7, 4.4)
	box.position = Vector3(0, 0.55, 0)
	add_child(box)

	var model: Node3D = load("res://assets/car.glb").instantiate()
	add_child(model)

	var wheels: Array[Node3D] = []
	_find_wheels(model, wheels)
	for w in wheels:
		var front: bool = "FL" in w.name or "FR" in w.name
		var vw := VehicleWheel3D.new()
		var p := to_local(w.global_position)
		vw.position = p + Vector3(0, 0.15, 0) # connection point sits above the wheel centre
		vw.wheel_radius = 0.335 if front else 0.355
		vw.wheel_rest_length = 0.15
		vw.suspension_travel = 0.25
		vw.suspension_stiffness = 45.0
		vw.damping_compression = 3.0
		vw.damping_relaxation = 4.0
		vw.wheel_friction_slip = 3.5
		vw.use_as_steering = front
		vw.use_as_traction = not front
		add_child(vw)
		w.reparent(vw, false)
		w.transform = Transform3D.IDENTITY # at the wheel node's origin: engine seats it at the hub and spins it

	# Lower + wider hypercar stance over the (already reparented) wheels.
	model.scale = Vector3(1.05, 0.9, 1.0)
	_polish(model)

func _polish(n: Node) -> void:
	var mi := n as MeshInstance3D
	if mi != null and mi.mesh != null:
		var nm := str(mi.name)
		for s in mi.mesh.get_surface_count():
			var bm := mi.get_active_material(s) as BaseMaterial3D
			if bm == null:
				continue
			if "Body" in nm or "Roof" in nm:
				bm.metallic = 0.85
				bm.roughness = 0.2
				bm.clearcoat_enabled = true
				bm.clearcoat = 1.0
				bm.clearcoat_roughness = 0.04
			elif "Canopy" in nm or "Glass" in nm:
				bm.albedo_color = Color(0.02, 0.03, 0.05, 1.0)
				bm.metallic = 0.3
				bm.roughness = 0.05
			elif "Taillight" in nm or "Headlight" in nm:
				bm.emission_enabled = true
				bm.emission_energy_multiplier = 3.0
	for c in n.get_children():
		_polish(c)

func _find_wheels(n: Node, out: Array[Node3D]) -> void:
	for c in n.get_children():
		if c.name.begins_with("Wheel_"):
			out.append(c)
		else:
			_find_wheels(c, out)

func _physics_process(delta: float) -> void:
	if frozen:
		engine_force = 0.0
		brake = 60.0
		steering = 0.0
		return
	var t := throttle_override if throttle_override != 0.0 else Input.get_axis(&"ui_down", &"ui_up")
	var s := steer_override if steer_override != 0.0 else Input.get_axis(&"ui_right", &"ui_left")
	engine_force = t * MAX_FORCE
	brake = 40.0 if Input.is_key_pressed(KEY_SPACE) or brake_override > 0.0 else 0.0
	steering = move_toward(steering, s * MAX_STEER / (1.0 + linear_velocity.length() * 0.04), delta * 2.5)
