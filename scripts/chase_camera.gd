class_name ChaseCamera
extends Camera3D
## Follows the bike from behind, offset to the right (the future lance side).
## Uses heading only, so the view does not roll when the bike leans.

var target: Bike
var back := 5.5
var side := 1.2
var height := 2.4
var smoothing := 5.0


func _ready() -> void:
	top_level = true
	fov = 70.0
	far = 1500.0


func snap() -> void:
	global_position = _goal()
	_aim()


func _process(dt: float) -> void:
	if target == null:
		return
	global_position = global_position.lerp(_goal(), 1.0 - exp(-smoothing * dt))
	_aim()


func _goal() -> Vector3:
	var h := target.model.heading
	var fwd := Vector3(sin(h), 0.0, -cos(h))
	var right := Vector3(cos(h), 0.0, sin(h))
	return target.global_position - fwd * back + right * side + Vector3.UP * height


func _aim() -> void:
	var h := target.model.heading
	var fwd := Vector3(sin(h), 0.0, -cos(h))
	look_at(target.global_position + Vector3.UP * 1.0 + fwd * 3.0, Vector3.UP)
