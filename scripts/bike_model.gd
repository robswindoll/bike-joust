class_name BikeModel
extends RefCounted
## Bicycle dynamics model. No engine/scene dependencies: set the inputs,
## call step(dt), read the state. SI units, angles in radians.
##
## Sign conventions (seen from the rider's seat):
##   steer > 0  : handlebar turned right
##   lean  > 0  : bike leaning right
##   heading    : clockwise from "north" (-Z in Godot), so a right turn increases it
##   shift_x > 0: rider's weight moved right;  shift_y > 0: moved forward
##
## Model: kinematic bicycle (yaw from steer angle) + inverted pendulum (lean).
##   h * lean'' = g sin(lean)                    gravity tips the bike over
##              + g (shift_x / h) cos(lean)      rider weight offset
##              - (v^2 / L) tan(steer) cos(lean) centripetal: steering into the lean rights it
##              - (b v / L) steer' cos(lean)     kick from moving the contact patch sideways
##              + (F_right - F_left) w / m       pedal push, w = lateral pedal offset
##
## Drive: each foot works only on its own downstroke. crank_angle = 0 is the
## right pedal at the top, forward rotation positive, so with s = sin(crank_angle):
##   T_right = in_pedal_right * T(cadence) * max(pedal_floor, s)    while s >= 0
##   T_left  = in_pedal_left  * T(cadence) * max(pedal_floor, -s)   while s <  0
## Freewheel: the crank turns (at wheel speed / gear ratio) only while the foot
## whose downstroke it is pushes; otherwise it holds its angle.
##
## Trainer drive (trainer_drive = true): measured rider power replaces the feet.
##   F_drive = min(in_power_w / max(v, 1 m/s), max_crank_torque / (gear_ratio * wheel_radius))
## The crank turns at in_cadence_rpm and there is no pedal roll torque.

# ---------------- parameters ----------------
var mass := 90.0              # bike + rider + lance, kg
var wheelbase := 1.05         # L, m
var com_height := 1.10        # h, m
var com_rear := 0.45          # b, CoM distance ahead of rear contact, m
var wheel_radius := 0.34      # m
var gear_ratio := 2.75        # wheel revs per crank rev (e.g. 44/16)
var max_crank_torque := 120.0 # N*m at zero cadence, crank horizontal
var max_cadence_rpm := 200.0  # torque falls linearly to zero here
var crank_length := 0.17      # m
var pedal_offset := 0.10      # w, pedal centre to bike centre plane, m
var pedal_floor := 0.15       # least fraction of peak torque across a foot's half turn
var crank_start := deg_to_rad(60.0)   # crank angle at start/reset: right pedal past top
var cda := 0.45               # drag area, m^2
var crr := 0.008              # rolling resistance coefficient
var mu := 0.9                 # tire friction coefficient
var max_brake_decel := 7.0    # m/s^2 asked for by either brake at full input
var max_steer := deg_to_rad(35.0)
var max_lean := deg_to_rad(40.0)   # largest lean the assisted rider will ask for
var steer_tau := 0.06         # handlebar response time constant, s
var steer_rate_limit := 6.0   # rad/s
var lean_damping := 0.3       # 1/s
var self_steer_gain := 0.9    # trail effect: steer falls into the lean (manual mode)
var max_shift_x := 0.12       # m
var max_shift_y := 0.15       # m
var shift_rate := 0.6         # m/s
var foot_k := 30.0            # low-speed "feet dabbing" stiffness, 1/s^2
var foot_c := 8.0             # and damping, 1/s
var no_return_angle := deg_to_rad(55.0)   # lean past this is a crash
var washout_margin := 1.15    # crash when lateral accel exceeds this times mu*g

const G := 9.81
const RHO := 1.2

# ---------------- inputs (set before step) ----------------
var in_pedal_left := 0.0    # 0..1 left foot push
var in_pedal_right := 0.0   # 0..1 right foot push
var trainer_drive := false  # drive mode: false = the two pedal inputs, true = measured power
var in_power_w := 0.0       # W, rider power from a smart trainer (trainer drive only)
var in_cadence_rpm := 0.0   # crank rpm from the trainer (trainer drive only)
var in_brake_front := 0.0   # 0..1
var in_brake_rear := 0.0    # 0..1
var in_steer := 0.0    # -1..1  (assisted: lean command; manual: handlebar angle)
var in_shift_x := 0.0  # -1..1
var in_shift_y := 0.0  # -1..1
var assist := 0.7      # 0..1 rider balance skill
var manual_steering := false

