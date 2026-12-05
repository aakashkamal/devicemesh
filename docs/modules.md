# Module guide (judge Q&A prep)

Each module: what it is in plain English, then a likely judge question and answer.

## mesh_core (pure Dart, `packages/mesh_core/lib/src`)

### protocol/message.dart, protocol/codec.dart
Defines the 16 message types and the Envelope (type, from, to, seq, ts, JSON payload, optional binary).
The codec turns an envelope into a WebSocket frame: JSON text, or a binary frame when bytes ride along.
An async codec interface lets the encrypted codec plug in without touching coordinator or worker.
Malformed frames throw FormatException and are dropped.
Plain codec is only used before pairing completes (and when encryption is switched off for measurement).
- Q: Why not gRPC or HTTP? A: WebSockets give one long-lived bidirectional link per phone with no code generation, and work the same on Android and in the pure-Dart simulator.

### transport/peer_connection.dart
Wraps a WebSocket with a codec, send sequence numbers and a replay check.
Incoming and outgoing frames go through serial async chains so AES-GCM never reorders messages.
Counts bytes, replays, undecodable and unauthenticated frames.
Has test hooks to tamper with or replay frames.
- Q: How do you stop replay? A: Inner sequence must equal the outer one and strictly increase; anything else is dropped and counted.

### security/identity.dart, security/crypto.dart
Identity is an X25519 key pair; the join code is 80 random bits shown as 16 characters.
The worker proves it knows the code with an HMAC bound to both public keys, node id and a nonce; the coordinator confirms back.
Session keys come from X25519 + code + nonces through HKDF into one AES-256-GCM key per direction.
The coordinator pins node id to public key and can rotate the code.
The QR invite carries host, port, coordinator public key and code.
- Q: Is the QR safe to show? A: It contains the code, so treat it like a password: show it only to phones you want in, and rotate it afterwards. Typing host+code is also safe because a fake server cannot produce the confirmation.

### coordinator/registry.dart
The coordinator's table of nodes: capabilities, consent, alive/suspect/dead, smoothed RTT, in-flight chunks, completed count.
RTT is an EWMA with alpha 0.3.
Includes the coordinator's own local worker node.
Pure data; no networking.
- Q: What happens to a dead node's record? A: It stays (marked dead) so the UI can show it red and it can rejoin.

### coordinator/scheduler.dart
Pure policy: picks the best eligible node for each chunk.
Score = batteryFactor x 1000 / ((inflight+1) x measured computeMs + RTT); see README "Scheduling".
Eligibility: alive, below in-flight cap, consent granted, model supported, allowed by whitelist.
Ties break on lowest node id so tests are deterministic.
- Q: Why not round-robin? A: Phones differ by several times in speed and battery; the score sends more to fast, charged, close phones and less to loaded ones.

### coordinator/aggregator.dart
Collects results for one job, keyed by chunk id, accepting the first result only.
Duplicates (from retries) are counted and ignored.
Builds the report: wall time, throughput, p50/p95 latency, per-node counts, requeues, lost, CSV.
Results come back in index order.
- Q: How do you know nothing is lost? A: lost = chunks without a result at the end; the simulator and checks require 0.

### coordinator/live_stream.dart
A live stream is sensor frames from one node processed by whichever nodes are best.
Keeps statistics: fps in/out, latency, drops.
Keeps only 2 unassigned frames per stream (oldest dropped) so latency stays low.
Frames held by a node that dies are retried once if under 1 s old, else dropped and counted.
- Q: Why drop frames? A: For live video fresh beats complete; a backlog would show the past.

### coordinator/metrics.dart
Records measurements: pairing timeline per node, failovers (detection and recovery time), per-node chunk counts, battery samples, crypto time and bytes, stream summaries.
Renders them as CSV sections.
Everything shown in Settings comes from here, nothing is estimated.
- Q: How is crypto overhead measured? A: Cumulative encrypt/decrypt microseconds and bytes per node, plus the `--crypto-compare` simulator run with encryption off.

