#include "artnet_dmx_parser.h"
#include "artnet_receiver.h"
#include "dmx_universe_cache.h"
#include "dmx_platform.h"

#include <atomic>
#include <cstdint>
#include <cstring>
#include <chrono>
#include <iostream>
#include <string>
#include <thread>
#ifdef _WIN32
#include <winsock2.h>
#else
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>
#endif
#include <vector>

namespace {


// Returns true when the platform socket handle is not valid.
bool is_test_socket_invalid(peranet::SocketHandle socket_handle) {
#ifdef _WIN32
    return socket_handle == static_cast<peranet::SocketHandle>(INVALID_SOCKET);
#else
    return socket_handle < 0;
#endif
}

// Creates a UDP socket that simulates another Art-Net application already listening with address reuse enabled.
bool create_reusable_bound_socket(peranet::SocketHandle &socket_handle, uint16_t &bound_port, std::string &error_message) {
    socket_handle = static_cast<peranet::SocketHandle>(::socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP));
    if (is_test_socket_invalid(socket_handle)) {
        error_message = "Failed to create existing UDP socket";
        return false;
    }

    if (!peranet::set_socket_reuse_address(socket_handle, true, error_message)) {
        peranet::close_socket(socket_handle);
        return false;
    }

    sockaddr_in address {};
    address.sin_family = AF_INET;
    address.sin_port = htons(0);
    address.sin_addr.s_addr = htonl(0x7f000001UL);
    if (::bind(socket_handle, reinterpret_cast<sockaddr *>(&address), sizeof(address)) != 0) {
        const int error_code = peranet::get_last_socket_error();
        error_message = "Failed to bind existing UDP socket. Error=" + std::to_string(error_code);
        const std::string error_detail = peranet::describe_socket_error(error_code);
        if (!error_detail.empty()) {
            error_message += " (" + error_detail + ")";
        }
        peranet::close_socket(socket_handle);
        return false;
    }

#ifdef _WIN32
    int address_size = sizeof(address);
#else
    socklen_t address_size = sizeof(address);
#endif
    if (getsockname(socket_handle, reinterpret_cast<sockaddr *>(&address), &address_size) != 0) {
        error_message = "Failed to read existing UDP socket port";
        peranet::close_socket(socket_handle);
        return false;
    }
    bound_port = ntohs(address.sin_port);
    return true;
}

// Reports a test failure message and returns a non-zero exit code.
int fail(const char *message) {
    std::cerr << message << std::endl;
    return 1;
}

// Builds a minimal ArtDmx packet for parser tests.
std::vector<uint8_t> make_artdmx_packet(uint8_t sequence, uint8_t subuni, uint8_t net, uint16_t declared_length) {
    std::vector<uint8_t> packet(18 + declared_length, 0);
    const char header[8] = {'A', 'r', 't', '-', 'N', 'e', 't', '\0'};
    std::memcpy(packet.data(), header, sizeof(header));
    packet[8] = 0x00;
    packet[9] = 0x50;
    packet[10] = 0x00;
    packet[11] = 14;
    packet[12] = sequence;
    packet[14] = subuni;
    packet[15] = net;
    packet[16] = static_cast<uint8_t>((declared_length >> 8) & 0xff);
    packet[17] = static_cast<uint8_t>(declared_length & 0xff);
    for (uint16_t index = 0; index < declared_length; ++index) {
        packet[18 + index] = static_cast<uint8_t>((index + sequence) & 0xff);
    }
    return packet;
}


// Sends UDP packets to the local Art-Net receiver test port from one source socket.
bool send_udp_packets(uint16_t port, const std::vector<std::vector<uint8_t>> &packets, bool paced = true) {
#ifdef _WIN32
    SOCKET socket_handle = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (socket_handle == INVALID_SOCKET) {
        return false;
    }
#else
    int socket_handle = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (socket_handle < 0) {
        return false;
    }
#endif
    sockaddr_in address {};
    address.sin_family = AF_INET;
    address.sin_port = htons(port);
    address.sin_addr.s_addr = htonl(0x7f000001UL);
    for (const std::vector<uint8_t> &packet : packets) {
        const int sent = sendto(socket_handle,
#ifdef _WIN32
                                reinterpret_cast<const char *>(packet.data()),
#else
                                packet.data(),
#endif
                                static_cast<int>(packet.size()),
                                0,
                                reinterpret_cast<sockaddr *>(&address),
                                sizeof(address));
        if (sent != static_cast<int>(packet.size())) {
#ifdef _WIN32
            closesocket(socket_handle);
#else
            close(socket_handle);
#endif
            return false;
        }
        if (paced) std::this_thread::sleep_for(std::chrono::milliseconds(2));
    }
#ifdef _WIN32
    closesocket(socket_handle);
#else
    close(socket_handle);
#endif
    return true;
}

