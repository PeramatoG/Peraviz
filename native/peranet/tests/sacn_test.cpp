#include "peranet/receiver.h"
#include "sacn_packet.h"
#include "sacn_test_packet.h"
#include "dmx_platform.h"
#include <chrono>
#include <iostream>
#include <thread>
#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <arpa/inet.h>
#include <sys/socket.h>
#endif

using namespace peranet;
using namespace std::chrono_literals;
#define CHECK(expr) do { if(!(expr)) { std::cerr << "Failed line " << __LINE__ << ": " #expr << std::endl; return 1; } } while(false)

// Wait for an observable worker transition rather than assuming a scheduler delay.
template<class Predicate> bool wait_until_ready(Predicate test) {
    for(int i=0;i<800;++i) {
        if(test()) return true;
        std::this_thread::sleep_for(5ms);
    }
    return false;
}

// Exercise packet bounds and real IPv4 unicast/multicast delivery with distinct CIDs.
int main() {
    SacnPacket parsed{};
    for(int u:{0,1,32768,63999,64000,65535}) {
        auto b=sacn_data(u,4,0);
        CHECK(parse_sacn(b.data(),b.size(),parsed)==(u>0 && u<=63999));
        for(size_t n=0;n<b.size();++n) CHECK(!parse_sacn(b.data(),n,parsed));
    }
    for(int i:{0,2,4,16,17,21,38,43,115,117,118,120,122,123,124}) {
        auto b=sacn_data(1,4,0);
        b[i]^=1;
        CHECK(!parse_sacn(b.data(),b.size(),parsed));
    }
    for(int length:{0,1,511,512,513}) {
        auto b=sacn_data(1,1,1,1,100,length);
        CHECK(parse_sacn(b.data(),b.size(),parsed)==(length<=512));
    }
    auto invalid=sacn_data(1,1,1,1,201);
    CHECK(!parse_sacn(invalid.data(),invalid.size(),parsed));
    CHECK(!stale_sequence(255,0) && stale_sequence(0,255) && stale_sequence(1,1));
    CHECK(stale_sequence(30,11) && !stale_sequence(30,10));
    auto rx=make_sacn_receiver();
    auto &box=rx->realtime_mailbox();
    auto sub=RealtimeSubscription::build({{63999,{0,1}}});
    rx->set_realtime_subscription(sub);
    rx->set_monitor_capture_enabled(true);
    CHECK(rx->start({"127.0.0.1",46531}));
    auto stats=[&]{return rx->get_stats(0,0);};
    CHECK(stats().groups==1);
    auto fd=::socket(AF_INET,SOCK_DGRAM,IPPROTO_UDP);
    in_addr loop{};
    loop.s_addr=htonl(0x7f000001);
    CHECK(setsockopt(fd,IPPROTO_IP,IP_MULTICAST_IF,reinterpret_cast<const char*>(&loop),sizeof(loop))==0);
    auto send=[&](const std::vector<uint8_t>& b,bool multicast=false) {
        sockaddr_in to{};
        to.sin_family=AF_INET;
        to.sin_port=htons(46531);
        to.sin_addr.s_addr=multicast?htonl(0xefff0000u|63999):loop.s_addr;
        auto before=stats().packets_received;
        return sendto(fd,reinterpret_cast<const char*>(b.data()),int(b.size()),0,
            reinterpret_cast<sockaddr*>(&to),sizeof(to))==int(b.size()) &&
            wait_until_ready([&]{return stats().packets_received>before;});
    };
    auto a=sacn_data(63999,100,255,1,100,2);
    a[127]=44;
    a[110]=5;
    CHECK(send(a,true));
    DmxFrame captured;
    CHECK(rx->try_get_frame(63999,captured) && captured.length==2);
    CHECK(send(a) && stats().packets_dropped_out_of_order==1);
    a[111]=0;
    CHECK(send(a));
    auto b=sacn_data(63999,90,1,2,100,2);
    b[127]=99;
    CHECK(send(b));
    auto frames=box.consume_dirty_frames();
    CHECK(frames.size()==1 && frames[0].data[0]==100 && frames[0].data[1]==99);
    b[108]=120; b[111]++;
    CHECK(send(b));
    frames=box.consume_dirty_frames();
    CHECK(frames.size()==1 && frames[0].data[0]==90);
    DmxUniverseMetadata meta;
    CHECK(rx->try_get_metadata(63999,meta) && meta.source_count==2 && meta.cid[15]==2);
    b[112]=64;
    CHECK(send(b) && stats().terminated==1);
    frames=box.consume_dirty_frames();
    CHECK(frames.size()==1 && frames[0].data[0]==100 && !frames[0].accepted_order);
    a[112]=128; a[111]++;
    CHECK(send(a));
    a[112]=0; a[125]=0xdd;
    CHECK(send(a) && stats().rejected==3 && box.consume_dirty_frames().empty());
    box.set_activation_subscription(RealtimeSubscription::build({}),{});
    CHECK(wait_until_ready([&]{return stats().groups==0;}));
    box.set_activation_subscription(sub,{63999});
    CHECK(wait_until_ready([&]{return stats().groups==1;}));
    a[125]=0;
    CHECK(send(a,true) && box.consume_dirty_frames().size()==1);
    std::this_thread::sleep_for(500ms);
    CHECK(send(sacn_data(63999,22,10,3,50)));
    CHECK(wait_until_ready([&]{return stats().expired==1;}));
    frames=box.consume_dirty_frames();
    CHECK(frames.size()==1 && frames[0].data[0]==22 && !frames[0].accepted_order);
    CHECK(wait_until_ready([&]{return stats().expired==2;}));
    CHECK(!rx->try_get_metadata(63999,meta));
    rx->stop();
    CHECK(!rx->start({"invalid",46531}));
    CHECK(rx->start({"127.0.0.1",46531}) && stats().groups==1);
    CHECK(!rx->try_get_frame(63999,captured) && box.held_states().empty());
    CHECK(send(a,true));
    // A ninth higher-priority CID must displace an existing source, even at capacity.
    for(int i=1;i<=8;++i) CHECK(send(sacn_data(32768,i,1,i)));
    CHECK(send(sacn_data(32768,200,1,9,150)));
    CHECK(rx->try_get_metadata(32768,meta) && meta.cid[15]==9 && meta.source_count==8);
    CHECK(send(sacn_data(32768,255,1,10,75)) && stats().sources_exceeded==2);
    CHECK(rx->try_get_metadata(32768,meta) && meta.cid[15]==9);
    rx->set_monitor_capture_enabled(false);
    CHECK(!rx->try_get_frame(32768,captured));
    CHECK(rx->start({"0.0.0.0",46532}) && !rx->try_get_metadata(32768,meta));
    close_socket(fd);
    return 0;
}
