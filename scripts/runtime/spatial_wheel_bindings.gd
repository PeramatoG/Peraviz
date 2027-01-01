extends RefCounted
## Setup-indexed material references. Ratios, ordering and motion come from native playback.
const A := [&"wheel_a0", &"wheel_a1"]
const B := [&"wheel_b0", &"wheel_b1"]

class Target:
	var shaft: ShaderMaterial
	var surface: ShaderMaterial
	var held := PackedVector4Array([Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO])

	func publish(layer: int, a: Vector4, b: Vector4) -> void:
		var was_active := held[0].w > 0.0 or held[2].w > 0.0
		held[layer*2] = a
		held[layer*2+1] = b
		if shaft:
			var active := held[0].w > 0.0 or held[2].w > 0.0
			if active != was_active: VolumetricBeamRenderer.sync_split_depth(shaft,active)
			shaft.set_shader_parameter(A[layer], a)
			shaft.set_shader_parameter(B[layer], b)
		if surface:
			surface.set_shader_parameter(A[layer], a)
			surface.set_shader_parameter(B[layer], b)

var targets: Dictionary[int, Target] = {}

func install(adapter: RefCounted) -> void:
	var previous := targets
	targets = {}
	for output in adapter._outputs:
		if output.lights.is_empty(): continue
		var row = adapter._render_bindings.rows[adapter._render_bindings.membership[output.index]]
		var target: Target = previous.get(output.canonical_id)
		var replay := target != null
		if not replay: target = Target.new()
		targets[output.canonical_id] = target
		target.shaft = null
		target.surface = null
		if row.members[0] == output.index:
			var beam: MeshInstance3D = row.output.lights[0].beam
			if is_instance_valid(beam): target.shaft = beam.material_override as ShaderMaterial
		var light: SpotLight3D = output.lights[0].light
		if is_instance_valid(light) and light.has_meta(&"peraviz_custom_footprint"):
			var volume: MeshInstance3D = light.get_meta(&"peraviz_custom_footprint")
			if is_instance_valid(volume): target.surface = volume.material_override as ShaderMaterial
		if replay:
			if target.shaft and (target.held[0].w > 0.0 or target.held[2].w > 0.0):
				VolumetricBeamRenderer.sync_split_depth(target.shaft,true)
			for layer in 2:
				if target.held[layer*2].w > 0.0:
					target.publish(layer,target.held[layer*2],target.held[layer*2+1])

func apply(target_id: int, values: PackedFloat32Array, offset: int) -> void:
	var layer := int(values[offset+8])
	if layer < 0 or layer >= 2: return
	var target: Target = targets.get(target_id)
	if target == null: return
	var fraction := values[offset+1]
	if fraction == 0.0 and target.held[layer*2].w == 0.0: return
	target.publish(layer, Vector4(values[offset+9],values[offset+10],values[offset+11],fraction),
		Vector4(values[offset+12],values[offset+13],values[offset+14],deg_to_rad(values[offset+2])))
