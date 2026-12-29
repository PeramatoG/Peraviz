# Realtime DMX runtime

## Standards and compatibility

Art-Net™ Designed by and Copyright Artistic Licence

Reviewed the supplied [Artistic Licence Art-Net 4 specification](https://art-net.org.uk/downloads/art-net.pdf),
protocol release V1.4, **document revision 1.4dp, 23 October 2025**. See the
revision notes on p. 4, addressing on pp. 8–9, OpCodes and ArtDmx on pp. 62–66.
This identifies the copy consulted. No certification or latest-edition claim is made.

| Topic | Specification | PeraNet Art-Net input |
| --- | --- | --- |
| Envelope | UDP 0x1936, eight-byte null-terminated Art-Net ID, little-endian OpOutput 0x5000, big-endian revision 14 | Default 6454, configurable local port, accepts arbitrary sender ports and revisions ≥14. Checks the 18-byte header before reading fields. |
| Port-Address | SubUni low byte and seven Net bits. Revision DP deprecates zero and lists 1–32767. | Accepts 0–32767 for existing consoles and projects. Rejects bit 15 before indexing caches. The old parser could pass that bit to an unchecked metadata array. |
| Length | Big-endian count, recommended even 2–512 | Preserves zero and odd lengths and caps oversized declarations at 512. Requires the entire effective payload. Trailing bytes are ignored. Missing scene values compare as zero. Monitor snapshots retain their previous tail within a capture. |
| Delivery | Controllers unicast to advertised subscribers | Passive IPv4 reception also accepts broadcast delivered by the OS. Internal interests do not advertise subscriptions. No discovery, output, identity, OEM or manufacturer changes. |
| Conflicts | Different IP addresses or Physical inputs can conflict. The document describes error handling or two-source HTP/LTP merge and timeout. | Latest accepted IPv4/UDP endpoint wins per universe. Physical is ignored. No automatic merge, timeout, ArtSync or cross-protocol arbitration. |

The ArtDmx sequence field uses `0x00` to disable sequence ordering. Ordered values use `0x01` through `0xff`, including `0xff -> 0x01` wrap.

Peraviz applies an additional bounded latest-source policy: sequence zero accepts the packet and clears the ordered baseline, so the next non-zero value establishes a new baseline. A numeric IPv4/UDP source change and every fresh receiver start also reseed tracking. For an established ordered stream, forward cycle distances 1–127 are accepted; duplicates and distances 128–254 are rejected as stale. This half-cycle ambiguity policy is a Peraviz operational choice, not a normative Art-Net rule.

## Patch and wire domains

Select Art-Net or [sACN](sacn.md) in DMX connection. Changing protocol
or interface stops the adapter, replaces the mailbox and rebuilds the native
scene, retiring asynchronous work before reception resumes. Prepared cache
reuse requires matching protocol, offset and Auto Span policy. sACN uses
1–63999 and an independent zero-default offset. Art-Net remains the default.

For Art-Net, the setup policy in
`native/src/dmx/input_mapping.h` maps each one-based MVR universe to a
delivery ID using the signed project offset. MVR 1 with offsets −1, 0 and +3
maps to 0, 1 and 4 respectively. MVR 1 with −2 fails. MVR 32768 with −1
maps to 32767 but cannot continue into another universe. The mapper checks
the base and continuation before narrowing. Neither receive nor replay adds
the offset again. The existing PVZ field and UI limits are unchanged.

Each GDTF break resolves its own MVR break first. For an authored start slot
and ordered byte offset (both one-based), subtract two from their sum.
The remainder modulo 512 is the zero-based slot. Only eligible
[Auto Span](dmx-auto-span.md) routing admits a continuation. Strict fallback
retains complete available controls. Unsupported mappings produce
`PVZ-GDTF-DMX-PATCH-UNSUPPORTED` with a fixture and reason. Legacy binding
diagnostics report an unbound fixture. MVR/GDTF records remain unchanged.

## Activation and freshness

[Scene object activation](scene-activation-and-runtime-suspension.md) narrows active input interests.
Each accepted subscribed packet advances a monotonic order under the mailbox lock.
Activation replaces the mask and records the boundary in the same critical section.
Continuously subscribed consumers keep their pending dirty updates. A watched
universe publishes its first post-boundary packet even with unchanged values,
and changes in length are significant until readiness completes. Replayed
snapshots cannot prove freshness. The runtime uses the packet order and session
to prevent short packets or partial data from different sessions from completing
reactivation. The same identities travel through serial and asynchronous submission.

## Production scene path

[PeraNet](../native/peranet/README.md) owns UDP, ArtDmx decoding, source
selection, monitoring and the single delivery mailbox. Peraviz owns fixture
interpretation, interest compilation, native evaluation and presentation.

The native visual runtime derives universe and relevant-offset interests from installed `CompiledRuntimeScene` source programs. The receiver installs an immutable `RealtimeSubscription` under the mailbox mutex. An 8 KiB membership bitset covers all 16-bit IDs. Only subscribed IDs need a 512-bit mask and a held slot.

The Art-Net worker records compact metadata for every accepted packet without copying or hashing its payload. Unsubscribed universes stop there. Subscribed packets compare relevant slots only and update `RealtimeUniverseMailbox`, which retains at most one held snapshot and one dirty state per universe. The first valid subscribed payload, including an all-zero payload, initializes state. Bursts overwrite the held snapshot and increment the coalescing counter.

A clean-to-dirty transition appends one generation-tagged universe token to a ring sized to the current subscription. Further changes overwrite held state without appending another token. The main-thread coordinator drains only queued tokens, snapshots held data, and clears token ownership under the same short mutex used by publish. A publish before the snapshot is coalesced into that delivery; a publish after it receives a new token. Subscription replacement increments the generation and retires the ring, so removed or re-added universes cannot resurrect stale tokens. Consumer cost therefore scales with dirty universes rather than all patched universes.

Once per Godot frame, `PeravizDmxReceiver.pump_visual_runtime()` invokes `PeravizVisualRuntime::pump_mailbox`. It submits to the attached native asynchronous presentation pipeline or directly to the serial visual core. The standalone `RealtimeDmxCoordinator` exercises serial submission in native tests and benchmarks. Raw universe payloads do not cross GDExtension into GDScript on the production scene path. Godot receives only the compact sectioned visual frame and mutates cached renderer targets. The removed `get_dirty_universes`, `consume_universe`, and changed-frame compatibility APIs are not production alternatives.

Outside activation, ordinary subscription replacement preserves held snapshots when the new relevant mask is identical or narrower. Adding a newly relevant offset invalidates that universe's held snapshot until a fresh valid DMX payload proves all subscribed values. A semantic runtime rebuild reconfigures the subscription and submits proven held snapshots directly to the new native runtime generation, preserving held Dimmer, immediate Pan/Tilt, Zoom, wheel, and gobo state without requiring a changed console value.

Changing the bind address or port retires the previous session. Stop joins the
producer, clears pending and held scene input, invalidates diagnostics and
resets activity timing. A new start reseeds ordering. Lifetime counters and
compiled interests survive. Previously submitted scene state remains under
the visual runtime’s ownership.

## Technical Monitor isolation

Always-on quick status uses compact metadata only. Opening Technical Monitor starts a fresh payload generation: previous-session payloads immediately become unavailable, and a universe appears only after a packet arrives in the new session. Closing the window disables full-payload capture; traffic received while closed cannot populate the next session.

Scene sequence, metadata, and mailbox work always happens before diagnostics. `MonitorCaptureBudget` permits at most four full cache copies/hashes per socket drain wake and at most one capture per millisecond globally. Further accepted packets increment `monitor_payload_skipped_budget` and continue through cheap metadata/scene processing without diagnostic payload work. The cache is latest-state only and has no packet queue. Under pressure, Technical Monitor fidelity degrades while the receiver continues draining scene traffic.

## Counters and latency

Receiver statistics distinguish received datagrams, valid parsed ArtDmx, accepted ArtDmx, malformed packets, sequence rejection, relevant/irrelevant packets, unchanged relevant packets, mailbox updates/coalescing, dirty states consumed, monitor captures and budget skips, drain wake count, and maximum datagrams drained in one wake. `overload_dropped` remains a deprecated zero-valued UI alias and does not claim packet loss. `frames_written` is a deprecated alias of `valid_artdmx_accepted`.

Three fixed 32-bucket power-of-two histograms report approximate p50/p95/max RX-to-native-submit, native-submit-to-Godot-apply, and direct relevant RX-to-Godot-apply ages. Histograms reset when a receiver session starts; RX-to-apply uses the oldest relevant receive timestamp represented by a consumed update and completes only after renderer mutation. The production raw-universe bridge byte counter is zero by the direct native coordinator contract; diagnostic payload APIs are outside that scene-path counter. Visual-runtime statistics continue to report generated section rows by domain.

## Advisory load harness

See the [PeraNet validation report](peranet-validation.md) for before-and-after measurements and polling sensitivity.

Build native tests, then run:

```bash
native-build/peraviz_native_visual_runtime_tests --benchmark <relevant-universes> <unrelated-universes> <burst> <iterations> <monitor-off|monitor-on>
native-build/peraviz_native_visual_runtime_tests --udp-benchmark <unrelated-packets> <relevant-burst> <iterations> <monitor-off|monitor-on>
```

The harness uses the production subscription, mailbox, coordinator, visual runtime, monitor cache, and capture budget. Correctness assertions verify latest-only bursts, unchanged suppression, one dirty delivery with thousands of patched universes, and monitor degradation. Timings are engineering observations, not CI thresholds.

Observed in the August 2026 Linux container using a release-unspecified local CMake build:

| Scenario | p50 pump | p95 pump | max pump | Relevant / irrelevant | Coalesced | Monitor captured / skipped |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 relevant, 2,000 unrelated, burst 1,000, 100 iterations, monitor off | 1 us | 4 us | 16 us | 100,100 / 200,000 | 99,900 | 0 / 0 |
| 256 relevant, 2,000 unrelated, burst 1,000, 100 iterations, monitor on | 2 us | 38 us | 47 us | 100,100 / 200,000 | 99,900 | 200 / 199,800 |
| 4,096 patched, one dirty per iteration, 100 iterations | 1 us | 3 us | 16 us | 10,100 / 0 | 9,900 | 0 / 0 |

The actual UDP/ArtDmx scenario with 1,000 unrelated datagrams plus a 100-packet relevant burst for 20 iterations received and accepted all 22,000 datagrams in both runs. Monitor-off RX-to-native was 1,243 us p50 / 1,369 us p95 / 1,380 us max; monitor-on was 1,233 us / 1,333 us / 1,995 us and deliberately retained 73 of 22,000 diagnostic payloads. These scheduler-sensitive numbers are advisory; the deterministic assertions require the final relevant state, exact mailbox coalescing, and bounded diagnostic loss, not a latency threshold.

## Current limits

Compiled setup is version 9 and the visual protocol is 2.6. Pan/Tilt remains immediate physical-degree evaluation. GDTF `RealFade` and `RealAcceleration`, native actuator trajectories, and no-new-DMX physical ticking remain deferred. Persistent shutter/strobe presentation samples held native parameters without producing DMX/source evaluations; this does not add actuator ticking. See the [temporal presentation audit](temporal-presentation-performance-audit.md) for ownership, counters and the Windows validation protocol.
