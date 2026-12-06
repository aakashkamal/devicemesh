# SNH'26 submission kit

Form: https://snh.hiringspectov.com/submission/ (closes **6 December 2026**).
Fill the personal fields yourself (Registration ID, Project ID, full name, email, mobile). The text below is
ready to paste.

## Problem statement

SNH-AD-04, DeviceMesh: Phones That Cooperatively Become One Computer (App Development track).

Millions of smartphones around us each have a CPU, GPU, camera, microphone, sensors, storage and network
connectivity, yet mobile apps treat every phone as an isolated computer. A drawer of old phones is idle
compute and sensing that nobody can pool without a server, an account or a rooted device. The challenge is a
secure system in which nearby phones temporarily form a cooperative computing and sensing mesh and execute one
distributed application, coping with discovery, capability negotiation, task partitioning, latency,
intermittent connectivity, privacy, device failure and workload migration.

## Proposed solution

DeviceMesh is a Flutter app (Android and iOS) plus a pure-Dart mesh engine. Phones on the same Wi-Fi pair with
one QR code (or Nearby discovery plus a code) and then behave like one computer:

- **Discovery and pairing:** the coordinator advertises over mDNS/NSD and shows a QR invite. The 80-bit join
  code never crosses the network: both sides prove it with HMACs, keys are agreed with X25519 + HKDF, and
  every message is AES-256-GCM encrypted with a replay guard and key pinning.
- **Capability negotiation:** each phone reports cores, a CPU benchmark, RAM, battery and charging state,
  camera, microphone and on-device AI models, refreshed every 10 s.
- **Distributed execution:** one phone's camera or microphone streams to the coordinator, which splits the
  work into chunks and schedules each one on the phone expected to finish it soonest (measured compute time
  per task, queue length, round-trip time and battery). Every phone runs on-device TFLite models
  (EfficientDet-Lite0 object detection, YAMNet sound classification), and every result is tagged with the
  phone that computed it.
- **Mesh Scene, one app across phones:** one phone's camera and another phone's microphone stream at the same
  time, every consenting phone computes, and one fused timeline shows what was seen and heard, which phone
  sensed it and which phone computed it. If the camera or mic phone stops sharing or drops out, the stream moves
  to another phone that shares that sensor; if none does, it waits and resumes by itself when one does, never
  switching on a sensor its owner has not shared. Sentry turns it into a no-cloud room monitor: when one device's camera
  sees a person and another device's microphone hears a voice or a loud noise, the mesh raises one alert with a
  snapshot, kept in memory only.
- **Failure handling and migration:** 1 s heartbeats; a silent phone is declared dead in 3 s and its work
  is requeued, with no lost chunks. If the coordinator itself dies, the surviving phone with the lowest id takes
  over after confirming it is really gone (not just its own Wi-Fi), and a split mesh heals itself
  automatically. Phones reconnect on their own, and a foreground service keeps them reachable in the background.
- **Privacy:** camera, microphone and compute are separate consents, enforced on both ends. Nothing leaves
  the LAN; frames are processed in memory.

Measured on three real devices (OnePlus Nord CE4 Lite, Samsung Galaxy Tab A8, Samsung Galaxy M13): 12.7,
6.8 and 3.8 fps alone, 21.8 fps together (94 % of the sum) with 0 of 100 frames lost; a device killed mid-run
detected in 3.1 s and its work recovered in 0.2 s; a dead coordinator replaced by another phone in about 2.5 s;
and no measurable cost for encryption.

## Technologies used

Flutter (Dart 3) for Android and iOS; Riverpod state management; a custom pure-Dart mesh engine (`mesh_core`:
coordinator, scheduler, aggregator, failover) over WebSockets; mDNS/NSD (`nsd`) discovery; QR pairing
(`qr_flutter`, `mobile_scanner`); X25519, HKDF-SHA256, HMAC and AES-256-GCM (`cryptography`); TensorFlow Lite
(`tflite_flutter`) with EfficientDet-Lite0 and YAMNet; camera (`camera`) and microphone (`record`) streaming;
an Android foreground service (Kotlin) with Wi-Fi and wake locks; `device_info_plus`, `battery_plus`,
`network_info_plus`; Dart `test` plus Flutter widget and golden tests, a multi-process laptop simulator, and
on-device testing with adb.

## Links to paste

| Field | What to paste | Status |
|---|---|---|
| PPT (Drive link) | PDF of the deck, shared "Anyone with the link: Viewer" | export the deck, upload, test in a private window |
| GitHub / source code | https://github.com/aakashkamal/devicemesh | push `main`; release `v1.0.0` with the APK |
| Demo video | YouTube (unlisted) or Drive link, max 5 min | follow `docs/demo_script.md` |

## Final checks before pressing Submit
- [ ] `main` on GitHub has the latest fixes; README results table filled; `tools/check.sh` passes.
- [ ] GitHub Release `v1.0.0` with the universal release APK attached, so judges can install it.
- [ ] Deck PDF and video links open in a private browser window without signing in.
- [ ] Video under 5:00.
- [ ] Track: App Development; problem SNH-AD-04.
