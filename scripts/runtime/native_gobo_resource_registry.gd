extends RefCounted
class_name NativeGoboResourceRegistry

const GoboPrismMeshBuilderScript = preload("res://scripts/beam_renderers/gobo_prism_mesh_builder.gd")
const GoboRotationPresentationScript = preload("res://scripts/runtime/gobo_indexed_rotation_presentation.gd")

const VECTOR_POLYGONS_META_KEY := "peraviz_gobo_vector_polygons"
const VECTOR_WIDTH_META_KEY := "peraviz_gobo_vector_width"
const VECTOR_HEIGHT_META_KEY := "peraviz_gobo_vector_height"
const ASSET_ID_META_KEY := "peraviz_gobo_asset_id"

const MaskPair = preload("res://scripts/runtime/optical_mask_pair.gd")
const OpticalProjection = preload("res://scripts/runtime/optical_projection_state.gd")
const MAX_COMPOSITIONS := 128
var _pairs: Dictionary[int, MaskPair] = {}
var _open: Texture2D
var _opaque: Texture2D
var _assets: Dictionary = {}
var _selections_by_target: Dictionary = {}
var _composition_cache: Dictionary = {}
var _rotation_states: Dictionary = {}
var _active_continuous_layers: Dictionary = {}
var _renderer_generation: int = 0
var _mesh_builder: RefCounted = GoboPrismMeshBuilderScript.new()
var _vectorizer: Object = null
var _counters: Dictionary = {}
var _presentation_enabled: bool = true
var _presentation_callback: Callable

# Retain logical selection/clock state while diagnostic modes suppress renderer work.
func set_presentation_enabled(enabled: bool, target_records: Dictionary, now_usec: int = -1) -> void:
	if enabled == _presentation_enabled: return
	_presentation_enabled = enabled
	if enabled: rehydrate_renderer_state(target_records, now_usec)

func set_presentation_callback(callback: Callable) -> void:
	_presentation_callback = callback

func _init() -> void:
	if ClassDB.class_exists("PeravizGoboVectorizer"):
		_vectorizer = ClassDB.instantiate("PeravizGoboVectorizer")
	if _open == null:
		var pixel := Image.create(1,1,false,Image.FORMAT_RGBA8)
		pixel.fill(Color.WHITE)
		_open = _texture_for_image(pixel,0)
		pixel.fill(Color.BLACK)
		_opaque = _texture_for_image(pixel,-1)
	reset_scene_state()

# The native vectorizer extends Object, so its owning helper must free it explicitly.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_vectorizer):
		_vectorizer.free()

func reset_scene_state() -> void:
	for pair in _pairs.values(): pair.release()
	_pairs.clear()
	_assets.clear()
	_selections_by_target.clear()
	_composition_cache.clear()
	_rotation_states.clear()
	_active_continuous_layers.clear()
	_mesh_builder.clear_cache()
	_renderer_generation = 0
	_counters = {"mask_pose_writes": 0, "mask_overflow": 0, "native_mask_fallback": 0, "rgb_mask_approximation": 0, "vectorization_requests": 0, "vectorization_cache_hits": 0, "prism_mesh_creations": 0, "prism_cache_hits": 0, "composition_requests": 0, "composition_cache_hits": 0, "composed_png_generations": 0, "composed_vectorizations": 0, "composed_mesh_creations": 0, "composed_topology_reuse": 0, "topology_resource_updates": 0, "parametric_updates": 0, "missing_media_warnings": 0, "deferred_multi_wheel_warnings": 0, "renderer_reassertions": 0, "open_slot_no_ops": 0, "renderer_generations": 0, "scene_resets": 1}

func clear_renderer_targets() -> void:
	_renderer_generation += 1
	_counters["renderer_generations"] = int(_counters.get("renderer_generations", 0)) + 1
	for state in _rotation_states.values():
		(state as Dictionary)["presentation_valid"] = false

