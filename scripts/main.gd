extends Node3D
## Milestone 1: builds the practice field, the bike, the camera and the HUD.

const BUMP_IMPULSE := 120.0   # N*m*s, test hit for checking stability
const SHAKE_AMOUNT := 0.25    # m, camera shake at the first crash impact
const SHAKE_TIME := 0.4       # s

var bike: Bike
var cam: ChaseCamera
var _bump_side := 1.0
var _dust: CPUParticles3D


func _ready() -> void:
	_build_world()
	bike = Bike.new()
	bike.crash_impact.connect(_on_crash_impact)
	add_child(bike)
	cam = ChaseCamera.new()
	cam.target = bike
	add_child(cam)
	cam.snap()
	cam.make_current()
	var hud := Hud.new()
	hud.bike = bike
	add_child(hud)


func _unhandled_input(event: InputEvent) -> void:
	var m := bike.model
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_Y: _reset()
			JOY_BUTTON_B: _bump()
			JOY_BUTTON_X: m.manual_steering = not m.manual_steering
			JOY_BUTTON_DPAD_LEFT: m.assist = clampf(m.assist - 0.1, 0.0, 1.0)
			JOY_BUTTON_DPAD_RIGHT: m.assist = clampf(m.assist + 0.1, 0.0, 1.0)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_R: _reset()
			KEY_B: _bump()
			KEY_M: m.manual_steering = not m.manual_steering
			KEY_T: m.trainer_drive = not m.trainer_drive   # smart trainer / gamepad pedals
			KEY_BRACKETLEFT: m.assist = clampf(m.assist - 0.1, 0.0, 1.0)
			KEY_BRACKETRIGHT: m.assist = clampf(m.assist + 0.1, 0.0, 1.0)
			KEY_ESCAPE: get_tree().quit()


func _reset() -> void:
	bike.reset()   # also removes the crash bodies
	if is_instance_valid(_dust):
		_dust.queue_free()
	cam.snap()


func _on_crash_impact(at: Vector3) -> void:
	cam.shake(SHAKE_AMOUNT, SHAKE_TIME)
	_dust_puff(at)


## One burst of dust-coloured billboards that drift up and fade.
func _dust_puff(at: Vector3) -> void:
	if is_instance_valid(_dust):
		_dust.queue_free()
	var p := CPUParticles3D.new()
	p.position = at + Vector3.UP * 0.15
	p.one_shot = true
	p.amount = 60
	p.lifetime = 1.2
	p.explosiveness = 0.95
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.3
	p.direction = Vector3.UP
	p.spread = 75.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.5
	p.gravity = Vector3(0, -1.5, 0)
	p.damping_min = 1.5
	p.damping_max = 2.5
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = fade
	var quad := QuadMesh.new()
	quad.size = Vector2(0.5, 0.5)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.62, 0.45, 0.35)
	# round, soft-edged blob instead of a hard square
	var blob := GradientTexture2D.new()
	blob.fill = GradientTexture2D.FILL_RADIAL
	blob.fill_from = Vector2(0.5, 0.5)
	blob.fill_to = Vector2(1.0, 0.5)
	var soft := Gradient.new()
	soft.set_color(0, Color(1, 1, 1, 1))
	soft.set_color(1, Color(1, 1, 1, 0))
	blob.gradient = soft
	mat.albedo_texture = blob
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true   # lets the colour ramp fade the puff out
	quad.material = mat
	p.mesh = quad
	add_child(p)
	p.emitting = true
	_dust = p
	get_tree().create_timer(3.0).timeout.connect(p.queue_free)


func _bump() -> void:
	# alternate sides so repeated presses test both directions
	bike.model.apply_roll_impulse(BUMP_IMPULSE * _bump_side)
	_bump_side = -_bump_side


# ---------------------------------------------------------------- world
func _build_world() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	add_child(sun)

	var env := Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# ground with a 5 m grid so speed and turning are easy to judge
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2000, 2000)
	ground.mesh = plane
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 c = wp.xz / 5.0;
	vec2 g = abs(fract(c - 0.5) - 0.5) / fwidth(c);
	float line = 1.0 - min(min(g.x, g.y), 1.0);
	ALBEDO = mix(vec3(0.20, 0.40, 0.18), vec3(0.85), line * 0.55);
	ROUGHNESS = 0.95;
}
"""
	var gm := ShaderMaterial.new()
	gm.shader = sh
	ground.material_override = gm
	add_child(ground)

	# ground collider for the crash bodies: a thick slab with its top at y = 0.
	# Friction 1 and bounce 0 here leave both to each body's own material.
	var floor_body := StaticBody3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(2000, 10, 2000)
	var slab_shape := CollisionShape3D.new()
	slab_shape.shape = slab
	slab_shape.position = Vector3(0, -5, 0)
	floor_body.add_child(slab_shape)
	var floor_mat := PhysicsMaterial.new()
	floor_mat.friction = 1.0
	floor_mat.bounce = 0.0
	floor_body.physics_material_override = floor_mat
	add_child(floor_body)

	# tilt barrier: ride down either side of it (no collision yet)
	_block(Vector3(0.15, 0.9, 80.0), Vector3(-2.0, 0.45, -70.0), Color(0.9, 0.9, 0.85))
	for i in 9:
		_block(Vector3(0.2, 1.3, 0.2), Vector3(-2.0, 0.65, -30.0 - i * 10.0), Color(0.75, 0.1, 0.1))

	# slalom cones off to the right
	for i in 10:
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.2
		cm.height = 0.6
		cone.mesh = cm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.45, 0.05)
		cone.material_override = mat
		cone.position = Vector3(12.0, 0.3, -15.0 - i * 8.0)
		add_child(cone)


func _block(size: Vector3, at: Vector3, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mi.material_override = mat
	mi.position = at
	add_child(mi)
