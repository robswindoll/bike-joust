class_name Bike
extends Node3D
## Owns a BikeModel, feeds it input every physics tick, and poses a
## placeholder bike + rider from the model state.

# ---------------- rider and drivetrain geometry ----------------
# Bike frame: origin on the ground between the wheels, +Y up, -Z forward, +X right.
const BB_POS := Vector3(0.0, 0.31, 0.12)    # bottom bracket (crank axle), m
const HIP_POS := Vector3(0.0, 0.98, 0.07)   # hip centre in the rider node's frame, m
const HIP_HALF_WIDTH := 0.10                # m
const FOOT_LIFT := 0.03                     # ankle height above the pedal centre, m
# Leg segments: hip to the far side of the pedal circle is 0.85 m with the rider
# centred, so 0.88 m of leg is nearly straight (about 150 deg at the knee) at the
# bottom of the stroke and still reaches with the weight shifted fully back.
const THIGH_LEN := 0.44                     # m
const SHIN_LEN := 0.44                      # m
const THIGH_RADIUS := 0.065                 # m
const SHIN_RADIUS := 0.05                   # m

var model := BikeModel.new()
var input := RiderInput.new()

var _bike_vis: Node3D     # frame, wheels, fork, crank and pedals
var _rear_wheel: Node3D
var _front_wheel: Node3D
var _fork: Node3D
var _crank: Node3D
var _pedal_r: Node3D
var _pedal_l: Node3D
var _rider: Node3D        # torso and head; moves with the weight shift
var _legs: Node3D         # thighs and shins, posed in the bike frame
var _thigh_r: Node3D
var _shin_r: Node3D
var _thigh_l: Node3D
var _shin_l: Node3D


func _ready() -> void:
	_build_visuals()
	_update_pose()


func _physics_process(dt: float) -> void:
	input.apply(model, dt)
	model.step(dt)
	_update_pose()


func reset() -> void:
	model.reset()
	_update_pose()


## Places every part from the model state.
func _update_pose() -> void:
	position = Vector3(model.pos_x, 0.0, model.pos_z)
	# yaw about the vertical, then roll about the ground contact line
	basis = Basis(Vector3.UP, -model.heading) * Basis(Vector3.BACK, -model.lean)
	_fork.rotation.y = -model.steer
	_rear_wheel.rotation.x = -model.wheel_angle
	_front_wheel.rotation.x = -model.wheel_angle
	_rider.position = Vector3(model.shift_x, 0.0, 0.15 - model.shift_y)

	# crank_angle = 0 puts the right pedal at the top; forward rotation carries it
	# toward the front wheel (-Z), the same sense as the wheels.
	_crank.rotation.x = -model.crank_angle
	var c := model.crank_length
	var arm := Vector3(0.0, c * cos(model.crank_angle), -c * sin(model.crank_angle))
	var side := Vector3(model.pedal_offset, 0.0, 0.0)
	_pedal_r.position = BB_POS + side + arm   # pedals stay level, so they are not
	_pedal_l.position = BB_POS - side - arm   # children of the rotating crank

	var hip := _rider.position + HIP_POS
	var hip_side := Vector3(HIP_HALF_WIDTH, 0.0, 0.0)
	var ankle := Vector3(0.0, FOOT_LIFT, 0.0)
	_pose_leg(_thigh_r, _shin_r, hip + hip_side, _pedal_r.position + ankle)
	_pose_leg(_thigh_l, _shin_l, hip - hip_side, _pedal_l.position + ankle)


## Two-link inverse kinematics: hip and foot are given, the knee goes forward.
func _pose_leg(thigh: Node3D, shin: Node3D, hip: Vector3, foot: Vector3) -> void:
	var d := foot - hip
	var dist := clampf(d.length(), 0.05, THIGH_LEN + SHIN_LEN - 0.001)
	var dir := d.normalized()
	# distance along hip->foot to the point below the knee, then the knee's offset from that line
	var along := (THIGH_LEN * THIGH_LEN - SHIN_LEN * SHIN_LEN + dist * dist) / (2.0 * dist)
	var out := sqrt(maxf(THIGH_LEN * THIGH_LEN - along * along, 0.0))
	var fwd := Vector3.FORWARD
	var bend := (fwd - dir * fwd.dot(dir)).normalized()   # forward, squared up to the leg line
	var knee := hip + dir * along + bend * out
	_span(thigh, hip, knee)
	_span(shin, knee, foot)


## Lays a capsule (long axis = its local Y) from a to b.
func _span(seg: Node3D, a: Vector3, b: Vector3) -> void:
	var y := (b - a).normalized()
	var z := Vector3.RIGHT.cross(y).normalized()
	seg.transform = Transform3D(Basis(y.cross(z), y, z), (a + b) * 0.5)


