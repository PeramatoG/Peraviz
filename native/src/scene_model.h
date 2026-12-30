#pragma once
#include "document/mvr_inversion.h"
#include "asset_cache_metrics.h"

#include <map>
#include <filesystem>
#include <string>
#include "runtime_storage.h"
#include <vector>

#include "table_model/runtime_table.h"

namespace peraviz {

class SceneAssetLeaseSet {
public:
    void retain(const runtime_storage::RuntimeDirectoryLease &lease);
    void clear();
    std::size_t size() const;
    bool owns(const std::filesystem::path &path) const;
    std::vector<std::filesystem::path> paths() const;

private:
    std::map<std::filesystem::path, runtime_storage::RuntimeDirectoryLease> leases_by_path_;
};

struct Vec3 {
    float x = 0.0F;
    float y = 0.0F;
    float z = 0.0F;
};

struct SceneTransform {
    Vec3 position;
    Vec3 rotation_degrees;
    Vec3 scale{1.0F, 1.0F, 1.0F};
    Vec3 basis_x{1.0F, 0.0F, 0.0F};
    Vec3 basis_y{0.0F, 1.0F, 0.0F};
    Vec3 basis_z{0.0F, 0.0F, 1.0F};
    bool has_basis = false;
};

struct SceneNode {
    std::string node_id;
    std::string parent_id;
    std::string name;
    std::string type;
    std::string node_class;
    std::string asset_kind;
    std::string asset_path;
    std::string asset_reference;
    std::string asset_archive_path, model_quality; // Selected presentation source, not canonical model data.
    std::string asset_error;
    std::string gdtf_source;
    std::string gdtf_fixture_type;
    std::string gdtf_fixture_uuid;
    std::string gdtf_model_name;
    Vec3 model_dimensions; // Authored meters in GDTF X/Y/Z; zero leaves an axis unspecified.
    std::string primitive_type;
    std::string gdtf_geometry_key;
    std::string gdtf_geometry_path;
    float primitive_size_x = 0.1F;
    float primitive_size_y = 0.1F;
    float primitive_size_z = 0.1F;
    SceneTransform local_transform;
    bool is_fixture = false;
    bool is_axis = false;
    bool is_emitter = false;
    bool is_lens = false;
    bool is_beam = false;
    bool is_model_lod_candidate = false; // Only ordinary Geometry/Axis models, never special optical types.

    bool has_luminous_flux = false;
    float luminous_flux = 10000.0F;

    std::string emitter_spectrum;
    bool invalid_temperature = false;
    bool has_color_temperature = false;
    float color_temperature = 6000.0F;

    bool beam_angle_invalid = false, field_angle_invalid = false;
    bool has_beam_angle = false;
    float beam_angle = 25.0F;

    bool has_field_angle = false;
    float field_angle = 25.0F;

    bool has_beam_radius = false;
    bool beam_radius_authored = false;
    std::string beam_radius_raw;
    float beam_radius = 0.05F;

    bool has_beam_type = false;
    std::string beam_type = "Wash";

    bool has_throw_ratio = false;
    float throw_ratio = 1.0F;

    bool has_rectangle_ratio = false;
    float rectangle_ratio = 1.7777F;

    bool has_dominant_wavelength = false;
    float dominant_wavelength = 0.0F;
};

struct SceneModel {
    std::vector<SceneNode> nodes;
    struct FixturePatchAddress {
        int mvr_break = 0; // Zero-based MVR identity, not a universe offset.
        int universe = -1, address = -1;
        int order = 0;
        bool explicit_break = false;
    };
    struct FixturePatch {
        std::string fixture_uuid;
        int mvr_universe = -1;
        int mvr_address = -1;
        std::string dmx_mode;
        std::string gdtf_path;
        std::string dmx_import_error; // Bounded validation failure; source archive remains intact.
        std::vector<FixturePatchAddress> addresses; // Authority when standard Addresses is present.
        document::Inversion invert_pan, invert_tilt;
    };

    // Setup-only observations, outside canonical fixture and runtime semantics.
    AssetCacheMetrics asset_metrics;
    double xml_parse_ms = 0.0;
    double archive_xml_ms = 0.0, geometry_ms = 0.0;
    size_t geometry_definitions = 0, geometry_template_hits = 0;
    int fixture_count = 0;
    int truss_count = 0;
    int object_count = 0;
    int support_count = 0;
    int extracted_asset_count = 0;
    std::string source_path;
    std::string cache_path;
    runtime_storage::RuntimeDirectoryLease cache_lease;
    SceneAssetLeaseSet asset_leases;
    std::vector<FixturePatch> fixture_patches;
    std::map<std::string, table_model::RuntimeTable> runtime_tables;
};

} // namespace peraviz
