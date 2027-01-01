extends Node3D

const Gfx := preload("res://scripts/gfx.gd")
const Settings := preload("res://scripts/settings.gd")
const Story := preload("res://scripts/story.gd")
const City := preload("res://scripts/city.gd")
const Mountain := preload("res://scripts/mountain.gd")
const Valley := preload("res://scripts/valley.gd")
const Fantasy := preload("res://scripts/fantasy_trees.gd")
const Desert := preload("res://scripts/desert.gd")
const North := preload("res://scripts/north.gd")
const Islamabad := preload("res://scripts/islamabad.gd")
const Pak := preload("res://scripts/pak.gd") # an Islamabad too
const Long := preload("res://scripts/long.gd") # and this a Pak
const Look := preload("res://scripts/look.gd")
const Car := preload("res://scripts/car.gd")
const Gearbox := preload("res://scripts/gearbox.gd")
const Hud := preload("res://scripts/hud.gd")
const SimPad := preload("res://scripts/sim_pad.gd")
const Menu := preload("res://scripts/menu.gd")
const Sound := preload("res://scripts/sound.gd")
const Traffic := preload("res://scripts/traffic.gd")
const WayTraffic := preload("res://scripts/way_traffic.gd")
const Weather := preload("res://scripts/weather.gd")
const NetRace := preload("res://scripts/net_race.gd")
const NetRoam := preload("res://scripts/net_roam.gd")
const Regions := preload("res://scripts/regions.gd")
const Borders := preload("res://scripts/borders.gd")
const WorldMap := preload("res://scripts/world_map.gd")

# ---- World ----
const ROAD_HALF := 6.0                     # Blender race_track.blend: 12 m asphalt
const SH_IN := 7.3                         # kerb outer edge
const RAIL_OFF := 24.0                     # barrier face
const SPEED_SHIFTS := [0.0, 45.0, 80.0, 120.0, 160.0, 205.0, 260.0] # km/h at each gear change (also the RPM bar), scaled down for slower cars
const LAPS := 3
const SKID_MAX := 1200 # ribbon pieces (~0.35 m each) shared by both rear tyres

var car: VehicleBody3D
var cam := Camera3D.new()
const SHADE := 0.9          # how dark it is under the car
var contact_shadow: Node3D
var _road_under := -0.5     # the road's height seen from the car, as long as it is on the road
var fps_label: Label
var dust: CPUParticles3D
var smoke: Array[CPUParticles3D] = []
var skid_mm: MultiMesh
var skid_n := 0
var _skid_last: Array[Vector3] = [Vector3.INF, Vector3.INF]
var _trk := PackedVector2Array() # centerline (x, z) every ~4 m, from the Blender circuit
var _hint := 0
var _trk_y := PackedFloat32Array() # road height per sample (open world only)
var open_world := true
var _sun: DirectionalLight3D
var _env: Environment
const DAY := 24.0            # minutes that a day of the game takes: one is an hour
var hour := 10.0            # 0..24, the clock goes on from drive to drive (weather.gd keeps it)
var dusk := 0.0             # the sun: 0 high, 1 on the horizon
var night := 0.0            # 0 day, 1 no more daylight
var sun_at := Vector3.UP    # where the sun or the moon stands; the light comes from a little higher when it is on the horizon
# open-world checkpoint race: reach each gate before the clock runs out; every gate adds time
const CP_STEP := 110      # samples between gates (~660 m)
const CP_TIME := 18.0
const GATE_HALF := 6.0     # trigger radius: the asphalt, not the dirt shoulder
const OFF_ROAD := 16.0     # lateral distance that counts as lost
const OFF_TIME := 3.0
const GUARD_OFF := 8.0     # valley road: guardrail face, just inside the roadside poles
const GUARD_BRIDGE := 5.15 # ...narrowing to just inside the solid parapet of the bridge (5.22): cars ran into its end
const GUARD_BACK := 0.6
const FALL_DEPTH := 5.0    # this far below the road = fell off: put straight back on it
var _cp_next := 1
var _cp_t := 60.0
var _cp_run := false
var _cp_over := 0.0
var _cp_flash := 0.0
var _gate: Node3D
const MAP_FILE := "user://map.cfg"

const CAM_MODES := ["CHASE", "HIGH", "HOOD", "INSIDE"] # INSIDE only for a car that has an inside, see cockpit.gd
const Cockpit := preload("res://scripts/cockpit.gd")
var cockpit: Node3D          # built the first time the player looks
var km := 0.0                # on the clock of this car, see _save_km
var _km_of := 0              # whose clock: the garage picks the next car before this scene ends
var _look_finger := -1       # the finger that turns the view
var _turn := Vector2.ZERO    # rad it has turned the view from its place: round the car, and up (INSIDE has cockpit.look)
var _starting: Tween         # the starter motor is running
var _engine_btn: Button
var _cruise_btn: Button
var _faster_btns := {} # km/h more or less for the cruise control -> its button
var _traction_btn: Button
var _sim_btn: Button
var _plain_btns: Array[Button] = [] # the arrows, GAS and BRK, which SIMULATOR replaces
var _sim_pads: Array[Control] = []  # by these: steering wheel, gas, brake
var _gear_btns: Array[Button] = []  # AUTO / MANUAL, +, -
var _window_btn: Button
var _wiper_btn: Button
var _more_btn: Button          # opens the row of switches
var _row_used := 0             # ms: the last touch of the row
const ROW_OPEN := 5000         # ms: then it shuts by itself, seen from INSIDE it covers the road
var _switches: Array[Button] = [] # that row
var _lights_btn: Button
var _horn_btn: Button
var _horn_down := false
var _horn_snd: AudioStreamPlayer
var _signal_btns := {} # 1: left, -1: right
var _ticked := false   # the relay of the indicators
const CHASE_FOV := Vector2(55.0, 66.0) # deg, standing and fast: a longer lens than the other views, the car is big and not stretched
var cam_mode := 0
var _speed_panel: PanelContainer
var speed_label: Label
var rpm_bar: Control
var map_ctl: Control
var _map_t := 0.0 # s since the small map was drawn
var world_map: CanvasLayer # the whole world, by a tap on map_ctl; null on the circuit
var speed_fx: ColorRect
var _off_t := 0.0
var _guard_face := PackedFloat32Array() # rail offset per road sample (valley road)
var _off_label: Label
var city: Node3D            # while the car is at home: in the valley, on the mountain, in the city
var mountain: Node3D # the road over FALCON PASS
var valley: Node3D   # the ground of that map, and what stands beside the ring road
var own: Node3D      # the desert, the northern road, Islamabad or a place north of it, whichever the car is in
var north: Node3D
var desert: Node3D   # open, but without the city, the mountain, gates and traffic
var map_name := "open" # the region the car is in, or the circuit
var _shapes := {}    # see _points()
var regions: Node    # builds the other ones, see _enter()
var borders: Node3D  # the ways from one into the next
var roam := false          # free drive: starts in the city, no gates and no clock (set by menu.gd)
var score := 0            # close passes of the traffic this run
var _close_label: Label
var _push := 1.0 # LONG DRIVE: what the gearbox makes of the gas pedal, 0 = the driver just rolls along
var _rpm := 0.25
var _cam_dir := Vector3.FORWARD # smoothed chase heading: smoothing the angle (not the distance) keeps the car framed at speed
var _cam_ready := false
const GOOD_FPS := 0.95 # of Gfx.goal(), less than this: AUTO resolution goes one size down. Not 1: the picture fell to 480 lines
const SLOW_FPS := 30.0 # less than this over 10 s of driving: the phone gets GFX LOW, unless the player chose
var _fps_t := 0.0
var _fps_n := 0
# Lap timing: the start line is wherever the car spawns; a lap is one full forward turn around the ring.
const BEST_FILE := "user://best_lap.cfg"
var lap_label: Label
var _lap_prog := 0.0   # forward angle travelled this lap (rad)
var _lap_prev := 0.0
var _lap_time := 0.0
var _lap_n := 1
var _race_time := 0.0
var sfx: Node
var weather: Node3D
var _muted := false
var _pause_ui: CanvasLayer
var _hud: CanvasLayer # buttons, speed, map: hidden under the pause menu and the story cards
var _mute_btn: Button
var _lap_run := false  # timer starts with the first gas
var _best_lap := -1.0
var _lap_flash := ""
var _lap_flash_t := 0.0
var sparks: CPUParticles3D
var spark_burst: CPUParticles3D
var impact_dust: CPUParticles3D
var gear_label: Label
var _ui_size := Vector2(1920, 1080)
var _ring_mat: ShaderMaterial # distant mountains: haze colour follows the day cycle
var story: Node
var race: Node3D # multiplayer race, or with `roam` a drive together; else null
var menu: CanvasLayer # null when a test builds this scene by hand

func _ready() -> void:
	# Godot's Android vsync locks to 30 when it misses the 60Hz beat; OS compositor still paces to 60, so disable it for a steady 60.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var cfg := ConfigFile.new()
	cfg.load(MAP_FILE)
	map_name = cfg.get_value("map", "name", "open")
	open_world = map_name != "circuit"
	_build_map()
	if open_world and own == null: # home, or a map saved by a build that had more of them
		map_name = "open"
	_set_up()

