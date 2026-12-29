#pragma once
#include "document/mvr_document.h"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/vector3.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
namespace godot {
class PeravizMvrDocument : public RefCounted {
    GDCLASS(PeravizMvrDocument, RefCounted)
    friend class PeravizLoader;
    peraviz::document::MvrDocument document_;

  protected:
    static void _bind_methods();

  public:
    bool open(const String &path);
    Dictionary fixture(const String &uuid) const;
    bool prepare(const PackedStringArray &ids, int axis, bool value);
    bool prepare_history(bool redo);
    bool prepare_patch(const String &uuid, int break_id, int universe, int address, const String &operation);
    Dictionary object_transform(const String &uuid, bool world) const;
    bool prepare_transform_component(const PackedStringArray &ids, bool world, bool rotate, int axis, double value);
    Array transform_roots(const PackedStringArray &ids);
    Array gizmo_transforms(const PackedStringArray &ids, const Vector3 &delta, const Vector3 &axis,
                           double radians, const Vector3 &pivot, bool individual);
    Array relative_transforms(const PackedStringArray &ids,const PackedFloat64Array &delta,
                              const PackedFloat64Array &angles,const PackedFloat64Array &pivot);
    bool prepare_transforms(const Array &changes, int64_t revision, bool preview = false);
    bool pending_transform() const;
    Dictionary activation_hierarchy() const;
    Array scene_objects() const;
    bool prepare_local_atmosphere(const String &before, const String &after, int64_t group = 0);
    bool pending_local_atmosphere() const;
    bool prepare_activation(const Array &rows);
    bool pending_activation() const;
    bool pending_mode() const;
    bool pending_patch() const;
    Array pending_values() const;
    bool commit();
    void cancel();
    String canonical_path();
    bool export_mvr(const String &path);
    void mark_saved();
    Dictionary state() const;
};
} // namespace godot
