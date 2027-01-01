extends VehicleBody3D
signal rail_hit(pos: Vector3, power: float) # guardrail impact: world position, closing speed (m/s)
# Wraps a Blender model: glTF front faces +Z, and VehicleBody3D drives toward +Z too.

const PULL_FULL := 80.0 / 3.6 # m/s: up to here the engine gives its full pull, beyond it less and less
const DRAG := 0.1         # 1/s: Godot's default linear damping, the only air drag a car has
const REV_FRAC := 0.3    # reverse gets this share of the forward drive force...
const REV_MAX := 11.0    # ...and fades out by 11 m/s (~40 km/h)
const REV_BRAKE := 0.6   # REV while rolling forward brakes with this share of the full brake
const HOLD_BRAKE := 40.0 # no input and nearly stopped: strong enough to stop the car on the valley road's 27 % grade
const ROLL_PER_G := deg_to_rad(3.0) # outward body roll per 1 g of cornering
const ROLL_SOFT := deg_to_rad(3.5)  # normal hard cornering sits at ~2-4 deg
const TILT_MAX := deg_to_rad(6.0)   # absolute cap on roll/pitch vs the ground, even on rail/curb hits

var throttle_override := 0.0 # touch/selftest; non-zero replaces the keyboard
var steer_override := 0.0
var brake_override := 0.0
var frozen := false # held still while the free camera inspects it
const CRUISE_MIN := 30.0 / 3.6 # m/s: slower than this the cruise control does not switch on
var engine_on := true
var cruise := 0.0        # m/s held without the pedal, 0 = off
var _cruised := 0.0      # the most it has done of that
var _let := 1.0          # share of the gas that the traction control lets through
var throttle := 0.0      # what the engine gets, from the driver or the cruise control: sound and dials follow it
var box: RefCounted = null # gearbox.gd while SIMULATOR is on
var foot := Vector2.ZERO # gas and brake pedal as the driver holds them, 0..1
var rear_wheels: Array[VehicleWheel3D] = []

var _was_braking := true # forces the first light update
var _hub_y := {}            # wheel -> modelled hub height (car space)
var _ground_n := Vector3.UP # last averaged contact normal; reused while airborne
var _tipped_time := 0.0
var _roll_set := 0.0       # roll rate commanded last physics step
var _roll_kick := 0.0      # roll rate the tyres added on top of it
var rail_contact := false   # read by the self-test
var rail_pos := Vector3.ZERO # world position of the latest rail contact (sparks)
var _rev_lights: Array[Node3D] = []
var _rev_on := false
var _rail_cool := 0.0
const AIR_GLUE := 3.0 # x g pulling a car down while the road is within 3.5 m below it
const GROUND_DECEL := 30.0 # m/s^2: most speed a landing/terrain-facet bump may take off in one second (3 g)
const KICK_MAX := 1.5        # m/s: no tyre can change the horizontal velocity by more than this in one step (9 g)
var _prev_h := Vector3.ZERO # horizontal velocity at the end of the last step
var _prev_p := Vector3.ZERO
var _wall_last := true
const DRIFT_HOLD := 0.3      # s of held steering before the tail steps out, so quick taps keep full grip
const SNOW_GRIP := 0.8      # of what the tyres hold on open ground: in a bend 0.75 g or more for the 4x4s, 0.6 g for the fast cars; with 0.4 they went straight on (the user, 2027-01-01)
const SNOW_GAS := 0.6       # of that hold for the engine at most: with all of it every bend of l35 began too fast and ended on the rail
const DRIFT_LOSS := 0.4      # share of rear grip a drift car gives up at the start of a slide
const TURN_MAX := 78.0       # m/s^2 of cornering the steering may ask for: beyond it the outer side of the body hits the road and the turn breaks
const STEER_WHEEL := 7.0     # turns of the steering wheel per turn of the wheels
const SLIDES := 4.5         # deg the rear axle drifts sideways before the traction control takes gas away
const STEER_TIME := 0.12     # s from straight to full lock: quick, for the sharp bends (the buttons are on/off)
const TILT_FULL := 30.0      # deg the phone is turned for full lock
const TILT_DEAD := 2.0       # deg either side of level that count as straight
var _wheel_grip := {}       # wheel -> surface share under that wheel, eased
var _grip := 1.0            # average of the four
var _wheelbase := 3.0
var _links: Array[Callable] = [] # moves the arms, springs, axles... of a model that has them
var _whip := Vector2.ZERO   # how far the aerial is bent (to the side, back), rad
var _whip_v := Vector2.ZERO
var _whip_prev := Vector3.ZERO
var steer_lock := 0.45        # full lock at the current speed (autopilots scale by it)
const BASE := { # every car starts from these; its CARS row lists only what differs
	paint = null,          # F1 body colour; null keeps the model's own
	metal = 0.9,           # how metallic the paint is; low = solid gloss
	style = "SPORT",       # one of STYLES: where the garage puts it
	wheel_f = 0.33,        # modelled tyre radius per axle, m
	wheel_r = 0.37,
	mass = 1300.0,         # kg
	force = 9000.0,        # N at each of the two driven (rear) wheels
	top_kmh = 400.0,       # drive fades out over the last 10 % before this
	grip_front = 1.8,      # friction coefficient on asphalt; downforce adds load, so corners get faster with speed
	grip_rear = 1.9,
	awd = false,           # the front wheels pull too: the same force, spread over four tyres
	hull = Vector3(1.1, 0.3, 2.75), # what hits things, m: half the width, floor, half the length
	cab = Vector4.ZERO,    # above the body, for tall cars: half the width, height, back, front
	rest = 0.15,           # m, length of a spring without load: a wheel can go up no further than this
	travel = 0.16,         # m the wheels can move up and down from there
	roll = 1.0,            # lean in bends, share of ROLL_PER_G
	gravel_grip = 0.7,     # share of the grip left on the shoulders...
	grass_grip = 0.55,     # ...and on open ground
	downforce = 6.0,       # N per (m/s)^2: ~0.8 g at 150 km/h, ~2.3 g at 250 km/h
	spring = 70.0,         # stiff enough that 250 km/h of downforce in a dip keeps the floor off the road; softer without it
	steer = 0.45,          # rad, full lock when slow
	brake = 64.5,          # per wheel: 1.4 g, 100-0 km/h in about 27 m
	ride = 0.04,           # m the body sits above its modelled height, so dips in the road never cut into it
	eye = Vector2(0.95, 0.8), # m: height of the bonnet camera, and how far ahead of the middle: over the windscreen, not behind it
	drift = 0.0,           # deg of slide a held turn settles at; 0 = the rear always grips
	go = 1.0,              # share of the pull that is left over the air drag: every speed takes longer, the top speed stays
	calm = 1.0,            # times STEER_TIME from straight to full lock
}
const F1 := {model = "res://assets/f1_car.glb", style = "F1", top_kmh = 310.0, ride = 0.075, spring = 85.0, grip_front = 3.0, grip_rear = 3.3, gravel_grip = 0.45, grass_grip = 0.4} # most grip on asphalt, worst off it
const BIKE := {style = "BIKE", wheel_f = 0.304, wheel_r = 0.324, ride = 0.016,
	hull = Vector3(0.32, 0.23, 1.06), cab = Vector4(0.19, 1.49, -0.2, 0.34),
	eye = Vector2(1.38, 0.45), spring = 105.0, roll = 0.0, steer = 0.39,
	grip_front = 2.65, grip_rear = 3.02, gravel_grip = 0.49, grass_grip = 0.45, downforce = 1.1, metal = 0.42} # turns like the fast cars: with 2.15 and 0.46 it needed twice their room at 200 km/h
