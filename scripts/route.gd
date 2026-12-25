extends Node3D
# A road as a row of points, for what stands beside it (roadside.gd): the highway and FALCON PASS count in metres, this gives
# them what the ring road has in valley.gd and the northern road in north.gd.

const RAIL := 6.4 # m from the middle to the rail of the northern road, by which roadside.gd counts

var _main: Node
var at := PackedVector3Array()
var left := PackedVector2Array()
var rail: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()] # m from the middle to this road's rail: left, right

func add(p: Vector3, to_left: Vector2, rails: Array[float]) -> void:
	at.append(p)
	left.append(to_left)
	for side in 2:
		rail[side].append(rails[side])

func _left(i: int) -> Vector2:
	return left[clampi(i, 0, at.size() - 1)]

func on(i: int, off: float, up := 0.0) -> Vector3: # off m to the left of the middle of the road
	var l := _left(i) * off
	return at[clampi(i, 0, at.size() - 1)] + Vector3(l.x, up, l.y)

func point(i: int, off: float, up := 0.0) -> Vector3: # the same, but what stands beside the road keeps its distance from the rail
	return on(i, off + signf(off) * (rail[int(off < 0.0)][clampi(i, 0, at.size() - 1)] - RAIL) if absf(off) >= 5.0 else off, up)

func ground(p: Vector3) -> float:
	return (_main.own if _main.own else _main.valley).ground(p)
