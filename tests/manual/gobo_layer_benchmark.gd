extends SceneTree
# Time registry presentation separately from import, artwork generation and GPU work.
func _initialize() -> void:
	var image := Image.create(32,32,false,Image.FORMAT_RGBA8)
	image.fill(Color.BLACK)
	image.fill_rect(Rect2i(5,6,14,18),Color.WHITE)
	var path := ProjectSettings.globalize_path("user://bench-mask.png")
	image.save_png(path)
	for scenario in 5:
		var registry = preload("res://scripts/runtime/native_gobo_resource_registry.gd").new()
		registry.install_assets([{"gobo_asset_id":1,"extracted_media_path":path}])
		var records := {}
		var count := [1000,100,100,50,50][scenario] as int
		for i in count:
			var beam := MeshInstance3D.new()
			var mat := ShaderMaterial.new()
			mat.shader = preload("res://scripts/shaders/volumetric_beam.gdshader")
			beam.material_override = mat
			if scenario == 4:
				mat.set_shader_parameter("wheel_a0", Vector4(2,0,0,.5))
				mat.set_shader_parameter("wheel_b0", Vector4(0,0,2,0))
			var record := {"beam_instances":[beam],"emitter_anchors":[]}
			records[i] = record
			if scenario == 0: continue
			for layer in (2 if scenario >= 3 else 1):
				registry.apply_selection(i,layer+1,layer+1,1,1,0,record)
				if scenario >= 2:
					registry.apply_rotation_state(i,layer+1,layer+1,2,1,0,30 if layer==0 else -60,0,0,record,0)
		var before: Dictionary = registry.counters()
		var start := Time.get_ticks_usec()
		for frame in 240: registry.advance_motion_at_usec(frame*16667,records)
		var elapsed := Time.get_ticks_usec()-start
		var after: Dictionary = registry.counters()
		print("BENCH ",scenario," us ",elapsed/240.0," meshes ",after.prism_mesh_creations-before.prism_mesh_creations," composed ",after.composed_png_generations-before.composed_png_generations," writes ",after.get("mask_pose_writes",0)-before.get("mask_pose_writes",0))
		for record in records.values(): record.beam_instances[0].free()
	DirAccess.remove_absolute(path)
	quit()