func _build_map() -> void: # also called by regions.gd, for a region that the car is not in yet
	if map_name == "desert":
		desert = Desert.new()
		desert.name = "Desert"
		add_child(desert)
		own = desert
		desert.build(self) # fills _trk
	elif map_name == "north":
		north = North.new()
		north.name = "North"
		add_child(north)
		own = north
		north.build(self)
	elif Regions.chained(map_name):
		own = Islamabad.new() if map_name == "islamabad" else Long.new() if map_name in Long.Real.PLACES else Pak.new()
		own.name = map_name.capitalize()
		add_child(own)
		own.build(self)
	elif open_world:
		var wp: PackedFloat32Array = preload("res://scripts/world_data.gd").pts()
		for i in wp.size() / 3:
			_trk.append(Vector2(wp[3 * i], wp[3 * i + 1]))
			_trk_y.append(wp[3 * i + 2])
	else:
		var pts := PackedFloat32Array([-0.35,-0,3.65,-0,7.65,-0,11.65,-0,15.65,-0,19.65,-0,23.65,-0,27.65,-0,31.65,-0,35.65,-0,39.65,-0,43.65,-0,47.65,-0,51.65,-0,55.65,-0,59.65,-0,63.65,-0,67.65,-0,71.65,-0,75.65,-0,79.65,-0,83.65,-0,87.65,-0,91.65,-0,95.65,-0,99.65,-0,103.65,-0,107.65,-0,111.65,-0,115.65,-0,119.65,-0,123.64,-0,127.64,-0,131.64,-0,135.64,-0,139.64,-0,143.64,-0,147.64,-0,151.64,0.01,155.64,0.03,159.64,0.08,163.64,0.15,167.64,0.24,171.64,0.35,175.64,0.47,179.63,0.61,183.63,0.76,187.63,0.91,191.62,1.08,195.62,1.25,199.62,1.42,203.61,1.59,207.61,1.76,211.6,1.93,215.6,2.09,219.6,2.24,223.59,2.39,227.59,2.52,231.59,2.64,235.59,2.75,239.59,2.83,243.59,2.9,247.59,2.94,251.58,2.96,255.58,2.95,259.58,2.91,263.58,2.83,267.58,2.72,271.58,2.57,275.57,2.38,279.57,2.14,283.55,1.84,287.54,1.49,291.52,1.09,295.49,0.61,299.45,0.08,303.41,-0.51,307.36,-1.12,311.31,-1.75,315.26,-2.4,319.2,-3.07,323.14,-3.77,327.07,-4.49,331,-5.24,334.92,-6.02,338.84,-6.84,342.75,-7.69,346.65,-8.57,350.54,-9.5,354.42,-10.47,358.29,-11.49,362.14,-12.56,365.98,-13.67,369.81,-14.85,373.61,-16.08,377.39,-17.38,381.15,-18.74,384.89,-20.18,388.59,-21.7,392.26,-23.29,395.89,-24.97,399.47,-26.75,403,-28.62,406.48,-30.6,409.88,-32.7,413.22,-34.9,416.47,-37.24,419.62,-39.7,422.67,-42.29,425.6,-45,428.44,-47.82,431.17,-50.75,433.8,-53.76,436.34,-56.85,438.78,-60.02,441.14,-63.25,443.4,-66.54,445.58,-69.9,447.68,-73.3,449.7,-76.76,451.62,-80.26,453.48,-83.81,455.24,-87.39,456.93,-91.02,458.53,-94.68,460.05,-98.38,461.48,-102.12,462.83,-105.88,464.08,-109.68,465.24,-113.51,466.3,-117.37,467.24,-121.26,468.08,-125.17,468.79,-129.1,469.37,-133.06,469.79,-137.04,470.04,-141.03,470.08,-145.03,469.91,-149.02,469.55,-153.01,469.03,-156.97,468.33,-160.91,467.5,-164.82,466.52,-168.7,465.43,-172.55,464.2,-176.35,462.86,-180.12,461.41,-183.85,459.86,-187.53,458.2,-191.17,456.44,-194.77,454.58,-198.31,452.63,-201.8,450.57,-205.22,448.42,-208.6,446.16,-211.9,443.8,-215.13,441.33,-218.27,438.75,-221.33,436.05,-224.28,433.22,-227.11,430.25,-229.78,427.13,-232.28,423.86,-234.59,420.48,-236.72,416.99,-238.68,413.41,-240.47,409.76,-242.1,406.05,-243.58,402.28,-244.93,398.47,-246.14,394.62,-247.22,390.74,-248.18,386.82,-249.01,382.89,-249.73,378.93,-250.32,374.96,-250.81,370.98,-251.18,366.99,-251.43,362.99,-251.57,358.99,-251.6,355,-251.5,351,-251.28,347.02,-250.94,343.05,-250.46,339.1,-249.82,335.2,-248.92,331.4,-247.7,327.67,-246.25,324.02,-244.61,320.46,-242.8,316.95,-240.87,313.51,-238.83,310.12,-236.71,306.77,-234.53,303.45,-232.29,300.17,-230.01,296.9,-227.7,293.65,-225.38,290.4,-223.04,287.16,-220.7,283.91,-218.37,280.64,-216.06,277.35,-213.78,274.03,-211.56,270.67,-209.39,267.24,-207.32,263.76,-205.36,260.19,-203.56,256.52,-201.98,252.73,-200.69,248.84,-199.79,244.88,-199.24,240.89,-199,236.89,-199.1,232.91,-199.53,228.99,-200.28,225.13,-201.33,221.35,-202.64,217.66,-204.18,214.05,-205.91,210.52,-207.78,207.04,-209.76,203.61,-211.8,200.2,-213.89,196.79,-215.99,193.36,-218.05,189.9,-220.06,186.55,-222.23,183.4,-224.7,180.43,-227.38,177.6,-230.2,174.87,-233.12,172.21,-236.11,169.59,-239.13,166.98,-242.17,164.37,-245.19,161.71,-248.19,158.98,-251.11,156.14,-253.92,153.13,-256.55,149.9,-258.91,146.37,-260.78,142.53,-261.87,138.55,-261.8,134.88,-260.29,131.71,-257.85,128.97,-254.94,126.5,-251.8,124.19,-248.53,121.98,-245.19,119.83,-241.83,117.67,-238.46,115.49,-235.11,113.23,-231.8,110.87,-228.58,108.35,-225.47,105.63,-222.54,102.65,-219.88,99.34,-217.63,95.71,-215.98,91.82,-215.1,87.82,-215.1,83.87,-215.67,79.99,-216.64,76.2,-217.91,72.48,-219.39,68.84,-221.05,65.26,-222.83,61.73,-224.71,58.25,-226.67,54.8,-228.7,51.38,-230.77,47.98,-232.89,44.6,-235.03,41.24,-237.19,37.88,-239.36,34.53,-241.54,31.17,-243.72,27.81,-245.89,24.44,-248.04,21.06,-250.17,17.65,-252.27,14.23,-254.33,10.77,-256.34,7.27,-258.29,3.73,-260.15,0.15,-261.93,-3.47,-263.64,-7.08,-265.34,-10.7,-267.04,-14.33,-268.74,-17.95,-270.43,-21.58,-272.11,-25.21,-273.78,-28.85,-275.44,-32.5,-277.09,-36.15,-278.72,-39.81,-280.34,-43.47,-281.94,-47.15,-283.52,-50.83,-285.08,-54.52,-286.62,-58.22,-288.14,-61.93,-289.63,-65.65,-291.1,-69.38,-292.54,-73.12,-293.96,-76.87,-295.36,-80.63,-296.72,-84.4,-298.06,-88.18,-299.38,-91.96,-300.67,-95.74,-301.99,-99.51,-303.33,-103.27,-304.69,-107.03,-306.06,-110.78,-307.44,-114.54,-308.81,-118.29,-310.19,-122.05,-311.55,-125.82,-312.91,-129.58,-314.25,-133.36,-315.57,-137.14,-316.86,-140.94,-318.13,-144.74,-319.37,-148.56,-320.56,-152.39,-321.72,-156.23,-322.83,-160.08,-323.89,-163.96,-324.9,-167.84,-325.83,-171.75,-326.7,-175.67,-327.49,-179.61,-328.18,-183.56,-328.79,-187.53,-329.28,-191.51,-329.65,-195.51,-329.89,-199.5,-329.99,-203.5,-329.95,-207.5,-329.8,-211.49,-329.53,-215.47,-329.16,-219.44,-328.68,-223.4,-328.11,-227.35,-327.44,-231.27,-326.69,-235.18,-325.84,-239.07,-324.91,-242.94,-323.9,-246.79,-322.81,-250.62,-321.65,-254.42,-320.41,-258.2,-319.11,-261.96,-317.74,-265.7,-316.31,-269.41,-314.82,-273.09,-313.27,-276.76,-311.67,-280.4,-310,-284.01,-308.29,-287.6,-306.53,-291.17,-304.73,-294.72,-302.87,-298.24,-300.97,-301.73,-299.03,-305.2,-297.04,-308.65,-295.01,-312.07,-292.94,-315.46,-290.82,-318.83,-288.66,-322.16,-286.45,-325.47,-284.2,-328.74,-281.9,-331.99,-279.56,-335.19,-277.17,-338.37,-274.74,-341.5,-272.25,-344.59,-269.71,-347.64,-267.12,-350.64,-264.48,-353.59,-261.78,-356.49,-259.03,-359.33,-256.21,-362.11,-253.33,-364.82,-250.39,-367.46,-247.38,-370.01,-244.31,-372.48,-241.16,-374.84,-237.93,-377.1,-234.63,-379.24,-231.25,-381.26,-227.8,-383.14,-224.27,-384.91,-220.68,-386.56,-217.04,-388.1,-213.35,-389.55,-209.62,-390.89,-205.85,-392.15,-202.06,-393.31,-198.23,-394.38,-194.38,-395.37,-190.5,-396.27,-186.6,-397.1,-182.69,-397.84,-178.76,-398.5,-174.82,-399.08,-170.86,-399.58,-166.89,-400,-162.91,-400.34,-158.93,-400.59,-154.94,-400.75,-150.94,-400.83,-146.94,-400.8,-142.94,-400.68,-138.94,-400.45,-134.95,-400.1,-130.97,-399.6,-127,-398.93,-123.06,-398.08,-119.15,-397.06,-115.28,-395.9,-111.45,-394.61,-107.67,-393.18,-103.93,-391.63,-100.25,-389.98,-96.6,-388.24,-93,-386.4,-89.45,-384.48,-85.94,-382.48,-82.48,-380.42,-79.05,-378.3,-75.66,-376.12,-72.31,-373.89,-68.99,-371.61,-65.7,-369.29,-62.44,-366.94,-59.2,-364.55,-55.99,-362.14,-52.8,-359.71,-49.62,-357.31,-46.43,-354.95,-43.2,-352.62,-39.95,-350.3,-36.69,-347.95,-33.45,-345.56,-30.24,-343.11,-27.09,-340.55,-24.01,-337.87,-21.04,-335.05,-18.2,-332.09,-15.52,-328.98,-13.01,-325.71,-10.7,-322.32,-8.59,-318.8,-6.69,-315.18,-4.99,-311.48,-3.48,-307.7,-2.16,-303.87,-1.01,-300,-0,-296.09,0.83,-292.15,1.52,-288.19,2.08,-284.21,2.53,-280.23,2.89,-276.24,3.17,-272.25,3.38,-268.25,3.53,-264.25,3.63,-260.25,3.68,-256.25,3.7,-252.25,3.68,-248.25,3.63,-244.25,3.55,-240.26,3.45,-236.26,3.33,-232.26,3.19,-228.26,3.03,-224.27,2.86,-220.27,2.68,-216.28,2.49,-212.28,2.3,-208.29,2.1,-204.29,1.9,-200.3,1.7,-196.3,1.5,-192.31,1.3,-188.31,1.11,-184.32,0.93,-180.32,0.75,-176.33,0.59,-172.33,0.44,-168.33,0.31,-164.33,0.2,-160.33,0.11,-156.33,0.04,-152.34,0.01,-148.34,-0,-144.34,-0,-140.34,-0,-136.34,-0,-132.34,-0,-128.34,-0,-124.34,-0,-120.34,-0,-116.34,-0,-112.34,-0,-108.34,-0,-104.34,-0,-100.34,-0,-96.34,-0,-92.34,-0,-88.34,-0,-84.34,-0,-80.34,-0,-76.34,-0,-72.34,-0,-68.34,-0,-64.34,-0,-60.34,-0,-56.34,-0,-52.34,-0,-48.34,-0,-44.34,-0,-40.34,-0,-36.34,-0,-32.34,-0,-28.34,-0,-24.34,-0,-20.34,-0,-16.35,-0,-12.35,-0,-8.35,-0,-4.35,-0])
		for i in pts.size() / 2:
			_trk.append(Vector2(pts[2 * i], pts[2 * i + 1]))
	_build_track()

func _set_up() -> void:
	# Only what drives is drawn between two physics steps: at 45 FPS (Android's limit on a 90 Hz screen) a frame covers one step or two
	# by turns, and the picture shook.
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	if open_world:
		regions = Regions.new()
		regions.start(self)
		borders = Borders.new()
		add_child(borders)
		borders.build()
		borders.visible = not own is Islamabad
		add_child(regions)
	hour = Weather.kept_hour()
	_build_sky()
	Gfx.apply(self)
	Gfx.ask_rate()

	car = load("res://scripts/car.gd").new()
	if Islamabad.long:
		car.spec = Car.real(car.spec)
	car.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_ON
	add_child(car)
	_km_of = Car.pick()
	km = Car.Tuning.km(_km_of)
	if open_world:
		car.guard = own.guard if own else _guard_at
	_place_car_at_road_start()
	_build_contact_shadow()
	_build_fx()
	if desert:
		desert.dress()
	_dust_colours()
	sfx = Sound.new()
	add_child(sfx)
	sfx.setup(car, open_world)
	sfx.shifted.connect(car.feel.shift)
	weather = Weather.new()
	add_child(weather)

	cam.fov = CHASE_FOV.x
	cam.near = 0.1
	cam.far = 9000.0 if own is Islamabad else 5000.0 if open_world else 1400.0 # from FALCON PASS to the mountains at the far end; high ranges are seen from further off
	cam.cull_mask &= ~(Cockpit.OUT | 512) # 512: city_light.gd puts it on every part of the car at night
	add_child(cam)

	_build_touch_ui()
	if "--selftest" in OS.get_cmdline_user_args():
		_selftest()
	elif get_tree().current_scene == self:
		get_tree().quit_on_go_back = false # the menu handles Android back
		menu = Menu.new()
		add_child(menu)
		menu.setup(self)
		var keeper := Timer.new()
		keeper.wait_time = 10.0 # the game may be closed without a word (GPU crash, docs/GAME_PLAN.md 1.6)
		keeper.timeout.connect(_save_drive)
		add_child(keeper)
		keeper.start()
		if (city or own is Islamabad) and race == null:
			_traffic(Gfx.traffic() > 0)
	elif own == null:
		story = Story.new()
		add_child(story)
		story.setup(self, open_world)

# ---------------- Terrain ----------------
# ---------------- Procedural surface textures ----------------
# Charcoal asphalt: tileable mottling + fine grain + sparse light aggregate. Returns [albedo, normal, roughness].
# Gravel/dirt runoff: brown base with scattered domed pebbles (drawn wrapped so the tile is seamless).
# White texture whose alpha falls off radially; used by the contact shadow and dust.
# The shade under a car: dark all over its floor, soft for the last half metre. size: m
func _shade_tex(size: Vector2) -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var soft := minf(0.55, size.x * 0.5)
	for y in 64:
		for x in 64:
			var out := ((Vector2(x - 31.5, y - 31.5).abs() / 32.0 * size * 0.5) - size * 0.5 + Vector2.ONE * soft).max(Vector2.ZERO).length()
			img.set_pixel(x, y, Color(1, 1, 1, pow(clampf(1.0 - out / soft, 0.0, 1.0), 1.5)))
	return ImageTexture.create_from_image(img)

func _soft_tex(power: float) -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
			img.set_pixel(x, y, Color(1, 1, 1, pow(clampf(1.0 - d, 0.0, 1.0), power)))
	return ImageTexture.create_from_image(img)

# ---------------- Road ----------------
# Gravel runoff height above the ring base: just below the asphalt, draining slightly outward.
# One quad of a ribbon from angle t0 to t1, radial offsets a..b at heights ha/hb.
# Each end uses its own radial so neighbouring segments share edge vertices exactly
# (a shared mid-angle radial left wedge gaps that showed the grass through the road).
func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

func _commit(st: SurfaceTool, mat: Material, tangents: bool) -> ArrayMesh:
	st.generate_normals()
	if tangents:
		st.generate_tangents()
	st.set_material(mat)
	return st.commit()

# Faint rubber left on the racing line: two tyre-width strips weaving across the road, patchy alpha.
# ---------------- Guardrails (both sides, with collision) ----------------
# Street lamps behind the rail, alternating sides every ~65 m: post + arm + emissive head.
# Yellow/black chevrons on the outside of each corner + red-bordered 150/100/50 m boards before it.
func _mm(mesh: Mesh, xforms: Array[Transform3D], tint: bool, colors: Array[Color] = []) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = tint
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for k in xforms.size():
		mm.set_instance_transform(k, xforms[k])
		if tint:
			mm.set_instance_color(k, colors[k])
		if k % 64 == 0:
			Gfx.rest()
	var inst := MultiMeshInstance3D.new(); inst.multimesh = mm; add_child(inst)
	Gfx.rest()
	return inst

# ---------------- Props: instanced pines, broadleaf trees, bushes, rocks ----------------
# Bakes several low-poly primitives into one vertex-coloured mesh, so each tree type is one draw call.
# get_mesh_arrays() reads the points back from the graphics chip, which costs half a frame: once per shape, and all boxes are one.
func _points(m: PrimitiveMesh) -> Array:
	if m is BoxMesh:
		if not _shapes.has("box"):
			_shapes.box = BoxMesh.new().get_mesh_arrays() # 1 x 1 x 1
		return _shapes.box
	var key := m.get_class()
	for p in m.get_property_list():
		if p.usage & PROPERTY_USAGE_STORAGE:
			key += " " + str(m.get(p.name))
	if not _shapes.has(key):
		_shapes[key] = m.get_mesh_arrays()
	return _shapes[key]

func _add_part(st: SurfaceTool, m: PrimitiveMesh, xf: Transform3D, c: Color) -> void:
	Gfx.rest()
	var arr := _points(m)
	if m is BoxMesh:
		xf = xf * Transform3D(Basis.from_scale(m.size), Vector3.ZERO) # its normals lie along its own axes: only their length changes
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for k in idx:
		st.set_color(c)
		st.set_normal((xf.basis * norms[k]).normalized())
		st.add_vertex(xf * verts[k])

