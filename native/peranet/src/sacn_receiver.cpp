#include "peranet/receiver.h"
#include "sacn_packet.h"
#include "monitor_capture_budget.h"
#include "udp_socket.h"
#include <chrono>
#include <thread>
#include <map>
#include <set>

namespace peranet {
namespace {
// Use the same monotonic clock as native presentation.
uint64_t clock_us() {
    return std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}
struct Source {
    DmxUniverseMetadata meta;
    std::array<uint8_t,512> data{};
};
struct Universe {
    std::map<Cid,Source> sources;
    DmxUniverseMetadata effective;
    std::unique_ptr<DmxFrame> capture;
};
class SacnReceiver final : public Receiver {
    SocketSystemInitializer system;
    UdpSocket socket;
    std::thread worker;
    std::atomic<bool> running{false};
    mutable std::mutex mutex;
    std::string local,error;
    uint16_t port=0;
    std::set<uint16_t> groups;
    std::shared_ptr<const RealtimeSubscription> installed;
    std::unordered_map<uint16_t,Universe> states;
    ReceiverStats stats;
    MonitorCaptureBudget budget;
    bool monitor=false;
    uint64_t serial=0, rate_start=0, next_expiry=0, retry=0;
    uint32_t rate=0;
    static constexpr uint64_t lifetime=2500000;

    // Apply only membership deltas, including changes made directly by activation.
    void reconcile(uint64_t now) {
        auto wanted=realtime_mailbox_.subscription();
        if (wanted==installed && (!stats.failed_groups || now<retry)) return;
        installed=wanted;
        stats.failed_groups=0;
        retry=now+1000000;
        auto change=[&](uint16_t u,bool join) {
            if (socket.membership(0xefff0000u|u,local,join,error)) return true;
            error+=" (sACN universe "+std::to_string(u)+")";
            ++stats.failed_groups;
            return false;
        };
        for(auto it=groups.begin();it!=groups.end();) {
            if ((!wanted || !wanted->contains(*it)) && change(*it,false)) it=groups.erase(it);
            else ++it;
        }
        if(wanted) for(auto u:wanted->universes())
            if(u && u<=63999 && !groups.count(u) && change(u,true)) groups.insert(u);
        stats.groups=groups.size();
        if(!stats.failed_groups) error.clear();
    }

    // Merge only the highest priority tier. A timeout/fallback cannot satisfy activation.
    void resolve(Universe &state,uint64_t now,SourceId incoming) {
        auto &sources=state.sources;
        const Source *winner=nullptr;
        for(auto &[cid,s]:sources)
            if(!winner || s.meta.priority>winner->meta.priority ||
                (s.meta.priority==winner->meta.priority && s.meta.last_rx_us>winner->meta.last_rx_us)) winner=&s;
        if(!winner) return;
        auto &meta=state.effective;
        const auto count=meta.counter+1;
        meta=winner->meta;
        meta.counter=count;
        meta.source_count=uint16_t(sources.size());
        std::array<uint8_t,512> merged;
        auto data=winner->data.data();
        bool fresh=false;
        for(auto &[cid,s]:sources) {
            if(s.meta.priority!=meta.priority) continue;
            if(s.meta.source==incoming) fresh=true;
            if(&s==winner) continue;
            if(data!=merged.data()) {
                std::copy_n(data,meta.length,merged.begin());
                data=merged.data();
            }
            for(size_t i=0;i<s.meta.length;++i)
                merged[i]=i<meta.length ? std::max(merged[i],s.data[i]) : s.data[i];
            meta.length=std::max(meta.length,s.meta.length);
        }
        // A short new contribution must not validate the retained tail of another CID.
        if(fresh) for(auto &[cid,s]:sources)
            if(s.meta.source==incoming && s.meta.length<meta.length) fresh=false;
        realtime_mailbox_.publish(meta.universe_id,data,meta.length,meta.sequence,meta.last_rx_us,meta.source,fresh);
        if(!monitor) return;
        if(!budget.try_acquire(now)) {
            if(!fresh) state.capture.reset();
            ++stats.monitor_payload_skipped_budget;
            return;
        }
        if(!state.capture) state.capture=std::make_unique<DmxFrame>();
        auto &frame=*state.capture;
        frame.universe_id=meta.universe_id;
        frame.source=meta.source;
        frame.last_rx_us=meta.last_rx_us;
        frame.length=meta.length;
        frame.sequence=meta.sequence;
        frame.counter=count;
        std::copy_n(data,meta.length,frame.data.begin());
        ++stats.monitor_payload_captures;
    }

