#include "gdtf_runtime/compiled_gdtf_fixture.h"

#include "dmx/gdtf_attribute_classifier.h"
#include "dmx/gdtf_xml_reader.h"
#include "dmx/gdtf_gobo_catalog.h"
#include "gdtf_runtime/gdtf_geometry_identity.h"
#include "gdtf_runtime/instance_dmx_routing.h"
#include "gdtf_runtime/gobo_motion_contract.h"
#include "gdtf_runtime/shutter_compilation.h"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <functional>
#include <limits>
#include <cmath>
#include <sstream>
#include <set>
#include <unordered_map>
#include <unordered_set>

namespace peraviz::gdtf_runtime {
namespace {

struct AttributePattern {
    const char *family;
    const char *canonical_pattern;
    int wildcard_count;
};

constexpr AttributePattern kOfficialAttributePatterns[] = {
    {"Dimmer", "Dimmer", 0}, {"Pan", "Pan", 0}, {"Tilt", "Tilt", 0}, {"Zoom", "Zoom", 0},
    {"Cyan", "Cyan", 0}, {"Magenta", "Magenta", 0}, {"Yellow", "Yellow", 0}, {"Strobe", "Strobe", 0},
    {"Gobo", "Gobo(n)", 1}, {"Gobo", "Gobo(n)WheelMode", 1},
    {"AnimationWheel", "AnimationWheel(n)", 1}, {"Color", "Color(n)", 1}, {"Prism", "Prism(n)", 1},
    {"Blade", "Blade(n)A", 1}, {"Blade", "Blade(n)B", 1}, {"VideoEffect", "VideoEffect(n)Parameter(n)", 2},
};

// Reads a decimal number starting at offset and advances the cursor when present.
bool read_number(const std::string &name, size_t &offset, int32_t &value) {
    const size_t start = offset;
    while (offset < name.size() && std::isdigit(static_cast<unsigned char>(name[offset])) != 0) {
        ++offset;
    }
    if (start == offset) {
        return false;
    }
    for (size_t index = start; index < offset; ++index) {
        const int32_t digit = name[index] - '0';
        if (value > (std::numeric_limits<int32_t>::max() - digit) / 10) return false;
        value = value * 10 + digit;
    }
    return true;
}

// Matches the official wildcard families needed by the shared Peraviz/Perastage registry.
bool match_official_pattern(const std::string &name, const AttributePattern &pattern, std::vector<int32_t> &indexes) {
    const std::string family(pattern.family);
    if (name.rfind(family, 0) != 0) {
        return false;
    }
    size_t offset = family.size();
    indexes.clear();
    if (pattern.wildcard_count == 0) {
        return offset == name.size();
    }
    int32_t primary = 0;
    if (!read_number(name, offset, primary)) {
        return false;
    }
    indexes.push_back(primary);
    const std::string canonical(pattern.canonical_pattern);
    if (canonical == "Gobo(n)WheelMode") return primary > 0 && name.substr(offset) == "WheelMode";
    if (canonical == "Blade(n)A") return name.substr(offset) == "A";
    if (canonical == "Blade(n)B") return name.substr(offset) == "B";
    if (canonical == "VideoEffect(n)Parameter(n)") {
        if (name.substr(offset, 9) != "Parameter") return false;
        offset += 9;
        int32_t secondary = 0;
        if (!read_number(name, offset, secondary)) return false;
        indexes.push_back(secondary);
        return offset == name.size();
    }
    return offset == name.size();
}

// Returns a case-insensitive XML attribute value from parser-owned GDTF traversal.
std::string read_attr(tinyxml2::XMLElement *element, const char *upper, const char *lower) {
    return dmx::read_attr_ci(element, upper, lower);
}


// Parses GDTF-style boolean and snap tokens used by LogicalChannel metadata.
bool parse_gdtf_bool(const std::string &raw, bool default_value = false) {
    const std::string value = dmx::lower_ascii(dmx::trim_ascii(raw));
    if (value.empty()) return default_value;
    if (value == "1" || value == "true" || value == "yes" || value == "on") return true;
    if (value == "0" || value == "false" || value == "no" || value == "off") return false;
    return default_value;
}

// Parses a physical ColorCIE attribute and normalizes percentage-style Y values.
bool parse_color_cie_value(const std::string &raw, PhysicalColorCIE &out) {
    std::string value = raw;
    for (char &ch : value) if (ch == ',' || ch == ';') ch = ' ';
    std::istringstream stream(value);
    if (!(stream >> out.x >> out.y >> out.Y) || !(stream >> std::ws).eof() ||
            out.x + out.y > 1.000001 || out.Y > 100.0001) return false;
    // Allow float export roundoff at 100 percent without amplifying the source.
    if (out.Y > 1.0) out.Y = std::min(out.Y, 100.0) * 0.01;
    out.valid = std::isfinite(out.x) && std::isfinite(out.y) && std::isfinite(out.Y) && out.x >= 0.0 && out.y > 0.0 && out.Y >= 0.0;
    return out.valid;
}

// Reads a float XML attribute with common GDTF casing variants.
bool read_float_attr(tinyxml2::XMLElement *element, const char *upper, const char *lower, double &out) {
    float value = 0.0F;
    if (element && (element->QueryFloatAttribute(upper, &value) == tinyxml2::XML_SUCCESS || element->QueryFloatAttribute(lower, &value) == tinyxml2::XML_SUCCESS)) {
        out = static_cast<double>(value);
        return true;
    }
    return false;
}

// Parses a finite bounded numeric attribute while preserving absence and invalid authoring states.
ParsedNumericState read_bounded_double_attr(tinyxml2::XMLElement *element, const char *upper, const char *lower, double minimum, double maximum, double &out) {
    const std::string raw = dmx::trim_ascii(read_attr(element, upper, lower));
    if (raw.empty()) return ParsedNumericState::Absent;
    char *end = nullptr;
    const double value = std::strtod(raw.c_str(), &end);
    if (end == raw.c_str() || *end != '\0' || !std::isfinite(value) || value < minimum || value > maximum) return ParsedNumericState::Invalid;
    out = value;
    return ParsedNumericState::Valid;
}

// Returns the maximum raw value for a source byte count.
uint32_t max_for_source_count(size_t source_count) {
    uint32_t max_value = 0;
    for (size_t index = 0; index < source_count && index < 4; ++index) {
        max_value = (max_value << 8U) | 0xffU;
    }
    return max_value;
}

// Parses a full-resolution GDTF DMX value and converts it to the compiled source width.
bool parse_dmx_value(const std::string &raw, size_t source_count, uint32_t &out) {
    return parse_and_convert_gdtf_dmx_value(raw, static_cast<uint8_t>(std::clamp<size_t>(source_count, 1, 4)), out);
}

// Read authored mode attributes without changing their spelling or whitespace.
std::string mode_attribute(tinyxml2::XMLElement *element, const char *standard, const char *legacy) {
    const char *value = element->Attribute(standard);
    if (!value) value = element->Attribute(legacy);
    return value ? value : "";
}

// Scope mode lookup to the fixture type's direct collection, in authored order.
std::vector<tinyxml2::XMLElement *> mode_elements(tinyxml2::XMLElement *root) {
    const auto fixture_types = dmx::collect_direct_children_by_name(root, "fixturetype");
    if (fixture_types.size() > 1) return {};
    auto *owner = fixture_types.empty() ? root : fixture_types.front();
    const auto collections = dmx::collect_direct_children_by_name(owner, "dmxmodes");
    if (collections.size() != 1) return {};
    return dmx::collect_direct_children_by_name(collections.front(), "dmxmode");
}

// Collects all DMXChannel descendants scoped to the selected DMXMode while ignoring nested modes.
std::vector<tinyxml2::XMLElement *> collect_mode_dmx_channels(tinyxml2::XMLElement *selected_mode) {
    std::vector<tinyxml2::XMLElement *> channels;
    std::function<void(tinyxml2::XMLElement *)> visit = [&](tinyxml2::XMLElement *element) {
        if (!element) return;
        const std::string name = dmx::lower_ascii(element->Name() ? element->Name() : "");
        if (element != selected_mode && name == "dmxmode") return;
        if (name == "dmxchannel") {
            channels.push_back(element);
            return;
        }
        for (tinyxml2::XMLElement *child = element->FirstChildElement(); child; child = child->NextSiblingElement()) visit(child);
    };
    visit(selected_mode);
    return channels;
}

// Collects ChannelFunction descendants for a logical channel without leaving the selected DMXChannel scope.
std::vector<tinyxml2::XMLElement *> collect_logical_channel_functions(tinyxml2::XMLElement *logical) {
    std::vector<tinyxml2::XMLElement *> functions;
    std::function<void(tinyxml2::XMLElement *)> visit = [&](tinyxml2::XMLElement *element) {
        if (!element) return;
        const std::string name = dmx::lower_ascii(element->Name() ? element->Name() : "");
        if (name == "channelfunction") {
            functions.push_back(element);
            return;
        }
        for (tinyxml2::XMLElement *child = element->FirstChildElement(); child; child = child->NextSiblingElement()) visit(child);
    };
    visit(logical);
    return functions;
}

// Counts direct DMXChannels containers for setup diagnostics.
int32_t count_mode_dmxchannels_containers(tinyxml2::XMLElement *selected_mode) {
    int32_t count = 0;
    for (tinyxml2::XMLElement *child = selected_mode ? selected_mode->FirstChildElement() : nullptr; child; child = child->NextSiblingElement()) {
        if (dmx::lower_ascii(child->Name() ? child->Name() : "") == "dmxchannels") ++count;
    }
    return count;
}

// Returns an existing attribute ID or creates a new parser-owned identity.
int32_t attribute_id_for(CompiledGdtfFixtureType &fixture, std::unordered_map<std::string, int32_t> &ids, const std::string &attribute_name) {
    auto it = ids.find(attribute_name);
    if (it != ids.end()) return it->second;
    const int32_t id = static_cast<int32_t>(fixture.attributes.size() + 1);
    ids[attribute_name] = id;
    fixture.attributes.push_back(normalize_attribute_identity(id, attribute_name));
    return id;
}

// Attaches official AttributeDefinition metadata to compiled parser-owned identities.
void parse_attribute_metadata(tinyxml2::XMLElement *root, CompiledGdtfFixtureType &fixture) {
    for (tinyxml2::XMLElement *node : dmx::collect_elements_by_name(root, "attribute")) {
        const std::string name = dmx::trim_ascii(read_attr(node, "Name", "name"));
        for (AttributeIdentity &attribute : fixture.attributes) {
            if (dmx::lower_ascii(attribute.name) != dmx::lower_ascii(name)) continue;
            attribute.main_attribute = dmx::trim_ascii(read_attr(node, "MainAttribute", "mainattribute"));
            attribute.physical_unit = dmx::trim_ascii(read_attr(node, "PhysicalUnit", "physicalunit"));
            for (tinyxml2::XMLElement *sub : dmx::collect_direct_children_by_name(node, "subphysicalunit")) {
                SubPhysicalUnitRecord record;
                record.type = dmx::trim_ascii(read_attr(sub, "Type", "type"));
                record.physical_unit = dmx::trim_ascii(read_attr(sub, "PhysicalUnit", "physicalunit"));
                if (record.physical_unit.empty()) record.physical_unit = "None";
                record.physical_to = 1.0;
                const bool is_iris=iris_attribute(attribute.name).recognized;
                if (shutter_attribute(attribute.name).recognized || is_iris) {
                    bool valid=true;
                    record.physical_from=shutter_physical(sub,"PhysicalFrom",0,valid);
                    record.physical_to=shutter_physical(sub,"PhysicalTo",1,valid);
                    if (!valid) {
                        record.physical_from=std::numeric_limits<double>::quiet_NaN();
                        fixture.diagnostics.push_back({is_iris?"PVZ-IRIS-PHYSICAL-INVALID":"PVZ-SHUTTER-PHYSICAL-INVALID","warning","Supplied optical SubPhysicalUnit is malformed or nonfinite.",name+" "+record.type});
                    }
                } else {
                    read_float_attr(sub, "PhysicalFrom", "physicalfrom", record.physical_from);
                    read_float_attr(sub, "PhysicalTo", "physicalto", record.physical_to);
                }
                attribute.subphysical_units.push_back(record);
            }
        }
    }
}

// Returns an existing geometry ID or creates a new parser-owned geometry identity.
int32_t geometry_id_for(CompiledGdtfFixtureType &fixture, std::unordered_map<std::string, int32_t> &ids, const std::string &geometry_name, const std::string &geometry_path) {
    const std::string name = geometry_name.empty() ? "Fixture" : geometry_name;
    const std::string path = geometry_path.empty() ? name : geometry_path;
    auto it = ids.find(name);
    if (it != ids.end()) return it->second;
    const int32_t id = static_cast<int32_t>(fixture.geometries.size() + 1);
    ids[name] = id;
    fixture.geometries.push_back({id, 0, name, path, "Geometry"});
    return id;
}

// Parses physical color measurements from an Emitter or Filter resource.
void parse_physical_measurements(tinyxml2::XMLElement *resource, const std::string &resource_name, CompiledGdtfFixtureType &fixture, std::vector<PhysicalColorMeasurement> &measurements) {
    for (tinyxml2::XMLElement *measurement : dmx::collect_direct_children_by_name(resource, "measurement")) {
        PhysicalColorMeasurement parsed;
        parsed.physical_state = read_bounded_double_attr(measurement, "Physical", "physical", 0.0, 100.0, parsed.physical_percent);
        read_float_attr(measurement, "LuminousIntensity", "luminousintensity", parsed.luminous_intensity);
        parsed.transmission_state = read_bounded_double_attr(measurement, "Transmission", "transmission", 0.0, 1.0, parsed.transmission);
        if (parsed.transmission_state == ParsedNumericState::Invalid) {
            fixture.diagnostics.push_back({"PVZ-GDTF-FILTER-TRANSMISSION-INVALID", "warning", "Filter Measurement.Transmission is malformed, non-finite, or outside 0..1 and will not be used.", fixture.fixture_type_name + " filter=" + resource_name});
        }
        const std::string interpolation = dmx::trim_ascii(read_attr(measurement, "InterpolationTo", "interpolationto"));
        if (!interpolation.empty()) parsed.interpolation_to = interpolation;
        for (tinyxml2::XMLElement *point : dmx::collect_direct_children_by_name(measurement, "measurementpoint")) {
            PhysicalSpectralPoint spectral;
            if (read_bounded_double_attr(point, "WaveLength", "wavelength", 0, 1e9, spectral.wavelength_nm) != ParsedNumericState::Valid ||
                    read_bounded_double_attr(point, "Energy", "energy", 0, 1e30, spectral.energy) != ParsedNumericState::Valid) {
                parsed.spectral_points.clear();
                fixture.diagnostics.push_back({"PVZ-GDTF-SPECTRUM-INVALID", "warning", "Malformed measurement point invalidates its spectrum.", resource_name});
                break;
            }
            parsed.spectral_points.push_back(spectral);
        }
        measurements.push_back(parsed);
    }
    std::sort(measurements.begin(), measurements.end(), [](const PhysicalColorMeasurement &a, const PhysicalColorMeasurement &b) { return a.physical_percent < b.physical_percent; });
}

// Parses parser-owned immutable Emitter and Filter physical color resources.
void parse_physical_color_resources(tinyxml2::XMLElement *root, CompiledGdtfFixtureType &fixture) {
    int32_t next_emitter_id = 1;
    int32_t next_filter_id = 1;
    for (tinyxml2::XMLElement *physical : dmx::collect_elements_by_name(root, "physicaldescriptions")) {
        for (tinyxml2::XMLElement *emitters : dmx::collect_direct_children_by_name(physical, "emitters")) {
            for (tinyxml2::XMLElement *emitter : dmx::collect_direct_children_by_name(emitters, "emitter")) {
                PhysicalEmitterResource parsed;
                parsed.id = next_emitter_id++;
                parsed.name = dmx::trim_ascii(read_attr(emitter, "Name", "name"));
                if (parsed.name.empty()) continue;
                parse_color_cie_value(read_attr(emitter, "Color", "color"), parsed.color);
                parsed.has_dominant_wavelength = read_float_attr(emitter, "DominantWaveLength", "dominantwavelength", parsed.dominant_wavelength_nm);
                parse_physical_measurements(emitter, parsed.name, fixture, parsed.measurements);
                fixture.emitters.push_back(parsed);
            }
        }
        for (tinyxml2::XMLElement *filters : dmx::collect_direct_children_by_name(physical, "filters")) {
            for (tinyxml2::XMLElement *filter : dmx::collect_direct_children_by_name(filters, "filter")) {
                PhysicalFilterResource parsed;
                parsed.id = next_filter_id++;
                parsed.name = dmx::trim_ascii(read_attr(filter, "Name", "name"));
                if (parsed.name.empty()) continue;
                parse_color_cie_value(read_attr(filter, "Color", "color"), parsed.color);
                parse_physical_measurements(filter, parsed.name, fixture, parsed.measurements);
                fixture.filters.push_back(parsed);
            }
        }
    }
}

// Resolves a ChannelFunction physical resource link to a parser-owned stable integer ID.
template <typename Resource>
int32_t resolve_physical_resource_link(const std::vector<Resource> &resources, const std::string &name) {
    if (name.empty()) return 0;
    for (const Resource &resource : resources) {
        if (resource.name == name) return resource.id;
    }
    return -1;
}

// Parses ordered GDTF wheel slots and their direct color/filter metadata.
void parse_wheels(tinyxml2::XMLElement *root, CompiledGdtfFixtureType &fixture) {
    int32_t next_wheel_id = 1;
    for (tinyxml2::XMLElement *wheels : dmx::collect_elements_by_name(root, "wheels")) {
        for (tinyxml2::XMLElement *wheel_node : dmx::collect_direct_children_by_name(wheels, "wheel")) {
            ParsedWheel wheel;
            wheel.id = next_wheel_id++;
            wheel.name = dmx::trim_ascii(read_attr(wheel_node, "Name", "name"));
            if (wheel.name.empty()) {
                fixture.diagnostics.push_back({"PVZ-GDTF-WHEEL-NAME-MISSING", "warning", "Wheel has no Name and cannot be linked by ChannelFunction.Wheel.", "Wheels"});
                continue;
            }
            int32_t slot_index = 1;
            for (tinyxml2::XMLElement *slot_node : dmx::collect_direct_children_by_name(wheel_node, "slot")) {
                ParsedWheelSlot slot;
                slot.has_unproven_presentation = slot_node->FirstChildElement() != nullptr;
                for (const tinyxml2::XMLAttribute *attribute=slot_node->FirstAttribute();attribute;attribute=attribute->Next()) {
                    const std::string name=dmx::lower_ascii(attribute->Name());
                    if (name!="name" && name!="color" && name!="filter" && name!="mediafilename") slot.has_unproven_presentation=true;
                }
                slot.slot_index = slot_index++;
                slot.name = dmx::trim_ascii(read_attr(slot_node, "Name", "name"));
                slot.media_file_name = dmx::trim_ascii(read_attr(slot_node, "MediaFileName", "mediafilename"));
                const std::string filter_name = dmx::trim_ascii(read_attr(slot_node, "Filter", "filter"));
                const std::string color_value = dmx::trim_ascii(read_attr(slot_node, "Color", "color"));
                if (!filter_name.empty()) {
                    slot.filter_resource_id = resolve_physical_resource_link(fixture.filters, filter_name);
                    slot.provenance = "filter:" + filter_name;
                    if (slot.filter_resource_id < 0) fixture.diagnostics.push_back({"PVZ-GDTF-WHEEL-FILTER-LINK-MISSING", "warning", "Wheel Slot references an unknown Filter.", wheel.name + ":" + slot.name});
                    if (!color_value.empty()) {
                        parse_color_cie_value(color_value, slot.color);
                        fixture.diagnostics.push_back({"PVZ-GDTF-WHEEL-SLOT-COLOR-SECONDARY", "info", "Wheel Slot has both Filter and Color; Filter takes precedence and Slot Color remains fallback consistency metadata.", wheel.name + ":" + slot.name});
                    }
                } else if (!color_value.empty()) {
                    if (parse_color_cie_value(color_value, slot.color)) {
                        slot.provenance = "slot_color_cie";
                    } else {
                        slot.provenance = "malformed_color_fallback_white";
                        fixture.diagnostics.push_back({"PVZ-GDTF-WHEEL-SLOT-COLOR-INVALID", "warning", "Wheel Slot ColorCIE is malformed; using diagnostic white fallback.", wheel.name + ":" + slot.name});
                    }
                } else {
                    slot.provenance = "default_white";
                }
                wheel.slots.push_back(slot);
            }
            if (wheel.slots.empty()) fixture.diagnostics.push_back({"PVZ-GDTF-WHEEL-EMPTY", "warning", "Wheel has no ordered Slot children.", wheel.name});
            fixture.wheels.push_back(wheel);
        }
    }
}

// Resolves an exact ChannelFunction.Wheel link to a parser-owned wheel ID.
int32_t resolve_wheel_link(const CompiledGdtfFixtureType &fixture, const std::string &wheel_name) {
    if (wheel_name.empty()) return 0;
    for (const ParsedWheel &wheel : fixture.wheels) {
        if (wheel.name == wheel_name) return wheel.id;
    }
    return -1;
}

// Resolves one-based slot links while retaining invalid rows as DMX range boundaries.
std::vector<ParsedWheelChannelSet> parse_wheel_channel_sets(tinyxml2::XMLElement *fn,
                                                            size_t source_count,
                                                            uint32_t function_dmx_from,
                                                            uint32_t function_dmx_to,
                                                            double function_physical_from,
                                                            double function_physical_to,
                                                            CompiledGdtfFixtureType &fixture,
                                                            const ParsedWheel *wheel) {
    struct CandidateSet {
        uint32_t dmx_from = 0;
        int32_t wheel_slot_index = 0;
        bool valid_slot = false;
        int declared_order = 0;
        std::string name;
        double physical_from = 0.0;
        double physical_to = 1.0;
    };
    std::vector<CandidateSet> candidates;
    int declared_order = 0;
    for (tinyxml2::XMLElement *set_node : dmx::collect_direct_children_by_name(fn, "channelset")) {
        CandidateSet candidate;
        candidate.declared_order = declared_order++;
        candidate.name = dmx::trim_ascii(read_attr(set_node, "Name", "name"));
        candidate.physical_from = function_physical_from;
        candidate.physical_to = function_physical_to;
        read_float_attr(set_node, "PhysicalFrom", "physicalfrom", candidate.physical_from);
        read_float_attr(set_node, "PhysicalTo", "physicalto", candidate.physical_to);
        auto start=read_attr(set_node,"DMXFrom","dmxfrom");
        if (start.empty() && parse_gobo_semantic(read_attr(fn,"Attribute","attribute")).recognized) start="0/1";
        if (!parse_dmx_value(start,source_count,candidate.dmx_from)) {
            fixture.diagnostics.push_back({"PVZ-GDTF-WHEEL-CHANNELSET-DMXFROM-MISSING", "warning", "ChannelSet is missing standard DMXFrom and cannot be compiled.", candidate.name});
            continue;
        }
        const std::string slot_raw = read_attr(set_node, "WheelSlotIndex", "wheelslotindex");
        int slot_index = 0;
        const std::string attr=read_attr(fn,"Attribute","attribute");
        const auto kind=parse_gobo_semantic(attr).kind;
        const bool scalar_gobo=kind!=GoboSemanticKind::None && kind!=GoboSemanticKind::Selection &&
            kind!=GoboSemanticKind::SelectShake && kind!=GoboSemanticKind::SelectSpin;
        const bool scalar=scalar_gobo || (attr.rfind("Color",0)==0 && (attr.find("WheelSpin")!=std::string::npos ||
            attr.find("WheelRandom")!=std::string::npos || attr.find("WheelIndex")!=std::string::npos));
        candidate.valid_slot = scalar || (wheel && dmx::patch_number(slot_raw, slot_index, 1) &&
            static_cast<size_t>(slot_index) <= wheel->slots.size());
        candidate.wheel_slot_index = slot_index;
        if (!candidate.valid_slot)
            fixture.diagnostics.push_back({"PVZ-GDTF-WHEEL-SLOT-INVALID", "warning",
                "ChannelSet WheelSlotIndex must identify an existing one-based slot in the linked wheel.",
                wheel ? wheel->name + " / " + candidate.name + " / index=" + (slot_raw.empty() ? "missing" : slot_raw) : candidate.name});
        if (candidate.dmx_from < function_dmx_from || candidate.dmx_from > function_dmx_to) {
            fixture.diagnostics.push_back({"PVZ-GDTF-WHEEL-CHANNELSET-RANGE-OUTSIDE-FUNCTION", "warning", "ChannelSet DMXFrom is outside its parent ChannelFunction range.", candidate.name});
            continue;
        }
        candidates.push_back(candidate);
    }
    std::stable_sort(candidates.begin(), candidates.end(), [](const CandidateSet &a, const CandidateSet &b) {
        if (a.dmx_from != b.dmx_from) return a.dmx_from < b.dmx_from;
        return a.declared_order < b.declared_order;
    });
    std::vector<ParsedWheelChannelSet> sets;
    for (size_t index = 0; index < candidates.size(); ++index) {
        const CandidateSet &candidate = candidates[index];
        if (index > 0 && candidates[index - 1].dmx_from == candidate.dmx_from) {
            fixture.diagnostics.push_back({"PVZ-GDTF-WHEEL-CHANNELSET-DUPLICATE-DMXFROM", "warning", "Duplicate ChannelSet DMXFrom values are ambiguous and skipped.", candidate.name});
            continue;
        }
        if (!candidate.valid_slot) continue;
        const uint64_t next_from = index + 1 < candidates.size() ? static_cast<uint64_t>(candidates[index + 1].dmx_from) : static_cast<uint64_t>(function_dmx_to) + 1ULL;
        if (next_from <= candidate.dmx_from) {
            fixture.diagnostics.push_back({"PVZ-GDTF-WHEEL-CHANNELSET-RANGE-INVALID", "warning", "ChannelSet effective range is decreasing or empty.", candidate.name});
            continue;
        }
        ParsedWheelChannelSet set;
        set.declared_dmx_from = std::max(candidate.dmx_from, function_dmx_from);
        set.effective_dmx_to = static_cast<uint32_t>(std::min<uint64_t>(next_from - 1ULL, function_dmx_to));
        set.wheel_slot_index = candidate.wheel_slot_index;
        set.name = candidate.name;
        set.physical_from = candidate.physical_from;
        set.physical_to = candidate.physical_to;
        if (set.effective_dmx_to < set.declared_dmx_from) {
            fixture.diagnostics.push_back({"PVZ-GDTF-WHEEL-CHANNELSET-RANGE-INVALID", "warning", "ChannelSet effective range is outside the parent ChannelFunction after clamping.", candidate.name});
            continue;
        }
        sets.push_back(set);
    }
    return sets;
}

} // namespace

// Produces the canonical serialization-neutral identity used by Peraviz and Perastage test vectors.
AttributeIdentity normalize_attribute_identity(int32_t id, const std::string &attribute_name) {
    AttributeIdentity identity;
    identity.id = id;
    identity.name = attribute_name;
    if (iris_attribute(attribute_name).recognized) {
        identity.canonical_family="Iris"; identity.known_official=true; identity.custom=false;
        return identity;
    }
    const ParsedGoboSemantic gobo = parse_gobo_semantic(attribute_name);
    if (gobo.recognized) {
        identity.canonical_family = "Gobo";
        identity.primary_index = gobo.wheel_number;
        identity.wildcard_indexes = {gobo.wheel_number};
        identity.known_official = true;
        identity.gobo_kind = gobo.kind;
        identity.gobo_scope = gobo.scope;
        identity.normalized_name = gobo.normalized_name;
        return identity;
    }
    for (const AttributePattern &pattern : kOfficialAttributePatterns) {
        std::vector<int32_t> indexes;
        if (!match_official_pattern(attribute_name, pattern, indexes)) {
            continue;
        }
        identity.canonical_family = pattern.family;
        identity.wildcard_indexes = indexes;
        identity.primary_index = indexes.empty() ? 0 : indexes[0];
        identity.secondary_index = indexes.size() > 1 ? indexes[1] : 0;
        identity.known_official = true;
        identity.custom = false;
        return identity;
    }
    identity.canonical_family = attribute_name;
    identity.custom = true;
    return identity;
}

namespace {
// Compile a mode from a parsed description so enumeration can share archive and XML work.
CompiledGdtfFixtureType compile_mode(const std::string &gdtf_path, tinyxml2::XMLElement *root,
                                    tinyxml2::XMLElement *selected_mode,
                                    const dmx::GoboWheelCatalog &gobo_catalog) {
    CompiledGdtfFixtureType fixture;
    fixture.fixture_type_name = gdtf_path;
    fixture.dmx_mode_name = mode_attribute(selected_mode, "Name", "name");
    fixture.gdtf_files_opened = 1;
    fixture.selected_modes_found = 1;
    const auto &dmx_mode_name = fixture.dmx_mode_name;
    const auto patch_issue = dmx::validate_channel_addresses(selected_mode);
    if (!patch_issue.empty()) {
        fixture.dmx_patch_supported = false;
        fixture.diagnostics.push_back({"PVZ-GDTF-DMX-PATCH-UNSUPPORTED","error",patch_issue,dmx_mode_name});
        return fixture;
    }
    parse_physical_color_resources(root, fixture);
    parse_wheels(root, fixture);
    fixture.asset_cache_lease = gobo_catalog.cache_lease;
    for (ParsedWheel &wheel : fixture.wheels) {
        auto wheel_it = gobo_catalog.wheels.find(dmx::lower_ascii(wheel.name));
        if (wheel_it == gobo_catalog.wheels.end()) continue;
        for (ParsedWheelSlot &slot : wheel.slots) {
            auto image_it = wheel_it->second.slot_images.find(slot.slot_index);
            slot.extracted_media_path = image_it != wheel_it->second.slot_images.end() ? image_it->second : std::string();
        }
    }
    for (const dmx::GoboMediaDiagnostic &diagnostic : gobo_catalog.missing_media) {
        fixture.diagnostics.push_back({"PVZ-GDTF-GOBO-MEDIA-MISSING", "warning", "Gobo media reference could not be extracted; no stale path is published.", diagnostic.wheel_name + ":" + std::to_string(diagnostic.slot_index) + ":" + diagnostic.media_reference});
    }
    fixture.dmxchannels_containers_found = count_mode_dmxchannels_containers(selected_mode);
    std::unordered_map<std::string, int32_t> attribute_ids;
    std::unordered_map<std::string, int32_t> geometry_ids;
    int32_t next_component_id = 1;
    int32_t next_program_id = 1;
    std::unordered_map<std::string, int32_t> component_by_key;
    const std::vector<tinyxml2::XMLElement *> dmx_channels = collect_mode_dmx_channels(selected_mode);
    fixture.dmxchannel_records_found = static_cast<int32_t>(dmx_channels.size());
    for (tinyxml2::XMLElement *channel : dmx_channels) {
        const std::vector<int> offsets = dmx::parse_offsets(read_attr(channel, "Offset", "offset").c_str());
        if (offsets.empty()) continue;
        const std::string geometry_name = dmx::trim_ascii(read_attr(channel, "Geometry", "geometry"));
        const std::vector<tinyxml2::XMLElement *> logical_channels = dmx::collect_direct_children_by_name(channel, "logicalchannel");
        if (logical_channels.empty()) continue;
        const std::string first_logical_attribute = dmx::trim_ascii(read_attr(logical_channels.front(), "Attribute", "attribute"));
        const std::string channel_geometry_name = geometry_name.empty() ? "Fixture" : geometry_name;
        const std::string dmx_channel_node_name = channel_geometry_name + "_" + first_logical_attribute;
        bool duplicate_channel_name = false;
        for (const ParsedDmxChannel &existing : fixture.dmx_channels) if (existing.node_name == dmx_channel_node_name) duplicate_channel_name = true;
        if (duplicate_channel_name || first_logical_attribute.empty()) {
            fixture.diagnostics.push_back({"PVZ-GDTF-DMXCHANNEL-NODE-INVALID", "error", "Derived DMXChannel node name is empty or not unique in the selected DMXMode.", dmx_channel_node_name});
            continue;
        }
        ParsedDmxChannel parsed_channel;
        parsed_channel.id = static_cast<int32_t>(fixture.dmx_channels.size() + 1);
        parsed_channel.node_name = dmx_channel_node_name;
        parsed_channel.bit_depth = static_cast<int32_t>(std::min<size_t>(offsets.size(), 4) * 8U);
        for (int offset : offsets) parsed_channel.dmx_offsets_1_based.push_back(offset);
        fixture.dmx_channels.push_back(parsed_channel);
        const int32_t dmx_channel_id = parsed_channel.id;
        const std::string geometry_path = geometry_name;
        const int32_t geometry_id = geometry_id_for(fixture, geometry_ids, geometry_name, geometry_path);
        for (tinyxml2::XMLElement *logical : logical_channels) {
            ++fixture.logical_channels_found;
            const std::string logical_attribute = dmx::trim_ascii(read_attr(logical, "Attribute", "attribute"));
            std::vector<tinyxml2::XMLElement *> functions = collect_logical_channel_functions(logical);
            std::unordered_map<tinyxml2::XMLElement *, size_t> declared_function_numbers;
            for (size_t index = 0; index < functions.size(); ++index) declared_function_numbers[functions[index]] = index + 1;
            const bool optical_functions=std::any_of(functions.begin(),functions.end(),[&](auto *fn){
                const auto name=read_attr(fn,"Attribute","attribute");
                const auto &key=name.empty()?logical_attribute:name;
                return shutter_attribute(key).recognized || iris_attribute(key).recognized;
            });
            std::stable_sort(functions.begin(), functions.end(), [&](tinyxml2::XMLElement *lhs, tinyxml2::XMLElement *rhs) {
                uint32_t lhs_from = 0;
                uint32_t rhs_from = 0;
                parse_dmx_value(read_attr(lhs, "DMXFrom", "dmxfrom"), offsets.size(), lhs_from);
                parse_dmx_value(read_attr(rhs, "DMXFrom", "dmxfrom"), offsets.size(), rhs_from);
                return lhs_from < rhs_from || (optical_functions && lhs_from==rhs_from && declared_function_numbers[lhs]<declared_function_numbers[rhs]);
            });
            uint32_t previous_to = 0;
            bool has_previous = false;
            std::unordered_set<std::string> function_node_names;
            for (size_t function_index = 0; function_index < functions.size(); ++function_index) {
                tinyxml2::XMLElement *fn = functions[function_index];
                ++fixture.channel_functions_found;
                std::string attribute_name = dmx::trim_ascii(read_attr(fn, "Attribute", "attribute"));
                if (attribute_name.empty()) attribute_name = logical_attribute;
                if (attribute_name.empty()) continue;
                const int32_t attribute_id = attribute_id_for(fixture, attribute_ids, attribute_name);
                const std::string component_key = std::to_string(geometry_id) + ":" + std::to_string(attribute_id);
                int32_t component_id = component_by_key[component_key];
                if (component_id == 0) {
                    component_id = next_component_id++;
                    component_by_key[component_key] = component_id;
                    fixture.components.push_back({component_id, geometry_id, attribute_id, 0, component_id});
                }
                uint32_t dmx_from = 0;
                if (!parse_dmx_value(read_attr(fn, "DMXFrom", "dmxfrom"), offsets.size(), dmx_from)) dmx_from = 0;
                uint32_t dmx_to = max_for_source_count(offsets.size());
                if (!parse_dmx_value(read_attr(fn, "DMXTo", "dmxto"), offsets.size(), dmx_to)) {
                    // Overlapping ModeMaster alternatives may restart at the same
                    // address. Only the next increasing start ends this range.
                    for (size_t next=function_index+1;next<functions.size();++next) {
                        uint32_t next_from=0;
                        if (parse_dmx_value(read_attr(functions[next],"DMXFrom","dmxfrom"),offsets.size(),next_from) && next_from>dmx_from) {
                            dmx_to=next_from-1;
                            break;
                        }
                    }
                }
                const bool is_iris=iris_attribute(attribute_name).recognized;
                const bool uses_optical_ranges=shutter_attribute(attribute_name).recognized || is_iris;
                if (uses_optical_ranges && !shutter_function_range(fn,functions,offsets.size(),dmx_from,dmx_to)) {
                    fixture.diagnostics.push_back({is_iris?"PVZ-IRIS-RANGE-INVALID":"PVZ-SHUTTER-RANGE-INVALID","warning","Invalid supplied function range; no default-range binding is inferred.",attribute_name});
                    continue;
                }
                if (dmx_to < dmx_from) {
                    fixture.diagnostics.push_back({"PVZ-GDTF-DMX-RANGE-INVALID", "warning", "ChannelFunction DMXTo is smaller than DMXFrom.", attribute_name});
                    continue;
                }
                const bool declares_mode_master = !dmx::trim_ascii(read_attr(fn, "ModeMaster", "modemaster")).empty();
                if (!uses_optical_ranges && has_previous && dmx_from <= previous_to && !declares_mode_master) {
                    fixture.diagnostics.push_back({"PVZ-GDTF-DMX-RANGE-OVERLAP", "warning", "Overlapping ChannelFunction ranges are not compiled for the verified DPT runtime slice.", attribute_name});
                    continue;
                }
                previous_to = dmx_to;
                has_previous = true;
                double physical_from = 0.0;
                double physical_to = 1.0;
                bool shutter_physical_valid=true;
                bool has_physical=true;
                if (uses_optical_ranges) {
                    physical_from=shutter_physical(fn,"PhysicalFrom",0,shutter_physical_valid);
                    physical_to=shutter_physical(fn,"PhysicalTo",1,shutter_physical_valid);
                    if (!shutter_physical_valid) fixture.diagnostics.push_back({is_iris?"PVZ-IRIS-PHYSICAL-INVALID":"PVZ-SHUTTER-PHYSICAL-INVALID","warning","Supplied optical physical value is malformed or nonfinite; standard defaults apply only to omitted fields.",attribute_name});
                } else {
                    const bool from = read_float_attr(fn, "PhysicalFrom", "physicalfrom", physical_from);
                    const bool to = read_float_attr(fn, "PhysicalTo", "physicalto", physical_to);
                    has_physical = from && to;
                }
                if (!has_physical) fixture.diagnostics.push_back({"PVZ-GDTF-PHYSICAL-MISSING", "warning", "ChannelFunction is missing PhysicalFrom/PhysicalTo.", attribute_name});
                const std::string read_function_name = dmx::trim_ascii(read_attr(fn, "Name", "name"));
                const std::string function_name = read_function_name.empty() ? attribute_name + " " + std::to_string(declared_function_numbers[fn]) : read_function_name;
                if (!function_node_names.insert(function_name).second) {
                    fixture.diagnostics.push_back({"PVZ-GDTF-CHANNELFUNCTION-NODE-DUPLICATE", "error", "ChannelFunction node name is not unique inside its LogicalChannel.", dmx_channel_node_name + "." + logical_attribute + "." + function_name});
                    continue;
                }
                const std::string wheel_link = dmx::trim_ascii(read_attr(fn, "Wheel", "wheel"));
                const int32_t resolved_wheel_id = resolve_wheel_link(fixture, wheel_link);
                const ParsedWheel *resolved_wheel = nullptr;
                for (const ParsedWheel &wheel : fixture.wheels) if (wheel.id == resolved_wheel_id) resolved_wheel = &wheel;
                if (!wheel_link.empty() && resolved_wheel_id < 0) fixture.diagnostics.push_back({"PVZ-GDTF-WHEEL-LINK-MISSING", "warning", "ChannelFunction references an unknown Wheel.", attribute_name + " wheel=" + wheel_link});
                ChannelProgram program;
                program.id = next_program_id++;
                program.shutter_physical_valid=shutter_physical_valid;
                if (!dmx::trim_ascii(read_attr(fn,"DMXProfile","dmxprofile")).empty()) {
                    program.shutter_mapping_supported=false;
                    if (uses_optical_ranges) fixture.diagnostics.push_back({is_iris?"PVZ-IRIS-PROFILE-UNSUPPORTED":"PVZ-SHUTTER-PROFILE-UNSUPPORTED","warning","DMXProfile mapping requires the shared profile evaluator; linear fallback is withheld.",function_name});
                }
                if (uses_optical_ranges && (!read_attr(fn,"DMXTo","dmxto").empty()))
                    fixture.diagnostics.push_back({is_iris?"PVZ-IRIS-DMXTO-IGNORED":"PVZ-SHUTTER-DMXTO-IGNORED","warning","Nonstandard DMXTo is ignored; the next ChannelFunction start defines the inclusive end.",function_name});
                for (auto *sub:dmx::collect_direct_children_by_name(fn,"subchannelset")) {
                    SubPhysicalUnitRecord record;
                    record.type=dmx::trim_ascii(read_attr(sub,"SubPhysicalUnit","subphysicalunit"));
                    bool valid=true;
                    const double missing=std::numeric_limits<double>::quiet_NaN();
                    record.physical_from=shutter_physical(sub,"PhysicalFrom",missing,valid);
                    record.physical_to=shutter_physical(sub,"PhysicalTo",missing,valid);
                    if (!valid || !std::isfinite(record.physical_from) || !std::isfinite(record.physical_to) ||
                            !dmx::trim_ascii(read_attr(sub,"DMXProfile","dmxprofile")).empty()) program.shutter_subsets_invalid=true;
                    program.shutter_subsets.push_back(record);
                }
                const std::string source_break=read_attr(channel,"DMXBreak","dmxbreak");
                if (source_break=="Overwrite") program.dmx_break=0;
                else if (!source_break.empty()) dmx::patch_number(source_break,program.dmx_break,1);
                for (int offset : offsets) program.dmx_offsets_1_based.push_back(offset);
                program.bit_depth = static_cast<int32_t>(std::min<size_t>(offsets.size(), 4) * 8U);
                program.attribute_id = attribute_id;
                program.geometry_instance_id = geometry_id;
                program.component_id = component_id;
                program.dmx_from = dmx_from;
                program.dmx_to = dmx_to;
                program.physical_from = physical_from;
                program.physical_to = physical_to;
                program.attribute_name = attribute_name;
                program.function_name = function_name;
                program.emitter_resource_id = resolve_physical_resource_link(fixture.emitters, dmx::trim_ascii(read_attr(fn, "Emitter", "emitter")));
                program.filter_resource_id = resolve_physical_resource_link(fixture.filters, dmx::trim_ascii(read_attr(fn, "Filter", "filter")));
                program.color_space_name = dmx::trim_ascii(read_attr(fn, "ColorSpace", "colorspace"));
                program.wheel_id = resolved_wheel_id > 0 ? resolved_wheel_id : 0;
                program.wheel_reference = wheel_link;
                // Numbered wheel operations share Color(n)'s mounting orientation.
                // The general identity table only recognizes the bare selection.
                if (attribute_name.rfind("Color", 0) == 0) {
                    size_t number_offset = 5;
                    read_number(attribute_name, number_offset, program.wheel_family_number);
                }
                const ParsedGoboSemantic gobo_semantic = parse_gobo_semantic(attribute_name);
                if (gobo_semantic.recognized && gobo_semantic.kind != GoboSemanticKind::Selection && program.wheel_id == 0) {
                    fixture.diagnostics.push_back({"PVZ-GDTF-GOBO-MOTION-WHEEL-MISSING", "warning", "Gobo motion has no resolved Wheel link and is omitted; independent controls remain available.", attribute_name});
                }
                if (uses_optical_ranges) program.shutter_channel_sets=parse_shutter_sets(fn,offsets.size(),dmx_from,dmx_to,physical_from,physical_to,program.shutter_sets_valid);
                if (is_iris || (resolved_wheel && (gobo_semantic.recognized || attribute_name.rfind("Color",0)==0))) {
                    bool valid=true;
                    program.wheel_fade=shutter_physical(fn,"RealFade",0,valid);
                    program.wheel_acceleration=shutter_physical(fn,"RealAcceleration",0,valid);
                    if (!valid || program.wheel_fade<0 || program.wheel_acceleration<0) {
                        fixture.diagnostics.push_back({"PVZ-WHEEL-TIMING-INVALID","warning","Invalid wheel timing. Using zero timing.",function_name});
                        program.wheel_fade=program.wheel_acceleration=0;
                    }
                }
                program.snap = parse_gdtf_bool(read_attr(logical, "Snap", "snap"), false);
                program.dmx_channel_name = dmx_channel_node_name;
                program.dmx_channel_id = dmx_channel_id;
                program.logical_channel_name = logical_attribute;
                program.node_path = dmx_channel_node_name + "." + logical_attribute + "." + function_name;
                program.mode_master.source_link = dmx::trim_ascii(read_attr(fn, "ModeMaster", "modemaster"));
                if (!program.mode_master.source_link.empty()) {
                    program.mode_master.target_kind = ModeMasterTargetKind::Invalid;
                    program.mode_from_source = read_attr(fn, "ModeFrom", "modefrom");
                    program.mode_to_source = read_attr(fn, "ModeTo", "modeto");
                }
                if (program.wheel_id > 0) program.wheel_channel_sets = parse_wheel_channel_sets(fn, offsets.size(), dmx_from, dmx_to, physical_from, physical_to, fixture, resolved_wheel);
                if (program.emitter_resource_id < 0) fixture.diagnostics.push_back({"PVZ-GDTF-EMITTER-LINK-MISSING", "warning", "ChannelFunction references an unknown Emitter.", attribute_name});
                if (program.filter_resource_id < 0) fixture.diagnostics.push_back({"PVZ-GDTF-FILTER-LINK-MISSING", "warning", "ChannelFunction references an unknown Filter.", attribute_name});
                fixture.channel_programs.push_back(program);
                if (fixture.dmx_channels.back().source_program_id == 0) fixture.dmx_channels.back().source_program_id = program.id;
                if (dmx::lower_ascii(attribute_name) == "dimmer") ++fixture.dimmer_program_count;
                if (dmx::lower_ascii(attribute_name) == "pan") ++fixture.pan_program_count;
                if (dmx::lower_ascii(attribute_name) == "tilt") ++fixture.tilt_program_count;
                if (dmx::lower_ascii(attribute_name) == "zoom") ++fixture.zoom_program_count;
                {
                    const std::string lower_attribute = dmx::lower_ascii(attribute_name);
                    if (lower_attribute == "coloradd_r" || lower_attribute == "coloradd_g" || lower_attribute == "coloradd_b" || lower_attribute == "coloradd_w" || lower_attribute == "coloradd_ry" || lower_attribute == "coloradd_gy" || lower_attribute == "colorsub_c" || lower_attribute == "colorsub_m" || lower_attribute == "colorsub_y" || lower_attribute == "cyan" || lower_attribute == "magenta" || lower_attribute == "yellow") ++fixture.color_program_count;
                }
            }
        }
    }
    std::vector<ModeMasterNodeRecord> mode_nodes;
    for (const ParsedDmxChannel &channel : fixture.dmx_channels) {
        mode_nodes.push_back({ModeMasterTargetKind::DmxChannel, channel.id, channel.id, channel.source_program_id,
                              static_cast<uint8_t>(channel.bit_depth / 8), channel.node_name});
    }
    for (const ChannelProgram &program : fixture.channel_programs) {
        mode_nodes.push_back({ModeMasterTargetKind::ChannelFunction, program.id, program.dmx_channel_id, program.id,
                              static_cast<uint8_t>(program.bit_depth / 8), program.node_path});
    }
    for (ChannelProgram &program : fixture.channel_programs) {
        if (program.mode_master.source_link.empty()) continue;
        std::string diagnostic;
        if (!resolve_mode_master_condition(program.mode_master.source_link, program.mode_from_source, program.mode_to_source,
                                           mode_nodes, program.mode_master, diagnostic)) {
            fixture.diagnostics.push_back({diagnostic, "error", "ModeMaster Node link or activation range is invalid.", program.function_name + " link=" + program.mode_master.source_link});
        }
    }
    for (auto *relation:dmx::collect_elements_by_name(selected_mode,"relation")) {
        const auto follower=dmx::trim_ascii(read_attr(relation,"Follower","follower"));
        for (auto &program:fixture.channel_programs) if (program.node_path==follower) program.shutter_mapping_supported=false;
        fixture.diagnostics.push_back({"PVZ-GDTF-RELATION-UNSUPPORTED","warning","Relation is not evaluated; affected shutter and iris functions and activation dependents are guarded.",follower});
    }
    // Propagate unsupported physical mappings through activation chains once at setup.
    for (size_t pass=0;pass<fixture.channel_programs.size();++pass) {
        bool changed=false;
        for (auto &program:fixture.channel_programs) {
            if (!program.shutter_mapping_supported || program.mode_master.target_kind==ModeMasterTargetKind::None) continue;
            for (const auto &master:fixture.channel_programs) if (!master.shutter_mapping_supported &&
                    (program.mode_master.target_kind==ModeMasterTargetKind::ChannelFunction?master.id==program.mode_master.master_program_id:master.dmx_channel_id==program.mode_master.master_channel_id)) {
                program.shutter_mapping_supported=false; changed=true; break;
            }
        }
        if (!changed) break;
    }
    std::vector<ChannelFunctionActivation> activation_graph;
    for (const ChannelProgram &program : fixture.channel_programs) activation_graph.push_back({program.id, program.id, program.dmx_from, program.dmx_to, program.mode_master});
    std::string graph_diagnostic;
    if (!validate_mode_master_graph(activation_graph, graph_diagnostic)) fixture.diagnostics.push_back({graph_diagnostic.substr(0, graph_diagnostic.find(':')), "error", "ModeMaster dependency graph is unresolved or cyclic.", graph_diagnostic});
    const auto route_issue=expand_instance_dmx_routes(fixture,root,selected_mode);
    if (!route_issue.empty()) {
        fixture.dmx_patch_supported=false;
        fixture.diagnostics.push_back({"PVZ-GDTF-DMX-PATCH-UNSUPPORTED","error",route_issue,dmx_mode_name});
    }
    parse_attribute_metadata(root, fixture);
    if (fixture.dmxchannel_records_found == 0) {
        fixture.diagnostics.push_back({"PVZ-GDTF-DMXCHANNELS-MISSING", "error", "Selected DMX mode contains no DMXChannel records after scoped parser traversal.", dmx_mode_name});
    }
    if (!dmx_channels.empty() && fixture.channel_programs.empty()) {
        fixture.diagnostics.push_back({"PVZ-GDTF-DPT-PROGRAMS-MISSING", "error", "Selected DMX mode produced no compiled Dimmer/Pan/Tilt/Zoom ChannelFunction programs.", dmx_mode_name});
    }
    return fixture;
}

} // namespace

// Compile only an exact, unique authored mode from the requested archive.
CompiledGdtfFixtureType compile_gdtf_fixture_type(const std::string &gdtf_path, const std::string &dmx_mode_name) {
    CompiledGdtfFixtureType unavailable;
    unavailable.fixture_type_name = gdtf_path;
    unavailable.dmx_mode_name = dmx_mode_name;
    const auto xml = dmx::read_gdtf_description_xml(gdtf_path);
    if (xml.empty()) {
        unavailable.diagnostics.push_back({"PVZ-GDTF-XML-MISSING", "warning", "GDTF description.xml not found.", gdtf_path});
        return unavailable;
    }
    unavailable.gdtf_files_opened = 1;
    tinyxml2::XMLDocument doc;
    if (doc.Parse(xml.data(), xml.size()) != tinyxml2::XML_SUCCESS || !doc.RootElement()) {
        unavailable.diagnostics.push_back({"PVZ-GDTF-XML-PARSE", "warning", "GDTF description.xml could not be parsed.", gdtf_path});
        return unavailable;
    }
    tinyxml2::XMLElement *selected = nullptr;
    tinyxml2::XMLElement *legacy_match = nullptr;
    int legacy_count = 0;
    const auto *root = doc.RootElement();
    const bool legacy_unscoped = dmx::lower_ascii(root->Name()) == "gdtf" &&
        dmx::collect_direct_children_by_name(doc.RootElement(), "fixturetype").empty();
    const auto folded = dmx::lower_ascii(dmx::trim_ascii(dmx_mode_name));
    for (auto *mode : mode_elements(doc.RootElement())) {
        const auto authored = mode_attribute(mode, "Name", "name");
        if (legacy_unscoped && !folded.empty() && dmx::lower_ascii(dmx::trim_ascii(authored)) == folded) {
            legacy_match = mode;
            ++legacy_count;
        }
        if (dmx_mode_name.empty() || authored != dmx_mode_name) continue;
        if (selected) {
            unavailable.diagnostics.push_back({"PVZ-GDTF-MODE-AMBIGUOUS", "error", "Selected DMX mode name is duplicated.", dmx_mode_name});
            return unavailable;
        }
        selected = mode;
    }
    // Historical parser-only descriptions lack FixtureType. Retain their unique aliases.
    if (!selected && legacy_count == 1) selected = legacy_match;
    if (!selected) {
        unavailable.diagnostics.push_back({"PVZ-GDTF-MODE-MISSING", "warning", "Selected DMX mode was not found in the parsed GDTF.", dmx_mode_name});
        return unavailable;
    }
    const auto gobo = dmx::build_gobo_wheel_catalog(gdtf_path, doc.RootElement());
    auto type = compile_mode(gdtf_path, doc.RootElement(), selected, gobo);
    type.legacy_mode_alias = legacy_count == 1;
    return type;
}

// Enumerate from one description and report only footprints established by physical routing.
GdtfModeCatalog read_gdtf_mode_catalog(const std::string &gdtf_path) {
    GdtfModeCatalog catalog;
    if (gdtf_path.empty()) {
        catalog.diagnostic = "Referenced GDTF archive could not be resolved.";
        return catalog;
    }
    const auto xml = dmx::read_gdtf_description_xml(gdtf_path);
    if (xml.empty()) {
        catalog.diagnostic = "GDTF description.xml is missing or unreadable.";
        return catalog;
    }
    tinyxml2::XMLDocument doc;
    if (doc.Parse(xml.data(), xml.size()) != tinyxml2::XML_SUCCESS || !doc.RootElement()) {
        catalog.diagnostic = "GDTF description.xml is malformed.";
        return catalog;
    }
    auto *root = doc.RootElement();
    const auto fixture_types = dmx::collect_direct_children_by_name(root, "fixturetype");
    if (fixture_types.size() == 1)
        catalog.fixture_name = mode_attribute(fixture_types.front(), "Name", "name");
    const auto elements = mode_elements(root);
    if (elements.empty()) {
        catalog.diagnostic = "GDTF has no unambiguous DMX mode collection.";
        return catalog;
    }
    std::map<std::string, int> occurrences;
    for (auto *mode : elements) ++occurrences[mode_attribute(mode, "Name", "name")];
    // Catalog compilation needs wheel declarations for semantics. Media paths are resolved only on install.
    const dmx::GoboWheelCatalog no_media;
    auto *fixture_type = fixture_types.size() == 1 ? fixture_types.front() : root;
    const auto geometry_collections = dmx::collect_direct_children_by_name(fixture_type, "geometries");
    std::map<std::string, int> root_counts;
    if (geometry_collections.size() == 1) {
        for (auto *node = geometry_collections.front()->FirstChildElement(); node; node = node->NextSiblingElement())
            ++root_counts[mode_attribute(node, "Name", "name")];
    }
    for (auto *mode : elements) {
        auto &row = catalog.modes.emplace_back();
        row.name = mode_attribute(mode, "Name", "name");
        row.description = mode_attribute(mode, "Description", "description");
        row.geometry = mode_attribute(mode, "Geometry", "geometry");
        if (row.name.empty() || occurrences[row.name] != 1) {
            row.diagnostic = row.name.empty() ? "DMXMode is missing its Name." : "DMXMode Name is duplicated.";
            continue;
        }
        if (count_mode_dmxchannels_containers(mode) != 1) {
            row.diagnostic = "DMXMode must contain one DMXChannels collection.";
            continue;
        }
        const auto type = compile_mode(gdtf_path, root, mode, no_media);
        const auto channels = collect_mode_dmx_channels(mode);
        const auto physical_count = std::count_if(channels.begin(), channels.end(), [](auto *channel) {
            const auto offset = read_attr(channel, "Offset", "offset");
            return !offset.empty() && offset != "None";
        });
        std::set<std::string> routed;
        for (const auto &program : type.channel_programs) {
            routed.insert(program.dmx_channel_name);
            for (const int offset : program.dmx_offsets_1_based)
                row.break_footprints[program.dmx_break] = std::max(row.break_footprints[program.dmx_break], offset);
        }
        row.footprint_known = type.dmx_patch_supported && routed.size() == size_t(physical_count) &&
                              count_mode_dmxchannels_containers(mode) == 1;
        if (!row.footprint_known) row.break_footprints.clear();
        if (row.geometry.empty() || root_counts[row.geometry] != 1) {
            row.diagnostic = "DMXMode needs a unique top-level root geometry.";
            continue;
        }
        if (physical_count == 0) {
            row.diagnostic = "Mode has no physical DMX channels. Static and virtual-only mode switching is unavailable.";
            continue;
        }
        const auto error = std::find_if(type.diagnostics.begin(), type.diagnostics.end(),
            [](const auto &item) { return item.severity == "error"; });
        if (error != type.diagnostics.end()) {
            row.diagnostic = error->message;
            continue;
        }
        if (!row.footprint_known) {
            row.diagnostic = "One or more physical DMX channels could not be resolved.";
            continue;
        }
        row.semantic_supported = true;
    }
    return catalog;
}

// Builds a small fixture model that proves repeated GDTF wheel families remain independent.
CompiledGdtfFixtureType make_two_gobo_wheel_regression_fixture() {
    CompiledGdtfFixtureType fixture;
    fixture.fixture_type_name = "Peraviz Two Gobo Wheel Regression";
    fixture.dmx_mode_name = "Mode 1";
    fixture.attributes.push_back(normalize_attribute_identity(1, "Dimmer"));
    fixture.attributes.push_back(normalize_attribute_identity(2, "Gobo1"));
    fixture.attributes.push_back(normalize_attribute_identity(3, "Gobo2"));
    fixture.geometries.push_back({1, 0, "Base", "Base", "Geometry"});
    fixture.geometries.push_back({2, 1, "Head", "Head", "Beam"});
    fixture.components.push_back({1, 2, 1, 0, 1});
    fixture.components.push_back({2, 2, 2, 1, 2});
    fixture.components.push_back({3, 2, 3, 2, 3});
    fixture.channel_programs.push_back({1, {1}, 8, 1, 2, 1, 0, 255, 0.0, 1.0, "Dimmer", "Dimmer"});
    fixture.channel_programs.push_back({2, {2}, 8, 2, 2, 2, 0, 127, 0.0, 6.0, "Gobo1", "Gobo1"});
    fixture.channel_programs.push_back({3, {3}, 8, 3, 2, 3, 128, 255, 0.0, 6.0, "Gobo2", "Gobo2"});
    fixture.diagnostics.push_back({"PVZ-GDTF-UNKNOWN-PRESERVED", "info", "Unknown and custom attributes are retained in the semantic model before runtime compilation.", "AttributeDefinitions"});
    return fixture;
}

} // namespace peraviz::gdtf_runtime