func _cone(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.0; c.bottom_radius = r; c.height = h
	c.radial_segments = 7; c.rings = 0
	return c

func _ball(r: float, seg: int = 7, rings: int = 4) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r; s.height = r * 2.0
	s.radial_segments = seg; s.rings = rings
	return s

func _trunk(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r * 0.7; c.bottom_radius = r; c.height = h
	c.radial_segments = 6; c.rings = 0
	return c

func _baked(parts: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		_add_part(st, p[0], Transform3D(Basis.IDENTITY, p[1]), p[2])
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	st.set_material(m)
	return st.commit()

# ---------------- Sky / atmosphere ----------------
const SKY_SHADER := """
shader_type sky;
// No TIME and no LIGHT0 in here: either would bake the whole sky into the light again in every frame. weather.gd tells the hour twice a second.
uniform vec3 top_col : source_color = vec3(0.22, 0.42, 0.76);
uniform vec3 hor_col : source_color = vec3(0.72, 0.81, 0.90);
uniform vec3 gnd_col : source_color = vec3(0.45, 0.49, 0.50);
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform float cover = 0.5;
uniform vec3 cloud_col : source_color = vec3(0.987, 0.991, 1.0);
uniform float gleam = 0.0; // a bright band only reflections see: car paint shines under a dull sky; too high up for the road to mirror
uniform float photo = 1.0; // 1: the photographed skies, 0: the colours above, for rain, fog and snow
uniform sampler2D day_sky : source_color, filter_linear, repeat_enable; // the upper half of a panorama each, see tools/make_textures.py
uniform sampler2D dusk_sky : source_color, filter_linear, repeat_enable;
uniform sampler2D night_sky : source_color, filter_linear, repeat_enable;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0); // or to the moon
uniform vec3 sun_glow = vec3(1.0);
uniform vec3 haze : source_color = vec3(0.67, 0.74, 0.81);
uniform float dusk = 0.0;
uniform float night = 0.0;
uniform float crisp = 0.0; // 1 on HIGH
uniform float side = -1.0; // the morning is the evening seen in a mirror

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	float sd = max(dot(d, sun_dir), 0.0);
	vec3 dim = mix(vec3(1.0), vec3(0.05, 0.07, 0.13), night);
	vec3 col = vec3(0.0);
	if (photo < 1.0) {
		col = mix(hor_col, top_col, pow(clamp(h, 0.0, 1.0), 0.45));
		if (h > 0.0) {
			vec2 uv = d.xz / (h + 0.12) * 0.18;
			float n = texture(clouds, uv).r * 0.7 + texture(clouds, uv * 2.3 + vec2(0.37, 0.11)).r * 0.3;
			float c = smoothstep(cover, cover + 0.22, n) * smoothstep(0.0, 0.2, h);
			vec3 ccol = cloud_col * mix(0.82, 1.0, smoothstep(cover, cover + 0.4, n));
			ccol += sun_glow * pow(sd, 8.0) * 0.35;
			col = mix(col, ccol, c * 0.9);
		}
		col *= dim;
	}
	if (photo > 0.0) {
		vec2 uv = vec2(atan(d.x, d.z) / TAU, clamp(acos(clamp(h, 0.0, 1.0)) / (PI * 0.5), 0.001, 0.999));
		vec3 p = vec3(0.0);
		if (night < 1.0) {
			if (dusk < 1.0) p = textureLod(day_sky, uv, 0.0).rgb * 1.6;
			if (dusk > 0.0) p = mix(p, textureLod(dusk_sky, vec2((uv.x - atan(sun_dir.x, sun_dir.z) / TAU) * side + 0.613, uv.y), 0.0).rgb * 2.0, dusk); // 0.613: where its sun stands
		}
		if (night > 0.0) p = mix(p, textureLod(night_sky, uv, 0.0).rgb * 0.5, night);
		p = mix(p, haze, pow(1.0 - clamp(h, 0.0, 1.0), 9.0) * 0.6); // far off the land and the sky are one
		col = mix(col, p, photo);
	}
	col = mix(col, gnd_col * dim, (1.0 - smoothstep(-0.35, -0.2, h))); // from the peak the far mountains end below the horizon
	col += sun_glow * (pow(sd, 900.0) * 12.0 + pow(sd, 24.0) * 0.30 + pow(sd, 4.0) * 0.06); // sun disk + soft halo + wide warm glow
	col += vec3(0.85, 0.88, 0.95) * night * photo * smoothstep(0.99972, 0.99982, sd); // the moon
	if (AT_CUBEMAP_PASS) {
		col *= 1.0 + 2.0 * night * photo; // what it sheds on the land: with a true night sky one saw only the beam
		float ridge = 0.03 + 0.16 * textureLod(clouds, vec2(atan(d.x, d.z) / TAU * 3.0, 0.3), 0.0).r; // trees and hills round the road, for paint and glass to mirror
		col = mix(col, gnd_col * dim * 0.22, crisp * smoothstep(-0.22, -0.02, h) * (1.0 - smoothstep(ridge - 0.01, ridge + 0.02, h)));
		col += gleam * smoothstep(0.4, 0.5, h) * (1.0 - smoothstep(0.65, 0.8, h)) * dim;
	}
	COLOR = col;
}
"""

func _build_sky() -> void:
	var sun := DirectionalLight3D.new()
	_sun = sun
	sun.rotation_degrees = Vector3(-32, 40, 0) # a little lower, so the sun glow can show near the horizon
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.95, 0.88)
	sun.light_angular_distance = 1.0 # softer penumbra
	sun.shadow_blur = 1.6
	sun.directional_shadow_max_distance = 110.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS # one alone has texels of 19 cm: the wing's shadow flickered
	sun.directional_shadow_split_1 = 0.15 # the car is in the fine one
	sun.light_cull_mask &= ~2 # layer 2: the inside of the tunnel
	add_child(sun)

	# Static, tileable cloud noise sampled by the sky shader.
	var cn := FastNoiseLite.new()
	cn.seed = 3
	cn.frequency = 0.012
	cn.fractal_octaves = 4
	var cimg := cn.get_seamless_image(256, 256)
	cimg.generate_mipmaps()
	var sky_shader := Shader.new()
	sky_shader.code = SKY_SHADER
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = sky_shader
	sky_mat.set_shader_parameter("clouds", ImageTexture.create_from_image(cimg))
	for s: String in ["day_sky", "dusk_sky", "night_sky"]:
		sky_mat.set_shader_parameter(s, load("res://assets/textures/sky_%s.png" % s.get_slice("_", 0)))

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky_mat
	env.sky.radiance_size = Sky.RADIANCE_SIZE_256 if Gfx.high() else Sky.RADIANCE_SIZE_128 # what the paint mirrors
	sky_mat.set_shader_parameter("crisp", 1.0 if Gfx.high() else 0.0)
	env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL # over several frames: all at once is a jolt twice a second (weather.gd _tell_hour)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 1.22
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.67, 0.74, 0.81)
	env.fog_density = 0.00085
	env.fog_sky_affect = 0.15
	env.fog_aerial_perspective = 0.6 # fog takes the sky colour behind each hill, so distant hills fade into it
	env.glow_enabled = false  # caused a Vulkan GPU fault + halved FPS on the Pixel 7a; taillights use a glow quad instead
	Gfx.grade(env)
	_env = env
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)

func _build_contact_shadow() -> void:
	var size := Vector2(1.1, 2.55) if car.front_rotor else Vector2(2.7, 5.2)
	if not Gfx.high(): # a decal costs a Mali-G52 2.4 of 27 ms; this flat picture lies between the wheels (_process)
		var flat := MeshInstance3D.new()
		flat.mesh = PlaneMesh.new()
		flat.mesh.size = size
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_texture = _shade_tex(size)
		m.albedo_color = Color(0, 0, 0, SHADE)
		flat.material_override = m
		flat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		contact_shadow = flat
		add_child(flat)
		return
	# Projected onto the road as a Decal so it never shows edge-on as a line.
	contact_shadow = Decal.new()
	contact_shadow.texture_albedo = _shade_tex(size)
	contact_shadow.size = Vector3(size.x, 2.0, size.y)
	contact_shadow.modulate = Color(0, 0, 0, SHADE)
	contact_shadow.albedo_mix = 1.0
	contact_shadow.upper_fade = 0.05
	contact_shadow.lower_fade = 0.2
	contact_shadow.cull_mask &= ~Cockpit.LAYER
	add_child(contact_shadow)

# ---------------- Tyre marks + smoke/dust ----------------
# Marks are a continuous ribbon per rear tyre: every instance is a quad stretched exactly from the previous
# contact sample to the current one, so consecutive quads share ends (one MultiMesh, one draw call).
func _build_fx() -> void:
	var quad := PlaneMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var sm := StandardMaterial3D.new()
	sm.vertex_color_use_as_albedo = true
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = sm
	skid_mm = MultiMesh.new()
	skid_mm.transform_format = MultiMesh.TRANSFORM_3D
	skid_mm.use_colors = true
	skid_mm.mesh = quad
	skid_mm.instance_count = SKID_MAX
	skid_mm.visible_instance_count = 0
	var si := MultiMeshInstance3D.new()
	si.multimesh = skid_mm
	si.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	si.custom_aabb = AABB(Vector3(-1600, -100, -27500), Vector3(3200, 1200, 29100)) # skip AABB rebuilds as marks are added
	add_child(si)

	for i in 2:
		var p := _puffs(36, 0.9, 1.3, 3.0, 0.13) # faint, short-lived light-grey drift smoke
		p.color = Color(0.9, 0.9, 0.92)
		smoke.append(p)
	dust = _puffs(28, 1.2, 1.2, 3.0, 0.25)
	# Guardrail hit: a one-shot dust puff, plus sparks while scraping.
	impact_dust = _puffs(10, 0.8, 1.0, 3.0, 0.3)
	impact_dust.one_shot = true
	impact_dust.explosiveness = 1.0
	impact_dust.initial_velocity_min = 1.5
	impact_dust.initial_velocity_max = 3.5
	impact_dust.spread = 80.0
	sparks = _spark_emitter(26)
	spark_burst = _spark_emitter(22)
	spark_burst.one_shot = true
	spark_burst.explosiveness = 1.0
	car.feel.joint.connect(func(hard: float): sfx.one("land", -27.0 + 7.0 * hard, 1.5, 0.3))
	car.rail_hit.connect(func(pos: Vector3, power: float):
		if power > 3.0:
			sfx.rail_hit(power)
			car.feel.hit(power)
			if story:
				story.hit(power * 3.0)
			impact_dust.global_position = pos
			impact_dust.restart()
			spark_burst.global_position = pos
			spark_burst.restart())

func _puffs(amount: int, life: float, size: float, grow_to: float, alpha: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.disable_receive_shadows = true # smoke/dust/sparks: no shadow in either direction
	m.albedo_texture = _soft_tex(1.8)
	# Fade out near the lens so a puff can never blot out the screen or the stopped car.
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 2.0
	m.distance_fade_max_distance = 5.0
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # no shadow smudges from smoke quads
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.4
	p.direction = Vector3.UP
	p.spread = 40.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.2
	p.gravity = Vector3(0, 0.25, 0)
	p.damping_min = 0.5
	p.damping_max = 1.0
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.2
	var grow := Curve.new()
	grow.max_value = grow_to
	grow.add_point(Vector2(0, 1.0))
	grow.add_point(Vector2(1, grow_to))
	p.scale_amount_curve = grow
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, alpha))
	ramp.set_color(1, Color(1, 1, 1, 0.0))
	p.color_ramp = ramp
	add_child(p)
	return p

func _spark_emitter(amount: int) -> CPUParticles3D:
	var p := _puffs(amount, 0.4, 0.04, 1.0, 1.0)
	p.color = Color(1.0, 0.75, 0.3)
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 8.0
	p.spread = 70.0
	p.gravity = Vector3(0, -9.0, 0)
	p.damping_min = 0.0
	p.damping_max = 0.0
	p.emission_sphere_radius = 0.05
	var m := p.mesh.material as StandardMaterial3D
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = null
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_DISABLED
	return p

func _update_fx(delta: float) -> void:
	var b := car.global_transform.basis
	var v := car.linear_velocity
	var spd := v.length()
	var lat := absf(v.dot(b.x))   # sideways slide speed
	var fwd_v := v.dot(b.z)
	var hard_brake: bool = car.is_braking() and spd > 9.0
	var drift := lat > 3.0 and spd > 8.0
	var dirt_n := 0
	for i in car.rear_wheels.size():
		var w: VehicleWheel3D = car.rear_wheels[i]
		var cp := w.get_contact_point()
		var on_dirt := w.is_in_contact() and _on_dirt(w)
		dirt_n += int(on_dirt)
		var sand: bool = on_dirt and desert != null and desert.tracks == null # soft: every tyre leaves its track
		var marking := w.is_in_contact() and (sand or not on_dirt and (drift or hard_brake))
		# Smoke only for a real slide (or a locked wheel at speed) -- not for launches or ordinary braking.
		var slide: bool = lat > 4.5 and spd > 10.0
		var locked: bool = hard_brake and spd > 18.0 and w.get_skidinfo() < 0.45
		smoke[i].emitting = marking and not sand and (slide or locked)
		if not marking:
			_skid_last[i] = Vector3.INF
			continue
		smoke[i].global_position = cp + Vector3.UP * 0.25
		if _skid_last[i] == Vector3.INF:
			_skid_last[i] = cp
			continue
		var d := cp - _skid_last[i]
		if d.length() < (0.7 if sand else 0.35):
			continue
		var n := w.get_contact_normal()
		var z := d.normalized()
		var x := n.cross(z).normalized()
		var mid := (cp + _skid_last[i]) * 0.5 + n * (0.05 if sand else 0.02) # the drawn sand is a little off the solid one
		var xf := Transform3D(Basis(x * (0.34 if sand else 0.24), n, z * (d.length() + (0.0 if sand else 0.03))), mid)
		skid_mm.set_instance_transform(skid_n % SKID_MAX, xf)
		skid_mm.set_instance_color(skid_n % SKID_MAX, Color(0.05, 0.01, 0.0, clampf(0.2 + lat / 30.0, 0.0, 0.4)) if sand else Color(0.08, 0.08, 0.08, clampf(0.12 + lat / 30.0, 0.15, 0.4)))
		skid_n += 1
		skid_mm.visible_instance_count = mini(skid_n, SKID_MAX)
		_skid_last[i] = cp
	var screech := 0.0
	for w in car.rear_wheels:
		if w.is_in_contact() and not _on_dirt(w):
			screech = maxf(screech, maxf(clampf((lat - 3.0) / 9.0, 0.0, 1.0), 0.8 if hard_brake and spd > 18.0 and w.get_skidinfo() < 0.45 else 0.0))
	if sfx.spec.has("bands"): # MUSCLE GT keeps its sound
		screech = maxf(screech, 0.35 * car.feel.strain)
	sfx.cabin = cockpit.closed() if CAM_MODES[cam_mode] == "INSIDE" else 0.0
	sfx.update(delta, _rpm, _gear_n(absf(fwd_v) * 3.6), screech, dirt_n > 0)
	dust.emitting = dirt_n > 0 and spd > 4.0
	if dust.emitting:
		dust.global_position = car.global_transform * Vector3(0, 0.2, -1.9)
	sparks.emitting = car.rail_contact and spd > 6.0
	if sparks.emitting:
		sparks.global_position = car.rail_pos

func _on_dirt(w: VehicleWheel3D) -> bool:
	if own or _place(w.get_contact_point()) or open_world and borders.on(w.get_contact_point()) >= 0: # city, highway, mountain road and the other regions: by what the wheel stands on
		return car._surface(w.get_contact_body()) < 1.0
	return absf(_radial_off(w.get_contact_point())) > SH_IN

# ---------------- Car placement ----------------
func _place_car_at_road_start() -> void:
	if roam and city:
		var at: Array = city.start()
		_set_car(at[0], at[1], 0.0)
	elif north:
		_put_car(north.start()[0], north.start()[1], 0.0, 0.0)
	elif own is Islamabad:
		var at: Array = own.start()
		_set_car(at[0], at[1], 0.0, at[2])
	else:
		_put_car(0, -ROAD_HALF * 0.5, 0.0, 0.0)

# Free drive: over a border into the next region (regions.gd says when). The car, the camera and the sound notice nothing.
func _enter(to: String) -> void:
	for v: String in Regions.PER_MAP:
		set(v, regions.built[to][v])
	map_name = to
	_hint = 0
	car.guard = own.guard if own else _guard_at
	_dust_colours()
	weather.enter(regions.built[to].nodes)
	if city and menu and race == null:
		var valley := get_node_or_null("ValleyTraffic")
		if Gfx.crowd() != (valley._share if valley else 0.0): # chosen since home was built
			_traffic(Gfx.traffic() > 0)
	var cfg := ConfigFile.new() # the next start of the game is here
	cfg.set_value("map", "name", to)
	cfg.save(MAP_FILE)

func _dust_colours() -> void:
	dust.visible = desert == null or desert.tracks == null # the desert has dust of its own on GFX HIGH
	dust.color = Desert.DUST[0] if desert else Color(0.58, 0.47, 0.33)
	impact_dust.color = Desert.DUST[1] if desert else Color(0.72, 0.68, 0.6)

