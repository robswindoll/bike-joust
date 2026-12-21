class_name RiderInput
extends RefCounted
## Reads the gamepad (first one connected) and keyboard and fills in the
## model's inputs. An AI rider will later replace this class.

const DEADZONE := 0.12
var _kb_steer := 0.0
var _kb_shift := 0.0


func apply(model: BikeModel, dt: float) -> void:
	var pads := Input.get_connected_joypads()
	var pad: int = pads[0] if pads.size() > 0 else -1

	# keyboard steering ramps so a key tap is not a full-lock jerk
	_kb_steer = move_toward(_kb_steer, _key_axis(KEY_A, KEY_D) + _key_axis(KEY_LEFT, KEY_RIGHT), 3.0 * dt)
	_kb_shift = move_toward(_kb_shift, _key_axis(KEY_Q, KEY_E), 4.0 * dt)

	var steer := _kb_steer
	var pedal := 1.0 if (Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)) else 0.0
	var braking := Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
	braking = braking or Input.is_key_pressed(KEY_SPACE)
	var brake := 1.0 if braking else 0.0
	var shift_x := _kb_shift
	var shift_y := _key_axis(KEY_K, KEY_I)

	if pad >= 0:
		steer += _dz(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X))
		pedal = maxf(pedal, Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT))
		brake = maxf(brake, Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT))
		shift_x += _dz(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X))
		shift_y += -_dz(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))   # stick up = lean forward

	model.in_steer = clampf(steer, -1.0, 1.0)
	model.in_pedal = clampf(pedal, 0.0, 1.0)
	model.in_brake = clampf(brake, 0.0, 1.0)
	model.in_shift_x = clampf(shift_x, -1.0, 1.0)
	model.in_shift_y = clampf(shift_y, -1.0, 1.0)


func _key_axis(neg: Key, pos: Key) -> float:
	return (1.0 if Input.is_key_pressed(pos) else 0.0) - (1.0 if Input.is_key_pressed(neg) else 0.0)


func _dz(v: float) -> float:
	if absf(v) < DEADZONE:
		return 0.0
	return signf(v) * (absf(v) - DEADZONE) / (1.0 - DEADZONE)
