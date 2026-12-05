# DeviceMesh

**Phones on the same Wi-Fi pair with one QR code and cooperatively behave like a single computer: one phone's camera frames are analysed by every other phone's CPU, and if one dies the work simply moves.**

SNH'26 App Dev track, problem SNH-AD-04: *DeviceMesh: Phones That Cooperatively Become One Computer*.

## The problem

A drawer of old phones holds a lot of idle compute, sensors and radios, but each phone is an island. Pooling them normally needs a server, an account or a rooted device. DeviceMesh needs only a shared LAN and a one-time pairing.

## What it does

- **Mesh Vision (live demo).** One phone is the *coordinator*. A worker's camera streams frames to it; the coordinator spreads the frames over all consenting phones, each runs an on-device TFLite object detector (EfficientDet-Lite0), and the boxes come back, labelled with the phone that computed them.
- **Sound.** The same pipeline for microphone audio, classified with YAMNet (521 AudioSet classes).
- **Distributed batch benchmark.** A recorded set of frames is split into chunks and run across the mesh; the app reports wall time, throughput, per-node share, retries and exports a CSV. You can kill a phone mid-run and see the job still finish with 0 lost chunks.

## SNH-AD-04 requirements map

| Requirement | How | Where |
|---|---|---|
| Multi-device discovery | mDNS/NSD advert of the coordinator; QR invite; manual address + code fallback | `app/lib/services/nsd_discovery.dart`, `packages/mesh_core/lib/src/discovery.dart`, `app/lib/screens/join_screen.dart`, `join_sheets.dart` |
| Capability exchange | Workers send `CAPS` (cores, CPU bench score, RAM, battery, charging, camera, mic, models) in `HELLO` and every 10 s | `packages/mesh_core/lib/src/model/capabilities.dart`, `worker/worker.dart`, `app/lib/services/device_profile.dart` |
| Workload distribution | Scoring scheduler: battery factor / expected completion time (queue x measured compute time + RTT), consent- and model-aware | `packages/mesh_core/lib/src/coordinator/scheduler.dart` |
| Distributed execution | Workers run registered handlers (`sim`, `noop`, `detect`, `sound`); sensors stream via `SENSOR_*` messages | `packages/mesh_core/lib/src/worker/worker.dart`, `app/lib/ml/models.dart`, `app/lib/sensors/` |
| Device failure handling | 1 s heartbeats, dead after 3 missed, in-flight chunks requeued, chunk timeout 15 s, worker auto-reconnect with backoff; if the coordinator itself goes silent (and a probe confirms it is gone, not this phone), the surviving phone with the lowest node id takes over and the others rejoin it; two coordinators of one mesh merge automatically | `packages/mesh_core/lib/src/coordinator/coordinator.dart`, `config.dart` |
| Result aggregation | Idempotent per-chunk aggregator, ordered results, latency percentiles, CSV | `packages/mesh_core/lib/src/coordinator/aggregator.dart`, `metrics.dart` |
| Security controls | X25519 + HKDF + AES-256-GCM, HMAC join-code proof, key pinning, replay guard, code rotation, per-sensor consent on both ends | `packages/mesh_core/lib/src/security/`, `transport/peer_connection.dart`, `app/lib/screens/sheets.dart` (Security sheet) |

## Architecture

```mermaid
flowchart LR
  subgraph C[Coordinator phone]
    REG[Registry] --- SCH[Scheduler]
    SCH --- AGG[Aggregator]
    HB[Heartbeat] --- REG
    SEC[Security: identity, join code, pins] --- REG
    LS[LiveStreams] --- SCH
    LW[Local worker handlers]
  end
  subgraph W1[Worker phone A]
    S1[Sensors: camera / mic] --> H1[Handlers: detect / sound / sim]
  end
  subgraph W2[Worker phone B]
    S2[Sensors] --> H2[Handlers]
  end
  W1 <-->|WebSocket, AES-256-GCM| C
  W2 <-->|WebSocket, AES-256-GCM| C
  NSD[(NSD / mDNS advert)] -.discovery.-> W1
  QR[(QR invite: host, port, pub key, code)] -.pairing.-> W2
```

Any phone may take either role; the coordinator also runs a local worker so it contributes compute. All links are WebSockets (default port 47800) carrying a JSON header plus an optional binary body.

### Protocol messages

