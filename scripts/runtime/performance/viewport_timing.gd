extends RefCounted

# Keep one refcount on the actual viewport. No global registry retains released viewports.
const OWNER_COUNT := &"_peraviz_render_timing_owners"
var _viewport: WeakRef

func acquire(viewport: Viewport) -> void:
	release()
	if viewport == null or DisplayServer.get_name() == "headless": return
	_viewport = weakref(viewport)
	var count: int = viewport.get_meta(OWNER_COUNT, 0)
	if count == 0:
		RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
	viewport.set_meta(OWNER_COUNT, count + 1)

func release() -> void:
	if _viewport == null: return
	_drop(_viewport)
	_viewport = null

static func _drop(viewport_ref: WeakRef) -> void:
	var viewport := viewport_ref.get_ref() as Viewport
	if viewport == null: return
	var count: int = viewport.get_meta(OWNER_COUNT, 1)
	if count <= 1:
		viewport.remove_meta(OWNER_COUNT)
		RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), false)
	else:
		viewport.set_meta(OWNER_COUNT, count - 1)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _viewport != null: _drop(_viewport)
