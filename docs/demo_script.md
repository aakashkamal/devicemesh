# Demo video script (three devices, target 4:40, hard limit 5:00)

Devices (all three compute):

- **A = OnePlus Nord CE4 Lite**: coordinator, the fastest device, and the mesh's network hub
- **B = Samsung Galaxy Tab A8**: camera (front camera facing you for Mesh Scene)
- **C = Samsung Galaxy M13**: microphone

**Recording setup (one Mac):** the Mac's camera films the desk: the three devices, your hands and upper body.
The Mac records all three screens at the same time over USB (`scrcpy --record`) and the camera (`ffmpeg`), so all
four recordings share one clock. Tap a phone screen firmly once at the start of each take (sync mark). Final
layout: left half the three screen recordings (OnePlus large, tablet and M13 beside it), right half the camera.
Record the voice-over afterwards over the edit. Step-by-step operator steps per take: [recording_runbook.md](recording_runbook.md); `tools/record_demo.sh start <take>` / `stop` records all four sources. Each row names the SNH-AD-04 requirement it proves; use it as
the lower-third caption.

| Time | On screen / on the desk | Say | Proves |
|---|---|---|---|
| 0:00-0:20 | Three devices on the desk, app role screens | "Phones around us each have a CPU, a camera and a mic, but apps treat every phone as an island. DeviceMesh lets nearby phones form one secure computer over plain Wi-Fi. No server, no account, nothing leaves the room." | Problem |
| 0:20-0:45 | A: *Start a mesh* (QR + code). B: *Join a mesh*, the mesh already listed under **Nearby**. C scans A's QR; both appear on A's topology | "The OnePlus starts a mesh. The tablet finds it on its own, by mDNS discovery. The M13 just scans the code." | Device discovery |
| 0:45-1:00 | C (before scanning): type a wrong code, "Not allowed to join". Then scan the QR | "Wrong code: refused. The code never crosses the network; both sides prove they know it, then every message is AES-256-GCM encrypted." | Security controls |
| 1:00-1:15 | A: Nodes sheet, tap the tablet: cores, benchmark score, battery, camera, mic, models | "When a device joins it tells the coordinator what it can do: cores, speed, battery, sensors, which AI models it has." | Capability negotiation |
| 1:15-1:30 | B: Camera sharing on. C: Mic sharing on | "Each owner decides what is shared. Camera, mic and compute are separate switches, enforced on both ends." | Privacy |
| 1:30-2:30 | A: Mesh tab, **Mesh Scene**. Camera from the tablet, *Front camera*, microphone from the M13, *Start scene*. You face the tablet and talk near the M13. Boxes ("person"), "Hearing: Speech", the timeline filling with "Tab A8 camera → computed on OnePlus Nord" and "Galaxy M13 mic · computed there" | "This is one application running on three devices: the tablet's camera, the M13's microphone, and the processors of the mesh. Every event says which device sensed it and which device computed it." | Distributed execution, task partitioning, sensing mesh |
| (in 1:30-2:30) | Arm **Sentry** (Voice). Lean out of view, then come back into view and speak: the two condition pills light up and the "Person + Speech" alert slides in with your snapshot | "And because the mesh fuses senses across devices, it can act on them: when the tablet sees a person and the M13 hears a voice, Sentry raises one alert. No cloud, nothing recorded." | Result aggregation across devices, privacy |
| 2:30-2:40 | Still in Scene: turn Camera sharing off on the tablet. The camera moves to the M13 by itself ("Camera moved to Galaxy M13 · Galaxy Tab A8 stopped sharing"); turn it back on | "If a phone stops sharing, the scene doesn't stop: the camera moves to another phone that shares one." | Workload migration (sensors) |
| 2:40-2:55 | Turn the M13's Wi-Fi off for ~10 s, then back on. A drops it, the camera and mic it was giving move to the tablet; the M13 rejoins by itself | "The M13 loses Wi-Fi. The mesh notices within seconds, its camera and microphone move to the tablet, and the M13 knows it is the one offline, so it does not start a rival mesh, and it comes back by itself." | Intermittent connectivity, device failure |
| 2:55-3:05 | A: *Stop scene*, both streams end | "Stop ends the camera and the mic together." | |
| 3:05-3:40 | A: Bench. Run on all three (100 frames, ~5 s). Run again with *Kill test* on and turn on airplane mode on the phone the app names, mid-run: "0 lost", "detected in 3 s, recovered in 0.2 s". Scaling bars | "Batch work: 100 frames split over three devices, about 22 frames a second, faster than any one alone. Kill one mid-run: its frames move and nothing is lost." | Workload distribution, device failure, workload migration, result aggregation |
| 3:40-4:15 | Force-stop the app on A (the coordinator). Within ~3 s the M13 shows "Coordinating" and the tablet's header names it; reopen A, *Start a mesh*, it joins the M13 by itself | "Even the coordinator can die: another device takes over in about two and a half seconds, and the old one rejoins when it comes back." | Device failure (coordinator) |
| 4:15-4:40 | README results table or closing slide: 12.7 + 6.8 + 3.8 fps alone → 21.8 fps together; 0 lost; encryption cost ~0 | "Measured on these three devices: 94 % of the sum of each alone, with zero lost work. DeviceMesh: phones that cooperatively become one computer." | Impact |

Note for the live parts: the scheduler sends each live frame to the device that will answer soonest, so in live
Vision the fast OnePlus does most frames itself and the others take over when it is busy or gone. Bench is where
all three visibly share the work.

## Pre-recording checklist
- [ ] Latest release APK on all three (`flutter build apk --release --target-platform android-arm,android-arm64`, `adb install -r`).
- [ ] All three on the same Wi-Fi; the Windows laptop hotspot off (phones auto-joined it after a Wi-Fi toggle).
- [ ] Do Not Disturb on the three devices and the Mac; screen timeout 10 min+; brightness high; on power.
- [ ] Camera and mic permissions granted beforehand; notification permission allowed.
- [ ] After any app restart, turn Camera sharing (tablet) and Mic sharing (M13) on again: they default to off.
- [ ] Bench dataset captured beforehand (Bench tab, 100 frames from the tablet's back camera on a lively scene).
- [ ] Tablet propped up, front camera facing you, about 1 m away so your head, shoulders and upper body are in frame: a face filling the frame is often detected as "cat" or "dog" by the small detector. Center Stage off on the Mac camera.
- [ ] Sentry: for each alert, start out of view and silent for 10 s+, then come into view and talk (one event, one alert).
- [ ] "Reset mesh" on A once, so no devices from earlier sessions are listed.
- [ ] One full rehearsal; keep the takes short, cut between sections.
- [ ] Upload unlisted to YouTube or to Google Drive ("anyone with the link can view") and test the link in a private window.
