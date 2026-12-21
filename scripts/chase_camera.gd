class_name ChaseCamera
extends Camera3D
## Follows the bike from behind, offset to the right (the future lance side).
## Uses heading only, so the view does not roll when the bike leans.
## After a crash it follows the rider's body from further back.

var target: Bike
var back := 5.5          # m behind the bike
var side := 1.2          # m to the right
var height := 2.4        # m above the ground
var smoothing := 5.0     # 1/s
var crash_back := 7.5    # m behind the rider's body after a crash

var _look := Vector3.ZERO   # smoothed point the camera aims at
var _shake_amount := 0.0    # m
var _shake_time := 0.0      # s, full length of the current shake
var _shake_left := 0.0      # s remaining


func _ready() -> void:
	top_level = true
	fov = 70.0
	far = 1500.0


## Jump straight to the follow position (start and reset).
func snap() -> void:
	_shake_left = 0.0
	h_offset = 0.0
	v_offset = 0.0
	global_position = _goal()
	_look = _look_goal()
	look_at(_look, Vector3.UP)


## Shake the view by up to amount metres, dying away over duration seconds.
func shake(amount: float, duration: float) -> void:
	_shake_amount = amount
	_shake_time = duration
	_shake_left = duration


func _process(dt: float) -> void:
	if target == null:
		return
	var k := 1.0 - exp(-smoothing * dt)
	global_position = global_position.lerp(_goal(), k)
	_look = _look.lerp(_look_goal(), k)
	look_at(_look, Vector3.UP)

	# shake moves the picture (frame offsets), not the camera's follow position
	if _shake_left > 0.0:
		_shake_left = maxf(_shake_left - dt, 0.0)
		var a := _shake_amount * _shake_left / _shake_time
		h_offset = randf_range(-a, a)
		v_offset = randf_range(-a, a)


## The model freezes at the crash, so its heading stays the direction of travel.
func _forward() -> Vector3:
	var h := target.model.heading
	return Vector3(sin(h), 0.0, -cos(h))


func _goal() -> Vector3:
	var fwd := _forward()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	if target.rider_body != null:
		var c := target.rider_centre()
		return Vector3(c.x, 0.0, c.z) - fwd * crash_back + right * side + Vector3.UP * height
	return target.global_position - fwd * back + right * side + Vector3.UP * height


func _look_goal() -> Vector3:
	if target.rider_body != null:
		return target.rider_centre()
	return target.global_position + Vector3.UP * 1.0 + _forward() * 3.0