# ---------------- state ----------------
var pos_x := 0.0
var pos_z := 0.0
var heading := 0.0
var speed := 0.0
var lean := 0.0
var lean_rate := 0.0
var steer := 0.0
var steer_rate := 0.0
var shift_x := 0.0
var shift_y := 0.0
var wheel_angle := 0.0
var crank_angle := crank_start   # 0 = right pedal at top, forward rotation positive
# A crash only raises these flags and freezes the model at its last state.
# The scene code reads that state and hands the bike and rider to the physics engine.
var crashed := false
var crash_reason := ""
var washed_out := false   # the crash was the tires letting go, not a fall

# ---------------- outputs for display ----------------
var cadence_rpm := 0.0
var lat_accel := 0.0
var yaw_rate := 0.0      # rad/s, + = turning right
var rear_lift := false   # front brake at the pitch-over limit
var rear_skid := false   # rear brake at the rear tire's grip limit
var power_foot := 1      # whose downstroke it is: +1 right, -1 left
var driving := false     # that foot is pushing, so the crank is turning
var foot_torque_left := 0.0    # N*m at the crank
var foot_torque_right := 0.0   # N*m at the crank
var pedal_fight := 0.0   # 0..1, wrong foot pushed alone: the upstroke foot pushes, the other does not


func reset(x := 0.0, z := 0.0, hdg := 0.0) -> void:
	pos_x = x
	pos_z = z
	heading = hdg
	speed = 0.0
	lean = 0.0
	lean_rate = 0.0
	steer = 0.0
	steer_rate = 0.0
	shift_x = 0.0
	shift_y = 0.0
	crank_angle = crank_start
	yaw_rate = 0.0
	lat_accel = 0.0
	cadence_rpm = 0.0
	rear_lift = false
	rear_skid = false
	driving = false
	foot_torque_left = 0.0
	foot_torque_right = 0.0
	pedal_fight = 0.0
	crashed = false
	crash_reason = ""
	washed_out = false


## Sideways hit, as an angular impulse about the ground line (N*m*s, + = pushes right).
## The lance strike will use this later.
func apply_roll_impulse(impulse: float) -> void:
	lean_rate += impulse / (mass * com_height * com_height)


