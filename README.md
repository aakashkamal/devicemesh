# DeviceMesh

[![tests](https://github.com/aakashkamal/devicemesh/actions/workflows/tests.yml/badge.svg)](https://github.com/aakashkamal/devicemesh/actions/workflows/tests.yml)

Pair a few phones on the same Wi-Fi with one QR code and they start working as one machine. One phone's camera
feeds frames to the others, every phone runs object detection on its share of the work, and if a phone drops out,
its work moves to the rest.

Built for SNH'26 (App Development track), problem SNH-AD-04: *DeviceMesh: Phones That Cooperatively Become One
Computer*.

**Demo video (4:42):** https://youtu.be/qrgl-bTeEaA

## Why

Most of us have an old phone or two lying in a drawer. Each one still has a decent CPU, a camera and a microphone,
and none of it gets used. Making phones work together usually means a server, an account or a rooted device. I
wanted something that only needs a shared Wi-Fi network and a one-time pairing, and that keeps camera and audio
data on the phones.

## What it does

- **Mesh Vision.** One phone coordinates. Another phone streams its camera, the coordinator hands the frames out
  to every phone that agreed to compute, each one runs EfficientDet-Lite0 on-device, and the boxes come back
  tagged with the phone that did the work.
- **Sound.** The same idea for the microphone, classified with YAMNet (521 sound classes).
- **Mesh Scene.** The camera of one phone and the microphone of another at the same time, feeding one timeline.
  Every entry says which phone sensed it and which phone computed it. If the camera or mic phone stops sharing or
  goes offline, the stream moves to another phone that shares that sensor. If no phone does, it waits and picks up
  again as soon as one does. It never turns on a sensor that nobody shared.
- **Sentry.** A rule on top of Mesh Scene. When the camera sees a person and the microphone hears a voice (or a
  loud noise like a clap or a knock) within 5 seconds, you get one alert with a snapshot. The snapshot is kept in
  memory only.
- **Distributed benchmark.** A recorded set of 100 frames is split across the mesh and timed. You can cut a phone
  off in the middle of a run and it still finishes with nothing lost. Results export to CSV.

## How it covers SNH-AD-04

| Requirement | How | Where in the code |
|---|---|---|
| Multi-device discovery | The coordinator advertises over mDNS/NSD; phones can also scan a QR invite or type an address and code | `app/lib/services/nsd_discovery.dart`, `packages/mesh_core/lib/src/discovery.dart`, `app/lib/screens/join_screen.dart`, `join_sheets.dart` |
| Capability exchange | Each phone sends its cores, CPU score, RAM, battery, charging state, camera, mic and models when it joins and every 10 s | `packages/mesh_core/lib/src/model/capabilities.dart`, `worker/worker.dart`, `app/lib/services/device_profile.dart` |
| Workload distribution | A scheduler that picks the phone expected to finish first, and respects consent and which models a phone has | `packages/mesh_core/lib/src/coordinator/scheduler.dart` |
| Distributed execution | Workers run task handlers (`detect`, `sound`, `sim`, `noop`); sensors stream with `sensor*` messages | `packages/mesh_core/lib/src/worker/worker.dart`, `app/lib/ml/models.dart`, `app/lib/sensors/` |
| Device failure handling | Heartbeats, requeueing, reconnects, guarded coordinator takeover and merging of split meshes (details below) | `packages/mesh_core/lib/src/coordinator/coordinator.dart`, `config.dart` |
| Result aggregation | Results are collected per chunk, in order, counted once, with latency percentiles and CSV export | `packages/mesh_core/lib/src/coordinator/aggregator.dart`, `metrics.dart` |
| Security controls | X25519 + HKDF + AES-256-GCM, the join code proven with HMACs, key pinning, replay protection, code rotation, per-sensor consent | `packages/mesh_core/lib/src/security/`, `transport/peer_connection.dart`, `app/lib/screens/sheets.dart` |

## How it works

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

One phone is the coordinator. It runs a WebSocket server on port 47800, keeps track of the other phones, schedules
the work and collects the results. It also computes, because it runs a local worker of its own. Any phone can be
either the coordinator or a worker, and Android and iOS phones can be in the same mesh.

Every message is a small JSON header with an optional binary body (a camera frame or an audio window). The message
types are `hello`, `pairReq`, `pairOk`, `reject`, `caps`, `heartbeat`, `heartbeatAck`, `assign`, `result`,
`cancel`, `consentChanged`, `leave`, `sensorStart`, `sensorStop`, `sensorData` and `members`
(`packages/mesh_core/lib/src/protocol/message.dart`).

### Scheduling

Each chunk goes to the phone that should finish it first:

```
score         = batteryFactor x 1000 / expectedMs
expectedMs    = (inflight + 1) x computeMs[kind] + rttMs      (rttMs = 0 for the coordinator's own worker)
computeMs     = this phone's measured time for this kind of task (moving average); before its first result,
                the fastest measured phone's time, or 4000 / benchScore if nobody has run it yet
batteryFactor = 1.0 when charging, 0.05 below 15 %, otherwise the battery level clamped to 0.2..1.0
```

The CPU benchmark is only a starting guess, and on real phones it turned out to be a poor one: the Galaxy M13
scored twice as high as the OnePlus Nord CE4 Lite but ran detection 2.7 times slower. So measured times take over
after the first results. An earlier version ranked phones by round-trip time alone, and the coordinator ended up
keeping almost every chunk for itself.

A phone only gets a chunk if it is alive, has fewer than 2 chunks in flight, has given the consent the chunk needs
(compute, camera or mic), supports the task and is allowed by the chunk's node list. Ties go to the lowest node id.

### When things fail

- The coordinator pings every phone once a second. A phone that misses three in a row (3 s) is marked dead and its
  unfinished chunks go to the others. A chunk with no result after 15 s is reassigned too.
- Results are keyed by chunk id and only the first one counts, so a late duplicate can't be counted twice.
- Live streams prefer fresh frames. At most two frames wait per stream; older ones are dropped and counted.
- Phones reconnect on their own (backoff from 100 ms up to 5 s) and don't need the code again, because the
  coordinator remembers their key.
- If the coordinator itself dies, the phone with the lowest id takes over, but only after checking that the
  coordinator is really gone and that it isn't its own Wi-Fi that is down. That check came from a real bug: a phone
  that lost Wi-Fi used to promote itself and split the mesh in two.
- If two coordinators of the same mesh end up running, they find each other over Nearby and merge.
- On Android a foreground service keeps the app reachable in the background. Without it, Battery Saver blocked the
  app's network and some phones froze it within seconds.
- The coordinator re-reads its address every 5 s, so the QR code and the Nearby advert follow a Wi-Fi change.
- Phone clocks were about 0.4 s apart in testing, so live latency is corrected for each phone's clock offset,
  estimated from the heartbeats.

## Security

- Each phone has an X25519 key pair. The coordinator's public key is in the QR code.
- The join code is 80 random bits, shown as `XXXX-XXXX-XXXX-XXXX`. It never goes over the network. The worker
  sends an HMAC of the code over both public keys and a nonce, and the coordinator answers with its own HMAC, so
  each side proves it knows the code.
- Session keys come from the X25519 shared secret, the code and both nonces (HKDF-SHA256), one key per direction.
  Every frame is encrypted with AES-256-GCM and carries a sequence number that has to keep going up, so replayed
  frames are dropped.
- After pairing, the coordinator pins each phone's key. The phone can rejoin without the code, and nobody can take
  over its id with a different key. Rotating the code (in the Security sheet) stops new joins.
- Camera, microphone and compute are separate switches, and both ends check them: a worker refuses to stream a
  sensor it hasn't agreed to share, and the coordinator won't send it work that needs one.
- A connection that hasn't proved the code gets 64 KB and 5 seconds. At most 16 of those can be open (4 per
  address), and when they're full the oldest idle one is dropped, so flooding the coordinator can't lock real
  phones out.

A red-team test on 3 December, given only the repo and localhost, couldn't join without the code, read or change
traffic, impersonate a phone or the coordinator, or start a camera or mic without consent. It did find that one
huge unauthenticated frame could push the coordinator's memory up by about 485 MB, and that there was no limit on
connections. Both are fixed and covered by tests.

What it doesn't protect against: keys are static, so there's no forward secrecy. A phone that knows the code can
join and will see the frames it is sent. Traffic sizes and timing are visible on the LAN, and so is the Nearby
advert (the phone's name, a random node id, the mesh id and the coordinator's public key), so don't name your phone
after yourself if that matters. Anyone on the Wi-Fi can still flood it with traffic, like any LAN device. Keys
are stored in app-private storage rather than the Android Keystore or iOS Keychain, and iOS backups include them.
Encryption can be turned off in Settings to measure its cost, and debug builds print the invite (with the code) to
the log.

## Privacy

Nothing goes to a server. Camera frames and audio are processed in memory on the phones that receive them, and the
coordinator only keeps the latest frame to draw the boxes. Each phone shows when its camera or mic is in use and can
switch it off at any time. A recorded benchmark dataset stays on the phone that recorded it.

## Build and run

**To try it without building:** install the APK from the
[latest release](https://github.com/aakashkamal/devicemesh/releases/latest) on two or more Android 8+ phones on the
same Wi-Fi (Android asks you to allow installs from your browser or file manager the first time).

You need Flutter (Dart SDK ^3.11.4). For Android: the Android SDK, JDK 17 and phones or emulators on Android 8+
(minSdk 26). For iOS: Xcode and CocoaPods, iOS 15.5+ (the simulator build is arm64-only, so an Apple-silicon Mac).

```
cd app
flutter pub get
flutter run                          # debug on a connected device
flutter build apk --release --target-platform android-arm,android-arm64   # one APK for phones
../tools/build_release.sh            # check.sh, then split-per-ABI and universal APKs
flutter build ios --simulator        # iOS Simulator build (no signing needed)
```

A real iPhone needs your own signing team set in Xcode (`ios/Runner.xcworkspace`). iOS suspends apps in the
background, so keep DeviceMesh open on iPhones while they're in a mesh.

### Joining phones

1. On the first phone choose **Coordinate**. It shows the mesh name, a join code and a QR code.
2. On the others choose **Join**, then scan the QR (easiest, it carries the key and the code), pick the mesh under
   **Nearby** and type the code, or enter the address, port 47800 and the code by hand.
3. Turn on whichever of camera, mic and compute you're happy to share.

If the Wi-Fi isolates clients or blocks mDNS, turn on one phone's hotspot, connect the others to it and join with
the address shown on its Coordinate screen. Newer Android versions pick a random subnet, so it isn't always
`192.168.43.1`.

## Testing

| What | How |
|---|---|
| Everything automated | `tools/check.sh` (mesh_core analysis and tests three times, simulator scenarios, app analysis and tests; `--apk` also builds a release) |
| Simulator scenarios | in `tools/sim`: `dart run bin/sim.dart --kill-at 100` (crash), `--mode hang`, `--crypto-compare`, `--stream`, `--failover`, `--scale` |
| On emulators | `tools/e2e_emulators.sh [--vision]` boots three Android emulators, pairs them through the real app, checks the logs for errors and saves screenshots |
| On real phones | `docs/device_test_checklist.md` |

I tested it on three real Android devices (OnePlus Nord CE4 Lite, Samsung Galaxy Tab A8, Samsung Galaxy M13):
Nearby discovery on real Wi-Fi, QR and code joins, front and back camera streaming with detection, sound, Mesh
Scene, benchmarks with a phone killed mid-run, coordinator takeover and merging, Wi-Fi loss, background use, and
flood and load tests. On iOS Simulators (iOS 26.5) an iPhone coordinated Android emulator workers (pairing, Mesh
Vision with TFLite on iOS, a 100-frame benchmark with nothing lost) and a second iPhone joined over Bonjour. The
iOS Simulator has no camera, so streaming from a real iPhone camera is still untested.

## Results

### Real phones

All on one 5 GHz Wi-Fi network and USB power, release build with encryption on, using a 100-frame dataset recorded
by the tablet's camera and EfficientDet-Lite0. Measured on 5 December 2026:

- **OnePlus Nord CE4 Lite** (CPH2661, Android 16, arm64): coordinator, also computes
- **Samsung Galaxy Tab A8** (SM-X205, Android 14, arm64): camera
- **Samsung Galaxy M13 5G** (SM-M136B, Android 14, 32-bit userspace): microphone

About the cables in the demo video: they connect the phones to the Mac, not to each other. They kept the phones
charging through the stress tests (a phone low on battery slows down, and the scheduler gives it less work),
recorded the phone screens for the video, installed the builds, and in some failure tests force-stopped the app to
simulate a crash. The mesh never used them: the phones find each other, pair and send every frame and result over
Wi-Fi, and the app has no USB code. Every number in the video and on this page comes from these live runs.

| Phones doing the work | Wall time | Throughput | Frames lost |
|---|---|---|---|
| OnePlus alone | ≈7.9 s | 12.7 fps | 0 |
| Galaxy Tab A8 alone | 14.77 s | 6.8 fps | 0 |
| Galaxy M13 alone | 26.33 s | 3.8 fps | 0 |
| **All three** | **4.58 s** | **21.8 fps** | **0** |
| All three, tablet force-stopped mid-run | 5.85 s | 17.1 fps | **0** (2 requeued) |

Together the three phones reach 21.8 fps, 94 % of what they manage separately (12.7 + 6.8 + 3.8 = 23.3), with a
median of 166 ms and a p95 of 542 ms per frame. The built-in scaling test, which starts before it knows how fast
each phone is, gave 12.7, 15.7 and 18.8 fps for one, two and three phones. In the recorded demo it gave 12.7, 13.2
and 17.9 fps (1.4×), and the best three-phone run during the recording reached 20.7 fps. Every run found the same
129 objects, whichever phones did the work.

| Robustness test | What happened |
|---|---|
| Worker force-stopped mid-benchmark | marked dead after 3.1 s, its frames recovered in 0.2 s, 0 of 100 lost |
| Coordinator force-stopped | the M13 took over about 2.5 s later (3.2 s in the demo video, timed from the recording) and the tablet rejoined it; the OnePlus, reopened, found the new coordinator over Nearby and joined it as a worker in about 8 s, with no split mesh |
| Two takeovers in a row (OnePlus, then M13 stopped) | the tablet took over and everyone ended up in one mesh |
| Worker's Wi-Fi off for ~25 s | the coordinator dropped it and live Vision kept running; the worker logged "this phone is offline: not taking over" and rejoined by itself about 4 s after Wi-Fi came back |
| Home pressed on a worker or on the coordinator for 60 s | stayed connected, no takeover |
| Worker force-stopped, reopened, Rejoin | joined straight away; after a takeover, Rejoin finds the new coordinator over Nearby |
| 40 unpaired connections from a laptop | 4 accepted (the per-address cap), 36 refused, none left open after 6 s; the tablet could still rejoin during the flood |
| 30 simulated workers joining the M13 (the slowest phone) | 12 joined in the first 5 s, no disconnects over 30 s, round trips of 54-100 ms |
| Waiting and resuming (Android emulators, 6 December) | three emulators in Mesh Scene, only one sharing a camera: its owner turned sharing off, the scene showed it was waiting and kept the mic going, and the camera came back on its own when sharing was turned on again; the camera emulator's network was then cut for about 15 s, and the camera resumed by itself when it reconnected |
| Waiting and resuming (OnePlus as coordinator, an emulator giving camera and mic, 6 December) | camera sharing off on the emulator: the OnePlus paused the camera and kept the mic; turned back on, the camera resumed within a second without touching the OnePlus. The emulator's network cut for 15 s: both camera and mic paused, and both resumed one second after it came back |
| Live Vision from the tablet camera (front or back) | about 7 fps, p95 of 209-230 ms; Mesh Scene ran for 2 minutes with the tablet's camera and the M13's mic on one timeline |
| Sensor failover in Mesh Scene | camera sharing turned off on the OnePlus: the camera moved to the tablet in about 1 s, keeping the front lens; tablet app killed while it gave both camera and mic: both moved to the OnePlus once it was marked offline; with no phone left sharing, the picture cleared and the reason was shown |

An earlier two-phone session the same day, before the fixes below: M13 alone 3.8 fps, OnePlus alone 10.3 fps, both
together 14.0 fps (99 % of the sum). Encryption off and on both took 7.08 s, so no measurable cost. A 10-minute
live run held 6-6.5 fps with nothing dropped and flat memory, and a wrong or rotated join code was rejected in
about 30 ms.

Testing on real phones turned up bugs that are fixed in this version. A worker that lost its own Wi-Fi could take
over and split the mesh. Rejoin failed after a takeover. Workers still named the dead coordinator after a takeover.
Live latency came out negative because phone clocks differ by about 0.4 s. Low-confidence detections ("bird" for a
head) cluttered the live view. The sound list next to the camera got cut off on small phones with large fonts. A
camera whose owner stopped sharing froze on its last picture instead of moving to another phone. And on
the emulators, a join link opened right at launch could join before the app had loaded its own id, so two phones
ended up with the same empty id and the second was refused. Last, on the OnePlus: a long one-word phone name
(an emulator's is `sdk_gphone64_arm64`) ran out of the camera card and made the sound card jump each time the work
moved, and a scene that lost its only other phone showed "No phones yet" instead of saying it was waiting.
Installing the APK fresh on a just-booted emulator found one more: Android recreates the app's activity when it
applies new system colours or overlays, which it can do right after an install, and each new activity started a
fresh Flutter engine. That reset a running mesh, and the camera plugin crashed if it answered the engine it had just
left. The app now keeps one engine for the process, so the mesh carries on and nothing crashes.

### Simulator (laptop processes, not phones)

`dart run bin/sim.dart --scale`, 300 synthetic convolution chunks, encryption on. These are laptop numbers, not
phone results.

| Nodes | Wall (ms) | Chunks/s | Speed-up | Lost |
|---|---|---|---|---|
| 1 | 6935 | 43.3 | 1.00x | 0 |
| 2 | 3642 | 82.4 | 1.90x | 0 |
| 3 | 2546 | 117.8 | 2.72x | 0 |

## Limitations

- Work running on a coordinator when it dies (a benchmark or a live stream) isn't carried over; start it again on
  the new coordinator. When the old coordinator comes back it finds the new one over Nearby and joins as a worker.
- A worker's address has to be reachable by the others to take over, so Android emulators behind NAT can't take
  over for real phones.
- If every chosen phone drops out, a benchmark waits for them to come back; *Cancel run* stops it.
- Live detection is limited by the camera frame rate (8 fps by default), the phones' CPUs and the Wi-Fi. Frames
  beyond that are dropped on purpose.
- All phones need to be on the same Wi-Fi (or one phone's hotspot). There's no internet relay.
- iOS has only been tested on the Simulator. A real iPhone camera stream still needs checking, and an iPhone worker
  has to stay in the foreground.
- Keys are static (no forward secrecy) and there are no user accounts.
- The models are fixed (one detector, one sound classifier); a new kind of task needs a new handler.

## AI tools and third-party credits

I used Claude Code (Anthropic) as a coding assistant. I designed the system, directed the work and reviewed the
code.

**App** (`app/pubspec.yaml`): flutter, cupertino_icons, flutter_riverpod, nsd, device_info_plus, battery_plus,
network_info_plus, shared_preferences, uuid, wakelock_plus, mobile_scanner, qr_flutter, animations,
permission_handler, path_provider, share_plus, mesh_core (local), tflite_flutter, camera, record, app_links, image,
crypto. Dev: flutter_test, flutter_lints, flutter_launcher_icons.

**mesh_core** (`packages/mesh_core/pubspec.yaml`): cryptography. Dev: lints, test.

**Simulator** (`tools/sim/pubspec.yaml`): mesh_core (local). Dev: lints.

**Models** (both Apache-2.0, details in `app/assets/models/README.md`):
- EfficientDet-Lite0 object detector (quantized, with detection post-processing built in; 90-slot COCO label map),
  from Google's TF Lite Task Library model zoo.
- YAMNet audio classifier from Google's MediaPipe models, with labels from the TensorFlow Models AudioSet class map.

**Fonts and icons:** Inter and Inter Tight under the SIL Open Font License 1.1 (`app/assets/fonts/OFL.txt`), and the
Lucide icon font (lucide.dev) under the ISC licence (`app/assets/fonts/LUCIDE_LICENSE.txt`). The 39 icons used are
listed in `app/lib/ui/icons.dart`.

## License

MIT, see [LICENSE](LICENSE). Third-party parts keep their own licenses: the EfficientDet-Lite0 and YAMNet models are
Apache-2.0, the Inter fonts are SIL OFL 1.1, the Lucide icon font is ISC, and the pub.dev packages are under their
own licenses.
