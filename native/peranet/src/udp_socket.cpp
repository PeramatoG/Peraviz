#include "udp_socket.h"

#include <cstring>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/select.h>
#include <sys/socket.h>
#endif

namespace peranet {
namespace {

// Returns true when the socket handle is not valid.
bool is_invalid_socket(SocketHandle socket_handle) {
#ifdef _WIN32
    return socket_handle == static_cast<SocketHandle>(INVALID_SOCKET);
#else
    return socket_handle < 0;
#endif
}

} // namespace

// Constructs a UDP socket wrapper in the closed state.
UdpSocket::~UdpSocket() {
    close();
}

// Opens a UDP socket, applies pre-bind options, and binds it to the requested endpoint.
bool UdpSocket::open_and_bind(const std::string &bind_ip, uint16_t port, const UdpSocketBindOptions &options, std::string &error_message) {
    close();

    const SocketHandle handle = ::socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (is_invalid_socket(handle)) {
        error_message = "Failed to create UDP socket. Error=" + std::to_string(get_last_socket_error());
        return false;
    }
    socket_handle_ = handle;

    if (options.reuse_address && !set_reuse_address(true, error_message)) {
        if (error_message.empty()) {
            error_message = "Failed to apply UDP socket address reuse before bind";
        }
        close();
        return false;
    }

    sockaddr_in address {};
    address.sin_family = AF_INET;
    address.sin_port = htons(port);
    if (bind_ip.empty() || bind_ip == "0.0.0.0") {
        address.sin_addr.s_addr = htonl(INADDR_ANY);
    } else if (inet_pton(AF_INET, bind_ip.c_str(), &address.sin_addr) != 1) {
        error_message = "Invalid bind IPv4 address: " + bind_ip;
        close();
        return false;
    }

    if (::bind(socket_handle_, reinterpret_cast<sockaddr *>(&address), sizeof(address)) != 0) {
        const int error_code = get_last_socket_error();
        error_message = "Failed to bind UDP socket on " + bind_ip + ":" + std::to_string(port) +
                        ". Error=" + std::to_string(error_code);
        const std::string error_detail = describe_socket_error(error_code);
        if (!error_detail.empty()) {
            error_message += " (" + error_detail + ")";
        }
        close();
        return false;
    }

    return true;
}

// A wildcard listener receives unicast and groups joined on the selected interface.
bool UdpSocket::membership(uint32_t group, const std::string &local, bool join, std::string &error) {
    ip_mreq request{};
    request.imr_multiaddr.s_addr = htonl(group);
    if (inet_pton(AF_INET, local.c_str(), &request.imr_interface) != 1) {
        error = "Invalid multicast interface " + local;
        return false;
    }
    if (setsockopt(socket_handle_, IPPROTO_IP, join ? IP_ADD_MEMBERSHIP : IP_DROP_MEMBERSHIP,
                   reinterpret_cast<const char *>(&request), sizeof(request)) == 0) return true;
    error = std::string(join ? "Join" : "Leave") + " on " + local + " failed: " + describe_socket_error(get_last_socket_error());
    return false;
}

// Closes the UDP socket and resets wrapper state.
void UdpSocket::close() {
    if (is_invalid_socket(socket_handle_)) {
        return;
    }
    close_socket(socket_handle_);
#ifdef _WIN32
    socket_handle_ = static_cast<SocketHandle>(INVALID_SOCKET);
#else
    socket_handle_ = -1;
#endif
}

// Returns whether the UDP socket is currently open.
bool UdpSocket::is_open() const {
    return !is_invalid_socket(socket_handle_);
}

// Configures non-blocking mode for the UDP socket.
bool UdpSocket::set_non_blocking(bool enabled, std::string &error_message) {
    if (!is_open()) {
        error_message = "Socket is not open";
        return false;
    }
    return set_socket_non_blocking(socket_handle_, enabled, error_message);
}

// Sets the UDP socket receive buffer size.
bool UdpSocket::set_receive_buffer(int bytes, std::string &error_message) {
    if (!is_open()) {
        error_message = "Socket is not open";
        return false;
    }
    return set_socket_receive_buffer(socket_handle_, bytes, error_message);
}

// Sets SO_REUSEADDR on the UDP socket.
bool UdpSocket::set_reuse_address(bool enabled, std::string &error_message) {
    if (!is_open()) {
        error_message = "Socket is not open";
        return false;
    }
    return set_socket_reuse_address(socket_handle_, enabled, error_message);
}

// Waits until the socket becomes readable or timeout expires.
bool UdpSocket::wait_readable(int timeout_ms, std::string &error_message) const {
    if (!is_open()) {
        error_message = "Socket is not open";
        return false;
    }

    fd_set read_set;
    FD_ZERO(&read_set);
    FD_SET(socket_handle_, &read_set);

    timeval timeout {};
    timeout.tv_sec = timeout_ms / 1000;
    timeout.tv_usec = (timeout_ms % 1000) * 1000;

    const int result = select(static_cast<int>(socket_handle_ + 1), &read_set, nullptr, nullptr, &timeout);
    if (result < 0) {
        error_message = "select() failed. Error=" + std::to_string(get_last_socket_error());
        return false;
    }
    return result > 0 && FD_ISSET(socket_handle_, &read_set);
}

// Receives one datagram and returns a compact numeric IPv4 endpoint for hot-path callers.
int UdpSocket::recv_from(uint8_t *buffer, size_t buffer_size, UdpSenderEndpoint &sender, std::string &error_message) const {
    if (!is_open()) {
        error_message = "Socket is not open";
        return -1;
    }
    sockaddr_in sender_address {};
#ifdef _WIN32
    int sender_address_size = sizeof(sender_address);
#else
    socklen_t sender_address_size = sizeof(sender_address);
#endif
    const int bytes_read = recvfrom(socket_handle_,
#ifdef _WIN32
                                    reinterpret_cast<char *>(buffer),
#else
                                    buffer,
#endif
                                    static_cast<int>(buffer_size), 0,
                                    reinterpret_cast<sockaddr *>(&sender_address), &sender_address_size);
    if (bytes_read < 0) {
        const int error = get_last_socket_error();
        if (is_would_block_error(error)) return 0;
        error_message = "recvfrom() failed. Error=" + std::to_string(error);
        return -1;
    }
    sender.ipv4 = ntohl(sender_address.sin_addr.s_addr);
    sender.port = ntohs(sender_address.sin_port);
    return bytes_read;
}

} // namespace peranet
