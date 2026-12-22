class_name RiderInput
extends RefCounted
## Reads the gamepad (first one connected) and keyboard and fills in the
## model's inputs. An AI rider will later replace this class.
##
## Two drive modes, chosen by model.trainer_drive:
##   gamepad pedals  LT/RT are the feet, LB/RB the brakes
##   smart trainer   power and cadence come from a TrainerLink; LT/RT become
##                   analog front/rear brakes and LB/RB still brake too

const DEADZONE := 0.12
const BRAKE_RAMP := 0.3   # s for a brake button to reach full braking
const FIGHT_THRESHOLD := 0.05   # model.pedal_fight above this counts as out of sequence
const RUMBLE_STRENGTH := 0.8    # motor level (0..1) at full pedal fight
const RUMBLE_REFRESH := 0.05    # s between updates sent to the pad
const TRAINER_RETRY := 1.0      # s between attempts to open the trainer port

var trainer := TrainerLink.new()   # listens only while trainer mode is on
var _trainer_wait := 0.0
var _kb_steer := 0.0
var _kb_shift := 0.0
var _brake_front := 0.0
var _brake_rear := 0.0
var _pad := -1              # gamepad in use, -1 if none
var _rumbling := false
var _rumble_wait := 0.0     # s until the next rumble update


func apply(model: BikeModel, dt: float) -> void:
	var pads := Input.get_connected_joypads()
	var pad: int = pads[0] if pads.size() > 0 else -1
	_pad = pad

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
	var trigger_left := 0.0
	var trigger_right := 0.0

	if pad >= 0:
		steer += _dz(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X))
		trigger_left = Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT)
		trigger_right = Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT)
		front_held = front_held or Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_SHOULDER)
		rear_held = rear_held or Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER)
		shift_x += _dz(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X))
		shift_y += -_dz(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))   # stick up = lean forward

	model.in_steer = clampf(steer, -1.0, 1.0)
	# brake buttons squeeze on over BRAKE_RAMP and let go at once
	_brake_front = move_toward(_brake_front, 1.0, dt / BRAKE_RAMP) if front_held else 0.0
	_brake_rear = move_toward(_brake_rear, 1.0, dt / BRAKE_RAMP) if rear_held else 0.0

	if model.trainer_drive:
		# the trainer does the pedalling, so the triggers are analog brakes
		_poll_trainer(dt)
		model.in_power_w = trainer.power_w
		model.in_cadence_rpm = trainer.cadence_rpm
		model.in_pedal_left = 0.0
		model.in_pedal_right = 0.0
		model.in_brake_front = clampf(maxf(_brake_front, trigger_left), 0.0, 1.0)
		model.in_brake_rear = clampf(maxf(_brake_rear, trigger_right), 0.0, 1.0)
	else:
		if trainer.listening or trainer.bind_failed:
			trainer.close()
		model.in_power_w = 0.0
		model.in_cadence_rpm = 0.0
		model.in_pedal_left = clampf(maxf(pedal_left, trigger_left), 0.0, 1.0)
		model.in_pedal_right = clampf(maxf(pedal_right, trigger_right), 0.0, 1.0)
		model.in_brake_front = _brake_front
		model.in_brake_rear = _brake_rear
	model.in_shift_x = clampf(shift_x, -1.0, 1.0)
	model.in_shift_y = clampf(shift_y, -1.0, 1.0)


## Call after model.step(). Rumbles the pad while only the wrong foot pushes (the
## one on its upstroke), i.e. the pedalling is out of sequence. The buzz is on the side of the foot at
## fault: left grip (the pad's heavy motor) for the left foot, right grip (light
## motor) for the right.
func feedback(model: BikeModel, dt: float) -> void:
	if _pad < 0:
		return
	if model.crashed or model.pedal_fight < FIGHT_THRESHOLD:
		if _rumbling:
			Input.stop_joy_vibration(_pad)
			_rumbling = false
			_rumble_wait = 0.0
		return
	_rumble_wait -= dt
	if _rumble_wait > 0.0:
		return
	_rumble_wait = RUMBLE_REFRESH
	_rumbling = true
	var level := clampf(model.pedal_fight * RUMBLE_STRENGTH, 0.0, 1.0)
	# power_foot is the foot allowed to push, so the other one is at fault.
	# start_joy_vibration(pad, light/right motor, heavy/left motor, seconds)
	if model.power_foot > 0:
		Input.start_joy_vibration(_pad, 0.0, level, 3.0 * RUMBLE_REFRESH)
	else:
		Input.start_joy_vibration(_pad, level, 0.0, 3.0 * RUMBLE_REFRESH)


## Opens the trainer port if needed (retrying now and then if it is busy) and
## reads whatever has arrived.
func _poll_trainer(dt: float) -> void:
	if not trainer.listening:
		_trainer_wait -= dt
		if _trainer_wait <= 0.0:
			_trainer_wait = TRAINER_RETRY
			trainer.open()
	trainer.poll()


func _key_axis(neg: Key, pos: Key) -> float:
	return (1.0 if Input.is_key_pressed(pos) else 0.0) - (1.0 if Input.is_key_pressed(neg) else 0.0)


func _dz(v: float) -> float:
	if absf(v) < DEADZONE:
		return 0.0
	return signf(v) * (absf(v) - DEADZONE) / (1.0 - DEADZONE)