### coordinator/coordinator.dart
The hub: WebSocket server, handshake, registry, heartbeat timer, scheduling loop, requeue logic, live streams, consent handling.
Rejects peers that fail the proof ("unpaired") or a policy ("denied").
Dead after 3 missed 1 s beats; chunk timeout 15 s.
Runs an in-process local worker; supports code rotation and optional standby failover.
- Q: What if the coordinator dies? A: Failover (workers promote the lowest id) is implemented and tested in core and the simulator but not enabled in the app yet.

### worker/worker.dart, worker/task.dart
A worker connects, pairs, sends caps, answers heartbeats and runs assigned chunks through registered handlers.
Sensor sources (camera, mic) start and stop on request and only if consent allows.
Reconnects with exponential backoff.
Handler errors are reported back instead of crashing.
- Q: Can the coordinator force the camera on? A: No; the worker checks its own consent before starting a sensor.

### model/capabilities.dart, config.dart, discovery.dart, node/benchmark.dart
Capabilities and consent data classes; MeshConfig holds every timing and limit; Discovery is an interface (NSD in the app, fixed list in tests); benchmark.dart is the CPU micro-benchmark whose score feeds the scheduler.
- Q: Is the bench score real? A: Yes, a measured Mops/s from a CPU loop run on the device.

## app (Flutter, `app/lib`)

### ml/ (models.dart, image_utils.dart, labels.dart)
Loads the TFLite detector and sound classifier and wraps them as task handlers `detect` and `sound`.
Converts NV21 camera frames to letterboxed RGB, rotates them, decodes outputs adapting to tensor order.
Inference runs in a background isolate and calls are serialised.
Labels are bundled text files.
- Q: Which models? A: EfficientDet-Lite0 int8 (COCO, 80 labels) and YAMNet (521 AudioSet classes), both Apache-2.0.

### sensors/ (camera_source.dart, mic_source.dart)
Camera: back-camera NV21 frames throttled to a requested fps (default 8, 1-30).
Mic: 16 kHz mono PCM16 windows of 15600 samples about every second.
Both implement the core SensorSource interface.
- Q: Why NV21 on the wire? A: It is the camera's native format, so no per-frame conversion on the sender.

### services/
- coordinator_controller.dart: starts the coordinator on port 47800, publishes NSD, exposes state/invite, rotation.
- worker_controller.dart: join flow (QR/nearby/manual), runs the worker, keeps the last invite for Rejoin.
- live_controller.dart: Vision and Sound stream state (detections, fps, per-node share).
- bench_controller.dart: records the frame dataset and runs batch benchmark runs.
- nsd_discovery.dart, device_profile.dart, ml_provider.dart, models.dart, providers.dart: discovery adapter, device identity/caps, shared ML instance, UI view models, Riverpod wiring.
- Q: Where is state kept? A: Riverpod notifiers; mesh_core stays UI-free.

### screens/
Role chooser, join (scanner + nearby + manual sheets), coordinator shell with tabs Mesh, Vision, Bench, Settings (Sound pushed from a tile), worker status screen, and sheets (invite QR, event log, node details, security).
The topology view draws nodes with live packets.
- Q: What does the security sheet show? A: Real counters: rejected peers, dropped frames, replays, crypto time.

### ui/
Reusable design-system widgets from `docs/design.md`: glass surfaces, tiles, dock, toggles, status dots/rings, sheets, skeleton loaders, topology view, motion helpers.
- Q: Why a custom kit? A: A consistent calm look and real loading, empty and error states.

### theme/, main.dart, app.dart
Tokens (colors, type), theme and app root with deep-link handling (`devicemesh://join`, `devicemesh://coordinate`).
- Q: Why deep links? A: They let QR scanners, other apps and the e2e script start pairing.