func install_or_update_assets(asset_rows: Array, budget: SceneLoadBudget = null) -> void:
	for item in asset_rows:
		if budget != null and not await budget.checkpoint(): return
		if item is not Dictionary:
			continue
		var row: Dictionary = (item as Dictionary).duplicate(true)
		var asset_id: int = int(row.get("gobo_asset_id", 0))
		if asset_id <= 0:
			continue
		var path: String = str(row.get("extracted_media_path", ""))
		var previous: Dictionary = _assets.get(asset_id, {})
		if not previous.is_empty() and str(previous.get("extracted_media_path", "")) == path and previous.get("texture", null) != null:
			continue
		if path.is_empty() or not FileAccess.file_exists(path):
			row["texture"] = null
			row["media_valid"] = false
			_counters["missing_media_warnings"] += 1
		else:
			var image := Image.new()
			if image.load(path) == OK:
				row["canonical_image"] = image
				row["texture"] = _texture_for_image(image, asset_id)
			else:
				row["texture"] = null
				row["media_valid"] = false
				_counters["missing_media_warnings"] += 1
		_assets[asset_id] = row

# Numerical target IDs can reappear in a new mode with different optical authority.
func retire_mode_target(record: Dictionary, clear_presentation: bool) -> void:
	var id: int = record.beam_render_target_id
	_release_pair(id,record)
	_selections_by_target.erase(id)
	for key: String in _rotation_states.keys():
		if key.begins_with(str(id) + ":"):
			_rotation_states.erase(key)
			_active_continuous_layers.erase(key)
	if clear_presentation and record.emitter_anchors.any(func(light: Light3D) -> bool: return is_instance_valid(light) and light.has_meta("peraviz_gobo_texture")):
		_apply_resource_to_target(record, {})

func install_assets(asset_rows: Array) -> void:
	install_or_update_assets(asset_rows)

func rehydrate_renderer_state(target_records: Dictionary, now_usec: int = -1) -> void:
	var presentation_now: int = Time.get_ticks_usec() if now_usec < 0 else now_usec
	for beam_target_id in _selections_by_target:
		var target_record: Dictionary = target_records.get(int(beam_target_id), {})
		if target_record.is_empty():
			continue
		_reapply_target_selection(int(beam_target_id), target_record, presentation_now)

func reset() -> void:
	reset_scene_state()

func _artwork(asset: int) -> Texture2D:
	if asset == 0: return _open
	if _assets.has(asset) and _assets[asset].texture != null: return _assets[asset].texture
	return _opaque

# Section 17 contains evaluated optical samples. A boundary only replaces sampler
# bindings. The existing envelope, receiver and other stage retain their identity.
func apply_passage(values: PackedInt32Array, i: int, scalars: PackedFloat32Array, f: int, record: Dictionary) -> void:
	var id := values[i+1]
	var index := values[i+3]
	if not _selections_by_target.has(id): _selections_by_target[id] = {}
	var states: Dictionary = _selections_by_target[id]
	if not states.has(index): states[index] = {}
	var state: Dictionary = states[index]
	var moving := values[i+7] != 0 or values[i+5] < 0
	var reuse: bool = moving and state.get("passage",false)
	# Freeze an unsupported stack until a selection or stage count changes.
	if reuse and state.get("visible_layers",0)>2: return
	state.instance = index
	state.wheel_id = values[i+2]
	state.slot_index = values[i+4]
	state.asset_id = values[i+5]
	state.missing_media = state.asset_id < 0
	state.next_id = values[i+6]
	state.selection_mode = 0
	state.passage = moving
	state.count = values[i+8]
	state.fraction = scalars[f]
	state.placement = scalars[f+1]
	state.shake = scalars[f+2]
	if reuse and _pairs.has(id):
		if _presentation_enabled:
			_pairs[id].passage(index,state,_artwork(state.asset_id),_artwork(state.next_id))
	else:
		_select_resources(id,record,Time.get_ticks_usec())

func apply_selection(beam_target_id: int, wheel_id: int, wheel_instance_index: int, slot_index: int, asset_id: int, selection_mode: int, target_record: Dictionary) -> Dictionary:
	var target_states: Dictionary = _selections_by_target.get(beam_target_id, {})
	var previous: Dictionary = target_states.get(wheel_instance_index, {})
	if int(previous.get("wheel_id", -1)) == wheel_id and int(previous.get("slot_index", -1)) == slot_index and int(previous.get("asset_id", -1)) == asset_id and int(previous.get("selection_mode", -1)) == selection_mode:
		var motion_key: String = "%d:%d" % [beam_target_id, wheel_instance_index]
		var motion: Dictionary = _rotation_states.get(motion_key, {})
		if int(motion.get("last_presented_generation", -1)) == _renderer_generation and bool(motion.get("presentation_valid", false)):
			return {"applied": true, "unchanged": true, "topology_updates": 0}
		return _reapply_target_selection(beam_target_id, target_record, Time.get_ticks_usec())
	var indexed_angle: float = float(previous.get("indexed_angle_degrees", 0.0))
	target_states[wheel_instance_index] = {"instance":wheel_instance_index, "wheel_id": wheel_id, "slot_index": slot_index, "asset_id": asset_id, "selection_mode": selection_mode, "indexed_angle_degrees": indexed_angle}
	_selections_by_target[beam_target_id] = target_states
	return _select_resources(beam_target_id,target_record,Time.get_ticks_usec())