# ---------------- UI ----------------
func _mk_btn(text: String, accent: Color, pos: Vector2, size_frac: Vector2, font_frac: float = 0.055) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(_ui_size.x * size_frac.x, _ui_size.y * size_frac.y)
	b.position = Vector2(_ui_size.x * pos.x, _ui_size.y * pos.y)
	b.size = b.custom_minimum_size
	var k := _ui_size.y / 390.0
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		var down: bool = state == "pressed" or state == "hover_pressed"
		# Dark backing keeps labels readable against bright sky and dark road alike; a held button fills with its colour.
		var sb := Look.box(Color(accent, 0.9) if down else Color(0.04, 0.05, 0.07, 0.6), Color.WHITE if down else Color(accent, 0.55), k, 4.0, false)
		sb.set_corner_radius_all(roundi(8 * k))
		sb.set_border_width_all(roundi((2.5 if down else 1.2) * k))
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_font_override("font", Look.font())
	b.add_theme_font_size_override("font_size", int(_ui_size.y * font_frac))
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		b.add_theme_color_override(c, Look.TEXT)
	for c in ["font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, Look.INK)
	b.focus_mode = Control.FOCUS_NONE
	return b

func _build_touch_ui() -> void:
	_ui_size = Vector2(DisplayServer.window_get_size())
	var ui := CanvasLayer.new(); add_child(ui)
	_hud = ui
	# Faint streaks at the screen edge that grow with speed (drawn first, so behind every button).
	speed_fx = ColorRect.new()
	speed_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	speed_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SPEED_LINES
	var smat := ShaderMaterial.new(); smat.shader = sh
	speed_fx.material = smat
	speed_fx.visible = false
	ui.add_child(speed_fx)
	fps_label = Label.new()
	fps_label.position = Vector2(_ui_size.x * 0.02, _ui_size.y * 0.03)
	fps_label.add_theme_font_size_override("font_size", int(_ui_size.y * 0.04))
	fps_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4))
	fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
	fps_label.add_theme_constant_override("outline_size", 6)
	ui.add_child(fps_label)
	var white := Color(0.4, 0.8, 1.0)
	var holds := [
		["\u25C0", "steer", 1.0, white, Vector2(0.025, 0.66), Vector2(0.11, 0.26), 0.09, "push", "steer_left"],
		["\u25B6", "steer", -1.0, white, Vector2(0.155, 0.66), Vector2(0.11, 0.26), 0.09, "push", "steer_right"],
		["GAS", "throttle", 1.0, Color(0.3, 0.9, 0.4), Vector2(0.853, 0.47), Vector2(0.095, 0.47), 0.055, "gas", ""],
		["BRK", "brake", 1.0, Color(1.0, 0.3, 0.25), Vector2(0.728, 0.61), Vector2(0.116, 0.33), 0.055, "brake", ""],
		["REV", "throttle", -1.0, Color(1.0, 0.75, 0.15), Vector2(0.638, 0.76), Vector2(0.08, 0.18), 0.055, "lever", ""],
	]
	# The pedals stay 5 % off the edge: a palm on the edge makes Android cancel the thumb, and GAS lets go.
	for d in holds:
		var b := _mk_btn(d[0], d[3], d[4], d[5], d[6])
		Hud.dress(b, d[7], d[8], "knob" if d[7] == "lever" else "plate" if d[7] in ["gas", "brake"] else "", d[3])
		b.button_down.connect(func(): car.set(d[1] + "_override", d[2]))
		b.button_up.connect(func(): car.set(d[1] + "_override", 0.0))
		b.process_mode = Node.PROCESS_MODE_ALWAYS # let go on the pause screen: a button that misses it ignores the next press
		b.visibility_changed.connect(b.notification.bind(Control.NOTIFICATION_FOCUS_EXIT)) # hidden while held it stays half pressed, and ignores the next press too
		if d[1] == "steer":
			b.add_to_group(&"steer_button") # settings.gd hides and shows them
			b.visible = not Settings.tilt()
		if d[0] != "REV":
			_plain_btns.append(b)
		ui.add_child(b)
	_build_sim(ui)

	# CAM cycles chase -> high chase -> hood -> inside.
	var camb := _mk_btn("CHASE", Color(0.35, 0.65, 1.0), Vector2(0.867, 0.03), Vector2(0.08, 0.14), 0.045)
	Hud.dress(camb, "push", "camera", "under", Color(0.35, 0.65, 1.0))
	camb.pressed.connect(func():
		cam_mode = (cam_mode + 1) % CAM_MODES.size()
		if CAM_MODES[cam_mode] == "INSIDE" and not Cockpit.has(car.spec):
			cam_mode = 0
		_turn = Vector2.ZERO
		_show_inside(CAM_MODES[cam_mode] == "INSIDE")
		camb.text = "RIDER" if car.front_rotor and CAM_MODES[cam_mode] == "INSIDE" else CAM_MODES[cam_mode])
	ui.add_child(camb)
	var pb := _mk_btn("II", Color(1.0, 1.0, 1.0), Vector2(0.775, 0.03), Vector2(0.08, 0.14), 0.05)
	Hud.dress(pb, "push", "pause", "", Color.WHITE)
	pb.pressed.connect(_set_paused.bind(true))
	ui.add_child(pb)
	_build_pause_ui()

	# The car's own switches, between the map and the arrows.
	var small := 0.031 * minf(_ui_size.x / _ui_size.y / 2.1, 1.0) # the words fit on a tablet too
	_engine_btn = _mk_btn("", Color(1.0, 0.3, 0.25), Vector2(0.025, 0.425), Vector2(0.075, 0.135), small)
	Hud.dress(_engine_btn, "push", "", "all", Color(1.0, 0.3, 0.25))
	_engine_btn.pressed.connect(_by_hand.bind("engine", _switch_engine))
	_cruise_btn = _mk_btn("", Color(0.3, 0.9, 0.4), Vector2(0.115, 0.425), Vector2(0.075, 0.135), small)
	Hud.dress(_cruise_btn, "push", "cruise", "under", Color(0.3, 0.9, 0.4))
	_cruise_btn.pressed.connect(func(): # its keys are on the wheel, under the thumb
		var v := car.linear_velocity.dot(car.global_basis.z)
		car.cruise = v if car.cruise == 0.0 and v > car.CRUISE_MIN and car.engine_on else 0.0)
	for by: int in [10, -10]: # beside the arrows, while it is on
		_faster_btns[by] = _mk_btn("%+d" % by, Color(0.3, 0.9, 0.4), Vector2(0.285, 0.66 if by > 0 else 0.80), Vector2(0.07, 0.12), 0.045)
		Hud.dress(_faster_btns[by], "paddle", "", "all", Color(0.3, 0.9, 0.4))
		_faster_btns[by].pressed.connect(func(): car.cruise = clampf(car.cruise + by / 3.6, car.CRUISE_MIN, car.spec.top_kmh / 3.6) if car.cruise > 0.0 else 0.0)
		ui.add_child(_faster_btns[by])
	_window_btn = _mk_btn("", Color(0.35, 0.65, 1.0), Vector2(0.205, 0.425), Vector2(0.075, 0.135), small)
	Hud.dress(_window_btn, "push", "window", "under", Color(0.35, 0.65, 1.0))
	_window_btn.pressed.connect(_by_hand.bind("window", func(): cockpit.windows_down = not cockpit.windows_down))
	_wiper_btn = _mk_btn("", Color(0.35, 0.65, 1.0), Vector2(0.205, 0.425), Vector2(0.075, 0.135), small)
	Hud.dress(_wiper_btn, "push", "wiper", "under", Color(0.35, 0.65, 1.0))
	_wiper_btn.pressed.connect(_by_hand.bind("wiper", func(): cockpit.wiping = not cockpit.wiping))
	_more_btn = _mk_btn("", Color.WHITE, Vector2(0.025, 0.425), Vector2(0.075, 0.135), small)
	Hud.dress(_more_btn, "push", "more", "", Color.WHITE)
	_more_btn.text = "SWITCHES"
	_more_btn.toggled.connect(func(_on: bool): _row_used = Time.get_ticks_msec())
	_horn_btn = _mk_btn("HORN", Color(1.0, 0.8, 0.25), Vector2(0.866, 0.32), Vector2(0.082, 0.14), small)
	Hud.dress(_horn_btn, "push", "horn", "", Color(1.0, 0.8, 0.25))
	_horn_btn.button_down.connect(func(): _horn_down = true)
	_horn_btn.button_up.connect(func(): _horn_down = false)
	_horn_btn.process_mode = Node.PROCESS_MODE_ALWAYS # as GAS, see above
	_horn_btn.visibility_changed.connect(_horn_btn.notification.bind(Control.NOTIFICATION_FOCUS_EXIT))
	ui.add_child(_horn_btn)
	_horn_snd = AudioStreamPlayer.new()
	_horn_snd.bus = &"WORLD"
	_horn_snd.volume_db = -8.0
	_horn_snd.stream = Traffic._horn(Traffic.HORNS["small" if car.front_rotor else "car"])
	add_child(_horn_snd)
	_lights_btn = _mk_btn("", Color(0.95, 0.95, 0.8), Vector2(0.205, 0.425), Vector2(0.075, 0.135), small)
	Hud.dress(_lights_btn, "push", "lights", "under", Color(0.3, 0.95, 0.4)) # green, as on a dashboard
	_lights_btn.pressed.connect(_by_hand.bind("lights", func(): weather.switch_lights()))
	_traction_btn = _mk_btn("", Color(0.35, 0.65, 1.0), Vector2(0.205, 0.425), Vector2(0.075, 0.135), small)
	Hud.dress(_traction_btn, "push", "traction", "under", Color(1.0, 0.7, 0.15))
	_traction_btn.pressed.connect(_by_hand.bind("traction", func(): Settings.set_traction(not Settings.traction())))
	for way: int in [1, -1]:
		_signal_btns[way] = _mk_btn("\u25C1" if way == 1 else "\u25B7", Color(1.0, 0.62, 0.1), Vector2(0.79 if way == 1 else 0.882, 0.185), Vector2(0.05, 0.12), 0.05) # out of the thumbs' way: over the brake they were hit by mistake
		Hud.dress(_signal_btns[way], "push", "left" if way == 1 else "right", "", Color(0.2, 0.95, 0.35))
		_signal_btns[way].pressed.connect(_by_hand.bind("signal", func(): car.lamps.press(way)))
	_switches = [_engine_btn, _lights_btn, _wiper_btn, _window_btn, _traction_btn, _cruise_btn, _sim_btn]
	for b: Button in _switches:
		b.pressed.connect(func(): _row_used = Time.get_ticks_msec())
	for b: Button in [_more_btn, _engine_btn, _cruise_btn, _window_btn, _wiper_btn, _lights_btn, _traction_btn, _signal_btns[1], _signal_btns[-1]]:
		b.toggle_mode = true # lit while on, see _show_switches
		ui.add_child(b)

	# Compact digital speedo + gear, top-centre on a dark rounded panel.
	var panel := PanelContainer.new()
	_speed_panel = panel
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.04, 0.05, 0.07, 0.65)
	psb.set_corner_radius_all(int(_ui_size.y * 0.03))
	psb.set_border_width_all(2)
	psb.border_color = Color(1, 1, 1, 0.25)
	psb.content_margin_left = _ui_size.y * 0.03; psb.content_margin_right = _ui_size.y * 0.03
	psb.content_margin_top = _ui_size.y * 0.005; psb.content_margin_bottom = _ui_size.y * 0.005
	panel.add_theme_stylebox_override("panel", psb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(_ui_size.y * 0.035))
	speed_label = _hud_label(0.075, HORIZONTAL_ALIGNMENT_RIGHT)
	speed_label.custom_minimum_size.x = _ui_size.y * 0.33
	gear_label = _hud_label(0.075, HORIZONTAL_ALIGNMENT_CENTER)
	gear_label.custom_minimum_size.x = _ui_size.y * 0.09
	gear_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.25))
	row.add_child(speed_label)
	row.add_child(gear_label)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", int(_ui_size.y * 0.008))
	col.add_child(row)
	rpm_bar = Control.new()
	rpm_bar.custom_minimum_size = Vector2(0, _ui_size.y * 0.02)
	rpm_bar.draw.connect(_draw_rpm)
	col.add_child(rpm_bar)
	panel.add_child(col)
	ui.add_child(panel)

	# Minimap under the FPS counter: the lap ring, corner zones (yellow) and the car.
	map_ctl = Control.new()
	map_ctl.position = Vector2(_ui_size.x * 0.02, _ui_size.y * 0.15)
	map_ctl.custom_minimum_size = Vector2.ONE * _ui_size.y * 0.27
	map_ctl.size = map_ctl.custom_minimum_size
	map_ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_ctl.draw.connect(_draw_map)
	ui.add_child(map_ctl)
	if open_world:
		world_map = WorldMap.new()
		add_child(world_map)
		world_map.setup(self)
		var mb := Button.new()
		mb.flat = true
		mb.focus_mode = Control.FOCUS_NONE
		mb.position = map_ctl.position
		mb.size = map_ctl.size
		mb.pressed.connect(world_map.open)
		ui.add_child(mb)
	panel.position = Vector2(_ui_size.x * 0.5 - _ui_size.y * 0.3, _ui_size.y * 0.03)

	lap_label = _hud_label(0.05, HORIZONTAL_ALIGNMENT_CENTER)
	lap_label.add_theme_color_override("font_color", Color(1, 1, 1))
	lap_label.size = Vector2(_ui_size.y * 1.4, _ui_size.y * 0.07)
	lap_label.position = Vector2(_ui_size.x * 0.5 - _ui_size.y * 0.7, _ui_size.y * 0.205)
	lap_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(lap_label)
	_off_label = _hud_label(0.08, HORIZONTAL_ALIGNMENT_CENTER)
	_off_label.add_theme_color_override("font_color", Color(1, 0.25, 0.2))
	_off_label.size = Vector2(_ui_size.x, _ui_size.y * 0.1)
	_off_label.position = Vector2(0, _ui_size.y * 0.3)
	_off_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_off_label.visible = false
	ui.add_child(_off_label)
	_close_label = _hud_label(0.045, HORIZONTAL_ALIGNMENT_RIGHT)
	_close_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25))
	_close_label.size = Vector2(_ui_size.x * 0.3, _ui_size.y * 0.07)
	_close_label.position = Vector2(_ui_size.x * 0.48, _ui_size.y * 0.25) # up to the indicators
	_close_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_close_label.modulate.a = 0.0
	ui.add_child(_close_label)
	var cf := ConfigFile.new()
	if cf.load(BEST_FILE) == OK:
		_best_lap = cf.get_value("lap", "best", -1.0)
	_lap_prev = 0.0 # lap fraction, not an angle

# SIMULATOR, a switch on LONG DRIVE only: the finger turns a wheel and presses pedals, and the gears count.
func _build_sim(ui: CanvasLayer) -> void:
	var wide := minf(0.42 * _ui_size.y, 0.26 * _ui_size.x)
	for d: Array in [ # the pedals lie where GAS and BRK are
		["", "steer", Vector2(maxf(0.145 * _ui_size.x - wide * 0.5, 0.008 * _ui_size.x), 0.985 * _ui_size.y - wide), Vector2.ONE * wide],
		["gas", "throttle", Vector2(0.853, 0.47) * _ui_size, Vector2(0.095, 0.47) * _ui_size],
		["brake", "brake", Vector2(0.728, 0.61) * _ui_size, Vector2(0.116, 0.33) * _ui_size],
	]:
		var pad := SimPad.new()
		pad.part = d[0]
		pad.wheel = d[1] == "steer"
		pad.position = d[2]
		pad.size = d[3]
		pad.visible = false
		pad.moved.connect(func(v: float): car.set(d[1] + "_override", v))
		_sim_pads.append(pad)
		ui.add_child(pad)
	var small := 0.031 * minf(_ui_size.x / _ui_size.y / 2.1, 1.0)
	_sim_btn = _mk_btn("", Color(1.0, 0.8, 0.25), Vector2(0.295, 0.425), Vector2(0.075, 0.135), small)
	Hud.dress(_sim_btn, "push", "wheel", "under", Color(1.0, 0.8, 0.25))
	_sim_btn.toggle_mode = true
	_sim_btn.pressed.connect(func(): Settings.set_sim(not Settings.sim()))
	ui.add_child(_sim_btn)
	for d: Array in [["", 0.60, small], ["+", 0.335, 0.06], ["\u2212", 0.465, 0.06]]:
		var b := _mk_btn(d[0], Color(1.0, 0.8, 0.25), Vector2(0.638, d[1]), Vector2(0.08, 0.15 if d[0] == "" else 0.12), d[2])
		Hud.dress(b, "lever" if d[0] == "" else "paddle", "", "knob" if d[0] == "" else "all", Color(1.0, 0.8, 0.25))
		b.visible = false
		b.pressed.connect(func():
			if d[0] == "":
				Settings.set_manual(not Settings.manual())
			elif car.box:
				car.box.shift(1 if d[0] == "+" else -1))
		_gear_btns.append(b)
		ui.add_child(b)

