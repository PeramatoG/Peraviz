extends SceneTree

# Offline generator. The legacy atlas is read-only and supplies the reference mean.
const SIZE := 64
const ATLAS_WIDTH := 512
const ATLAS_HEIGHT := 586 # ceil(299593 linear voxels / 512)
const LEGACY := preload("res://resources/fake_smoke_density.res")
const OUTPUT := "res://resources/atmospheric_density.res"

func _initialize() -> void:
	var coarse := _field(17041, 0.051, false)
	var middle := _field(38219, 0.077, true)
	var fine := _field(59761, 0.191, false)
	var values := PackedFloat32Array()
	values.resize(SIZE ** 3)
	var mean := 0.0
	for z in SIZE:
		var low: PackedByteArray = coarse[z].get_data()
		var mid: PackedByteArray = middle[z].get_data()
		var high: PackedByteArray = fine[z].get_data()
		for i in low.size():
			var value := (0.57 * low[i] + 0.34 * mid[i] + 0.09 * high[i]) / 255.0
			values[z * SIZE * SIZE + i] = value
			mean += value
	mean /= values.size()

	var target := 0.0
	var legacy: PackedByteArray = LEGACY.get_data()
	for voxel in legacy: target += voxel
	target /= legacy.size() * 255.0
	var base := PackedByteArray()
	base.resize(values.size())
	for i in values.size():
		base[i] = roundi(255.0 * clampf(target + (values[i] - mean) * 1.28, 0.0, 1.0))

	# Successive 2³ box averages are stored as z-major L8 slices. Midpoints
	# remain aligned to the periodic voxel grid at every mip level.
	var data := base.duplicate()
	var mip := base
	var width := SIZE
	while width > 1:
		mip = _downsample(mip, width)
		data.append_array(mip)
		width >>= 1
	data.resize(ATLAS_WIDTH * ATLAS_HEIGHT)
	var atlas := Image.create_from_data(ATLAS_WIDTH, ATLAS_HEIGHT, false, Image.FORMAT_L8, data)
	var path := OUTPUT
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="): path = argument.trim_prefix("--out=")
	var error := ResourceSaver.save(atlas, path, ResourceSaver.FLAG_COMPRESS)
	var stats := _statistics(base)
	stats["reference_mean"] = target
	stats["data_sha256"] = _digest(data)
	print("ATMOSPHERIC_DENSITY ", JSON.stringify(stats))
	quit(error)

func _field(seed_value: int, frequency: float, fractal: bool) -> Array[Image]:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM if fractal else FastNoiseLite.FRACTAL_NONE
	noise.fractal_octaves = 3
	noise.fractal_gain = 0.46
	noise.fractal_lacunarity = 2.03
	return noise.get_seamless_image_3d(SIZE, SIZE, SIZE, false, 0.25, true)

func _downsample(data: PackedByteArray, width: int) -> PackedByteArray:
	var half := width >> 1
	var output := PackedByteArray()
	output.resize(half ** 3)
	for z in half:
		for y in half:
			for x in half:
				var total := 0
				for dz in 2:
					for dy in 2:
						for dx in 2:
							total += data[((z * 2 + dz) * width + y * 2 + dy) * width + x * 2 + dx]
				output[(z * half + y) * half + x] = roundi(total / 8.0)
	return output

func _statistics(data: PackedByteArray) -> Dictionary:
	var total := 0.0
	var squares := 0.0
	var minimum := 255
	var maximum := 0
	for voxel in data:
		total += voxel
		squares += voxel * voxel
		minimum = mini(minimum, voxel)
		maximum = maxi(maximum, voxel)
	var mean := total / (data.size() * 255.0)
	return {"mean": mean, "variance": squares / (data.size() * 255.0 ** 2) - mean * mean,
		"minimum": minimum / 255.0, "maximum": maximum / 255.0}

func _digest(data: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(data)
	return context.finish().hex_encode()
