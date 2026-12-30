#include "peraviz_version.h"
#include "peraviz_loader.h"
#include "coordinate_mapper.h"
#include "document/mvr_document_godot.h"
#include <chrono>
#include <algorithm>
#include "scene_setup_options.h"
#include "runtime/compiled_runtime_scene_codec.h"
#include "runtime/color_science.h"
#include "runtime/shutter_diagnostics_godot.h"

#include "mvr_scene_loader.h"
#include "mesh_3ds_loader.h"
#include "table_model/runtime_table.h"

#ifdef PERAVIZ_ENABLE_DMX
#include "dmx/fixture_dmx_binding.h"
#include "dmx/gdtf_control_offsets_resolver.h"
#include "gdtf_runtime/runtime_scene_compiler.h"
#include "gdtf_runtime/gdtf_geometry_identity.h"
#include "runtime/visual_runtime_types.h"
#include "presentation/control_groups.h"
#include "presentation/render_group_manifest.h"
#endif

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <type_traits>
#include <unordered_map>

namespace {

// Converts fixture patch records into a Godot Array of dictionaries.
godot::Array serialize_fixture_patches(const peraviz::SceneModel &model) {
    godot::Array out;
    out.resize(static_cast<int64_t>(model.fixture_patches.size()));
    int64_t index = 0;
    for (const auto &patch : model.fixture_patches) {
        godot::Dictionary d;
        d["fixture_uuid"] = godot::String::utf8(patch.fixture_uuid.c_str());
        d["invert_pan"] = patch.invert_pan.value;d["invert_pan_present"]=patch.invert_pan.present;d["invert_pan_valid"]=patch.invert_pan.valid;
        d["invert_tilt"] = patch.invert_tilt.value;d["invert_tilt_present"]=patch.invert_tilt.present;d["invert_tilt_valid"]=patch.invert_tilt.valid;
        d["mvr_universe"] = patch.mvr_universe;
        d["mvr_address"] = patch.mvr_address;
        d["dmx_mode"] = godot::String::utf8(patch.dmx_mode.c_str());
        d["gdtf_path"] = godot::String::utf8(patch.gdtf_path.c_str());
        d["dmx_import_error"] = godot::String::utf8(patch.dmx_import_error.c_str());
        godot::Array entries;
        for (const auto &entry : patch.addresses) {
            godot::Dictionary address;
            address["mvr_break"]=entry.mvr_break; address["universe"]=entry.universe; address["address"]=entry.address;
            address["order"]=entry.order; address["explicit_break"]=entry.explicit_break;
            entries.push_back(address);
        }
        d["addresses"]=entries;
        out[index++] = d;
    }
    return out;
}


// Converts a runtime table cell value into a Godot Variant.
godot::Variant to_variant(const peraviz::table_model::RuntimeCellValue &value) {
    return std::visit([](const auto &cell) -> godot::Variant {
        using T = std::decay_t<decltype(cell)>;
        if constexpr (std::is_same_v<T, std::monostate>) {
            return godot::Variant();
        } else if constexpr (std::is_same_v<T, std::string>) {
            return godot::String::utf8(cell.c_str());
        } else {
            return cell;
        }
    }, value);
}

// Converts a Godot Variant into a runtime table cell value.
peraviz::table_model::RuntimeCellValue from_variant(const godot::Variant &value) {
    switch (value.get_type()) {
        case godot::Variant::NIL:
            return std::monostate{};
        case godot::Variant::BOOL:
            return static_cast<bool>(value);
        case godot::Variant::INT:
            return static_cast<int64_t>(value);
        case godot::Variant::FLOAT:
            return static_cast<double>(value);
        case godot::Variant::STRING:
            return std::string(godot::String(value).utf8().get_data());
        default:
            return std::string(godot::String(value).utf8().get_data());
    }
}

// Serializes a runtime table schema for Godot scripts.
godot::Dictionary serialize_runtime_table_schema(const peraviz::table_model::RuntimeTable &table) {
    godot::Dictionary out;
    const auto &schema = table.schema();
    out["table_id"] = godot::String::utf8(schema.table_id.c_str());
    out["schema_version"] = schema.schema_version;
    out["column_count"] = schema.column_count();
    godot::Array columns;
    columns.resize(schema.column_count());
    for (int index = 0; index < schema.column_count(); ++index) {
        const auto *column = schema.column_at(index);
        godot::Dictionary item;
        item["index"] = column->index;
        item["name"] = godot::String::utf8(column->name.c_str());
        item["value_kind"] = godot::String(peraviz::table_model::to_string(column->value_kind));
        columns[index] = item;
    }
    out["columns"] = columns;
    return out;
}

// Serializes one runtime table row for Godot scripts.
godot::Dictionary serialize_runtime_table_row(const std::string &row_uuid, const peraviz::table_model::RuntimeTableRow &row) {
    godot::Dictionary out;
    out["row_uuid"] = godot::String::utf8(row_uuid.c_str());
    godot::Array cells;
    cells.resize(static_cast<int64_t>(row.size()));
    for (int64_t index = 0; index < static_cast<int64_t>(row.size()); ++index) {
        cells[index] = to_variant(row[static_cast<std::size_t>(index)]);
    }
    out["cells"] = cells;
    return out;
}

} // namespace

namespace godot {

// Returns packaging metadata without accessing Git or the host filesystem at runtime.
Dictionary PeravizLoader::diagnostics_build_info() const {
    Dictionary info;
    info["version"] = peraviz::kApplicationVersion;
    info["commit"] = PERAVIZ_BUILD_COMMIT;
    info["tree"] = PERAVIZ_BUILD_TREE;
    return info;
}

// Registers class methods so they are callable from Godot scripts.
void PeravizLoader::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_sacn_input", "enabled"), &PeravizLoader::set_sacn_input);
    ClassDB::bind_method(D_METHOD("diagnostics_build_info"), &PeravizLoader::diagnostics_build_info);
    ClassDB::bind_method(D_METHOD("commit_document_transforms", "document"), &PeravizLoader::commit_document_transforms);
    ClassDB::bind_method(D_METHOD("sync_document_inversions","values"), &PeravizLoader::sync_document_inversions);
    ClassDB::bind_method(D_METHOD("stage_document_mode", "document", "uuid", "name", "universe_offset", "assignments"),
                         &PeravizLoader::stage_document_mode, DEFVAL(Array()));
    ClassDB::bind_method(D_METHOD("cancel_document_mode"), &PeravizLoader::cancel_document_mode);
    ClassDB::bind_method(D_METHOD("document_mode_catalog", "uuid"), &PeravizLoader::document_mode_catalog);
    ClassDB::bind_method(D_METHOD("document_mode_has_potential_overlap", "uuid", "mode", "assignments"),
                         &PeravizLoader::document_mode_has_potential_overlap, DEFVAL(Array()));
    ClassDB::bind_method(D_METHOD("preview_document_mode", "uuid", "mode", "universe_offset"),
                         &PeravizLoader::preview_document_mode);
    ClassDB::bind_method(D_METHOD("document_patch_info", "uuid"), &PeravizLoader::document_patch_info);
    ClassDB::bind_method(D_METHOD("stage_document_patch", "uuid", "entries", "universe_offset", "document"),
                         &PeravizLoader::stage_document_patch, DEFVAL(Variant()));
    ClassDB::bind_method(D_METHOD("cancel_document_patch"), &PeravizLoader::cancel_document_patch);
    ClassDB::bind_method(D_METHOD("set_gdtf_model_detail", "detail"), &PeravizLoader::set_gdtf_model_detail);
    ClassDB::bind_method(D_METHOD("set_dmx_auto_span_policy", "policy"), &PeravizLoader::set_dmx_auto_span_policy);
    ClassDB::bind_method(D_METHOD("get_dmx_auto_span_policy"), &PeravizLoader::get_dmx_auto_span_policy);
    ClassDB::bind_method(D_METHOD("begin_load_mvr", "path", "universe_offset"), &PeravizLoader::begin_load_mvr, DEFVAL(-1));
    ClassDB::bind_method(D_METHOD("get_load_phase"), &PeravizLoader::get_load_phase);
    ClassDB::bind_method(D_METHOD("is_load_mvr_ready"), &PeravizLoader::is_load_mvr_ready);
    ClassDB::bind_method(D_METHOD("finish_load_mvr"), &PeravizLoader::finish_load_mvr);
    ClassDB::bind_method(D_METHOD("get_load_metrics"), &PeravizLoader::get_load_metrics);
    ClassDB::bind_method(D_METHOD("load_mvr", "path", "peraviz_debug_baseline", "peraviz_debug_coords"), &PeravizLoader::load_mvr);
    ClassDB::bind_method(D_METHOD("load_3ds_mesh_data", "path"), &PeravizLoader::load_3ds_mesh_data);
    ClassDB::bind_method(D_METHOD("get_fixtures_patch"), &PeravizLoader::get_fixtures_patch);
    ClassDB::bind_method(D_METHOD("get_runtime_table_schema", "table_id"), &PeravizLoader::get_runtime_table_schema);
    ClassDB::bind_method(D_METHOD("get_runtime_table_rows", "table_id"), &PeravizLoader::get_runtime_table_rows);
    ClassDB::bind_method(D_METHOD("get_runtime_table_row", "table_id", "row_uuid"), &PeravizLoader::get_runtime_table_row);
    ClassDB::bind_method(D_METHOD("get_runtime_table_cell", "table_id", "row_uuid", "column_index"), &PeravizLoader::get_runtime_table_cell);
    ClassDB::bind_method(D_METHOD("set_runtime_table_cell_for_test", "table_id", "row_uuid", "column_index", "value"), &PeravizLoader::set_runtime_table_cell_for_test);
    ClassDB::bind_method(D_METHOD("build_fixture_dmx_bindings", "universe_offset"),
                         &PeravizLoader::build_fixture_dmx_bindings,
                         DEFVAL(-1));
    ClassDB::bind_method(D_METHOD("compile_visual_runtime_scene", "universe_offset"),
                         &PeravizLoader::compile_visual_runtime_scene,
                         DEFVAL(-1));
    // Deprecated alias kept for one release to avoid breaking existing scripts/scenes.
    ClassDB::bind_method(D_METHOD("build_fixture_dimmer_bindings", "universe_offset"),
                         &PeravizLoader::build_fixture_dimmer_bindings,
                         DEFVAL(-1));
}