func _show_sim() -> void:
	var can: bool = Islamabad.long and car.front_rotor == null
	var on := can and Settings.sim()
	if on != (car.box != null):
		car.box = Gearbox.new(car.spec.top_kmh, car.linear_velocity.dot(car.global_basis.z)) if on else null
	if on:
		car.box.manual = Settings.manual()
	_sim_btn.visible = can
	_sim_btn.text = "SIMULATOR\n" + ("ON" if on else "OFF")
	_sim_btn.set_pressed_no_signal(on)
	for k in _plain_btns.size(): # the first two are the arrows
		_plain_btns[k].visible = not on and (k > 1 or not Settings.tilt())
	for k in _sim_pads.size():
		_sim_pads[k].visible = on and (k > 0 or not Settings.tilt())
	_sim_pads[0].modulate.a = 0.3 if CAM_MODES[cam_mode] == "INSIDE" else 1.0 # the lever and the switches are behind it, and the real wheel turns
	_gear_btns[0].text = "GEARS\n" + ("MANUAL" if Settings.manual() else "AUTO")
	for k in _gear_btns.size():
		_gear_btns[k].visible = on and (k == 0 or Settings.manual())

const SPEED_LINES := """
shader_type canvas_item;
uniform float intensity = 0.0;
float h(float n) { return fract(sin(n * 127.1) * 43758.5); }
void fragment() {
	vec2 q = UV - 0.5;
	vec2 p = q * vec2(2.2, 1.0) * 2.0;
	float a = atan(p.y, p.x) * 90.0 / 6.2832;
	float rnd = h(floor(a));
	float line = 1.0 - smoothstep(0.03, 0.08, abs(fract(a) - 0.5)); // hairline
	float flow = step(0.55, fract(rnd * 7.0 + length(p) * 0.8 - TIME * (1.5 + rnd)));
	float band = max(smoothstep(0.40, 0.49, abs(q.x)), smoothstep(0.38, 0.49, abs(q.y))); // outer edge only
	COLOR = vec4(1.0, 1.0, 1.0, line * flow * band * step(0.4, rnd) * intensity * 0.35);
}
"""

func _by_hand(what: String, act: Callable) -> void: # seen from INSIDE, the driver's hand does it
	if CAM_MODES[cam_mode] == "INSIDE" and not car.front_rotor:
		cockpit.press(what, act)
	else:
		act.call()

func _switch_engine() -> void:
	if _starting and _starting.is_running():
		return
	if car.engine_on:
		car.engine_on = false
		return
	sfx.one("starter", -9.0)
	_starting = create_tween()
	_starting.tween_callback(func():
		car.engine_on = true
		_rpm = 0.6).set_delay(sfx.STARTER) # it catches with a flare of revs

func _show_switches() -> void:
	var cranking := _starting != null and _starting.is_running()
	_engine_btn.text = "ENGINE\n" + ("..." if cranking else "STOP" if car.engine_on else "START")
	_engine_btn.set_pressed_no_signal(not car.engine_on)
	_engine_btn.visible = race == null or roam # not in a race, where a slip of the thumb would cost it
	_cruise_btn.text = "CRUISE\n" + (str(roundi(car.cruise * 3.6)) if car.cruise > 0.0 else "OFF")
	_cruise_btn.set_pressed_no_signal(car.cruise > 0.0)
	for b: Button in _faster_btns.values():
		b.visible = car.cruise > 0.0
	_show_sim()
	for b: Button in [_cruise_btn, _lights_btn, _traction_btn]:
		b.visible = true
	_traction_btn.text = "TRACTION\n" + ("ON" if Settings.traction() else "OFF")
	_traction_btn.set_pressed_no_signal(Settings.traction())
	_lights_btn.text = "LIGHTS\n" + ("ON" if weather.lights_on() else "OFF")
	_lights_btn.set_pressed_no_signal(weather.lights_on())
	for way: int in _signal_btns:
		_signal_btns[way].set_pressed_no_signal(car.lamps.lit and car.lamps.side == way)
	if _ticked != car.lamps.lit:
		_ticked = car.lamps.lit
		sfx.one("click", -16.0, 1.5 if _ticked else 1.2)
	_window_btn.visible = CAM_MODES[cam_mode] == "INSIDE" and not cockpit.told.open
	if _window_btn.visible:
		_window_btn.text = "WINDOW\n" + ("UP" if cockpit.windows_down else "DOWN") # what a press does
		_window_btn.set_pressed_no_signal(cockpit.windows_down)
	_wiper_btn.visible = _window_btn.visible
	if _wiper_btn.visible:
		_wiper_btn.text = "WIPER\n" + ("ON" if cockpit.wiping else "OFF")
		_wiper_btn.set_pressed_no_signal(cockpit.wiping)
	if _more_btn.button_pressed and Time.get_ticks_msec() - _row_used > ROW_OPEN:
		_more_btn.button_pressed = false
	var x := 0.104
	for b in _switches: # those this car and mode have, side by side; START also while the row is shut
		b.visible = b.visible and (_more_btn.button_pressed or b == _engine_btn and not car.engine_on)
		if b.visible:
			b.position.x = x * _ui_size.x
			x += 0.077

func _show_inside(on: bool) -> void:
	if on and cockpit == null:
		cockpit = preload("res://scripts/bike_cockpit.gd").new() if car.front_rotor else Cockpit.new()
		car.body.add_child(cockpit)
		cockpit.setup(car)
	elif cockpit:
		cockpit.show_inside(on)
	_speed_panel.visible = not on # the dashboard has its own, and the view ahead is free
	if car.front_rotor:
		# Keep touch controls usable while clearing the view of the grips.
		for b in _hud.get_children():
			if b is Button and (b.is_in_group("steer_button") or b in [_more_btn, _horn_btn, _cruise_btn, _engine_btn, _lights_btn, _traction_btn] or b in _signal_btns.values() + _faster_btns.values()):
				b.modulate.a = 0.42 if on else 1.0
	cam.near = 0.04 if on else 0.1
	_look_finger = -1

# Built and drawn once as a drive begins: the first press of the CAM button held the game for 0.2 s, and for 1.2 s on a new phone (Pixel 7a).
func ready_inside() -> void:
	if cockpit or not Cockpit.has(car.spec):
		return
	_show_inside(true)
	_show_inside(false)
	cockpit.visible = true # behind the car's own body
	for i in 2:
		await get_tree().process_frame
	cockpit.visible = CAM_MODES[cam_mode] == "INSIDE"

func _draw_rpm() -> void:
	var sz := rpm_bar.size
	rpm_bar.draw_rect(Rect2(Vector2.ZERO, sz), Color(0, 0, 0, 0.5))
	rpm_bar.draw_rect(Rect2(sz.x * 0.88, 0, sz.x * 0.12, sz.y), Color(1.0, 0.15, 0.1, 0.35)) # redline zone
	var col := Color(0.3, 0.9, 0.4).lerp(Color(1.0, 0.85, 0.2), smoothstep(0.5, 0.85, _rpm))
	if _rpm > 0.88:
		col = Color(1.0, 0.2, 0.12).lerp(Color(1.0, 0.62, 0.1), 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)) if _rpm > 0.94 else Color(1.0, 0.2, 0.15) # shift light: slow red/amber pulse
	rpm_bar.draw_rect(Rect2(0, 0, sz.x * clampf(_rpm, 0.0, 1.0), sz.y), col)
	rpm_bar.draw_rect(Rect2(sz.x * 0.88 - 1.0, 0, 2.0, sz.y), Color(1.0, 0.3, 0.2))

# The pieces of a road, `step` points long, that lie within `far` m of `me`: from and to by turns.
static func _near_lines(l: PackedVector2Array, last: int, step: int, me: Vector2, far: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var a := l[0]
	var a_near := a.distance_to(me) < far
	for i in range(step, last + step, step):
		var b := l[mini(i, last) % l.size()]
		var b_near := b.distance_to(me) < far
		if a_near and b_near:
			out.append(a)
			out.append(b)
		a = b
		a_near = b_near
	return out

func _roads_near(me: Vector2, far: float) -> Array[PackedVector2Array]: # the road of the drive, the others: pairs of points
	var roads := PackedVector2Array()
	for l: PackedVector2Array in (borders.map_lines if borders else []) + (city.map_lines + mountain.map_lines if city else desert.town.map_lines if desert else own.map_lines if own is Islamabad else []):
		roads.append_array(_near_lines(l, l.size() - 1, 2, me, far))
	return [_near_lines(_trk, _trk.size(), 3, me, far), roads]

func _draw_map() -> void:
	var sz := map_ctl.size.x
	var c := Vector2(sz, sz) * 0.5
	if race and not roam:
		race.draw_map(map_ctl)
		return
	if open_world: # north-up radar: the road within 500 m of the car
		var kk := (sz * 0.5 - 8.0) / 500.0
		var me := Vector2(car.global_position.x, car.global_position.z)
		map_ctl.draw_circle(c, sz * 0.5, Color(0.04, 0.05, 0.07, 0.55))
		var far := (sz * 0.5 - 4.0) / kk
		map_ctl.draw_set_transform(c - me * kk, 0.0, Vector2.ONE * kk) # the roads in metres
		var near := _roads_near(me, far)
		var ring := near[0]
		var roads := near[1]
		if ring:
			map_ctl.draw_multiline(ring, Color(0.8, 0.84, 0.92, 0.85), 4.0 / kk)
		if roads:
			map_ctl.draw_multiline(roads, Color(1.0, 0.86, 0.6, 0.85), 4.0 / kk)
		map_ctl.draw_set_transform(Vector2.ZERO)
		var gv := (_trk[_target()] - me) * kk
		if gv.length() > sz * 0.5 - 8.0:
			gv = gv.normalized() * (sz * 0.5 - 8.0)
		if not roam:
			map_ctl.draw_circle(c + gv, 6.0, Color(1.0, 0.85, 0.1))
		for d: Array in world_map.dots(): # further away: on the rim
			var at: Vector2 = c + ((d[0] - me) * kk).limit_length(sz * 0.5 - 8.0)
			map_ctl.draw_circle(at, 8.0, Color.BLACK)
			map_ctl.draw_circle(at, 6.0, d[1])
		var fo := Vector2(car.global_transform.basis.z.x, car.global_transform.basis.z.z).normalized()
		var sd := Vector2(-fo.y, fo.x)
		map_ctl.draw_colored_polygon(PackedVector2Array([c + fo * 13.0, c - fo * 8.0 + sd * 8.0, c - fo * 4.0, c - fo * 8.0 - sd * 8.0]), Color(0.2, 1.0, 1.0))
		return
	var k := (sz * 0.5 - 8.0) / 450.0
	var mid := Vector2(35.0, -165.0) # circuit bounding-box centre
	map_ctl.draw_circle(c, sz * 0.5, Color(0.04, 0.05, 0.07, 0.55))
	var line := PackedVector2Array()
	for q in _trk:
		line.append(c + (q - mid) * k)
	line.append(line[0])
	map_ctl.draw_polyline(line, Color(0.8, 0.84, 0.92, 0.85), 4.0)
	var p := c + (Vector2(car.global_position.x, car.global_position.z) - mid) * k
	var f := Vector2(car.global_transform.basis.z.x, car.global_transform.basis.z.z).normalized()
	var side := Vector2(-f.y, f.x)
	var sf := line[0]
	map_ctl.draw_line(sf - Vector2(0, 9), sf + Vector2(0, 9), Color.WHITE, 4.0)
	var tri := PackedVector2Array([p + f * 13.0, p - f * 8.0 + side * 8.0, p - f * 4.0, p - f * 8.0 - side * 8.0])
	map_ctl.draw_colored_polygon(tri, Color(0.2, 1.0, 1.0)) # bright cyan arrow, points where the car heads
	map_ctl.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[3], tri[0]]), Color.WHITE, 2.0)

# ---------------- Start/Finish line ----------------
# Checkpoints are implicit: _lap_advance integrates forward progress around the ring, so a lap only counts after
# the car has passed every angle in order (reversing or cutting back over the line never scores).
# ---------------- Pause / restart / mute ----------------
func set_traffic(level: int) -> void: # at once, or in _enter() when the player comes home from a place without traffic
	Gfx.set_traffic(level)
	if city or own is Islamabad:
		_traffic(level > 0)

func _traffic(on: bool) -> void: # on the valley road and in the city, or from Islamabad to the north; only in drives started from the menu
	for old: Node in [get_node_or_null("ValleyTraffic"), get_node_or_null("WayTraffic"), city.get_node_or_null("Traffic") if city else null]:
		if old:
			old.free()
	if on and own is Islamabad:
		var way := WayTraffic.new()
		way.name = "WayTraffic"
		add_child(way)
	elif on:
		var valley := Traffic.new()
		valley.name = "ValleyTraffic"
		add_child(valley)
		city.traffic()

func _build_pause_ui() -> void:
	_pause_ui = CanvasLayer.new()
	_pause_ui.layer = 10
	_pause_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	_pause_ui.visible = false
	add_child(_pause_ui)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.025, 0.035, 0.45)
	_pause_ui.add_child(dim)
	_pause_ui.add_child(Look.shade(Vector2(0, 0.5), Vector2(0.75, 0.5), 0.9))
	var k := _ui_size.y / 390.0
	var margin := Look.margin(k, 22.0)
	_pause_ui.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(36 * k))
	margin.add_child(row)
	var cols: Array[VBoxContainer] = []
	for w: float in [250.0, 230.0]:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", roundi(9 * k))
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.custom_minimum_size.x = w * k
		row.add_child(col)
		cols.append(col)
	var t := Look.label("PAUSED", 38, Look.TEXT, k)
	cols[0].add_child(t)
	cols[1].add_child(Look.label("SETTINGS", 18, Look.YELLOW, k))
	var add := func(col: int, text: String, act: Callable) -> Button:
		var b := Look.button(text, 19 if col == 0 else 16, text == "RESUME", k)
		b.custom_minimum_size.y = roundi((54 if col == 0 else 46) * k)
		b.pressed.connect(act)
		cols[col].add_child(b)
		return b
	var resume: Button = add.call(0, "RESUME", _set_paused.bind(false))
	var restart: Button = add.call(0, "RESTART", _restart)
	var gotob: Button = add.call(0, "GO TO FRIEND", func():
		_set_paused(false)
		world_map.open())
	add.call(0, "RESET CAR", func():
		_respawn()
		_set_paused(false))
	add.call(0, "MAIN MENU", func(): if menu: menu.open("menu"))
	_mute_btn = add.call(1, "SOUND: ON", func():
		_muted = not _muted
		AudioServer.set_bus_mute(0, _muted)
		_mute_btn.text = "SOUND: OFF" if _muted else "SOUND: ON")
	var gfxb: Button = add.call(1, "GRAPHICS", func(): # LOW keeps the plain materials if a phone struggles
		Gfx.set_high(not Gfx.high())
		get_tree().paused = false
		get_tree().reload_current_scene())
	var resb: Button = add.call(1, "RESOLUTION", func():
		Gfx.next_resolution(mini(get_window().size.x, get_window().size.y))
		Gfx.apply(self))
	resb.pressed.connect(func(): resb.text = "PICTURE: " + Gfx.resolution_name())
	var skyb: Button = add.call(1, "WEATHER", func(): weather.next())
	var map_text := func() -> String: return "MAP: " + {open = "OPEN WORLD", circuit = "CIRCUIT", desert = "DESERT", north = "NORTH"}.get(map_name, own.title() if own is Islamabad else "")
	var mapb: Button = add.call(1, map_text.call(), func():
		var cfg := ConfigFile.new()
		cfg.set_value("map", "name", "circuit" if map_name == "open" else "open")
		Islamabad.long = false
		cfg.save(MAP_FILE)
		get_tree().paused = false
		get_tree().reload_current_scene())
	var carsb: Button = add.call(1, "TRAFFIC", func():
		set_traffic((Gfx.traffic() + 1) % Gfx.TRAFFIC.size()))
	carsb.pressed.connect(func(): carsb.text = "TRAFFIC: " + Gfx.traffic_name())
	skyb.pressed.connect(func(): skyb.text = "WEATHER: " + weather.mode)
	_pause_ui.visibility_changed.connect(func():
		skyb.text = "WEATHER: " + weather.mode
		resb.text = "PICTURE: " + Gfx.resolution_name()
		mapb.text = map_text.call()
		gfxb.text = "GRAPHICS: " + ("HIGH" if Gfx.high() else "LOW") # may have changed by itself
		t.text = "PAUSED" if race == null else "THE DRIVE GOES ON" if roam else "THE RACE GOES ON"
		t.add_theme_font_size_override("font_size", roundi((38 if race == null else 24) * k))
		carsb.text = "TRAFFIC: " + Gfx.traffic_name()
		carsb.visible = (city != null or own is Islamabad) and menu != null and race == null
		for b in [restart, mapb, gfxb, skyb]: # they start over or reload the scene; the sky is the host's
			b.visible = race == null
		mapb.visible = race == null and not Islamabad.long # it would leave the long drive for the city
		gotob.visible = race != null and roam
		_hud.visible = not _pause_ui.visible and not (story and story._card)
		if _pause_ui.visible and not (menu and menu.visible): # the menu pauses too, and has its own focus
			resume.grab_focus())

