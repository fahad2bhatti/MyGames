extends MeshInstance3D
# What an eye sees at speed: the road and the roadside smear along the way they go past, the car (or its cabin) stays sharp.
# Every pixel is moved by its own distance, so the asphalt beside the car runs and a far hill stands still. GRAPHICS HIGH only.
# It is drawn before everything transparent (render_priority): the picture it reads holds only what is solid.

const SHUTTER := 0.024                 # s the eye "exposes": m of road in one smear = speed x this
const FROM := Vector2(50.0, 150.0)     # km/h where it begins and where it is all there
const CODE := """
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, depth_test_disabled, depth_draw_never, cull_disabled;
uniform sampler2D seen : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 go;      // m of the smear, in the world
uniform vec3 eye;     // of the player's camera: every other one (the police take photos) sees a sharp picture
uniform float side;   // which way the smear is read, never over the car: 1 away from the middle, -1 towards it (from inside)
uniform mat4 car;     // from the world into the car's box
uniform vec3 half_box;
const int STEPS = 8;
varying flat mat4 to_box; // from the screen into the car's box
void vertex() {
	POSITION = distance(CAMERA_POSITION_WORLD, eye) < 0.5 ? vec4(VERTEX.xy * 2.0, 1.0, 1.0) : vec4(0.0, 0.0, -1.0, 1.0);
	to_box = car * INV_VIEW_MATRIX * INV_PROJECTION_MATRIX;
}
void fragment() {
	float d = texture(depth, SCREEN_UV).r;
	vec4 p = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, max(d, 0.00001), 1.0);
	p /= p.w;
	vec3 at = (car * INV_VIEW_MATRIX * vec4(p.xyz, 1.0)).xyz;
	float off = length(max(abs(at) - half_box, 0.0)); // m to the car
	if (d <= 0.00001 || off <= 0.0) {
		discard; // the sky, the car
	}
	vec3 way = mat3(VIEW_MATRIX) * go * side;
	way *= way.z < 0.0 ? clamp((p.z + 0.6) / way.z, 0.0, 1.0) : 1.0; // never behind the camera
	vec4 q = PROJECTION_MATRIX * vec4(p.xyz - way, 1.0);
	vec2 smear = q.xy / q.w * 0.5 + 0.5 - SCREEN_UV;
	smear *= min(1.0, 0.09 / max(length(smear), 0.0001)) * smoothstep(0.0, 1.2, off); // no edge on the road around the car
	float grain = fract(52.98 * fract(dot(FRAGCOORD.xy, vec2(0.0671, 0.00584))));
	vec4 sum = vec4(textureLod(seen, SCREEN_UV, 0.0).rgb, 1.0) * 0.001;
	for (int i = 0; i < STEPS; i++) {
		vec2 uv = SCREEN_UV + smear * (float(i) + grain) / float(STEPS);
		vec4 b = to_box * vec4(uv * 2.0 - 1.0, max(textureLod(depth, uv, 0.0).r, 0.00001), 1.0);
		if (any(greaterThan(abs(b.xyz / b.w), half_box))) { // the car leaves no ghost of itself on the road
			sum += vec4(textureLod(seen, uv, 0.0).rgb, 1.0);
		}
	}
	ALBEDO = sum.rgb / sum.a;
}
"""

var _main: Node
var _mat := ShaderMaterial.new()

func _init(main: Node) -> void:
	_main = main
	name = "SpeedBlur"
	mesh = QuadMesh.new() # 1 x 1: the shader spreads it over the screen
	_mat.shader = Shader.new()
	_mat.shader.code = CODE
	_mat.render_priority = Material.RENDER_PRIORITY_MIN
	material_override = _mat
	custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 1 # after main.gd has put the camera in its place
	visible = false

func _process(_delta: float) -> void:
	var car: VehicleBody3D = _main.car
	var share := smoothstep(FROM.x, FROM.y, car.linear_velocity.length() * 3.6)
	visible = share > 0.0
	if not visible:
		return
	var box: AABB = _main.weather.car_box().grow(0.06)
	box = AABB(box.position + Vector3.UP * 0.12, box.size - Vector3.UP * 0.12) # the road is not in it
	var seen := car.get_global_transform_interpolated()
	_mat.set_shader_parameter("go", car.linear_velocity * SHUTTER * share)
	_mat.set_shader_parameter("eye", _main.cam.global_position)
	_mat.set_shader_parameter("side", 1.0 if _main.CAM_MODES[_main.cam_mode] in ["CHASE", "HIGH"] else -1.0)
	_mat.set_shader_parameter("car", (seen * Transform3D(Basis.IDENTITY, box.get_center())).affine_inverse())
	_mat.set_shader_parameter("half_box", box.size * 0.5)