`hello`, `pairReq`, `pairOk`, `reject`, `caps`, `heartbeat`, `heartbeatAck`, `assign`, `result`, `cancel`, `consentChanged`, `leave`, `sensorStart`, `sensorStop`, `sensorData`, `members` (see `packages/mesh_core/lib/src/protocol/message.dart`). Every envelope has `type`, `from`, optional `to`, a per-connection strictly increasing `seq`, `ts` and a JSON `payload`.

### Scheduling

```
score        = batteryFactor x 1000 / expectedMs
expectedMs   = (inflight + 1) x computeMs[kind] + rttMs      (rttMs = 0 for the coordinator's own node)
computeMs    = measured compute time of this node for this task kind (EWMA);
               before its first result: the fastest measured node's time (so new phones get tried),
               or 4000 / benchScore when nobody has run the kind yet
batteryFactor = 1.0 if charging; 0.05 if battery < 15%; else clamp(pct/100, 0.2, 1.0)
```

The CPU benchmark only seeds the estimate: on real phones it did not predict ML speed (a Galaxy M13 benchmarked 2x higher than a OnePlus Nord CE4 Lite but ran detection 2.7x slower), so measured times take over after the first results. Dividing by RTT alone (the old formula) made the coordinator's own node win nearly every chunk.

A node is eligible if it is alive, below its in-flight cap (default 2), has granted the consent the chunk requires (e.g. `compute`, `camera`), supports the task kind and is allowed by the chunk's optional node whitelist. The highest score wins; ties go to the lowest node id.

### Failure handling

- The coordinator pings every node each **1 s**; a node silent for **3 missed beats** (3 s) is declared dead and its in-flight chunks are requeued.
- Chunks assigned for more than 15 s without a result are requeued (hung node).
- Chunk ids are unique and the aggregator accepts the first result per id; late duplicates are counted and ignored (idempotent).
- Live streams favour freshness: at most 2 unassigned frames per stream are kept (oldest dropped); frames held by a dead node are retried once only if younger than 1 s, otherwise dropped and counted (`droppedOnDeath`).
- Workers reconnect with exponential backoff (100 ms to 5 s) and rejoin without re-entering the code (pinned). "Rejoin" refreshes the coordinator key from `GET /mesh` if the mesh moved to another phone.
- **Coordinator takeover is guarded.** A worker that hears nothing for 3 s first checks: if it has no LAN address or the OS refuses to send (Wi-Fi off, Battery Saver firewall) it is the one offline and only reconnects; if the coordinator still answers `GET /mesh` it reconnects; only if the coordinator is unreachable does the lowest-id survivor take over. Time this phone itself spent frozen does not count as coordinator silence.
- **Splits heal.** `GET /mesh` reports the coordinator's node id, epoch and online phones. A coordinator with no phones that sees (via Nearby) another coordinator of the same mesh joins it if that one has phones, else the newer epoch wins, else the lower node id.
- **Background.** On Android a foreground service (notification "DeviceMesh") keeps a phone in a mesh reachable when the app is not on screen; without it Battery Saver blocked the app's network and OEM power managers froze it within seconds. It also holds a low-latency Wi-Fi lock and a CPU wake lock.
- **Address changes.** The coordinator re-reads its LAN address every 5 s, so the QR invite and Nearby advert follow a Wi-Fi change.
- Phones that leave are removed from the list; dead ones after 10 minutes. Offline paired phones can be forgotten in the Security sheet.
- Live latency (Vision/Sound p95) corrects the camera phone's timestamps by its clock offset, estimated NTP-style from heartbeats (phone clocks differed by ~0.4 s in testing).

## Security model

