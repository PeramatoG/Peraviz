#include "runtime/additive_intensity_authority.h"
#include "gdtf_runtime/runtime_scene_compiler.h"

#include "dmx/gdtf_attribute_classifier.h"
#include "dmx/gdtf_xml_reader.h"
#include "gdtf_runtime/compiled_gdtf_fixture.h"
#include "gdtf_runtime/resolved_dmx_addresses.h"
#include "gdtf_runtime/shutter_compilation.h"
#include "gdtf_runtime/physical_resource_templates.h"
#include "gdtf_runtime/beam_source.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <unordered_map>
#include <unordered_set>
#include "runtime/color_science.h"

namespace peraviz::gdtf_runtime {
namespace {

constexpr double kReferenceLuminousFluxLm = 10000.0;

// Creates deterministic nonzero IDs from fixture UUID and semantic labels using FNV-1a.
int32_t stable_id(const std::string &fixture_uuid, const std::string &label) {
    constexpr uint64_t fnv_offset = 1469598103934665603ULL;
    constexpr uint64_t fnv_prime = 1099511628211ULL;
    uint64_t hash = fnv_offset;
    const std::string key = fixture_uuid + ":" + label;
    for (unsigned char value : key) {
        hash ^= static_cast<uint64_t>(value);
        hash *= fnv_prime;
    }
    return static_cast<int32_t>((hash % 2000000000ULL) + 1ULL);
}

// Maps parser-owned attribute identities into the current runtime semantic slice.
runtime::CompiledSemantic semantic_for_attribute(const AttributeIdentity &attribute) {
    if (attribute.canonical_family == "Dimmer") return runtime::CompiledSemantic::Dimmer;
    if (attribute.canonical_family == "Pan") return runtime::CompiledSemantic::Pan;
    if (attribute.canonical_family == "Tilt") return runtime::CompiledSemantic::Tilt;
    if (attribute.canonical_family == "Zoom") return runtime::CompiledSemantic::Zoom;
    std::string lower = dmx::lower_ascii(dmx::trim_ascii(attribute.name));
    if (lower == "coloradd_r" || lower == "colorrgb_red") return runtime::CompiledSemantic::ColorAddRed;
    if (lower == "coloradd_g" || lower == "colorrgb_green") return runtime::CompiledSemantic::ColorAddGreen;
    if (lower == "coloradd_b" || lower == "colorrgb_blue") return runtime::CompiledSemantic::ColorAddBlue;
    if (lower == "coloradd_w") return runtime::CompiledSemantic::ColorAddWhite;
    if (lower == "coloradd_ry") return runtime::CompiledSemantic::ColorAddAmber;
    if (lower == "coloradd_gy") return runtime::CompiledSemantic::ColorAddLime;
    if (lower == "coloradd_ww" || lower == "coloradd_cw" || lower == "coloradd_c" ||
        lower == "coloradd_m" || lower == "coloradd_y" || lower == "coloradd_gc" ||
        lower == "coloradd_bc" || lower == "coloradd_bm" || lower == "coloradd_rm")
        return runtime::CompiledSemantic::ColorAddLinked;
    if (lower == "cie_x") return runtime::CompiledSemantic::CieX;
    if (lower == "cie_y") return runtime::CompiledSemantic::CieY;
    if (lower == "cie_brightness") return runtime::CompiledSemantic::CieBrightness;
    if (lower == "cto") return runtime::CompiledSemantic::Cto;
    if (lower == "ctb") return runtime::CompiledSemantic::Ctb;
    if (lower == "ctc") return runtime::CompiledSemantic::Ctc;
    if (lower == "tint") return runtime::CompiledSemantic::Tint;
    if (lower == "colorsub_c" || lower == "cyan") return runtime::CompiledSemantic::ColorSubCyan;
    if (lower == "colorsub_m" || lower == "magenta") return runtime::CompiledSemantic::ColorSubMagenta;
    if (lower == "colorsub_y" || lower == "yellow") return runtime::CompiledSemantic::ColorSubYellow;
    const dmx::ParsedAttribute parsed = dmx::parse_attribute_name(attribute.name);
    if (parsed.role == dmx::AttributeRole::kDimmer) return runtime::CompiledSemantic::Dimmer;
    if (parsed.role == dmx::AttributeRole::kPan) return runtime::CompiledSemantic::Pan;
    if (parsed.role == dmx::AttributeRole::kTilt) return runtime::CompiledSemantic::Tilt;
    if (parsed.role == dmx::AttributeRole::kZoom) return runtime::CompiledSemantic::Zoom;
    return runtime::CompiledSemantic::Unknown;
}

// Returns true when the corrected color slice supports this semantic end to end.
bool is_supported_color_semantic(runtime::CompiledSemantic semantic) {
    return semantic == runtime::CompiledSemantic::ColorAddLinked || semantic == runtime::CompiledSemantic::ColorAddRed || semantic == runtime::CompiledSemantic::ColorAddGreen || semantic == runtime::CompiledSemantic::ColorAddBlue || semantic == runtime::CompiledSemantic::ColorAddWhite || semantic == runtime::CompiledSemantic::ColorAddAmber || semantic == runtime::CompiledSemantic::ColorAddLime || semantic == runtime::CompiledSemantic::ColorSubCyan || semantic == runtime::CompiledSemantic::ColorSubMagenta || semantic == runtime::CompiledSemantic::ColorSubYellow || semantic == runtime::CompiledSemantic::CieX || semantic == runtime::CompiledSemantic::CieY || semantic == runtime::CompiledSemantic::CieBrightness || semantic == runtime::CompiledSemantic::Cto || semantic == runtime::CompiledSemantic::Ctb || semantic == runtime::CompiledSemantic::Ctc || semantic == runtime::CompiledSemantic::Tint;
}

// Finds a parser-owned attribute identity by ID.
const AttributeIdentity *find_attribute(const CompiledGdtfFixtureType &fixture, int32_t attribute_id) {
    for (const AttributeIdentity &attribute : fixture.attributes) {
        if (attribute.id == attribute_id) return &attribute;
    }
    return nullptr;
}

// Finds a parser-owned component binding by ID.
const ComponentBinding *find_component(const CompiledGdtfFixtureType &fixture, int32_t component_id) {
    for (const ComponentBinding &component : fixture.components) {
        if (component.component_id == component_id) return &component;
    }
    return nullptr;
}

// Finds a parser-owned geometry identity by ID.
const GeometryInstance *find_geometry(const CompiledGdtfFixtureType &fixture, int32_t geometry_id) {
    for (const GeometryInstance &geometry : fixture.geometries) {
        if (geometry.id == geometry_id) return &geometry;
    }
    return nullptr;
}

// Returns the explicit physical range or a diagnostic fallback for the supported semantic.
void apply_physical_fallback(runtime::CompiledRuntimeScene &scene,
                             const SceneModel::FixturePatch &patch,
                             runtime::CompiledSemantic semantic,
                             runtime::CompiledDmxSourceProgram &program) {
    if (program.physical_from != 0.0 || program.physical_to != 1.0 || semantic == runtime::CompiledSemantic::Dimmer) return;
    if (semantic == runtime::CompiledSemantic::Pan) { program.physical_from = -270.0; program.physical_to = 270.0; }
    if (semantic == runtime::CompiledSemantic::Tilt) { program.physical_from = -135.0; program.physical_to = 135.0; }
    if (semantic == runtime::CompiledSemantic::Zoom) { program.physical_from = 8.0; program.physical_to = 40.0; }
    scene.diagnostics.push_back({"PVZ-GDTF-PHYSICAL-FALLBACK", "warning", "ChannelFunction is missing a valid physical range; using explicit runtime fallback.", patch.fixture_uuid + " mode=" + patch.dmx_mode + " attribute=" + program.attribute_name + " function=" + program.function_name});
}

// Builds ordered patch-adjusted source bytes for one parser-owned ChannelFunction program.
std::vector<runtime::CompiledDmxByteSource> make_sources(const SceneModel::FixturePatch &patch,
                                                         const ChannelProgram &program,
                                                         peraviz::dmx::InputMapping universe_offset) {
    std::vector<runtime::CompiledDmxByteSource> sources;
    const auto entry=source_patch(patch,program.dmx_break);
    const int universe=dmx::map_input(entry.universe, universe_offset).value();
    // Validation has already accepted the complete strict or explicitly opted-in routing.
    for (size_t index=0; index<program.dmx_offsets_1_based.size(); ++index) {
        const int64_t absolute=static_cast<int64_t>(entry.address)+program.dmx_offsets_1_based[index]-2;
        sources.push_back({static_cast<int>(universe+absolute/512),static_cast<int>(absolute%512),static_cast<int32_t>(index)});
    }

    return sources;
}

// Checks generated registry IDs without treating intentional component references as collisions.
void check_generated_id(std::unordered_set<int32_t> &ids, runtime::CompiledRuntimeScene &scene, int32_t id, const std::string &subject) {
    if (id <= 0 || !ids.insert(id).second) scene.diagnostics.push_back({"PVZ-RUNTIME-ID-COLLISION", "error", "Native compiler generated an invalid or duplicate runtime ID.", subject});
}


// Normalizes official GDTF BeamType values into renderer-facing profile labels.
std::string normalize_beam_type(const std::string &beam_type) {
    const std::string lower = dmx::lower_ascii(dmx::trim_ascii(beam_type));
    if (lower == "wash") return "Wash";
    if (lower == "spot") return "Spot";
    if (lower == "pc") return "PC";
    if (lower == "fresnel") return "Fresnel";
    if (lower == "rectangle") return "Rectangle";
    if (lower == "none") return "None";
    if (lower == "glow") return "Glow";
    return "Wash";
}

// Returns true when a normalized BeamType creates a projected renderer beam.
bool is_projected_beam_type(const std::string &beam_type) {
    return beam_type == "Wash" || beam_type == "Spot" || beam_type == "Rectangle" || beam_type == "PC" || beam_type == "Fresnel";
}

// Resolves GDTF Beam LuminousFlux provenance and renderer scales for one exact Beam geometry.
void resolve_luminous_flux(runtime::CompiledRuntimeScene &out, runtime::CompiledBeamOpticalProfile &profile, const SceneNode &node, const SceneModel::FixturePatch &patch) {
    profile.raw_luminous_flux = node.has_luminous_flux ? static_cast<double>(node.luminous_flux) : kReferenceLuminousFluxLm;
    if (!node.has_luminous_flux) {
        profile.effective_luminous_flux_lm = kReferenceLuminousFluxLm;
        profile.luminous_flux_source = "gdtf_default";
    } else if (std::isfinite(profile.raw_luminous_flux) && profile.raw_luminous_flux >= 0.0) {
        profile.effective_luminous_flux_lm = profile.raw_luminous_flux;
        profile.luminous_flux_source = "explicit";
    } else {
        profile.effective_luminous_flux_lm = 0.0;
        profile.luminous_flux_source = "invalid_safe_value";
        out.diagnostics.push_back({"PVZ-GDTF-BEAM-LUMINOUS-FLUX-INVALID", "warning", "Beam geometry has invalid explicit LuminousFlux; using a safe non-negative renderer value.", patch.fixture_uuid + " geometry=" + node.gdtf_geometry_path});
    }
    profile.luminous_flux = profile.effective_luminous_flux_lm;
    profile.emission_lumen_scale = profile.effective_luminous_flux_lm / kReferenceLuminousFluxLm;
    profile.projected_lumen_scale = profile.has_projected_beam ? profile.emission_lumen_scale : 0.0;
}

// Appends exact Beam profiles, retaining authored/default optical provenance at setup.
void append_beam_profiles(runtime::CompiledRuntimeScene &out, const std::vector<const SceneNode *> &beams, const SceneModel::FixturePatch &patch, int32_t fixture_id,
        const std::vector<runtime::CompiledEmitterResource> &emitters) {
    for (const SceneNode *node_ptr : beams) {
        const SceneNode &node = *node_ptr;
        runtime::CompiledBeamOpticalProfile profile;
        profile.fixture_id = fixture_id;
        profile.fixture_uuid = patch.fixture_uuid;
        profile.geometry_path = node.gdtf_geometry_path;
        profile.geometry_key = node.gdtf_geometry_key;
        profile.render_target_id = stable_id(patch.fixture_uuid, "beam:target:" + node.gdtf_geometry_path);
        profile.beam_type_explicit = node.has_beam_type;
        profile.beam_angle_explicit = node.has_beam_angle;
        profile.field_angle_explicit = node.has_field_angle;
        profile.beam_type = normalize_beam_type(node.has_beam_type ? node.beam_type : "Wash");
        profile.beam_angle_deg = node.has_beam_angle ? node.beam_angle : profile.beam_angle_deg;
        profile.field_angle_deg = node.has_field_angle ? node.field_angle : profile.field_angle_deg;
        profile.beam_radius_m = node.has_beam_radius ? node.beam_radius : profile.beam_radius_m;
        profile.throw_ratio = node.has_throw_ratio ? node.throw_ratio : profile.throw_ratio;
        profile.rectangle_ratio = node.has_rectangle_ratio ? node.rectangle_ratio : profile.rectangle_ratio;
        resolve_beam_source(profile, node, emitters, out.diagnostics);
        profile.beam_angle_source = node.beam_angle_invalid ? "invalid-fallback" : node.has_beam_angle ? "explicit" : "gdtf-default";
        profile.field_angle_source = node.field_angle_invalid ? "invalid-fallback" : node.has_field_angle ? "explicit" : "gdtf-default";
        profile.beam_radius_source = node.has_beam_radius ? "explicit" :
            node.beam_radius_authored ? "malformed" : "gdtf-default";
        profile.beam_radius_raw = node.beam_radius_raw;
        profile.has_projected_beam = is_projected_beam_type(profile.beam_type);
        resolve_luminous_flux(out, profile, node, patch);
        if (node.beam_angle_invalid || node.field_angle_invalid || profile.beam_radius_source == "malformed" || !std::isfinite(profile.beam_radius_m) || profile.beam_radius_m <= 0.0 || profile.beam_angle_deg < 0.0 || profile.rectangle_ratio <= 0.0) {
            profile.valid = false;
            out.diagnostics.push_back({"PVZ-GDTF-BEAM-PROFILE-INVALID", "warning", "Beam geometry profile contains invalid optical values.", patch.fixture_uuid + " geometry=" + node.gdtf_geometry_path});
        }
        out.beam_profiles.push_back(profile);
    }
}

// Builds a cache key for parser-owned fixture type compilation.
std::string fixture_type_cache_key(const SceneModel::FixturePatch &patch, const CompiledGdtfFixtureType &type) {
    return patch.gdtf_path + "\n" + type.dmx_mode_name;
}

// Adds parser setup counters from a unique fixture type into the runtime setup report.
void add_fixture_type_counters(runtime::CompiledRuntimeScene &out, const CompiledGdtfFixtureType &fixture_type) {
    out.gdtf_files_opened += fixture_type.gdtf_files_opened;
    out.selected_modes_found += fixture_type.selected_modes_found;
    out.dmxchannels_containers_found += fixture_type.dmxchannels_containers_found;
    out.dmxchannel_records_found += fixture_type.dmxchannel_records_found;
    out.logical_channels_found += fixture_type.logical_channels_found;
    out.channel_functions_found += fixture_type.channel_functions_found;
    out.dimmer_program_count += fixture_type.dimmer_program_count;
    out.pan_program_count += fixture_type.pan_program_count;
    out.tilt_program_count += fixture_type.tilt_program_count;
    out.zoom_program_count += fixture_type.zoom_program_count;
    out.color_program_count += fixture_type.color_program_count;
}

// Appends one runtime property containing all ChannelFunction programs for the same component.
void append_property(runtime::CompiledRuntimeScene &scene,
                     const SceneModel::FixturePatch &patch,
                     const CompiledGdtfFixtureType &fixture_type,
                     const ComponentBinding &component,
                     const std::vector<const ChannelProgram *> &programs,
                     peraviz::dmx::InputMapping universe_offset,
                     int32_t fixture_id,
                     int32_t &next_program_id) {
    if (programs.empty()) return;
    const AttributeIdentity *attribute = find_attribute(fixture_type, component.attribute_id);
    const GeometryInstance *geometry = find_geometry(fixture_type, component.geometry_instance_id);
    if (!attribute || !geometry) return;
    const runtime::CompiledSemantic semantic = semantic_for_attribute(*attribute);
    if (semantic == runtime::CompiledSemantic::Unknown || is_supported_color_semantic(semantic)) return;
    const bool is_color_semantic = false;
    const std::string semantic_label = semantic == runtime::CompiledSemantic::Pan ? "pan" : semantic == runtime::CompiledSemantic::Tilt ? "tilt" : semantic == runtime::CompiledSemantic::Zoom ? "zoom" : (semantic == runtime::CompiledSemantic::Dimmer ? "dimmer" : "color");
    const int32_t component_id = stable_id(patch.fixture_uuid, semantic_label + ":component:" + geometry->path);
    const int32_t target_id = semantic == runtime::CompiledSemantic::Zoom ? stable_id(patch.fixture_uuid, "beam:target:" + geometry->path) : (semantic == runtime::CompiledSemantic::Dimmer ? stable_id(patch.fixture_uuid, semantic_label + ":target:" + geometry->path) : component_id);
    const int32_t property_id = stable_id(patch.fixture_uuid, semantic_label + ":property:" + geometry->path);
    runtime::CompiledComponentProperty property;
    property.property_id = property_id;
    property.fixture_id = fixture_id;
    property.component_id = component_id;
    property.render_target_id = target_id;
    property.semantic = semantic;
    property.geometry_id = geometry->id;
    property.geometry_name = geometry->path.empty() ? geometry->name : geometry->path;
    for (const ChannelProgram *parser_program : programs) {
        runtime::CompiledDmxSourceProgram runtime_program;
        runtime_program.program_id = next_program_id++;
        runtime_program.semantic = semantic;
        runtime_program.sources = make_sources(patch, *parser_program, universe_offset);
        if (runtime_program.sources.empty()) continue;
        runtime_program.dmx_from = parser_program->dmx_from;
        runtime_program.dmx_to = parser_program->dmx_to;
        runtime_program.physical_from = parser_program->physical_from;
        runtime_program.physical_to = parser_program->physical_to;
        runtime_program.attribute_name = parser_program->attribute_name.empty() ? attribute->name : parser_program->attribute_name;
        runtime_program.function_name = parser_program->function_name.empty() ? runtime_program.attribute_name : parser_program->function_name;
        runtime_program.geometry_id = geometry->id;
        runtime_program.geometry_name = property.geometry_name;
        runtime_program.parser_program_id = parser_program->id;
        runtime_program.dmx_channel_id = parser_program->dmx_channel_id;
        runtime_program.activation = parser_program->mode_master;
        apply_physical_fallback(scene, patch, semantic, runtime_program);
        scene.source_programs.push_back(runtime_program);
        property.contributors.push_back({runtime_program.program_id, 1.0, runtime::CompiledContributorOperation::WeightedAdd});
    }
    if (!property.contributors.empty()) scene.properties.push_back(property);
}

// Returns true when a channel geometry controls a candidate Beam output by GDTF trickle-down inheritance.
bool color_channel_controls_beam(const GeometryInstance &channel_geometry, const runtime::CompiledBeamOpticalProfile &beam) {
    if (channel_geometry.path.empty()) return true;
    return beam.geometry_path == channel_geometry.path || beam.geometry_path.rfind(channel_geometry.path + "/", 0) == 0;
}

// Appends target-level color programs after Beam target IDs are known.
void append_color_targets(runtime::CompiledRuntimeScene &scene,
                          const SceneModel::FixturePatch &patch,
                          const CompiledGdtfFixtureType &fixture_type,
                          peraviz::dmx::InputMapping universe_offset,
                          int32_t fixture_id,
                          int32_t &next_program_id) {
    std::unordered_map<int32_t, const AttributeIdentity *> attributes_by_id;
    std::unordered_map<int32_t, const GeometryInstance *> geometries_by_id;
    for (const AttributeIdentity &attribute : fixture_type.attributes) attributes_by_id[attribute.id] = &attribute;
    for (const GeometryInstance &geometry : fixture_type.geometries) geometries_by_id[geometry.id] = &geometry;
    std::unordered_map<int32_t, runtime::CompiledColorTargetProgram> targets_by_beam_id;
    for (const ChannelProgram &parser_program : fixture_type.channel_programs) {
        auto attribute_it = attributes_by_id.find(parser_program.attribute_id);
        auto geometry_it = geometries_by_id.find(parser_program.geometry_instance_id);
        if (attribute_it == attributes_by_id.end() || geometry_it == geometries_by_id.end()) continue;
        const runtime::CompiledSemantic semantic = semantic_for_attribute(*attribute_it->second);
        if (!is_supported_color_semantic(semantic)) continue;
        if (semantic == runtime::CompiledSemantic::ColorAddLinked && parser_program.emitter_resource_id <= 0) {
            scene.diagnostics.push_back({"PVZ-GDTF-ADDITIVE-UNCHARACTERIZED","warning",
                "This additive primary requires a physical Emitter.",patch.fixture_uuid+" "+parser_program.attribute_name});
            continue;
        }
        runtime::CompiledDmxSourceProgram runtime_program;
        runtime_program.program_id = next_program_id++;
        runtime_program.semantic = semantic;
        runtime_program.sources = make_sources(patch, parser_program, universe_offset);
        if (runtime_program.sources.empty()) continue;
        runtime_program.dmx_from = parser_program.dmx_from;
        runtime_program.dmx_to = parser_program.dmx_to;
        runtime_program.physical_from = parser_program.physical_from;
        runtime_program.physical_to = parser_program.physical_to;
        runtime_program.attribute_name = parser_program.attribute_name;
        runtime_program.function_name = parser_program.function_name.empty() ? parser_program.attribute_name : parser_program.function_name;
        runtime_program.geometry_id = parser_program.geometry_instance_id;
        runtime_program.geometry_name = geometry_it->second->path;
        runtime_program.emitter_resource_id = parser_program.emitter_resource_id > 0 ? stable_id(patch.fixture_uuid, "emitter:" + std::to_string(parser_program.emitter_resource_id)) : 0;
        runtime_program.filter_resource_id = parser_program.filter_resource_id > 0 ? stable_id(patch.fixture_uuid, "filter:" + std::to_string(parser_program.filter_resource_id)) : 0;
        runtime_program.color_space_name = parser_program.color_space_name;
        runtime_program.parser_program_id = parser_program.id;
        runtime_program.dmx_channel_id = parser_program.dmx_channel_id;
        runtime_program.activation = parser_program.mode_master;
        scene.source_programs.push_back(runtime_program);
        for (const runtime::CompiledBeamOpticalProfile &beam : scene.beam_profiles) {
            if (beam.fixture_id != fixture_id || !color_channel_controls_beam(*geometry_it->second, beam)) continue;
            runtime::CompiledColorTargetProgram &target = targets_by_beam_id[beam.render_target_id];
            if (target.beam_render_target_id == 0) {
                target.color_target_id = stable_id(patch.fixture_uuid, "color:target:" + beam.geometry_path);
                target.fixture_id = fixture_id;
                target.beam_render_target_id = beam.render_target_id;
                target.geometry_id = beam.geometry_instance_id;
                target.geometry_name = beam.geometry_path;
                target.geometry_key = beam.geometry_key;
            }
            const bool additive = semantic == runtime::CompiledSemantic::ColorAddLinked || semantic == runtime::CompiledSemantic::ColorAddRed || semantic == runtime::CompiledSemantic::ColorAddGreen || semantic == runtime::CompiledSemantic::ColorAddBlue || semantic == runtime::CompiledSemantic::ColorAddWhite || semantic == runtime::CompiledSemantic::ColorAddAmber || semantic == runtime::CompiledSemantic::ColorAddLime;
            target.additive_source = target.additive_source || additive;
            const bool valid_additive_physical = !additive || (parser_program.physical_from >= 0.0 && parser_program.physical_from <= 1.0 && parser_program.physical_to >= 0.0 && parser_program.physical_to <= 1.0);
            target.inputs.push_back({runtime_program.program_id, semantic, 0.0, !valid_additive_physical, runtime_program.emitter_resource_id, runtime_program.filter_resource_id});
        }
    }
    for (auto &[_, target] : targets_by_beam_id) {
        if (!target.inputs.empty()) scene.color_targets.push_back(target);
    }
}

// Finds a parser-owned wheel by local ID.
const ParsedWheel *find_wheel(const CompiledGdtfFixtureType &fixture, int32_t wheel_id) {
    for (const ParsedWheel &wheel : fixture.wheels) if (wheel.id == wheel_id) return &wheel;
    return nullptr;
}

struct WheelTransmissionCook {
    runtime::LinearRgb shape{1.0, 1.0, 1.0};
    double gain = 1.0;
    bool valid = true;
    bool closed = false;
    bool clamped_negative = false;
};

// Clamps passive filter scalar transmission to the renderer-supported range.
double clamp_passive_filter_gain(runtime::CompiledRuntimeScene &scene, const SceneModel::FixturePatch &patch, const std::string &subject, double gain) {
    if (!std::isfinite(gain) || gain < 0.0) return 0.0;
    if (gain > 1.0) {
        scene.diagnostics.push_back({"PVZ-GDTF-WHEEL-FILTER-TRANSMISSION-CLAMPED", "warning", "Passive wheel Filter transmission above 1.0 was clamped to avoid creating energy.", patch.fixture_uuid + " " + subject + " gain=" + std::to_string(gain)});
        return 1.0;
    }
    return gain;
}

// Converts linear RGB into bounded transmission shape and an optional scalar gain.
WheelTransmissionCook cook_transmission_from_linear(runtime::CompiledRuntimeScene &scene,
                                                    const SceneModel::FixturePatch &patch,
                                                    const std::string &subject,
                                                    runtime::LinearRgb linear,
                                                    bool extract_gain,
                                                    bool zero_source_means_closed) {
    WheelTransmissionCook cooked;
    const double values[3] = {linear.r, linear.g, linear.b};
    cooked.clamped_negative = values[0] < 0.0 || values[1] < 0.0 || values[2] < 0.0;
    if (cooked.clamped_negative) {
        scene.diagnostics.push_back({"PVZ-GDTF-WHEEL-FILTER-RGB-CLAMPED", "warning", "Wheel Filter RGB transmission contained negative components that were clamped for subtractive rendering.", patch.fixture_uuid + " " + subject});
    }
    runtime::LinearRgb safe{std::isfinite(linear.r) ? std::max(0.0, linear.r) : 0.0,
                            std::isfinite(linear.g) ? std::max(0.0, linear.g) : 0.0,
                            std::isfinite(linear.b) ? std::max(0.0, linear.b) : 0.0};
    const double max_component = std::max(safe.r, std::max(safe.g, safe.b));
    if (max_component <= 0.0 || !std::isfinite(max_component)) {
        if (zero_source_means_closed) {
            cooked.shape = {1.0, 1.0, 1.0};
            cooked.gain = 0.0;
            cooked.closed = true;
            return cooked;
        }
        cooked.valid = false;
        return cooked;
    }
    cooked.shape = {std::clamp(safe.r / max_component, 0.0, 1.0),
                    std::clamp(safe.g / max_component, 0.0, 1.0),
                    std::clamp(safe.b / max_component, 0.0, 1.0)};
    cooked.gain = extract_gain ? max_component : 1.0;
    return cooked;
}

// Derives a bounded transmission shape from a ColorCIE value and extracts Y-derived energy once when requested.
WheelTransmissionCook cook_transmission_from_cie(runtime::CompiledRuntimeScene &scene,
                                                 const SceneModel::FixturePatch &patch,
                                                 const std::string &subject,
                                                 const PhysicalColorCIE &color,
                                                 bool extract_gain) {
    const runtime::CieXyz xyz = runtime::cie_xyy_to_xyz({color.x, color.y, color.Y, true});
    const runtime::LinearRgb rgb = runtime::xyz_to_linear_srgb(xyz);
    WheelTransmissionCook cooked = cook_transmission_from_linear(scene, patch, subject, rgb, false, color.Y <= 0.0);
    if (extract_gain && cooked.valid && !cooked.closed) cooked.gain = color.Y;
    return cooked;
}

// Chooses the most complete Filter measurement for full-insertion wheel slots.
const PhysicalColorMeasurement *select_filter_measurement(const PhysicalFilterResource &filter) {
    const PhysicalColorMeasurement *measurement = nullptr;
    for (const PhysicalColorMeasurement &candidate : filter.measurements) {
        if (measurement == nullptr || candidate.physical_percent >= measurement->physical_percent) measurement = &candidate;
    }
    return measurement;
}

// Detects the narrow Peraviz compatibility case where an isolated zero conflicts with visible linked color metadata.
bool is_contradictory_zero_measurement(const PhysicalFilterResource &filter, const ParsedWheelSlot &slot, const PhysicalColorMeasurement &measurement) {
    return measurement.transmission_state == ParsedNumericState::Valid && measurement.transmission == 0.0 &&
           measurement.physical_state == ParsedNumericState::Valid && measurement.physical_percent >= 100.0 &&
           measurement.spectral_points.empty() && filter.measurements.size() == 1 && filter.color.valid && filter.color.Y > 0.0 &&
           slot.color.valid && slot.color.Y > 0.0;
}

// Cooks one wheel slot into immutable renderer-ready optical data.
runtime::CompiledWheelPaletteSlot cook_wheel_slot(runtime::CompiledRuntimeScene &scene, const SceneModel::FixturePatch &patch, const CompiledGdtfFixtureType &fixture_type, const ParsedWheel &wheel, const ParsedWheelSlot &slot) {
    runtime::CompiledWheelPaletteSlot out;
    out.slot_index = slot.slot_index;
    out.name = slot.name;
    out.filter_resource_id = slot.filter_resource_id;
    out.media_file_name = slot.media_file_name;
    out.provenance = slot.provenance;
    WheelTransmissionCook cooked;
    bool known_color_data=slot.filter_resource_id==0 && (slot.color.valid || slot.provenance=="default_white");
    if (slot.filter_resource_id > 0) {
        bool found_filter = false;
        for (const PhysicalFilterResource &filter : fixture_type.filters) {
            if (filter.id != slot.filter_resource_id) continue;
            found_filter = true;
            const PhysicalColorMeasurement *measurement = select_filter_measurement(filter);
            known_color_data=filter.color.valid || (measurement && measurement->transmission_state==ParsedNumericState::Valid);
            if (measurement != nullptr) {
                std::vector<runtime::SpectralSample> samples;
                for (const PhysicalSpectralPoint &point : measurement->spectral_points) samples.push_back({point.wavelength_nm, point.energy});
                const runtime::CieXyz xyz = runtime::spectrum_to_xyz(samples);
                if (xyz.valid) {
                    cooked = cook_transmission_from_linear(scene, patch, "filter=" + filter.name, runtime::xyz_to_linear_srgb(xyz), false, false);
                    if (measurement->transmission_state == ParsedNumericState::Valid) {
                        cooked.gain = clamp_passive_filter_gain(scene, patch, "filter=" + filter.name, measurement->transmission);
                        out.provenance = "filter_measurement_spectrum_and_transmission:" + filter.name;
                    } else if (filter.color.valid) {
                        cooked.gain = clamp_passive_filter_gain(scene, patch, "filter=" + filter.name, filter.color.Y);
                        out.provenance = "filter_measurement_spectrum_filter_cie_gain:" + filter.name;
                    }
                    scene.diagnostics.push_back({"PVZ-GDTF-WHEEL-FILTER-SPECTRUM-RELATIVE", "info", "Wheel Filter measurement spectrum is used as relative chromatic shape; scalar energy is applied exactly once.", patch.fixture_uuid + " filter=" + filter.name});
                } else if (is_contradictory_zero_measurement(filter, slot, *measurement)) {
                    cooked = cook_transmission_from_cie(scene, patch, "filter=" + filter.name, filter.color, true);
                    cooked.gain = clamp_passive_filter_gain(scene, patch, "filter=" + filter.name, cooked.gain);
                    out.provenance = "peraviz_contradictory_zero_filter_color_cie:" + filter.name;
                    scene.diagnostics.push_back({"PVZ-GDTF-WHEEL-FILTER-CONTRADICTORY-ZERO", "warning", "A lone full-insertion zero Transmission without spectrum contradicts visible Filter and Wheel Slot ColorCIE; Peraviz uses linked Filter ColorCIE shape and normalized Y for visualization.", patch.fixture_uuid + " fixture=" + fixture_type.fixture_type_name + " wheel=" + wheel.name + " slot=" + slot.name + " filter=" + filter.name + " physical=" + std::to_string(measurement->physical_percent) + " transmission=0 ColorCIE.Y=" + std::to_string(filter.color.Y) + " fallback=FilterColorCIE provenance=PeravizContradictoryZeroFallback"});
                } else if (filter.color.valid && measurement->transmission_state == ParsedNumericState::Valid) {
                    cooked = cook_transmission_from_cie(scene, patch, "filter=" + filter.name, filter.color, false);
                    cooked.gain = clamp_passive_filter_gain(scene, patch, "filter=" + filter.name, measurement->transmission);
                    out.provenance = measurement->transmission == 0.0 ? "confirmed_optical_blackout:" + filter.name : "filter_measurement_color_cie_shape:" + filter.name;
                } else if (filter.color.valid) {
                    cooked = cook_transmission_from_cie(scene, patch, "filter=" + filter.name, filter.color, true);
                    cooked.gain = clamp_passive_filter_gain(scene, patch, "filter=" + filter.name, cooked.gain);
                    out.provenance = "filter_color_cie_missing_invalid_transmission:" + filter.name;
                } else {
                    cooked.shape = {1.0, 1.0, 1.0};
                    cooked.gain = measurement->transmission_state == ParsedNumericState::Valid ? clamp_passive_filter_gain(scene, patch, "filter=" + filter.name, measurement->transmission) : 1.0;
                    out.provenance = measurement->transmission_state == ParsedNumericState::Valid ? "filter_measurement_neutral_shape:" + filter.name : "identity_missing_invalid_filter_data:" + filter.name;
                }
            } else if (filter.color.valid) {
                cooked = cook_transmission_from_cie(scene, patch, "filter=" + filter.name, filter.color, true);
                cooked.gain = clamp_passive_filter_gain(scene, patch, "filter=" + filter.name, cooked.gain);
                out.provenance = "filter_color_cie_shape_gain:" + filter.name;
                scene.diagnostics.push_back({"PVZ-GDTF-WHEEL-FILTER-COLORCIE-NO-MEASUREMENT", "info", "Wheel Filter ColorCIE is used for both relative chromatic shape and scalar transmission because no measurement transmission is present.", patch.fixture_uuid + " filter=" + filter.name});
            }
            break;
        }
        if (!found_filter) {
            scene.diagnostics.push_back({"PVZ-GDTF-WHEEL-FILTER-LINK-MISSING", "warning", "Wheel Slot references a missing Filter; using identity transmission fallback.", patch.fixture_uuid + " slot=" + std::to_string(slot.slot_index)});
        }
    } else if (slot.color.valid) {
        cooked = cook_transmission_from_cie(scene, patch, "slot=" + std::to_string(slot.slot_index), slot.color, true);
        cooked.gain = clamp_passive_filter_gain(scene, patch, "slot=" + std::to_string(slot.slot_index), cooked.gain);
    }
    out.uniform_color_presentation=known_color_data && cooked.valid && !slot.has_unproven_presentation && slot.media_file_name.empty();
    if (!cooked.valid) {
        scene.diagnostics.push_back({"PVZ-GDTF-WHEEL-SLOT-COOK-FALLBACK", "warning", "Wheel Slot color cooked to invalid RGB; using identity fallback.", patch.fixture_uuid + " slot=" + std::to_string(slot.slot_index)});
        cooked.shape = {1.0, 1.0, 1.0};
        cooked.gain = 1.0;
    }
    out.linear_red = static_cast<float>(cooked.shape.r);
    out.linear_green = static_cast<float>(cooked.shape.g);
    out.linear_blue = static_cast<float>(cooked.shape.b);
    out.gain = static_cast<float>(cooked.gain);
    out.srgb_red = cooked.gain <= 0.0 ? 0.0f : static_cast<float>(runtime::srgb_encode(cooked.shape.r));
    out.srgb_green = cooked.gain <= 0.0 ? 0.0f : static_cast<float>(runtime::srgb_encode(cooked.shape.g));
    out.srgb_blue = cooked.gain <= 0.0 ? 0.0f : static_cast<float>(runtime::srgb_encode(cooked.shape.b));
    out.identity = out.media_file_name.empty() && std::fabs(out.linear_red - 1.0f) < 0.001f && std::fabs(out.linear_green - 1.0f) < 0.001f && std::fabs(out.linear_blue - 1.0f) < 0.001f && std::fabs(out.gain - 1.0f) < 0.001f;
    return out;
}


// Distinguishes seated Color selection from indexed, temporal and unproven wheel attributes.
runtime::CompiledWheelMode classify_wheel_mode(const std::string &attribute_name) {
    const std::string lower = dmx::lower_ascii(dmx::trim_ascii(attribute_name));
    if (lower.find("wheelaudio") != std::string::npos) return runtime::CompiledWheelMode::AudioUnsupported;
    if (lower.find("wheelrandom") != std::string::npos) return runtime::CompiledWheelMode::Random;
    if (lower.find("wheelspin") != std::string::npos) return runtime::CompiledWheelMode::Spin;
    if (lower.find("wheelindex") != std::string::npos) return runtime::CompiledWheelMode::Index;
    const bool numbered_color=lower.size()>5 && lower.rfind("color",0)==0 &&
        std::all_of(lower.begin()+5,lower.end(),[](unsigned char c) { return c>='0' && c<='9'; });
    if (numbered_color || lower=="colorwheel" || lower=="colorselect") return runtime::CompiledWheelMode::Select;
    return runtime::CompiledWheelMode::OtherUnsupported;
}

// Recognizes wheel-owning Color identities, without classifying unrelated Color controls as wheels.
bool color_attribute_requires_wheel(const AttributeIdentity &attribute) {
    if (attribute.known_official && attribute.canonical_family == "Color") return true;
    if (attribute.name == "ColorWheel" || attribute.name == "ColorSelect") return true;
    const size_t suffix = attribute.name.find("Wheel");
    if (suffix == std::string::npos) return false;
    const auto selection = normalize_attribute_identity(0, attribute.name.substr(0, suffix));
    if (!selection.known_official || selection.canonical_family != "Color") return false;
    const std::string operation = attribute.name.substr(suffix);
    return operation == "WheelIndex" || operation == "WheelSpin" || operation == "WheelRandom" || operation == "WheelAudio";
}

// Retains unsupported FX source bytes, ranges and activation without claiming a live evaluator.
int32_t retain_unsupported_color_source(runtime::CompiledRuntimeScene &scene, const SceneModel::FixturePatch &patch,
        const ChannelProgram &parser_program, const std::unordered_map<int32_t,const GeometryInstance*> &geometries,
        peraviz::dmx::InputMapping universe, int32_t &next_program_id) {
    runtime::CompiledDmxSourceProgram program;
    program.program_id=next_program_id++;
    program.sources=make_sources(patch,parser_program,universe);
    program.dmx_from=parser_program.dmx_from; program.dmx_to=parser_program.dmx_to;
    program.physical_from=parser_program.physical_from; program.physical_to=parser_program.physical_to;
    program.attribute_name=parser_program.attribute_name; program.function_name=parser_program.function_name;
    program.geometry_id=parser_program.geometry_instance_id;
    const auto geometry=geometries.find(program.geometry_id);
    if (geometry!=geometries.end()) program.geometry_name=geometry->second->path;
    program.parser_program_id=parser_program.id; program.dmx_channel_id=parser_program.dmx_channel_id;
    program.activation=parser_program.mode_master;
    const int32_t id=program.program_id;
    scene.source_programs.push_back(std::move(program));
    return id;
}

// Retains exact Color-wheel bindings and separates unsupported effects from missing resources.
void append_wheel_targets(runtime::CompiledRuntimeScene &scene,
                          const SceneModel::FixturePatch &patch,
                          const CompiledGdtfFixtureType &fixture_type,
                          peraviz::dmx::InputMapping universe_offset,
                          int32_t fixture_id,
                          int32_t &next_program_id) {
    std::unordered_map<int32_t, const AttributeIdentity *> attributes_by_id;
    std::unordered_map<int32_t, const GeometryInstance *> geometries_by_id;
    for (const AttributeIdentity &attribute : fixture_type.attributes) attributes_by_id[attribute.id] = &attribute;
    for (const GeometryInstance &geometry : fixture_type.geometries) geometries_by_id[geometry.id] = &geometry;
    std::unordered_map<int32_t, int32_t> renderer_id_by_wheel;
    std::unordered_map<int32_t, int32_t> gobo_id_by_wheel;
    for (const ParsedWheel &wheel : fixture_type.wheels) {
        if (wheel.slots.empty()) continue;
        runtime::CompiledWheelPalette palette;
        palette.fixture_id = fixture_id;
        palette.wheel_renderer_id = stable_id(patch.fixture_uuid, "wheel:palette:" + wheel.name);
        palette.name = wheel.name;
        int32_t expected_slot_index = 1;
        for (const ParsedWheelSlot &slot : wheel.slots) {
            runtime::CompiledWheelPaletteSlot compiled_slot = cook_wheel_slot(scene, patch, fixture_type, wheel, slot);
            if (slot.slot_index != expected_slot_index || compiled_slot.slot_index != slot.slot_index) {
                scene.diagnostics.push_back({"PVZ-GDTF-WHEEL-SLOT-INTEGRITY", "error", "Wheel Slot declaration order and compiled one-based index diverged.", patch.fixture_uuid + " wheel=" + wheel.name + " slot=" + std::to_string(slot.slot_index)});
            }
            palette.slots.push_back(compiled_slot);
            ++expected_slot_index;
        }
        renderer_id_by_wheel[wheel.id] = palette.wheel_renderer_id;
        const int32_t gobo_wheel_id = stable_id(fixture_type.fixture_type_name, "gobo:wheel:" + wheel.name);
        gobo_id_by_wheel[wheel.id] = gobo_wheel_id;
        for (const ParsedWheelSlot &slot : wheel.slots) {
            runtime::CompiledGoboAsset asset;
            asset.wheel_id = gobo_wheel_id;
            asset.slot_index = slot.slot_index;
            asset.source_media_reference = slot.media_file_name;
            asset.extracted_media_path = slot.extracted_media_path;
            asset.extraction_provenance = slot.provenance;
            asset.open_slot = slot.media_file_name.empty();
            asset.media_valid = !asset.open_slot && !asset.extracted_media_path.empty();
            asset.gobo_asset_id = asset.media_valid ? stable_id(fixture_type.fixture_type_name, "gobo:asset:" + slot.media_file_name) : 0;
            scene.gobo_assets.push_back(asset);
        }
        scene.wheel_palettes.push_back(palette);
    }
    for (const ChannelProgram &parser_program : fixture_type.channel_programs) {
        // Retains effect status separately from resolved Color and optical presentation compatibility.
        auto record_color_presentation=[&](runtime::ColorPresentationStatus reason,const char *code,const char *message) {
            auto geometry=geometries_by_id.find(parser_program.geometry_instance_id);
            for (auto &beam:scene.beam_profiles) if (beam.fixture_id==fixture_id &&
                    (geometry==geometries_by_id.end() || color_channel_controls_beam(*geometry->second,beam)) &&
                    beam.color_presentation_status!=runtime::ColorPresentationStatus::MissingWheelResource) beam.color_presentation_status=reason;
            scene.diagnostics.push_back({code,"warning",message,patch.fixture_uuid+" attribute="+parser_program.attribute_name});
        };
        const std::string lower_attribute=dmx::lower_ascii(parser_program.attribute_name);
        if (lower_attribute.rfind("color",0)==0 && lower_attribute.size()>5 && lower_attribute.substr(lower_attribute.size()-4)=="mode") {
            scene.diagnostics.push_back({"PVZ-WHEEL-MODE","info","ModeMaster selects linked functions. Unmapped mode and shortcut labels have no standardized DMX values.",parser_program.attribute_name});
        }
        if (lower_attribute.rfind("coloreffects",0)==0) {
            record_color_presentation(runtime::ColorPresentationStatus::UnsupportedEffectApproximation,"PVZ-COLOR-EFFECT-UNSUPPORTED",
                "Selected-mode ColorEffects retains source bytes, ranges and activation but has no evaluator; visualization uses first-slot Color when linked, otherwise unchanged base Color, and may aggregate compatible emitters.");
            const int32_t source=retain_unsupported_color_source(scene,patch,parser_program,geometries_by_id,universe_offset,next_program_id);
            const auto geometry=geometries_by_id.find(parser_program.geometry_instance_id);
            for (auto &beam:scene.beam_profiles) if (beam.fixture_id==fixture_id &&
                    (geometry==geometries_by_id.end() || color_channel_controls_beam(*geometry->second,beam))) {
                beam.approximated_color_source_programs.push_back(source);
                const auto palette=renderer_id_by_wheel.find(parser_program.wheel_id);
                if (palette!=renderer_id_by_wheel.end()) {
                    runtime::CompiledWheelTargetBinding binding;
                    binding.binding_id=stable_id(patch.fixture_uuid,"wheel:binding:"+std::to_string(parser_program.id)+":"+beam.geometry_path);
                    binding.fixture_id=fixture_id; binding.beam_render_target_id=beam.render_target_id;
                    binding.wheel_renderer_id=palette->second; binding.source_program_id=source;
                    binding.mode=runtime::CompiledWheelMode::OtherUnsupported; binding.snap=parser_program.snap;
                    for (const auto &set:parser_program.wheel_channel_sets) binding.channel_sets.push_back({set.declared_dmx_from,set.effective_dmx_to,set.wheel_slot_index,set.name,set.physical_from,set.physical_to});
                    scene.wheel_bindings.push_back(std::move(binding));
                }
            }
            if (!parser_program.wheel_reference.empty() && renderer_id_by_wheel.find(parser_program.wheel_id)==renderer_id_by_wheel.end())
                record_color_presentation(runtime::ColorPresentationStatus::MissingWheelResource,"PVZ-COLOR-WHEEL-RESOURCE-MISSING",
                    "Selected-mode ColorEffects explicitly references an unresolved or empty Wheel; affected outputs remain individual.");
            continue;
        }
        if (parser_program.wheel_id<=0) {
            const auto attribute=attributes_by_id.find(parser_program.attribute_id);
            if (!parser_program.wheel_reference.empty() || (attribute!=attributes_by_id.end() && color_attribute_requires_wheel(*attribute->second)))
                record_color_presentation(runtime::ColorPresentationStatus::MissingWheelResource,"PVZ-COLOR-WHEEL-RESOURCE-MISSING",
                    "Selected-mode wheel-owning function lacks a resolved Wheel resource; affected outputs remain individual.");
            continue;
        }
        const runtime::CompiledWheelMode wheel_mode = classify_wheel_mode(parser_program.attribute_name);

        auto attribute_it = attributes_by_id.find(parser_program.attribute_id);
        auto geometry_it = geometries_by_id.find(parser_program.geometry_instance_id);
        if (attribute_it == attributes_by_id.end() || geometry_it == geometries_by_id.end()) continue;
        const bool is_gobo_select = attribute_it->second->gobo_kind == GoboSemanticKind::Selection;
        runtime::CompiledSubPhysicalUnit amplitude,placement;
        if (attribute_it->second->gobo_kind!=GoboSemanticKind::None) {
            const auto &attr=*attribute_it->second;
            const auto main_name=attr.main_attribute.empty() ?
                "gobo"+std::to_string(attr.primary_index)+(attr.gobo_kind==GoboSemanticKind::PosShake?"pos":"") :
                dmx::lower_ascii(attr.main_attribute);
            const AttributeIdentity *main=&attr;
            for (const auto &candidate:fixture_type.attributes)
                if (dmx::lower_ascii(candidate.name)==main_name) main=&candidate;
            // Resolve defaults first. A local SubChannelSet overrides its linked unit.
            for (const auto *units:{&main->subphysical_units,&attr.subphysical_units,&parser_program.shutter_subsets})
                for (const auto &unit:*units) {
                    auto type=dmx::lower_ascii(unit.type);
                    const auto dot=type.rfind('.');
                    if (dot!=std::string::npos) {
                        if (type.substr(0,dot)!=main_name && type.substr(0,dot)!=lower_attribute) {
                            scene.diagnostics.push_back({"PVZ-GOBO-SUBUNIT-LINK","warning","Unrelated SubPhysicalUnit link.",unit.type});
                            continue;
                        }
                        type=type.substr(dot+1);
                    }
                    if (type!="placementoffset" && type!="amplitude") continue;
                    const auto u=dmx::lower_ascii(unit.physical_unit);
                    const bool amp=type=="amplitude";
                    if (!std::isfinite(unit.physical_from) || !std::isfinite(unit.physical_to) ||
                        (!u.empty() && u!="none" && (amp?u!="percent":u!="degree" && u!="angle"))) {
                        scene.diagnostics.push_back({"PVZ-GOBO-SUBUNIT-INVALID","warning","Invalid gobo unit or physical range.",unit.type});
                        // Retain malformed metadata for inspection. Never interpret degrees as Percent.
                        if (amp && !amplitude.present) amplitude={0,0,unit.physical_unit,true};
                        continue;
                    }
                    (amp?amplitude:placement)={unit.physical_from,unit.physical_to,unit.physical_unit,true};
                }
        }
        if (is_gobo_select) {
            if (parser_program.wheel_channel_sets.empty()) continue;
            runtime::CompiledDmxSourceProgram runtime_program;
            runtime_program.program_id = next_program_id++;
            runtime_program.sources = make_sources(patch, parser_program, universe_offset);
            if (runtime_program.sources.empty()) continue;
            runtime_program.dmx_from = parser_program.dmx_from;
            runtime_program.dmx_to = parser_program.dmx_to;
            runtime_program.attribute_name = parser_program.attribute_name;
            runtime_program.function_name = parser_program.function_name.empty() ? parser_program.attribute_name : parser_program.function_name;
            runtime_program.geometry_id = parser_program.geometry_instance_id;
            runtime_program.geometry_name = geometry_it->second->path;
            runtime_program.parser_program_id = parser_program.id;
            runtime_program.dmx_channel_id = parser_program.dmx_channel_id;
            runtime_program.activation = parser_program.mode_master;
            scene.source_programs.push_back(runtime_program);
            for (const runtime::CompiledBeamOpticalProfile &beam : scene.beam_profiles) {
                if (beam.fixture_id != fixture_id || !color_channel_controls_beam(*geometry_it->second, beam)) continue;
                runtime::CompiledGoboSelectionBinding binding;
                binding.fade=parser_program.wheel_fade;
                binding.acceleration=parser_program.wheel_acceleration;
                if (placement.present) binding.placement=placement.physical_from;
                binding.binding_id = stable_id(patch.fixture_uuid, "gobo:binding:" + std::to_string(parser_program.id) + ":" + beam.geometry_path);
                binding.fixture_id = fixture_id;
                binding.beam_render_target_id = beam.render_target_id;
                binding.wheel_id = gobo_id_by_wheel[parser_program.wheel_id];
                binding.wheel_instance_index = std::max(attribute_it->second->primary_index, 1);
                if (attribute_it->second->primary_index < 1) scene.diagnostics.push_back({"PVZ-GOBO-NONSTANDARD-WHEEL-INSTANCE-REPAIR", "warning", "A recognized gobo attribute had no positive one-based wheel index; compatibility handling maps it to wheel instance 1.", patch.fixture_uuid + " attribute=" + parser_program.attribute_name});
                binding.source_program_id = runtime_program.program_id;
                for (const ParsedWheelChannelSet &set : parser_program.wheel_channel_sets) binding.channel_sets.push_back({set.declared_dmx_from, set.effective_dmx_to, set.wheel_slot_index, set.name, set.physical_from, set.physical_to});
                if (binding.wheel_id > 0) scene.gobo_bindings.push_back(binding);
            }
            continue;
        }
        if (attribute_it->second->gobo_kind != GoboSemanticKind::None) {
            runtime::CompiledDmxSourceProgram runtime_program;
            runtime_program.program_id = next_program_id++;
            runtime_program.sources = make_sources(patch, parser_program, universe_offset);
            if (runtime_program.sources.empty()) continue;
            runtime_program.dmx_from = parser_program.dmx_from;
            runtime_program.dmx_to = parser_program.dmx_to;
            runtime_program.physical_from = parser_program.physical_from;
            runtime_program.physical_to = parser_program.physical_to;
            runtime_program.attribute_name = parser_program.attribute_name;
            runtime_program.function_name = parser_program.function_name;
            runtime_program.geometry_id = parser_program.geometry_instance_id;
            runtime_program.geometry_name = geometry_it->second->path;
            runtime_program.parser_program_id = parser_program.id;
            runtime_program.dmx_channel_id = parser_program.dmx_channel_id;
            runtime_program.activation = parser_program.mode_master;
            scene.source_programs.push_back(runtime_program);
            for (const runtime::CompiledBeamOpticalProfile &beam : scene.beam_profiles) {
                if (beam.fixture_id != fixture_id || !color_channel_controls_beam(*geometry_it->second, beam)) continue;
                runtime::CompiledGoboMotionBinding binding;
                binding.binding_id = stable_id(patch.fixture_uuid, "gobo:motion:" + std::to_string(parser_program.id) + ":" + beam.geometry_path);
                binding.fixture_id = fixture_id;
                binding.beam_render_target_id = beam.render_target_id;
                binding.wheel_id = gobo_id_by_wheel[parser_program.wheel_id];
                binding.wheel_instance_index = std::max(attribute_it->second->primary_index, 1);
                if (attribute_it->second->primary_index < 1) scene.diagnostics.push_back({"PVZ-GOBO-NONSTANDARD-WHEEL-INSTANCE-REPAIR", "warning", "A recognized gobo attribute had no positive one-based wheel index; compatibility handling maps it to wheel instance 1.", patch.fixture_uuid + " attribute=" + parser_program.attribute_name});
                binding.source_program_id = runtime_program.program_id;
                binding.semantic_kind = attribute_it->second->gobo_kind;
                binding.controlled_scope = attribute_it->second->gobo_scope;
                binding.physical_from = parser_program.physical_from;
                binding.physical_to = parser_program.physical_to;
                binding.physical_unit = attribute_it->second->physical_unit;
                binding.mode_master = parser_program.mode_master;
                binding.scalar_evaluable = parse_gobo_semantic(parser_program.attribute_name).scalar_evaluable;
                binding.rendered=binding.scalar_evaluable;
                binding.fade=parser_program.wheel_fade;
                binding.acceleration=parser_program.wheel_acceleration;
                binding.amplitude=amplitude;
                binding.placement_offset=placement;
                if (!binding.scalar_evaluable)
                    scene.diagnostics.push_back({"PVZ-GOBO-EFFECT-UNSUPPORTED","warning","No standard optical mapping for this effect.",parser_program.attribute_name});
                for (const ParsedWheelChannelSet &set : parser_program.wheel_channel_sets) binding.channel_sets.push_back({set.declared_dmx_from, set.effective_dmx_to, set.wheel_slot_index, set.name, set.physical_from, set.physical_to});
                if (binding.wheel_id > 0) scene.gobo_motion_bindings.push_back(binding);
            }
            continue;
        }
        if (wheel_mode == runtime::CompiledWheelMode::Select && parser_program.wheel_channel_sets.empty()) continue;
        if (attribute_it->second->canonical_family != "Color" && dmx::lower_ascii(parser_program.attribute_name).find("color") == std::string::npos) continue;
        if (!renderer_id_by_wheel.count(parser_program.wheel_id)) {
            record_color_presentation(runtime::ColorPresentationStatus::MissingWheelResource,"PVZ-COLOR-WHEEL-RESOURCE-MISSING",
                "Selected-mode Color wheel has no compiled palette; affected outputs remain individual.");
            continue;
        }
        if (wheel_mode>=runtime::CompiledWheelMode::AudioUnsupported)
            scene.diagnostics.push_back({"PVZ-WHEEL-TEMPORAL-UNSUPPORTED","warning","Unsupported wheel effect uses first slot.",patch.fixture_uuid+" attribute="+parser_program.attribute_name});
        else if (parser_program.wheel_fade>0 && parser_program.mode_master.target_kind!=ModeMasterTargetKind::ChannelFunction)
            scene.diagnostics.push_back({"PVZ-WHEEL-PATH-ESTIMATE","info","No unambiguous end stops. Using shortest circular travel.",patch.fixture_uuid});
        if (wheel_mode<=runtime::CompiledWheelMode::Random && (wheel_mode!=runtime::CompiledWheelMode::Select ||
            parser_program.wheel_fade>0 || std::any_of(parser_program.wheel_channel_sets.begin(),parser_program.wheel_channel_sets.end(),
                [](const auto &s){return (s.physical_from!=0 || s.physical_to!=0) && std::abs(s.physical_from)<=0.5 && std::abs(s.physical_to)<=0.5;})))
            scene.diagnostics.push_back({"PVZ-WHEEL-SPATIAL-LIMITS","info","Two analytic split layers on vector shafts and custom footprints. Lenses, native spots and additional layers use aggregate transmission.",patch.fixture_uuid});
        for (const auto &set:parser_program.wheel_channel_sets)
            if (wheel_mode==runtime::CompiledWheelMode::Select && (std::abs(set.physical_from)>0.5 || std::abs(set.physical_to)>0.5)) {
                scene.diagnostics.push_back({"PVZ-WHEEL-RELATIVE-RANGE","warning","Outside relative half-slot range. Retaining seated selection.",parser_program.attribute_name});
                break;
            }
        runtime::CompiledDmxSourceProgram runtime_program;
        runtime_program.program_id = next_program_id++;
        runtime_program.semantic = runtime::CompiledSemantic::Unknown;
        runtime_program.sources = make_sources(patch, parser_program, universe_offset);
        if (runtime_program.sources.empty()) continue;
        runtime_program.dmx_from = parser_program.dmx_from;
        runtime_program.dmx_to = parser_program.dmx_to;
        runtime_program.physical_from = parser_program.physical_from;
        runtime_program.physical_to = parser_program.physical_to;
        runtime_program.attribute_name = parser_program.attribute_name;
        runtime_program.function_name = parser_program.function_name.empty() ? parser_program.attribute_name : parser_program.function_name;
        runtime_program.geometry_id = parser_program.geometry_instance_id;
        runtime_program.geometry_name = geometry_it->second->path;
        runtime_program.parser_program_id = parser_program.id;
        runtime_program.dmx_channel_id = parser_program.dmx_channel_id;
        runtime_program.activation = parser_program.mode_master;
        scene.source_programs.push_back(runtime_program);
        for (const runtime::CompiledBeamOpticalProfile &beam : scene.beam_profiles) {
            if (beam.fixture_id != fixture_id || !color_channel_controls_beam(*geometry_it->second, beam)) continue;
            runtime::CompiledWheelTargetBinding binding;
            binding.binding_id = stable_id(patch.fixture_uuid, "wheel:binding:" + std::to_string(parser_program.id) + ":" + beam.geometry_path);
            binding.fixture_id = fixture_id;
            binding.beam_render_target_id = beam.render_target_id;
            binding.wheel_renderer_id = renderer_id_by_wheel[parser_program.wheel_id];
            binding.source_program_id = runtime_program.program_id;
            binding.mode = wheel_mode;
            // A fixed physical Boolean on the linked shortcut master is an
            // explicit policy. Free-form names or DMX percentages never select it.
            if (parser_program.mode_master.target_kind==ModeMasterTargetKind::ChannelFunction) {
                for (const auto &master:fixture_type.channel_programs) {
                    if (master.id!=parser_program.mode_master.master_program_id ||
                        master.attribute_name!="ColorWheelShortcutMode" || master.physical_from!=master.physical_to) continue;
                    if (master.physical_from==0 || master.physical_from==1) binding.shortcut=master.physical_from==1;
                }
            }
            binding.fade=parser_program.wheel_fade;
            binding.acceleration=parser_program.wheel_acceleration;
            // The main numbered Attribute supplies placement when the active
            // operation has no override. A local SubChannelSet wins last.
            const auto main_name="color"+std::to_string(parser_program.wheel_family_number);
            const AttributeIdentity *main=attribute_it->second;
            for (const auto &candidate:fixture_type.attributes)
                if (dmx::lower_ascii(candidate.name)==main_name) main=&candidate;
            for (const auto *units:{&main->subphysical_units,&attribute_it->second->subphysical_units,&parser_program.shutter_subsets})
                for (const auto &unit:*units) {
                    const auto type=dmx::lower_ascii(unit.type);
                    if (type!="placementoffset" && type!=lower_attribute+".placementoffset" && type!=main_name+".placementoffset") continue;
                    if (std::isfinite(unit.physical_from) && unit.physical_from==unit.physical_to &&
                        (unit.physical_unit.empty() || dmx::lower_ascii(unit.physical_unit)=="degree"))
                        binding.placement_offset_degrees=float(unit.physical_from);
                    else scene.diagnostics.push_back({"PVZ-WHEEL-PLACEMENT-UNSUPPORTED","warning","Variable or invalid wheel placement.",parser_program.attribute_name});
                }
            binding.snap = parser_program.snap;
            for (const ParsedWheelChannelSet &set : parser_program.wheel_channel_sets) binding.channel_sets.push_back({set.declared_dmx_from, set.effective_dmx_to, set.wheel_slot_index, set.name, set.physical_from, set.physical_to});
            if (binding.wheel_renderer_id > 0) scene.wheel_bindings.push_back(binding);
        }
    }
    scene.wheel_palette_count = static_cast<int32_t>(scene.wheel_palettes.size());
    scene.wheel_binding_count = static_cast<int32_t>(scene.wheel_bindings.size());
}

// Finds a parser-owned ChannelFunction program by its stable fixture-local ID.
const ChannelProgram *find_channel_program(const CompiledGdtfFixtureType &fixture_type, int32_t parser_program_id) {
    for (const ChannelProgram &program : fixture_type.channel_programs) if (program.id == parser_program_id) return &program;
    return nullptr;
}

// Adds compact source-only programs required solely as ModeMaster activation masters.
void append_activation_master_sources(runtime::CompiledRuntimeScene &scene,
                                      const SceneModel::FixturePatch &patch,
                                      const CompiledGdtfFixtureType &fixture_type,
                                      peraviz::dmx::InputMapping universe_offset,
                                      size_t source_program_start,
                                      int32_t &next_program_id) {
    std::unordered_set<int32_t> compiled_parser_ids;
    for (size_t index = source_program_start; index < scene.source_programs.size(); ++index) {
        if (scene.source_programs[index].parser_program_id > 0) compiled_parser_ids.insert(scene.source_programs[index].parser_program_id);
    }
    bool added = true;
    while (added) {
        added = false;
        const size_t source_program_end = scene.source_programs.size();
        for (size_t index = source_program_start; index < source_program_end; ++index) {
            const ModeMasterCondition &activation = scene.source_programs[index].activation;
            if (activation.target_kind == ModeMasterTargetKind::None || activation.target_kind == ModeMasterTargetKind::Invalid || activation.master_program_id <= 0 || compiled_parser_ids.count(activation.master_program_id) != 0) continue;
            const ChannelProgram *master = find_channel_program(fixture_type, activation.master_program_id);
            if (!master) continue;
            runtime::CompiledDmxSourceProgram source;
            source.program_id = next_program_id++;
            source.sources = make_sources(patch, *master, universe_offset);
            if (source.sources.empty()) continue;
            source.dmx_from = master->dmx_from;
            source.dmx_to = master->dmx_to;
            source.physical_from = master->physical_from;
            source.physical_to = master->physical_to;
            source.attribute_name = master->attribute_name;
            source.function_name = master->function_name;
            source.geometry_id = master->geometry_instance_id;
            source.parser_program_id = master->id;
            source.dmx_channel_id = master->dmx_channel_id;
            source.activation = master->mode_master;
            scene.source_programs.push_back(source);
            compiled_parser_ids.insert(master->id);
            added = true;
        }
    }
}

// Remaps every fixture-local ModeMaster reference after all rendered and source-only programs exist.
void finalize_fixture_activations(runtime::CompiledRuntimeScene &scene,
                                  const SceneModel::FixturePatch &patch,
                                  size_t source_program_start,
                                  size_t motion_binding_start) {
    std::unordered_map<int32_t, int32_t> runtime_program_by_parser_id;
    for (size_t index = source_program_start; index < scene.source_programs.size(); ++index) {
        const runtime::CompiledDmxSourceProgram &program = scene.source_programs[index];
        if (program.parser_program_id > 0) runtime_program_by_parser_id.emplace(program.parser_program_id, program.program_id);
    }
    for (size_t index = source_program_start; index < scene.source_programs.size(); ++index) {
        runtime::CompiledDmxSourceProgram &program = scene.source_programs[index];
        if (program.activation.target_kind == ModeMasterTargetKind::None || program.activation.target_kind == ModeMasterTargetKind::Invalid) continue;
        const int32_t parser_master_id = program.activation.master_program_id;
        const auto master = runtime_program_by_parser_id.find(parser_master_id);
        if (master == runtime_program_by_parser_id.end()) {
            program.activation.valid = false;
            scene.diagnostics.push_back({"PVZ-GDTF-MODEMASTER-RUNTIME-MAPPING-MISSING", "error", "Resolved ModeMaster target has no runtime source program.", patch.fixture_uuid + " function=" + program.function_name + " parser_master=" + std::to_string(parser_master_id)});
            continue;
        }
        program.activation.master_program_id = master->second;
    }
    for (size_t binding_index = motion_binding_start; binding_index < scene.gobo_motion_bindings.size(); ++binding_index) {
        runtime::CompiledGoboMotionBinding &binding = scene.gobo_motion_bindings[binding_index];
        for (size_t index = source_program_start; index < scene.source_programs.size(); ++index) {
            if (scene.source_programs[index].program_id == binding.source_program_id) binding.mode_master = scene.source_programs[index].activation;
        }
    }
}

} // namespace

// Compiles scene fixture patches and parser-owned GDTF ChannelFunctions into visual runtime programs.
runtime::CompiledRuntimeScene compile_runtime_scene(const std::vector<SceneModel::FixturePatch> &patches,
        const std::vector<SceneNode> &nodes, peraviz::dmx::InputMapping universe_offset, const RuntimeRoutingOptions &routing,
        FixtureTypeCache *cache) {
    runtime::CompiledRuntimeScene out;
    out.mvr_fixture_patches = static_cast<int32_t>(patches.size());
    int32_t next_program_id = 1;
    std::unordered_set<int32_t> generated_ids;
    FixtureTypeCache local_cache;
    auto &fixture_type_cache=cache?*cache:local_cache;
    std::unordered_map<std::string, std::vector<const SceneNode *>> beams_by_fixture;
    for (const auto &node : nodes) if (node.is_beam) {
        const auto separator = node.gdtf_geometry_key.find('/');
        if (separator != std::string::npos) beams_by_fixture[node.gdtf_geometry_key.substr(0, separator)].push_back(&node);
    }
    // Implicit continuations belong to arrays with independent emitter controls.
    // Mechanical axes do not turn a standard single-emitter fixture into an array.
    const auto eligible=[&](const SceneModel::FixturePatch &patch, const CompiledGdtfFixtureType &type,
                            bool explicitly_requested) {
        const auto beams = beams_by_fixture.find(patch.fixture_uuid);
        if (!explicitly_requested && (beams == beams_by_fixture.end() || beams->second.size() < 2)) return false;
        int32_t first_emitter_geometry = 0;
        bool multiple_emitter_geometries = false;
        for (const auto &program:type.channel_programs) {
            const auto *attribute=find_attribute(type,program.attribute_id);
            if (!attribute || !program.wheel_reference.empty()) return false;
            const auto semantic=semantic_for_attribute(*attribute);
            if (semantic == runtime::CompiledSemantic::Unknown) return false;
            if (semantic == runtime::CompiledSemantic::Dimmer || is_supported_color_semantic(semantic)) {
                if (first_emitter_geometry == 0) first_emitter_geometry = program.geometry_instance_id;
                else if (first_emitter_geometry != program.geometry_instance_id) multiple_emitter_geometries = true;
            }
        }
        return !type.channel_programs.empty() && (explicitly_requested || multiple_emitter_geometries);
    };
    const auto plan=plan_auto_span(patches,universe_offset,routing,fixture_type_cache,eligible);
    out.diagnostics=plan.diagnostics;
    out.routing_replay_sources=plan.replay_sources;
    for (const auto &uuid:plan.replay_fixture_uuids)
        out.routing_replay_owners.push_back(stable_id(uuid,"fixture"));
    std::unordered_set<int32_t> unavailable;
    std::unordered_set<std::string> counted_types;
    using PhysicalResources = PhysicalResourceTemplates;
    std::unordered_map<std::string, PhysicalResources> physical_resources;
    for (const SceneModel::FixturePatch &patch : patches) {
        if (!patch.dmx_import_error.empty()) {
            out.diagnostics.push_back({"PVZ-MVR-DMX-PATCH-UNSUPPORTED","error",patch.dmx_import_error,patch.fixture_uuid});
            continue;
        }
        if (patch.fixture_uuid.empty() || (patch.addresses.empty() && (patch.mvr_universe <= 0 || patch.mvr_address <= 0 || patch.mvr_address > 512)) || patch.dmx_mode.empty() || patch.gdtf_path.empty()) {
            out.diagnostics.push_back({"PVZ-GDTF-FIXTURE-SKIPPED", "warning", "Fixture patch is missing UUID, mode, GDTF path, universe, or address.", patch.fixture_uuid});
            continue;
        }
        const int base_universe=patch.mvr_universe>0 ? patch.mvr_universe : patch.addresses.front().universe;
        const int32_t fixture_id = stable_id(patch.fixture_uuid, "fixture");
        check_generated_id(generated_ids, out, fixture_id, patch.fixture_uuid);
        const auto &fixture_type=cached_fixture_type(patch,fixture_type_cache);
        const std::string cache_key = fixture_type_cache_key(patch, fixture_type);
        if (counted_types.insert(cache_key).second) add_fixture_type_counters(out,fixture_type);
        for (const RuntimeDiagnostic &diagnostic : fixture_type.diagnostics) {
            out.diagnostics.push_back({diagnostic.code, diagnostic.severity, diagnostic.message, patch.fixture_uuid + " mode=" + patch.dmx_mode + " " + diagnostic.subject});
        }
        if (!fixture_type.dmx_patch_supported || fixture_type.selected_modes_found != 1) continue;
        const auto &decision=plan.fixtures.at(patch.fixture_uuid);
        const bool auto_span=decision.span;
        auto address_issue=decision.error;
        if (address_issue.empty()) {
            if (decision.strict_partial) {
                // Validate authored patches without requiring inferred universes to exist.
                address_issue=validate_resolved_addresses(patch,fixture_type,universe_offset,false,true);
            } else address_issue=validate_resolved_addresses(patch,fixture_type,universe_offset,auto_span);
        }
        if (!address_issue.empty()) {
            out.diagnostics.push_back({"PVZ-GDTF-DMX-PATCH-UNSUPPORTED","error",address_issue,patch.fixture_uuid});
            continue;
        }
        const int wire_universe = dmx::map_input(base_universe, universe_offset).value();
        auto resources_it = physical_resources.find(cache_key);
        if (resources_it == physical_resources.end()) {
            if (has_placeholder_filter_bank(fixture_type)) {
                out.diagnostics.push_back({"PVZ-GDTF-FILTER-BANK-ZERO", "warning",
                    "Every visible filter reports only zero transmission at full insertion without a spectrum. Linked channels use normalized ColorCIE Y.",
                    patch.gdtf_path});
            }
            auto resources=compile_physical_resource_templates(fixture_type);
            resources_it = physical_resources.emplace(cache_key, std::move(resources)).first;
        }
        for (auto resource : resources_it->second.first) {
            resource.resource_id = stable_id(patch.fixture_uuid, "emitter:" + std::to_string(resource.resource_id));
            out.emitter_resources.push_back(std::move(resource));
        }
        for (auto resource : resources_it->second.second) {
            resource.resource_id = stable_id(patch.fixture_uuid, "filter:" + std::to_string(resource.resource_id));
            out.filter_resources.push_back(std::move(resource));
        }
        out.fixtures.push_back({fixture_id, patch.fixture_uuid, patch.gdtf_path, patch.dmx_mode, wire_universe, patch.mvr_address>0 ? patch.mvr_address : patch.addresses.front().address, 10000.0, 25.0, 1.0, 20.0});
        out.fixtures.back().invert_pan=patch.invert_pan.value;out.fixtures.back().invert_tilt=patch.invert_tilt.value;
        const size_t source_program_start = out.source_programs.size();
        const size_t motion_binding_start = out.gobo_motion_bindings.size();
        append_beam_profiles(out, beams_by_fixture[patch.fixture_uuid], patch, fixture_id, resources_it->second.first);
        std::unordered_map<int32_t, std::vector<const ChannelProgram *>> programs_by_component;
        for (const ChannelProgram &program : fixture_type.channel_programs) programs_by_component[program.component_id].push_back(&program);
        const size_t property_start = out.properties.size();
        const size_t color_start = out.color_targets.size();
        const size_t wheel_start = out.wheel_bindings.size();
        const size_t gobo_start = out.gobo_bindings.size();
        const size_t iris_start = out.iris_bindings.size();
        const size_t shutter_start = out.shutter_bindings.size();
        for (const ComponentBinding &component : fixture_type.components) append_property(out, patch, fixture_type, component, programs_by_component[component.component_id], universe_offset, fixture_id, next_program_id);
        append_color_targets(out, patch, fixture_type, universe_offset, fixture_id, next_program_id);
        append_wheel_targets(out, patch, fixture_type, universe_offset, fixture_id, next_program_id);
        append_shutter_targets(out,patch,fixture_type,fixture_id,next_program_id,[&](const ChannelProgram &p){return make_sources(patch,p,universe_offset);});
        append_activation_master_sources(out, patch, fixture_type, universe_offset, source_program_start, next_program_id);
        finalize_fixture_activations(out, patch, source_program_start, motion_binding_start);
        size_t omitted_details=0, omitted_sources=0;
        if (decision.strict_partial) for (size_t i=source_program_start;i<out.source_programs.size();++i) {
            const auto *original=find_channel_program(fixture_type,out.source_programs[i].parser_program_id);
            if (!original) continue;
            const auto entry=source_patch(patch,original->dmx_break);
            for (int offset:original->dmx_offsets_1_based) if (int64_t(entry.address)+offset-2>=512) {
                unavailable.insert(out.source_programs[i].program_id);
                ++omitted_sources;
                if (omitted_details++<8 && out.diagnostics.size()<256) out.diagnostics.push_back({"PVZ-DMX-STRICT-CONTROL-OMITTED","warning",
                    "Omitted complete "+original->attribute_name+" control at "+out.source_programs[i].geometry_name+
                    "; unavailable authored break "+std::to_string(original->dmx_break)+" slot "+std::to_string(int64_t(entry.address)+offset-1)+
                    " from MVR "+std::to_string(entry.universe)+"."+std::to_string(entry.address)+"; required Color groups and activation dependents are omitted atomically.",patch.fixture_uuid});
                break;
            }
        }
        if (decision.strict_partial) out.clipped_fixtures.insert(patch.fixture_uuid);
        if (omitted_sources && out.diagnostics.size()<257) out.diagnostics.push_back({"PVZ-DMX-STRICT-OMITTED-SUMMARY","warning",
            "Strict fallback omitted unavailable source controls: "+std::to_string(omitted_sources)+"; retained independently complete controls only.",patch.fixture_uuid});
        if (out.properties.size() == property_start && out.color_targets.size() == color_start &&
            out.wheel_bindings.size() == wheel_start && out.gobo_bindings.size() == gobo_start &&
            out.gobo_motion_bindings.size() == motion_binding_start && out.iris_bindings.size() == iris_start && out.shutter_bindings.size() == shutter_start) {
            out.diagnostics.push_back({"PVZ-GDTF-NO-SUPPORTED-PROPERTIES", "error",
                "Fixture has no supported native runtime controls bound to physical targets in the selected mode.",
                patch.fixture_uuid + " mode=" + patch.dmx_mode + " universe=" + std::to_string(wire_universe) +
                " address=" + std::to_string(patch.mvr_address)});
        }
    }
    runtime::classify_additive_intensity(out);
    retain_strict_controls(out,unavailable);
    std::unordered_set<int32_t> additive_beams;
    for (const auto &target : out.color_targets)
        if (target.additive_source) additive_beams.insert(target.beam_render_target_id);
    for (auto &beam : out.beam_profiles) beam.additive_source = additive_beams.count(beam.render_target_id) != 0;
    out.strict_overflow_retained=!unavailable.empty();
    for (const auto &property : out.properties) {
        check_generated_id(generated_ids, out, property.property_id, std::to_string(property.fixture_id));
        check_generated_id(generated_ids, out, property.component_id, std::to_string(property.fixture_id));
        if (property.render_target_id != property.component_id && property.render_target_id != property.property_id) check_generated_id(generated_ids, out, property.render_target_id, std::to_string(property.fixture_id));
    }
    for (const auto &target : out.color_targets) {
        check_generated_id(generated_ids, out, target.color_target_id, std::to_string(target.fixture_id));
    }
    return out;
}

// Route normal import through the same immutable inputs used by mode editing.
runtime::CompiledRuntimeScene compile_runtime_scene(const SceneModel &scene, peraviz::dmx::InputMapping universe_offset,
        const RuntimeRoutingOptions &routing, FixtureTypeCache *cache) {
    return compile_runtime_scene(scene.fixture_patches, scene.nodes, universe_offset, routing, cache);
}

} // namespace peraviz::gdtf_runtime