func _release_pair(id: int, record: Dictionary) -> void:
	if not _pairs.has(id): return
	_pairs[id].release()
	_pairs.erase(id)
	for light in record.get("emitter_anchors", []):
		if is_instance_valid(light):
			OpticalProjection.resolve(light).set_masks(null)

func _select_resources(id: int, record: Dictionary, now: int) -> Dictionary:
	var states: Dictionary = _selections_by_target[id]
	var indexes := states.keys()
	indexes.sort()
	var active: Array[Dictionary] = []
	for index in indexes:
		var state: Dictionary = states[index]
		if state.get("passage",false) or (state.asset_id > 0 and _assets.has(state.asset_id) and _assets[state.asset_id].get("texture") != null):
			active.append(state)
	_release_pair(id,record)
	for index in indexes:
		var candidate: Dictionary = states[index]
		candidate.visible_layers = active.size()
		candidate.visible_mask = active.has(candidate)
		candidate.missing_media = candidate.asset_id < 0 or (candidate.asset_id > 0 and not candidate.visible_mask)
	var resource: Dictionary = {}
	var angle := 0.0
	var passage := false
	for layer in active: passage = passage or layer.get("passage",false)
	if active.size() > 2:
		_counters.mask_overflow += 1
		if _counters.mask_overflow == 1: push_warning("More than two gobo layers use static binary composition.")
		resource = _resource_for_composition(active)
	elif active.size() == 1 and not passage:
		resource = _resource_for_asset(active[0].asset_id)
		angle = current_phase_degrees(id,active[0].instance,now)
		if _active_continuous_layers.has("%d:%d" % [id,active[0].instance]):
			angle = wrapf(angle,0.0,360.0)
	elif not active.is_empty():
		# A lone moving carrier has a neutral second stage.
		var left := active[0]
		var right: Dictionary = active[1] if active.size()==2 else {"instance":0,"asset_id":0,"selection_mode":0}
		var a: Dictionary = _rotation_states.get("%d:%d" % [id,left.instance],{})
		var b: Dictionary = _rotation_states.get("%d:%d" % [id,right.instance],{})
		var supported: bool = left.selection_mode==0 and right.selection_mode==0
		if not supported: _counters.deferred_multi_wheel_warnings += 1
		if supported and (passage or not a.is_empty() or not b.is_empty()):
			var pair := MaskPair.new(a,b,_artwork(left.asset_id),_artwork(right.asset_id))
			pair.first_index = left.instance
			pair.second_index = right.instance
			for layer in active:
				if layer.get("passage",false):
					pair.passage(layer.instance,layer,_artwork(layer.asset_id),_artwork(layer.next_id))
			pair.sample(now)
			_pairs[id] = pair
			# Native Spot projectors accept one reference texture.
			resource = {"texture":pair.texture_a,"asset_id":left.asset_id}
			_counters.rgb_mask_approximation += 1
			for light in record.get("emitter_anchors",[]):
				OpticalProjection.resolve(light).set_masks(pair)
				if not light.has_meta(&"peraviz_custom_footprint"): _counters.native_mask_fallback += 1
		else:
			resource = _resource_for_composition(active)
	_apply_resource_to_target(record,resource)
	if not active.is_empty(): _apply_rotation_to_target(record,angle)
	if _pairs.has(id) and _presentation_enabled:
		for beam in record.get("beam_instances",[]):
			if not beam.has_meta(&"peraviz_shader_beam_proxy_instance"):
				_pairs[id].bind(beam.material_override)
	_counters.topology_resource_updates += 1
	return {"applied":true,"unchanged":false,"cleared":resource.is_empty(),"topology_updates":1,"asset_id":int(resource.get("asset_id",0))}

