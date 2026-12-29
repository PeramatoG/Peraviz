extends RefCounted

const Registry = preload("res://scripts/runtime/performance_parameters.gd")
const Workload = preload("res://scripts/runtime/performance/workload.gd")

const CATALOG := {
	"baseline.current": {"label": "Current scene observation", "quick": true},
	"dmx.runtime": {"label": "Live DMX observation (uncontrolled)"},
	"idle.blackout": {"label": "Observe already dark fixture output"},
	"lighting.static": {"label": "Controlled held cue", "skip": "No isolated input capture/replay API. Comparisons can use an existing non-moving held presentation with reception stopped."},
	"camera.orbit": {"label": "Repeatable camera orbit", "skip": "No exclusive camera trajectory with controller-state restoration."},
	"isolation.scale": {"label": "Reduce 3D render scale to 75%", "key": "scale", "value": 75, "quick": true},
	"isolation.scale_50": {"label": "Reduce 3D render scale to 50%", "key": "scale", "value": 50},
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
	"dmx.apply_hold": {"label": "Hold new DMX application", "gate": "apply_hold", "quick": true},
	"dmx.receiver_off": {"label": "Temporarily stop Art-Net reception", "gate": "receiver_off"},
	"animation.gobo": {"label": "Hold autonomous gobo rotation", "gate": "gobo_motion", "quick": true},
	"animation.shutter": {"label": "Hold autonomous shutter scheduling", "gate": "shutter_motion"},
	"animation.smoke": {"label": "Hold atmospheric density at its reference phase", "gate": "smoke_motion"},
	"animation.daylight": {"label": "Hold daylight cycle", "gate": "daylight_motion"},
	"lighting.held": {"label": "Hold input and autonomous temporal domains", "gate": "held"},
	"isolation.combined": {"label": "Combined reduced raster workload", "gate": "combined"},
	"isolation.lenses": {"label": "Lens emission isolation", "skip": "Native batched and independent lens bindings share fixture body presentation."},
	"isolation.shadows": {"label": "Disable shadow submissions", "skip": "No shared shadow-only lease preserves projector and fixture coverage."},
	"isolation.gobo": {"label": "Artwork isolation", "skip": "Artwork, shutter and projection share live bindings. A reversible artwork-only gate is unavailable."},
	"isolation.native_lights": {"label": "Realtime spot isolation", "skip": "No reversible spotlight-only consumer gate across native and compatibility renderers."},
	"isolation.geometry": {"label": "Geometry isolation", "skip": "Scene activation also changes light ownership and picking. No geometry-only lease."},
	"isolation.reflections": {"label": "Reflection isolation", "skip": "Reflection treatment is owned by Appearance."},
}

static func plan(viewer: Node, mode: String, selected: Array, profile: String, sample: Dictionary, options: Dictionary = {}) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var kind: String = options.get("workload", "dynamic")
	for id in CATALOG:
		var descriptor: Dictionary = CATALOG[id]
		if mode == "quick" and not descriptor.get("quick", false): continue
		if mode == "custom" and id not in selected: continue
		var row := descriptor.duplicate()
		row["id"] = id
		row["passive"] = id in ["baseline.current", "dmx.runtime", "idle.blackout"]
		row["workload"] = "live" if row.passive else kind
		row["skip"] = descriptor.get("skip", "")
		if row.skip.is_empty(): row.skip = availability(viewer, row, sample, options)
		result.append(row)
	if mode == "full" or (mode == "custom" and "profiles.compare" in selected):
		var profile_case := {"id": "profiles.compare", "label": "Compare edited profile · " + str(Registry.PROFILES.get(profile, "")),
			"profile": profile, "passive": false, "workload": kind}
		profile_case["skip"] = availability(viewer, profile_case, sample, options)
		result.append(profile_case)
	if mode == "full" and kind == "dynamic" and options.get("include_held", false):
		var held_options := options.merged({"workload": "held", "include_held": false}, true)
		for row in plan(viewer, "quick", [], profile, sample, held_options):
			if row.passive or row.get("gate", "") in ["apply_hold", "gobo_motion"]: continue
			row.id += ".held"
			row.label += " (held)"
			result.append(row)
	return result