// Selects the next import's authored model quality; an active task keeps its snapshot.
bool PeravizLoader::set_gdtf_model_detail(const String &detail) {
    if (preparation_.valid()) return false;
    if (detail == "default") model_detail_ = peraviz::GdtfModelDetail::Default;
    else if (detail == "low") model_detail_ = peraviz::GdtfModelDetail::Low;
    else if (detail == "high") model_detail_ = peraviz::GdtfModelDetail::High;
    else return false;
    return true;
}

// Changes only setup configuration; prepared generations are reused only with an exact policy match.
bool PeravizLoader::set_dmx_auto_span_policy(const String &policy) {
#ifdef PERAVIZ_ENABLE_DMX
    bool valid=false;
    const auto parsed=peraviz::gdtf_runtime::parse_auto_span_policy(policy.utf8().get_data(),&valid);
    auto_span_policy_=peraviz::gdtf_runtime::auto_span_policy_id(parsed);
    return valid;
#else
    auto_span_policy_="auto_safe";
    return false;
#endif
}
// Exposes the normalized project identifier without modifying canonical source addresses.
String PeravizLoader::get_dmx_auto_span_policy() const { return String::utf8(auto_span_policy_.c_str()); }

// Starts one owned CPU import; future destruction joins before loader data can disappear.
bool PeravizLoader::begin_load_mvr(const String &path, int universe_offset) {
    if (preparation_.valid()) return false;
    const std::string native_path(path.utf8().get_data());
#ifdef PERAVIZ_ENABLE_DMX
    peraviz::dmx::clear_fixture_control_offsets_cache();
#endif
    staged_patch_.reset();
    cancel_document_mode();
    mode_catalogs_.clear();
    prepared_.reset();
    load_metrics_.clear();
    load_progress_ = std::make_shared<std::atomic<peraviz::SceneSetupPhase>>(peraviz::SceneSetupPhase::ArchiveGeometry);
    preparation_=std::async(std::launch::async, [native_path, universe_offset=peraviz::dmx::InputMapping(universe_offset,sacn_input_), progress=load_progress_, detail=model_detail_, policy=auto_span_policy_] {
        return peraviz::prepare_scene_setup(native_path,universe_offset,progress,detail,policy);
    });
    return true;
}

// Polls completion without waiting or touching the worker-owned result.
bool PeravizLoader::is_load_mvr_ready() const {
    return preparation_.valid() && preparation_.wait_for(std::chrono::seconds(0))==std::future_status::ready;
}

// Reports only an atomic phase token; worker-owned fixture data remains inaccessible until transfer.
String PeravizLoader::get_load_phase() const {
    if (!load_progress_) return "loading_feedback";
    switch (load_progress_->load(std::memory_order_relaxed)) {
        case peraviz::SceneSetupPhase::ArchiveGeometry: return "native_mvr";
        case peraviz::SceneSetupPhase::CompileMode: return "mode_compile";
        case peraviz::SceneSetupPhase::ControlGroups: return "control_groups";
        case peraviz::SceneSetupPhase::RenderGroups: return "render_groups";
        case peraviz::SceneSetupPhase::Complete: return "node_payload";
    }
    return "loading_feedback";
}

// Transfers completed immutable CPU data exactly once; engine data stays on this thread.
Array PeravizLoader::finish_load_mvr() {
    if (!is_load_mvr_ready()) return {};
    try {
        prepared_=preparation_.get();
    } catch (const std::exception &error) {
        UtilityFunctions::push_error("MVR preparation failed: ",error.what());
        return {};
    }
    last_scene_model_=std::move(prepared_->model);
    load_metrics_["native_mvr_ms"]=prepared_->load_ms;
    return serialize_scene_nodes(false,false);
}

// Retains the synchronous reference/debug import contract for native and test consumers.
Array PeravizLoader::load_mvr(const String &path, bool peraviz_debug_baseline,
                              bool peraviz_debug_coords) {
#ifdef PERAVIZ_ENABLE_DMX
    peraviz::dmx::clear_fixture_control_offsets_cache();
#endif
    if (preparation_.valid()) return {};
    staged_patch_.reset();
    cancel_document_mode();
    mode_catalogs_.clear();
    prepared_.reset();
    load_metrics_.clear();
    const auto load_start = std::chrono::steady_clock::now();
    last_scene_model_ = peraviz::load_mvr(std::string(path.utf8().get_data()),
                                          peraviz_debug_baseline,
                                          peraviz_debug_coords, model_detail_);

    load_metrics_["native_mvr_ms"] = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - load_start).count();
    return serialize_scene_nodes(peraviz_debug_baseline, peraviz_debug_coords);
}

// Indexes canonical roots at scene publication and after structural mode rebinds.
void PeravizLoader::index_scene_placements() {
    scene_placements_.clear();
    for (size_t i=0; i<last_scene_model_.nodes.size(); ++i) {
        const auto &node=last_scene_model_.nodes[i];
        if (node.gdtf_fixture_uuid.empty()) scene_placements_.emplace(node.node_id,i);
    }
}

// Validates all native projections before publishing the staged placement command.
bool PeravizLoader::commit_document_transforms(const Ref<PeravizMvrDocument> &document) {
    if (document.is_null() || !document->pending_transform() || preparation_.valid()) return false;
    struct Update {
        size_t index;
        peraviz::SceneTransform transform;
        std::array<double,6> cells;
    };
    const auto as_matrix=[](const peraviz::document::Placement &p) {
        Matrix m;
        for (int i=0;i<3;++i) {
            m.u[i]=float(p.columns[0][i]); m.v[i]=float(p.columns[1][i]);
            m.w[i]=float(p.columns[2][i]); m.o[i]=float(p.columns[3][i]);
        }
        return m;
    };
    std::vector<Update> updates;
    for (const auto &change : document->document_.pending()) {
        const auto found=scene_placements_.find(change.uuid);
        const auto *node=document->document_.object(change.uuid);
        if (found==scene_placements_.end() || !node) return false;
        const auto prepared=document->document_.presentation_placement(*node,change.matrix_after.matrix);
        if (!prepared) return false;
        const auto local=as_matrix(change.matrix_after.matrix);
        const auto euler=MatrixUtils::MatrixToEuler(local);
        const auto &origin=change.matrix_after.matrix.columns[3];
        updates.push_back({found->second, peraviz::coordinate_mapper::to_godot_transform(as_matrix(*prepared)),
                           {origin[0],origin[1],origin[2],euler[2],euler[1],euler[0]}});
    }
    if (!document->document_.commit()) return false;
    for (const auto &update : updates) {
        auto &node=last_scene_model_.nodes[update.index];
        node.local_transform=update.transform;
        const char *table_name=node.type=="fixture"?"fixtures":node.type=="truss"?"trusses":
            node.type=="scene_object"?"scene_objects":"";
        const auto table=last_scene_model_.runtime_tables.find(table_name);
        if (table==last_scene_model_.runtime_tables.end()) continue;
        const int first=node.type=="fixture"?10:node.type=="truss"?4:3;
        for (int axis=0; axis<6; ++axis)
            table->second.set_cell(node.node_id,first+axis,update.cells[axis]);
    }
    return true;
}

