# Demo video script (target 4:45)

| Time | On screen | Say |
|---|---|---|
| 0:00-0:30 | Drawer of phones, then three phones on a table | "Idle phones hold compute and sensors but are islands. DeviceMesh pools them over plain Wi-Fi, no server." |
| 0:30-1:10 | Phone 1 Coordinate shows QR; phone 2 scans; phone 3 manual entry with a wrong code, rejected (red), then right code | "Pairing is a QR or address plus a code. A wrong code is rejected: unpaired." |
| 1:10-2:10 | Phone 2 camera on; coordinator Vision tab, Start; boxes with node names; share bars | "Frames from one phone are detected on all three. Each box is tagged with the phone that computed it." |
| 2:10-2:50 | Turn airplane mode on a worker | "Heartbeat misses; in 3 s the node goes red, its frames reroute, no gap." Then airplane off: node returns green |
| 2:50-3:10 | Sound screen | "Same pipeline for microphone audio." |
| 3:10-4:00 | Bench tab: run on 1, 2, 3 phones; kill one mid-run; show 0 lost; export CSV | "Throughput scales with phones; killed phone's chunks are requeued; lost = 0." |
| 4:00-4:15 | Security sheet | "X25519, HKDF, AES-256-GCM per direction, replay guard, key pinning, consent on both ends." |
| 4:15-4:30 | Kill the coordinator app | "Even the coordinator can fail: the next phone takes over in about 5 s and the others follow." |
| 4:30-4:45 | Closing slide | "Limits: same Wi-Fi only; work running on a lost coordinator is restarted, not carried over." |

## Pre-recording checklist
- [ ] All phones charged (or on charger), release APK installed (`tools/build_release.sh`).
- [ ] Same Wi-Fi or one phone's hotspot; ping between phones works.
- [ ] Do Not Disturb on, screen timeout 10+ min, brightness high, battery saver off.
- [ ] Camera/mic permissions granted beforehand.
- [ ] Benchmark dataset captured beforehand (Bench tab).
- [ ] One rehearsal of the airplane-mode kill.
- [ ] Screen recording on the coordinator; second camera for the table shot.
- [ ] Fill the real-phone results table in README after the run.