    // Remove disconnected CIDs even when no more datagrams arrive.
    void expire(uint64_t now) {
        if(now<next_expiry) return;
        next_expiry=now+20000;
        for(auto it=states.begin();it!=states.end();) {
            auto &state=it->second;
            auto &sources=state.sources;
            const size_t before=sources.size();
            for(auto s=sources.begin();s!=sources.end();) {
                if(now-s->second.meta.last_rx_us>=lifetime) {
                    s=sources.erase(s);
                    ++stats.expired;
                } else ++s;
            }
            if(sources.empty()) { it=states.erase(it); continue; }
            if(before!=sources.size()) resolve(state,now,0);
            ++it;
        }
    }

    // Track a bounded set of full CIDs per observed universe.
    void accept(const SacnPacket &p,UdpSenderEndpoint peer,uint64_t now) {
        auto it=states.find(p.universe);
        if(p.options&0x40) {
            if(it!=states.end() && it->second.sources.erase(p.cid)) {
                ++stats.terminated;
                if(it->second.sources.empty()) states.erase(it);
                else resolve(it->second,now,0);
            }
            return;
        }
        if(p.start || (p.options&0x80) || (it==states.end() && states.size()>=8192)) {
            ++stats.rejected;
            return;
        }
        auto &state=states[p.universe];
        auto &sources=state.sources;
        auto found=sources.find(p.cid);
        if(found!=sources.end() && stale_sequence(found->second.meta.sequence,p.sequence)) {
            ++stats.packets_dropped_out_of_order;
            ++stats.rejected;
            return;
        }
        bool recompute=false;
        if(found==sources.end() && sources.size()==8) {
            auto worst=std::min_element(sources.begin(),sources.end(),[](auto &a,auto &b){
                return a.second.meta.priority!=b.second.meta.priority ?
                    a.second.meta.priority<b.second.meta.priority : a.first>b.first;
            });
            ++stats.sources_exceeded;
            if(p.priority<worst->second.meta.priority ||
                (p.priority==worst->second.meta.priority && p.cid>worst->first)) { ++stats.rejected; return; }
            sources.erase(worst);
            recompute=true;
        }
        auto &s=sources[p.cid];
        auto &m=s.meta;
        if(!m.source) m.source=++serial;
        else if(m.priority!=p.priority) recompute=true;
        m.cid=p.cid;
        m.universe_id=p.universe;
        m.source_ipv4=peer.ipv4;
        m.source_port=peer.port;
        m.priority=p.priority;
        m.last_rx_us=now;
        m.sequence=p.sequence;
        m.length=p.length;
        std::memcpy(m.name.data(),p.name,64);
        std::copy_n(p.slots,p.length,s.data.begin());
        ++stats.accepted_packets;
        ++rate;
        stats.last_packet_us=now;
        if(!recompute && p.priority<state.effective.priority) {
            state.effective.source_count=uint16_t(sources.size());
            return;
        }
        resolve(state,now,m.source);
    }

