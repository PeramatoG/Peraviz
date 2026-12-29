extends RefCounted

const Workload = preload("res://scripts/runtime/performance/workload.gd")
const OWNER := "diagnostics"

var _viewer: Node
var _adapter: RefCounted
var _owns_local := false
var _owns_temporal := false
var _owns_transport := false
var _layers_restored := true
var _receiver_restarted := true
var _interrupted_receiver := false
var _held := false

func configure(viewer: Node) -> void:
	_viewer = viewer

func can_acquire(row: Dictionary) -> bool:
	var gate: String = row.get("gate", "")
	var adapter := Workload.adapter(_viewer)
	if gate in ["shafts", "footprints", "combined"]:
		if adapter == null or not adapter.is_installed() or not adapter.diagnostic_layer_owner.is_empty() or adapter._diagnostic_hide_shafts or adapter._diagnostic_hide_footprints:
			return false
	if gate in ["local", "local_surface", "combined"] and not _viewer._extinction._local.diagnostic_owner.is_empty(): return false
	if needs_temporal(row) and not _owns_temporal and not _viewer.diagnostic_temporal_owner.is_empty(): return false
	return _owns_transport or transport(row, true).is_empty() or _viewer._dmx_controller.diagnostic_owner.is_empty()

static func needs_temporal(row: Dictionary) -> bool:
	return row.get("gate", "") in ["gobo_motion", "shutter_motion", "smoke_motion", "daylight_motion", "held"] or row.get("workload", "") == "held"

func transport(row: Dictionary, candidate: bool) -> String:
	if row.get("workload", "") == "held" and _viewer._dmx_controller.is_dmx_enabled(): return "hold"
	if not candidate: return ""
	match row.get("gate", ""):
		"apply_hold": return "hold"
		"receiver_off": return "off"
		"held": return "hold" if _viewer._dmx_controller.is_dmx_enabled() else ""
	return ""

func begin(row: Dictionary, candidate: bool) -> bool:
	if not can_acquire(row): return false
	var mode := transport(row, candidate)
	if not mode.is_empty() and not _owns_transport:
		_owns_transport = _viewer._dmx_controller.begin_diagnostic_transport(OWNER, mode)
		if not _owns_transport: return false
	return true

func is_ready() -> bool:
	if not _owns_transport: return true
	var controller: RefCounted = _viewer._dmx_controller
	var ready: bool = controller.diagnostic_ready(OWNER)
	if ready and controller.diagnostic_transport == "off": _interrupted_receiver = true
	return ready

func install(row: Dictionary, candidate: bool) -> bool:
	_held = row.get("workload", "") == "held"
	var gate: String = row.get("gate", "") if candidate else ""
	if gate in ["shafts", "footprints", "combined"]:
		var adapter := Workload.adapter(_viewer)
		if adapter == null or not adapter.acquire_diagnostic_layers(OWNER): return false
		_adapter = adapter
		if not _adapter.set_diagnostic_consumers(OWNER, gate != "footprints", gate != "shafts"): return false
	if gate in ["local", "local_surface", "combined"]:
		var local: RefCounted = _viewer._extinction._local
		if not local.diagnostic_owner.is_empty(): return false
		local.diagnostic_owner = OWNER
		_owns_local = true
		if not Workload.set_local_gate(_viewer, OWNER, "local" if gate == "combined" else gate): return false
	if needs_temporal(row) and not _owns_temporal and (candidate or _held):
		if not _viewer.diagnostic_temporal_owner.is_empty(): return false
		_viewer.diagnostic_temporal_owner = OWNER
		_owns_temporal = true
		var all: bool = gate == "held" or row.get("workload", "") == "held"
		_viewer.diagnostic_gobo_hold = all or gate == "gobo_motion"
		_viewer.diagnostic_shutter_hold = all or gate == "shutter_motion"
		_viewer._fake_smoke.set_diagnostic_motion_hold(all or gate == "smoke_motion")
		if _viewer.day_night_environment_controller != null:
			_viewer.day_night_environment_controller.diagnostic_time_hold = all or gate == "daylight_motion"
	return true

func valid() -> bool:
	if _adapter != null and (_adapter != Workload.adapter(_viewer) or _adapter.diagnostic_layer_owner != OWNER): return false
	if _owns_local and _viewer._extinction._local.diagnostic_owner != OWNER: return false
	if _owns_temporal and _viewer.diagnostic_temporal_owner != OWNER: return false
	return not _owns_transport or _viewer._dmx_controller.diagnostic_owner == OWNER

func release(window_only: bool = false) -> bool:
	if _adapter != null:
		_layers_restored = _adapter.release_diagnostic_layers(OWNER) and _layers_restored
		_adapter = null
	if _owns_local:
		_owns_local = false
		if _viewer._extinction._local.diagnostic_owner != OWNER:
			_layers_restored = false
		else:
			_layers_restored = Workload.set_local_gate(_viewer, OWNER, "") and _layers_restored
			_viewer._extinction._local.diagnostic_owner = ""
	if _owns_temporal and not (_held and window_only):
		_owns_temporal = false
		if _viewer.diagnostic_temporal_owner != OWNER:
			_layers_restored = false
		else:
			_viewer.diagnostic_gobo_hold = false
			_viewer.diagnostic_shutter_hold = false
			_viewer._fake_smoke.set_diagnostic_motion_hold(false)
			if _viewer.day_night_environment_controller != null: _viewer.day_night_environment_controller.diagnostic_time_hold = false
			_viewer.diagnostic_temporal_owner = ""
	if _owns_transport and not (_held and window_only):
		_owns_transport = false
		_receiver_restarted = _viewer._dmx_controller.release_diagnostic_transport(OWNER) and _receiver_restarted
	if not window_only: _held = false
	return _layers_restored and _receiver_restarted

func restoration() -> Dictionary:
	return {"layers_and_temporal_released": _layers_restored, "receiver_restart_ok": _receiver_restarted,
		"receiver_interrupted": _interrupted_receiver}