const CARS := [
	{name = "RED ARROW"},
	{name = "BLUE BOLT", paint = Color(0.05, 0.25, 0.85)},
	{name = "SOLAR", paint = Color(0.95, 0.72, 0.05)},
	{}, # SAPPHIRE. An empty row is a car that is gone (2026-12-30): saves and other phones know the cars by their number
	{}, # STREET COUPE
	{}, # JDM DRIFT
	{name = "MUSCLE GT", model = "res://assets/muscle_gt.glb", wheel_f = 0.345, wheel_r = 0.345, eye = Vector2(1.14, 0.6), # heavy and strong: tidy off the gas, but full gas in a bend pushes the tail out
		mass = 1650.0, force = 8500.0, top_kmh = 270.0, grip_front = 1.6, grip_rear = 1.65, downforce = 2.5, spring = 50.0, brake = 57.5},
	{}, # WRC RALLY
	{}, # RETRO GT
	{name = "SHAHEEN V12", style = "HYPERCAR", model = "res://assets/shaheen.glb", wheel_f = 0.345, wheel_r = 0.36, # wedge hypercar: 400 km/h, the fastest of all. The stiff spring holds the downforce of that speed
		mass = 1500.0, force = 9800.0, top_kmh = 437.0, grip_front = 2.68, grip_rear = 2.82, gravel_grip = 0.5, grass_grip = 0.4, downforce = 5.5, spring = 120.0, brake = 77.0},
	{name = "SULTAN W16", style = "HYPERCAR", model = "res://assets/sultan.glb", wheel_f = 0.35, wheel_r = 0.365, eye = Vector2(1.1, 0.85), # heavy grand tourer: the strongest pull and the highest top speed, wide in tight bends
		mass = 1950.0, force = 12600.0, top_kmh = 320.0, grip_front = 2.35, grip_rear = 2.5, gravel_grip = 0.5, grass_grip = 0.4, downforce = 8.0, brake = 96.5},
	{name = "SEHRA 4X4", style = "OFF-ROAD", model = "res://assets/sehra.glb", wheel_f = 0.43, wheel_r = 0.43, eye = Vector2(1.42, 0.95), # expedition wagon: heavy, slow to turn on asphalt, but sand hardly bothers it
		mass = 2000.0, force = 7600.0, top_kmh = 190.0, ride = 0.03, grip_front = 1.7, grip_rear = 1.85, gravel_grip = 0.85, grass_grip = 0.92, downforce = 2.0, spring = 32.0, rest = 0.25, travel = 0.24, roll = 1.4,
		awd = true, hull = Vector3(1.05, 0.3, 2.35), cab = Vector4(0.72, 1.95, -2.05, 0.45), brake = 70.0},
	{name = "BAGOLA BUGGY", style = "OFF-ROAD", model = "res://assets/bagola.glb", wheel_f = 0.39, wheel_r = 0.45, eye = Vector2(1.2, 0.75), # light and nimble: the most grip on sand
		mass = 950.0, force = 4900.0, top_kmh = 205.0, ride = 0.03, grip_front = 1.85, grip_rear = 2.0, gravel_grip = 0.78, grass_grip = 0.92, downforce = 2.5, spring = 28.0, rest = 0.28, travel = 0.26, roll = 1.2,
		hull = Vector3(1.0, 0.33, 2.3), cab = Vector4(0.5, 1.6, -0.6, 0.25), brake = 34.0},
	# The cars of models/luxury_cars.py: SARDAR 205 ... BAAZ R 345 km/h, SHIKRA 330 in the garage (drag holds a car under its top_kmh).
	{name = "SARDAR V8", style = "SUV", model = "res://assets/sardar.glb", wheel_f = 0.42, wheel_r = 0.42, eye = Vector2(1.5, 1.0), # big comfortable 4x4: soft, leans, fine off the road
		mass = 2500.0, force = 9200.0, top_kmh = 222.0, ride = 0.03, grip_front = 1.75, grip_rear = 1.92, gravel_grip = 0.8, grass_grip = 0.8, downforce = 2.5, spring = 35.0, rest = 0.2, travel = 0.2, roll = 1.3,
		awd = true, cab = Vector4(0.8, 1.9, -2.1, 0.55), brake = 108.0},
	{name = "FAULAD 4X4", style = "SUV", model = "res://assets/faulad.glb", wheel_f = 0.42, wheel_r = 0.42, eye = Vector2(1.42, 0.95), # square off-roader: quicker than SARDAR, the best of the two on gravel
		mass = 2400.0, force = 9700.0, top_kmh = 244.0, ride = 0.03, grip_front = 1.7, grip_rear = 1.86, gravel_grip = 0.84, grass_grip = 0.85, downforce = 2.5, spring = 35.0, rest = 0.2, travel = 0.2, roll = 1.3,
		awd = true, cab = Vector4(0.8, 1.93, -2.0, 0.75), brake = 104.0},
	{name = "NAWAB S", style = "LUXURY", model = "res://assets/nawab.glb", wheel_f = 0.385, wheel_r = 0.385, eye = Vector2(1.2, 0.75), # long limousine: calm and smooth
		mass = 2300.0, force = 10000.0, top_kmh = 272.0, grip_front = 2.15, grip_rear = 2.35, gravel_grip = 0.55, grass_grip = 0.45, downforce = 3.5, spring = 45.0, roll = 1.15, brake = 110.0},
	{name = "BADSHAH V12", style = "LUXURY", model = "res://assets/badshah.glb", wheel_f = 0.40, wheel_r = 0.40, eye = Vector2(1.34, 0.9), # the heaviest and the softest
		mass = 2500.0, force = 10600.0, top_kmh = 284.0, grip_front = 2.1, grip_rear = 2.3, gravel_grip = 0.55, grass_grip = 0.45, downforce = 3.5, spring = 45.0, roll = 1.2, brake = 118.0},
	{name = "SHAHANSHAH GT", style = "GT", model = "res://assets/shahanshah.glb", wheel_f = 0.37, wheel_r = 0.38, eye = Vector2(1.14, 0.35), # long-bonnet grand tourer
		mass = 1900.0, force = 10400.0, top_kmh = 307.0, grip_front = 2.45, grip_rear = 2.65, gravel_grip = 0.5, grass_grip = 0.42, downforce = 5.0, spring = 60.0, brake = 93.0},
	{name = "TOOFAN", style = "GT", model = "res://assets/toofan.glb", wheel_f = 0.368, wheel_r = 0.368, eye = Vector2(1.16, 0.7), # sport sedan: all four pull
		mass = 1800.0, force = 10500.0, top_kmh = 323.0, grip_front = 2.55, grip_rear = 2.72, gravel_grip = 0.55, grass_grip = 0.45, downforce = 5.0, spring = 65.0, awd = true, brake = 89.0},
	{name = "NAFEES GT", style = "GT", model = "res://assets/nafees.glb", wheel_f = 0.365, wheel_r = 0.375, eye = Vector2(1.08, 0.5), # the sharpest of the grand tourers
		mass = 1650.0, force = 10400.0, top_kmh = 344.0, grip_front = 2.62, grip_rear = 2.8, gravel_grip = 0.5, grass_grip = 0.4, downforce = 6.0, spring = 85.0, brake = 84.0},
	{name = "BAAZ R", style = "HYPERCAR", model = "res://assets/baaz.glb", wheel_f = 0.352, wheel_r = 0.372, eye = Vector2(0.95, 0.5), # light track car: the quickest off the line
		mass = 1300.0, force = 8800.0, top_kmh = 371.0, grip_front = 2.66, grip_rear = 2.82, gravel_grip = 0.45, grass_grip = 0.38, downforce = 5.5, spring = 105.0, brake = 68.0},
	{name = "SHIKRA F6", style = "SPORT", model = "res://assets/shikra.glb", wheel_f = 0.345, wheel_r = 0.365, eye = Vector2(1.04, 0.8), metal = 0.4, # rear-engined sports car on a short wheelbase: strong grip at the back, quick off the line
		mass = 1480.0, force = 9500.0, top_kmh = 355.0, grip_front = 2.62, grip_rear = 2.82, gravel_grip = 0.52, grass_grip = 0.42, downforce = 6.0, spring = 90.0, brake = 76.0},
	{name = "NINJA H2R", style = "BIKE", model = "res://assets/bike_h2r.glb", mass = 305.0, force = 2030.0, top_kmh = 392.0, brake = 15.5},
	{name = "BMW S 1000 RR", style = "BIKE", model = "res://assets/bike_s1000rr.glb", mass = 285.0, force = 1740.0, top_kmh = 331.0, brake = 14.2},
	{name = "PANIGALE V4", style = "BIKE", model = "res://assets/bike_panigale.glb", mass = 280.0, force = 1770.0, top_kmh = 346.0, brake = 14.5, grip_front = 2.77},
	{name = "HAYABUSA", style = "BIKE", model = "res://assets/bike_hayabusa.glb", mass = 340.0, force = 1950.0, top_kmh = 320.0, brake = 16.8},
]
const STYLES := ["OFF-ROAD", "SUV", "SPORT", "LUXURY", "GT", "F1", "HYPERCAR", "BIKE"] # garage order, slowest kind first
const Tuning := preload("res://scripts/tuning.gd")
const Settings := preload("res://scripts/settings.gd")
const Lamps := preload("res://scripts/car_lamps.gd")
const Feel := preload("res://scripts/feel.gd")
var tune := Tuning.of(pick())   # upgrades: set it (and spec) before the car enters the tree
var spec := Tuning.tuned(spec_of(pick()), tune)
static func spec_of(i: int) -> Dictionary:
	var defaults := BIKE if CARS[i].get("style") == "BIKE" else ({} if CARS[i].has("model") else F1)
	return BASE.merged(defaults, true).merged(CARS[i], true)
