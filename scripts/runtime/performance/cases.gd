extends RefCounted

const Registry = preload("res://scripts/runtime/performance_parameters.gd")
const Workload = preload("res://scripts/runtime/performance/workload.gd")

const CATALOG := {
	"baseline.current": {"label": "Current scene", "quick": true},
	"dmx.runtime": {"label": "Live DMX observation"},
	"idle.blackout": {"label": "Controlled blackout", "skip": "No isolated input cue or all-output blackout lease. Capture an already dark show passively."},
	"lighting.static": {"label": "Controlled held cue", "skip": "No isolated input capture/replay API. Comparisons can use an existing non-moving held presentation with reception stopped."},
	"camera.orbit": {"label": "Repeatable camera orbit", "skip": "No exclusive camera trajectory with controller-state restoration."},
	"isolation.scale": {"label": "Reduce 3D render scale", "key": "scale", "value": 60, "quick": true},
	"isolation.aa": {"label": "Disable screen-space AA", "key": "aa", "value": 0, "quick": true},
	"isolation.directional_shadow": {"label": "Reduce directional shadow filtering", "key": "shadow", "value": 2},
	"isolation.bloom": {"label": "Suppress bloom", "key": "bloom", "value": false},
	"isolation.smoke": {"label": "Suppress atmospheric smoke", "key": "smoke", "value": false},
	"isolation.field": {"label": "Limit density field to Performance", "key": "field", "value": 1},
	"isolation.samples": {"label": "Limit atmosphere sampling to Single", "key": "samples", "value": 0, "quick": true},
	"isolation.scattering": {"label": "Suppress directional scattering", "key": "scattering", "value": false, "quick": true},
	"isolation.extinction.global": {"label": "Suppress homogeneous extinction", "key": "extinction", "value": false, "quick": true},
	"isolation.atmosphere.local": {"label": "Suppress all local atmosphere", "gate": "local"},
	"isolation.atmosphere.local_surface": {"label": "Suppress local surface extinction", "gate": "local_surface", "quick": true},
	"isolation.shafts": {"label": "Hide dense Vector Prism shaft meshes", "gate": "shafts", "quick": true},
	"isolation.footprints": {"label": "Hide dense Custom Footprint meshes", "gate": "footprints", "quick": true},
	"isolation.gobo": {"label": "Artwork isolation", "skip": "Artwork, shutter and projection share live bindings. A reversible artwork-only gate is unavailable."},
	"isolation.native_lights": {"label": "Realtime spot isolation", "skip": "No reversible spotlight-only consumer gate across native and compatibility renderers."},
	"isolation.geometry": {"label": "Geometry isolation", "skip": "Scene activation also changes light ownership and picking. No geometry-only lease."},
	"isolation.reflections": {"label": "Reflection isolation", "skip": "Reflection treatment is owned by Appearance."},
}

static func plan(viewer: Node, mode: String, selected: Array, profile: String, sample: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var static_skip := Workload.static_reason(viewer, sample)
	for id in CATALOG:
		var descriptor: Dictionary = CATALOG[id]
		if mode == "quick" and not descriptor.get("quick", false): continue
		if mode == "custom" and id not in selected: continue
		var row := descriptor.duplicate()
		row["id"] = id
		row["passive"] = id in ["baseline.current", "dmx.runtime"]
		row["skip"] = descriptor.get("skip", "")
		if not row.passive and row.skip.is_empty():
			row.skip = static_skip if not static_skip.is_empty() else _prerequisite(viewer, row, sample)
		if id == "dmx.runtime" and not sample.receiver_running: row.skip = "Art-Net is stopped. The baseline still includes any held temporal presentation."
		result.append(row)
	if mode == "full" or (mode == "custom" and "profiles.compare" in selected):
		result.append({"id": "profiles.compare", "label": "Compare edited profile · " + str(Registry.PROFILES.get(profile, "")),
			"profile": profile, "passive": false, "skip": static_skip})
	return result

static func _prerequisite(viewer: Node, row: Dictionary, sample: Dictionary) -> String:
	var snapshot: Dictionary = viewer.performance_snapshot()
	if row.has("key"):
		var key: String = row.key
		var parameter: Dictionary = snapshot.parameters[key]
		if key in ["scale", "shadow"] and float(parameter.effective) <= float(row.value):
			return "Already at or below the comparison quality."
		if not str(parameter.capability).is_empty() and key in ["aa", "extinction"]:
			return "Backend fallback: " + str(parameter.capability)
		if not str(parameter.capability).is_empty(): return parameter.capability
		if key == "scale" and float(snapshot.render_scale) <= 0.6001: return "Current scale is at or below 60%."
		if key == "bloom" and not sample.bloom: return "Environment bloom is inactive."
		if key in ["smoke", "field", "samples", "scattering"] and (not snapshot.smoke.atmosphere_enabled or sample.visible_shafts == 0):
			return "No active atmospheric shaft workload."
		if key == "extinction" and snapshot.extinction.atmospheric_extinction_effective_coefficient <= 0.0:
			return "Homogeneous extinction is inactive."
		if parameter.effective == row.value: return "Already at the requested setting."
	match row.get("gate", ""):
		"local":
			if snapshot.extinction.local_atmosphere_active_count == 0: return "No effective local atmosphere regions."
		"local_surface":
			if snapshot.extinction.local_atmosphere_surface_volumes == 0: return "No active local scene extinction volumes."
		"shafts":
			if viewer._active_beam_presentation != 1 or viewer._active_beam_mode != 0 or sample.visible_shafts == null or sample.visible_shafts == 0:
				return "Requires visible dense Vector Prism shafts. Startup alternative is --peraviz-render-isolation=no-volumetric-shafts."
		"footprints":
			if sample.active_custom_footprints == null or sample.active_custom_footprints == 0:
				return "No active dense Custom Footprints. Startup alternative is --peraviz-render-isolation=no-custom-footprints."
	return ""

# Compare owner readback instead of an authored flag or an unverified lease request.
static func signature(snapshot: Dictionary, display: Dictionary, workload: Dictionary) -> Dictionary:
	var rows: Dictionary = snapshot.parameters
	var smoke: Dictionary = snapshot.smoke
	var extinction: Dictionary = snapshot.extinction
	return {"scale": display.scale, "aa": display.screen_space_aa, "fps": display.fps_cap,
		"shadow": rows.shadow.effective, "bloom": workload.bloom, "smoke": smoke.atmosphere_enabled,
		"field": smoke.atmosphere_field_mode, "samples": smoke.atmosphere_max_density_lookups,
		"scattering": smoke.atmosphere_directional_scattering_enabled,
		"extinction": extinction.atmospheric_extinction_effective_coefficient,
		"local": extinction.local_atmosphere_active_count, "local_surface": extinction.local_atmosphere_surface_volumes,
		"shafts": workload.visible_shafts, "footprints": workload.active_custom_footprints,
		"footprint_layer_gate": false}

static func requests(viewer: Node, row: Dictionary) -> Dictionary:
	if row.has("profile"):
		var values: Dictionary = viewer._performance.profile_requests(row.profile)
		# Keep the same presentation limits for an attribution comparison.
		values.erase("fps")
		return values
	if row.has("key"): return {row.key: row.value}
	return {}
