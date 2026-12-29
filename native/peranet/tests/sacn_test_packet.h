#pragma once
#include <vector>
#include <cstdint>

// Build a full E1.31 data PDU for loopback tests and the native UDP benchmark.
inline std::vector<uint8_t> sacn_data(uint16_t u,uint8_t value,uint8_t seq,uint8_t id=1,uint8_t priority=100,int slots=512) {
    std::vector<uint8_t> b(126+slots);
    auto put=[&](int i,int x){ b[i]=uint8_t(x>>8); b[i+1]=uint8_t(x); };
    put(0,16);
    const char name[]="ASC-E1.17";
    for(int i=0;i<9;++i) b[4+i]=name[i];
    for(int i:{16,38,115}) put(i,int(b.size())-i+0x7000);
    put(20,4);
    b[37]=id;
    put(42,2);
    b[44]='A';
    b[108]=priority;
    b[111]=seq;
    put(113,u);
    put(117,0x02a1);
    put(121,1);
    put(123,slots+1);
    if(slots) b[126]=value;
    return b;
}