# The garage lists the cars by style, and by speed inside a style. Saves and other phones keep using the CARS index.
# The same car as one meets it on a real road (LONG DRIVE): about 1.3 g in bends (1 g felt numb to the player) and 0.8 g on the brakes, weight that leans, a wheel that
# takes its time, and an engine that has to work: 0-100 in 9 s for the SUV, 4.5 for MUSCLE GT, while a hypercar loses nothing.
static func real(s: Dictionary) -> Dictionary:
	s = s.duplicate()
	s.go = minf(1.0, 2.0 * s.force / s.mass / 13.0)
	s.grip_front *= 0.75
	s.grip_rear *= 0.79 # more than in front: with the same share the tail of a fast car came round in a long bend
	s.brake *= 0.75
	s.roll *= 1.35
	s.calm = 2.0
	s.awd = true # all four share the pull: on two of them the lower grip would spin the strong cars round
	return s

static func garage() -> Array:
	var ids: Array = range(CARS.size()).filter(func(i: int) -> bool: return not CARS[i].is_empty())
	ids.sort_custom(func(a: int, b: int) -> bool:
		var x := spec_of(a)
		var y := spec_of(b)
		return [STYLES.find(x.style), x.top_kmh, a] < [STYLES.find(y.style), y.top_kmh, b])
	return ids
static func known(i: int) -> int: # any number is safe; asked for every packet of another phone
	return i if i >= 0 and i < CARS.size() and not CARS[i].is_empty() else 0
static func next_pick(by: int) -> int: # by: -1 or 1, the garage's arrows
	var ids := garage()
	return ids[posmod(ids.find(pick()) + by, ids.size())]
const CAR_FILE := "user://car.cfg"
static func pick() -> int:
	var c := ConfigFile.new()
	return known(int(c.get_value("car", "i", 0)) if c.load(CAR_FILE) == OK else 0)
static func set_pick(i: int) -> void:
	var c := ConfigFile.new()
	c.set_value("car", "i", i % CARS.size())
	c.save(CAR_FILE)
var _held := 0.0            # s the steering has been held one way (signed)
var _loose := 0.0           # 0..1: how far a drift car's rear tyres have let go
var guard := Callable()     # set by main on the valley road: position -> [left direction, offset from centre, rail offset]
var bump := Callable()      # set by net_race.gd: physics state -> [velocity change, yaw rate change] from the other players' cars
var front_rotor: Node3D
var rear_rotor: Node3D
var _spin := 0.0
var snow := 0.0  # on the road under it, 0..1: winter.gd sets it, it wears off by itself
var rough := 0.0 # how much the drawn body trembles, as on ripples of sand: desert.gd sets it, it wears off by itself. The physics know nothing of it
var _bumps := 0.0
var body: Node3D            # the drawn car without its wheels
var feel := Feel.new()      # moves it on its springs
var lamps: Lamps            # tail lights and indicators
var _parked := false        # parking brake latched: see _integrate_forces
var gear := 0               # selected transmission gear: -1 R, 0 N, 1..6; set by _physics_process

