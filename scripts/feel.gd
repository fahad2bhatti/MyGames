extends RefCounted
# What the driver feels of the car: its weight on the springs, the road under it, a knock at every gear, the tyres near
# their limit, and the phone's vibration. Only drawn, heard and felt in the hand: the physics know nothing of it, so no
# car steers, grips or stops differently.

const Settings := preload("res://scripts/settings.gd")
const DIVE := deg_to_rad(1.0) # nose down per g of braking, tail down per g of pull, for a car with BASE's springs; softer ones give more
const DIVE_MAX := deg_to_rad(1.6)
const SPRING := 90.0          # 1/s^2: 1.5 swings a second...
const DAMP := 7.0             # ...that die away after one or two
const ASPHALT := 0.006        # m the road goes up and down...
const DIRT := 0.022           # ...and beside it
const JOINT := Vector2(60.0, 200.0) # m from one patch or joint in the asphalt to the next

signal joint(strength: float) # a wheel has gone over one

var g := Vector3.ZERO         # the car's own acceleration in g, eased: x to the left, z forwards
var pose := Vector3.ZERO      # of the drawn body: x pitch (+ = nose down), y height, z roll
var strain := 0.0             # 0..1: how near the tyres are to letting go
var _pose_v := Vector3.ZERO
var _was := Vector3.ZERO
var _way := 0.0
var _next := JOINT.y
var _air := 0.0
var _pulse := 0.0

func update(car: VehicleBody3D, delta: float) -> void:
	var speed := car.linear_velocity.length()
	var push := car.global_basis.inverse() * (car.linear_velocity - _was) / delta / 9.8
	_was = car.linear_velocity
	g = g.lerp(push.clampf(-1.6, 1.6), 1.0 - exp(-12.0 * delta)) # a crash or a restart is no longer a push
	var down := false
	for w: VehicleWheel3D in car._hub_y:
		down = down or w.is_in_contact()
	if down and _air > 0.2:
		_pose_v.y -= minf(_air, 0.6) * 0.5
		buzz(45, minf(0.3 + _air, 1.0))
	_air = 0.0 if down else _air + delta
	var soft: float = 70.0 / car.spec.spring * (0.45 if car.spec.style == "F1" else 1.0) # its floor nearly touches the road
	var to := Vector3(clampf(-g.z * DIVE * soft, -DIVE_MAX, DIVE_MAX), 0.0, 0.0)
	to.y = absf(to.x) * 0.7 # it tips about a point near the end that goes down: MUSCLE GT's nose touched the road on the brakes at 180 km/h
	if down:
		_way += speed * delta
		var rough := lerpf(DIRT, ASPHALT, smoothstep(0.7, 1.0, car._grip)) * smoothstep(0.0, 6.0, speed)
		var half: float = car._wheelbase * 0.5
		var front := Vector2(_road(_way + half, 0.0), _road(_way + half, 1.7)) # left and right wheel
		var rear := Vector2(_road(_way - half, 0.0), _road(_way - half, 1.7))
		to += rough * Vector3((rear.x + rear.y - front.x - front.y) * 0.25 / half, (front.x + front.y + rear.x + rear.y) * 0.25, (front.y + rear.y - front.x - rear.x) * 0.3)
		if _way > _next:
			_next = _way + randf_range(JOINT.x, JOINT.y)
			if car._grip > 0.95 and speed > 6.0:
				var hard := clampf(speed / 40.0, 0.3, 1.0)
				_pose_v += Vector3(-0.03, 0.09, 0.0) * hard
				joint.emit(hard)
				buzz(12, 0.3 * hard)
	_pose_v += ((to - pose) * SPRING - _pose_v * DAMP) * minf(delta, 0.04)
	pose += _pose_v * minf(delta, 0.04)
	var most: float = car.spec.grip_front * (1.0 + car.spec.downforce * speed * speed / car.mass / 9.8) # g in a bend
	var used := absf(car.angular_velocity.dot(car.global_basis.y)) * speed / 9.8 / most
	strain = move_toward(strain, smoothstep(0.7, 0.95, used) if down and car._grip > 0.95 and speed > 12.0 else 0.0, delta * 2.5) # a tap of the steering stays quiet
	_shiver(car, speed, down, delta)

func _road(at: float, side: float) -> float: # -1..1, waves of 15, 7 and 4 m
	return 0.5 * sin(at * 0.42 + side) + 0.3 * sin(at * 0.93 + side * 2.1 + 1.0) + 0.2 * sin(at * 1.71 + side * 4.0)

func shift() -> void: # the pull stops for a moment
	_pose_v.x += 0.075
	buzz(18, 0.4)

func hit(power: float) -> void: # power: m/s into the rail
	buzz(int(clampf(power * 14.0, 40.0, 180.0)), clampf(power / 10.0, 0.4, 1.0))

# What goes on for a while comes as pulses: scraping, loose ground, the anti-lock brake, tyres at their limit.
func _shiver(car: VehicleBody3D, speed: float, down: bool, delta: float) -> void:
	_pulse -= delta
	if _pulse > 0.0 or not down or speed < 4.0:
		return
	_pulse = 0.09
	if car.rail_contact:
		buzz(30, 0.6)
	elif car._grip < 0.95:
		buzz(14, clampf(speed / 60.0, 0.15, 0.4))
	elif car.is_braking() and g.z < -0.5 and speed > 10.0:
		buzz(14, 0.25)
	elif strain > 0.6:
		buzz(12, 0.15 * strain)

static var felt := 0.0   # the last strength, for the test
static var _until := 0   # ms: a weaker one does not cut a stronger one short
static func buzz(ms: int, strength: float) -> void:
	var now := Time.get_ticks_msec()
	if not Settings.vibration() or (now < _until and strength <= felt):
		return
	felt = strength
	_until = now + ms
	Input.vibrate_handheld(ms, strength)