// Serializes instance-local node records only on the main thread after native preparation.
Array PeravizLoader::serialize_scene_nodes(bool peraviz_debug_baseline, bool peraviz_debug_coords) {
    index_scene_placements();
    load_metrics_["gdtf_model_detail"] = model_detail_ == peraviz::GdtfModelDetail::Low ? "low" : model_detail_ == peraviz::GdtfModelDetail::High ? "high" : "default";
    const auto &assets = last_scene_model_.asset_metrics;
    load_metrics_["archive_open_index_ms"] = assets.archive_open_index_ms;
    load_metrics_["archive_entries"] = int64_t(assets.archive_entries);
    load_metrics_["unique_asset_references"] = int64_t(assets.unique_asset_references);
    load_metrics_["indexed_lookups"] = int64_t(assets.indexed_lookups);
    load_metrics_["unique_lookup_references"] = int64_t(assets.unique_lookup_references);
    load_metrics_["extraction_cache_hits"] = int64_t(assets.cache_hits);
    load_metrics_["extraction_cache_misses"] = int64_t(assets.cache_misses);
    load_metrics_["extraction_count"] = int64_t(assets.extraction_count);
    load_metrics_["extracted_bytes"] = int64_t(assets.extracted_bytes);
    load_metrics_["extraction_ms"] = assets.extraction_ms;
    load_metrics_["dependency_discovery_ms"] = assets.dependency_discovery_ms;
    load_metrics_["dependency_candidates"] = int64_t(assets.dependency_candidates);
    load_metrics_["xml_parse_ms"] = last_scene_model_.xml_parse_ms;
    load_metrics_["archive_xml_ms"] = last_scene_model_.archive_xml_ms;
    load_metrics_["geometry_ms"] = last_scene_model_.geometry_ms;
    load_metrics_["geometry_definitions"] = int64_t(last_scene_model_.geometry_definitions);
    load_metrics_["geometry_template_hits"] = int64_t(last_scene_model_.geometry_template_hits);
    load_metrics_["physical_nodes"] = int64_t(last_scene_model_.nodes.size());
    const auto serialize_start = std::chrono::steady_clock::now();
    UtilityFunctions::print("[PeravizNative] load_mvr nodes=", static_cast<int64_t>(last_scene_model_.nodes.size()),
                            " baseline_debug=", peraviz_debug_baseline,
                            " coords_debug=", peraviz_debug_coords,
                            " fixtures=", last_scene_model_.fixture_count,
                            " fixture_patches=", static_cast<int64_t>(last_scene_model_.fixture_patches.size()),
                            " trusses=", last_scene_model_.truss_count,
                            " objects=", last_scene_model_.object_count,
                            " supports=", last_scene_model_.support_count,
                            " extracted_assets=", last_scene_model_.extracted_asset_count,
                            " source=", String::utf8(last_scene_model_.source_path.c_str()),
                            " cache=", String::utf8(last_scene_model_.cache_path.c_str()));

    auto out = serialize_node_records(last_scene_model_.nodes);
    load_metrics_["node_payload_ms"] = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - serialize_start).count();
    return out;
}

// Serialize generated geometry using the same projection used for scene import.
Array PeravizLoader::serialize_node_records(const std::vector<peraviz::SceneNode> &nodes) {
    Array out;
    out.resize(static_cast<int64_t>(nodes.size()));
    int index = 0;
    for (const auto &node : nodes) {
        Dictionary d;
        d["node_id"] = String::utf8(node.node_id.c_str());
        d["parent_id"] = String::utf8(node.parent_id.c_str());
        d["name"] = String::utf8(node.name.c_str());
        d["type"] = String::utf8(node.type.c_str());
        d["class"] = String::utf8(node.node_class.c_str());
        d["asset_kind"] = String::utf8(node.asset_kind.c_str());
        d["asset_path"] = String::utf8(node.asset_path.c_str());
        d["asset_reference"] = String::utf8(node.asset_reference.c_str());
        d["asset_archive_path"] = String::utf8(node.asset_archive_path.c_str());
        d["model_quality"] = String::utf8(node.model_quality.c_str());
        d["asset_error"] = String::utf8(node.asset_error.c_str());
        d["gdtf_source"] = String::utf8(node.gdtf_source.c_str());
        d["gdtf_fixture_type"] = String::utf8(node.gdtf_fixture_type.c_str());
        d["gdtf_fixture_uuid"] = String::utf8(node.gdtf_fixture_uuid.c_str());
        d["gdtf_model_name"] = String::utf8(node.gdtf_model_name.c_str());
        d["model_dimensions"] = Vector3(node.model_dimensions.x, node.model_dimensions.y, node.model_dimensions.z);
        d["primitive_type"] = String::utf8(node.primitive_type.c_str());
        d["gdtf_geometry_key"] = String::utf8(node.gdtf_geometry_key.c_str());
        d["gdtf_geometry_path"] = String::utf8(node.gdtf_geometry_path.c_str());
        d["primitive_size_x"] = node.primitive_size_x;
        d["primitive_size_y"] = node.primitive_size_y;
        d["primitive_size_z"] = node.primitive_size_z;
        d["is_fixture"] = node.is_fixture;
        d["is_axis"] = node.is_axis;
        d["is_emitter"] = node.is_emitter;
        d["is_lens"] = node.is_lens;
        d["is_beam"] = node.is_beam;
        d["is_model_lod_candidate"] = node.is_model_lod_candidate;
        d["has_luminous_flux"] = node.has_luminous_flux;
        d["luminous_flux"] = node.luminous_flux;
        d["has_color_temperature"] = node.has_color_temperature;
        d["color_temperature"] = node.color_temperature;
        d["has_beam_angle"] = node.has_beam_angle;
        d["beam_angle"] = node.beam_angle;
        d["has_field_angle"] = node.has_field_angle;
        d["field_angle"] = node.field_angle;
        d["has_beam_radius"] = node.has_beam_radius;
        d["beam_radius_authored"] = node.beam_radius_authored;
        d["beam_radius_raw"] = String::utf8(node.beam_radius_raw.c_str());
        d["beam_radius"] = node.beam_radius;
        d["has_beam_type"] = node.has_beam_type;
        d["beam_type"] = String::utf8(node.beam_type.c_str());
        d["has_throw_ratio"] = node.has_throw_ratio;
        d["throw_ratio"] = node.throw_ratio;
        d["has_rectangle_ratio"] = node.has_rectangle_ratio;
        d["rectangle_ratio"] = node.rectangle_ratio;
        d["has_dominant_wavelength"] = node.has_dominant_wavelength;
        d["dominant_wavelength"] = node.dominant_wavelength;
        d["pos"] = Vector3(node.local_transform.position.x, node.local_transform.position.y,
                            node.local_transform.position.z);
        d["rot"] = Vector3(node.local_transform.rotation_degrees.x,
                            node.local_transform.rotation_degrees.y,
                            node.local_transform.rotation_degrees.z);
        d["scale"] = Vector3(node.local_transform.scale.x, node.local_transform.scale.y,
                              node.local_transform.scale.z);
        d["basis_x"] = Vector3(node.local_transform.basis_x.x, node.local_transform.basis_x.y,
                                node.local_transform.basis_x.z);
        d["basis_y"] = Vector3(node.local_transform.basis_y.x, node.local_transform.basis_y.y,
                                node.local_transform.basis_y.z);
        d["basis_z"] = Vector3(node.local_transform.basis_z.x, node.local_transform.basis_z.y,
                                node.local_transform.basis_z.z);
        d["has_basis"] = node.local_transform.has_basis;
        out[index++] = d;
    }
    return out;
}

// Loads a 3DS mesh file and returns parsed mesh data.
Dictionary PeravizLoader::load_3ds_mesh_data(const String &path) const {
    PackedVector3Array vertices;
    PackedVector3Array normals;
    PackedVector2Array texcoords;
    PackedInt32Array indices;
    String texture_path;
    bool has_material_base_color = false;
    Vector3 material_base_color(1.0, 1.0, 1.0);
    String error;

    Dictionary out;
    const bool ok = peraviz::load_3ds_mesh_data(path, vertices, normals, texcoords, indices,
                                                texture_path, has_material_base_color,
                                                material_base_color, error);
    out["ok"] = ok;
    if (!ok) {
        out["error"] = error;
        return out;
    }

    out["vertices"] = vertices;
    out["normals"] = normals;
    out["texcoords"] = texcoords;
    out["indices"] = indices;
    out["texture_path"] = texture_path;
    out["has_material_base_color"] = has_material_base_color;
    out["material_base_color"] = material_base_color;
    return out;
}