func _ready() -> void:
	mass = spec.mass
	# A solid box this size turns like a truck; real cars carry their weight near the middle, so about half the yaw inertia.
	inertia = mass * Vector3(2.5, 1.4, 0.45)
	# Centre of mass at chassis-floor height: below the axles (0.34 m) but ABOVE the tyre contact patch.
	# It used to sit 0.45 m under the road, which made tyre side-forces lean the body INTO turns like a motorbike.
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.22, 0)
	contact_monitor = true      # rail scrapes are handled in _integrate_forces
	can_sleep = false           # the hold brake brings it fully to rest; a sleeping body ignores engine_force
	max_contacts_reported = 6
	continuous_cd = true        # a 200+ km/h body must not tunnel through the rail wall
	# Low body friction so the car slides along guardrails instead of grabbing them.
	var pm := PhysicsMaterial.new()
	pm.friction = 0.2
	pm.bounce = 0.05
	physics_material_override = pm
	var box := CollisionShape3D.new()
	# As wide as the visible body (~2.19 m): the box must hit a wall well before the wheel-ray origins
	# (~0.9 m out) can enter it, or the suspension reads "fully compressed" and launches the car up the wall.
	# Whole oriented body: the model spans z +-2.4 (bumper/wing tip) and up to y 1.28 (rear wing), so the rail can't poke through them.
	# Underside 0.3 m up: a 10 cm floor clearance bottomed out on every dip and slammed the road. Nose and tail slope up
	# like a sled: a square lower edge caught road-mesh seams and the end face of the bridge slab at speed.
	var hull := PackedVector3Array()
	var h: Vector3 = spec.hull
	for c: Vector3 in [Vector3(h.x - 0.1, h.y, h.z - 1.0), Vector3(h.x, h.y + 0.32, h.z - 0.05), Vector3(h.x - 0.02, 1.05, h.z)]: # half width, height, half length
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				hull.append(Vector3(c.x * sx, c.y, c.z * sz))
	if spec.cab.y > 0.0:
		for sx in [-1.0, 1.0]:
			hull.append(Vector3(spec.cab.x * sx, spec.cab.y, spec.cab.z))
			hull.append(Vector3(spec.cab.x * sx, spec.cab.y, spec.cab.w))
	var shape := ConvexPolygonShape3D.new()
	shape.points = hull # before assigning: an empty hull logs an error
	box.shape = shape
	add_child(box)

	var model: Node3D = load(spec.model).instantiate()
	add_child(model)
	body = model
	Tuning.dress(model, spec, tune)

	var wheels: Array[Node3D] = []
	if spec.style == "BIKE":
		front_rotor = model.find_child("RotorFront*", true, false)
		rear_rotor = model.find_child("RotorRear*", true, false)
		# A narrow pair of suspension rays per tyre keeps the arcade chassis balanced.
		inertia = mass * Vector3(0.48, 0.39, 0.18)
		for rotor: Node3D in [front_rotor, rear_rotor]:
			for side in [-1, 1]:
				var mount := Node3D.new()
				mount.name = "Wheel_" + ("F" if rotor == front_rotor else "R") + ("L" if side == 1 else "R")
				model.add_child(mount)
				mount.position = model.to_local(rotor.global_position) + Vector3.RIGHT * side * 0.07
				wheels.append(mount)
	else:
		_find_wheels(model, wheels)
	for w in wheels:
		var front: bool = "FL" in w.name or "FR" in w.name
		var vw := VehicleWheel3D.new()
		var p := to_local(w.global_position)
		# Static sag is g/(4k) (Godot scales spring force by chassis mass): raising the mount by rest - sag
		# makes the loaded wheel sit exactly on the modelled hub instead of 5-6 cm up inside the fender.
		vw.position = p + Vector3.UP * (spec.rest - 9.8 / (4.0 * spec.spring))
		vw.wheel_radius = spec.wheel_f if front else spec.wheel_r
		vw.wheel_rest_length = spec.rest
		vw.suspension_travel = spec.travel # bump stop: enough stroke to absorb dips and landings without the chassis touching the road
		vw.suspension_stiffness = spec.spring
		# Default 6000 bottomed out the loaded outer wheels in hard turns. Twice the load at top speed: with less, weight and
		# downforce push a heavy fast car's floor onto the road, which throws it into the air (SULTAN with STAGE 3, 316 km/h).
		vw.suspension_max_force = maxf(20000.0, (mass * 9.8 + spec.downforce * pow(spec.top_kmh / 3.6, 2.0)) / 4.0 * 2.0)
		vw.damping_compression = 0.586 * sqrt(spec.spring) # 29 % of critical
		vw.damping_relaxation = 0.705 * sqrt(spec.spring)
		vw.wheel_roll_influence = 0.02 # tyre side-force barely rolls the body (default 0.1 tipped it over in fast turns)
		vw.use_as_steering = front
		vw.use_as_traction = spec.awd or not front
		add_child(vw)
		var turn := global_basis.inverse() * w.global_basis # some models have one wheel mesh, turned round for the other side
		w.reparent(vw, false)
		w.transform = Transform3D(turn, Vector3.ZERO) # at the wheel node's origin: engine seats it at the hub and spins it
		if not front:
			rear_wheels.append(vw)
		_hub_y[vw] = p.y
		_wheel_grip[vw] = 1.0
	var zs := _hub_y.keys().map(func(w): return w.position.z)
	_wheelbase = zs.max() - zs.min()
	# Model kept at its designed scale: the old 0.9 vertical squash dragged the arches down onto the tyres.
	_polish(model)
	lamps = Lamps.new()
	model.add_child(lamps)
	lamps.setup(self)
	_link(model)