// Sends one packet through an already-open socket so endpoint identity survives receiver restart.
bool send_udp_packet_from_socket(peranet::SocketHandle socket_handle, uint16_t port, const std::vector<uint8_t> &packet) {
    sockaddr_in address {};
    address.sin_family = AF_INET;
    address.sin_port = htons(port);
    address.sin_addr.s_addr = htonl(0x7f000001UL);
    const int sent = sendto(socket_handle,
#ifdef _WIN32
                            reinterpret_cast<const char *>(packet.data()),
#else
                            packet.data(),
#endif
                            static_cast<int>(packet.size()), 0,
                            reinterpret_cast<sockaddr *>(&address), sizeof(address));
    return sent == static_cast<int>(packet.size());
}

// Waits until a receiver universe reaches the requested counter.
bool wait_for_counter(peranet::ArtNetReceiver &receiver, uint16_t universe_id, uint32_t counter) {
    for (int attempt = 0; attempt < 300; ++attempt) {
        peranet::DmxFrame frame;
        if (receiver.try_get_frame(universe_id, frame) && frame.counter >= counter) {
            return true;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    return false;
}

// Wait for scene acceptance independently of the intentionally lossy monitor budget.
bool wait_for_accepted(const peranet::Receiver &receiver, uint64_t expected) {
    for (int attempt = 0; attempt < 300; ++attempt) {
        if (receiver.get_stats(0, 0).accepted_packets >= expected) return true;
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    return false;
}

// Verifies ArtDmx parser validation and field extraction.
int test_parser() {
    peranet::ArtNetDmxParser parser;
    peranet::ArtNetDmxFrameView frame;

    std::vector<uint8_t> packet = make_artdmx_packet(7, 0x34, 0x12, 4);
    if (!parser.parse(packet.data(), packet.size(), frame)) {
        return fail("Expected valid ArtDmx packet to parse");
    }
    if (frame.universe_id != 0x1234 || frame.sequence != 7 || frame.length != 4 || frame.data[3] != 10) {
        return fail("Parsed ArtDmx fields do not match expected values");
    }

    auto boundary = make_artdmx_packet(0, 255, 127, 2);
    if (!parser.parse(boundary.data(), boundary.size(), frame) || frame.universe_id != 32767)
        return fail("Maximum port address rejected");
    boundary[15] = 128;
    if (parser.parse(boundary.data(), boundary.size(), frame)) return fail("Reserved Net bit accepted");
    boundary[14] = boundary[15] = 0;
    if (!parser.parse(boundary.data(), boundary.size(), frame) || frame.universe_id != 0 ||
        parser.parse(boundary.data(), boundary.size()-1, frame) || parser.parse(nullptr, 20, frame))
        return fail("Zero address or truncated datagram validation failed");

    std::vector<uint8_t> invalid_header = packet;
    invalid_header[0] = 'X';
    if (parser.parse(invalid_header.data(), invalid_header.size(), frame)) {
        return fail("Invalid Art-Net header was accepted");
    }

    std::vector<uint8_t> invalid_opcode = packet;
    invalid_opcode[9] = 0x51;
    if (parser.parse(invalid_opcode.data(), invalid_opcode.size(), frame)) {
        return fail("Invalid ArtDmx opcode was accepted");
    }

    std::vector<uint8_t> invalid_version = packet;
    invalid_version[11] = 13;
    if (parser.parse(invalid_version.data(), invalid_version.size(), frame)) {
        return fail("Protocol version below 14 was accepted");
    }

    std::vector<uint8_t> short_packet = packet;
    short_packet.resize(17);
    if (parser.parse(short_packet.data(), short_packet.size(), frame)) {
        return fail("Short ArtDmx packet was accepted");
    }

    for (uint16_t size : {0, 1, 3, 512}) {
        const auto compatible = make_artdmx_packet(0, 0, 0, size);
        if (!parser.parse(compatible.data(), compatible.size(), frame) || frame.length != size)
            return fail("Length compatibility changed");
    }

    std::vector<uint8_t> long_packet = make_artdmx_packet(9, 1, 2, 600);
    if (!parser.parse(long_packet.data(), long_packet.size(), frame) || frame.length != 512 || frame.sequence != 9) {
        return fail("Long ArtDmx packet was not clamped to 512 channels");
    }

    return 0;
}

// Verifies double-buffer frame writes, metadata reads, and basic concurrent access.
int test_universe_cache() {
    peranet::DmxUniverseCache cache;
    uint8_t first[4] = {1, 2, 3, 4};
    uint8_t second[4] = {5, 6, 7, 8};
    cache.write_frame(10, first, 4, 1, 100);
    cache.write_frame(10, second, 4, 2, 200);

    peranet::DmxFrame frame;
    if (!cache.try_get_frame(10, frame)) {
        return fail("Expected cached DMX frame");
    }
    if (frame.length != 4 || frame.data[0] != 5 || frame.data[3] != 8 || frame.counter != 2 || frame.sequence != 2 || frame.content_hash == 0) {
        return fail("Cached DMX frame did not reflect latest write");
    }

    peranet::DmxUniverseMetadata metadata;
    if (!cache.try_get_metadata(10, metadata) || metadata.counter != 2 || metadata.length != 4 || metadata.sequence != 2 || metadata.content_hash != frame.content_hash) {
        return fail("DMX universe metadata did not reflect latest write");
    }

    uint8_t partial[2] = {9, 10};
    cache.write_frame(10, partial, 2, 3, 300);
    if (!cache.try_get_frame(10, frame)) {
        return fail("Expected cached DMX frame after partial write");
    }
    if (frame.length != 4 || frame.data[0] != 9 || frame.data[1] != 10 || frame.data[2] != 7 ||
        frame.data[3] != 8 || frame.counter != 3) {
        return fail("Short DMX frame did not preserve previously received higher channel slots");
    }

    std::atomic<bool> running {true};
    std::thread writer([&cache, &running]() {
        uint8_t data[8] = {0};
        for (int iteration = 0; iteration < 2000; ++iteration) {
            data[0] = static_cast<uint8_t>(iteration & 0xff);
            cache.write_frame(static_cast<uint16_t>(iteration % 64), data, 8, static_cast<uint8_t>((iteration % 255) + 1), 1000 + iteration);
        }
        running.store(false);
    });

    while (running.load()) {
        peranet::DmxFrame local_frame;
        for (uint16_t universe = 0; universe < 64; ++universe) {
            cache.try_get_frame(universe, local_frame);
        }
        cache.get_active_universes(5000, 5000);
    }
    writer.join();

    if (cache.get_active_slot_count() == 0 || cache.get_approximate_cache_bytes() == 0) {
        return fail("Cache slot metrics were not updated");
    }
    return 0;
}


// Verifies Art-Net can start after another reusable socket has already bound the endpoint.
int test_receiver_starts_after_existing_reusable_bind() {
    peranet::SocketSystemInitializer socket_initializer;
    if (!socket_initializer.is_valid()) {
        return fail("Socket subsystem failed to initialize for reusable bind test");
    }

    peranet::SocketHandle existing_socket;
#ifdef _WIN32
    existing_socket = static_cast<peranet::SocketHandle>(INVALID_SOCKET);
#else
    existing_socket = -1;
#endif
    uint16_t port = 0;
    std::string error_message;
    if (!create_reusable_bound_socket(existing_socket, port, error_message)) {
        return fail(error_message.c_str());
    }

    peranet::ArtNetReceiver receiver;
    receiver.set_monitor_capture_enabled(true);
    if (!receiver.start("127.0.0.1", port)) {
        const std::string receiver_error = receiver.get_last_error();
        peranet::close_socket(existing_socket);
        return fail(("Receiver failed to share reusable UDP endpoint: " + receiver_error).c_str());
    }

    std::vector<uint8_t> packet = make_artdmx_packet(4, 7, 0, 6);
    if (!send_udp_packets(port, {packet})) {
        receiver.stop();
        peranet::close_socket(existing_socket);
        return fail("Failed to send packet to shared Art-Net receiver");
    }
    if (!wait_for_counter(receiver, 7, 1)) {
        receiver.stop();
        peranet::close_socket(existing_socket);
        return fail("Receiver did not parse packet on shared UDP endpoint");
    }

    receiver.stop();
    if (!receiver.start("127.0.0.1", port)) {
        const std::string receiver_error = receiver.get_last_error();
        peranet::close_socket(existing_socket);
        return fail(("Receiver failed to restart on shared UDP endpoint: " + receiver_error).c_str());
    }

    std::vector<uint8_t> restart_packet = make_artdmx_packet(5, 8, 0, 6);
    if (!send_udp_packets(port, {restart_packet})) {
        receiver.stop();
        peranet::close_socket(existing_socket);
        return fail("Failed to send packet after shared receiver restart");
    }
    if (!wait_for_counter(receiver, 8, 1)) {
        receiver.stop();
        peranet::close_socket(existing_socket);
        return fail("Receiver did not parse packet after shared UDP restart");
    }

    receiver.stop();
    peranet::close_socket(existing_socket);
    return 0;
}

// Verifies receiver burst draining and latest-wins sequence handling through UDP.
int test_receiver_sequence() {
    peranet::ArtNetReceiver receiver;
    receiver.set_monitor_capture_enabled(true);
    constexpr uint16_t kPort = 46454;
    if (!receiver.start("127.0.0.1", kPort)) {
        return fail("Failed to start Art-Net receiver test socket");
    }

    std::this_thread::sleep_for(std::chrono::milliseconds(50));

    std::vector<uint8_t> seq_1 = make_artdmx_packet(1, 3, 0, 4);
    std::vector<uint8_t> seq_2 = make_artdmx_packet(2, 3, 0, 4);
    std::vector<uint8_t> seq_old = make_artdmx_packet(1, 3, 0, 4);
    std::vector<uint8_t> seq_disabled = make_artdmx_packet(0, 3, 0, 4);
    if (!send_udp_packets(kPort, {seq_1, seq_2, seq_old, seq_disabled})) {
        receiver.stop();
        return fail("Failed to send UDP ArtDmx test packets");
    }

    if (!wait_for_accepted(receiver, 3)) {
        receiver.stop();
        return fail("Receiver did not accept expected latest-wins packets");
    }

    const peranet::ReceiverStats stats = receiver.get_stats(10000000, 10000000);
    receiver.stop();
    if (stats.packets_received < 4 || stats.valid_packets < 4 || stats.accepted_packets != 3 ||
        stats.packets_dropped_out_of_order != 1) {
        return fail("Receiver latest-wins sequence or burst counters did not match expectations");
    }
    return 0;
}

// Verifies optional monitor payload capture remains separate from subscribed scene state.
int test_receiver_monitor_capture() {
    peranet::ArtNetReceiver receiver;
    receiver.set_realtime_subscription(peranet::RealtimeSubscription::build({{1, {0}}}));
    constexpr uint16_t kPort = 46455;
    if (!receiver.start("127.0.0.1", kPort)) return fail("Failed to start monitor capture receiver");
    std::this_thread::sleep_for(std::chrono::milliseconds(20));
    if (!send_udp_packets(kPort, {make_artdmx_packet(0, 5, 0, 4)})) return fail("Failed to send monitor-off packet");
    if (!wait_for_accepted(receiver, 1)) return fail("Monitor-off traffic was not accepted");
    peranet::DmxUniverseMetadata metadata;
    peranet::DmxFrame frame;
    if (!receiver.try_get_metadata(5, metadata) || receiver.try_get_frame(5, frame)) return fail("monitor-off path stored an unrelated payload");
    receiver.set_monitor_capture_enabled(true);
    if (!send_udp_packets(kPort, {make_artdmx_packet(0, 5, 0, 6)})) return fail("Failed to send monitor-on packet");
    if (!wait_for_counter(receiver, 5, 1) || !receiver.try_get_frame(5, frame) || frame.length != 6) return fail("monitor-on path did not capture latest unrelated payload");
    receiver.set_monitor_capture_enabled(false);
    if (!send_udp_packets(kPort, {make_artdmx_packet(0, 5, 0, 8)})) return fail("Failed to send monitor-closed packet");
    if (!wait_for_accepted(receiver, 3)) return fail("Monitor-closed traffic was not accepted");
    if (!receiver.try_get_frame(5, frame) || frame.length != 6) return fail("monitor close did not stop payload capture");
    receiver.set_monitor_capture_enabled(true);
    if (receiver.try_get_frame(5, frame)) return fail("reopened monitor exposed a previous capture generation");
    if (!send_udp_packets(kPort, {make_artdmx_packet(0, 5, 0, 4)}) || !wait_for_counter(receiver, 5, 1) || !receiver.try_get_frame(5, frame) || frame.length != 4)
        return fail("reopened monitor did not wait for a current-session payload");
    receiver.stop();
    return 0;
}

// Verifies a fresh receiver session accepts a restarted sequence from the same UDP endpoint.
int test_receiver_session_reseeds_sequence() {
    peranet::SocketHandle sender = static_cast<peranet::SocketHandle>(::socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP));
    if (is_test_socket_invalid(sender)) return fail("Failed to create persistent sequence sender");
    peranet::ArtNetReceiver receiver;
    receiver.set_monitor_capture_enabled(true);
    receiver.realtime_mailbox().set_subscription(peranet::RealtimeSubscription::build({{9, {0}}}));
    constexpr uint16_t kPort = 46456;
    if (!receiver.start("127.0.0.1", kPort) || !send_udp_packet_from_socket(sender, kPort, make_artdmx_packet(200, 9, 0, 4)) || !wait_for_counter(receiver, 9, 1)) {
        peranet::close_socket(sender);
        return fail("Failed to establish pre-restart ordered stream");
    }
    peranet::Receiver &input = receiver;
    peranet::DmxFrame old;
    peranet::DmxUniverseMetadata metadata;
    if (!input.try_get_metadata(9, metadata) || !metadata.source ||
        !input.realtime_mailbox().held(9, old) || old.source != metadata.source)
        return fail("Source identity did not reach both paths");
    if (input.get_stats(metadata.last_rx_us, 0).active_universes != std::vector<uint16_t>{9} ||
        !input.get_stats(metadata.last_rx_us + 1, 0).active_universes.empty())
        return fail("Activity window boundary was not respected");
    if (!input.start({"127.0.0.1", kPort}) || !input.try_get_frame(9, old) || old.source != metadata.source)
        return fail("Idempotent start lost the live monitor frame");
    if (!input.start({"127.0.0.1", kPort + 1}) || input.try_get_frame(9, old) ||
        input.try_get_metadata(9, metadata) || input.realtime_mailbox().held(9, old) ||
        input.realtime_mailbox().pending_dirty_count() || input.get_stats(0,0).last_packet_us)
        return fail("Reconfiguration exposed stale input");
    receiver.stop();
    if (!receiver.start("127.0.0.1", kPort) || !send_udp_packet_from_socket(sender, kPort, make_artdmx_packet(199, 9, 0, 4)) || !wait_for_counter(receiver, 9, 2)) {
        receiver.stop();
        peranet::close_socket(sender);
        return fail("Receiver restart did not reseed same-endpoint sequence");
    }
    receiver.stop();
    peranet::close_socket(sender);
    return 0;
}

// Verifies bounded monitor pressure degrades diagnostics while preserving the scene mailbox.
int test_monitor_capture_budget_preserves_scene() {
    peranet::ArtNetReceiver receiver;
    receiver.set_realtime_subscription(peranet::RealtimeSubscription::build({{1, {0}}}));
    receiver.set_monitor_capture_enabled(true);
    constexpr uint16_t kPort = 46457;
    if (!receiver.start("127.0.0.1", kPort)) return fail("Failed to start monitor pressure receiver");
    std::vector<std::vector<uint8_t>> packets;
    for (uint16_t universe = 20; universe < 420; ++universe) packets.push_back(make_artdmx_packet(0, static_cast<uint8_t>(universe & 0xffU), static_cast<uint8_t>((universe >> 8U) & 0x7fU), 512));
    packets.push_back(make_artdmx_packet(0, 1, 0, 512));
    if (!send_udp_packets(kPort, packets, false)) return fail("Failed to send monitor pressure burst");
    if (!wait_for_accepted(receiver, packets.size())) return fail("Monitor pressure interrupted scene acceptance");
    const auto stats = receiver.get_stats(10000000, 10000000);
    const std::vector<peranet::DmxFrame> scene_frames = receiver.realtime_mailbox().consume_dirty_frames();
    receiver.stop();
    if (scene_frames.size() != 1 || scene_frames.front().universe_id != 1) return fail("monitor pressure changed scene mailbox correctness");
    if (stats.monitor_payload_skipped_budget == 0 || stats.monitor_payload_captures >= stats.accepted_packets) return fail("monitor pressure did not degrade diagnostic capture");
    if (stats.drain_wake_count == 0 || stats.max_datagrams_drained_per_wake == 0) return fail("truthful drain counters were not recorded");
    return 0;
}

} // namespace

// Runs DMX parser and universe cache tests.
int main() {
    if (const int rc = test_parser(); rc != 0) {
        return rc;
    }
    if (const int rc = test_universe_cache(); rc != 0) {
        return rc;
    }
    if (const int rc = test_receiver_sequence(); rc != 0) {
        return rc;
    }
    if (const int rc = test_receiver_starts_after_existing_reusable_bind(); rc != 0) {
        return rc;
    }
    if (const int rc = test_receiver_monitor_capture(); rc != 0) {
        return rc;
    }
    if (const int rc = test_receiver_session_reseeds_sequence(); rc != 0) {
        return rc;
    }
    if (const int rc = test_monitor_capture_budget_preserves_scene(); rc != 0) {
        return rc;
    }
    return 0;
}