// Returns cached fixture patch metadata from the loaded scene.
Array PeravizLoader::get_fixtures_patch() const {
    return serialize_fixture_patches(last_scene_model_);
}


// Returns bounded setup telemetry without logging per-fixture records.
Dictionary PeravizLoader::get_load_metrics() const { return load_metrics_.duplicate(); }

// Serializes a native compiled runtime scene into the versioned packed setup contract.
Dictionary PeravizLoader::compile_visual_runtime_scene(int universe_offset) const {
#ifdef PERAVIZ_ENABLE_DMX

    const auto compile_start = std::chrono::steady_clock::now();
    const auto policy=peraviz::gdtf_runtime::parse_auto_span_policy(auto_span_policy_);
    const bool reuse_prepared=prepared_ && prepared_->universe_offset.offset==universe_offset && prepared_->universe_offset.sacn==sacn_input_ && prepared_->auto_span_policy==policy;
    std::optional<peraviz::runtime::CompiledRuntimeScene> local_scene;
    if (!reuse_prepared) {
        peraviz::gdtf_runtime::RuntimeRoutingOptions routing; routing.policy=policy;
        local_scene=peraviz::gdtf_runtime::compile_runtime_scene(last_scene_model_, {universe_offset,sacn_input_},routing,prepared_?prepared_->fixture_types.get():nullptr);
    }
    load_metrics_["auto_span_prepared_reused"]=reuse_prepared;
    const auto &scene=reuse_prepared ? prepared_->compiled : *local_scene;
    load_metrics_["mode_compile_ms"] = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - compile_start).count();
    load_metrics_["unique_selected_modes"] = scene.gdtf_files_opened;
    const auto controls_start = std::chrono::steady_clock::now();
    const auto setup_options = peraviz::SceneSetupOptions::read();
    const auto control_analysis = reuse_prepared ? prepared_->controls : peraviz::presentation::analyze_control_groups(scene, setup_options.indexed_classification);
    load_metrics_["control_groups_ms"] = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - controls_start).count();
    const auto groups_start = std::chrono::steady_clock::now();
    const auto render_groups = reuse_prepared ? prepared_->groups : peraviz::presentation::compile_render_emitter_groups(scene, last_scene_model_, control_analysis.groups, setup_options.indexed_classification);
    load_metrics_["render_groups_ms"] = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - groups_start).count();
    if (reuse_prepared) {
        load_metrics_["mode_compile_ms"]=prepared_->compile_ms;
        load_metrics_["control_groups_ms"]=prepared_->controls_ms;
        load_metrics_["render_groups_ms"]=prepared_->groups_ms;
    }
    return serialize_compiled_scene(scene, universe_offset, control_analysis, render_groups);
#else
    return {};
#endif
}

// Expose the compiler's installed fallback decisions to the Inspector.
PackedStringArray PeravizLoader::serialize_clipped_fixtures(const peraviz::runtime::CompiledRuntimeScene &scene) {
    PackedStringArray ids;
    for (const auto &uuid : scene.clipped_fixtures)
        ids.push_back(String::utf8(uuid.c_str()));
    return ids;
}