    // Bound each drain so continuous traffic cannot starve expiry or shutdown.
    void loop() {
        std::array<uint8_t,65536> bytes;
        std::string message;
        while(running) {
            bool ready=socket.wait_readable(10,message);
            std::lock_guard<std::mutex> lock(mutex);
            auto now=clock_us();
            reconcile(now);
            expire(now);
            if(now-rate_start>=1000000) {
                stats.accepted_per_second=rate;
                rate=0;
                rate_start=now;
            }
            if(!ready) continue;
            ++stats.drain_wake_count;
            budget.begin_drain();
            for(unsigned i=0;i<256 && running;++i) {
                UdpSenderEndpoint peer;
                int n=socket.recv_from(bytes.data(),bytes.size(),peer,message);
                if(n<=0) break;
                ++stats.packets_received;
                stats.max_datagrams_drained_per_wake=std::max<uint64_t>(stats.max_datagrams_drained_per_wake,i+1);
                SacnPacket packet{};
                if(!parse_sacn(bytes.data(),size_t(n),packet)) { ++stats.packets_ignored_malformed; continue; }
                ++stats.valid_packets;
                accept(packet,peer,clock_us());
            }
        }
    }
public:
    // Join the worker before destroying its socket and mailbox.
    ~SacnReceiver() override { stop(); }
    // Identify this adapter to the host.
    Protocol protocol() const override { return Protocol::Sacn; }
    // Start a wildcard listener and install existing interests before returning.
    bool start(const NetworkConfig &config) override {
        const std::string address=config.bind_ip.empty()?"0.0.0.0":config.bind_ip;
        const uint16_t requested=config.port?config.port:5568;
        if(running && local==address && port==requested) return true;
        stop();
        port=requested;
        local=address;
        if(!system.is_valid()) { error=system.error_message(); return false; }
        UdpSocket probe;
        if(local!="0.0.0.0" && !probe.open_and_bind(local,0,{},error)) return false;
        if(!socket.open_and_bind("0.0.0.0",port,{true},error) ||
           !socket.set_non_blocking(true,error)) { socket.close(); return false; }
        std::string ignored;
        socket.set_receive_buffer(4194304,ignored);
        rate_start=clock_us();
        rate=0;
        reconcile(rate_start);
        running=true;
        worker=std::thread(&SacnReceiver::loop,this);
        return true;
    }
    // Closing the listener also retires all its multicast memberships.
    void stop() override {
        running=false;
        if(worker.joinable()) worker.join();
        socket.close();
        groups.clear();
        installed.reset();
        states.clear();
        stats={};
        budget=MonitorCaptureBudget{};
        error.clear();
        realtime_mailbox_.reset_session();
    }
    // Read liveness without waiting for the network.
    bool is_running() const override { return running; }
    // Include the failing interface and group in control diagnostics.
    std::string get_last_error() const override { std::lock_guard<std::mutex> lock(mutex); return error; }
    // Report sparse observed state and the common mailbox counters.
    ReceiverStats get_stats(uint64_t now,uint64_t window) const override {
        std::lock_guard<std::mutex> lock(mutex);
        auto out=stats;
        out.running=running;
        auto m=realtime_mailbox_.stats();
        out.relevant_packets=m.relevant_packets;
        out.irrelevant_packets=m.irrelevant_packets;
        out.relevant_unchanged_packets=m.unchanged_relevant_packets;
        out.relevant_state_updates=m.state_updates;
        out.mailbox_overwrites=m.coalesced_states;
        out.mailbox_pending_dirty=m.pending_dirty;
        out.mailbox_pending_high_water=m.pending_high_water;
        out.mailbox_allocated_slots=m.allocated_slots;
        out.mailbox_subscribed_universes=m.subscribed_universes;
        out.mailbox_approximate_bytes=m.approximate_bytes;
        out.scene_dirty_states_consumed=m.dirty_states_consumed;
        out.active_slot_count=states.size();
        if(window) for(auto &[u,state]:states)
            if(now<=state.effective.last_rx_us+std::max(window,lifetime)) out.active_universes.push_back(u);
        std::sort(out.active_universes.begin(),out.active_universes.end());
        return out;
    }
    // Start each monitor session without cached payloads.
    void set_monitor_capture_enabled(bool enabled) override {
        std::lock_guard<std::mutex> lock(mutex);
        monitor=enabled;
        if(!enabled) for(auto &[u,state]:states) state.capture.reset();
    }
    // Return only data captured during this monitor session.
    bool try_get_frame(uint16_t u,DmxFrame &frame) const override {
        std::lock_guard<std::mutex> lock(mutex);
        auto it=states.find(u);
        if(it==states.end() || !it->second.capture) return false;
        frame=*it->second.capture;
        return true;
    }
    // Source fields identify the most recent contributor at winning priority.
    bool try_get_metadata(uint16_t u,DmxUniverseMetadata &metadata) const override {
        std::lock_guard<std::mutex> lock(mutex);
        auto it=states.find(u);
        if(it==states.end()) return false;
        metadata=it->second.effective;
        return true;
    }
};
}
// Construct the adapter without exposing ACN wire types to the engine.
std::unique_ptr<Receiver> make_sacn_receiver() { return std::make_unique<SacnReceiver>(); }
}
