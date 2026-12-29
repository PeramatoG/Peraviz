# sACN input

## Console check

1. Open a patched MVR or PVZ. In Tools → DMX connection choose **sACN · UDP 5568**.
   Choose the local IPv4 address on the console network for multicast. Automatic
   uses the OS route. Loopback is suitable for a virtual console on the same host.
   Unicast listens on all local addresses. Allow inbound UDP 5568 through the firewall.
2. Keep the offset at zero. Enable input and send live null-start-code data for
   universe 1 to the computer's IPv4 address. Change a patched dimmer. Check
   the fixture, source name, CID, priority, rate and levels in DMX technical monitor.
3. Switch the console to multicast (239.255.0.1 for universe 1). Confirm the group
   count and check for failed joins. Suspend every fixture on the universe, then
   resume one. Send unchanged values and check that it wakes. Only active routing
   interests request multicast groups. Opening the monitor does not join extra groups.
4. Send another CID on the same universe. Higher priority wins. At equal priority
   the largest value per slot wins (HTP). Stop the winner and verify fallback
   immediately on termination or after 2.5 seconds of silence. When all sources
   disappear the monitor clears and presentation holds the last look. A held
   look does not indicate a live source.
5. For a high-address test map MVR 1 to 63999 with offset 63998 and send to
   239.255.249.255. Check that a continuation into 64000 is rejected. The MVR
   editor keeps its existing authored range. No project address is rewritten.
6. Switch to Art-Net and verify UDP 6454, the prior Art-Net offset (default −1)
   and a clean monitor. Save and reopen the PVZ. Protocol and both offsets are
   stored independently. Interface choices are machine-local for this session.
   Projects lacking the new fields select Art-Net.

## Standards coverage

Reviewed the supplied **ANSI E1.31-2018, CP/2014-1009r6a**, approved
7 November 2018. Both [ESTA catalogue](https://tsp.esta.org/tsp/documents/published_docs.php)
and [free standards](https://tsp.esta.org/freestandards) returned proxy HTTP 403.
The requested 2025 edition has **not** been verified. This is a receiver
implementation with the following scope. No conformance claim is made.

| 2018 reference | Behavior |
| --- | --- |
| §§4–5, 6.2, 7 | Validate ACN identifier, preamble, layer sizes, vectors, DMP type, addressing, increment and 1–513 properties. Only start code zero reaches levels. Short packets contribute only present slots. Per-address priority and other alternate codes are unsupported. |
| §6.2.3 | Full CID per universe, priority 0–200. Merge the winning tier by HTP. Keep up to eight sources, preferring higher priorities then lexicographically smaller CIDs on overflow. The monitor reports overflow and the most recent winning contributor. |
| §§6.2.4–6.2.6, 11 | Unsynchronized receiver. Act immediately even with a synchronization address. No synchronization groups or buffering. Ignore preview for live input. Termination discards payload and removes that CID. |
| §6.7 and constants | Independent sequence per CID and universe. Discard differences −19 through 0 modulo 256. Allow wrap and large resets. Expire after 2.5 s, swept at approximately 20 ms intervals. |
| §§8–9, 12 | IPv4 multicast via OS IGMP and unicast, UDP 5568. Group 239.255.high.low. No discovery listener or sender. IPv6 is optional for receivers in §9.4 and deferred. Membership is isolated in the socket wrapper. |

The sparse table caps observed universes at 8192 concurrently, including unicast
traffic outside the patch. New universes beyond that bound are rejected until
space becomes available. All wire IDs 1–63999 are supported individually.
Host limits on multicast memberships may be substantially lower. Failed joins
are retried once per second, with diagnostics in Technical Monitor.
Source capacity, merge policy and preview filtering are implementation choices.
Verify the 2025 changes, including alternate start codes, priority, network
families and synchronization requirements, before claiming interoperability
beyond this tested subset.