// Project staged and imported native plans through the same renderer contract.
Dictionary PeravizLoader::serialize_compiled_scene(const peraviz::runtime::CompiledRuntimeScene &scene,
    int universe_offset, const peraviz::presentation::ControlGroupAnalysis &control_analysis,
    const std::vector<peraviz::presentation::RenderEmitterGroup> &render_groups, bool pack_runtime) const {
    Dictionary out;
#ifdef PERAVIZ_ENABLE_DMX
    PackedInt32Array integers;
    PackedFloat32Array floats;
    out["dmx_auto_span_policy"] = String::utf8(auto_span_policy_.c_str());
    out["clipped_fixtures"] = serialize_clipped_fixtures(scene);
    const auto contract_start = std::chrono::steady_clock::now();
    // Imports use the versioned transport. A mode edit already owns a staged C++ runtime.
    if (pack_runtime) {
        PackedInt32Array replay;
        for (const auto &byte:scene.routing_replay_sources) { replay.push_back(byte.universe_id); replay.push_back(byte.address); }
        out["dmx_replay_interests"]=replay;
        PackedInt32Array owners;
        owners.resize(int64_t(scene.routing_replay_owners.size()));
        if (!scene.routing_replay_owners.empty())
            std::copy(scene.routing_replay_owners.begin(),scene.routing_replay_owners.end(),owners.ptrw());
        out["dmx_replay_owners"]=owners;
        out["strict_overflow_retained"]=scene.strict_overflow_retained;
        const peraviz::runtime::PackedCompiledRuntimeScene packed = peraviz::runtime::encode_compiled_runtime_scene(scene);
        integers.resize(static_cast<int64_t>(packed.integers.size()));
        if (!packed.integers.empty()) std::copy(packed.integers.begin(), packed.integers.end(), integers.ptrw());
        floats.resize(static_cast<int64_t>(packed.floats.size()));
        if (!packed.floats.empty()) std::copy(packed.floats.begin(), packed.floats.end(), floats.ptrw());
    }
    Array gobo_assets;
    for (const peraviz::runtime::CompiledGoboAsset &asset : scene.gobo_assets) {
        Dictionary item;
        item["gobo_asset_id"] = asset.gobo_asset_id;
        item["wheel_id"] = asset.wheel_id;
        item["slot_index"] = asset.slot_index;
        item["source_media_reference"] = String::utf8(asset.source_media_reference.c_str());
        item["extracted_media_path"] = String::utf8(asset.extracted_media_path.c_str());
        item["extraction_provenance"] = String::utf8(asset.extraction_provenance.c_str());
        item["source_width"] = asset.source_width;
        item["source_height"] = asset.source_height;
        item["open_slot"] = asset.open_slot;
        item["media_valid"] = asset.media_valid;
        gobo_assets.push_back(item);
    }
    Array diagnostics;
    diagnostics.resize(static_cast<int64_t>(scene.diagnostics.size()));
    for (int64_t index = 0; index < static_cast<int64_t>(scene.diagnostics.size()); ++index) {
        const peraviz::runtime::CompiledRuntimeDiagnostic &diagnostic = scene.diagnostics[static_cast<size_t>(index)];
        Dictionary item;
        item["code"] = String::utf8(diagnostic.code.c_str());
        item["severity"] = String::utf8(diagnostic.severity.c_str());
        item["message"] = String::utf8(diagnostic.message.c_str());
        item["subject"] = String::utf8(diagnostic.subject.c_str());
        diagnostics[index] = item;
    }
    load_metrics_["runtime_payload_ms"] = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - contract_start).count();
    out["shutter_trace_metadata"]=shutter_setup_metadata(scene,universe_offset,render_groups);
    const auto manifest_start = std::chrono::steady_clock::now();
    load_metrics_["physical_outputs"] = int64_t(scene.beam_profiles.size());
    std::unordered_map<int32_t, int32_t> control_group_by_physical_id;
    for (const auto &group : control_analysis.groups)
        if (group.physical_ids.size() > 1)
            for (int32_t id : group.physical_ids) control_group_by_physical_id[id] = group.id;
    std::unordered_map<int32_t,std::vector<const peraviz::runtime::CompiledComponentProperty *>> properties_by_fixture;
    std::unordered_map<int32_t,std::vector<const peraviz::runtime::CompiledColorTargetProgram *>> colors_by_fixture;
    std::unordered_map<int32_t,std::vector<const peraviz::runtime::CompiledBeamOpticalProfile *>> beams_by_fixture;
    std::unordered_map<std::string,int32_t> fixture_ids;
    for (const auto &p : scene.properties) properties_by_fixture[p.fixture_id].push_back(&p);
    for (const auto &c : scene.color_targets) colors_by_fixture[c.fixture_id].push_back(&c);
    for (const auto &b : scene.beam_profiles) beams_by_fixture[b.fixture_id].push_back(&b);
    for (const auto &f : scene.fixtures) fixture_ids.emplace(f.fixture_uuid,f.fixture_id);
    Array manifest;
    manifest.resize(static_cast<int64_t>(scene.fixtures.size()));
    Array renderer_targets;
    for (int64_t fixture_index = 0; fixture_index < static_cast<int64_t>(scene.fixtures.size()); ++fixture_index) {
        const peraviz::runtime::CompiledFixtureInstance &fixture = scene.fixtures[static_cast<size_t>(fixture_index)];
        Dictionary entry;
        entry["fixture_id"] = fixture.fixture_id;
        entry["fixture_uuid"] = String::utf8(fixture.fixture_uuid.c_str());
        entry["gdtf_path"] = String::utf8(fixture.fixture_type_name.c_str());
        entry["dmx_mode"] = String::utf8(fixture.dmx_mode_name.c_str());
        entry["universe_id"] = fixture.universe_id;
        entry["start_address"] = fixture.start_address;
        int32_t capability_flags = 0;
        Array targets;
        for (const auto *property_ptr : properties_by_fixture[fixture.fixture_id]) {
            const auto &property=*property_ptr;
            if (property.fixture_id != fixture.fixture_id) {
                continue;
            }
            String semantic;
            int32_t target_id = 0;
            if (property.semantic == peraviz::runtime::CompiledSemantic::Dimmer) {
                semantic = "dimmer";
                target_id = property.render_target_id;
                capability_flags |= 1;
            } else if (property.semantic == peraviz::runtime::CompiledSemantic::Pan) {
                semantic = "pan";
                target_id = property.component_id;
                capability_flags |= 2;
            } else if (property.semantic == peraviz::runtime::CompiledSemantic::Tilt) {
                semantic = "tilt";
                target_id = property.component_id;
                capability_flags |= 4;
            } else if (property.semantic == peraviz::runtime::CompiledSemantic::Zoom) {
                semantic = "zoom";
                target_id = property.render_target_id;
                capability_flags |= 8;
            }
            if (target_id <= 0 || semantic.is_empty()) {
                continue;
            }
            Dictionary target;
            target["fixture_id"] = fixture.fixture_id;
            target["fixture_uuid"] = String::utf8(fixture.fixture_uuid.c_str());
            target["property_id"] = property.property_id;
            target["component_id"] = property.component_id;
            target["render_target_id"] = property.render_target_id;
            target["target_id"] = target_id;
            target["semantic"] = semantic;
            target["geometry_id"] = property.geometry_id;
            target["geometry_name"] = String::utf8(property.geometry_name.c_str());
            target["geometry_key"] = String::utf8(peraviz::gdtf_runtime::make_fixture_geometry_key(fixture.fixture_uuid, property.geometry_name).c_str());
            target["geometry_path"] = String::utf8(property.geometry_name.c_str());
            targets.push_back(target);
            renderer_targets.push_back(target);
        }
        for (const auto *color_ptr : colors_by_fixture[fixture.fixture_id]) {
            const auto &color_target=*color_ptr;
            if (color_target.fixture_id != fixture.fixture_id || color_target.beam_render_target_id <= 0) {
                continue;
            }
            capability_flags |= 16;
            Dictionary target;
            target["fixture_id"] = fixture.fixture_id;
            target["fixture_uuid"] = String::utf8(fixture.fixture_uuid.c_str());
            target["property_id"] = color_target.color_target_id;
            target["component_id"] = 0;
            target["render_target_id"] = color_target.beam_render_target_id;
            target["target_id"] = color_target.beam_render_target_id;
            target["semantic"] = "color";
            target["geometry_id"] = color_target.geometry_id;
            target["geometry_name"] = String::utf8(color_target.geometry_name.c_str());
            target["geometry_key"] = String::utf8(color_target.geometry_key.c_str());
            target["geometry_path"] = String::utf8(color_target.geometry_name.c_str());
            targets.push_back(target);
            renderer_targets.push_back(target);
        }
        for (const auto *profile_ptr : beams_by_fixture[fixture.fixture_id]) {
            const auto &profile=*profile_ptr;
            if (profile.fixture_id != fixture.fixture_id || profile.render_target_id <= 0) {
                continue;
            }
            Dictionary target;
            target["fixture_id"] = fixture.fixture_id;
            target["fixture_uuid"] = String::utf8(fixture.fixture_uuid.c_str());
            target["property_id"] = 0;
            target["component_id"] = 0;
            target["render_target_id"] = profile.render_target_id;
            target["target_id"] = profile.render_target_id;
            target["semantic"] = "beam_profile";
            target["geometry_id"] = profile.geometry_instance_id;
            target["geometry_name"] = String::utf8(profile.geometry_path.c_str());
            target["geometry_key"] = String::utf8(profile.geometry_key.c_str());
            target["geometry_path"] = String::utf8(profile.geometry_path.c_str());
            Dictionary optical;
            optical["beam_type"] = String::utf8(profile.beam_type.c_str());
            optical["beam_type_explicit"] = profile.beam_type_explicit;
            optical["beam_angle_explicit"] = profile.beam_angle_explicit;
            optical["field_angle_explicit"] = profile.field_angle_explicit;
            optical["beam_angle_source"] = String::utf8(profile.beam_angle_source.c_str());
            optical["field_angle_source"] = String::utf8(profile.field_angle_source.c_str());
            optical["beam_angle"] = profile.beam_angle_deg;
            optical["field_angle"] = profile.field_angle_deg;
            optical["official_beam_radius_m"] = profile.beam_radius_m;
            optical["beam_radius_source"] = String::utf8(profile.beam_radius_source.c_str());
            optical["beam_radius_raw"] = String::utf8(profile.beam_radius_raw.c_str());
            optical["throw_ratio"] = profile.throw_ratio;
            optical["rectangle_ratio"] = profile.rectangle_ratio;
            optical["luminous_flux"] = profile.luminous_flux;
            optical["raw_luminous_flux"] = profile.raw_luminous_flux;
            optical["effective_luminous_flux_lm"] = profile.effective_luminous_flux_lm;
            optical["luminous_flux_source"] = String::utf8(profile.luminous_flux_source.c_str());
            optical["projected_lumen_scale"] = profile.projected_lumen_scale;
            optical["emission_lumen_scale"] = profile.emission_lumen_scale;
            optical["color_temperature"] = profile.color_temperature;
            optical["temperature_source"] = String::utf8(profile.temperature_source.c_str());
            optical["source_method"] = String::utf8(profile.source_method.c_str());
            optical["emitter_spectrum"] = String::utf8(profile.emitter_spectrum.c_str());
            // Setup uses the live row convention. No additive light until a channel contributes.
            const auto &rgb = profile.source_rgb;
            const bool dark = profile.additive_source || (rgb[0]+rgb[1]+rgb[2] == 0);
            optical["initial_source"] = dark ? Color(0,0,0,0) : Color(peraviz::runtime::srgb_encode(rgb[0]),
                peraviz::runtime::srgb_encode(rgb[1]),peraviz::runtime::srgb_encode(rgb[2]),1);
            optical["has_projected_beam"] = profile.has_projected_beam;
            optical["valid"] = profile.valid;
            target["presentation_control_group"] = control_group_by_physical_id[profile.render_target_id];
            target["beam_optical_profile"] = optical;
            targets.push_back(target);
            renderer_targets.push_back(target);
        }
        entry["render_emitter_groups"] = peraviz::presentation::serialize_render_groups(render_groups, fixture.fixture_id);
        if (fixture_index == 0) {
            entry["control_group_fallbacks"] = peraviz::presentation::serialize_control_fallbacks(control_analysis.fallbacks);
            entry["render_group_diagnostics"] = peraviz::presentation::serialize_render_group_diagnostics(render_groups);
        }
        entry["capability_flags"] = capability_flags;
        entry["targets"] = targets;
        manifest[fixture_index] = entry;
    }
    out["integers"] = integers;
    out["floats"] = floats;
    out["diagnostics"] = diagnostics;
    out["renderer_manifest"] = manifest;
    out["renderer_targets"] = renderer_targets;
    out["gobo_assets"] = gobo_assets;
    Dictionary relevant_offsets_by_universe;
    Dictionary used_universes;
    int32_t dimmer_property_count = 0;
    int32_t pan_property_count = 0;
    int32_t tilt_property_count = 0;
    int32_t zoom_property_count = 0;
    int32_t color_target_count = static_cast<int32_t>(scene.color_targets.size());
    int32_t beam_profile_count = static_cast<int32_t>(scene.beam_profiles.size());
    int32_t wheel_palette_count = static_cast<int32_t>(scene.wheel_palettes.size());
    int32_t wheel_binding_count = static_cast<int32_t>(scene.wheel_bindings.size());
    for (const peraviz::runtime::CompiledComponentProperty &property : scene.properties) {
        if (property.semantic == peraviz::runtime::CompiledSemantic::Dimmer) ++dimmer_property_count;
        if (property.semantic == peraviz::runtime::CompiledSemantic::Pan) ++pan_property_count;
        if (property.semantic == peraviz::runtime::CompiledSemantic::Tilt) ++tilt_property_count;
        if (property.semantic == peraviz::runtime::CompiledSemantic::Zoom) ++zoom_property_count;
    }
    for (const peraviz::runtime::CompiledDmxSourceProgram &program : scene.source_programs) {
        for (const peraviz::runtime::CompiledDmxByteSource &source : program.sources) {
            String universe_key = String::num_int64(source.universe_id);
            used_universes[universe_key] = true;
            Array offsets = relevant_offsets_by_universe.get(universe_key, Array());
            offsets.push_back(source.address);
            relevant_offsets_by_universe[universe_key] = offsets;
        }
    }
    Dictionary setup_summary;
    setup_summary["mvr_fixture_patches"] = scene.mvr_fixture_patches;
    setup_summary["scene_fixture_count"] = static_cast<int32_t>(last_scene_model_.fixture_patches.size());
    setup_summary["gdtf_files_opened"] = scene.gdtf_files_opened;
    setup_summary["unique_fixture_types_compiled"] = scene.gdtf_files_opened;
    setup_summary["selected_modes_found"] = scene.selected_modes_found;
    setup_summary["dmxchannels_found"] = scene.dmxchannels_containers_found;
    setup_summary["dmxchannel_records_found"] = scene.dmxchannel_records_found;
    setup_summary["logical_channels_found"] = scene.logical_channels_found;
    setup_summary["channel_functions_found"] = scene.channel_functions_found;
    setup_summary["dimmer_program_count"] = scene.dimmer_program_count;
    setup_summary["pan_program_count"] = scene.pan_program_count;
    setup_summary["tilt_program_count"] = scene.tilt_program_count;
    setup_summary["zoom_program_count"] = scene.zoom_program_count;
    setup_summary["color_program_count"] = scene.color_program_count;
    setup_summary["color_target_count"] = color_target_count;
    setup_summary["wheel_palette_count"] = wheel_palette_count;
    setup_summary["wheel_binding_count"] = wheel_binding_count;
    setup_summary["unique_dimmer_programs_per_fixture_type"] = scene.dimmer_program_count;
    setup_summary["unique_pan_programs_per_fixture_type"] = scene.pan_program_count;
    setup_summary["unique_tilt_programs_per_fixture_type"] = scene.tilt_program_count;
    setup_summary["compiled_fixture_count"] = static_cast<int32_t>(scene.fixtures.size());
    setup_summary["dimmer_property_count"] = dimmer_property_count;
    setup_summary["pan_property_count"] = pan_property_count;
    setup_summary["tilt_property_count"] = tilt_property_count;
    setup_summary["zoom_property_count"] = zoom_property_count;
    setup_summary["beam_profile_count"] = beam_profile_count;
    setup_summary["source_program_count"] = static_cast<int32_t>(scene.source_programs.size());
    setup_summary["installed_native_properties"] = static_cast<int32_t>(scene.properties.size());
    setup_summary["fixture_instance_properties"] = static_cast<int32_t>(scene.properties.size());
    setup_summary["used_universes"] = used_universes;
    setup_summary["relevant_offsets_by_universe"] = relevant_offsets_by_universe;
    setup_summary["manifest_fixture_count"] = static_cast<int32_t>(manifest.size());
    out["setup_summary"] = setup_summary;
    Array fixture_results;
    fixture_results.resize(static_cast<int64_t>(last_scene_model_.fixture_patches.size()));
    for (int64_t patch_index = 0; patch_index < static_cast<int64_t>(last_scene_model_.fixture_patches.size()); ++patch_index) {
        const auto &patch = last_scene_model_.fixture_patches[static_cast<size_t>(patch_index)];
        Dictionary result;
        result["fixture_uuid"] = String::utf8(patch.fixture_uuid.c_str());
        result["gdtf_path"] = String::utf8(patch.gdtf_path.c_str());
        result["dmx_mode"] = String::utf8(patch.dmx_mode.c_str());
        result["mvr_universe"] = patch.mvr_universe;
        result["mvr_address"] = patch.mvr_address;
        const int32_t fixture_id = fixture_ids[patch.fixture_uuid];
        const int32_t property_count = int32_t(properties_by_fixture[fixture_id].size());
        result["manifest_included"] = fixture_id > 0;
        result["fixture_id"] = fixture_id;
        result["supported_dpt_property_count"] = property_count;
        result["exclusion_reason"] = fixture_id <= 0 ? String("invalid patch or missing mode/GDTF") : property_count <= 0 ? String("no supported DPT property") : String("");
        fixture_results[patch_index] = result;
    }
    out["fixture_compilation_results"] = fixture_results;
    out["used_universes"] = used_universes;
    out["relevant_offsets_by_universe"] = relevant_offsets_by_universe;
    out["fixture_count"] = static_cast<int32_t>(scene.fixtures.size());
    out["program_count"] = static_cast<int32_t>(scene.source_programs.size());
    out["property_count"] = static_cast<int32_t>(scene.properties.size());
    load_metrics_["renderer_manifest_ms"] = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - manifest_start).count();