# Parts that follow the wheels, in models that have them as nodes of their own: Arm_FL (turns round its joint on the car),
# Coil_FL (hangs from the car down to the wheel), Axle_F (joins two wheels), SteerWheel, Whip (aerial).
func _link(model: Node3D) -> void:
	var hub := {}  # FL... -> [wheel, its place in the model]
	for w: VehicleWheel3D in _hub_y:
		hub[str(w.get_child(0).name).trim_prefix("Wheel_").left(2)] = [w, Vector3(w.position.x, _hub_y[w], w.position.z)]
	for n: Node3D in model.find_children("*", "Node3D", true, false):
		var key := str(n.name).get_slice("_", 1)
		var rest := n.transform
		match str(n.name).get_slice("_", 0):
			"Arm":
				var a: Vector3 = hub[key][1] - rest.origin
				_links.append(func():
					var b: Vector3 = _hub(hub[key]) - rest.origin
					n.basis = Basis(Vector3.BACK, Vector2(a.x, a.y).angle_to(Vector2(b.x, b.y))) * rest.basis)
			"Coil":
				var down := rest.basis.y # its lower end is where the wheel's hub is, but for a fixed step
				var long := (n as MeshInstance3D).get_aabb().end.y
				_links.append(func():
					var b: Vector3 = down * long + Vector3.UP * (_hub(hub[key]).y - hub[key][1].y)
					n.basis = Basis(Quaternion(down, b.normalized())) * rest.basis * Basis.from_scale(Vector3(1, b.length() / long, 1)))
			"Axle":
				_links.append(func():
					var l := _hub(hub[key + "L"])
					var r := _hub(hub[key + "R"])
					n.position.y = (l.y + r.y) * 0.5
					n.basis = Basis(Vector3.BACK, atan2(r.y - l.y, r.x - l.x)) * rest.basis)
			"SteerWheel":
				_links.append(func(): n.basis = rest.basis * Basis(Vector3.UP, steering * STEER_WHEEL))
			"Whip":
				_links.append(func(): n.basis = Basis.from_euler(Vector3(-_whip.y, 0.0, _whip.x)) * rest.basis)

func _hub(h: Array) -> Vector3: # [wheel, its place in the model] -> its middle now, seen from the drawn body
	return body.transform.affine_inverse() * Vector3(h[1].x, h[0].position.y, h[1].z) # only its height moves; right after a restart the engine has it anywhere

func _process(delta: float) -> void:
	if _links.is_empty() or delta <= 0.0:
		return
	# The aerial is a spring that the car's own acceleration and the wind bend.
	var push := (linear_velocity - _whip_prev) / delta
	_whip_prev = linear_velocity
	if push.length() < 60.0: # not after a restart
		push = global_basis.inverse() * (push + linear_velocity * 0.12)
		var steps := ceili(delta / 0.01)
		for i in steps:
			_whip_v += (Vector2(push.x, -push.z) * 0.9 - _whip * 170.0 - _whip_v * 3.0) * delta / steps
			_whip = (_whip + _whip_v * delta / steps).limit_length(0.5)
	for l in _links:
		l.call()

func _polish(n: Node) -> void:
	var mi := n as MeshInstance3D
	if mi != null and mi.mesh != null:
		var nm := str(mi.name)
		for s in mi.mesh.get_surface_count():
			var bm := mi.get_active_material(s) as BaseMaterial3D
			if bm == null:
				continue
			if "Body" in nm or "Roof" in nm or bm.resource_name == "F1Red":
				# Roof cap/scoop gets its own softer copy: its tight rear-lip curvature turned a mirror coat into a hard hotspot.
				var roof := "Roof" in nm
				if roof:
					bm = bm.duplicate()
					mi.set_surface_override_material(s, bm)
				shine(bm, roof, spec.metal)
			elif "Canopy" in nm or "Glass" in nm:
				bm.albedo_color = Color(0.02, 0.03, 0.05, 1.0)
				bm.metallic = 0.3
				bm.roughness = 0.05
		if "Taillight" in nm:
			_add_reverse_lights(mi)
	for c in n.get_children():
		_polish(c)

static func shine(bm: BaseMaterial3D, roof: bool, metal: float) -> void: # clear-coated paint
	bm.metallic = metal
	bm.roughness = 0.34 if roof else 0.14
	bm.clearcoat_enabled = true
	bm.clearcoat = 0.6 if roof else 1.0
	bm.clearcoat_roughness = 0.3 if roof else 0.02

# Reverse lights: a small white lamp + glow either side of the centre, lit only while backing up.
func _add_reverse_lights(mi: MeshInstance3D) -> void:
	var bb := mi.get_aabb()
	var c := bb.get_center()
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = Color(1.0, 1.0, 1.0)
	var rg := StandardMaterial3D.new()
	rg.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rg.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rg.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rg.cull_mode = BaseMaterial3D.CULL_DISABLED
	rg.albedo_texture = _glow_tex()
	rg.albedo_color = Color(0.9, 0.95, 1.0, 0.8)
	for sx in [-1.0, 1.0]:
		var lamp := MeshInstance3D.new()
		var qm := QuadMesh.new(); qm.size = Vector2(0.2, 0.07); qm.material = rm
		lamp.mesh = qm
		lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lamp.position = Vector3(c.x + sx * bb.size.x * 0.3, c.y - bb.size.y * 0.5 - 0.06, bb.position.z - 0.03)
		lamp.rotation.y = PI # QuadMesh faces +Z; the rear faces -Z
		var halo := MeshInstance3D.new()
		var hq := QuadMesh.new(); hq.size = Vector2(0.45, 0.2); hq.material = rg
		halo.mesh = hq
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		halo.position.z = 0.01
		lamp.add_child(halo)
		lamp.visible = false
		mi.add_child(lamp)
		_rev_lights.append(lamp)