func apply_indexed_rotation(beam_target_id: int, wheel_id: int, wheel_instance_index: int, angle_degrees: float, target_record: Dictionary) -> Dictionary:
	return apply_rotation_state(beam_target_id, wheel_id, wheel_instance_index, 1, 0, angle_degrees, 0.0, 0.0, 0.0, target_record)

func apply_rotation_state(beam_target_id: int, wheel_id: int, wheel_instance_index: int, rotation_mode: int, revision: int, phase_degrees: float, angular_velocity_dps: float, reference_seconds: float, native_now_seconds: float, target_record: Dictionary, local_now_usec: int = -1) -> Dictionary:
	var now_usec: int = Time.get_ticks_usec() if local_now_usec < 0 else local_now_usec
	var compensated_phase: float = phase_degrees + angular_velocity_dps * maxf(0.0, native_now_seconds - reference_seconds)
	var key: String = "%d:%d" % [beam_target_id, wheel_instance_index]
	var previous_motion: Dictionary = _rotation_states.get(key, {})
	if rotation_mode == 2 and not previous_motion.is_empty() and revision <= int(previous_motion.get("revision", 0)):
		compensated_phase = current_phase_degrees(beam_target_id, wheel_instance_index, now_usec)
	var motion := {"beam_target_id": beam_target_id, "wheel_id": wheel_id, "wheel_instance_index": wheel_instance_index, "mode": rotation_mode, "revision": revision, "phase_at_local_reference": compensated_phase, "angular_velocity_dps": angular_velocity_dps, "local_reference_usec": now_usec, "last_presented_generation": _renderer_generation, "presentation_valid": false}
	_rotation_states[key] = motion
	if rotation_mode == 2 and not is_zero_approx(angular_velocity_dps):
		_active_continuous_layers[key] = true
	else:
		_active_continuous_layers.erase(key)
	var target_states: Dictionary = _selections_by_target.get(beam_target_id, {})
	var state: Dictionary = target_states.get(wheel_instance_index, {"wheel_id": wheel_id, "slot_index": 0, "asset_id": 0, "selection_mode": 0})
	state["indexed_angle_degrees"] = compensated_phase
	target_states[wheel_instance_index] = state
	_selections_by_target[beam_target_id] = target_states
	_counters["parametric_updates"] += 1
	if _pairs.has(beam_target_id):
		var pair := _pairs[beam_target_id]
		if wheel_instance_index == pair.first_index: pair.first = motion
		if wheel_instance_index == pair.second_index: pair.second = motion
		pair.last_sample = -1
	var result: Dictionary = _present_layer_motion(key, target_record, now_usec)
	if bool(result.get("unsupported_moving_composition", false)):
		_counters["deferred_multi_wheel_warnings"] += 1
	return result

func advance_motion(_delta_seconds: float, target_records: Dictionary) -> void:
	if _active_continuous_layers.is_empty(): return
	advance_motion_at_usec(Time.get_ticks_usec(), target_records)

func advance_motion_at_usec(now_usec: int, target_records: Dictionary) -> void:
	if not _presentation_enabled: return
	for key in _active_continuous_layers:
		var motion: Dictionary = _rotation_states[key]
		var id: int = motion.beam_target_id
		if _pairs.has(id):
			if target_records.has(id): _counters.mask_pose_writes += _pairs[id].sample(now_usec)
			continue
		if not target_records.has(id): continue
		var selected: Dictionary = _selections_by_target[id][motion.wheel_instance_index]
		if selected.get("visible_mask",false) and selected.visible_layers == 1:
			_apply_rotation_to_target(target_records[id],wrapf(rad_to_deg(MaskPair.radians_at(motion,now_usec)),0.0,360.0))

func current_phase_degrees(beam_target_id: int, wheel_instance_index: int, now_usec: int) -> float:
	var motion: Dictionary = _rotation_states.get("%d:%d" % [beam_target_id, wheel_instance_index], {})
	if motion.is_empty():
		return 0.0
	var elapsed: float = maxf(0.0, float(now_usec - int(motion.get("local_reference_usec", now_usec))) / 1000000.0)
	return float(motion.get("phase_at_local_reference", 0.0)) + float(motion.get("angular_velocity_dps", 0.0)) * elapsed