#else
    integers.push_back(1);
    integers.push_back(0);
    integers.push_back(0);
    integers.push_back(0);
    integers.push_back(1);

    for (const peraviz::runtime::CompiledWheelPalette &palette : scene.wheel_palettes) {
        integers.push_back(palette.wheel_renderer_id);
        integers.push_back(palette.fixture_id);
        integers.push_back(push_float(palette.placement_offset_degrees));
        integers.push_back(static_cast<int32_t>(palette.slots.size()));
        for (const peraviz::runtime::CompiledWheelPaletteSlot &slot : palette.slots) {
            integers.push_back(slot.slot_index);
            integers.push_back(push_float(slot.srgb_red));
            integers.push_back(push_float(slot.srgb_green));
            integers.push_back(push_float(slot.srgb_blue));
            integers.push_back(push_float(slot.linear_red));
            integers.push_back(push_float(slot.linear_green));
            integers.push_back(push_float(slot.linear_blue));
            integers.push_back(push_float(slot.gain));
            integers.push_back(slot.identity ? 1 : 0);
        }
    }
    for (const peraviz::runtime::CompiledWheelTargetBinding &binding : scene.wheel_bindings) {
        integers.push_back(binding.binding_id);
        integers.push_back(binding.fixture_id);
        integers.push_back(binding.beam_render_target_id);
        integers.push_back(binding.wheel_renderer_id);
        integers.push_back(binding.source_program_id);
        integers.push_back(static_cast<int32_t>(binding.mode));
        integers.push_back(binding.snap ? 1 : 0);
        integers.push_back(push_float(binding.placement_offset_degrees));
        integers.push_back(static_cast<int32_t>(binding.channel_sets.size()));
        for (const peraviz::runtime::CompiledWheelChannelSet &set : binding.channel_sets) {
            integers.push_back(static_cast<int32_t>(set.dmx_from));
            integers.push_back(static_cast<int32_t>(set.dmx_to));
            integers.push_back(set.wheel_slot_index);
        }
    }
    Array diagnostics;
    Dictionary diagnostic;
    diagnostic["code"] = "PVZ-GDTF-DMX-DISABLED";
    diagnostic["severity"] = "error";
    diagnostic["message"] = "Native DMX/GDTF runtime compilation is disabled in this build.";
    diagnostic["subject"] = "PeravizLoader";
    diagnostics.push_back(diagnostic);
    out["integers"] = integers;
    out["floats"] = floats;
    out["diagnostics"] = diagnostics;
    out["fixture_count"] = 0;
    out["program_count"] = 0;
    out["property_count"] = 0;
#endif
    return out;
}

