#pragma once
#include <array>
#include <algorithm>
#include <cstring>
#include <cstdint>

namespace peranet {
using Cid = std::array<uint8_t,16>;
struct SacnPacket {
    Cid cid{};
    uint16_t universe, length;
    uint8_t priority, sequence, options, start;
    const uint8_t *name, *slots;
};

// Validate all enclosing PDUs before exposing borrowed property data.
inline bool parse_sacn(const uint8_t *p, size_t n, SacnPacket &out) {
    constexpr uint8_t header[]{0,16,0,0,'A','S','C','-','E','1','.','1','7',0,0,0};
    if (!p || n<126 || n>638 || std::memcmp(p,header,16)) return false;
    auto word=[p](int i){return uint16_t((p[i]<<8)|p[i+1]);};
    for (int i:{16,38,115}) if (word(i)!=(0x7000|(n-i))) return false;
    if (word(18)||word(20)!=4||word(40)||word(42)!=2||word(117)!=0x02a1||
        word(119)||word(121)!=1||word(123)!=n-125) return false;
    if (p[108]>200 || word(109)>63999 || !word(113) || word(113)>63999 ||
        !std::memchr(p+44,0,64)) return false;
    std::copy_n(p+22,16,out.cid.begin());
    out.universe=word(113);
    out.name=p+44;
    out.priority=p[108];
    out.sequence=p[111];
    out.options=p[112];
    out.length=word(123)-1;
    out.start=p[125];
    out.slots=p+126;
    return true;
}

// E1.31-2018 §6.7.2 discards duplicates and the preceding nineteen sequence values.
inline bool stale_sequence(uint8_t previous,uint8_t next) {
    return uint8_t(previous-next)<20;
}
}