func _glow_tex() -> ImageTexture:
	# Soft-edged horizontal bar: solid core, alpha falls off toward the edges.
	var w := 128
	var h := 32
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var dx := maxf(absf(x / float(w - 1) - 0.5) * 2.0 - 0.8, 0.0) / 0.2
			var dy := absf(y / float(h - 1) - 0.5) * 2.0
			var a := clampf(1.0 - Vector2(dx, dy).length(), 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _find_wheels(n: Node, out: Array[Node3D]) -> void:
	for c in n.get_children():
		if c.name.begins_with("Wheel_"):
			out.append(c)
		else:
			_find_wheels(c, out)

func is_braking() -> bool:
	return brake_override > 0.0 or Input.is_key_pressed(KEY_SPACE)

# Downforce squeezes the springs (15 cm at 290 km/h: the tail went through the road). Only the drawn body is raised by
# as much; longer springs would change how the car drives. 1.45: measured.
func _lift(v2: float) -> float:
	return spec.ride + minf(1.45 * spec.downforce * v2 / (4.0 * spec.spring * spec.mass), 0.25)

# Both local and remote bikes bank about the contact line, independent of the collision hull.
func pose_bike(speed: float, yaw: float, steer: float, delta: float) -> void:
	var bank := clampf(-atan(speed * yaw / 9.8), -0.78, 0.78)
	body.rotation.z = lerpf(body.rotation.z, bank, 1.0 - exp(-7.0 * delta))
	body.position.y = _lift(speed * speed) + 0.125 * (1.0 - cos(body.rotation.z)) # in a lean it stands on the shoulder of its round tyres
	_spin += speed * delta
	front_rotor.basis = Basis(Vector3.UP, steer) * Basis(Vector3.RIGHT, _spin / spec.wheel_f)
	rear_rotor.basis = Basis(Vector3.RIGHT, _spin / spec.wheel_r)

func _physics_process(delta: float) -> void:
	var fv := linear_velocity.dot(global_transform.basis.z) # + forward / - backward
	var t := throttle_override if throttle_override != 0.0 else Input.get_axis(&"ui_down", &"ui_up")
	# REV brakes until the transmission can engage R. Never drive against the brake.
	var braking := is_braking() or (t < 0.0 and fv >= 0.5)
	foot = Vector2(0.0 if t < 0.0 and braking else absf(t), float(braking))
	_cruised = minf(maxf(_cruised, fv), cruise) # set higher on the way, it is not yet there
	if cruise > 0.0:
		if braking or t < 0.0 or not engine_on or fv < _cruised * 0.6: # the driver ends it, or a crash or a hill that is too steep
			cruise = 0.0
		elif t == 0.0:
			t = clampf((cruise - fv) * 3.0, 0.0, 1.0)
	if not engine_on or (t < 0.0 and braking):
		t = 0.0
	var slips := false
	if t > 0.0 and Settings.traction():
		var tail := linear_velocity - angular_velocity.cross(global_basis.z * _wheelbase * 0.5) # of the rear axle
		if fv < 8.0 or rad_to_deg(global_basis.z.angle_to(tail)) > SLIDES: # in every good bend a tyre is at its limit: that alone is no reason
			for w: VehicleWheel3D in _hub_y:
				slips = slips or not w.use_as_steering and w.is_in_contact() and w.get_skidinfo() < 0.9
	_let = move_toward(_let, 0.2 if slips else 1.0, delta * (8.0 if slips else 3.0))
	if t > 0.0:
		t *= _let
	throttle = t
	# Transmission state (not signed velocity, so a spinning car sliding backwards never reads R): R is selected by
	# pulling reverse while stopped/rolling back, D by any throttle, N once it has come to rest.
	if t < 0.0:
		gear = -1
	elif t > 0.0:
		gear = 1
	elif linear_velocity.length() < 0.8:
		gear = 0
	var reversing := gear == -1
	if reversing != _rev_on:
		_rev_on = reversing
		for l in _rev_lights:
			l.visible = reversing
	if braking != _was_braking:
		_was_braking = braking
		lamps.brake(braking)
	if frozen:
		engine_force = 0.0
		brake = 60.0
		steering = 0.0
		return
	# Each tyre grips by what it stands on, eased so crossing the asphalt edge never changes its force in one step.
	var s := steer_override if steer_override != 0.0 else Input.get_axis(&"ui_right", &"ui_left")
	var quick := Settings.sensitivity()
	if s == 0.0 and Settings.tilt():
		var g := Input.get_gravity()
		s = tilt_steer(g if g != Vector3.ZERO else Input.get_accelerometer(), quick) # shortcut: phones without a gravity sensor get the raw, shakier one; smooth it if a player complains
		quick = 1.0 # sensitivity is in the angle already
	# Weak rear tyres alone just spin the car: give the grip back as the slide nears spec.drift, so it holds there.
	var slide := rad_to_deg(global_transform.basis.z.angle_to(linear_velocity)) if fv > 8.0 else INF
	_held = 0.0 if absf(s) < 0.8 else (_held + s * delta if s * _held > 0.0 else s * delta)
	var fast := clampf((140.0 - fv * 3.6) / 30.0, 0.0, 1.0) # fades out from 110 km/h, none at 140: a slide there leaves the road
	_loose = move_toward(_loose, fast * clampf(1.0 - slide / spec.drift, 0.0, 1.0) if spec.drift > 0.0 and absf(_held) > DRIFT_HOLD else 0.0, delta * 5.0)
	body.position.y = _lift(linear_velocity.length_squared())
	feel.update(self, delta)
	body.rotation.x = feel.pose.x
	if spec.style != "BIKE": # pose_bike() leans that
		body.position.y += feel.pose.y
		body.rotation.z = feel.pose.z
	if rough > 0.0 and spec.style != "BIKE":
		rough = maxf(rough - delta * 3.0, 0.0)
		_bumps += minf(absf(fv), 14.0) * delta # faster than that it would only be a blur
		var shake := rough * clampf(absf(fv) / 10.0, 0.0, 1.0)
		body.position.y += shake * (0.010 * sin(_bumps * 5.3) + 0.007 * sin(_bumps * 8.9 + 1.0))
		body.rotation.x += shake * 0.0045 * sin(_bumps * 4.1 + 2.0)
		body.rotation.z += shake * 0.0060 * sin(_bumps * 3.3)
	snow = maxf(snow - delta * 0.5, 0.0)
	_grip = 0.0
	for w: VehicleWheel3D in _hub_y:
		if w.is_in_contact():
			var hold := _surface(w.get_contact_body())
			if snow > 0.0:
				hold = lerpf(hold, minf(hold, spec.grass_grip * SNOW_GRIP), snow)
			_wheel_grip[w] = move_toward(_wheel_grip[w], hold, delta * 3.0)
		w.wheel_friction_slip = (spec.grip_front if w.use_as_steering else spec.grip_rear * (1.0 - DRIFT_LOSS * _loose)) * _wheel_grip[w]
		_grip += _wheel_grip[w] / _hub_y.size()
	# Reverse is a gentle pull that tapers to nothing at REV_MAX; forward is full drive.
	var pull: float = spec.force * (0.5 if spec.awd else 1.0)
	if t >= 0.0:
		pull *= clampf((1.0 - fv * 3.6 / spec.top_kmh) / 0.1, 0.0, 1.0)
		# Only what is left over the air drag shrinks with speed, as in a real car: the top speed stays, the way there takes longer.
		var hold := mass * DRAG * fv / (4.0 if spec.awd else 2.0)
		pull = minf(pull, lerpf(hold, pull, spec.go * minf(1.0, PULL_FULL / maxf(fv, 1.0))))
	if box:
		box.step(delta, fv, maxf(t, 0.0))
		if t >= 0.0:
			pull *= box.share(fv)
	engine_force = t * pull if t >= 0.0 else t * pull * REV_FRAC * clampf((REV_MAX + fv) / 2.0, 0.0, 1.0)
	# Engine braking off-throttle, and a hold brake when nearly stopped, so the car doesn't roll down the grades.
	brake = spec.brake * (brake_override if box and brake_override > 0.0 else 1.0) if is_braking() else (maxf(25.0, spec.brake * REV_BRAKE) if braking else (10.0 if t < 0.0 and fv < -REV_MAX else (0.0 if t != 0.0 else lerpf(HOLD_BRAKE, 1.5, clampf(linear_velocity.length() / 5.0, 0.0, 1.0)))))
	if box and t == 0.0 and not braking and engine_on and fv > 2.0:
		brake = maxf(brake, spec.brake * box.drag(fv))
	if cruise > 0.0 and foot.x == 0.0: # downhill
		brake = maxf(brake, clampf((fv - cruise) * 30.0, 0.0, spec.brake * 0.3))
	# Parking brake: wheel brakes alone creep and jitter on a grade, so latch once stopped and release on throttle or a shove.
	_parked = t == 0.0 and linear_velocity.length() < (0.6 if _parked else 0.3)
	if _parked:
		brake = 12.0
	if snow > 0.0: # Godot's wheels ask how well they hold only in a bend: straight on the brakes would bite as on asphalt
		var most: float = mass * 9.8 * 0.5 * (spec.grip_front + spec.grip_rear) * _grip / _hub_y.size() # N a wheel can pass on
		engine_force = clampf(engine_force, -most * SNOW_GAS, most * SNOW_GAS)
		brake = minf(brake, most / Engine.physics_ticks_per_second)
	# Full lock asks for slightly more than the tyres can give at this speed: more only scrubs, less feels numb.
	var spd2 := maxf(linear_velocity.length_squared(), 1.0)
	steer_lock = minf(spec.steer, _wheelbase * minf(1.15 * spec.grip_front * _grip * (9.8 + spec.downforce * spd2 / mass), TURN_MAX) / spd2)
	steering = move_toward(steering, s * steer_lock, delta * steer_lock / (STEER_TIME * spec.calm) * quick * (1.0 if s != 0.0 else 1.6) * (2.0 if box else 1.0)) # SIMULATOR: the hand on the wheel is the slow part
	if front_rotor:
		pose_bike(fv, angular_velocity.dot(global_basis.y), steering, delta)
	_tipped_time = _tipped_time + delta if global_transform.basis.y.dot(Vector3.UP) < 0.35 else 0.0
	if _tipped_time > 1.5:
		_reset_upright()

# Gravity in the screen's own axes (x right, y up; Android's turned to the display by Godot) -> steering, + = left.
# Measured against the horizon, not against the screen's own "down": that is lost when the phone is held nearly flat.
static func tilt_steer(g: Vector3, sensitivity: float) -> float:
	var deg := rad_to_deg(asin(clampf(-g.normalized().x, -1.0, 1.0)))
	return signf(deg) * clampf((absf(deg) - TILT_DEAD) / (TILT_FULL / sensitivity - TILT_DEAD), 0.0, 1.0)

# The maps name their ground meshes by surface; the heightfield has no named parent.
func _surface(body: Node) -> float:
	var nm := str(body.get_parent().name) if body else ""
	if nm.begins_with("Shoulder") or nm.begins_with("Gravel"):
		return spec.gravel_grip
	return 1.0 if nm.begins_with("Road") or nm.begins_with("Bridge") or nm.begins_with("Curb") else spec.grass_grip

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if frozen:
		return
	var b := state.transform.basis
	# Ground reference = averaged wheel contact normals, so slopes and crests are not fought as "tilt".
	var n := Vector3.ZERO
	for w in _hub_y:
		if w.is_in_contact() and w.get_contact_normal().y > 0.8: # ignore rays that clip a rail's side
			n += w.get_contact_normal()
	if n != Vector3.ZERO:
		_ground_n = n.normalized()
	var fwd := b.z
	var left := b.x
	var av := state.angular_velocity
	var v2 := state.linear_velocity.length_squared()
	var airborne := true
	for w in _hub_y:
		if w.is_in_contact():
			airborne = false
	# In the air the last ground normal is stale: pushing along it (growing with v^2) ran away to 800+ km/h in a long fall.
	if not airborne:
		state.apply_central_force(-_ground_n * spec.downforce * v2)
	else:
		state.apply_central_force(Vector3.DOWN * spec.downforce * minf(Vector2(state.linear_velocity.x, state.linear_velocity.z).length_squared(), 5000.0))
	if airborne: # crest launches: pull the car back down faster so jumps stay short
		var pull := 0.8
		var q := PhysicsRayQueryParameters3D.create(state.transform.origin, state.transform.origin + Vector3.DOWN * 3.5)
		q.exclude = [get_rid()]
		if not state.get_space_state().intersect_ray(q).is_empty():
			pull = AIR_GLUE # ground is just below: a crest launch, so hug the road instead of flying
		state.apply_central_force(Vector3.DOWN * mass * 9.8 * pull)

	if _parked and not airborne: # hold position: cancel the downhill part of gravity and any leftover creep
		state.apply_central_force(-state.total_gravity.slide(_ground_n) * mass)
		state.linear_velocity = state.linear_velocity.project(_ground_n)

	# Roll/pitch measured against the ground. roll>0 = left side up; d(roll)/dt = roll rate about fwd.
	var roll := asin(clampf(left.dot(_ground_n), -1.0, 1.0))
	var pitch := asin(clampf(fwd.dot(_ground_n), -1.0, 1.0))
	var pitch_rate := -av.dot(left) # rotating about +X tips the nose down, so negate
	# Body roll is driven, not left to the raycast vehicle: Godot applies tyre side-force ~0.4 m up, so with
	# the low centre of mass the raw body leaned INTO turns. A real car leans away from the turn by an amount
	# set by cornering force, so steer the roll toward that (yaw rate x speed = centripetal accel, + = left).
	var a_lat := av.dot(_ground_n) * state.linear_velocity.dot(fwd)
	# Never more than the front wheels ask for: the lean takes the load off one side, on full gas that side lets go and the other
	# one turns the car, so with the wheel already straight it held its own bend for ever.
	var asked := v2 * tan(absf(steering)) / _wheelbase
	a_lat = clampf(a_lat, -asked, asked)
	var target := clampf(a_lat / 9.8 * ROLL_PER_G * spec.roll, -ROLL_SOFT * spec.roll, ROLL_SOFT * spec.roll)
	# Tyre impulses land after this callback, so cancel last step's measured kick (disturbance observer).
	_roll_kick = lerpf(_roll_kick, av.dot(fwd) - _roll_set, 0.5)
	var roll_rate := (target - roll) * 7.0 - _roll_kick # critically-damped approach: the anti-roll bar + damper in one
	roll_rate = _cap(roll, roll_rate)
	pitch_rate = _cap(pitch, pitch_rate)

	# Anti-stall: a landing on a crest or a heightmap facet can delete 100+ km/h in ONE step (210 -> 67 km/h). Real
	# ground impacts take a few tenths of a second, so cap the per-step horizontal speed loss while only ground-like
	# contacts exist (terrain, road, kerbs: heightmap edges give bogus vertical normals);
	# rails and solid props (groups rail/solid) keep their hard response.
	var hv := Vector3(state.linear_velocity.x, 0.0, state.linear_velocity.z)
	var wall := false
	for i in state.get_contact_count():
		var o := state.get_contact_collider_object(i)
		if o is Node and ((o as Node).is_in_group(&"rail") or (o as Node).is_in_group(&"solid")):
			wall = true
	if state.transform.origin.distance_to(_prev_p) > 4.0 or wall or _wall_last: # teleport, respawn or wall hit: no cap
		_prev_h = hv
	var allow := GROUND_DECEL * state.step
	if _prev_h.length() - hv.length() > allow or (not wall and not _wall_last and hv.distance_to(_prev_h) > KICK_MAX):
		# Keep the old heading: following the direction after the hit turned a snagged seam into a full-speed sideways launch.
		hv = _prev_h.normalized() * maxf(_prev_h.length() - allow, 0.0)
		state.linear_velocity = Vector3(hv.x, state.linear_velocity.y, hv.z)
	_wall_last = wall

	var scraping := false
	for i in state.get_contact_count():
		var o := state.get_contact_collider_object(i)
		if o is Node and (o as Node).is_in_group(&"rail"):
			scraping = true
			# Wall normal, flattened and pointing back toward the car.
			var wn := state.get_contact_local_normal(i)
			wn.y = 0.0
			if wn.length() < 0.1:
				continue
			wn = wn.normalized()
			if wn.dot(state.transform.origin - state.get_contact_local_position(i)) < 0.0:
				wn = -wn
			var v := state.linear_velocity
			var into := v.dot(wn)
			rail_pos = state.get_contact_collider_position(i)
			if into < 0.0:
				v -= wn * into * 1.15 # remove the into-wall part (+ a slight push off) -> slide along the tangent
				if into < -2.0: # firm hit: add a small horizontal rebound (never vertical) and report it for sparks/dust
					v += wn * minf(-into * 0.25, 2.5)
					if _rail_cool <= 0.0:
						rail_hit.emit(rail_pos, -into)
					_rail_cool = 0.3
			var up_v := v.dot(_ground_n)
			if up_v > 0.0:
				v -= _ground_n * up_v  # no launch off the rail (relative to the road, so uphill sections still climb)
			state.linear_velocity = v
	var knock := 0.0
	if bump.is_valid(): # after the kick limit above, before the rail: no car is pushed through it
		var b2: Array = bump.call(state)
		state.linear_velocity += b2[0]
		knock = b2[1]
	var align := 0.0
	if guard.is_valid():
		align = _guard_slide(state)
		scraping = scraping or align != 0.0
	rail_contact = scraping
	_rail_cool -= state.step
	if scraping: # a rail hit adds no pitch spin either: settle back toward the ground plane
		pitch_rate = _cap(pitch, -pitch * 8.0)

	_roll_set = roll_rate
	var yaw_rate := av.dot(b.y) + knock
	# Yaw-rate limit (tyre grip can't turn a 200 km/h car faster than ~75 m/s^2; a clamp, because easing towards it
	# damped every normal turn too and made the steering feel slow) plus extra damping off the asphalt,
	# so touching the curb or gravel bleeds off rotation instead of snapping the car round.
	var spd := state.linear_velocity.length()
	var w_max := clampf(75.0 / maxf(spd, 1.0), 1.2, 3.0)
	yaw_rate = clampf(yaw_rate, -w_max, w_max)
	if align != 0.0:
		yaw_rate = lerpf(yaw_rate, align, 0.3)
	yaw_rate *= exp(-3.0 * (1.0 - _grip) * state.step)
	state.angular_velocity = b.y * yaw_rate + fwd * roll_rate - left * pitch_rate
	_prev_h = Vector3(state.linear_velocity.x, 0.0, state.linear_velocity.z)
	_prev_p = state.transform.origin

# Guardrail worked out from the road's centreline instead of from collision contacts: a wall built of segments gave
# sideways normals at its joints and stopped the car dead. Clamps the speed towards the rail so no corner passes it, and
# returns the yaw rate that turns the car along the rail (0 = not touching).
func _guard_slide(state: PhysicsDirectBodyState3D) -> float:
	var g: Array = guard.call(state.transform.origin)
	var left: Vector3 = g[0]
	var b := state.transform.basis
	var reach: float = absf(b.x.dot(left)) * spec.hull.x + absf(b.z.dot(left)) * spec.hull.z # body half extents towards the rail
	var side := signf(g[1])
	var out := left * side
	var gap: float = g[2] - absf(g[1]) - reach
	var v := state.linear_velocity
	var into := v.dot(out)
	var limit := gap / state.step if gap > 0.0 else maxf(gap * 8.0, -3.0) # may just reach the face; if past it, ease back
	if into <= limit:
		return 0.0
	v -= out * (into - limit)
	rail_pos = state.transform.origin + out * reach
	if into > 2.0:
		v -= out * minf(into * 0.15, 1.5) # small rebound
		if _rail_cool <= 0.0:
			rail_hit.emit(rail_pos, into)
		_rail_cool = 0.3
	state.linear_velocity = v
	var along := left.cross(Vector3.UP) # road direction
	var fwd := b.z
	if fwd.dot(along) < 0.0:
		along = -along
	var turn := fwd.signed_angle_to(along, Vector3.UP)
	if absf(turn) > 1.2 or v.dot(fwd) < 1.0: # nearly square on, or reversing: leave the heading to the driver
		return 0.001
	return clampf(turn * 4.0, -2.0, 2.0) + 0.001

# Rate limit for one tilt axis: inside the cap anything goes; at the cap, only motion back toward level.
func _cap(angle: float, rate: float) -> float:
	var over := absf(angle) - TILT_MAX
	if over < 0.0:
		var room := -over * 60.0 # don't overshoot the cap within one physics step
		return clampf(rate, -room, room) if signf(rate) == signf(angle) else rate
	var back := -signf(angle) * minf(over * 20.0, 2.0)
	return back if signf(rate) == signf(angle) or absf(rate) < absf(back) else rate

# Safety net: if it still ends up on its side or roof, put it back on its wheels.
func _reset_upright() -> void:
	_tipped_time = 0.0
	var f := global_transform.basis.z
	f.y = 0.0
	f = f.normalized() if f.length() > 0.1 else Vector3.FORWARD
	global_transform = Transform3D(Basis(Vector3.UP.cross(f).normalized(), Vector3.UP, f), global_position + Vector3.UP * 1.5)
	reset_physics_interpolation()
	linear_velocity = Vector3.ZERO
	_prev_h = Vector3.ZERO
	angular_velocity = Vector3.ZERO
