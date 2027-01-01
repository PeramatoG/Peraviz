#pragma once

#include <array>
#include <cstdint>
#include <set>
#include <string>
#include <vector>
#include "gdtf_runtime/gobo_motion_contract.h"
#include "gdtf_runtime/mode_master.h"
#include "gdtf_runtime/shutter_contract.h"
#include <array>

namespace peraviz::runtime {

constexpr int32_t kCompiledRuntimeSceneContractVersion = 16;

enum VisualChangeMask : uint32_t {
    VisualChangeNone = 0,
    VisualChangeTransform = 1U << 0,
    VisualChangeDimmer = 1U << 1,
    VisualChangeColor = 1U << 2,
    VisualChangeZoom = 1U << 3,
    VisualChangeGobo = 1U << 4,
    VisualChangeGoboRotation = 1U << 5,
    VisualChangePrism = 1U << 6,
    VisualChangeStrobe = 1U << 7,
    VisualChangeMaterial = 1U << 8,
    VisualChangeBeamTopology = 1U << 9,
    VisualChangeIris = 1U << 10,
};

enum class CompiledSemantic : int32_t {
    Unknown = 0,
    Pan,
    Tilt,
    Dimmer,
    Zoom,
    CieX,
    CieY,
    CieBrightness,
    Cto,
    Ctb,
    Ctc,
    Tint,
    ColorAddRed,
    ColorAddGreen,
    ColorAddBlue,
    ColorAddWhite,
    ColorAddAmber,
    ColorAddLime,
    ColorSubCyan,
    ColorSubMagenta,
    ColorSubYellow,
    ColorAddLinked,
};
struct CompiledDmxByteSource {
    int32_t universe_id = -1;
    int32_t address = -1;
    int32_t byte_order = 0;
};

struct CompiledColorCIE {
    double x = 0.0;
    double y = 0.0;
    double Y = 0.0;
    bool valid = false;
};

struct CompiledSpectralPoint {
    double wavelength_nm = 0.0;
    double energy = 0.0;
};

struct CompiledColorMeasurement {
    double physical_percent = 0.0;
    double luminous_intensity = 1.0;
    double transmission = 1.0;
    std::string interpolation_to = "Linear";
    std::vector<CompiledSpectralPoint> spectral_points;
    double xyz_x = 0.0;
    double xyz_y = 0.0;
    double xyz_z = 0.0;
    bool has_spectrum_xyz = false;
};

struct CompiledEmitterResource {
    int32_t resource_id = 0;
    std::string name;
    CompiledColorCIE color;
    double dominant_wavelength_nm = 0.0;
    bool has_dominant_wavelength = false;
    std::vector<CompiledColorMeasurement> measurements;
    double fallback_linear_r = 0.0;
    double fallback_linear_g = 0.0;
    double fallback_linear_b = 0.0;
    bool valid = false;
};

struct CompiledFilterResource {
    int32_t resource_id = 0;
    std::string name;
    CompiledColorCIE color;
    std::vector<CompiledColorMeasurement> measurements;
    double fallback_linear_r = 1.0;
    double fallback_linear_g = 1.0;
    double fallback_linear_b = 1.0;
    double fallback_transmission = 1.0;
    bool valid = false;
};

enum class CompiledWheelMode : int32_t {
    Select = 0,
    Index = 1,
    Spin = 2,
    Random = 3,
    AudioUnsupported = 4,
    OtherUnsupported = 5,
};

struct CompiledWheelPaletteSlot {
    int32_t slot_index = 0;
    float srgb_red = 1.0f;
    float srgb_green = 1.0f;
    float srgb_blue = 1.0f;
    float linear_red = 1.0f;
    float linear_green = 1.0f;
    float linear_blue = 1.0f;
    float gain = 1.0f;
    bool identity = true;
    std::string media_file_name;
    std::string provenance;
    std::string name;
    int32_t filter_resource_id = 0;
    // Setup-only Peraviz proof; omitted from runtime wire data and false after decoding.
    bool uniform_color_presentation = false;
};

struct CompiledWheelPalette {
    int32_t wheel_renderer_id = 0;
    int32_t fixture_id = 0;
    std::string name;
    float placement_offset_degrees = 270.0f;
    std::vector<CompiledWheelPaletteSlot> slots;
};

struct CompiledWheelChannelSet {
    uint32_t dmx_from = 0;
    uint32_t dmx_to = 255;
    int32_t wheel_slot_index = 0;
    std::string name;
    double physical_from = 0.0;
    double physical_to = 0.0;
};

struct CompiledWheelTargetBinding {
    int32_t binding_id = 0;
    int32_t fixture_id = 0;
    int32_t beam_render_target_id = 0;
    int32_t wheel_renderer_id = 0;
    int32_t source_program_id = 0;
    CompiledWheelMode mode = CompiledWheelMode::Select;
    bool snap = false;
    float placement_offset_degrees = 270.0f;
    std::vector<CompiledWheelChannelSet> channel_sets;
    double fade = 0, acceleration = 0;
    bool shortcut = true;
};

enum class CompiledGoboSelectionMode : int32_t {
    SeatedStatic = 0,
    MovingCompositionUnsupported = 1,
};

struct CompiledGoboAsset {
    int32_t gobo_asset_id = 0;
    int32_t wheel_id = 0;
    int32_t slot_index = 0;
    std::string source_media_reference;
    std::string extracted_media_path;
    std::string extraction_provenance;
    int32_t source_width = 0;
    int32_t source_height = 0;
    bool open_slot = true;
    bool media_valid = false;
};

struct CompiledGoboSelectionBinding {
    int32_t binding_id = 0;
    int32_t fixture_id = 0;
    int32_t beam_render_target_id = 0;
    int32_t wheel_id = 0;
    int32_t wheel_instance_index = 0;
    int32_t source_program_id = 0;
    CompiledGoboSelectionMode mode = CompiledGoboSelectionMode::SeatedStatic;
    std::vector<CompiledWheelChannelSet> channel_sets;
    double fade=0, acceleration=0, placement=270;
};

struct CompiledSubPhysicalUnit {
    double physical_from = 0.0;
    double physical_to = 1.0;
    std::string physical_unit = "None";
    bool present = false;
};

struct CompiledGoboMotionBinding {
    int32_t binding_id = 0;
    int32_t fixture_id = 0;
    int32_t beam_render_target_id = 0;
    int32_t wheel_id = 0;
    int32_t wheel_instance_index = 0;
    int32_t source_program_id = 0;
    gdtf_runtime::GoboSemanticKind semantic_kind = gdtf_runtime::GoboSemanticKind::None;
    gdtf_runtime::GoboControlledScope controlled_scope = gdtf_runtime::GoboControlledScope::None;
    double physical_from = 0.0;
    double physical_to = 1.0;
    std::string physical_unit;
    CompiledSubPhysicalUnit placement_offset;
    CompiledSubPhysicalUnit amplitude;
    std::vector<CompiledWheelChannelSet> channel_sets;
    gdtf_runtime::ModeMasterCondition mode_master;
    bool scalar_evaluable = false;
    bool rendered = false;
    double fade=0, acceleration=0;
};

struct CompiledDmxSourceProgram {
    int32_t program_id = 0;
    CompiledSemantic semantic = CompiledSemantic::Unknown;
    std::vector<CompiledDmxByteSource> sources;
    uint32_t dmx_from = 0;
    uint32_t dmx_to = 255;
    double physical_from = 0.0;
    double physical_to = 1.0;
    std::string attribute_name;
    std::string function_name;
    int32_t geometry_id = 0;
    std::string geometry_name;
    int32_t emitter_resource_id = 0;
    int32_t filter_resource_id = 0;
    std::string color_space_name;
    int32_t parser_program_id = 0;
    int32_t dmx_channel_id = 0;
    gdtf_runtime::ModeMasterCondition activation;
};

enum class CompiledContributorOperation : int32_t {
    WeightedAdd = 0,
};

struct CompiledPropertyContributor {
    int32_t source_program_id = 0;
    double weight = 1.0;
    CompiledContributorOperation operation = CompiledContributorOperation::WeightedAdd;
};

struct CompiledComponentProperty {
    int32_t property_id = 0;
    int32_t fixture_id = 0;
    int32_t component_id = 0;
    int32_t render_target_id = 0;
    CompiledSemantic semantic = CompiledSemantic::Unknown;
    std::vector<CompiledPropertyContributor> contributors;
    int32_t geometry_id = 0;
    std::string geometry_name;
};

struct CompiledColorInputBinding {
    int32_t source_program_id = 0;
    CompiledSemantic semantic = CompiledSemantic::Unknown;
    double default_value = 0.0;
    bool use_normalized_value = false;
    int32_t emitter_resource_id = 0;
    int32_t filter_resource_id = 0;
};

struct CompiledColorTargetProgram {
    int32_t color_target_id = 0;
    int32_t fixture_id = 0;
    int32_t beam_render_target_id = 0;
    int32_t geometry_id = 0;
    std::string geometry_name;
    std::string geometry_key;
    std::vector<CompiledColorInputBinding> inputs;
    bool additive_source = false;
    // Compiler-owned Beam authority; preserved across numeric setup transport.
    bool implicit_intensity = false;
};

struct CompiledFixtureInstance {
    int32_t fixture_id = 0;
    std::string fixture_uuid;
    std::string fixture_type_name;
    std::string dmx_mode_name;
    int32_t universe_id = -1;
    int32_t start_address = -1;
    double luminous_flux = 10000.0;
    double beam_angle_default = 25.0;
    double spot_multiplier = 1.0;
    double beam_multiplier = 20.0;
    bool invert_pan=false, invert_tilt=false;
};


enum class ColorPresentationStatus { Resolved, UnsupportedEffectApproximation, MissingWheelResource };

struct CompiledBeamOpticalProfile {
    int32_t fixture_id = 0;
    std::string fixture_uuid;
    int32_t geometry_instance_id = 0;
    std::string geometry_path;
    std::string geometry_key;
    int32_t render_target_id = 0;
    std::string beam_type = "Wash";
    bool beam_type_explicit = false;
    bool beam_angle_explicit = false;
    bool field_angle_explicit = false;
    double beam_angle_deg = 25.0;
    double field_angle_deg = 25.0;
    double beam_radius_m = 0.05;
    double throw_ratio = 1.0;
    double rectangle_ratio = 1.7777;
    double luminous_flux = 10000.0;
    double raw_luminous_flux = 10000.0;
    double effective_luminous_flux_lm = 10000.0;
    double projected_lumen_scale = 1.0;
    double emission_lumen_scale = 1.0;
    std::string luminous_flux_source = "gdtf_default";
    double color_temperature = 6000.0;
    std::array<double,3> source_rgb{1,1,1}; // Unit-peak linear sRGB.
    std::string temperature_source = "gdtf-default";
    std::string source_method = "planckian";
    std::string emitter_spectrum;
    bool additive_source = false;
    std::string beam_angle_source = "gdtf-default";
    std::string field_angle_source = "gdtf-default";
    std::string beam_radius_source = "gdtf-default";
    std::string beam_radius_raw;
    std::string aperture_source = "official_beam_type";
    bool has_projected_beam = true;
    bool valid = true;
    ColorPresentationStatus color_presentation_status = ColorPresentationStatus::Resolved; // Setup only.
    std::vector<int32_t> approximated_color_source_programs;
};

struct CompiledIrisBinding {
    int32_t fixture_id=0, beam_target_id=0, source_program_id=0;
    gdtf_runtime::ShutterWave wave=gdtf_runtime::ShutterWave::Open; // Open denotes static physical diameter.
    uint32_t from=0,to=255,parent_from=0,parent_to=255;
    double low=0,high=1,fade=0,acceleration=0,span=1;
    // Duration, DutyCycle, TimeOffset, MinimumOpening in seconds and normalized fractions.
    std::array<double,4> start{{.3,1,1,0}},end=start;
};

struct CompiledShutterBinding {
    int32_t fixture_id=0, beam_target_id=0, shutter_index=1, source_program_id=0;
    gdtf_runtime::ShutterWave wave=gdtf_runtime::ShutterWave::Unsupported;
    double duration=0.025, duty=1, offset=1;
    uint32_t dmx_from=0, dmx_to=255;
    double physical_from=0, physical_to=1;
    int32_t status=0; // 0 standard waveform; 1 documented visual approximation; 2 unsupported source semantics.
    std::string channel_set_name; // Cold diagnostic metadata, not part of scalar evaluation.
    int32_t gdtf_break=1;
    uint32_t mode_from=0,mode_to=UINT32_MAX;
    int32_t activation_function_id=0;
    std::string mode_function_name; // Diagnostic sidecar only.
    int32_t timing_variable_mask=0;
    uint32_t timing_dmx_from=0,timing_dmx_to=255; // Parent function domain, independent of ChannelSets.
    double duration_to=0.025,duty_to=1,offset_to=1;
    int32_t mode_source_program_id=0; // Additional typed candidate activation, not a second oscillator.
};

struct CompiledRuntimeDiagnostic {
    std::string code;
    std::string severity;
    std::string message;
    std::string subject;
};

struct CompiledRuntimeScene {
    std::set<std::string> clipped_fixtures; // Setup-only identities for live routing edits.
    bool strict_overflow_retained=false; // Intentional omission can leave a geometry-only fixture without a setup error.
    std::vector<int32_t> routing_replay_owners;
    std::vector<CompiledDmxByteSource> routing_replay_sources; // Setup-derived transport interests, never evaluation or patch authority.
    int32_t contract_version = kCompiledRuntimeSceneContractVersion;
    int32_t mvr_fixture_patches = 0;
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
    int32_t wheel_palette_count = 0;
    int32_t wheel_binding_count = 0;
    std::vector<CompiledFixtureInstance> fixtures;
    std::vector<CompiledEmitterResource> emitter_resources;
    std::vector<CompiledFilterResource> filter_resources;
    std::vector<CompiledDmxSourceProgram> source_programs;
    std::vector<CompiledComponentProperty> properties;
    std::vector<CompiledColorTargetProgram> color_targets;
    std::vector<CompiledWheelPalette> wheel_palettes;
    std::vector<CompiledWheelTargetBinding> wheel_bindings;
    std::vector<CompiledGoboAsset> gobo_assets;
    std::vector<CompiledGoboSelectionBinding> gobo_bindings;
    std::vector<CompiledGoboMotionBinding> gobo_motion_bindings;
    std::vector<CompiledIrisBinding> iris_bindings;
    std::vector<CompiledShutterBinding> shutter_bindings;
    std::vector<CompiledBeamOpticalProfile> beam_profiles;
    std::vector<CompiledRuntimeDiagnostic> diagnostics;
};

struct FixtureRenderParams {
    double luminous_flux = 10000.0;
    double beam_angle_default = 25.0;
    double zoom_min_deg = -1.0;
    double zoom_max_deg = -1.0;
    double color_temp_k = 5600.0;
    double spot_multiplier = 1.0;
    double beam_multiplier = 20.0;
    bool has_zoom = false;
    bool has_color_temperature = false;
};

// Domain-specific computed Color scratch, independent of renderer resources.
struct CookedEmitterColorValue {
        float srgb_red = 1.0f;
        float srgb_green = 1.0f;
        float srgb_blue = 1.0f;
        float gain = 1.0f;
        double linear_red = 1.0;
        double linear_green = 1.0;
        double linear_blue = 1.0;
        bool valid = true;
        bool initialized = false;
    };


struct VisualFrameStats {
    uint64_t source_programs_evaluated = 0, source_cache_hits = 0;
    uint64_t activation_programs_evaluated = 0, activation_cache_hits = 0;
    size_t disabled_fixtures = 0, awaiting_fixtures = 0, active_consumers = 0;
    uint64_t evaluation_consumers_scheduled = 0, evaluation_consumers_avoided = 0;
    uint64_t packets_submitted = 0;
    uint64_t packets_coalesced = 0;
    uint64_t universes_ignored = 0;
    uint64_t universes_considered = 0;
    uint64_t fixtures_dirty = 0;
    uint64_t fixtures_skipped = 0;
    uint64_t changed_transform = 0;
    uint64_t changed_dimmer = 0;
    uint64_t changed_color = 0;
    uint64_t changed_zoom = 0;
    uint64_t color_rows = 0;
    uint64_t color_evaluation_us = 0, color_composition_us = 0;
    uint64_t color_targets_dirty = 0;
    uint64_t color_inputs_evaluated = 0;
    uint64_t color_targets_cooked = 0;
    uint64_t color_changed_offsets = 0;
    uint64_t changed_relevant_offsets = 0;
    uint64_t color_changed_offset_candidates = 0;
    uint64_t color_offset_fanout_1 = 0;
    uint64_t color_offset_fanout_2_4 = 0;
    uint64_t color_offset_fanout_5_16 = 0;
    uint64_t color_offset_fanout_17_64 = 0;
    uint64_t color_offset_fanout_65_plus = 0;
    uint64_t color_offset_fanout_max = 0;
    uint64_t color_dirty_candidates = 0;
    uint64_t color_composed_unchanged = 0;
    uint64_t color_delta_sum_microunits = 0;
    uint64_t color_delta_max_microunits = 0;
    uint64_t color_delta_tiny = 0;
    uint64_t color_delta_small = 0;
    uint64_t color_delta_visible = 0;
    uint64_t changed_gobo = 0;
    uint64_t changed_gobo_rotation = 0;
    uint64_t gobo_topology_updates = 0;
    uint64_t gobo_parametric_updates = 0;
    uint64_t beam_optics_rows = 0;
    uint64_t beam_optics_parametric_updates = 0;
    uint64_t wheel_inputs_evaluated = 0;
    uint64_t wheel_targets_dirty = 0;
    uint64_t wheel_selection_rows = 0;
    uint64_t wheel_states_skipped = 0;
    uint64_t gobo_selection_rows = 0;
    uint64_t gobo_selection_layers_deduplicated = 0;
    uint64_t simultaneous_gobo_pos_posrotate_layers = 0;
    uint64_t ambiguous_gobo_pos_layers = 0;
    uint64_t ambiguous_gobo_posrotate_layers = 0;
    uint64_t missing_media_warnings = 0;
    uint64_t deferred_multi_wheel_warnings = 0;
};

} // namespace peraviz::runtime