- **Identity.** Each node has a static X25519 key pair. The coordinator public key travels in the QR invite.
- **Join code.** 80 random bits (16 Crockford base32 characters, `XXXX-XXXX-XXXX-XXXX`). It never crosses the wire: the worker sends `HMAC(code, workerPub || coordinatorPub || nodeId || nonce)` and the coordinator answers with a confirmation HMAC, so each side proves knowledge of the code and which keys it saw.
- **Session keys.** X25519 shared secret + code + both nonces, expanded with HKDF-SHA256 (info `devicemesh v1`) into two keys, one per direction.
- **Frames.** AES-256-GCM; nonce = direction id + sequence number; marker and sequence are authenticated data. The whole envelope is encrypted.
- **Replay guard.** Inner sequence must equal the outer one and strictly increase; replayed or out-of-order frames are dropped and counted.
- **Key pinning.** After a successful pairing the coordinator pins nodeId to public key; a different key for the same node id is refused.
- **Code rotation.** Rotating the code (Security sheet) stops it working for new joins; pinned nodes can still reconnect.
- **Consent.** Camera, microphone and compute are separate toggles on each phone. The worker refuses a sensor it has not consented to, and the coordinator will not schedule work needing a consent the node lacks (enforced on both ends). Changing consent mid-session requeues affected chunks.
- **Unpaired peers are boxed in.** A connection that has not proved the code may send at most 64 KB (counted on the socket, so an oversized frame is cut off before it is buffered) and must send HELLO within 5 s; at most 16 such connections are open at once and at most 4 per LAN host. When all 16 are taken, a new connection replaces the oldest idle one, so a flood cannot lock real phones out of joining. HTTP requests that never complete are closed after 10 s. Paired keys and join codes are excluded from Android backups.
- **Red-team test (2026-12-03).** An attacker given only the repo, working on localhost, could not join without the code, read or alter traffic, impersonate a phone or the coordinator, or start a camera/mic without consent. It did find an unauthenticated memory DoS (one 120 MB frame raised coordinator memory by about 485 MB) and no connection limit; both are fixed above and covered by tests (memory now flat under the same attack).
- **Not protected.** Keys are static, so there is no forward secrecy beyond per-session nonces: stealing a phone's stored key plus the code lets an attacker decrypt recorded traffic of sessions where they also captured both nonces. A malicious phone that knows the code can join; it can then see the frames it is given. Traffic metadata (sizes, timing) is visible on the LAN, and so is the coordinator's Nearby advert: the phone's display name (its model unless you rename it, so don't use your own name if that matters), a random per-install node id, the mesh id and the coordinator's public key; `GET /mesh` returns the mesh id and public key, which manual join needs. Anyone on the Wi-Fi can still flood the phones with traffic, as on any LAN. Keys are stored in app-private preferences (not the Android Keystore or iOS Keychain), and on iOS they are included in device backups. The system is LAN-only; there is no internet relay, no cleartext-traffic hardening beyond the app's own encryption (the manifest allows cleartext, and the app can turn encryption off for crypto-overhead measurement in Settings). Debug builds print the invite (including the join code) to logcat.

## Consent and privacy

Nothing leaves the LAN and nothing is stored on a server. Camera frames and audio windows are processed in memory by the phones that received them; the coordinator keeps the latest frame only to draw boxes. Each phone shows a clear indicator when its camera or mic is being used and can switch it off at any time; a recorded benchmark dataset is stored only on the phone that recorded it.

## Build and run

Prerequisites: Flutter (Dart SDK ^3.11.4). Android: Android SDK, JDK 17, Android 8+ (minSdk 26) phones or emulators. iOS: Xcode and CocoaPods, iOS 15.5+ (the simulator build is arm64-only, so an Apple-silicon Mac). Android and iOS phones can join the same mesh.

```
cd app
flutter pub get
flutter run                          # debug on a connected device
flutter build apk --release --target-platform android-arm,android-arm64   # universal phone APK
tools/build_release.sh               # check.sh + split-per-ABI + universal
flutter build ios --simulator        # iOS Simulator build (no signing needed)
```

On iOS, a real iPhone needs your own Apple signing team set in Xcode (`ios/Runner.xcworkspace`). iOS suspends apps in the background, so keep DeviceMesh in the foreground on iPhones while they are in a mesh.

### Joining phones

1. On phone 1 choose *Coordinate*. It shows the mesh name, join code and a QR code.
2. On other phones choose *Join* and either **scan the QR** (best: carries the key and code), pick the mesh under **Nearby** (NSD; asks for the code), or use **manual address**: host, port (47800) and code.
3. Accept the camera/mic/compute consents you are happy with.

If the venue Wi-Fi isolates clients or blocks mDNS, turn on a phone's **hotspot**, connect the others to it and join with the manual address (read the hotspot phone's address off its Coordinate screen; newer Android versions pick a random subnet, so it is not always `192.168.43.1`).

## Testing

| What | How |
|---|---|
| Everything automated, one command | `tools/check.sh` (mesh_core analyze + tests x3, simulator scenarios, app analyze + tests; `--apk` also builds release) |
| Simulator scenarios | in `tools/sim`: `dart run bin/sim.dart --kill-at 100` (crash), `--mode hang`, `--crypto-compare`, `--stream`, `--failover`, `--scale` |
| On-device smoke test | `tools/e2e_emulators.sh [--vision]` boots three emulators, pairs them over the real app, asserts no handler/fatal errors and saves screenshots |
| Real phones | `docs/device_test_checklist.md` |