// Builds DMX control bindings for all patched fixtures.
Dictionary PeravizLoader::build_fixture_dmx_bindings(int universe_offset) {
    Dictionary out;
    out["universe_offset"] = universe_offset;

#ifdef PERAVIZ_ENABLE_DMX
    std::vector<peraviz::dmx::FixturePatch> patches;
    patches.reserve(last_scene_model_.fixture_patches.size());
    for (const auto &patch : last_scene_model_.fixture_patches) {
        if (!patch.dmx_import_error.empty() || patch.addresses.size()>1 ||
            (!patch.addresses.empty() && patch.addresses.front().mvr_break!=0)) continue;
        peraviz::dmx::FixturePatch copy;
        copy.fixture_uuid = patch.fixture_uuid;
        copy.mvr_universe = patch.mvr_universe;
        copy.mvr_address = patch.mvr_address;
        copy.dmx_mode = patch.dmx_mode;
        copy.gdtf_path = patch.gdtf_path;
        patches.push_back(copy);
    }

    std::unordered_map<std::string, peraviz::dmx::FixtureControlBinding> lookup;
    const peraviz::dmx::FixtureBindingBuildResult result =
        peraviz::dmx::build_fixture_control_bindings(patches, {universe_offset,sacn_input_}, lookup);

    Array bindings;
    bindings.resize(static_cast<int64_t>(result.bindings.size()));
    int64_t binding_index = 0;
    for (const auto &binding : result.bindings) {
        Dictionary item;
        item["fixture_uuid"] = String::utf8(binding.fixture_uuid.c_str());
        item["wire_universe_id"] = binding.artnet_universe_id;
        item["artnet_universe_id"] = binding.artnet_universe_id;
        item["dimmer_channel_index_0"] = binding.dimmer.coarse_dmx_channel_index_0;
        item["dimmer_fine_channel_index_0"] = binding.dimmer.fine_dmx_channel_index_0;
        item["dimmer_ultra_fine_channel_index_0"] = binding.dimmer.ultra_fine_dmx_channel_index_0;
        item["pan_channel_index_0"] = binding.pan.coarse_dmx_channel_index_0;
        item["pan_fine_channel_index_0"] = binding.pan.fine_dmx_channel_index_0;
        item["pan_ultra_fine_channel_index_0"] = binding.pan.ultra_fine_dmx_channel_index_0;
        item["tilt_channel_index_0"] = binding.tilt.coarse_dmx_channel_index_0;
        item["tilt_fine_channel_index_0"] = binding.tilt.fine_dmx_channel_index_0;
        item["tilt_ultra_fine_channel_index_0"] = binding.tilt.ultra_fine_dmx_channel_index_0;
        item["zoom_channel_index_0"] = binding.zoom.coarse_dmx_channel_index_0;
        item["zoom_fine_channel_index_0"] = binding.zoom.fine_dmx_channel_index_0;
        item["zoom_ultra_fine_channel_index_0"] = binding.zoom.ultra_fine_dmx_channel_index_0;
        item["cyan_channel_index_0"] = binding.cyan.coarse_dmx_channel_index_0;
        item["cyan_fine_channel_index_0"] = binding.cyan.fine_dmx_channel_index_0;
        item["cyan_ultra_fine_channel_index_0"] = binding.cyan.ultra_fine_dmx_channel_index_0;
        item["magenta_channel_index_0"] = binding.magenta.coarse_dmx_channel_index_0;
        item["magenta_fine_channel_index_0"] = binding.magenta.fine_dmx_channel_index_0;
        item["magenta_ultra_fine_channel_index_0"] = binding.magenta.ultra_fine_dmx_channel_index_0;
        item["yellow_channel_index_0"] = binding.yellow.coarse_dmx_channel_index_0;
        item["yellow_fine_channel_index_0"] = binding.yellow.fine_dmx_channel_index_0;
        item["yellow_ultra_fine_channel_index_0"] = binding.yellow.ultra_fine_dmx_channel_index_0;
        item["gobo_channel_index_0"] = binding.gobo.coarse_dmx_channel_index_0;
        item["gobo_fine_channel_index_0"] = binding.gobo.fine_dmx_channel_index_0;
        item["gobo_ultra_fine_channel_index_0"] = binding.gobo.ultra_fine_dmx_channel_index_0;
        item["gobo_index_channel_index_0"] = binding.gobo_index.coarse_dmx_channel_index_0;
        item["gobo_index_fine_channel_index_0"] = binding.gobo_index.fine_dmx_channel_index_0;
        item["gobo_index_ultra_fine_channel_index_0"] = binding.gobo_index.ultra_fine_dmx_channel_index_0;
        item["gobo_rotation_channel_index_0"] = binding.gobo_rotation.coarse_dmx_channel_index_0;
        item["gobo_rotation_fine_channel_index_0"] = binding.gobo_rotation.fine_dmx_channel_index_0;
        item["gobo_rotation_ultra_fine_channel_index_0"] = binding.gobo_rotation.ultra_fine_dmx_channel_index_0;
        item["gobo_wheel_number"] = binding.gobo_wheel_number;
        item["gobo_wheel_name"] = String::utf8(binding.gobo_wheel_name.c_str());

        item["gobo1_channel_index_0"] = binding.gobo.coarse_dmx_channel_index_0;
        item["gobo1_fine_channel_index_0"] = binding.gobo.fine_dmx_channel_index_0;
        item["gobo1_ultra_fine_channel_index_0"] = binding.gobo.ultra_fine_dmx_channel_index_0;
        item["gobo1_wheel_name"] = String::utf8(binding.gobo_wheel_name.c_str());

        Array gobo_slots;
        gobo_slots.resize(static_cast<int64_t>(binding.gobo_slots.size()));
        for (int64_t slot_index = 0; slot_index < static_cast<int64_t>(binding.gobo_slots.size()); ++slot_index) {
            const auto &slot = binding.gobo_slots[static_cast<size_t>(slot_index)];
            Dictionary slot_item;
            slot_item["slot_index"] = slot.slot_index;
            slot_item["image_path"] = String::utf8(slot.image_path.c_str());
            gobo_slots[slot_index] = slot_item;
        }
        item["gobo_slots"] = gobo_slots;
        item["gobo1_slots"] = gobo_slots;

        Array gobo_ranges;
        gobo_ranges.resize(static_cast<int64_t>(binding.gobo_ranges.size()));
        for (int64_t range_index = 0; range_index < static_cast<int64_t>(binding.gobo_ranges.size()); ++range_index) {
            const auto &range = binding.gobo_ranges[static_cast<size_t>(range_index)];
            Dictionary range_item;
            range_item["dmx_from"] = range.dmx_from;
            range_item["dmx_to"] = range.dmx_to;
            range_item["mode_from_8bit"] = range.mode_from_8bit;
            range_item["mode_to_8bit"] = range.mode_to_8bit;
            range_item["slot_index"] = range.slot_index;
            range_item["behavior"] = static_cast<int>(range.behavior);
            gobo_ranges[range_index] = range_item;
        }
        item["gobo_ranges"] = gobo_ranges;
        item["gobo1_ranges"] = gobo_ranges;

        Array gobo_wheels;
        gobo_wheels.resize(static_cast<int64_t>(binding.gobo_wheels.size()));
        for (int64_t wheel_index = 0; wheel_index < static_cast<int64_t>(binding.gobo_wheels.size()); ++wheel_index) {
            const auto &wheel = binding.gobo_wheels[static_cast<size_t>(wheel_index)];
            Dictionary wheel_item;
            wheel_item["wheel_number"] = wheel.wheel_number;
            wheel_item["wheel_name"] = String::utf8(wheel.wheel_name.c_str());
            wheel_item["channel_index_0"] = wheel.channel.coarse_dmx_channel_index_0;
            wheel_item["fine_channel_index_0"] = wheel.channel.fine_dmx_channel_index_0;
            wheel_item["ultra_fine_channel_index_0"] = wheel.channel.ultra_fine_dmx_channel_index_0;
            wheel_item["index_channel_index_0"] = wheel.index_channel.coarse_dmx_channel_index_0;
            wheel_item["index_fine_channel_index_0"] = wheel.index_channel.fine_dmx_channel_index_0;
            wheel_item["index_ultra_fine_channel_index_0"] = wheel.index_channel.ultra_fine_dmx_channel_index_0;
            wheel_item["rotation_channel_index_0"] = wheel.rotation_channel.coarse_dmx_channel_index_0;
            wheel_item["rotation_fine_channel_index_0"] = wheel.rotation_channel.fine_dmx_channel_index_0;
            wheel_item["rotation_ultra_fine_channel_index_0"] = wheel.rotation_channel.ultra_fine_dmx_channel_index_0;
            wheel_item["supports_index"] = wheel.supports_index;
            wheel_item["supports_rotation"] = wheel.supports_rotation;
            wheel_item["supports_spin_rotation"] = wheel.supports_spin_rotation;
            wheel_item["supports_shake"] = wheel.supports_shake;
            wheel_item["has_index_physical_limits"] = wheel.has_index_physical_limits;
            wheel_item["index_physical_min"] = wheel.index_physical_min;
            wheel_item["index_physical_max"] = wheel.index_physical_max;
            wheel_item["rotation_source_channel"] = String("select");
            wheel_item["rotation_raw_coarse"] = -1;
            wheel_item["rotation_raw_fine"] = -1;
            wheel_item["rotation_raw_8bit"] = -1;
            wheel_item["rotation_mode_window_from"] = -1;
            wheel_item["rotation_mode_window_to"] = -1;
            wheel_item["rotation_matched_range_start"] = -1;
            wheel_item["rotation_matched_range_end"] = -1;
            wheel_item["rotation_matched_physical_from"] = 0.0;
            wheel_item["rotation_matched_physical_to"] = 0.0;
            wheel_item["rotation_is_stop_range"] = false;

            Array rotation_ranges;
            rotation_ranges.resize(static_cast<int64_t>(wheel.rotation_ranges.size()));
            for (int64_t rotation_range_index = 0; rotation_range_index < static_cast<int64_t>(wheel.rotation_ranges.size()); ++rotation_range_index) {
                const auto &rotation_range = wheel.rotation_ranges[static_cast<size_t>(rotation_range_index)];
                Dictionary rotation_range_item;
                rotation_range_item["dmx_from"] = rotation_range.dmx_from;
                rotation_range_item["dmx_to"] = rotation_range.dmx_to;
                rotation_range_item["mode_from_8bit"] = rotation_range.mode_from_8bit;
                rotation_range_item["mode_to_8bit"] = rotation_range.mode_to_8bit;
                rotation_range_item["physical_from"] = rotation_range.physical_from;
                rotation_range_item["physical_to"] = rotation_range.physical_to;
                rotation_range_item["is_stop_range"] = rotation_range.is_stop_range;
                rotation_range_item["is_rotation_channel_range"] = rotation_range.is_rotation_channel_range;
                rotation_ranges[rotation_range_index] = rotation_range_item;
            }
            wheel_item["rotation_ranges"] = rotation_ranges;

            Array shake_ranges;
            shake_ranges.resize(static_cast<int64_t>(wheel.shake_ranges.size()));
            for (int64_t shake_range_index = 0; shake_range_index < static_cast<int64_t>(wheel.shake_ranges.size()); ++shake_range_index) {
                const auto &shake_range = wheel.shake_ranges[static_cast<size_t>(shake_range_index)];
                Dictionary shake_range_item;
                shake_range_item["dmx_from"] = shake_range.dmx_from;
                shake_range_item["dmx_to"] = shake_range.dmx_to;
                shake_range_item["mode_from_8bit"] = shake_range.mode_from_8bit;
                shake_range_item["mode_to_8bit"] = shake_range.mode_to_8bit;
                shake_range_item["physical_from"] = shake_range.physical_from;
                shake_range_item["physical_to"] = shake_range.physical_to;
                shake_range_item["has_explicit_amplitude"] = shake_range.has_explicit_amplitude;
                shake_range_item["amplitude_from_degrees"] = shake_range.amplitude_from_degrees;
                shake_range_item["amplitude_to_degrees"] = shake_range.amplitude_to_degrees;
                shake_range_item["slot_index"] = shake_range.slot_index;
                shake_range_item["control_type"] = static_cast<int>(shake_range.control_type);
                shake_ranges[shake_range_index] = shake_range_item;
            }
            wheel_item["shake_ranges"] = shake_ranges;

            Array wheel_slots;
            wheel_slots.resize(static_cast<int64_t>(wheel.slots.size()));
            for (int64_t slot_index = 0; slot_index < static_cast<int64_t>(wheel.slots.size()); ++slot_index) {
                const auto &slot = wheel.slots[static_cast<size_t>(slot_index)];
                Dictionary slot_item;
                slot_item["slot_index"] = slot.slot_index;
                slot_item["image_path"] = String::utf8(slot.image_path.c_str());
                wheel_slots[slot_index] = slot_item;
            }
            wheel_item["slots"] = wheel_slots;

            Array wheel_ranges;
            wheel_ranges.resize(static_cast<int64_t>(wheel.ranges.size()));
            for (int64_t range_index = 0; range_index < static_cast<int64_t>(wheel.ranges.size()); ++range_index) {
                const auto &range = wheel.ranges[static_cast<size_t>(range_index)];
                Dictionary range_item;
                range_item["dmx_from"] = range.dmx_from;
                range_item["dmx_to"] = range.dmx_to;
                range_item["mode_from_8bit"] = range.mode_from_8bit;
                range_item["mode_to_8bit"] = range.mode_to_8bit;
                range_item["slot_index"] = range.slot_index;
                range_item["behavior"] = static_cast<int>(range.behavior);
                wheel_ranges[range_index] = range_item;
            }
            wheel_item["ranges"] = wheel_ranges;
            gobo_wheels[wheel_index] = wheel_item;
        }
        item["gobo_wheels"] = gobo_wheels;

        item["has_zoom_physical_limits"] = binding.has_zoom_physical_limits;
        item["zoom_physical_min_degrees"] = binding.zoom_physical_min_degrees;
        item["zoom_physical_max_degrees"] = binding.zoom_physical_max_degrees;
        item["scale"] = binding.scale;
        bindings[binding_index++] = item;
    }

    Array unbound;
    unbound.resize(static_cast<int64_t>(result.unbound.size()));
    int64_t unbound_index = 0;
    for (const auto &item : result.unbound) {
        Dictionary d;
        d["fixture_uuid"] = String::utf8(item.fixture_uuid.c_str());
        d["reason"] = String::utf8(item.reason.c_str());
        unbound[unbound_index++] = d;
    }

    out["bindings"] = bindings;
    out["unbound"] = unbound;
    Array warnings;
    for (const auto &warning : result.warnings) {
        Dictionary warning_item;
        warning_item["code"] = String("PVZ-GDTF-GOBO-MEDIA-MISSING");
        warning_item["fixture_uuid"] = String::utf8(warning.fixture_uuid.c_str());
        warning_item["detail"] = String::utf8(warning.reason.c_str());
        warnings.push_back(warning_item);
    }
    out["warnings"] = warnings;
#else
    out["bindings"] = Array();
    out["unbound"] = Array();
    out["warnings"] = Array();
#endif
    return out;
}

