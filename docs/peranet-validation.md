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

## Checks against main at d624073

Linux x86-64, GCC 14, CMake Debug, Godot 4.8 stable headless, godot-cpp
`7d69bf214ce5f4bd2a75ce9047f606bdd536e679` as pinned by main.

- The unmodified visual runtime test executable passed on main. The two
  builds matched across all 30 activation cases (100, 500 and 1000 fixtures,
  five active fractions, moving and static input). Compared fields include
  universe and slot counts, active consumers and visual bytes per frame.
  Both runs checked scheduled evaluations and idle output.
- Added activation coverage at delivery IDs 11 and 63999. A short packet,
  replay or stale partial input across a receiver restart cannot complete
  readiness. Pending updates survive for consumers that stay active.
- Standalone CMake build of `native/peranet` passed three suites, each repeated
  five times. Coverage includes malformed packets, ordered wrap, changed sources,
  generation replacement, zero initialization, short payloads, stale session
  state, rebind, loopback and a scalar adapter at IDs 32768 and 63999.
  A sequence test previously waited on lossy monitor captures. Under compiler
  load that timed out. It now waits on accepted packets and checks exact
  rejection counts. Separate monitor tests still check capture and loss.
- The extension and all 20 native CTests passed, including explicit breaks,
  ordered multi-byte sources, negative, zero and positive offsets, invalid
  boundaries, Auto Span, activation and the dirty mailbox soak.
- The extension registered seven expected classes. All 80 GDScript tests passed.
  A separate clean-cache import, normal startup, presentation lifecycle,
  command-line mode matrix and deliberate failure checks passed.
  The live UDP Auto Span and PVZ round-trip test checked
  `production_raw_bridge_bytes == 0`. That property is a contract constant.
  Code inspection also confirmed native submission with no GDScript payload
  in the production pump.
- Both architecture and file-size checks passed with existing size warnings.
  The retained local godot-cpp profile needed RenderingServer, MeshInstance3D
  and Light3D to compile existing presentation sources. No project dependency
  or engine version changed.

## Measurements

The source at `d624073` was rebuilt separately against the same dependencies.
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
| 1 patched | Off | 3 → 1 | 11 → 6 | 152.5 → 50.6 | 8560 → 5628 |
| 1 patched | On | 3 → 1 | 10 → 6 | 151.4 → 73.1 | 8552 → 5532 |
| 256 patched | Off | 3 → 2 | 6 → 4 | 155.1 → 67.8 | 9720 → 6596 |
| 256 patched | On | 3 → 2 | 7 → 6 | 177.3 → 83.8 | 9696 → 6680 |
| 4096 patched | Off | 1 → 1 | 4 → 2 | 266.2 → 214.8 | 26316 → 23988 |
| 4096 patched | On | 1 → 1 | 3 → 2 | 253.2 → 248.5 | 26328 → 23956 |
| UDP loopback | Off | 425 → 254 | 1394 → 1242 | 178.4 → 171.1 | 8944 → 5908 |
| UDP loopback | On | 178 → 958 | 1360 → 1345 | 173.4 → 181.2 | 9072 → 6028 |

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
diagnostic captures with monitoring enabled were 107 before and 111 after.

## Latency investigation and limits

The longer check alternated 15 runs per version and monitor setting with 100
UDP iterations. All 60 runs accepted 110000 datagrams and coalesced 9900
updates each. Peak RSS and p95 fell, but the median age increased in both
modes. Short-run CPU with monitoring enabled also increased by 7.8 ms.

| Monitor | p50 µs | p95 µs | CPU ms | RSS KiB |
| --- | ---: | ---: | ---: | ---: |
| Off | 310 → 783 | 1522 → 1451 | 985.4 → 937.2 | 8936 → 5924 |
| On | 322 → 599 | 1583 → 1326 | 912.3 → 888.2 | 9432 → 6428 |

The harness polls the received count and sleeps 1 ms when behind. Receipt
precedes mailbox publication. A packet arriving just after the check can wait
a full interval. Individual monitor-off p50 values ranged from 87 to 853 µs
on main and 47 to 1137 µs on the branch.

A temporary 50 µs polling experiment with the same 400 attempts shortened
the nominal wait budget from 400 to 20 ms. One monitored branch run exited
without results after 27 completed runs. The wrapper did not preserve the
failure code, so the cause is unknown. A second diagnostic used 8000 attempts
at 50 µs and waited for acceptance after mailbox publication in both builds.
All 36 long runs (nine per setting and version) accepted every packet.
Off p50/p95 changed from 249/596 to 161/383 µs and on from 251/458 to
160/294 µs. These diagnostic changes were confined to temporary copies.
The result is sensitive to measurement conditions. A live latency regression
cannot be ruled out from the Debug loopback data alone.

The validation did not cover Windows, macOS, physical consoles, external
broadcast networks or GPU display latency. Only the supplied Art-Net revision
was reviewed. Confirm the current ESTA E1.31 edition and test source arbitration
and interface-specific multicast membership before adding sACN.