static func availability(viewer: Node, row: Dictionary, sample: Dictionary, options: Dictionary) -> String:
	if row.passive:
		if row.id == "idle.blackout" and sample.lit_physical_emitters != 0:
			return "No verified dark projection inventory at preflight. Use the ordinary live observation."
		return "Art-Net is stopped." if row.id == "dmx.runtime" and not sample.receiver_running else ""
	if row.workload == "live": return "This workflow only observes; it does not change the show."
	if not Workload.ready(viewer): return "A ready canonical show is required."
	var gate: String = row.get("gate", "")
	var held: bool = row.workload == "held"
	if (held or gate == "held") and viewer._active_beam_mode == 1:
		return "Legacy Cone noise uses renderer TIME without a held-state clock. Use Dynamic isolation."
	if held and gate in ["apply_hold", "receiver_off", "gobo_motion", "shutter_motion", "smoke_motion", "daylight_motion", "held"]:
		return "Run input and motion interventions in Dynamic isolation."
	if (held or gate in ["gobo_motion", "shutter_motion", "smoke_motion", "daylight_motion", "held"]) and not options.get("allow_temporal", false):
		return "Temporal suspension has not been approved."
	if gate == "receiver_off" and not options.get("allow_interrupt", false): return "Receiver interruption has not been approved."
	if gate == "apply_hold" and not options.get("allow_input_hold", false): return "Input application hold has not been approved."
	if (held or gate == "held") and sample.receiver_running and not options.get("allow_input_hold", false):
		return "Holding incoming DMX application has not been approved."
	if gate in ["apply_hold", "receiver_off"] and not sample.receiver_running: return "Art-Net is stopped."
	if sample.receiver_running and (held or gate in ["apply_hold", "receiver_off", "held"]):
		var adapter := Workload.adapter(viewer)
		if adapter == null or not adapter.is_installed() or not adapter._native.has_method("diagnostic_input_drained"):
			return "This presentation has no verified native input drain boundary."
	if gate == "combined" and not options.get("include_combined", false): return "Combined workload test is disabled."
	if gate == "gobo_motion" and sample.active_continuous_gobo_layers == 0: return "No active continuous gobo program."
	if gate == "shutter_motion" and not int(sample.active_shutter_authorities if sample.active_shutter_authorities != null else 0):
		return "No active native shutter authority."
	if gate == "smoke_motion" and (viewer._active_beam_presentation != 1 or viewer._active_beam_mode != 0):
		return "The current beam renderer has no Vector Prism density clock."
	if gate == "smoke_motion" and not viewer.performance_snapshot().smoke.atmosphere_animation_active: return "Atmospheric density is already static."
	if gate == "daylight_motion" and not sample.daylight_moving: return "The daylight cycle is already static."
	return _prerequisite(viewer, row, sample)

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
			if viewer._active_beam_presentation != 1 or viewer._active_beam_mode != 0 or sample.bound_shafts == null or sample.bound_shafts == 0:
				return "Requires bound dense Vector Prism shafts. Startup alternative is --peraviz-render-isolation=no-volumetric-shafts."
		"footprints":
			if sample.bound_custom_footprints == null or sample.bound_custom_footprints == 0:
				return "No bound dense Custom Footprints. Startup alternative is --peraviz-render-isolation=no-custom-footprints."
	return ""

# Compare owner readback instead of an authored flag or an unverified lease request.
static func signature(snapshot: Dictionary, display: Dictionary, workload: Dictionary, owners: Dictionary) -> Dictionary:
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
		"footprint_layer_gate": owners.layers.get("footprints_hidden", 0) > 0,
		"shaft_layer_gate": owners.layers.get("shafts_hidden", 0) > 0, "transport": owners.transport,
		"gobo_held": owners.gobo_held, "shutter_held": owners.shutter_held, "smoke_held": owners.smoke_held, "daylight_held": owners.daylight_held}

static func requests(viewer: Node, row: Dictionary) -> Dictionary:
	if row.has("profile"):
		var values: Dictionary = viewer._performance.profile_requests(row.profile)
		# Keep the same presentation limits for an attribution comparison.
		values.erase("fps")
		return values
	if row.get("gate", "") == "combined":
		var settings: Dictionary = viewer.performance_snapshot()
		var result := {"bloom": false, "smoke": false, "extinction": false}
		if settings.render_scale > 0.5: result["scale"] = 50
		return result
	if row.has("key"): return {row.key: row.value}
	return {}