// Builds dimmer-focused DMX bindings for compatibility APIs.
Dictionary PeravizLoader::build_fixture_dimmer_bindings(int universe_offset) {
    UtilityFunctions::push_warning("[PeravizNative] build_fixture_dimmer_bindings is deprecated; use build_fixture_dmx_bindings instead.");
    return build_fixture_dmx_bindings(universe_offset);
}


// Returns runtime table schema metadata for a stable table id.
Dictionary PeravizLoader::get_runtime_table_schema(const String &table_id) const {
    const auto it = last_scene_model_.runtime_tables.find(std::string(table_id.utf8().get_data()));
    if (it == last_scene_model_.runtime_tables.end()) {
        return {};
    }
    return serialize_runtime_table_schema(it->second);
}

// Returns all runtime table rows in deterministic UUID order.
Array PeravizLoader::get_runtime_table_rows(const String &table_id) const {
    Array out;
    const auto it = last_scene_model_.runtime_tables.find(std::string(table_id.utf8().get_data()));
    if (it == last_scene_model_.runtime_tables.end()) {
        return out;
    }
    const auto rows = it->second.rows();
    out.resize(static_cast<int64_t>(rows.size()));
    for (int64_t index = 0; index < static_cast<int64_t>(rows.size()); ++index) {
        const auto &row = rows[static_cast<std::size_t>(index)];
        out[index] = serialize_runtime_table_row(row.row_uuid, row.cells);
    }
    return out;
}

// Returns a runtime table row by UUID.
Dictionary PeravizLoader::get_runtime_table_row(const String &table_id, const String &row_uuid) const {
    const auto it = last_scene_model_.runtime_tables.find(std::string(table_id.utf8().get_data()));
    if (it == last_scene_model_.runtime_tables.end()) {
        return {};
    }
    const std::string uuid(row_uuid.utf8().get_data());
    const auto *row = it->second.get_row(uuid);
    if (!row) {
        return {};
    }
    return serialize_runtime_table_row(uuid, *row);
}

// Returns a runtime table cell by UUID and stable column index.
Variant PeravizLoader::get_runtime_table_cell(const String &table_id, const String &row_uuid, int column_index) const {
    const auto it = last_scene_model_.runtime_tables.find(std::string(table_id.utf8().get_data()));
    if (it == last_scene_model_.runtime_tables.end()) {
        return {};
    }
    const auto cell = it->second.get_cell(std::string(row_uuid.utf8().get_data()), column_index);
    if (!cell.has_value()) {
        return {};
    }
    return to_variant(*cell);
}

// Updates one runtime table cell for validation without mutating the MVR file.
bool PeravizLoader::set_runtime_table_cell_for_test(const String &table_id, const String &row_uuid, int column_index, const Variant &value) {
    auto it = last_scene_model_.runtime_tables.find(std::string(table_id.utf8().get_data()));
    if (it == last_scene_model_.runtime_tables.end()) {
        return false;
    }
    return it->second.set_cell(std::string(row_uuid.utf8().get_data()), column_index, from_variant(value));
}

} // namespace godot
