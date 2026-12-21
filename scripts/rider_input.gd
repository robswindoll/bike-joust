class_name RiderInput
extends RefCounted
## Reads the gamepad (first one connected) and keyboard and fills in the
## model's inputs. An AI rider will later replace this class.

const DEADZONE := 0.12
const BRAKE_RAMP := 0.3   # s for a brake button to reach full braking
var _kb_steer := 0.0
var _kb_shift := 0.0
var _brake_front := 0.0
var _brake_rear := 0.0


func apply(model: BikeModel, dt: float) -> void:
	var pads := Input.get_connected_joypads()
	var pad: int = pads[0] if pads.size() > 0 else -1

	# keyboard steering ramps so a key tap is not a full-lock jerk
	_kb_steer = move_toward(_kb_steer, _key_axis(KEY_A, KEY_D) + _key_axis(KEY_LEFT, KEY_RIGHT), 3.0 * dt)
	_kb_shift = move_toward(_kb_shift, _key_axis(KEY_Q, KEY_E), 4.0 * dt)

	var steer := _kb_steer
	var pedal_left := 1.0 if Input.is_key_pressed(KEY_Z) else 0.0
	var pedal_right := 1.0 if Input.is_key_pressed(KEY_X) else 0.0
	var front_held := Input.is_key_pressed(KEY_SPACE)
	var rear_held := Input.is_key_pressed(KEY_S)
	var shift_x := _kb_shift
	var shift_y := _key_axis(KEY_K, KEY_I)

	if pad >= 0:
		steer += _dz(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X))
		pedal_left = maxf(pedal_left, Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT))
		pedal_right = maxf(pedal_right, Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT))
		front_held = front_held or Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_SHOULDER)
		rear_held = rear_held or Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER)
		shift_x += _dz(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X))
		shift_y += -_dz(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))   # stick up = lean forward

	model.in_steer = clampf(steer, -1.0, 1.0)
	# brake buttons squeeze on over BRAKE_RAMP and let go at once
	_brake_front = move_toward(_brake_front, 1.0, dt / BRAKE_RAMP) if front_held else 0.0
	_brake_rear = move_toward(_brake_rear, 1.0, dt / BRAKE_RAMP) if rear_held else 0.0

	model.in_pedal_left = clampf(pedal_left, 0.0, 1.0)
	model.in_pedal_right = clampf(pedal_right, 0.0, 1.0)
	model.in_brake_front = _brake_front
	model.in_brake_rear = _brake_rear
	model.in_shift_x = clampf(shift_x, -1.0, 1.0)
	model.in_shift_y = clampf(shift_y, -1.0, 1.0)


func _key_axis(neg: Key, pos: Key) -> float:
	return (1.0 if Input.is_key_pressed(pos) else 0.0) - (1.0 if Input.is_key_pressed(neg) else 0.0)


func _dz(v: float) -> float:
	if absf(v) < DEADZONE:
		return 0.0
	return signf(v) * (absf(v) - DEADZONE) / (1.0 - DEADZONE)