func _set_paused(on: bool) -> void:
	if world_map:
		world_map.close()
	get_tree().paused = on and race == null # the others drive on
	_pause_ui.visible = on
	if on: # pedals held into the pause are off until pressed again; the app may not come back
		_look_finger = -1
		_save_drive()
		car.throttle_override = 0.0; car.brake_override = 0.0; car.steer_override = 0.0
		_horn_down = false
		if _horn_snd:
			_horn_snd.stop()

func horn_on() -> bool:
	return _horn_down or (not get_tree().paused and not (menu and menu.visible) and Input.is_key_pressed(KEY_H))

func _target() -> int: # road sample of the next gate, or of the delivery
	return story.drop if story and story.drop >= 0 else (_cp_next * CP_STEP) % _trk.size()

func _move_gate() -> void:
	if race and not roam:
		race.place_gate(_gate)
		return
	var i := _target()
	var t := _tangent(i)
	_gate.visible = not roam and own == null
	_gate.position = Vector3(_trk[i].x, _trk_y[i], _trk[i].y)
	_gate.rotation.y = atan2(t.x, t.y)

func start_race() -> void: # by menu.gd, on a scene loaded for it
	race = NetRoam.new() if roam else NetRace.new()
	add_child(race)
	race.setup(self)

func end_race() -> void:
	if race:
		race.queue_free()
		race = null
		car.frozen = false
		hour = Weather.kept_hour() # our own clock again

func _race_update(delta: float) -> void:
	_close_label.modulate.a = move_toward(_close_label.modulate.a, 0.0, delta)
	lap_label.visible = own == null or race != null
	if own and race == null:
		return
	lap_label.add_theme_color_override("font_color", Color(1, 1, 1))
	if race:
		race.tick()
		return
	if story and story.drop >= 0:
		story.tick(delta)
		return
	if roam:
		lap_label.text = "SCORE %d" % score
		return
	if _cp_over > 0.0:
		_cp_over -= delta
		lap_label.text = "TIME UP!  %d gates   SCORE %d" % [_cp_next - 1, score]
		if _cp_over <= 0.0:
			_restart()
		return
	if car.gear != 0: # first gas or reverse; speed alone also came from the drop onto the sloping road at the start
		_cp_run = true
	if _cp_run and not _place(car.global_position): # no gates in the city or on the mountain: the clock waits there
		_cp_t -= delta
	var g := _trk[_target()]
	if Vector2(car.global_position.x, car.global_position.z).distance_to(g) < GATE_HALF:
		_cp_next += 1
		_cp_t += CP_TIME
		_cp_flash = 1.5
		sfx.one("gate")
		_move_gate()
		if story:
			story.gate_passed(_cp_next - 1)
	elif _cp_t <= 0.0:
		_cp_t = 0.0
		_cp_over = 4.0
		sfx.one("time_up")
	_cp_flash = maxf(_cp_flash - delta, 0.0)
	lap_label.text = ("+%ds  " % int(CP_TIME) if _cp_flash > 0.0 else "") + "GATE %d   TIME %d   SCORE %d" % [_cp_next, ceili(_cp_t), score]

func close_pass(points: int) -> void: # called by traffic.gd
	if _cp_over > 0.0:
		return
	score += points
	_close_label.text = "CLOSE!  +%d" % points
	_close_label.modulate.a = 1.5 # half a second solid, then fades
	sfx.one("close", -12.0)

func _respawn(face := Vector2.ZERO) -> void: # back onto the nearest road sample, facing along it, or the other way if that is where `face` points
	if cockpit:
		cockpit.finish()
	_off_t = 0.0
	if race and own and not roam: # roads lie over each other on those mountains: the nearest may be further on. Back to where the race got to
		race._put_back()
		return
	sfx.one("respawn", -10.0)
	var on: Node = borders if open_world and borders.on(car.global_position) >= 0 else _place(car.global_position) if desert == null else desert.town if desert.town.near(car.global_position) else null
	if on:
		var to: Array = on.rescue(car.global_position, Vector2(car.global_basis.z.x, car.global_basis.z.z))
		_set_car(to[0], to[1], 0.0, to[2] if to.size() > 2 else 0.0)
	else:
		var i := int(_nearest(car.global_position).x) % _trk.size()
		var back := face.dot(_tangent(i)) < 0.0
		_put_car(i, ROAD_HALF * (0.5 if back else -0.5), PI if back else 0.0, 0.0)
	car.gear = 0
	_cam_ready = false

func _restart() -> void:
	get_tree().call_group(&"police", "reset")
	score = 0; _close_label.modulate.a = 0.0
	_cp_next = 1; _cp_t = 60.0; _cp_run = false; _cp_over = 0.0; _cp_flash = 0.0
	if open_world:
		_move_gate()
	_set_paused(false)
	_place_car_at_road_start()
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	car.gear = 0
	_lap_prog = 0.0; _lap_prev = _nearest(car.global_position).x / _trk.size()
	_lap_time = 0.0; _lap_n = 1; _race_time = 0.0; _lap_run = false; _lap_flash_t = 0.0
	_cam_ready = false
	if story:
		story.restarted()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and car and _pause_ui:
		_set_paused(true) # leaving the app pauses the race
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		Gfx.ask_rate(true)

func _fmt_time(t: float) -> String:
	if t < 0.0:
		return "--:--.--"
	return "%d:%05.2f" % [int(t / 60.0), fmod(t, 60.0)]

# Feed the car's lap fraction (0..1 around the circuit); returns true when a full forward lap is completed. Reversing never counts.
func _lap_advance(f: float) -> bool:
	_lap_prog = maxf(_lap_prog + wrapf(f - _lap_prev, -0.5, 0.5), 0.0)
	_lap_prev = f
	if _lap_prog < 1.0:
		return false
	_lap_prog -= 1.0
	return true

func _lap_update(delta: float) -> void:
	var v := car.linear_velocity.length()
	if not _lap_run and car.gear != 0:
		_lap_run = true
	if _lap_run:
		_lap_time += delta
	if _lap_advance(_nearest(car.global_position).x / _trk.size()):
		var best := _best_lap < 0.0 or _lap_time < _best_lap
		_race_time += _lap_time
		_lap_flash = "LAP %d/%d  %s%s" % [_lap_n, LAPS, _fmt_time(_lap_time), "  NEW BEST!" if best else ""]
		if story:
			story.lap_done(_lap_n)
		if _lap_n >= LAPS:
			if story:
				story.race_finished()
			_lap_flash = "FINISH!  %s  (best %s)" % [_fmt_time(_race_time), _fmt_time(_lap_time if best else _best_lap)]
			_lap_n = 0
			_race_time = 0.0
		_lap_flash_t = 4.0
		if best:
			_best_lap = _lap_time
			var cf := ConfigFile.new()
			cf.set_value("lap", "best", _best_lap)
			cf.save(BEST_FILE)
		_lap_n += 1
		_lap_time = 0.0
	_lap_flash_t -= delta
	if _lap_flash_t > 0.0:
		lap_label.text = _lap_flash
		lap_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25))
	else:
		lap_label.text = "LAP %d/%d   %s   BEST %s" % [_lap_n, LAPS, _fmt_time(_lap_time), _fmt_time(_best_lap)]
		lap_label.add_theme_color_override("font_color", Color.WHITE)