func step(dt: float) -> void:
	if crashed:
		return

	# --- rider weight shift (takes time to move) ---
	shift_x = move_toward(shift_x, in_shift_x * max_shift_x, shift_rate * dt)
	shift_y = move_toward(shift_y, in_shift_y * max_shift_y, shift_rate * dt)

	# --- longitudinal: single gear, one foot at a time, torque drops with cadence ---
	var crank_omega := speed / wheel_radius / gear_ratio   # crank speed with the freewheel engaged
	var max_crank_omega := max_cadence_rpm * TAU / 60.0
	var t_cadence := max_crank_torque * clampf(1.0 - crank_omega / max_crank_omega, 0.0, 1.0)
	var s := sin(crank_angle)
	var f_drive := 0.0
	foot_torque_right = 0.0
	foot_torque_left = 0.0
	if trainer_drive:
		# Measured power at the current speed. Below 1 m/s the force is held at
		# P / (1 m/s), and it never exceeds the pedal model's peak wheel force.
		var f_peak := max_crank_torque / (gear_ratio * wheel_radius)
		f_drive = minf(maxf(in_power_w, 0.0) / maxf(speed, 1.0), f_peak)
		power_foot = 1 if s >= 0.0 else -1
		driving = in_cadence_rpm > 1.0
		pedal_fight = 0.0
		# the cranks follow the rider's real cadence so the legs match
		crank_angle = fposmod(crank_angle + in_cadence_rpm * TAU / 60.0 * dt, TAU)
	elif s >= 0.0:   # right pedal on its way down
		power_foot = 1
		driving = in_pedal_right > 0.01
		foot_torque_right = in_pedal_right * t_cadence * maxf(pedal_floor, s)
		pedal_fight = in_pedal_left * s
	else:          # left pedal on its way down
		power_foot = -1
		driving = in_pedal_left > 0.01
		foot_torque_left = in_pedal_left * t_cadence * maxf(pedal_floor, -s)
		pedal_fight = in_pedal_right * -s
	# pedal_fight: the other foot is pushing on its rising pedal. It is reported for
	# feedback only (rumble, HUD); it does not take anything off the drive torque.
	# Only the wrong foot pushed alone counts: with the right foot driving too
	# (both held, or the overlap when changing feet) there is nothing to flag.
	if not trainer_drive:
		if driving:
			pedal_fight = 0.0
			# freewheel: otherwise the crank holds its angle
			crank_angle = fposmod(crank_angle + crank_omega * dt, TAU)
		f_drive = (foot_torque_right + foot_torque_left) / (gear_ratio * wheel_radius)
	var f_drag := 0.0
	if speed > 0.01:
		f_drag = 0.5 * RHO * cda * speed * speed + crr * mass * G
	# front brake: limited by grip and by pitching over the front wheel
	var com_to_front := wheelbase - (com_rear + shift_y)
	var front_limit := minf(mu * G, G * com_to_front / com_height)
	var front_ask := in_brake_front * max_brake_decel
	rear_lift = speed > 0.1 and front_ask > front_limit
	var a_front := minf(front_ask, front_limit)
	# rear brake: limited by rear tire grip, which falls as braking unloads the rear wheel.
	#   m a_rear <= mu N_rear,  N_rear = m (g (L - b) - (a_front + a_rear) h) / L
	var rear_limit := mu * (G * com_to_front - a_front * com_height) / (wheelbase + mu * com_height)
	rear_limit = maxf(rear_limit, 0.0)
	var rear_ask := in_brake_rear * max_brake_decel
	rear_skid = speed > 0.1 and rear_ask > rear_limit
	var a_rear := minf(rear_ask, rear_limit)
	speed = maxf(0.0, speed + ((f_drive - f_drag) / mass - a_front - a_rear) * dt)
	if trainer_drive:
		cadence_rpm = in_cadence_rpm
	else:
		cadence_rpm = crank_omega * 60.0 / TAU if driving else 0.0

	# --- steering command ---
	var v2 := maxf(speed * speed, 0.25)
	var grip_steer := atan(wheelbase * mu * G / v2)   # steer angle that uses all the grip
	var cmd := 0.0
	if manual_steering:
		# Stick is the handlebar angle. Real-bike behaviour: you must countersteer.
		var lim := minf(max_steer, 0.8 * grip_steer)
		cmd = in_steer * lim + self_steer_gain * lean * smoothstep(1.0, 4.0, speed)
	else:
		# Stick asks for a lean angle; the "rider" steers to get there.
		# Assist sets how quick and well damped that rider is.
		var wn := lerpf(1.5, 5.0, assist)
		var zeta := lerpf(0.35, 1.0, assist)
		var lean_cap := atan(v2 * tan(max_steer) / (wheelbase * G))
		var target := in_steer * minf(max_lean, lean_cap)
		var a := G * sin(lean) + com_height * (wn * wn * (lean - target) + 2.0 * zeta * wn * lean_rate)
		cmd = atan(wheelbase * a / (v2 * maxf(cos(lean), 0.3)))
		cmd = clampf(cmd, -grip_steer, grip_steer)
	cmd = clampf(cmd, -max_steer, max_steer)

	var new_steer := steer + (cmd - steer) * (1.0 - exp(-dt / steer_tau))
	new_steer = steer + clampf(new_steer - steer, -steer_rate_limit * dt, steer_rate_limit * dt)
	steer_rate = (new_steer - steer) / dt
	steer = new_steer

	# --- lean (inverted pendulum) ---
	lat_accel = speed * speed * tan(steer) / wheelbase
	var c := cos(lean)
	var tip := G * sin(lean) + G * (shift_x / com_height) * c - lat_accel * c
	tip -= com_rear * speed * steer_rate * c / wheelbase
	# each pedal push tips the bike toward the pushing foot: roll torque = foot force * w
	tip += (foot_torque_right - foot_torque_left) / crank_length * pedal_offset / (mass * com_height)
	var acc := tip / com_height
	acc -= lean_damping * lean_rate
	var foot := 1.0 - smoothstep(0.5, 2.5, speed)   # feet on the ground at walking pace
	acc -= foot * (foot_k * lean + foot_c * lean_rate)
	lean_rate += acc * dt
	lean += lean_rate * dt

	# --- crash checks ---
	if absf(lean) > no_return_angle:
		crashed = true
		crash_reason = "Fell over"
	elif speed > 2.0 and absf(lat_accel) > washout_margin * mu * G:
		crashed = true
		washed_out = true
		crash_reason = "Tires washed out"

	yaw_rate = speed * tan(steer) / wheelbase
	_advance(dt, yaw_rate)


func _advance(dt: float, yaw_rate: float) -> void:
	heading += yaw_rate * dt
	pos_x += speed * sin(heading) * dt
	pos_z -= speed * cos(heading) * dt
	wheel_angle = fmod(wheel_angle + speed / wheel_radius * dt, TAU)
