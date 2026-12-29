#pragma once
#include "dmx/gdtf_xml_reader.h"
#include <tinyxml2.h>
#include <charconv>
#include <cstdlib>
#include <set>

namespace peraviz::dmx {
// Uses the standard spelling and the same lowercase compatibility alias as the importer.
inline const char *patch_attribute(tinyxml2::XMLElement *node, const char *name, const char *alias) {
    const auto *value = node->Attribute(name);
    return value ? value : node->Attribute(alias);
}

// Matches a complete integer spelling, without interpreting break IDs as universes.
inline bool patch_integer_is(const char *text, long expected) {
    if (!text) return true;
    const std::string raw(text);
    const auto first = raw.find_first_not_of(" \t\r\n");
    const auto last = raw.find_last_not_of(" \t\r\n");
    const auto value = first==std::string::npos ? std::string() : raw.substr(first,last-first+1);
    char *end = nullptr;
    return !value.empty() && std::strtol(value.c_str(), &end, 10)==expected && end==value.c_str()+value.size();
}

// Parses complete unsigned decimal fields without accepting suffixes or overflow.
inline bool patch_number(const std::string &raw, int &value, int minimum = 0) {
    const auto text = trim_ascii(raw);
    if (text.empty()) return false;
    const auto result = std::from_chars(text.data(), text.data()+text.size(), value);
    return result.ec==std::errc() && result.ptr==text.data()+text.size() && value>=minimum;
}

// Accepts addressless channels and validates physical bytes before the legacy offset reader sees them.
inline std::string validate_channel_addresses(tinyxml2::XMLElement *mode) {
    for (auto *channel : collect_elements_by_name(mode,"dmxchannel")) {
        const char *raw=patch_attribute(channel,"Offset","offset");
        const std::string offsets=raw ? trim_ascii(raw) : "";
        // Some exported GDTFs serialize the default addressless Offset as an empty attribute.
        if (offsets.empty() || offsets=="None") continue;
        size_t start=0;
        std::set<int> seen;
        do {
            const auto end=offsets.find(',',start);
            int value=0;
            if (!patch_number(offsets.substr(start,end-start),value,1) || value>512 || !seen.insert(value).second) {
                const char *geometry=patch_attribute(channel,"Geometry","geometry");
                return std::string("Invalid DMXChannel Offset=\"")+offsets.substr(0,80)+(offsets.size()>80?"…":"")+
                    "\" for geometry \""+(geometry?geometry:"")+"\". Physical offsets must be distinct integers from 1 to 512, in byte order.";
            }
            if (end==std::string::npos) break;
            start=end+1;
        } while (true);
        if (seen.size()>4) return "DMXChannel source widths above 32 bits are unsupported.";
        const char *source_break=patch_attribute(channel,"DMXBreak","dmxbreak");
        int number=1;
        if (source_break && std::string(source_break)!="Overwrite" && !patch_number(source_break,number,1))
            return "Invalid DMXChannel DMXBreak declaration.";
    }
    return {};
}

}