# ---------------------------------------------------------------- visuals
func _build_visuals() -> void:
	var half := model.wheelbase * 0.5
	var r := model.wheel_radius
	var frame_col := Color(0.8, 0.15, 0.12)
	var dark := Color(0.08, 0.08, 0.08)
	var steel := Color(0.7, 0.7, 0.72)
	var trousers := Color(0.2, 0.2, 0.25)

	_bike_vis = Node3D.new()
	add_child(_bike_vis)

	# frame: top tube, seat tube, saddle
	_box(_bike_vis, Vector3(0.04, 0.05, model.wheelbase * 0.8), Vector3(0, 0.78, 0.02), frame_col)
	_box(_bike_vis, Vector3(0.04, 0.62, 0.04), Vector3(0, 0.62, 0.22), frame_col)
	_box(_bike_vis, Vector3(0.04, 0.04, 0.5), Vector3(0, 0.36, 0.3), frame_col)
	_box(_bike_vis, Vector3(0.14, 0.04, 0.26), Vector3(0, 0.95, 0.22), dark)

	_rear_wheel = _wheel(_bike_vis, Vector3(0, r, half), dark, steel)

	# bottom bracket axle and crank arms turn with the crank angle
	var c := model.crank_length
	var w := model.pedal_offset
	_crank = Node3D.new()
	_crank.position = BB_POS
	_bike_vis.add_child(_crank)
	_box(_crank, Vector3(2.0 * w - 0.08, 0.04, 0.04), Vector3.ZERO, steel)
	_box(_crank, Vector3(0.02, c, 0.03), Vector3(w - 0.05, c * 0.5, 0), steel)     # right arm
	_box(_crank, Vector3(0.02, c, 0.03), Vector3(-w + 0.05, -c * 0.5, 0), steel)   # left arm
	_pedal_r = _box(_bike_vis, Vector3(0.09, 0.02, 0.07), Vector3.ZERO, dark)
	_pedal_l = _box(_bike_vis, Vector3(0.09, 0.02, 0.07), Vector3.ZERO, dark)

	# legs: posed every tick by _update_pose()
	_legs = Node3D.new()
	add_child(_legs)
	_thigh_r = _capsule(_legs, THIGH_RADIUS, THIGH_LEN, trousers)
	_shin_r = _capsule(_legs, SHIN_RADIUS, SHIN_LEN, trousers)
	_thigh_l = _capsule(_legs, THIGH_RADIUS, THIGH_LEN, trousers)
	_shin_l = _capsule(_legs, SHIN_RADIUS, SHIN_LEN, trousers)

	# fork assembly turns with the steer angle
	_fork = Node3D.new()
	_fork.position = Vector3(0, 0, -half)
	_bike_vis.add_child(_fork)
	_box(_fork, Vector3(0.04, 0.72, 0.04), Vector3(0, r + 0.36, 0), steel)
	_box(_fork, Vector3(0.52, 0.03, 0.03), Vector3(0, r + 0.72, 0), dark)
	_front_wheel = _wheel(_fork, Vector3(0, r, 0), dark, steel)

	# rider: moves with weight shift
	_rider = Node3D.new()
	add_child(_rider)
	var torso := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.16
	cap.height = 0.72
	torso.mesh = cap
	torso.material_override = _mat(Color(0.15, 0.3, 0.7))
	torso.position = Vector3(0, 1.32, -0.1)
	torso.rotation.x = deg_to_rad(-25.0)
	_rider.add_child(torso)
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.12
	sph.height = 0.24
	head.mesh = sph
	head.material_override = _mat(Color(0.85, 0.85, 0.88))
	head.position = Vector3(0, 1.78, -0.28)
	_rider.add_child(head)


func _wheel(parent: Node3D, at: Vector3, tire: Color, spoke: Color) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = at
	parent.add_child(pivot)
	var r := model.wheel_radius
	var rim := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = r - 0.05
	torus.outer_radius = r
	rim.mesh = torus
	rim.material_override = _mat(tire)
	rim.rotation.z = PI / 2.0
	pivot.add_child(rim)
	for i in 3:   # spokes, so wheel spin is visible
		var s := _box(pivot, Vector3(0.015, 2.0 * r - 0.06, 0.015), Vector3.ZERO, spoke)
		s.rotation.x = i * PI / 3.0
	return pivot


func _box(parent: Node3D, size: Vector3, at: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(col)
	mi.position = at
	parent.add_child(mi)
	return mi


## A limb segment of the given joint-to-joint length, rounded past each joint.
func _capsule(parent: Node3D, radius: float, length: float, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = radius
	cap.height = length + 2.0 * radius
	mi.mesh = cap
	mi.material_override = _mat(col)
	parent.add_child(mi)
	return mi


func _mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.6
	return m
