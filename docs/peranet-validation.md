# PeraNet foundation validation

## Scope and audit

Before extraction, the extension and multiple test targets compiled their own
copies of the transport, ArtDmx parser, sequence tracker and mailbox under
`native/src/dmx`. The Godot wrapper constructed the concrete receiver.
The subscription reserved masks for 32,768 universes and the mailbox reserved a
fixed token ring and a dense slot index. The address parser admitted a reserved
bit that could overrun the metadata table. Stop retired only the scene mailbox.

The [PeraNet target](../native/peranet/README.md) now owns those transport and
delivery components, compact metadata, diagnostic cache and capture budget.
The application sees a receiver interface and one mailbox. Fixture compilation,
Auto Span, activation, visual submission and renderer ownership stay in Peraviz.
The production pump supports asynchronous and serial evaluation. The standalone
coordinator remains useful for native tests. Legacy binding fields and ArtDmx
statistic names remain compatibility surfaces. Monitor capture and the direct
Godot submit method are outside production scene delivery. The unused
string-formatting UDP receive overload was removed.

See [realtime DMX](realtime-dmx-runtime.md) for wire policy, the specification
audit and explicit compatibility differences.

## Checks

Linux x86-64, GCC 14, CMake Debug, Godot 4.7.1 headless.

- Before editing, the five existing DMX, Art-Net and visual runtime CTests passed.
  The original benchmark commands also ran with monitoring off and on.
- Standalone CMake build of `native/peranet` passed three suites, each repeated
  five times. Coverage includes malformed packets, ordered wrap, changed sources,
  generation replacement, zero initialization, short payloads, stale session
  state, rebind, loopback and a scalar adapter at IDs 32768 and 63999.
  A sequence test previously waited on lossy monitor captures. Under compiler
  load that timed out. It now waits on accepted packets and checks exact
  rejection counts. Separate monitor tests still check capture and loss.
- The extension and all 17 native CTests passed, including explicit breaks,
  ordered multi-byte sources, negative, zero and positive offsets, invalid
  boundaries, Auto Span, activation and the dirty mailbox soak.
- The extension registered seven expected classes. All 64 GDScript tests passed.
  The live UDP Auto Span and PVZ round-trip test checked
  `production_raw_bridge_bytes == 0`. That property is a contract constant.
  Code inspection also confirmed native submission with no GDScript payload
  in the production pump.
- Both architecture and file-size checks passed with existing size warnings.
  The retained local godot-cpp profile needed RenderingServer, MeshInstance3D
  and Light3D to compile existing presentation sources. No project dependency
  or engine version changed.

## Measurements

The retained build predated parts of the checkout. For comparison, the original
source at `4f7761b` was rebuilt separately against the same dependencies.
Both test executables dispatch benchmark flags before unrelated regression
suites to isolate process costs. The workload and counters are unchanged.
Run the [native harness](realtime-dmx-runtime.md#advisory-load-harness) with
both monitor settings. Each row gives the median of 11 alternating runs per
version on the same two Linux CPUs. CPU is process user plus system time,
including setup and sending. RSS is peak resident memory from wait4.
The timing columns give p50 and p95 in microseconds. Arrows run from the
original build to PeraNet.

| Workload | Monitor | p50 µs | p95 µs | CPU ms | RSS KiB |
| --- | --- | ---: | ---: | ---: | ---: |
| 1 patched | Off | 3 → 1 | 10 → 4 | 178.1 → 54.8 | 8272 → 5184 |
| 1 patched | On | 4 → 1 | 13 → 7 | 172.8 → 67.7 | 8304 → 5188 |
| 256 patched | Off | 4 → 1 | 11 → 6 | 168.9 → 84.7 | 9336 → 6460 |
| 256 patched | On | 3 → 1 | 8 → 4 | 192.5 → 74.2 | 9328 → 6412 |
| 4096 patched | Off | 1 → 1 | 3 → 2 | 268.3 → 219.2 | 24316 → 21980 |
| 4096 patched | On | 1 → 1 | 3 → 2 | 225.3 → 238.2 | 24360 → 21956 |
| UDP loopback | Off | 1211 → 1132 | 1517 → 1428 | 196.1 → 182.6 | 8568 → 5692 |
| UDP loopback | On | 1194 → 1125 | 1623 → 1471 | 164.8 → 171.0 | 8696 → 5820 |

Synthetic rows measure pump time over 100 iterations. The first two patch sizes
use 2000 unrelated packets and 1000 relevant changes per iteration. Both builds
recorded 100100 relevant packets including unchanged probes, 200000 irrelevant,
99900 coalesced updates and 100 deliveries. Enabled monitoring captured 200 and
skipped 199800 unrelated payloads. The 4096 case uses 100 changes and no
unrelated traffic, with 9900 coalesced updates and 100 deliveries. This synthetic
monitor samples only unrelated traffic.

UDP measures age of the latest relevant receipt at native submission, including
the harness polling delay. All 44 runs accepted all 22000 packets over 20
iterations, with 2000 relevant, 20000 unrelated and 1980 coalesced. Median
diagnostic captures with monitoring enabled were 99 before and 106 after.

## Latency investigation and limits

The initial five alternating runs showed substantial scheduler variation.
Follow-up measurements prompted two changes. A held slot now borrows its
immutable mask for the subscription lifetime and clears only a shortened
payload's old tail. Active-universe queries read timestamps under one shared
lock instead of acquiring a lock and reconstructing metadata for every ID.
The synthetic rows above measure the final mailbox. Only UDP uses the
subsequently revised network activity query. The 17 CTests, standalone suites
and six focused Godot tests (Auto Span/PVZ, cross-universe color, DMX gobo
controls, native setup, project loading and realtime stability) passed again
after the last optimization.

A longer check alternated seven runs per version with 100 UDP iterations.
All 28 runs accepted 110000 datagrams and coalesced 9900 updates each.

| Monitor | p50 µs | p95 µs | CPU ms | RSS KiB |
| --- | ---: | ---: | ---: | ---: |
| Off | 406 → 1129 | 1810 → 1481 | 1021.0 → 1075.4 | 8768 → 5756 |
| On | 1052 → 1128 | 1799 → 1591 | 902.6 → 922.9 | 9072 → 6204 |

The higher long-run median with monitoring off merits caution. The harness
checks the datagram count and sleeps 1 ms when the worker is behind. It can
therefore measure a full polling interval even when the last packet arrived
just after a check. In a separate diagnostic build of each harness with a
50 µs sleep and the same long workload, off p50/p95 changed from 100/611 to
161/269 µs and on from 245/952 to 162/487 µs. This shows polling sensitivity.
It does not exclude a smaller median regression. The checked-in interval is
unchanged. CPU results include small increases in some scenarios. No uniform
speedup or latency guarantee follows from these Linux Debug measurements.

The validation did not cover Windows, macOS, physical consoles, external
broadcast networks or GPU display latency. Only the supplied Art-Net revision
was reviewed. Confirm the current ESTA E1.31 edition and test source arbitration
and interface-specific multicast membership before adding sACN.