func _present_layer_motion(key: String, target_record: Dictionary, now_usec: int) -> Dictionary:
	if not _presentation_enabled: return {"applied": true, "presentation_suppressed": true, "topology_updates": 0}
	var motion: Dictionary = _rotation_states.get(key, {})
	var beam_target_id: int = int(motion.get("beam_target_id", 0))
	var wheel_instance_index: int = int(motion.get("wheel_instance_index", 0))
	var target_states: Dictionary = _selections_by_target.get(beam_target_id, {})
	var state: Dictionary = target_states.get(wheel_instance_index, {})
	var visible_count: int = state.get("visible_layers",0)
	if not state.get("visible_mask",false):
		_counters["open_slot_no_ops"] = int(_counters.get("open_slot_no_ops", 0)) + 1
		return {"applied": true, "open_slot": true, "topology_updates": 0}
	if visible_count == 2 or _pairs.has(beam_target_id):
		if not _pairs.has(beam_target_id):
			_select_resources(beam_target_id,target_record,now_usec)
		else:
			_counters.mask_pose_writes += _pairs[beam_target_id].sample(now_usec)
		if not _pairs.has(beam_target_id):
			return {"applied":true,"unsupported_moving_composition":true,"topology_updates":0}
		motion.presentation_valid = true
		return {"applied":true,"rotation_applied":true,"dynamic_pair":true,"topology_updates":0}
	if visible_count > 2:
		return {"applied": true, "unsupported_moving_composition": true, "topology_updates": 0}
	var physical_phase: float = current_phase_degrees(beam_target_id, wheel_instance_index, now_usec)
	if int(motion.get("mode", 3)) == 2:
		physical_phase = wrapf(physical_phase, 0.0, 360.0)
	_apply_rotation_to_target(target_record, physical_phase)
	motion["last_presented_generation"] = _renderer_generation
	motion["presentation_valid"] = true
	_rotation_states[key] = motion
	return {"applied": true, "rotation_applied": true, "topology_updates": 0}

func _reapply_target_selection(beam_target_id: int, target_record: Dictionary, now_usec: int) -> Dictionary:
	_select_resources(beam_target_id,target_record,now_usec)
	_counters["renderer_reassertions"] = int(_counters.get("renderer_reassertions", 0)) + 1
	return {"applied": true, "render_reasserted": true, "topology_updates": 0}

func counters() -> Dictionary:
	var result: Dictionary = _counters.duplicate(true)
	result["dynamic_pairs"] = _pairs.size()
	result["installed_rotation_layers"] = _rotation_states.size()
	result["active_continuous_layers"] = _active_continuous_layers.size()
	result.merge(_mesh_builder.get_counters(), true)
	return result

func _resource_for_asset(asset_id: int) -> Dictionary:
	var asset: Dictionary = _assets.get(asset_id, {})
	var texture: Texture2D = asset.get("texture", null) as Texture2D
	if texture == null:
		return {}
	if asset.has("mesh"):
		_counters["vectorization_cache_hits"] += 1
		_counters["prism_cache_hits"] += 1
		return asset
	_counters["vectorization_requests"] += 1
	asset["mesh"] = _mesh_builder.build_normalized_beam_mesh(texture)
	_counters["prism_mesh_creations"] += 1
	_assets[asset_id] = asset
	return asset

func _resource_for_composition(states: Array[Dictionary]) -> Dictionary:
	_counters["composition_requests"] += 1
	var parts := PackedStringArray(["v1", "quality:280"])
	for state in states:
		parts.append("%d:%d:0:0" % [int(state.get("asset_id", 0)), int(state.get("slot_index", 0))])
	var key: String = "|".join(parts)
	if _composition_cache.has(key):
		_counters["composition_cache_hits"] += 1
		_counters["composed_topology_reuse"] += 1
		return _composition_cache[key]
	var images: Array[Image] = []
	for state in states:
		var asset: Dictionary = _assets.get(int(state.get("asset_id", 0)), {})
		var image: Image = asset.get("canonical_image", null) as Image
		if image == null:
			if state.asset_id == 0: continue
			return {"texture":_opaque}
		images.append(image)
	if images.is_empty(): return {}
	var composed: Image = _multiply_binary_masks(images)
	if composed == null:
		return {}
	_counters["composed_png_generations"] += 1
	var composed_id: int = key.hash() & 0x7fffffff
	var texture: ImageTexture = _texture_for_image(composed, composed_id)
	_counters["composed_vectorizations"] += 1
	var resource := {"asset_id": composed_id, "composition_key": key, "canonical_image": composed, "texture": texture, "mesh": _mesh_builder.build_normalized_beam_mesh(texture)}
	_counters["composed_mesh_creations"] += 1
	if _composition_cache.size() >= MAX_COMPOSITIONS:
		_composition_cache.erase(_composition_cache.keys()[0])
	_composition_cache[key] = resource
	return resource

