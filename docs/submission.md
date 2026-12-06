# SNH'26 submission kit

Form: https://snh.hiringspectov.com/submission/ (closes **6 December 2026**, end of day).

The text in each box below is plain text, ready to paste into the form field of the same name (no Markdown, so
nothing shows up as asterisks). Fill the personal fields yourself: Registration ID and Project ID (SNH says to use
the registered email for both if you have no ID), full name, email and mobile.

## Problem Statement

```text
SNH-AD-04, DeviceMesh: Phones That Cooperatively Become One Computer (App Development track).

Smartphones around us each have a CPU, a camera, a microphone, sensors, storage and network connectivity, yet mobile apps treat every phone as an isolated computer. A drawer of old phones is idle compute and sensing that nobody can pool without a server, an account or a rooted device. The challenge is a secure system in which nearby phones temporarily form a cooperative computing and sensing mesh and run one distributed application, coping with discovery, capability negotiation, task partitioning, latency, intermittent connectivity, privacy, device failure and workload migration.
```

## Proposed Solution

```text
DeviceMesh is a Flutter app (Android and iOS) plus a pure-Dart mesh engine. Phones on the same Wi-Fi pair with one QR code (or Nearby discovery plus a code) and then work as one mesh, with no server, account or internet.

Discovery and pairing: the coordinator phone advertises over mDNS/NSD and shows a QR invite. The 80-bit join code never crosses the network: both sides prove it with HMACs, keys are agreed with X25519 + HKDF, and every message is AES-256-GCM encrypted with a replay guard and key pinning.

Capability negotiation: each phone reports its cores, a CPU benchmark, RAM, battery and charging state, camera, microphone and on-device AI models, refreshed every 10 s.

Distributed execution: one phone's camera or microphone streams to the coordinator, which splits the work into chunks and schedules each on the phone expected to finish it soonest (measured compute time per task, queue length, round-trip time and battery). Every phone runs on-device TFLite models (EfficientDet-Lite0 object detection, YAMNet sound classification), and every result is tagged with the phone that computed it.

Mesh Scene, one app across phones: one phone's camera and another phone's microphone stream at the same time, every consenting phone computes, and one timeline shows what was seen and heard, which phone sensed it and which computed it. If the camera or mic phone stops sharing or drops out, the stream moves to another phone that shares that sensor; if none does, it waits and resumes by itself when one does, never switching on a sensor its owner has not shared. Sentry turns this into a no-cloud room monitor: when one phone's camera sees a person and another phone's microphone hears a voice or a loud noise, the mesh raises one alert with a snapshot, kept in memory only.

Failure handling and migration: 1 s heartbeats; a silent phone is declared dead in 3 s and its work is requeued, with no lost chunks. If the coordinator itself dies, the surviving phone with the lowest id takes over after confirming it is really gone (not just its own Wi-Fi), and a split mesh heals itself. Phones reconnect on their own, and a foreground service keeps them reachable in the background.

Privacy: camera, microphone and compute are separate consents, enforced on both ends. Data stays on the local network; frames are processed in memory.

Measured on three real devices (OnePlus Nord CE4 Lite, Samsung Galaxy Tab A8, Samsung Galaxy M13): 12.7, 6.8 and 3.8 fps alone and 21.8 fps together (94 % of the sum) on a 100-frame dataset, 0 of 100 frames lost when a device was cut off mid-run (detected in about 3 s), and a dead coordinator replaced by another phone in about 3 s, with no measurable cost for encryption. The demo video shows three-phone runs at 17.9 and 20.7 fps, the cut-off phone with 0 lost and a 3.2 s coordinator takeover, all live.
```

## Technologies Used

This field is a single line, so paste the list:

```text
Flutter, Dart, Riverpod, Kotlin (Android foreground service), WebSockets, mDNS/NSD, QR (qr_flutter, mobile_scanner), X25519, HKDF-SHA256, HMAC, AES-256-GCM (cryptography), TensorFlow Lite (tflite_flutter), EfficientDet-Lite0, YAMNet, camera, record, device_info_plus, battery_plus, network_info_plus, flutter_test, Dart test
```

## Links

| Field | Paste |
|---|---|
| PPT (Drive link) | the Drive link to `DeviceMesh-SNH26.pdf`, shared "Anyone with the link: Viewer" |
| GitHub / source code repository link | https://github.com/aakashkamal/devicemesh |
| Demo video | https://youtu.be/qrgl-bTeEaA |

## Before pressing Submit

- [ ] Deck PDF and video open in a private browser window without signing in.
- [ ] The Drive file is the latest export of the deck.
- [ ] `main` on GitHub has the latest commits.
