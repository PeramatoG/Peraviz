#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/classes/ref.hpp>
#include "document/mvr_document_godot.h"
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/variant.hpp>

#include "scene_model.h"
#include "scene_setup_preparation.h"
#include "gdtf_runtime/fixture_mode_preparation.h"
#include <future>
#include <optional>
#include <unordered_map>

namespace peraviz::runtime { class PeravizVisualRuntimeCore; }

namespace godot {

class PeravizVisualRuntime;
class PeravizMvrDocument;

class PeravizLoader : public Object {
    GDCLASS(PeravizLoader, Object)

protected:
    static void _bind_methods();

public:
    Dictionary diagnostics_build_info() const;
    Array load_mvr(const String &path, bool peraviz_debug_baseline = false,
                   bool peraviz_debug_coords = false);
    bool set_dmx_auto_span_policy(const String &policy);
    String get_dmx_auto_span_policy() const;
    bool set_gdtf_model_detail(const String &detail);
    Dictionary load_3ds_mesh_data(const String &path) const;
    bool begin_load_mvr(const String &path, int universe_offset = -1);
    bool is_load_mvr_ready() const;
    String get_load_phase() const;
    Array finish_load_mvr();
    Dictionary get_load_metrics() const;
    Array get_fixtures_patch() const;
    bool commit_document_transforms(const Ref<PeravizMvrDocument> &document);
    void sync_document_inversions(const Array &values);
    Dictionary document_mode_catalog(const String &uuid);
    bool document_mode_has_potential_overlap(const String &uuid, const String &mode, const Array &assignments = Array());
    Dictionary preview_document_mode(const String &uuid, const String &mode, int universe_offset);
    Dictionary stage_document_mode(const Ref<PeravizMvrDocument> &document, const String &uuid,
                                   const String &name, int universe_offset, const Array &assignments = Array());
    void cancel_document_mode();
    bool commit_document_mode(const Ref<PeravizMvrDocument> &document,
                              const Ref<PeravizVisualRuntime> &runtime, uint64_t command_token, bool suspended);
    Dictionary document_patch_info(const String &uuid);
    Dictionary stage_document_patch(const String &uuid, const Array &entries, int universe_offset,
                                    const Ref<PeravizMvrDocument> &document = {});
    bool commit_document_patch(const Ref<PeravizVisualRuntime> &runtime);
    void cancel_document_patch();
    Dictionary build_fixture_dmx_bindings(int universe_offset = -1);
    Dictionary compile_visual_runtime_scene(int universe_offset = -1) const;
    Dictionary build_fixture_dimmer_bindings(int universe_offset = -1);
    Dictionary get_runtime_table_schema(const String &table_id) const;
    Array get_runtime_table_rows(const String &table_id) const;
    Dictionary get_runtime_table_row(const String &table_id, const String &row_uuid) const;
    Variant get_runtime_table_cell(const String &table_id, const String &row_uuid, int column_index) const;
    bool set_runtime_table_cell_for_test(const String &table_id, const String &row_uuid, int column_index, const Variant &value);

    // Protocol is snapshotted for each preparation job.
    void set_sacn_input(bool enabled) { sacn_input_ = enabled; }
private:
    bool sacn_input_ = false;
    static PackedStringArray serialize_clipped_fixtures(const peraviz::runtime::CompiledRuntimeScene &scene);
    Dictionary serialize_compiled_scene(const peraviz::runtime::CompiledRuntimeScene &scene, int universe_offset,
        const peraviz::presentation::ControlGroupAnalysis &controls,
        const std::vector<peraviz::presentation::RenderEmitterGroup> &groups, bool pack_runtime = true) const;
    Dictionary stage_fixture_rebind(const Ref<PeravizMvrDocument> &document,
        peraviz::gdtf_runtime::FixtureModePreparation candidate,
        const peraviz::runtime::CompiledRuntimeScene &previous, int offset, bool allow_unbound);
    struct StagedMode {
        Ref<PeravizMvrDocument> document;
        peraviz::gdtf_runtime::FixtureModePreparation candidate;
        Dictionary payload;
        std::shared_ptr<peraviz::runtime::PeravizVisualRuntimeCore> runtime_plan;
        int32_t fixture_id;
        uint64_t document_revision, command_token;
        int universe_offset;
        std::string policy;
    };
    std::optional<StagedMode> staged_mode_;
    static Array serialize_node_records(const std::vector<peraviz::SceneNode> &nodes);
    Array serialize_scene_nodes(bool baseline_debug, bool coords_debug);
    peraviz::GdtfModelDetail model_detail_ = peraviz::GdtfModelDetail::Default;
    std::string auto_span_policy_="auto_safe";
    peraviz::SceneSetupProgress load_progress_;
    std::future<peraviz::SceneSetupPreparation> preparation_;
    std::optional<peraviz::SceneSetupPreparation> prepared_;
    struct StagedPatch { std::string uuid; peraviz::SceneModel::FixturePatch patch; peraviz::runtime::CompiledRuntimeScene compiled; int offset; peraviz::gdtf_runtime::AutoSpanPolicy policy; };
    std::optional<StagedPatch> staged_patch_;
    void index_scene_placements();
    std::unordered_map<std::string, size_t> scene_placements_;
    peraviz::SceneModel last_scene_model_;
    std::map<std::string, peraviz::gdtf_runtime::GdtfModeCatalog> mode_catalogs_;
    const peraviz::gdtf_runtime::GdtfModeCatalog &mode_catalog(const std::string &path);
    mutable Dictionary load_metrics_;
};

} // namespace godot
