#include "presentation/render_emitter_groups.h"
#include "presentation/wheel_presentation_eligibility.h"
#include <algorithm>
#include <cmath>
#include <map>
#include <set>
#include <unordered_map>
#include <optional>
#include "presentation/setup_index.h"

namespace peraviz::presentation {
namespace {
using V = EmitterVector;
// Adds spatial quantities in Godot-local metres.
V add(V a, V b) { return {a[0]+b[0], a[1]+b[1], a[2]+b[2]}; }
// Scales a direction or position without changing coordinate conventions.
V mul(V v, double k) { return {v[0]*k, v[1]*k, v[2]*k}; }
// Computes the inner product used by rigidity and direction-spread checks.
double dot(V a, V b) { return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]; }
// Computes physical distance in metres.
double length(V v) { return std::sqrt(dot(v,v)); }
// Normalizes only finite nondegenerate optical directions.
V normalized(V v) { const double n = length(v); return n > 1e-12 ? mul(v,1/n) : V{0,0,0}; }
struct Transform { V x{1,0,0}, y{0,1,0}, z{0,0,1}, origin{}; };
// Rotates a vector through a setup basis.
V rotate(const Transform &t, V v) { return add(add(mul(t.x,v[0]),mul(t.y,v[1])),mul(t.z,v[2])); }
// Composes native, already Godot-converted local transforms.
Transform compose(const Transform &a, const Transform &b) {
    return {rotate(a,b.x),rotate(a,b.y),rotate(a,b.z),add(a.origin,rotate(a,b.origin))};
}
// Converts SceneModel transforms conservatively; uncertain rotations/scales do not aggregate.
bool rigid_transform(const SceneTransform &s, Transform &t) {
    t.origin = {s.position.x,s.position.y,s.position.z};
    if (s.has_basis) t = {{s.basis_x.x,s.basis_x.y,s.basis_x.z},{s.basis_y.x,s.basis_y.y,s.basis_y.z},
        {s.basis_z.x,s.basis_z.y,s.basis_z.z},t.origin};
    else if (s.rotation_degrees.x != 0 || s.rotation_degrees.y != 0 || s.rotation_degrees.z != 0 ||
            s.scale.x != 1 || s.scale.y != 1 || s.scale.z != 1) return false;
    for (V v : {t.x,t.y,t.z,t.origin}) for (double c : v) if (!std::isfinite(c)) return false;
    return std::abs(length(t.x)-1)<1e-4 && std::abs(length(t.y)-1)<1e-4 && std::abs(length(t.z)-1)<1e-4 &&
        std::abs(dot(t.x,t.y))<1e-4 && std::abs(dot(t.x,t.z))<1e-4 && std::abs(dot(t.y,t.z))<1e-4;
}
// Recognizes mechanical lineage from retained Axis tags or actual compiled Pan/Tilt owners.
bool mechanical(const SceneNode &node, const runtime::CompiledRuntimeScene &scene, int32_t fixture) {
    if (node.is_axis) return true;
    for (const auto &p : scene.properties) if (p.fixture_id == fixture && p.geometry_name == node.gdtf_geometry_path &&
        (p.semantic == runtime::CompiledSemantic::Pan || p.semantic == runtime::CompiledSemantic::Tilt)) return true;
    return false;
}
// Zoom authority is static topology; independent apertures are never mixed merely at equal angles.
std::vector<int32_t> zoom_authority(const runtime::CompiledRuntimeScene &scene, const runtime::CompiledBeamOpticalProfile &beam) {
    std::vector<int32_t> ids;
    for (const auto &p : scene.properties) if (p.fixture_id == beam.fixture_id && p.semantic == runtime::CompiledSemantic::Zoom &&
        (p.geometry_name == beam.geometry_path || beam.geometry_path.rfind(p.geometry_name+"/",0)==0)) ids.push_back(p.property_id);
    return ids;
}
// Tests optical family and static geometry; Color/Dimmer source identity intentionally may differ.
bool compatible(const runtime::CompiledRuntimeScene &scene, const runtime::CompiledBeamOpticalProfile &a,
        const runtime::CompiledBeamOpticalProfile &b, const EmitterSpatialDescriptor &x, const EmitterSpatialDescriptor &y,
        const std::vector<std::vector<int32_t>> *zooms, size_t ai, size_t bi) {
    return x.reliable && y.reliable && a.fixture_id == b.fixture_id && x.anchor_geometry_key == y.anchor_geometry_key &&
        x.axis_lineage == y.axis_lineage && x.shutter_authority == y.shutter_authority && a.beam_type == b.beam_type && a.beam_angle_explicit == b.beam_angle_explicit &&
        a.field_angle_explicit == b.field_angle_explicit && a.color_temperature == b.color_temperature && a.source_rgb == b.source_rgb &&
        a.beam_angle_deg == b.beam_angle_deg && a.field_angle_deg == b.field_angle_deg &&
        a.beam_radius_m == b.beam_radius_m &&
        (zooms ? (*zooms)[ai] == (*zooms)[bi] : zoom_authority(scene,a) == zoom_authority(scene,b)) && dot(x.direction,y.direction) >= std::cos(AggregationPolicy::maximum_direction_spread_degrees*3.141592653589793/180.0);
}
}
// Resolves every Beam relative to its nearest shared mechanical boundary from actual SceneModel ancestry.
static std::vector<EmitterSpatialDescriptor> describe_emitters(const runtime::CompiledRuntimeScene &scene,
        const std::vector<SceneNode> &nodes, bool indexed) {
    std::optional<SetupIndex> index;
    if (indexed) index.emplace(scene);
    std::unordered_map<int32_t, std::set<std::string>> mechanical_paths;
    if (indexed) for (const auto &p : scene.properties)
        if (p.semantic == runtime::CompiledSemantic::Pan || p.semantic == runtime::CompiledSemantic::Tilt)
            mechanical_paths[p.fixture_id].insert(p.geometry_name);
    std::unordered_map<std::string,const SceneNode*> by_id, by_key;
    by_id.reserve(nodes.size()); by_key.reserve(nodes.size());
    for (const auto &node : nodes) { if (!node.node_id.empty()) by_id[node.node_id]=&node; if (!node.gdtf_geometry_key.empty()) by_key[node.gdtf_geometry_key]=&node; }
    auto shutter_index=shutter_authorities(scene);
    std::vector<EmitterSpatialDescriptor> out;
    for (const auto &beam : scene.beam_profiles) {
        EmitterSpatialDescriptor d;
        d.shutter_authority=shutter_index[beam.render_target_id];
        d.physical_id=beam.render_target_id; d.fixture_id=beam.fixture_id;
        d.aperture_radius=beam.beam_radius_m; d.nominal_flux=beam.effective_luminous_flux_lm;
        const auto found=by_key.find(beam.geometry_key);
        if (found==by_key.end()) { out.push_back(d); continue; }
        std::vector<const SceneNode*> chain;
        std::set<std::string> visited;
        const SceneNode *node=found->second;
        while (node && !node->gdtf_geometry_key.empty() && node->gdtf_geometry_key.rfind(beam.fixture_uuid+"/",0)==0 && visited.insert(node->node_id).second) {
            chain.push_back(node);
            const auto parent=by_id.find(node->parent_id);
            node=parent==by_id.end()?nullptr:parent->second;
        }
        std::reverse(chain.begin(),chain.end());
        if (chain.empty() || chain.front()->gdtf_geometry_path.find('/')!=std::string::npos || chain.front()->node_id.empty()) { out.push_back(d); continue; }
        size_t anchor=0;
        for (size_t i=0;i<chain.size();++i) if ((indexed ? (chain[i]->is_axis || mechanical_paths[beam.fixture_id].count(chain[i]->gdtf_geometry_path)) : mechanical(*chain[i],scene,beam.fixture_id))) { anchor=i; d.axis_lineage.push_back(chain[i]->gdtf_geometry_key); }
        d.anchor_geometry_key=chain[anchor]->gdtf_geometry_key;
        Transform relative;
        bool rigid=true;
        for (size_t i=anchor+1;i<chain.size();++i) {
            Transform local;
            if (!rigid_transform(chain[i]->local_transform,local)) { rigid=false; break; }
            relative=compose(relative,local);
        }
        d.origin=relative.origin;
        // Main's emitter anchor is rotated -90 degrees around X: its -Z light axis is local -Y.
        d.direction=normalized(rotate(relative,{0,-1,0}));
        const auto wheel=analyze_wheel_presentation(scene,beam,index ? &*index : nullptr);
        d.approximate_color=wheel.approximate && beam.has_projected_beam;
        d.rejection_reason = !rigid ? "nonrigid_geometry" : !beam.valid ? "invalid_optical_profile" :
            !beam.has_projected_beam ? "emission_only" : (beam.beam_type!="Wash" && beam.beam_type!="Spot") ? "beam_type" :
            (beam.beam_radius_source!="explicit" || !std::isfinite(d.aperture_radius) || d.aperture_radius<=0) ? "beam_radius_provenance" :
            (!std::isfinite(d.nominal_flux) || d.nominal_flux<=0) ? "nominal_flux" :
            (index ? index->projector(beam) : has_projector_dependency(scene,beam)) ? "projector_dependency" : !wheel.supported() ? wheel.rejection : "";
        d.reliable=d.rejection_reason.empty();
        out.push_back(d);
    }
    return out;
}
// Classifies compact co-directional sources once; separated cells and ambiguous geometry stay individual.
std::vector<RenderEmitterGroup> compile_render_emitter_groups(const runtime::CompiledRuntimeScene &scene,
        const std::vector<SceneNode> &nodes, const std::vector<PresentationControlGroup> &controls, bool indexed) {
    auto descriptors=describe_emitters(scene, nodes, indexed);
    std::unordered_map<int32_t,int32_t> control_by_id;
    for (const auto &c:controls) for (int32_t id:c.physical_ids) control_by_id[id]=c.id;
    std::vector<std::vector<int32_t>> zooms;
    if (indexed) {
        SetupIndex index(scene);
        zooms.resize(scene.beam_profiles.size());
        for (size_t i=0; i<zooms.size(); ++i) {
            const auto &beam=scene.beam_profiles[i];
            for (const auto *p : index.properties[beam.fixture_id])
                if (p->semantic==runtime::CompiledSemantic::Zoom &&
                    (p->geometry_name==beam.geometry_path || beam.geometry_path.rfind(p->geometry_name+"/",0)==0))
                    zooms[i].push_back(p->property_id);
        }
    }
    // A shared motor may illuminate many cells. Distinct spatial authorities
    // must not share a shaft, even if their current aggregate colors match.
    std::unordered_map<int32_t,std::vector<std::pair<int32_t,int32_t>>> spatial;
    for (const auto &w:scene.wheel_bindings) {
        const bool relative=std::any_of(w.channel_sets.begin(),w.channel_sets.end(),[](const auto &s) {
            return std::abs(s.physical_from)<=0.5 && std::abs(s.physical_to)<=0.5 && (s.physical_from!=0 || s.physical_to!=0);
        });
        if (w.fade>0 || w.mode==runtime::CompiledWheelMode::Spin || w.mode==runtime::CompiledWheelMode::Index ||
            w.mode==runtime::CompiledWheelMode::Random || relative)
            spatial[w.beam_render_target_id].emplace_back(w.wheel_renderer_id,w.source_program_id);
    }
    const auto same_wheels=[&](size_t a,size_t b) {
        const auto x=spatial.find(descriptors[a].physical_id), y=spatial.find(descriptors[b].physical_id);
        return x==spatial.end()?y==spatial.end():y!=spatial.end() && x->second==y->second;
    };
    std::vector<std::vector<size_t>> candidates;
    std::unordered_map<int32_t, std::vector<size_t>> candidates_by_fixture;
    std::vector<size_t> all_candidates;
    for (size_t i=0;i<descriptors.size();++i) {
        bool joined=false;
        const auto &eligible = indexed ? candidates_by_fixture[descriptors[i].fixture_id] : all_candidates;
        if (descriptors[i].reliable) for (size_t candidate_index : eligible) {
            auto &candidate=candidates[candidate_index];
            bool fits=true;
            for (size_t member:candidate) if (!same_wheels(member,i) || !compatible(scene,scene.beam_profiles[member],scene.beam_profiles[i],descriptors[member],descriptors[i],indexed ? &zooms : nullptr,member,i)) {
                fits=false;
                if (descriptors[member].fixture_id==descriptors[i].fixture_id && descriptors[member].reliable) {
                    const auto &a=scene.beam_profiles[member], &b=scene.beam_profiles[i];
                    descriptors[i].rejection_reason=descriptors[member].anchor_geometry_key!=descriptors[i].anchor_geometry_key || descriptors[member].axis_lineage!=descriptors[i].axis_lineage ? "axis_lineage" :
                        descriptors[member].shutter_authority!=descriptors[i].shutter_authority ? "shutter_authority" :
                        (indexed ? zooms[member]!=zooms[i] : zoom_authority(scene,a)!=zoom_authority(scene,b)) ? "zoom_authority" :
                        dot(descriptors[member].direction,descriptors[i].direction)<std::cos(AggregationPolicy::maximum_direction_spread_degrees*3.141592653589793/180.0) ? "direction_spread" : "optical_profile";
                }
                break;
            }
            if (fits) { candidate.push_back(i); joined=true; break; }
        }
        if (!joined) {
            candidates_by_fixture[descriptors[i].fixture_id].push_back(candidates.size());
            all_candidates.push_back(candidates.size());
            candidates.push_back({i});
        }
    }
    std::vector<RenderEmitterGroup> out;
    for (const auto &candidate:candidates) {
        RenderEmitterGroup group;
        const auto &first=descriptors[candidate.front()];
        group.candidate_members=candidate.size();
        group.fixture_id=first.fixture_id; group.anchor_geometry_key=first.anchor_geometry_key;
        group.beam_angle=scene.beam_profiles[candidate.front()].beam_angle_deg;
        group.field_angle=scene.beam_profiles[candidate.front()].field_angle_deg;
        double area=0,largest_radius=0;
        V direction{};
        for (size_t i:candidate) {
            const auto &d=descriptors[i];
            if (d.approximate_color) ++group.approximate_color_members;
            group.nominal_flux+=d.nominal_flux;
            group.origin=add(group.origin,mul(d.origin,d.nominal_flux)); direction=add(direction,mul(d.direction,d.nominal_flux));
            area+=d.aperture_radius*d.aperture_radius; largest_radius=std::max(largest_radius,d.aperture_radius);
            group.physical_ids.push_back(d.physical_id);
            group.control_group_ids.push_back(control_by_id[d.physical_id]);
        }
        if (group.nominal_flux>0) group.origin=mul(group.origin,1/group.nominal_flux);
        group.direction=normalized(direction);
        double depth=0;
        for (size_t i:candidate) {
            const auto offset=add(descriptors[i].origin,mul(group.origin,-1));
            // The aperture encloses circles projected onto the shared optical plane.
            const double axial = dot(offset,group.direction);
            const auto transverse = add(offset,mul(group.direction,-axial));
            group.aperture_radius=std::max(group.aperture_radius,length(transverse)+descriptors[i].aperture_radius);
            depth=std::max(depth,std::abs(axial));
        }
        group.packing_density=group.aperture_radius>0?area/(group.aperture_radius*group.aperture_radius):0;
        const bool compact=candidate.size()>=AggregationPolicy::minimum_members && first.reliable &&
            group.packing_density>=AggregationPolicy::minimum_packing_density && group.aperture_radius<=largest_radius*AggregationPolicy::maximum_radius_ratio && depth<=largest_radius;
        if (compact) {
            group.id=int32_t(out.size()+1); group.presentation=RenderPresentationClass::Aggregated;
            std::sort(group.control_group_ids.begin(),group.control_group_ids.end());
            group.control_group_ids.erase(std::unique(group.control_group_ids.begin(),group.control_group_ids.end()),group.control_group_ids.end());
            out.push_back(std::move(group));
        } else for (size_t i:candidate) {
            RenderEmitterGroup single;
            single.approximate_color_members=descriptors[i].approximate_color?1:0;
            single.candidate_members=i==candidate.front()?candidate.size():0;
            single.rejection_reason=!descriptors[i].reliable?descriptors[i].rejection_reason:
                candidate.size()<AggregationPolicy::minimum_members?(descriptors[i].rejection_reason.empty()?"compatible_peers":descriptors[i].rejection_reason):
                group.packing_density<AggregationPolicy::minimum_packing_density?"packing_density":
                group.aperture_radius>largest_radius*AggregationPolicy::maximum_radius_ratio?"enclosure_radius":"axial_depth";
            single.id=int32_t(out.size()+1); single.fixture_id=descriptors[i].fixture_id;
            single.physical_ids={descriptors[i].physical_id}; single.control_group_ids={control_by_id[descriptors[i].physical_id]};
            out.push_back(std::move(single));
        }
    }
    return out;
}
// Expose spatial diagnostics for the normal imported scene.
std::vector<EmitterSpatialDescriptor> compile_emitter_spatial_descriptors(const runtime::CompiledRuntimeScene &scene,
        const SceneModel &model, bool indexed) {
    return describe_emitters(scene, model.nodes, indexed);
}

// Compile imported render groups from immutable geometry records.
std::vector<RenderEmitterGroup> compile_render_emitter_groups(const runtime::CompiledRuntimeScene &scene,
        const SceneModel &model, const std::vector<PresentationControlGroup> &controls, bool indexed) {
    return compile_render_emitter_groups(scene, model.nodes, controls, indexed);
}
} // namespace peraviz::presentation