func _hud_label(frac: float, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.horizontal_alignment = align
	l.add_theme_font_override("font", Look.font())
	l.add_theme_font_size_override("font_size", int(_ui_size.y * frac))
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	return l

# Automatic 6-speed read-out from road speed (km/h upshift points); R when rolling backwards, N when parked.
func _gear(kmh: float) -> String:
	if car.gear == -1:
		return "R"
	return "N" if kmh < 1.0 and car.gear == 0 else str(_gear_n(kmh))

func _shift(k: int) -> float:
	return SPEED_SHIFTS[k] * minf(car.spec.top_kmh / SPEED_SHIFTS[-1], 1.0) * lerpf(0.45, 1.0, _push)

func _gear_n(kmh: float) -> int:
	if car.box:
		return car.box.gear
	var g := 1
	for k in range(1, 6):
		if kmh >= _shift(k):
			g += 1
	return g

# Engine speed 0..1 from road speed within the current gear, with a throttle blip at standstill; redline at 0.88.
func _rpm_target(kmh: float) -> float:
	if not car.engine_on:
		return 0.0
	var g := _gear_n(kmh)
	if car.box:
		return maxf(0.98 * minf(car.box.revs, 1.0), 0.26 + (0.4 * absf(car.throttle) if g == 1 else 0.0))
	if Islamabad.long: # as fast as the wheels turn it in that gear
		return maxf(0.98 * kmh / _shift(g) * lerpf(0.45, 1.0, _push), 0.26 + (0.4 * absf(car.throttle) if g == 1 else 0.0))
	var frac: float = (kmh - _shift(g - 1)) / (_shift(g) - _shift(g - 1))
	var r := lerpf(0.26 if g == 1 else 0.55, 0.98, clampf(frac, 0.0, 1.0))
	return maxf(r, 0.26 + (0.55 if g == 1 and car.spec.style == "BIKE" else 0.4) * absf(car.throttle))

# ---------------- Camera & per-frame updates ----------------
func _unhandled_input(event: InputEvent) -> void: # a finger beside the buttons turns the view: the driver's head inside, the camera round the car outside
	if event is InputEventScreenTouch:
		if event.pressed and _look_finger < 0:
			_look_finger = event.index
		elif not event.pressed and event.index == _look_finger:
			_look_finger = -1
	elif event is InputEventScreenDrag and event.index == _look_finger:
		var by: Vector2 = event.relative * PI / _ui_size.y
		if CAM_MODES[cam_mode] == "INSIDE":
			cockpit.turn_head(by)
			return
		var far := 1.6 if CAM_MODES[cam_mode] == "HOOD" else PI # behind the bonnet camera is only the windscreen
		_turn = Vector2(clampf(wrapf(_turn.x - by.x, -PI, PI), -far, far), clampf(_turn.y - by.y, -0.3, 0.6)) # never into the road or straight down onto the roof

func _watch_fps(delta: float) -> void:
	if car.linear_velocity.length() < 5.0 or (regions and regions._work): # a region being built slows it down for a while only
		return
	_fps_t += delta
	if _fps_t < 5.0: # new shaders make the first seconds slow on any phone
		return
	_fps_n += 1
	if _fps_t < 15.0:
		return
	if Gfx.high() and _fps_n / 10.0 < GOOD_FPS * Gfx.goal():
		if _fps_n / 10.0 < SLOW_FPS and not Gfx.chosen():
			Gfx.too_slow()
		else:
			Gfx.slower()
		Gfx.apply(self)
	_fps_t = 5.0
	_fps_n = 0

func _exit_tree() -> void:
	_save_km()

func _save_drive() -> void:
	_save_km()
	if own is Long and menu and Menu.page == "":
		own.keep()

func _save_km() -> void:
	if car:
		Car.Tuning.set_km(_km_of, km)
	if weather and race == null: # with other players the clock is that of the room
		weather.keep_hour()

# The light of the hour: sunrise at 6, sunset at 18, then the moon. weather.gd changes it for rain, fog and the rest.
const HAZE := Color(0.70, 0.74, 0.78) # by day, where a region's AIR has none of its own
func daylight() -> void:
	var a := ((0.5 if weather and weather.mode == "NIGHT" else hour) - 6.0) / 12.0 * PI
	var up := 58.0 * sin(a) # degrees over the horizon
	dusk = 1.0 - smoothstep(0.0, 25.0, up)
	night = 1.0 - smoothstep(-10.0, 3.0, up)
	var day := up > -4.0
	var turn := Vector3(-up, 40.0 + 75.0 * cos(a), 0.0) if day else Vector3(-40.0, 20.0, 0.0) # both are dark when they change places
	sun_at = Basis.from_euler(turn * PI / 180.0).z
	_sun.rotation_degrees = Vector3(minf(turn.x, -7.0), turn.y, 0.0)
	_sun.light_color = Color(1.0, 0.93, 0.83).lerp(Color(1.0, 0.62, 0.35), dusk * dusk) if day else Color(0.55, 0.68, 1.0)
	_sun.light_energy = lerpf(1.25, 0.9, dusk) * smoothstep(-4.0, 4.0, up) if day else 0.3 * smoothstep(-4.0, -10.0, up)
	_env.fog_light_color = (own.AIR.get("haze", HAZE) if own else HAZE).lerp(Color(0.95, 0.68, 0.5), dusk * dusk).lerp(Color(0.14, 0.19, 0.29), night)

func _process(delta: float) -> void:
	_watch_fps(delta)
	km += car.linear_velocity.length() * delta / 1000.0
	if _sun:
		hour = race.hour() if race else fmod(hour + delta / 60.0 * 24.0 / DAY, 24.0)
		daylight()
		if _ring_mat:
			_ring_mat.set_shader_parameter("haze", _env.fog_light_color)
			_ring_mat.set_shader_parameter("sun_dir", _sun.global_transform.basis.z)
	if fps_label:
		fps_label.visible = Settings.show_fps()
		fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	if speed_label:
		if _horn_snd:
			var honk := horn_on()
			if honk != _horn_snd.playing:
				if honk:
					_horn_snd.play()
				else:
					_horn_snd.stop()
		var fwd_v := car.linear_velocity.dot(car.global_transform.basis.z)
		var kmh := absf(fwd_v) * 3.6
		speed_label.text = "%d km/h" % roundi(kmh)
		_show_switches()
		if Islamabad.long:
			_push = lerpf(_push, car.foot.x, 1.0 - exp(-1.2 * delta))
		gear_label.text = _gear(kmh)
		var revs := _rpm_target(kmh)
		var pace := 9.0 if car.engine_on else 4.0
		if car.engine_on and car.spec.style == "BIKE": # its light engine jumps at a touch of the gas and sings down when let go
			pace = 2.5 if car.throttle == 0.0 and revs < _rpm else 16.0
		_rpm = lerpf(_rpm, revs, 1.0 - exp(-pace * delta))
		if Engine.max_fps != 30 or Engine.get_process_frames() % 2: # LOW is held at 30: 2.5 ms on a Mali-G52 phone, every other frame is enough
			rpm_bar.queue_redraw()
		_map_t += delta
		if _map_t > 0.04: # a third of the processor's work when drawn every frame; the car needs 4 m to move it by a pixel
			_map_t = 0.0
			map_ctl.queue_redraw()
		if open_world or race:
			_race_update(delta)
		else:
			_lap_update(delta)
		var on := _place(car.global_position)
		var way: bool = open_world and borders.on(car.global_position) >= 0 # between two regions
		var bar: String = borders.loading(car.global_position) if way else own.loading(car.global_position) if own is Islamabad else ""
		if bar == "" and Islamabad.long and map_name == "islamabad":
			bar = Long.told(-own.to_border(car.global_position, "l01"))
		if bar:
			lap_label.visible = true # _race_update() sets it anew every frame
			lap_label.text = bar
		var o := 0.0 if on or way else absf(_radial_off(car.global_position))
		if open_world and _cp_over <= 0.0:
			_off_t = _off_t + delta if not way and (own.lost(car.global_position) if own else o > OFF_ROAD) else 0.0
			if own == null and Gfx.under_water(car.global_position):
				_off_t = OFF_TIME
			_off_label.visible = _off_t > 0.0
			_off_label.text = "OFF TRACK  %d" % ceili(OFF_TIME - _off_t)
			if _off_t >= OFF_TIME:
				_respawn()
		# Safety net on both maps: whatever threw the car off, it never drops into the void.
		var road_y: float = borders.road_y(car.global_position) if way else own.floor_at(car.global_position) if own is Islamabad else own.ground(car.global_position) if own and not borders.inside(car.global_position) else on.road_y(on.where(car.global_position)) if on else (_trk_y[int(_nearest(car.global_position).x) % _trk.size()] if open_world else 0.0)
		if car.global_position.y < road_y - FALL_DEPTH:
			_respawn()
		var si := smoothstep(200.0, 250.0, kmh) * (1.0 - 0.85 * smoothstep(SH_IN, SH_IN + 4.0, o)) # fast and on the road only
		speed_fx.visible = si > 0.01 and CAM_MODES[cam_mode] != "INSIDE"
		(speed_fx.material as ShaderMaterial).set_shader_parameter("intensity", si)
	var seen := car.get_global_transform_interpolated() # where it is drawn
	# keep the contact shadow projecting onto the road under the chassis
	if contact_shadow:
		var low := 0.0
		var on_ground := 0
		for w in car.get_children():
			if w is VehicleWheel3D and w.is_in_contact():
				low += car.to_local(w.get_contact_point()).y
				on_ground += 1
		if on_ground > 1:
			_road_under = low / on_ground
		var flat: bool = contact_shadow is MeshInstance3D
		contact_shadow.visible = on_ground > 1 or not flat
		# The decal's box ends at the car's floor: any higher and it blackens the paint too.
		contact_shadow.global_transform = Transform3D(seen.basis.orthonormalized(), seen * Vector3(0, _road_under + (0.04 if flat else 0.25 - contact_shadow.size.y * 0.5), 0))
	_update_fx(delta)

	var cb := seen.basis
	var flat := Vector3(cb.z.x, 0.0, cb.z.z).normalized() # heading without the car's roll/pitch, so the view stays level
	var spd := car.linear_velocity.length()
	var sp := clampf(spd / 62.0, 0.0, 1.0) # 62 m/s = 223 km/h
	var close: bool = CAM_MODES[cam_mode] == "CHASE" and car.front_rotor == null # a bike keeps its own distance: it is small
	var lens := CHASE_FOV if close else Vector2(62.0, 74.0)
	cam.fov = lerp(cam.fov, lerpf(lens.x, lens.y, sp * sp), 1.0 - exp(-4.0 * delta)) # speed kick
	# A view the player has turned stays so while the car stands, and swings back once it drives.
	var back := 0.0 if _look_finger >= 0 or (spd < 1.0 and car.foot.x == 0.0) else 1.0 - exp(-4.0 * delta)
	_turn = _turn.lerp(Vector2.ZERO, back)
	if CAM_MODES[cam_mode] == "HOOD":
		# Bonnet cam: rigid to the car, just above the windscreen base, looking straight down the track.
		cb = car.body.get_global_transform_interpolated().basis
		cam.global_position = car.body.get_global_transform_interpolated() * Vector3(0, car.spec.eye.x, car.spec.eye.y)
		cam.look_at(cam.global_position + (cb.z * 20.0 - cb.y * 1.2).rotated(cb.x.normalized(), _turn.y).rotated(cb.y.normalized(), -_turn.x), cb.y)
		return
	if CAM_MODES[cam_mode] == "INSIDE":
		cockpit.look = cockpit.look.lerp(Vector2.ZERO, back) # eyes back on the road
		cockpit.weather(weather.wet(), weather.air, weather.dark() or weather.covered())
		cockpit.horn = horn_on()
		cockpit.update(delta, _rpm, _gear(spd * 3.6), spd * 3.6, _starting != null and _starting.is_running(), km)
		if cockpit.wants_roads():
			var near := _roads_near(Vector2(car.global_position.x, car.global_position.z), 400.0)
			cockpit.set_roads(near[0], near[1])
		cam.fov = 65.0 if car.front_rotor else cockpit.FOV
		cam.global_transform = car.body.get_global_transform_interpolated() * Transform3D(Basis(), cockpit.sway()) * cockpit.head()
		return
	# Low racing chase cam / high chase cam, damped, aimed a little ahead of the car so the road stays in view.
	var high: bool = CAM_MODES[cam_mode] == "HIGH"
	# Only the heading is smoothed. Lerping the position itself trailed the car by speed/7 m (~10 m at 240 km/h),
	# which is what shrank it to a speck; now the distance is fixed with a <=12 % pullback at top speed.
	_cam_dir = flat if not _cam_ready else _cam_dir.slerp(flat, 1.0 - exp(-10.0 * delta)).normalized()
	var dist := (9.5 if high else 5.8 if close else 4.13) * (1.0 + 0.12 * sp)
	var up := 4.4 if high else maxf(2.1, car.spec.cab.y + 0.75) if close else 1.95 # over the roof of the tall cars, or they hide the road
	var ahead := _cam_dir.rotated(Vector3.UP, _turn.x)
	var target := seen.origin + (Vector3.UP * up - ahead * dist).rotated(ahead.cross(Vector3.UP), -_turn.y)
	var smooth := 1.0 - exp(-10.0 * delta)
	if _turn.length() > 0.02: # beside the road stand walls and hills: the camera stays on this side of them (layer 1: not of passing cars)
		var from := seen.origin + Vector3.UP * 0.9
		var wall := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, target, 1, [car.get_rid()]))
		if wall:
			target = wall.position.move_toward(from, 0.4)
			smooth = 1.0
	if not _cam_ready:
		cam.global_position = target
		_cam_ready = true
	cam.global_position = Vector3(target.x, lerpf(cam.global_position.y, target.y, smooth), target.z)
	cam.look_at(seen.origin + ahead * (6.0 if high else 2.0) + Vector3.UP * (up * 0.55 if close else 0.9)) # aimed over the car: it sits a little under the middle, the road over it

# ---------------- Headless self-check (godot --headless -- --selftest) ----------------
# (fractional sample index, signed lateral offset: + = left of travel) of the nearest point on the centreline.
# Searches a window around the last hit (per-frame cost stays tiny); falls back to the whole loop after a teleport.
func _nearest(p: Vector3) -> Vector2:
	var q := Vector2(p.x, p.z)
	var n := _trk.size()
	var best := 0
	var bd := INF
	if own is Islamabad and q.distance_squared_to(_trk[_hint]) > 90000.0: # its streets are far from this road, for minutes
		_hint = own.hint(q)
	for pass_n in 2:
		var lo := _hint - 30 if pass_n == 0 else 0
		var hi := _hint + 30 if pass_n == 0 else n - 1
		for j in range(lo, hi + 1):
			var d := q.distance_squared_to(_trk[posmod(j, n)])
			if d < bd:
				bd = d; best = posmod(j, n)
		if bd < 90000.0 or (city and q.y < -1000.0) or own is Islamabad: # 300 m: only a teleport needs the full scan; north of the valley there is no ring
			break
	_hint = best
	var a := _trk[best]
	var fw := (_trk[(best + 1) % n] - a)
	var t := (q - a).dot(fw) / fw.length_squared()
	if t < 0.0 and best == 0 and (north or own is Islamabad): # these roads do not close: before the first point
		return Vector2(0.0, a.x - q.x)
	if t < 0.0: # behind the sample: use the previous segment
		a = _trk[posmod(best - 1, n)]
		fw = _trk[best] - a
		t = (q - a).dot(fw) / fw.length_squared() + 0.0
		best = posmod(best - 1, n)
	t = clampf(t, 0.0, 1.0)
	fw = fw.normalized()
	return Vector2(best + t, (q - (a + (_trk[(best + 1) % n] - _trk[best]) * t)).dot(Vector2(fw.y, -fw.x)))

# The city (with its highway) or the mountain road if p is there, null on the ring road and the circuit.
func _place(p: Vector3) -> Node:
	if own is Islamabad:
		return own
	if mountain and mountain.where(p).x >= 0.0:
		return mountain
	return city if city and city.where(p).x >= 0.0 else null

func _radial_off(p: Vector3) -> float:
	return _nearest(p).y

func _tangent(i: int) -> Vector2:
	return (_trk[(i + 1) % _trk.size()] - _trk[i]).normalized()

# Drop the car at sample i, lateral offset `off` (+ = left), heading `yaw` rad off the track direction (+ = left).
func _put_car(i: int, off: float, yaw: float, v: float) -> void:
	var f2 := _tangent(i)
	var l2 := Vector2(f2.y, -f2.x)
	var c := _trk[i] + l2 * off
	_set_car(Vector3(c.x, _trk_y[i] if open_world else 0.0, c.y), f2 * cos(yaw) + l2 * sin(yaw), v, _slope(i) * cos(yaw))
	_hint = i

func _slope(i: int) -> float: # m up per m along the road
	return (_trk_y[(i + 1) % _trk.size()] - _trk_y[i]) / _trk[i].distance_to(_trk[(i + 1) % _trk.size()]) if open_world else 0.0

# On the road at `at`, heading d2, tilted with the slope: set down level on a hill at speed, one corner landed first and
# swung the car round.
func _set_car(at: Vector3, d2: Vector2, v: float, slope := 0.0) -> void:
	var d := Vector3(d2.x, slope, d2.y).normalized()
	var x := Vector3.UP.cross(d).normalized()
	car.global_transform = Transform3D(Basis(x, d.cross(x), d), at + Vector3.UP * 0.75)
	car.reset_physics_interpolation()
	car.linear_velocity = d * v
	car._prev_h = Vector3(d.x, 0.0, d.z) * v # or car.gd takes the new speed for a snag and brings the old one back
	car.angular_velocity = Vector3.ZERO
	car.steer_override = 0.0
	car.brake_override = 0.0
	car.cruise = 0.0
	car.engine_on = true

# ---------------- Valley guardrails ----------------
# Continuous rail on both sides so the car always stays on the road. car.gd slides along the smooth line given by
# _guard_at(); the visible part is a 0.8 m steel beam (on the bridge, the modelled railing). The collision walls stand
# GUARD_BACK behind it, only as a backup.
func _build_guardrails(world: Node) -> void:
	var n := _trk.size()
	var on_bridge := PackedByteArray(); on_bridge.resize(n)
	var br := world.find_child("BridgeRail", true, false) as MeshInstance3D
	if br:
		var box := _box_of(br).grow(3.0)
		for i in n:
			on_bridge[i] = int(box.has_point(Vector3(_trk[i].x, _trk_y[i] + 1.0, _trk[i].y)))
	# The walls below replace the railing's own collider, whose joints snagged the car.
	for c in br.find_children("*", "StaticBody3D", true, false) if br else []:
		c.free()
	var face := PackedFloat32Array(); face.resize(n)
	for i in n:
		var near := 16 # samples to the bridge; the rail funnels in over ~90 m
		for k in range(-15, 16):
			if on_bridge[posmod(i + k, n)]:
				near = mini(near, absi(k))
		face[i] = lerpf(GUARD_BRIDGE, GUARD_OFF, clampf((near - 1) / 15.0, 0.0, 1.0))
	_guard_face = face
	var body := StaticBody3D.new()
	body.name = "Guardrails"
	body.add_to_group(&"rail")
	var pm := PhysicsMaterial.new()
	pm.friction = 0.05
	pm.bounce = 0.05
	body.physics_material_override = pm
	add_child(body)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var posts: Array[Transform3D] = []
	for side: float in [1.0, -1.0]:
		for i in n:
			var j := (i + 1) % n
			if city.mouth(i + 0.5, side):
				continue
			_rail_piece(body, st, posts, _guard_point(i, face[i] * side), _guard_point(j, face[j] * side), side, not (on_bridge[i] and on_bridge[j]), true)
	for run: Array in mountain.rails(city.rails()):
		for i in run[0].size() - 1:
			_rail_piece(body, st, posts, run[0][i], run[0][i + 1], run[1], run.size() == 2 and not city.in_tunnel(run[0][i]), i % 2 == 0)
	st.generate_normals()
	valley.rails(st.commit(), posts)

func _box_of(mi: MeshInstance3D) -> AABB: # in the world, which may not be in the scene yet, see regions.gd
	var at := mi.transform
	var up := mi.get_parent_node_3d()
	while up and up != self:
		at = up.transform * at
		up = up.get_parent_node_3d()
	return at * mi.get_aabb()

# One length of guardrail from a to b: the wall behind it, the beam and a post. side: +1 = the drop is to the left.
func _rail_piece(body: Node, st: SurfaceTool, posts: Array[Transform3D], a: Vector3, b: Vector3, side: float, beam: bool, post: bool) -> void:
	var zn := (b - a).normalized()
	var x := Vector3.UP.cross(zn).normalized()
	var cs := CollisionShape3D.new()
	# Faces meet exactly at the joints and widen behind: overlapping box ends stuck out in bends and snagged the car.
	var pts := PackedVector3Array()
	for h: float in [-1.0, 5.0]:
		pts.append(a + Vector3.UP * h + x * GUARD_BACK * side)
		pts.append(b + Vector3.UP * h + x * GUARD_BACK * side)
		pts.append(a + Vector3.UP * h + x * (GUARD_BACK + 0.8) * side - zn * 0.6)
		pts.append(b + Vector3.UP * h + x * (GUARD_BACK + 0.8) * side + zn * 0.6)
	var hull := ConvexPolygonShape3D.new()
	hull.points = pts
	cs.shape = hull
	body.add_child(cs)
	Gfx.rest()
	if not beam:
		return
	_add_mark_quad(st, a + Vector3.UP * 0.4, a + Vector3.UP * 0.75, b + Vector3.UP * 0.75, b + Vector3.UP * 0.4)
	for t: float in [0.0, 0.5] if post else []:
		posts.append(Transform3D(Basis(x, zn.cross(x), zn), a.lerp(b, t) + x * 0.09 * side + Vector3.UP * 0.05))

