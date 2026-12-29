# PeraNet

PeraNet is a C++17 library for receiving live DMX. It includes Art-Net and sACN
receivers. The module uses the repository's [GPL license](../../LICENSE.txt). It
depends on the standard library, threads and OS sockets. Windows links Winsock,
Linux and macOS use POSIX sockets. No engine, GUI toolkit, fixture model, SDK or
project file format is required.

## Build and test

Run from the repository root with CMake 3.21 or newer.

```sh
cmake -S native/peranet -B /tmp/peranet -DCMAKE_BUILD_TYPE=Debug -DBUILD_TESTING=ON
cmake --build /tmp/peranet --config Debug
ctest --test-dir /tmp/peranet -C Debug --output-on-failure
```

A host can use `add_subdirectory(path/to/peranet)` and
`target_link_libraries(my_target PRIVATE PeraNet)`. Include only headers under
`include/peranet`. The two existing CTest names retain their Peraviz prefix for
CI inventory compatibility. The third suite uses a scalar test adapter with no
packet format.

## Consumer contract

```cpp
#include <peranet/receiver.h>

// Set up on the consuming thread. Handle a failed bind before starting the pump.
auto input = peranet::make_artnet_receiver();
input->set_realtime_subscription(peranet::RealtimeSubscription::build({
    {0, {0, 1}}, {17, {511}}
}));
if (!input->start({"0.0.0.0", 6454})) {
    report_error(input->get_last_error());
    return;
}
// Repeat at application cadence.
for (const auto &frame : input->realtime_mailbox().consume_dirty_frames())
    apply(frame.universe_id, frame.data.data(), frame.length);
input->stop();
```

- `Receiver::protocol()` identifies the adapter. `NetworkConfig` carries a local
  bind address and port. Port zero selects the adapter default. Keep control
  calls, subscription changes and consumption serialized on one owner thread.
  Identical starts are idempotent. Changing the endpoint stops the previous
  session before binding. Bind failure leaves the receiver stopped.
- `UniverseRange::map` checks signed offset arithmetic before narrowing. A mailbox
  key is a 16-bit delivery ID. Each adapter publishes wire IDs directly.
  A host maps its logical patch into that domain once. Slot masks use indices
  0 through 511. The library has no MVR origin or default offset.
- `RealtimeSubscription` combines duplicate interests. Empty masks do not
  subscribe. Call the receiver's subscription method so adapters can reconcile
  network memberships. A mutex publishes the immutable snapshot together with
  slot and dirty-token ownership. Allocation occurs on setup for subscribed
  slots and on first observation for adapter metadata.
- `DmxFrame` owns its bytes. Only subscribed offsets are guaranteed current on
  the scene path. Unchanged relevant data updates sequence, source and time
  without copying the payload. The first accepted packet initializes even a
  zero state. Missing scene slots compare as zero. Each dirty ID delivers its
  latest state once. `held_states()` supports setup replay without consuming
  dirty data. Ordinary subscription replacement invalidates a held snapshot
  when the mask grows.
- Activation uses `set_activation_subscription()` to preserve pending data for
  continuously subscribed consumers and mark the order boundary atomically.
  Watched universes publish the first subsequent packet even if unchanged and
  report length changes. Compare `accepted_order` within `accepted_session`.
  Never combine partial inputs across sessions or count replay as fresh input.
- `last_rx_us` uses steady-clock microseconds. Sequence is adapter metadata.
  `SourceId` is opaque within a receiver. The Art-Net adapter packs host-order
  IPv4 and UDP port into it. Optional IPv4/port fields in `DmxUniverseMetadata`
  serve the existing monitor. No endpoint strings are formatted on reception.
- `get_stats(now_us, active_window_us)` reports activity and lifetime counters.
  `try_get_metadata` uses cheap accepted-packet records. Enable optional
  `try_get_frame` snapshots with `set_monitor_capture_enabled(true)`. Monitor
  frames retain the preceding tail after a short packet within a capture.
  Closing freezes capture. Reopening starts a new generation.
- Stop signals and joins the worker before closing its socket (10 ms readiness
  timeout), clears activity and pending/held data, invalidates monitor capture
  and retains interests and monitor preference. Ordered state resets at start.
  Counters can span starts. Already consumed frames belong to the host.

## Adapter boundary

`src/udp_socket.*` and `dmx_platform.*` encapsulate IPv4 I/O. The parser borrows
the datagram until the next receive. The sequence tracker owns endpoint changes
and ordering. The adapter records metadata, publishes one resolved state to the
mailbox, then optionally spends monitor budget. The two private diagnostic
caches use Art-Net bounds. The common mailbox and subscription have no such
limit. See the [packet audit and compatibility policy](../../docs/realtime-dmx-runtime.md).

For another adapter, implement `Receiver` and supply a typed factory. Keep SDK
handles, callback lifetimes, interface selection, joins, synchronization, source
expiry, arbitration and full source identities private. An adapter may assign
compact IDs to larger identities. Resolve sources before publishing. Quiesce
callbacks before resetting the mailbox. Separate receivers own separate
mailboxes. There is no implicit cross-protocol merge.

For [sACN](../../docs/sacn.md), call `make_sacn_receiver()`, subscribe to
universes 1–63999 and pass the multicast interface IPv4 address and UDP port
5568. The listener binds wildcard for unicast and group delivery. The worker
compares immutable subscription snapshots after each wake or 10 ms timeout,
including direct activation changes. A recomputed fallback has order zero.
Use the diagnostic CID for cross-universe identity. Compact source handles
identify a single stream lifetime. The independent socket test uses multicast
loopback and UDP 46531. There is no transmission or management API.

A future Perastage host can link the same target, compile its own interests and
consume snapshots on its own scheduler. It need not link Peraviz, call Godot or
expose wxWidgets to the library. Keep project mapping and UI in the host.
