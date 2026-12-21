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

# ---------------- parameters ----------------
var mass := 90.0              # bike + rider + lance, kg
var wheelbase := 1.05         # L, m
var com_height := 1.10        # h, m
var com_rear := 0.45          # b, CoM distance ahead of rear contact, m
var wheel_radius := 0.34      # m
var gear_ratio := 2.75        # wheel revs per crank rev (e.g. 44/16)
var max_crank_torque := 120.0 # N*m at zero cadence
var max_cadence_rpm := 200.0  # torque falls linearly to zero here
var cda := 0.45               # drag area, m^2
var crr := 0.008              # rolling resistance coefficient
var mu := 0.9                 # tire friction coefficient
var max_brake_decel := 7.0    # m/s^2 at full brake input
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
var fall_angle := deg_to_rad(60.0)

const G := 9.81
const RHO := 1.2

# ---------------- inputs (set before step) ----------------
var in_pedal := 0.0    # 0..1
var in_brake := 0.0    # 0..1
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
var crank_angle := 0.0
var crashed := false
var crash_reason := ""

# ---------------- outputs for display ----------------
var cadence_rpm := 0.0
var lat_accel := 0.0
var rear_lift := false   # braking at the pitch-over limit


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
	crashed = false
	crash_reason = ""


## Sideways hit, as an angular impulse about the ground line (N*m*s, + = pushes right).
## The lance strike will use this later.
func apply_roll_impulse(impulse: float) -> void:
	lean_rate += impulse / (mass * com_height * com_height)


func step(dt: float) -> void:
	if crashed:
		speed = move_toward(speed, 0.0, 6.0 * dt)
		_advance(dt, 0.0)
		return

	# --- rider weight shift (takes time to move) ---
	shift_x = move_toward(shift_x, in_shift_x * max_shift_x, shift_rate * dt)
	shift_y = move_toward(shift_y, in_shift_y * max_shift_y, shift_rate * dt)

	# --- longitudinal: single gear, torque drops with cadence ---
	var crank_omega := speed / wheel_radius / gear_ratio
	var max_crank_omega := max_cadence_rpm * TAU / 60.0
	var torque := in_pedal * max_crank_torque * clampf(1.0 - crank_omega / max_crank_omega, 0.0, 1.0)
	var f_drive := torque / (gear_ratio * wheel_radius)
	var f_drag := 0.0
	if speed > 0.01:
		f_drag = 0.5 * RHO * cda * speed * speed + crr * mass * G
	# braking is limited by grip and by pitching over the front wheel
	var com_to_front := wheelbase - (com_rear + shift_y)
	var brake_limit := minf(mu * G, G * com_to_front / com_height)
	var brake := in_brake * max_brake_decel
	rear_lift = brake > brake_limit
	brake = minf(brake, brake_limit)
	speed = maxf(0.0, speed + ((f_drive - f_drag) / mass - brake) * dt)
	cadence_rpm = crank_omega * 60.0 / TAU if in_pedal > 0.01 else 0.0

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
	var acc := tip / com_height
	acc -= lean_damping * lean_rate
	var foot := 1.0 - smoothstep(0.5, 2.5, speed)   # feet on the ground at walking pace
	acc -= foot * (foot_k * lean + foot_c * lean_rate)
	lean_rate += acc * dt
	lean += lean_rate * dt

	# --- crash checks ---
	if absf(lean) > fall_angle:
		crashed = true
		crash_reason = "Fell over"
	elif speed > 2.0 and absf(lat_accel) > 1.15 * mu * G:
		crashed = true
		crash_reason = "Tires washed out"

	_advance(dt, speed * tan(steer) / wheelbase)


func _advance(dt: float, yaw_rate: float) -> void:
	heading += yaw_rate * dt
	pos_x += speed * sin(heading) * dt
	pos_z -= speed * cos(heading) * dt
	wheel_angle = fmod(wheel_angle + speed / wheel_radius * dt, TAU)
	crank_angle = fmod(crank_angle + speed / wheel_radius / gear_ratio * dt, TAU)
