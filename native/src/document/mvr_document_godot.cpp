#include "document/mvr_document_godot.h"
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include "coordinate_mapper.h"
namespace godot {
namespace {
// Publish bounded ordered canonical entries without exposing source XML buffers.
Array patch_rows(const peraviz::document::PatchState &entries) {
    Array rows;
    for (const auto &entry : entries) {
        Dictionary row;
        row["break"] = entry.break_id;
        row["universe"] = entry.universe;
        row["address"] = entry.address;
        row["explicit_break"] = entry.explicit_break;
        row["text"] = String::utf8(entry.text.c_str());
        row["dotted"] = entry.dotted;
        rows.push_back(row);
    }
    return rows;
}
// Publish precise MVR matrices as four ordered triplets.
PackedFloat64Array matrix_values(const peraviz::document::Placement &m) {
    PackedFloat64Array out;
    for (const auto &column : m.columns)
        for (double value : column) out.push_back(value);
    return out;
}

// Use the importer's basis and translation mapping for live presentation.
Transform3D runtime_transform(const peraviz::document::Placement &m) {
    Matrix matrix;
    for (int axis=0; axis<3; ++axis) {
        matrix.u[axis]=float(m.columns[0][axis]); matrix.v[axis]=float(m.columns[1][axis]);
        matrix.w[axis]=float(m.columns[2][axis]); matrix.o[axis]=float(m.columns[3][axis]);
    }
    const auto mapped=peraviz::coordinate_mapper::to_godot_transform(matrix);
    const auto vec=[](const peraviz::Vec3 &v) { return Vector3(v.x,v.y,v.z); };
    return Transform3D(Basis(vec(mapped.basis_x),vec(mapped.basis_y),vec(mapped.basis_z)),vec(mapped.position));
}
// Reverse the importer's right-handed axis remap for viewport world vectors.
peraviz::document::Axis3 source_axis(const Vector3 &v) { return {v.x,-v.z,v.y}; }

// Reuse the importer's vector remap for orientation columns and insertion points.
Vector3 mapped_axis(const peraviz::document::Axis3 &v) {
    const auto m=peraviz::coordinate_mapper::map_source_vector_to_godot({float(v[0]),float(v[1]),float(v[2])});
    return {m[0],m[1],m[2]};
}

// Marshal the selected canonical identities without referring to scene nodes.
std::vector<std::string> canonical_selection(const PackedStringArray &ids) {
    std::vector<std::string> result;
    for (int64_t i=0;i<ids.size();++i) result.emplace_back(ids[i].utf8().get_data());
    return result;
}

} // namespace

// Expose bounded document operations; no XML or binary resource buffers cross into Godot.
void PeravizMvrDocument::_bind_methods() {
    ClassDB::bind_method(D_METHOD("open", "path"), &PeravizMvrDocument::open);
    ClassDB::bind_method(D_METHOD("fixture", "uuid"), &PeravizMvrDocument::fixture);
    ClassDB::bind_method(D_METHOD("prepare", "ids", "axis", "value"), &PeravizMvrDocument::prepare);
    ClassDB::bind_method(D_METHOD("prepare_history", "redo"), &PeravizMvrDocument::prepare_history);
    ClassDB::bind_method(D_METHOD("prepare_patch", "uuid", "break_id", "universe", "address", "operation"),
                         &PeravizMvrDocument::prepare_patch);
    ClassDB::bind_method(D_METHOD("object_transform","uuid","world"), &PeravizMvrDocument::object_transform);
    ClassDB::bind_method(D_METHOD("prepare_transform_component","ids","world","rotate","axis","value"), &PeravizMvrDocument::prepare_transform_component);
    ClassDB::bind_method(D_METHOD("transform_roots","ids"), &PeravizMvrDocument::transform_roots);
    ClassDB::bind_method(D_METHOD("gizmo_transforms","ids","delta","axis","radians","pivot","individual"), &PeravizMvrDocument::gizmo_transforms);
    ClassDB::bind_method(D_METHOD("relative_transforms","ids","delta_metres","angles","pivot_metres"), &PeravizMvrDocument::relative_transforms);
    ClassDB::bind_method(D_METHOD("prepare_transforms","changes","revision","preview"), &PeravizMvrDocument::prepare_transforms, DEFVAL(false));
    ClassDB::bind_method(D_METHOD("scene_objects"), &PeravizMvrDocument::scene_objects);
    ClassDB::bind_method(D_METHOD("activation_hierarchy"), &PeravizMvrDocument::activation_hierarchy);
    ClassDB::bind_method(D_METHOD("prepare_local_atmosphere", "before", "after", "group"), &PeravizMvrDocument::prepare_local_atmosphere, DEFVAL(0));
    ClassDB::bind_method(D_METHOD("pending_local_atmosphere"), &PeravizMvrDocument::pending_local_atmosphere);
    ClassDB::bind_method(D_METHOD("prepare_activation", "rows"), &PeravizMvrDocument::prepare_activation);
    ClassDB::bind_method(D_METHOD("pending_activation"), &PeravizMvrDocument::pending_activation);
    ClassDB::bind_method(D_METHOD("pending_transform"), &PeravizMvrDocument::pending_transform);
    ClassDB::bind_method(D_METHOD("pending_mode"), &PeravizMvrDocument::pending_mode);
    ClassDB::bind_method(D_METHOD("pending_patch"), &PeravizMvrDocument::pending_patch);
    ClassDB::bind_method(D_METHOD("pending_values"), &PeravizMvrDocument::pending_values);
    ClassDB::bind_method(D_METHOD("commit"), &PeravizMvrDocument::commit);
    ClassDB::bind_method(D_METHOD("cancel"), &PeravizMvrDocument::cancel);
    ClassDB::bind_method(D_METHOD("canonical_path"), &PeravizMvrDocument::canonical_path);
    ClassDB::bind_method(D_METHOD("export_mvr", "path"), &PeravizMvrDocument::export_mvr);
    ClassDB::bind_method(D_METHOD("mark_saved"), &PeravizMvrDocument::mark_saved);
    ClassDB::bind_method(D_METHOD("state"), &PeravizMvrDocument::state);
}
// Open one scene-owned immutable source snapshot.
bool PeravizMvrDocument::open(const String &path) {
    return document_.open(std::filesystem::u8path(path.utf8().get_data()));
}
// Publish only indexed fixture metadata and an explicit editing rejection reason.
Dictionary PeravizMvrDocument::fixture(const String &uuid) const {
    Dictionary result;
    auto f = document_.fixture(uuid.utf8().get_data());
    result["editable"] = f && f->reason.empty();
    result["reason"] = String::utf8(f                   ? f->reason.c_str()
                                    : document_.ready() ? "Not a canonical source Fixture UUID"
                                                        : document_.error().c_str());
    if (f) {
        result["uuid"] = String::utf8(f->uuid.c_str());
        result["patch_editable"] = f->reason.empty() && f->patch_reason.empty();
        result["patch_reason"] = String::utf8((f->reason.empty() ? f->patch_reason : f->reason).c_str());
        result["gdtf_spec"] = String::utf8(f->gdtf_spec.c_str());
        result["dmx_mode"] = String::utf8(f->current_mode.name.c_str());
        result["dmx_mode_present"] = f->current_mode.present;
        result["mode_reason"] = String::utf8((f->reason.empty() ? f->mode_reason : f->reason).c_str());
        result["addresses"] = patch_rows(f->current_patch);
        for (int axis = 0; axis < 2; ++axis) {
            const String prefix = axis ? "tilt" : "pan";
            result[prefix] = f->current[axis].value;
            result[prefix + String("_present")] = f->current[axis].present;
            result[prefix + String("_valid")] = f->current[axis].valid;
        }
    }
    return result;
}
// Stage one atomic command for the complete validated selection.
bool PeravizMvrDocument::prepare(const PackedStringArray &ids, int axis, bool value) {
    std::vector<std::string> selection;
    for (int64_t i = 0; i < ids.size(); ++i)
        selection.emplace_back(ids[i].utf8().get_data());
    return document_.prepare(selection, axis, value);
}
// Stage a typed source-preserving patch command in the existing history.
bool PeravizMvrDocument::prepare_patch(const String &uuid, int break_id, int universe, int address,
                                       const String &operation) {
    return document_.prepare_patch(uuid.utf8().get_data(), break_id, universe, address,
                                   operation.utf8().get_data());
}
// Read editable coordinates without round-tripping through Node3D or Euler/scale reconstruction.
Dictionary PeravizMvrDocument::object_transform(const String &uuid, bool world) const {
    Dictionary out;
    out["editable"]=false;
    const auto *object=document_.object(uuid.utf8().get_data());
    if (!object || object->layer) {
        out["reason"]="Select an editable canonical MVR scene object.";
        return out;
    }
    std::string reason;
    const auto placement=document_.placement(*object,world,&reason);
    const auto frame=placement?peraviz::document::orientation(*placement):std::nullopt;
    if (!frame) {
        out["reason"]=String::utf8(reason.empty()?"Cannot extract an orientation from the composed matrix.":reason.c_str());
        return out;
    }
    out["editable"]=true;
    out["type"]=String::utf8(object->type.c_str());
    out["matrix"]=matrix_values(object->current.matrix);
    PackedFloat64Array components;
    for (double value:placement->columns[3]) components.push_back(value/1000.0);
    for (double value:peraviz::document::euler_degrees(*frame)) components.push_back(value);
    out["components"]=components;
    return out;
}

// Stage an absolute component edit for the complete selection.
bool PeravizMvrDocument::prepare_transform_component(const PackedStringArray &ids,bool world,bool rotate,int axis,double value) {
    std::vector<std::string> selection;
    for (int64_t i=0;i<ids.size();++i) selection.emplace_back(ids[i].utf8().get_data());
    return document_.prepare_component(selection,world,rotate,axis,value);
}

// Reports canonical insertion points and proper authored world axes for the selection roots.
Array PeravizMvrDocument::transform_roots(const PackedStringArray &ids) {
    Array out;
    for (const auto *root:document_.selection_roots(canonical_selection(ids))) {
        const auto placed=document_.placement(*root,true);
        const auto frame=placed?peraviz::document::orientation(*placed):std::nullopt;
        if (!frame) return {};
        Dictionary row;
        row["uuid"]=String::utf8(root->uuid.c_str());
        row["origin"]=mapped_axis(placed->columns[3])*0.001;
        row["axes"]=Basis(mapped_axis(frame->columns[0]),mapped_axis(frame->columns[1]),mapped_axis(frame->columns[2]));
        out.push_back(row);
    }
    return out;
}

// Plans a viewport world delta with the same matrix validation as numeric placement.
Array PeravizMvrDocument::gizmo_transforms(const PackedStringArray &ids,const Vector3 &delta,const Vector3 &axis,
        double radians,const Vector3 &pivot,bool individual) {
    Array out;
    const auto turn=peraviz::document::axis_rotation(source_axis(axis),radians);
    if (!turn) return out;
    const auto result=document_.rigid_transforms(canonical_selection(ids),source_axis(delta),*turn,source_axis(pivot),individual);
    if (!result) return out;
    for (const auto &change:*result) {
        Dictionary row;
        row["object_uuid"]=String::utf8(change.uuid.c_str());
        row["matrix"]=matrix_values(change.matrix);
        out.push_back(row);
    }
    return out;
}

// Builds candidate matrices for a future shared-pivot interaction.
Array PeravizMvrDocument::relative_transforms(const PackedStringArray &ids,const PackedFloat64Array &delta,
        const PackedFloat64Array &angles,const PackedFloat64Array &pivot) {
    Array out;
    if (delta.size()!=3 || angles.size()!=3 || pivot.size()!=3) return out;
    std::vector<std::string> selection;
    for (int64_t i=0;i<ids.size();++i) selection.emplace_back(ids[i].utf8().get_data());
    const auto result=document_.relative_transforms(selection,{delta[0],delta[1],delta[2]},
        {angles[0],angles[1],angles[2]},{pivot[0],pivot[1],pivot[2]});
    if (!result) return out;
    for (const auto &change:*result) {
        Dictionary row;
        row["object_uuid"]=String::utf8(change.uuid.c_str());
        row["matrix"]=matrix_values(change.matrix);
        out.push_back(row);
    }
    return out;
}

// Accept revision-checked matrices from callers that do not own scene nodes.
bool PeravizMvrDocument::prepare_transforms(const Array &changes,int64_t revision,bool preview) {
    std::vector<peraviz::document::TransformRequest> requests;
    if (changes.size()>100000 || revision<0) { document_.cancel(); return false; }
    for (int64_t i=0;i<changes.size();++i) {
        if (changes[i].get_type()!=Variant::DICTIONARY) { document_.cancel(); return false; }
        const Dictionary row=changes[i];
        const Variant raw=row.get("matrix",Variant());
        if (raw.get_type()!=Variant::PACKED_FLOAT64_ARRAY) { document_.cancel(); return false; }
        const PackedFloat64Array values=raw;
        if (values.size()!=12) { document_.cancel(); return false; }
        peraviz::document::TransformRequest request;
        request.uuid=String(row.get("object_uuid","")).utf8().get_data();
        for (int j=0;j<12;++j) request.matrix.columns[j/3][j%3]=values[j];
        requests.push_back(std::move(request));
    }
    return document_.prepare_transforms(requests,uint64_t(revision),preview);
}

// Projects authored objects and diagnostic rows without exposing source ranges for editing.
Array PeravizMvrDocument::scene_objects() const {
    Array rows;
    if (!document_.ready()) return rows;
    for (const auto *object : document_.scene_objects()) {
        Dictionary row;
        row["source_id"]=object->element;
        row["parent_id"]=object->parent_element;
        row["uuid"]=String::utf8(object->uuid.c_str());
        row["name"]=String::utf8(object->name.c_str());
        row["type"]=String::utf8(object->type.c_str());
        row["fixture_id"]=String::utf8(object->fixture_id.c_str());
        row["unique_uuid"]=object->unique_uuid;
        row["activation_reason"]=String::utf8(object->activation_reason.c_str());
        rows.append(row);
    }
    return rows;
}

// Return the source-owned UUID relationships used by project-local activation.
Dictionary PeravizMvrDocument::activation_hierarchy() const {
    Dictionary hierarchy;
    for (const auto &[uuid,parent]:document_.activation_hierarchy())
        hierarchy[String::utf8(uuid.c_str())]=String::utf8(parent.c_str());
    return hierarchy;
}

// Marshal staged history descriptors without storing activation values in the document.
bool PeravizMvrDocument::prepare_activation(const Array &rows) {
    if (rows.size()>100000) return false;
    std::vector<peraviz::document::Change> changes;
    for (int64_t i=0;i<rows.size();++i) {
        if (rows[i].get_type()!=Variant::DICTIONARY) return false;
        const Dictionary row=rows[i];
        if (!row.has("object_uuid") || !row.has("enabled") || !row.has("previous_enabled")) return false;
        peraviz::document::Change change;
        change.kind=peraviz::document::Change::Kind::Activation;
        change.uuid=String(row["object_uuid"]).utf8().get_data();
        change.enabled_before=bool(row["previous_enabled"]);
        change.enabled_after=bool(row["enabled"]);
        changes.push_back(std::move(change));
    }
    return document_.prepare_activation(changes);
}

// Marshal bounded presentation snapshots into the shared command history.
bool PeravizMvrDocument::prepare_local_atmosphere(const String &before, const String &after, int64_t group) {
    return document_.prepare_local_atmosphere(before.utf8().get_data(), after.utf8().get_data(), group);
}

// Select project atmosphere restoration before entering canonical fixture handling.
bool PeravizMvrDocument::pending_local_atmosphere() const { return document_.pending_local_atmosphere(); }

// Identify a project-local command before applying its external state.
bool PeravizMvrDocument::pending_activation() const { return document_.pending_activation(); }

// Select the placement transaction for new edits and history.
bool PeravizMvrDocument::pending_transform() const { return document_.pending_transform(); }
// Report whether history staged a mode command for the loader transaction.
bool PeravizMvrDocument::pending_mode() const { return document_.pending_mode(); }
// Select the patch transaction boundary without interpreting commands in GDScript.
bool PeravizMvrDocument::pending_patch() const { return document_.pending_patch(); }
// Stage an existing history operation without losing its previous XML absence.
bool PeravizMvrDocument::prepare_history(bool redo) { return document_.prepare_history(redo); }
// Publish prospective canonical states for a synchronous native runtime transaction.
Array PeravizMvrDocument::pending_values() const {
    Array result;
    for (const auto &change : document_.pending()) {
        if (change.kind==peraviz::document::Change::Kind::LocalAtmosphere) {
            Dictionary row;
            row["previous_atmosphere"] = String::utf8(change.atmosphere_before.c_str());
            row["atmosphere"] = String::utf8(change.atmosphere_after.c_str());
            result.push_back(row);
            continue;
        }
        if (change.kind==peraviz::document::Change::Kind::Activation) {
            Dictionary row;
            row["object_uuid"]=String::utf8(change.uuid.c_str());
            row["previous_enabled"]=change.enabled_before;
            row["enabled"]=change.enabled_after;
            result.push_back(row);
            continue;
        }
        if (change.kind==peraviz::document::Change::Kind::Transform) {
            const auto *object=document_.object(change.uuid);
            Dictionary row;
            row["type"]="set_transform";
            row["object_uuid"]=String::utf8(change.uuid.c_str());
            row["previous_matrix"]=matrix_values(change.matrix_before.matrix);
            row["matrix"]=matrix_values(change.matrix_after.matrix);
            row["matrix_present"]=change.matrix_after.present;
            row["previous_matrix_present"]=change.matrix_before.present;
            row["runtime_before"]=runtime_transform(*document_.presentation_placement(*object,change.matrix_before.matrix));
            row["runtime_transform"]=runtime_transform(*document_.presentation_placement(*object,change.matrix_after.matrix));
            result.push_back(row);
            continue;
        }
        auto f = document_.fixture(change.uuid);
        auto values = f->current;
        if (change.kind == peraviz::document::Change::Kind::Inversion)
            values[change.axis] = change.after;
        Dictionary row;
        row["fixture_uuid"] = String::utf8(f->uuid.c_str());
        row["type"] = change.kind==peraviz::document::Change::Kind::Mode?"set_dmx_mode":
            change.kind==peraviz::document::Change::Kind::Patch?"set_dmx_patch":
            change.axis?"set_tilt_inversion":"set_pan_inversion";
        if (change.kind==peraviz::document::Change::Kind::Mode) {
            row["previous_mode"]=String::utf8(change.mode_before.name.c_str());
            row["mode"]=String::utf8(change.mode_after.name.c_str());
            row["mode_present"]=change.mode_after.present;
            row["previous_mode_present"]=change.mode_before.present;
        }
        if (change.kind == peraviz::document::Change::Kind::Patch) {
            row["addresses"] = patch_rows(change.patch_after);
            row["previous_addresses"] = patch_rows(change.patch_before);
            row["patch_break"] = change.patch_break;
        }
        for (int axis = 0; axis < 2; ++axis) {
            String p = axis ? "tilt" : "pan";
            row[p] = values[axis].value;
            row[p + String("_present")] = values[axis].present;
        }
        result.push_back(row);
    }
    return result;
}
// Commit a staged command after its runtime configuration has been accepted.
bool PeravizMvrDocument::commit() { return !document_.pending_mode() && !document_.pending_transform() && document_.commit(); }
// Cancel an unapplied command with no history or document changes.
void PeravizMvrDocument::cancel() { document_.cancel(); }
// Return the single cached canonical serialization, without copying its binary contents into Godot.
String PeravizMvrDocument::canonical_path() {
    return String::utf8(document_.canonical_archive().u8string().c_str());
}
// Export to a new destination using verified streaming archive preservation.
bool PeravizMvrDocument::export_mvr(const String &path) {
    return document_.export_mvr(std::filesystem::u8path(path.utf8().get_data()));
}
// Mark only successful project saves as clean.
void PeravizMvrDocument::mark_saved() { document_.mark_saved(); }
// Publish constant-size session metadata for menus and title updates.
Dictionary PeravizMvrDocument::state() const {
    Dictionary d;
    d["ready"] = document_.ready();
    d["dirty"] = document_.dirty();
    d["revision"] = int64_t(document_.revision());
    d["can_undo"] = document_.can_undo();
    d["can_redo"] = document_.can_redo();
    d["error"] = String::utf8(document_.error().c_str());
    return d;
}
} // namespace godot
