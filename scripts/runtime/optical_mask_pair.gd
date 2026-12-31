extends RefCounted

# A selected pair references the registry's immutable commands. Only the
# registry advances time. Every receiver sees the same sampled pose.
var first_index: int
var second_index: int
var first: Dictionary
var second: Dictionary
var texture_a: Texture2D
var texture_b: Texture2D
var materials: Array[ShaderMaterial] = []
var pose := Vector4(1,0,1,0)
var last_sample := -1

func _init(a: Dictionary, b: Dictionary, ta: Texture2D, tb: Texture2D) -> void:
	first = a
	second = b
	texture_a = ta
	texture_b = tb

static func radians_at(command: Dictionary, now: int) -> float:
	if command.is_empty(): return 0.0
	var elapsed := maxf(0.0, float(now - int(command.local_reference_usec)) * 0.000001)
	return deg_to_rad(fmod(float(command.phase_at_local_reference) + elapsed * float(command.angular_velocity_dps), 360.0))

func sample(now: int) -> int:
	if last_sample == now: return 0
	last_sample = now
	var a := radians_at(first, now)
	var b := radians_at(second, now)
	var next := Vector4(cos(a),sin(a),cos(b),sin(b))
	if next == pose: return 0
	pose = next
	for material in materials:
		material.set_shader_parameter(&"mask_pose", pose)
	return materials.size()

func bind(material: Material) -> void:
	if not material is ShaderMaterial or material in materials: return
	materials.append(material)
	var a := texture_a.get_size()
	var b := texture_b.get_size()
	a = maxf(a.x,a.y) * a.inverse()
	b = maxf(b.x,b.y) * b.inverse()
	material.set_shader_parameter(&"mask_scale",Vector4(a.x,a.y,b.x,b.y))
	material.set_shader_parameter(&"mask_a", texture_a)
	material.set_shader_parameter(&"mask_b", texture_b)
	material.set_shader_parameter(&"mask_pose", pose)
	material.set_shader_parameter(&"mask_pair", true)

func release() -> void:
	for material in materials:
		material.set_shader_parameter(&"mask_pair", false)
		material.set_shader_parameter(&"mask_a", null)
		material.set_shader_parameter(&"mask_b", null)
	materials.clear()
