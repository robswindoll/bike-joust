class_name Bike
extends Node3D
## Owns a BikeModel, feeds it input every physics tick, and poses a
## placeholder bike + rider from the model state.

var model := BikeModel.new()
var input := RiderInput.new()

var _rear_wheel: Node3D
var _front_wheel: Node3D
var _fork: Node3D
var _rider: Node3D


func _ready() -> void:
	_build_visuals()


func _physics_process(dt: float) -> void:
	input.apply(model, dt)
	model.step(dt)

	position = Vector3(model.pos_x, 0.0, model.pos_z)
	# yaw about the vertical, then roll about the ground contact line
	basis = Basis(Vector3.UP, -model.heading) * Basis(Vector3.BACK, -model.lean)
	_fork.rotation.y = -model.steer
	_rear_wheel.rotation.x = -model.wheel_angle
	_front_wheel.rotation.x = -model.wheel_angle
	_rider.position = Vector3(model.shift_x, 0.0, 0.15 - model.shift_y)


func reset() -> void:
	model.reset()


# ---------------------------------------------------------------- visuals
func _build_visuals() -> void:
	var half := model.wheelbase * 0.5
	var r := model.wheel_radius
	var frame_col := Color(0.8, 0.15, 0.12)
	var dark := Color(0.08, 0.08, 0.08)
	var steel := Color(0.7, 0.7, 0.72)

	# frame: top tube, seat tube, saddle
	_box(self, Vector3(0.04, 0.05, model.wheelbase * 0.8), Vector3(0, 0.78, 0.02), frame_col)
	_box(self, Vector3(0.04, 0.62, 0.04), Vector3(0, 0.62, 0.22), frame_col)
	_box(self, Vector3(0.04, 0.04, 0.5), Vector3(0, 0.36, 0.3), frame_col)
	_box(self, Vector3(0.14, 0.04, 0.26), Vector3(0, 0.95, 0.22), dark)

	_rear_wheel = _wheel(self, Vector3(0, r, half), dark, steel)

	# fork assembly turns with the steer angle
	_fork = Node3D.new()
	_fork.position = Vector3(0, 0, -half)
	add_child(_fork)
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


func _mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.6
	return m
