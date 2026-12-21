extends Node3D
## Milestone 1: builds the practice field, the bike, the camera and the HUD.

const BUMP_IMPULSE := 120.0   # N*m*s, test hit for checking stability

var bike: Bike
var cam: ChaseCamera
var _bump_side := 1.0


func _ready() -> void:
	_build_world()
	bike = Bike.new()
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
			JOY_BUTTON_LEFT_SHOULDER: m.assist = clampf(m.assist - 0.1, 0.0, 1.0)
			JOY_BUTTON_RIGHT_SHOULDER: m.assist = clampf(m.assist + 0.1, 0.0, 1.0)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_R: _reset()
			KEY_B: _bump()
			KEY_M: m.manual_steering = not m.manual_steering
			KEY_BRACKETLEFT: m.assist = clampf(m.assist - 0.1, 0.0, 1.0)
			KEY_BRACKETRIGHT: m.assist = clampf(m.assist + 0.1, 0.0, 1.0)
			KEY_ESCAPE: get_tree().quit()


func _reset() -> void:
	bike.reset()
	cam.snap()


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
