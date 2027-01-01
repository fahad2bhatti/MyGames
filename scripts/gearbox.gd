extends RefCounted
# SIMULATOR on LONG DRIVE: six gears that decide how hard the car pulls. Gear ratios, torque curve, shift time and the rule for
# changing down are from Godot Easy Vehicle Physics (MIT, docs/licenses/godot-easy-vehicle-physics.txt).
# In the best gear for its speed a car pulls as it does without this, so its tuning and top speed stay; in a wrong one it pulls less.

const RATIOS := [3.8, 2.3, 1.7, 1.3, 1.0, 0.8]
const SHIFT := 0.3      # s without pull while the gear changes
const SLUR := 0.6       # of the pull that an automatic keeps meanwhile
const KICK := 0.88      # the gas to the floor takes a lower gear that pulls harder, if the engine turns slower than this there
const PEAK := 0.767     # share of the redline where the engine is strongest
const CLUTCH := 0.43    # the clutch slips below this, so the car can move off
const OVER := 1.1       # no change down that would turn the engine faster than this
const ENGINE_BRAKE := 0.25 # share of the full brake that the closed throttle is worth in first gear at the redline

var manual := false
var gear := 1
var revs := 0.0         # 1 = redline
var _top: float         # m/s
var _cut := 0.0
var _wait := 0.0
var _push := 1.0        # the gas, eased

func _init(top_kmh: float, v: float) -> void:
	_top = top_kmh / 3.6
	while gear < RATIOS.size() and _at(gear, v) > 0.9:
		gear += 1

func _at(g: int, v: float) -> float: # engine speed in that gear
	return maxf(v, 0.0) / _top * RATIOS[g - 1] / RATIOS[-1]

func _force(g: int, v: float) -> float: # at the wheels
	var r := maxf(_at(g, v), CLUTCH)
	var torque := lerpf(0.49, 1.0, sin(r / PEAK * PI * 0.5)) if r < PEAK else lerpf(1.0, 0.76, pow((r - PEAK) / (1.0 - PEAK), 2.0))
	return torque * RATIOS[g - 1] * clampf((1.03 - r) / 0.03, 0.0, 1.0) # the limiter

func share(v: float) -> float: # 0..1 of what the car can do at this speed
	if _cut > 0.0 and manual:
		return 0.0
	var best := 0.001
	for g in range(1, RATIOS.size() + 1):
		best = maxf(best, _force(g, v))
	return _force(gear, v) / best * (SLUR if _cut > 0.0 else 1.0)

func drag(v: float) -> float: # brake of the engine off the gas, share of the full one
	return ENGINE_BRAKE * minf(_at(gear, v), OVER) * RATIOS[gear - 1] / RATIOS[0]

func shift(by: int) -> bool:
	var to := gear + by
	if _cut > 0.0 or to < 1 or to > RATIOS.size() or (by < 0 and revs / RATIOS[gear - 1] * RATIOS[to - 1] > OVER):
		return false
	gear = to
	_cut = SHIFT
	_wait = SHIFT * 2.0
	return true

func step(delta: float, v: float, gas: float) -> void:
	_cut = maxf(_cut - delta, 0.0)
	_wait = maxf(_wait - delta, 0.0)
	_push = lerpf(_push, gas, 1.0 - exp(-3.0 * delta))
	revs = _at(gear, v)
	if manual or _wait > 0.0:
		return
	var up := lerpf(0.5, 0.97, _push)
	if revs > up:
		shift(1)
	elif gear > 1 and (_at(gear - 1, v) < 0.75 * up or (_push > 0.7 and _at(gear - 1, v) < minf(KICK, up * 0.9) and _force(gear - 1, v) > _force(gear, v) * 1.05)):
		shift(-1)
