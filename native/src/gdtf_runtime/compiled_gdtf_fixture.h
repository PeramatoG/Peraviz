#pragma once
#include <map>

#include <cstdint>
#include <string>
#include <vector>
#include "gdtf_runtime/gobo_motion_contract.h"
#include "gdtf_runtime/mode_master.h"
#include "runtime_storage.h"

namespace peraviz::gdtf_runtime {

struct SubPhysicalUnitRecord {
    std::string type;
    std::string physical_unit;
    double physical_from = 0.0;
    double physical_to = 0.0;
};

struct AttributeIdentity {
    int32_t id = 0;
    std::string name;
    std::string canonical_family;
    int32_t primary_index = 0;
    std::vector<int32_t> wildcard_indexes;
    int32_t secondary_index = 0;
    bool known_official = false;
    bool custom = false;
    GoboSemanticKind gobo_kind = GoboSemanticKind::None;
    GoboControlledScope gobo_scope = GoboControlledScope::None;
    std::string normalized_name;
    std::string main_attribute;
    std::string physical_unit;
    std::vector<SubPhysicalUnitRecord> subphysical_units;
};

struct GeometryInstance {
    int32_t id = 0;
    int32_t parent_id = 0;
    std::string name;
    std::string path;
    std::string type;
};

struct ComponentBinding {
    int32_t component_id = 0;
    int32_t geometry_instance_id = 0;
    int32_t attribute_id = 0;
    int32_t wheel_id = 0;
    int32_t render_target_id = 0;
};

struct PhysicalColorCIE {
    double x = 0.0;
    double y = 0.0;
    double Y = 0.0;
    bool valid = false;
};

struct PhysicalSpectralPoint {
    double wavelength_nm = 0.0;
    double energy = 0.0;
};

enum class ParsedNumericState : uint8_t {
    Absent = 0,
    Valid = 1,
    Invalid = 2,
};

struct PhysicalColorMeasurement {
    double physical_percent = 0.0;
    ParsedNumericState physical_state = ParsedNumericState::Absent;
    double luminous_intensity = 1.0;
    double transmission = 1.0;
    ParsedNumericState transmission_state = ParsedNumericState::Absent;
    std::string interpolation_to = "Linear";
    std::vector<PhysicalSpectralPoint> spectral_points;
};

struct PhysicalEmitterResource {
    int32_t id = 0;
    std::string name;
    PhysicalColorCIE color;
    double dominant_wavelength_nm = 0.0;
    bool has_dominant_wavelength = false;
    std::vector<PhysicalColorMeasurement> measurements;
};

struct PhysicalFilterResource {
    int32_t id = 0;
    std::string name;
    PhysicalColorCIE color;
    std::vector<PhysicalColorMeasurement> measurements;
};

struct ParsedWheelSlot {
    int32_t slot_index = 0;
    std::string name;
    PhysicalColorCIE color;
    int32_t filter_resource_id = 0;
    std::string media_file_name;
    std::string extracted_media_path;
    std::string provenance;
    bool has_unproven_presentation = false; // Retain unsupported Slot payload for presentation safety.
};

struct ParsedWheel {
    int32_t id = 0;
    std::string name;
    std::vector<ParsedWheelSlot> slots;
};

struct ParsedWheelChannelSet {
    uint32_t declared_dmx_from = 0;
    uint32_t effective_dmx_to = 255;
    int32_t wheel_slot_index = 0;
    std::string name;
    double physical_from = 0.0;
    double physical_to = 1.0;
};

struct ChannelProgram {
    int32_t id = 0;
    std::vector<int32_t> dmx_offsets_1_based;
    int32_t bit_depth = 8;
    int32_t attribute_id = 0;
    int32_t geometry_instance_id = 0;
    int32_t component_id = 0;
    uint32_t dmx_from = 0;
    uint32_t dmx_to = 255;
    double physical_from = 0.0;
    double physical_to = 1.0;
    std::string attribute_name;
    std::string function_name;
    int32_t emitter_resource_id = 0;
    int32_t filter_resource_id = 0;
    std::string color_space_name;
    int32_t wheel_id = 0;
    int32_t wheel_family_number = 0;
    bool snap = false;
    double wheel_fade = 0, wheel_acceleration = 0;
    std::string dmx_channel_name;
    int32_t dmx_channel_id = 0;
    std::string logical_channel_name;
    std::string node_path;
    ModeMasterCondition mode_master;
    std::string mode_from_source;
    std::string mode_to_source;
    std::vector<ParsedWheelChannelSet> wheel_channel_sets;
    std::string wheel_reference; // Original ChannelFunction link, including unresolved references.
    bool shutter_physical_valid=true, shutter_subsets_invalid=false;
    std::vector<SubPhysicalUnitRecord> shutter_subsets; // Constant or variable locally linked parameter overrides.
    bool shutter_sets_valid=true;
    bool shutter_mapping_supported=true; // Profiles and Relation followers require a shared native evaluator.
    std::vector<ParsedWheelChannelSet> shutter_channel_sets; // Setup-only explicit labeled Shutter ranges.
    int32_t dmx_break = 1; // Effective one-based GDTF break; zero is unresolved Overwrite.
};

struct ParsedDmxChannel {
    int32_t id = 0;
    std::string node_name;
    std::vector<int32_t> dmx_offsets_1_based;
    int32_t bit_depth = 8;
    int32_t source_program_id = 0;
};

struct RuntimeDiagnostic {
    std::string code;
    std::string severity;
    std::string message;
    std::string subject;
};

struct CompiledGdtfFixtureType {
    bool dmx_patch_supported = true;
    bool legacy_mode_alias = false;
    std::string fixture_type_name;
    std::string dmx_mode_name;
    int32_t semantic_contract_version = 2;
    int32_t gdtf_files_opened = 0;
    int32_t selected_modes_found = 0;
    int32_t dmxchannels_containers_found = 0;
    int32_t dmxchannel_records_found = 0;
    int32_t logical_channels_found = 0;
    int32_t channel_functions_found = 0;
    int32_t dimmer_program_count = 0;
    int32_t pan_program_count = 0;
    int32_t tilt_program_count = 0;
    int32_t zoom_program_count = 0;
    int32_t color_program_count = 0;
    std::vector<AttributeIdentity> attributes;
    std::vector<PhysicalEmitterResource> emitters;
    std::vector<PhysicalFilterResource> filters;
    std::vector<ParsedWheel> wheels;
    std::vector<GeometryInstance> geometries;
    std::vector<ComponentBinding> components;
    std::vector<ChannelProgram> channel_programs;
    std::vector<ParsedDmxChannel> dmx_channels;
    std::vector<RuntimeDiagnostic> diagnostics;
    runtime_storage::RuntimeDirectoryLease asset_cache_lease;
};

// Catalog metadata is independent of the MVR instance patch and presentation availability.
struct GdtfModeInfo {
    std::string name, description, geometry, diagnostic;
    std::map<int, int> break_footprints; // One-based GDTF break -> highest resolved byte offset.
    bool footprint_known = false;
    bool semantic_supported = false;
};
struct GdtfModeCatalog {
    std::string fixture_name, diagnostic;
    std::vector<GdtfModeInfo> modes;
};
GdtfModeCatalog read_gdtf_mode_catalog(const std::string &gdtf_path);

AttributeIdentity normalize_attribute_identity(int32_t id, const std::string &attribute_name);
CompiledGdtfFixtureType compile_gdtf_fixture_type(const std::string &gdtf_path,
                                                  const std::string &dmx_mode_name);
CompiledGdtfFixtureType make_two_gobo_wheel_regression_fixture();

} // namespace peraviz::gdtf_runtime