# [left direction, signed offset from the centreline (+ = left), rail offset] at a world position, blended between samples.
func _guard_at(p: Vector3) -> Array:
	if borders.on(p) >= 0:
		return borders.guard(p)
	var pass_road: Array = mountain.guard(p)
	if not pass_road.is_empty():
		return pass_road
	var n := _trk.size()
	var w: Vector3 = city.where(p)
	if w.x >= 0.0 and w.x < City.TOWN:
		_hint = city.links[int(w.x)].ring # where the car will meet the ring
	if w.x == City.TOWN or w.y > City.MOUTH: # in the mouth itself the ring's rule below decides
		return city.guard(w)
	var near := _nearest(p)
	var i := int(near.x) % n
	var k := fposmod(near.x, 1.0)
	var f := _tangent(posmod(i - 1, n)).lerp(_tangent(i), clampf(k + 0.5, 0.0, 1.0)).lerp(_tangent((i + 1) % n), clampf(k - 0.5, 0.0, 1.0)).normalized()
	# A junction is open only to a car that turns into it: steers that way below 110 km/h, is over 25 degrees round, does
	# less than 60 km/h, or is already out in the mouth. Going straight on, the rail carries it past: sliding into the gap at
	# 200 km/h it met the far corner head-on.
	var v := car.linear_velocity
	var turning := absf(near.y) > GUARD_OFF - 0.5 or absf(v.x * f.y - v.z * f.x) > 0.42 * v.length() \
		or v.length() < (30.0 if car.steering * near.y > 0.1 else 17.0)
	return [Vector3(f.y, 0.0, -f.x), near.y, INF if city.mouth(near.x, near.y) and turning else lerpf(_guard_face[i], _guard_face[(i + 1) % n], k)]

func _guard_point(i: int, off: float) -> Vector3:
	var f := (_tangent(i) + _tangent(posmod(i - 1, _trk.size()))).normalized()
	var c := _trk[i] + Vector2(f.y, -f.x) * off
	return Vector3(c.x, _trk_y[i], c.y)

# ---------------- Track (modelled in Blender: assets/race_track.glb) ----------------
# Trunks, boulders, house walls and lamp poles become solid trimeshes; group "solid" keeps car.gd's hard crash response.
func _prop_collider(world: Node, nm: String, surf: int, grp: StringName = &"solid") -> void:
	var mi := world.find_child(nm, true, false) as MeshInstance3D
	if mi == null:
		return
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mi.mesh.surface_get_arrays(surf))
	var body := StaticBody3D.new()
	body.add_to_group(grp)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.05 # slick and dead: no snagging or rebound
	pm.bounce = 0.0
	body.physics_material_override = pm
	var cs := CollisionShape3D.new()
	cs.shape = am.create_trimesh_shape()
	body.add_child(cs)
	add_child(body)

# Windows on the village walls (triplanar, so the blank boxes need no UVs).
func _style_world(world: Node) -> void:
	var town := world.find_child("Town", true, false) as MeshInstance3D
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	img.fill(Color(0.86, 0.82, 0.74))
	img.fill_rect(Rect2i(14, 14, 22, 26), Color(0.30, 0.20, 0.14)) # frame
	img.fill_rect(Rect2i(16, 16, 18, 22), Color(0.22, 0.34, 0.46)) # glass
	img.fill_rect(Rect2i(24, 16, 2, 22), Color(0.30, 0.20, 0.14))   # mullion
	img.fill_rect(Rect2i(12, 40, 26, 3), Color(0.55, 0.52, 0.48))   # sill
	img.fill_rect(Rect2i(0, 60, 64, 4), Color(0.62, 0.58, 0.52))    # plinth
	var wm := town.mesh.surface_get_material(0).duplicate() as BaseMaterial3D
	wm.albedo_texture = ImageTexture.create_from_image(img)
	wm.albedo_color = Color.WHITE
	wm.uv1_triplanar = true
	wm.uv1_scale = Vector3(0.25, 0.25, 0.25)
	town.set_surface_override_material(0, wm)

func _add_mark_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
	st.add_vertex(a); st.add_vertex(c); st.add_vertex(d)

func _build_track() -> void:
	if own:
		_hidden_gate()
		return
	if open_world:
		var world := (load("res://assets/open_world.glb") as PackedScene).instantiate()
		(world.find_child("Road", true, false) as Node3D).position = Vector3.ZERO # shipped shifted 1.65 m sideways, 0.25 m down
		add_child(world)
		Gfx.fix_lake(world)
		valley = Valley.new()
		valley.name = "Valley"
		add_child(valley)
		city = City.new()
		city.name = "City"
		add_child(city)
		city.plan(self)
		mountain = Mountain.new()
		mountain.name = "Mountain"
		add_child(mountain)
		mountain.plan(self)
		valley.build(self, world)
		_prop_collider(world, "Town", 0)
		_style_world(world)
		Gfx.style(world)
		for mi: MeshInstance3D in world.find_children("*", "MeshInstance3D", true, false):
			if mi.visibility_range_end == 0.0:
				mi.visibility_range_end = 2600.0 # from the city the mountains hide the valley; FALCON PEAK looks down on it
		_ring_mat = Gfx.build_backdrop(self)
		_build_guardrails(world)
		city.build(valley.asphalt, valley.gravel, valley.turf)
		mountain.build(valley.asphalt, valley.gravel, valley.turf)
		valley.dress()
		_gate = Node3D.new()
		_gate_frame()
		add_child(_gate)
		_move_gate()
		return
	_hidden_gate()
	var circuit := (load("res://assets/race_track.glb") as PackedScene).instantiate() # *-col meshes import with trimesh collision
	var old: MeshInstance3D = circuit.get_node("Trees") # tells where: each of its trunks has 48 points
	var woods := Fantasy.new()
	add_child(woods)
	var at: Array[Transform3D] = []
	for s in old.mesh.get_surface_count():
		if old.mesh.surface_get_material(s).resource_name == "Trunk":
			var v: PackedVector3Array = old.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for i in range(0, v.size(), 48):
				var box := AABB(v[i], Vector3.ZERO)
				for p in v.slice(i, i + 48):
					box = box.expand(p)
				at.append(Transform3D(Basis(Vector3.UP, i).scaled(Vector3(1.8, 1.8, 1.8)), old.transform * Vector3(box.get_center().x, box.position.y, box.get_center().z)))
	for i in range(0, at.size(), 8):
		woods.grove(at.slice(i, i + 8), [Color(0.26, 0.46, 0.07), Color(0.14, 0.34, 0.08), Color(0.90, 0.55, 0.06)] as Array[Color], false, 0.0, 1500.0, "Wood")
	old.free()
	add_child(circuit)
	Gfx.style(circuit)
	var body := StaticBody3D.new()
	var pm := PhysicsMaterial.new()
	pm.friction = 0.05  # slick: the car slides along the barrier instead of snagging
	pm.bounce = 0.05
	body.physics_material_override = pm
	body.add_to_group(&"rail") # car.gd turns rail contacts into a clean slide
	add_child(body)
	var n := _trk.size()
	for s in [1.0, -1.0]:
		for i in range(0, n, 2):
			var a := _trk[i]; var b := _trk[(i + 2) % n]
			var l := Vector2(_tangent(i).y, -_tangent(i).x)
			var pa: Vector2 = a + l * (RAIL_OFF + 0.3) * s
			var pb: Vector2 = b + l * (RAIL_OFF + 0.3) * s
			var z := Vector3(pb.x - pa.x, 0.0, pb.y - pa.y)
			var zn := z.normalized()
			var x := Vector3.UP.cross(zn).normalized()
			var cs := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			bx.size = Vector3(0.6, 6.0, z.length() + 0.8) # tall: a low wall let fast hits launch the car over it
			cs.shape = bx
			cs.transform = Transform3D(Basis(x, zn.cross(x), zn), Vector3((pa.x + pb.x) * 0.5, 2.9, (pa.y + pb.y) * 0.5))
			body.add_child(cs)

func _hidden_gate() -> void: # seen only in a multiplayer race
	_gate = Node3D.new()
	_gate.visible = false
	_gate_frame()
	add_child(_gate)

func _gate_frame() -> void: # the yellow arch of a gate
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.albedo_color = Color(1.0, 0.85, 0.1)
	for b: Array in [[Vector3(-6.3, 3, 0), Vector3(0.6, 6, 0.6)], [Vector3(6.3, 3, 0), Vector3(0.6, 6, 0.6)], [Vector3(0, 6, 0), Vector3(13.2, 0.6, 0.6)]]:
		var mi := MeshInstance3D.new()
		var bx := BoxMesh.new(); bx.size = b[1]; bx.material = gm
		mi.mesh = bx; mi.position = b[0]
		_gate.add_child(mi)

# ---------------- Headless self-check (godot --headless -- --selftest) ----------------
func _selftest() -> void:
	if open_world:
		await get_tree().create_timer(2.0).timeout
		print("open spawn y=", car.global_position.y, " road y=", _trk_y[0])
		car.throttle_override = 1.0
		await get_tree().create_timer(8.0).timeout
		var o := _nearest(car.global_position)
		print("open: speed km/h=", car.linear_velocity.length() * 3.6, " off=", o.y, " y=", car.global_position.y, " idx=", o.x)
		car.steer_override = 1.0
		await get_tree().create_timer(2.0).timeout
		print("offroad: off=", _nearest(car.global_position).y, " y=", car.global_position.y, " upright=", car.global_transform.basis.y.dot(Vector3.UP))
		print("PASS" if car.global_position.y > -5.0 and car.global_transform.basis.y.dot(Vector3.UP) > 0.5 else "FAIL")
		get_tree().quit()
		return
	await get_tree().create_timer(2.0).timeout
	var p := car.global_position
	var spawn_off := _radial_off(p)
	print("spawn off=", spawn_off, " (lane ", -ROAD_HALF * 0.5, ") y=", p.y)

	# 1) launch + straight hard brake on asphalt -> rubber ribbon, no smoke on launch
	car.throttle_override = 1.0
	var launch_smoke := 0
	var launch_skids := skid_n
	for k in 210:
		await get_tree().physics_frame
		launch_smoke += int(smoke[0].emitting or smoke[1].emitting)
	print("launch: smoke frames=", launch_smoke, " skid pieces=", skid_n - launch_skids, " speed km/h=", car.linear_velocity.length() * 3.6, " off=", _radial_off(car.global_position))
	car.throttle_override = 0.0
	car.brake_override = 1.0
	var brake_smoke := 0
	for k in 90:
		await get_tree().physics_frame
		brake_smoke += int(smoke[0].emitting or smoke[1].emitting)
	car.brake_override = 0.0
	var brake_skids := skid_n
	print("straight brake: smoke frames=", brake_smoke, "/90 skid pieces=", brake_skids)
	_place_car_at_road_start()

	# 2) drive, then swerve hard into the barrier
	car.throttle_override = 1.0
	await get_tree().create_timer(3.0).timeout
	car.steer_override = -1.0
	var max_off := 0.0
	for k in 300:
		await get_tree().physics_frame
		max_off = maxf(max_off, absf(_radial_off(car.global_position)))
	car.steer_override = 0.0
	print("rail: deepest |off|=", max_off, " rail face=", RAIL_OFF, " speed=", car.linear_velocity.length())
	car.throttle_override = 0.0
	car.brake_override = 1.0
	await get_tree().create_timer(2.0).timeout
	var up := car.global_transform.basis.y.dot(Vector3.UP)
	print("skids=", skid_n, " upright=", up)

	# 3) reverse: gentle pull
	_place_car_at_road_start()
	car.linear_velocity = Vector3.ZERO
	car.brake_override = 0.0
	car.throttle_override = -1.0
	await get_tree().create_timer(1.5).timeout
	var rev15 := absf(car.linear_velocity.dot(car.global_transform.basis.z)) * 3.6
	await get_tree().create_timer(6.0).timeout
	var revtop := absf(car.linear_velocity.dot(car.global_transform.basis.z)) * 3.6
	print("reverse km/h: 1.5 s=", rev15, " top=", revtop, " lights=", car._rev_on)
	car.throttle_override = 0.0

	# 4) lap counter: a full forward turn completes once, reversing never counts
	_lap_prog = 0.0; _lap_prev = 0.0
	var laps := 0
	for i in 400:
		if _lap_advance(fposmod(i * 0.0026, 1.0)): laps += 1
	var back := _lap_advance(0.99) or _lap_advance(0.97)
	var lap_ok := laps == 1 and not back and _fmt_time(72.346) == "1:12.35" and _fmt_time(-1.0) == "--:--.--"
	print("lap test: laps=", laps, " back=", back)

	# 5) 215 km/h onto the kerb/gravel at a shallow angle (on a straight): heading may drift but never snap round
	var curb_ok := true
	for yaw_in in [0.04, 0.10]:
		_put_car(480, ROAD_HALF - 1.0, yaw_in, 60.0)
		car.throttle_override = 0.2
		var max_w := 0.0
		var max_rel := 0.0
		for k in 150:
			await get_tree().physics_frame
			max_w = maxf(max_w, absf(car.angular_velocity.y))
			var ni := _nearest(car.global_position)
			var tg := _tangent(int(ni.x) % _trk.size())
			var fw := Vector2(car.global_transform.basis.z.x, car.global_transform.basis.z.z)
			max_rel = maxf(max_rel, absf(fw.angle_to(tg)))
		print("kerb at 215km/h yaw_in=", yaw_in, ": max yaw rate=", max_w, " max heading error=", rad_to_deg(max_rel))
		curb_ok = curb_ok and max_w < 2.2 and max_rel < deg_to_rad(75.0)

	# 6) back into the barrier: the oriented body must stay behind its face
	_put_car(5, ROAD_HALF + 4.0, -1.4, 0.0)
	car.throttle_override = -1.0
	var rail_pen := -INF
	for k in 360:
		await get_tree().physics_frame
		var xf := car.global_transform
		for c in [Vector3(-1.0, 1.15, -2.4), Vector3(1.0, 1.15, -2.4), Vector3(-1.04, 0.3, -2.3), Vector3(1.04, 0.3, -2.3), Vector3(1.0, 0.5, 2.3), Vector3(-1.0, 0.5, 2.3)]:
			rail_pen = maxf(rail_pen, absf(_radial_off(xf * c)) - RAIL_OFF)
	print("reverse into barrier: deepest corner past face (m, >0 = clipping)=", rail_pen)
	car.throttle_override = 0.0

	# 7) audio + pause/restart
	var snd_ok: bool = sfx._loops.keys().any(func(k: String) -> bool: return k.begins_with("engine") and sfx._loops[k].playing)
	_set_paused(true)
	var paused_ok := get_tree().paused and _pause_ui.visible
	_restart()
	await get_tree().physics_frame
	var restart_ok := paused_ok and not get_tree().paused and not _pause_ui.visible and _lap_n == 1 and absf(_radial_off(car.global_position) + ROAD_HALF * 0.5) < 1.5 and car.linear_velocity.length() < 1.0
	print("audio=", snd_ok, " pause/restart=", restart_ok)
	var ok := snd_ok and restart_ok and curb_ok and rail_pen < 0.05 and lap_ok and rev15 < 30.0 and revtop < 50.0 and launch_smoke == 0 and absf(spawn_off + ROAD_HALF * 0.5) < 1.5 and max_off < RAIL_OFF + 0.6 and brake_skids > 10 and up > 0.7
	print("PASS" if ok else "FAIL")
	get_tree().quit()
