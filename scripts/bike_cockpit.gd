extends "res://scripts/cockpit.gd"
# Bike-specific rider camera. All hardware lives in the same GLB used by the garage.
const COLOURS := {"NINJA H2R": "83ff44", "BMW S 1000 RR": "41beff", "PANIGALE V4": "ff4953", "HAYABUSA": "ff9c42"}
const MIRROR := """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
uniform sampler2D view_tex : source_color, filter_linear;
uniform vec4 glass = vec4(.43, 1.149, .19, .088); // of one mirror: how far out, how high, width, height
varying vec3 local;
void vertex(){ local = VERTEX; }
void fragment(){
	float side = sign(local.x);
	vec2 q = vec2((local.x - side*glass.x)/glass.z, (glass.y-local.y)/glass.w);
	vec2 sample_at = vec2(.5 + side*.227 + q.x*.49, .50 + q.y*.86);
	ALBEDO = texture(view_tex,sample_at).rgb * vec3(.83,.91,1.);
}
"""
const SCREEN_GLASS := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
varying vec3 point;
void vertex(){ point=VERTEX; }
void fragment(){
	float edge = pow(1.-abs(dot(normalize(NORMAL),normalize(VIEW))), 3.);
	float base = 1.-smoothstep(1.01,1.21,point.y);
	float band = smoothstep(.18,.24,abs(point.x));
	ALBEDO=mix(vec3(.027,.059,.092),vec3(.65,.81,.94),edge);
	ALPHA=clamp(.105 + base*.28 + band*.25 + edge*.25,0.,.65);
}
"""
const DIAL_AXIS := Vector3(0,.4226183,-.9063078)
var _tach: Node3D
var _speed_needle: Node3D
var _visor: MeshInstance3D
var _glass_shader: ShaderMaterial
var _screen: MeshInstance3D
var _lcd: StandardMaterial3D
var _shell: MeshInstance3D
var _mirror_surface := -1
var _mirror_material: ShaderMaterial
var _panel: Control
var _rear: SubViewport
var _rear_cam: Camera3D
var _display: SubViewport
var _controls: Node3D
var _gloves: Node3D
var _motor: Dictionary
var _speed := 0
var _distance := 0.0
var _revs := 0.0
var _accent: Color
var _elapsed := 0.0
var _refresh := 0.0
var _illuminated := false

func setup(car: VehicleBody3D) -> void:
	_car = car
	told = {open = true}
	eye = Vector3(0, 1.375, -0.304)
	_motor = preload("res://scripts/sound.gd").ENGINES[car.spec.name]
	_accent = Color(COLOURS[car.spec.name])
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	_controls = car.body.find_child("Controls*", true, false)
	_gloves = car.body.find_child("Gloves*", true, false)
	_hidden.append(car.body.find_child("Rider*", true, false))
	_tach = car.body.find_child("TachNeedle*", true, false)
	_speed_needle = car.body.find_child("SpeedNeedle*", true, false)
	_screen = car.body.find_child("LCD*", true, false)
	_visor = car.body.find_child("Windscreen*", true, false)
	_glass_shader = ShaderMaterial.new()
	_glass_shader.shader = Shader.new()
	_glass_shader.shader.code = SCREEN_GLASS
	_display = SubViewport.new()
	_display.size = Vector2i(640, 320)
	_display.disable_3d = true
	add_child(_display)
	_panel = Control.new()
	_panel.size = _display.size
	_panel.draw.connect(_paint_panel)
	_display.add_child(_panel)
	_lcd = StandardMaterial3D.new()
	_lcd.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lcd.albedo_texture = _display.get_texture()
	_lcd.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_lcd.cull_mode = BaseMaterial3D.CULL_DISABLED
	# One rear camera serves both mirrors. Render only while riding inside.
	_rear = SubViewport.new()
	_rear.size = Vector2i(512,144)
	_rear.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_rear)
	_rear_cam = Camera3D.new()
	_rear_cam.fov = 42
	_rear_cam.far = 125
	_rear_cam.cull_mask &= ~(LAYER | OUT | 512)
	_rear.add_child(_rear_cam)
	var shader := Shader.new()
	shader.code = MIRROR
	_mirror_material = ShaderMaterial.new()
	_mirror_material.shader = shader
	_mirror_material.set_shader_parameter("view_tex",_rear.get_texture())
	_shell = car.body.find_child("Fairings*", true, false)
	for i in _shell.mesh.get_surface_count():
		if _shell.get_active_material(i).resource_name.begins_with("Iridium"):
			_mirror_surface = i
			var box := AABB()
			for v: Vector3 in _shell.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
				if v.x > 0.0:
					box = AABB(v, Vector3.ZERO) if box.position.x == 0.0 else box.expand(v)
			var mid := box.get_center()
			_mirror_material.set_shader_parameter("glass", Vector4(mid.x, mid.y, box.size.x, box.size.y))
			break
	show_inside(true)

func show_inside(on: bool) -> void:
	super(on)
	_visor.material_override = _glass_shader if on else null
	_screen.material_override = _lcd if on else null
	if _mirror_surface >= 0:
		_shell.set_surface_override_material(_mirror_surface, _mirror_material if on else null)
	_display.render_target_update_mode = SubViewport.UPDATE_ONCE if on else SubViewport.UPDATE_DISABLED
	if not on:
		_rear.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_controls.rotation.y = 0
		_gloves.rotation.y = 0

func head() -> Transform3D:
	var bank: float = _car.body.rotation.z
	var basis := Basis(Vector3.BACK, -bank*.68) * Basis.from_euler(Vector3(-.319 + look.y,PI + look.x,0))
	return Transform3D(basis,eye)

func weather(_wetness: float, _air: Color, dark: bool) -> void:
	_dark = dark

func update(delta: float, rpm: float, gear: String, kmh: float, starting: bool, km: float) -> void:
	_controls.rotation.y = lerpf(_controls.rotation.y, _car.steering*.68, 1.0-exp(-15*delta))
	_gloves.rotation.y = _controls.rotation.y
	# Analogue faces, scale marks and hand pivots are Blender geometry.
	if _tach:
		var value := lerpf(_motor.idle, _motor.red, clampf((rpm-.26)/.72,0,1)) if _car.engine_on else 0.0
		_tach.basis = Basis(DIAL_AXIS, lerpf(.75*PI,-.75*PI,value/16000.0))
	if _speed_needle:
		_speed_needle.basis = Basis(DIAL_AXIS, lerpf(.75*PI,-.75*PI,clampf(kmh/320.0,0,1)))
	_elapsed += delta
	_refresh += delta
	if _elapsed >= .066:
		_elapsed = 0
		_rear_cam.global_transform = _car.global_transform * Transform3D(Basis(Vector3.RIGHT,-.075),Vector3(0,1.22,-1.08))
		_rear.render_target_update_mode = SubViewport.UPDATE_ONCE
	if _refresh < .032:
		return
	_refresh = 0
	_speed = roundi(kmh)
	_gear = gear
	_distance = km
	_revs = clampf((rpm-.26)/.72,0,1)
	_illuminated = _car.engine_on or starting
	_panel.queue_redraw()
	_display.render_target_update_mode = SubViewport.UPDATE_ONCE

func _print_at(s: String, x: int, y: int, px: int, col: Color, w: int) -> void:
	_panel.draw_string(Look.font(), Vector2(x,y),s,HORIZONTAL_ALIGNMENT_CENTER,w,px,col)

func _paint_panel() -> void:
	var white := Color("f2f7fa")
	var grey := Color("adc1d2")
	var bg := Color("070d16")
	_panel.draw_rect(Rect2(0,0,640,320),bg)
	if not _illuminated:
		return
	var gear_col := Color("6aff99") if _gear == "N" else _accent
	var rev := roundi(lerpf(_motor.idle,_motor.red,_revs))
	if _tach:
		# Slim rectangular LCD by the tach, or the central display between two clocks.
		_print_at("HAYABUSA" if _speed_needle else "NINJA H2R",4,54,47,_accent,632)
		_panel.draw_line(Vector2(24,68),Vector2(616,68),_accent,5)
		_print_at(str(_speed),6,214,148,white,336)
		_print_at("km/h",327,211,41,grey,123)
		_panel.draw_rect(Rect2(461,87,155,144),gear_col)
		_print_at(_gear,461,207,122,bg,155)
		_print_at("BRAKE" if _car.is_braking() else "ODO %.1f km" % _distance,15,296,47,grey,610)
		return
	if _car.spec.name == "PANIGALE V4":
		# Racing display: swept tachometer around the gear and speed alongside.
		var center := Vector2(178,188)
		for j in 52:
			var a := -3.63 + j*.083
			var p := Vector2.from_angle(a)
			var color := Color("ff4632") if j > 44 else white
			_panel.draw_line(center+p*123,center+p*151,color if j<52*_revs else Color("364254"),9)
		_print_at(_gear,76,233,136,gear_col,204)
		_print_at("PANIGALE V4",334,58,35,_accent,292)
		_print_at(str(_speed),332,198,133,white,292)
		_print_at("km/h",354,237,36,grey,248)
		_print_at("%d RPM" % rev,18,302,34,grey,313)
		_print_at("ODO %.1f" % _distance,314,302,34,grey,296)
		return
	# Wide TFT with a rising tach ribbon.
	_print_at("S 1000 RR",15,46,39,white,253)
	_print_at("%d RPM" % rev,327,46,37,_accent,293)
	for j in 36:
		var col := Color("ff354c") if j >= 30 else _accent
		var h := 14 + minf(25,j*1.52)
		_panel.draw_rect(Rect2(18+16.8*j,99-h,14,h),col if j<36*_revs else Color("273646"))
	_print_at(str(_speed),22,240,147,white,290)
	_print_at("km/h",296,239,41,grey,134)
	_panel.draw_rect(Rect2(457,115,148,134),gear_col)
	_print_at(_gear,457,227,106,bg,148)
	_panel.draw_line(Vector2(19,261),Vector2(620,261),_accent,3)
	_print_at("ODO  %.1f km" % _distance,20,302,31,grey,329)
	_print_at("BRAKE" if _car.is_braking() else "GEAR",436,302,30,white,187)

