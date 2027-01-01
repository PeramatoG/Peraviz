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
var neighbor_a: Texture2D
var neighbor_b: Texture2D
var centers_a := Vector4.ZERO
var centers_b := Vector4.ZERO
var carrier_a := Vector4.ZERO
var carrier_b := Vector4.ZERO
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

# The normalized carrier has equally spaced apertures, diameter 2 and pitch 2.16.
# Projector +Y points up, artwork +Y down. Placement changes travel, never Pos.
func passage(index: int, state: Dictionary, artwork: Texture2D, neighbor: Texture2D) -> void:
	var pitch := TAU / maxf(state.count,2)
	var radius := 1.08 / sin(pitch*.5)
	var angle: float = pitch * state.fraction
	var direction := -deg_to_rad(float(state.placement))
	var a := Vector2(-sin(angle),1.0-cos(angle)).rotated(direction) * radius
	var b := Vector2(-sin(angle-pitch),1.0-cos(angle-pitch)).rotated(direction) * radius
	var centers := Vector4(a.x,a.y,b.x,b.y)
	var rotation: float = -angle + state.shake
	var carrier := Vector4(cos(rotation),sin(rotation),cos(rotation+pitch),sin(rotation+pitch))
	var changed := false
	if index == first_index:
		changed = texture_a != artwork or neighbor_a != neighbor
		texture_a = artwork
		neighbor_a = neighbor
		centers_a = centers
		carrier_a = carrier
	else:
		changed = texture_b != artwork or neighbor_b != neighbor
		texture_b = artwork
		neighbor_b = neighbor
		centers_b = centers
		carrier_b = carrier
	for material in materials:
		if changed: _textures(material)
		_geometry(material,index == first_index)

func _geometry(material: ShaderMaterial, left: bool) -> void:
	material.set_shader_parameter(&"centers_a" if left else &"centers_b", centers_a if left else centers_b)
	material.set_shader_parameter(&"carrier_a" if left else &"carrier_b", carrier_a if left else carrier_b)

static func _fit(texture: Texture2D) -> Vector2:
	if texture == null: return Vector2.ONE
	var size := texture.get_size()
	return maxf(size.x,size.y) * size.inverse()

func _textures(material: ShaderMaterial) -> void:
	var a := _fit(texture_a)
	var b := _fit(texture_b)
	material.set_shader_parameter(&"mask_scale",Vector4(a.x,a.y,b.x,b.y))
	material.set_shader_parameter(&"mask_a", texture_a)
	material.set_shader_parameter(&"mask_b", texture_b)
	a = _fit(neighbor_a)
	b = _fit(neighbor_b)
	material.set_shader_parameter(&"next_scale",Vector4(a.x,a.y,b.x,b.y))
	material.set_shader_parameter(&"next_a",neighbor_a)
	material.set_shader_parameter(&"next_b",neighbor_b)

func bind(material: Material) -> void:
	if not material is ShaderMaterial or material in materials: return
	materials.append(material)
	_textures(material)
	_geometry(material,true)
	_geometry(material,false)
	material.set_shader_parameter(&"mask_pose", pose)
	material.set_shader_parameter(&"mask_pair", true)

func release() -> void:
	for material in materials:
		material.set_shader_parameter(&"mask_pair", false)
		material.set_shader_parameter(&"mask_a", null)
		material.set_shader_parameter(&"mask_b", null)
		material.set_shader_parameter(&"next_a", null)
		material.set_shader_parameter(&"next_b", null)
	materials.clear()