Verified on emulators: install, deep-link pairing, encrypted join, release APK running TFLite detection. Verified on iOS Simulators (iOS 26.5): an iPhone coordinating Android emulator workers (pairing, Mesh Vision with TFLite on iOS, a 100-frame benchmark with 0 lost), a second iPhone joining as a worker via Bonjour, and the camera-denied path. The iOS Simulator has no camera, so iPhone camera streaming is untested. **Needs real phones:** real camera throughput, thermal behaviour, battery-saver and OEM background-kill behaviour, NSD discovery on real Wi-Fi, multi-phone speed-up numbers.

## Measured results

### Real phones

TBD, measured on 3 phones on <date>.

| Metric | 1 phone | 2 phones | 3 phones |
|---|---|---|---|
| Benchmark wall time (s) |  |  |  |
| Throughput (frames/s) |  |  |  |
| Speed-up |  |  |  |
| Live detection fps (in / out) |  |  |  |
| Failure detection time (s) |  |  |  |
| Chunks lost |  |  |  |
| Crypto overhead |  |  |  |

### Simulator (laptop processes, NOT phones)

Laptop-process simulation (`dart run bin/sim.dart --scale`, 300 synthetic convolution chunks, encryption on). Not phone results.

| Nodes | Wall (ms) | Chunks/s | Speed-up | Lost |
|---|---|---|---|---|
| 1 | 6935 | 43.3 | 1.00x | 0 |
| 2 | 3642 | 82.4 | 1.90x | 0 |
| 3 | 2546 | 117.8 | 2.72x | 0 |

## Limitations and future work

- Coordinator takeover is on by default. Verified in `mesh_core` tests, the simulator (`--failover`) and with two iOS Simulators (the worker became coordinator about 5 s after the coordinator app was killed; the returning coordinator showed the takeover banner, joined as a worker, and when the new coordinator was killed in turn it took over again). Not yet verified on physical phones. Work in flight on the old coordinator (a running benchmark or live stream) is not carried over; start it again on the new coordinator. If the old coordinator comes back and starts its mesh again, it sees the new coordinator over Nearby and offers to join it as a worker. A promoted coordinator listens on port 47800 when it is free, so manual joins keep working. A worker's advertised address must be reachable by the others, so Android emulators behind NAT cannot take over for real phones.
- A benchmark waits for its chosen phones to come back if they all drop out; *Cancel run* stops it, and a cancelled run is not recorded.
- Live detection is bounded by camera frame rate (default 8 fps, max 30 requested), phone CPU and Wi-Fi; frames beyond capacity are dropped on purpose.
- All phones must be on the same Wi-Fi (or one's hotspot). No internet relay.
- iOS: tested only on the Simulator. A real iPhone's camera stream (NV12 frames converted to NV21 in `camera_source.dart`, capture orientation locked to portrait so frames arrive upright) still needs checking on a device, and iOS stops background apps, so an iPhone worker must stay in the foreground.
- Static keys, no forward secrecy (see above); no per-user accounts.
- Models are fixed (detector and audio classifier); custom tasks need new handlers.

## AI tools and third-party disclosure

Claude Code (Anthropic) was used as a coding assistant. The participant designed the system, directed the work and reviewed the code.

**App (`app/pubspec.yaml`):** flutter, cupertino_icons, flutter_riverpod, nsd, device_info_plus, battery_plus, network_info_plus, shared_preferences, uuid, wakelock_plus, mobile_scanner, qr_flutter, lucide_icons, animations, permission_handler, path_provider, share_plus, mesh_core (local), tflite_flutter, camera, record, app_links, image, crypto. Dev: flutter_test, flutter_lints, flutter_launcher_icons.

**mesh_core (`packages/mesh_core/pubspec.yaml`):** cryptography. Dev: lints, test.

**Simulator (`tools/sim/pubspec.yaml`):** mesh_core (local). Dev: lints.

**Models** (details in `app/assets/models/README.md`, both Apache-2.0):
- EfficientDet-Lite0 object detector (quantized, with built-in detection post-processing; 90-slot COCO label map), from Google's TF Lite Task Library model zoo.
- YAMNet audio classifier, Google MediaPipe models; labels from the TensorFlow Models AudioSet class map.

**Fonts:** Inter and Inter Tight, SIL Open Font License 1.1 (`app/assets/fonts/OFL.txt`).

## License

MIT, see [LICENSE](LICENSE). Third-party components keep their own licenses: the EfficientDet-Lite0 and YAMNet models are Apache-2.0 (`app/assets/models/README.md`), the Inter fonts are SIL OFL 1.1 (`app/assets/fonts/OFL.txt`), and pub.dev packages are under their respective licenses.