func _multiply_binary_masks(images: Array[Image]) -> Image:
	if images.is_empty():
		return null
	var width: int = images[0].get_width()
	var height: int = images[0].get_height()
	var output := Image.create(width, height, false, Image.FORMAT_RGBA8)
	for y in range(height):
		for x in range(width):
			var open_value: float = 1.0
			for source in images:
				var sx: int = clampi(int(float(x) * source.get_width() / width), 0, source.get_width() - 1)
				var sy: int = clampi(int(float(y) * source.get_height() / height), 0, source.get_height() - 1)
				var pixel: Color = source.get_pixel(sx, sy)
				open_value *= 1.0 if pixel.a >= 0.5 and pixel.get_luminance() >= 0.5 else 0.0
			output.set_pixel(x, y, Color(open_value, open_value, open_value, 1.0))
	return output

func _texture_for_image(image: Image, asset_id: int) -> ImageTexture:
	var texture := ImageTexture.create_from_image(image)
	texture.set_meta(ASSET_ID_META_KEY, asset_id)
	return texture

func _apply_resource_to_target(target_record: Dictionary, resource: Dictionary) -> void:
	var texture: Texture2D = resource.get("texture", null) as Texture2D
	var mesh: ArrayMesh = resource.get("mesh", null) as ArrayMesh
	if texture != null and mesh != null:
		texture.set_meta(&"peraviz_normalized_prism", mesh)
	for light_item in target_record.get("emitter_anchors", []):
		var light: SpotLight3D = light_item as SpotLight3D
		if light != null:
			if texture != null:
				light.set_meta("peraviz_gobo_texture", texture)
			else:
				light.remove_meta("peraviz_gobo_texture")
			if _presentation_enabled and _presentation_callback.is_valid():
				_presentation_callback.call(light, texture, NAN)
	if not _presentation_enabled: return
	for beam_item in target_record.get("beam_instances", []):
		var beam: MeshInstance3D = beam_item as MeshInstance3D
		if beam != null and not bool(beam.get_meta("peraviz_shader_beam_proxy_instance", false)):
			# Vector Prism has already installed the normalized topology for this revision.
			# Clearing it on an open slot leaves the cached revision pointing to a null mesh.
			if beam.has_meta(&"peraviz_projection_geometry_revision") and _presentation_callback.is_valid(): continue
			if mesh != null or texture == null: beam.mesh = mesh

func _apply_rotation_to_target(target_record: Dictionary, physical_angle_degrees: float) -> void:
	if not _presentation_enabled: return
	var backend: String = _presentation_backend(target_record)
	for beam_item in target_record.get("beam_instances", []):
		var beam: MeshInstance3D = beam_item as MeshInstance3D
		if beam != null and not bool(beam.get_meta("peraviz_shader_beam_proxy_instance", false)):
			GoboRotationPresentationScript.apply_physical_angle(beam, physical_angle_degrees, backend)
	for light_item in target_record.get("emitter_anchors", []):
		var light: SpotLight3D = light_item as SpotLight3D
		if light != null and _presentation_callback.is_valid():
			var texture: Texture2D = light.get_meta("peraviz_gobo_texture") as Texture2D if light.has_meta("peraviz_gobo_texture") else null
			_presentation_callback.call(light, texture, physical_angle_degrees)

func _presentation_backend(target_record: Dictionary) -> String:
	for light_item in target_record.get("emitter_anchors", []):
		var light: SpotLight3D = light_item as SpotLight3D
		if light != null and str(light.get_meta("peraviz_last_beam_renderer_mode", "")) == "volumetric_cone":
			return GoboRotationPresentationScript.SHADER_BACKEND
	return "vector_prism"
