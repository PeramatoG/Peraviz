#include "peraviz_loader.h"
#include "document/mvr_document_godot.h"
#include "runtime/peraviz_visual_runtime_godot.h"

#include "gdtf_runtime/fixture_mode_preparation.h"
#include <algorithm>

namespace godot {
namespace {
// Keep the scene fixture association by UUID, independent of the Inspector's selection label.
const peraviz::SceneModel::FixturePatch *fixture_patch(const peraviz::SceneModel &scene,
                                                        const std::string &id) {
    const auto found = std::find_if(scene.fixture_patches.begin(), scene.fixture_patches.end(),
                                    [&](const auto &patch) { return patch.fixture_uuid == id; });
    return found == scene.fixture_patches.end() ? nullptr : &*found;
}
} // namespace

// Scene extraction paths refer to immutable leased archive versions. Clear this cache on import.
const peraviz::gdtf_runtime::GdtfModeCatalog &PeravizLoader::mode_catalog(const std::string &path) {
    const auto found = mode_catalogs_.find(path);
    if (found != mode_catalogs_.end()) return found->second;
    return mode_catalogs_.emplace(path, peraviz::gdtf_runtime::read_gdtf_mode_catalog(path)).first->second;
}

// Publish exact mode metadata. Parser eligibility is distinct from presentation installation.
Dictionary PeravizLoader::document_mode_catalog(const String &uuid) {
    Dictionary result;
    Array modes;
    const auto *patch = fixture_patch(last_scene_model_, uuid.utf8().get_data());
    if (!patch || preparation_.valid()) {
        result["diagnostic"] = "Fixture is unavailable in the current imported scene.";
        result["modes"] = modes;
        return result;
    }
    result["current_mode"] = String::utf8(patch->dmx_mode.c_str());
    const auto &catalog = mode_catalog(patch->gdtf_path);
    bool current_available = false;
    for (const auto &mode : catalog.modes) {
        current_available |= mode.name == patch->dmx_mode && mode.semantic_supported;
        Dictionary row;
        row["name"] = String::utf8(mode.name.c_str());
        row["description"] = String::utf8(mode.description.c_str());
        row["geometry"] = String::utf8(mode.geometry.c_str());
        row["diagnostic"] = String::utf8(mode.diagnostic.c_str());
        row["semantic_supported"] = mode.semantic_supported;
        row["footprint_known"] = mode.footprint_known;
        Array breaks;
        for (const auto &[number, footprint] : mode.break_footprints) {
            Dictionary entry;
            entry["break"] = number - 1;
            entry["footprint"] = footprint;
            breaks.push_back(entry);
        }
        row["breaks"] = breaks;
        modes.push_back(row);
    }
    result["current_available"] = current_available;
    result["fixture_name"] = String::utf8(catalog.fixture_name.c_str());
    result["diagnostic"] = String::utf8(catalog.diagnostic.c_str());
    result["modes"] = modes;
    return result;
}

// Estimate authored occupancy from the installed scene and a bounded set of optional draft assignments.
bool PeravizLoader::document_mode_has_potential_overlap(const String &uuid, const String &mode,
                                                       const Array &assignments) {
    const auto *patch = fixture_patch(last_scene_model_, uuid.utf8().get_data());
    if (!patch || !prepared_ || preparation_.valid()) return false;
    const auto &catalog = mode_catalog(patch->gdtf_path);
    const std::string name = mode.utf8().get_data();
    const auto target = std::find_if(catalog.modes.begin(), catalog.modes.end(), [&](const auto &entry) {
        return entry.name == name && entry.footprint_known;
    });
    if (target == catalog.modes.end() || assignments.size() > int64_t(target->break_footprints.size())) return false;
    auto proposed = *patch;
    for (int64_t i = 0; i < assignments.size(); ++i) {
        if (assignments[i].get_type() != Variant::DICTIONARY) return false;
        const Dictionary row = assignments[i];
        proposed.addresses.push_back({int(row.get("break", -1)), int(row.get("universe", -1)),
                                      int(row.get("address", -1)), int(proposed.addresses.size()), true});
    }
    return peraviz::gdtf_runtime::mode_footprint_overlaps(
        last_scene_model_, proposed, *target, *prepared_->fixture_types);
}

// Preview native semantic and geometry feasibility without publishing a document or renderer change.
Dictionary PeravizLoader::preview_document_mode(const String &uuid, const String &mode, int universe_offset) {
    Dictionary result;
    result["ok"] = false;
    const auto *patch = fixture_patch(last_scene_model_, uuid.utf8().get_data());
    if (!patch || preparation_.valid()) {
        result["error"] = "Fixture is unavailable in the current imported scene.";
        return result;
    }
    if (mode == String::utf8(patch->dmx_mode.c_str())) {
        result["ok"] = true;
        result["unchanged"] = true;
        return result;
    }
    peraviz::gdtf_runtime::FixtureTypeCache local_cache;
    peraviz::gdtf_runtime::RuntimeRoutingOptions routing;
    routing.policy = peraviz::gdtf_runtime::parse_auto_span_policy(auto_span_policy_);
    const auto candidate = peraviz::gdtf_runtime::prepare_fixture_mode(
        last_scene_model_, patch->fixture_uuid, mode.utf8().get_data(), mode_catalog(patch->gdtf_path),
        model_detail_, {universe_offset,sacn_input_}, routing, prepared_ ? *prepared_->fixture_types : local_cache);
    result["ok"] = candidate.error.empty();
    result["error"] = String::utf8(candidate.error.c_str());
    result["reuse_geometry"] = candidate.reuse_geometry;
    result["unchanged"] = candidate.unchanged;
    result["geometry_node_count"] = int64_t(candidate.geometry.nodes.size());
    Array warnings;
    for (const auto &warning : candidate.warnings) warnings.push_back(String::utf8(warning.c_str()));
    result["warnings"] = warnings;
    return result;
}
// Stage a canonical command and its renderer manifest before any installed state changes.
Dictionary PeravizLoader::stage_document_mode(const Ref<PeravizMvrDocument> &document,
                                              const String &uuid, const String &name, int offset,
                                              const Array &assignments) {
    staged_mode_.reset();
    Dictionary result;
    result["ok"] = false;
    const auto reject = [&](const std::string &reason) {
        result["error"] = String::utf8(reason.c_str());
        if (document.is_valid()) document->cancel();
        return result;
    };
    if (document.is_null() || !prepared_ || preparation_.valid())
        return reject("A canonical fixture scene must be installed.");
    auto &source = document->document_;
    std::error_code error;
    if (!std::filesystem::equivalent(source.import_snapshot(), std::filesystem::u8path(last_scene_model_.source_path), error))
        return reject("The document no longer matches the installed scene.");

    const bool history = source.pending_mode();
    const std::string id = history ? source.pending().front().uuid : uuid.utf8().get_data();
    const std::string target = history ? source.pending().front().mode_after.name : name.utf8().get_data();
    const auto *patch = fixture_patch(last_scene_model_, id);
    const auto *fixture = source.fixture(id);
    if (!patch || !fixture || fixture->current_mode.name != patch->dmx_mode)
        return reject("The document fixture does not match the installed mode.");
    if (!history && target == patch->dmx_mode && fixture->current_mode.present && assignments.is_empty()) {
        result["ok"] = true;
        result["unchanged"] = true;
        return result;
    }
    const auto &catalog = mode_catalog(patch->gdtf_path);
    peraviz::gdtf_runtime::RuntimeRoutingOptions routing;
    routing.policy = peraviz::gdtf_runtime::parse_auto_span_policy(auto_span_policy_);
    std::optional<peraviz::runtime::CompiledRuntimeScene> current_routes;
    if (offset != prepared_->universe_offset.offset || sacn_input_ != prepared_->universe_offset.sacn || routing.policy != prepared_->auto_span_policy)
        current_routes = peraviz::gdtf_runtime::compile_runtime_scene(last_scene_model_, {offset,sacn_input_},
                                                                     routing, prepared_->fixture_types.get());
    const auto &installed = current_routes ? *current_routes : prepared_->compiled;
    const bool unbound = std::none_of(installed.fixtures.begin(), installed.fixtures.end(), [&](const auto &row) {
        return row.fixture_uuid == id;
    });
    const bool has_geometry = std::any_of(last_scene_model_.nodes.begin(), last_scene_model_.nodes.end(),
        [&](const auto &node) { return node.gdtf_fixture_uuid == id; });
    const auto current = std::find_if(catalog.modes.begin(), catalog.modes.end(), [&](const auto &mode) {
        return mode.name == patch->dmx_mode;
    });
    if (!history && !unbound && (current == catalog.modes.end() || !current->semantic_supported) &&
        !peraviz::gdtf_runtime::cached_fixture_type(*patch, *prepared_->fixture_types).legacy_mode_alias)
        return reject("A compatibility fallback is currently bound. Its exact controls cannot be restored by Undo.");
    if (!unbound) for (const auto &diagnostic : installed.diagnostics) {
        const bool current_fixture = diagnostic.subject == id || diagnostic.subject.rfind(id + " ", 0) == 0;
        if (current_fixture && diagnostic.severity == "error")
            return reject("The current partial mode cannot be restored safely by Undo: " + diagnostic.message);
    }
    if (!history) {
        const auto selected = std::find_if(catalog.modes.begin(), catalog.modes.end(), [&](const auto &entry) {
            return entry.name == target;
        });
        if (selected == catalog.modes.end()) return reject("The requested mode is absent from the referenced GDTF.");
        if (!selected->semantic_supported) return reject(selected->diagnostic);
        peraviz::document::PatchState additions;
        if (assignments.size() > int64_t(selected->break_footprints.size()))
            return reject("More assignments were supplied than the target mode requires.");
        for (int64_t i = 0; i < assignments.size(); ++i) {
            if (assignments[i].get_type() != Variant::DICTIONARY) return reject("Invalid MVR break assignment.");
            const Dictionary row = assignments[i];
            const Variant number = row.get("break", Variant());
            const Variant universe = row.get("universe", Variant());
            const Variant address = row.get("address", Variant());
            if (number.get_type() != Variant::INT || universe.get_type() != Variant::INT ||
                address.get_type() != Variant::INT || int64_t(number) < 0 || int64_t(number) >= INT32_MAX ||
                !selected->break_footprints.count(int(number) + 1) ||
                int64_t(universe) < 1 || int64_t(universe) > 32768 || int64_t(address) < 1 || int64_t(address) > 512)
                return reject("Assign a required MVR break with universe 1–32768 and address 1–512.");
            additions.push_back({int(number), int(universe), int(address)});
        }
        if (!source.prepare_mode(id, target, [](const auto &, const auto &) { return std::string{}; },
                                 additions, unbound, has_geometry))
            return reject(source.error());
    }
    auto proposed = *patch;
    const auto &command = source.pending().front();
    if (source.pending().size() > 1) {
        const auto &addresses = source.pending()[1].patch_after;
        proposed.addresses.clear();
        proposed.mvr_universe = proposed.mvr_address = -1;
        for (const auto &entry : addresses) {
            proposed.addresses.push_back({entry.break_id, entry.universe, entry.address,
                                          int(proposed.addresses.size()), entry.explicit_break});
            if (entry.break_id == 0) {
                proposed.mvr_universe = entry.universe;
                proposed.mvr_address = entry.address;
            }
        }
    }
    proposed.dmx_mode = target;
    const bool restore_legacy = history && !command.mode_after_unbound &&
        std::none_of(catalog.modes.begin(), catalog.modes.end(), [&](const auto &row) {
            return row.name == target && row.semantic_supported;
        }) && peraviz::gdtf_runtime::cached_fixture_type(proposed, *prepared_->fixture_types).legacy_mode_alias;
    auto candidate = peraviz::gdtf_runtime::prepare_fixture_mode(last_scene_model_, id, target, catalog,
        model_detail_, {offset,sacn_input_}, routing, *prepared_->fixture_types, &proposed,
        command.mode_after_unbound, command.mode_after_geometry, restore_legacy);
    if (!candidate.error.empty()) return reject(candidate.error);
    return stage_fixture_rebind(document, std::move(candidate), installed, offset, command.mode_after_unbound);
}

// Prepare a replacement runtime and presentation layout for a mode or topology-changing address edit.
Dictionary PeravizLoader::stage_fixture_rebind(const Ref<PeravizMvrDocument> &document,
        peraviz::gdtf_runtime::FixtureModePreparation candidate,
        const peraviz::runtime::CompiledRuntimeScene &previous, int offset, bool allow_unbound) {
    Dictionary result;
    result["ok"] = false;
    const auto reject = [&](const std::string &reason) {
        result["error"] = String::utf8(reason.c_str());
        if (document.is_valid()) document->cancel();
        return result;
    };
    if (document.is_null()) return reject("A canonical document is required to change renderer bindings.");
    auto &source = document->document_;
    std::error_code error;
    if (!std::filesystem::equivalent(source.import_snapshot(), std::filesystem::u8path(last_scene_model_.source_path), error))
        return reject("The document no longer matches the installed scene.");
    const auto &id = candidate.patch.fixture_uuid;
    if (source.pending().empty() || source.pending().front().uuid != id ||
        (!source.pending_mode() && !source.pending_patch()))
        return reject("The staged edit no longer matches the fixture.");
    if (source.pending_patch()) {
        const auto &entries = source.pending().front().patch_after;
        const auto &addresses = candidate.patch.addresses;
        if (!std::equal(entries.begin(), entries.end(), addresses.begin(), addresses.end(),
            [](const auto &entry, const auto &address) {
                return entry.break_id == address.mvr_break && entry.universe == address.universe &&
                       entry.address == address.address && entry.explicit_break == address.explicit_break;
            })) return reject("The proposed addresses no longer match the canonical command.");
    }
    const auto compiled_fixture = std::find_if(candidate.compiled.fixtures.begin(), candidate.compiled.fixtures.end(),
        [&](const auto &row) { return row.fixture_uuid == id; });
    if (!allow_unbound && compiled_fixture == candidate.compiled.fixtures.end())
        return reject("The target fixture did not compile into the native runtime.");
    const auto old_fixture = std::find_if(previous.fixtures.begin(), previous.fixtures.end(),
        [&](const auto &row) { return row.fixture_uuid == id; });
    const auto fixture_id = compiled_fixture == candidate.compiled.fixtures.end()
        ? (old_fixture == previous.fixtures.end() ? 0 : old_fixture->fixture_id) : compiled_fixture->fixture_id;
    auto runtime_plan = std::make_shared<peraviz::runtime::PeravizVisualRuntimeCore>();
    runtime_plan->install_compiled_scene(candidate.compiled);
    if (!allow_unbound && !candidate.compiled.clipped_fixtures.count(id) && !runtime_plan->has_fixture_controls(fixture_id))
        return reject("The runtime could not install the selected mode's controls.");
    auto payload = serialize_compiled_scene(candidate.compiled, offset, candidate.controls, candidate.groups, false);
    const Array fixture_results = payload["fixture_compilation_results"];
    for (int64_t i = 0; i < fixture_results.size(); ++i) {
        Dictionary row = fixture_results[i];
        if (String(row["fixture_uuid"]) == String::utf8(id.c_str()))
            row["dmx_mode"] = String::utf8(candidate.patch.dmx_mode.c_str());
    }
    result["ok"] = true;
    result["fixture_uuid"] = String::utf8(id.c_str());
    result["geometry"] = serialize_node_records(candidate.geometry.nodes);
    result["reuse_geometry"] = candidate.reuse_geometry;
    result["payload"] = payload;
    Array warnings;
    for (const auto &warning : candidate.warnings) warnings.push_back(String::utf8(warning.c_str()));
    result["warnings"] = warnings;
    Array affected;
    affected.push_back(String::utf8(id.c_str()));
    for (const auto &uuid : previous.clipped_fixtures)
        if (uuid != id && !candidate.compiled.clipped_fixtures.count(uuid))
            affected.push_back(String::utf8(uuid.c_str()));
    for (const auto &uuid : candidate.compiled.clipped_fixtures)
        if (uuid != id && !previous.clipped_fixtures.count(uuid))
            affected.push_back(String::utf8(uuid.c_str()));
    result["affected_fixtures"] = affected;
    result["command_token"] = int64_t(source.command_token());
    staged_mode_.emplace(StagedMode{document, std::move(candidate), payload, std::move(runtime_plan),
                                    fixture_id, source.revision(), source.command_token(), offset, auto_span_policy_});
    return result;
}

// Cancel the command and release its uninstalled resource lease.
void PeravizLoader::cancel_document_mode() {
    if (staged_mode_) staged_mode_->document->cancel();
    staged_mode_.reset();
}

// Publish the validated runtime, document and loader projection under exclusive presentation ownership.
bool PeravizLoader::commit_document_mode(const Ref<PeravizMvrDocument> &document,
                                         const Ref<PeravizVisualRuntime> &runtime, uint64_t command_token,bool suspended) {
    if (!staged_mode_ || staged_mode_->document != document || runtime.is_null() ||
        !runtime->async_available() || staged_mode_->policy != auto_span_policy_ || document.is_null() || (!document->pending_mode() && !document->pending_patch()))
        return false;
    auto &stage = *staged_mode_;
    auto &candidate = stage.candidate;
    const auto &command = document->document_.pending().front();
    const auto &id = candidate.patch.fixture_uuid;
    if (document->document_.revision() != stage.document_revision ||
        command_token != stage.command_token || document->document_.command_token() != stage.command_token ||
        command.uuid != id || (document->pending_mode() && command.mode_after.name != candidate.patch.dmx_mode)) return false;
    if (!runtime->replace_mode_plan(stage.runtime_plan, candidate.compiled, stage.fixture_id,
                                    candidate.reuse_geometry, suspended, stage.payload, [&] { return document->document_.commit(); }))
        return false;
    for (auto &patch : last_scene_model_.fixture_patches)
        if (patch.fixture_uuid == id) patch = candidate.patch;
    auto table = last_scene_model_.runtime_tables.find("fixtures");
    if (table != last_scene_model_.runtime_tables.end()) {
        table->second.set_cell(id, 5, int64_t(candidate.patch.mvr_universe));
        table->second.set_cell(id, 6, int64_t(candidate.patch.mvr_address));
        table->second.set_cell(id, 7, candidate.patch.dmx_mode);
    }
    if (!candidate.reuse_geometry) {
        auto &nodes = last_scene_model_.nodes;
        nodes.erase(std::remove_if(nodes.begin(), nodes.end(), [&](const auto &node) {
            return node.gdtf_fixture_uuid == id;
        }), nodes.end());
        nodes.insert(nodes.end(), std::make_move_iterator(candidate.geometry.nodes.begin()),
                     std::make_move_iterator(candidate.geometry.nodes.end()));
        last_scene_model_.asset_leases.retain(candidate.geometry.cache_lease);
        index_scene_placements();
    }
    prepared_->compiled = std::move(candidate.compiled);
    prepared_->controls = std::move(candidate.controls);
    prepared_->groups = std::move(candidate.groups);
    prepared_->universe_offset = {stage.universe_offset,sacn_input_};
    prepared_->auto_span_policy = peraviz::gdtf_runtime::parse_auto_span_policy(stage.policy);
    staged_mode_.reset();
    return true;
}
} // namespace godot
