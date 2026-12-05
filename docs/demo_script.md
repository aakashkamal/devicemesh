# Demo video script (four phones, target 4:40, hard limit 5:00)

Phones (all four compute):

- **A = coordinator + compute**, the fastest phone (OnePlus Nord CE4 Lite)
- **B = camera sharing** (for Mesh Scene and the bench dataset)
- **C = microphone sharing**
- **D = compute only**

Format: 50/50 split screen (see `docs/HANDOFF.md` section 7). Left half: A's screen, plus the screen of the phone
the beat is about (B, C or D). Right half: a handheld camera on the four phones on the table, for the physical
moments (scanning the QR, Wi-Fi off, force-stopping an app, pointing B at people and objects, talking to C).
Each row names the SNH-AD-04 requirement it proves, so the judges can tick them off; use it as the lower-third
caption.

Numbers marked ⟨…⟩ come from the four-phone run (README "Real phones" table).

| Time | On screen | Say | Proves |
|---|---|---|---|
| 0:00-0:20 | Four phones on the table, app role screens | "Phones around us each have a CPU, a camera and a mic, but apps treat every phone as an island. DeviceMesh lets nearby phones form one secure computer over plain Wi-Fi. No server, no account, nothing leaves the room." | Problem |
| 0:20-0:45 | A: *Start a mesh* (QR + code). B: *Join a mesh*, the mesh already listed under **Nearby**. C and D scan A's QR; three phones appear on A's topology | "A starts a mesh. B finds it on its own, by mDNS discovery. C and D just scan the code." | Device discovery |
| 0:45-1:00 | D (before joining): type a wrong code, "Not allowed to join". Then scan the QR | "Wrong code: refused. The code never crosses the network; both sides prove they know it, then every message is AES-256-GCM encrypted." | Security controls |
| 1:00-1:15 | A: Nodes sheet, tap B: cores, benchmark score, battery, camera, mic, models | "When a phone joins it tells A what it can do: cores, speed, battery, sensors, which AI models it has." | Capability negotiation |
| 1:15-1:30 | B: Camera sharing on. C: Microphone sharing on. D: only Compute | "Each owner decides what is shared. Camera, mic and compute are separate switches, enforced on both ends." | Privacy |
| 1:30-2:30 | A: Mesh tab, **Mesh Scene**. Camera from B, microphone from C, *Start scene*. B pointed at people and objects, someone talks near C. Boxes on B's frame, "Hearing: Speech" from C, the timeline filling with "B camera → computed on D", "C mic → computed on A"; "Who processed" bar shows all four phones | "This is one application running on four phones: B's camera, C's microphone and the processors of all four. Every event in the timeline says which phone sensed it and which phone computed it." | Distributed execution, task partitioning, sensing mesh |
| 2:30-2:55 | Still in Scene: pull D's Wi-Fi for ~10 s, then back. A marks D offline; the share bar moves to A, B and C; D rejoins by itself | "D drops off. Within seconds A marks it offline and its work moves to the others; the scene never stops. D comes back by itself." | Intermittent connectivity, workload migration |
| 2:55-3:05 | A: *Stop scene*, both streams end | "Stop ends the camera and the mic together." | |
| 3:05-3:40 | A: Bench. Run on all four phones (100 frames). Run again and force-stop D mid-run: "0 lost", detection and recovery times. Scaling bars | "Batch work: 100 frames split over four phones, ⟨4-phone fps⟩ frames a second. Kill a phone mid-run: its frames move and nothing is lost." | Workload distribution, device failure, result aggregation |
| 3:40-4:15 | Force-stop the app on A (the coordinator). One survivor shows "took over"; the others rejoin it; reopen A, it joins the new coordinator | "Even the coordinator can die: a surviving phone takes over in seconds and the rest rejoin it." | Device failure (coordinator) |
| 4:15-4:40 | README results table or closing slide: ⟨per-phone fps⟩ alone → ⟨4-phone fps⟩ together; 0 lost; encryption cost ~0 | "Measured on these four phones: ⟨summary⟩, with zero lost work. DeviceMesh: phones that cooperatively become one computer." | Impact |

## Pre-recording checklist
- [ ] Latest release APK on all four phones (`flutter build apk --release --target-platform android-arm,android-arm64`, `adb install -r`).
- [ ] All phones on the same Wi-Fi; the laptop hotspot / other saved networks set to not auto-connect (after a Wi-Fi toggle the OnePlus once joined the laptop hotspot instead).
- [ ] Do Not Disturb on, screen timeout 10 min+, brightness high, phones charged or on power.
- [ ] Notification permission allowed on all four (the "DeviceMesh" notification keeps the mesh alive in the background).
- [ ] Camera permission on B, microphone permission on C, granted beforehand.
- [ ] Bench dataset captured beforehand (Bench tab, 100 frames from B's camera, pointing at a room with people/objects).
- [ ] "Reset mesh" on A once, so no test phones from earlier sessions are listed.
- [ ] One full rehearsal; keep the takes short, cut between sections.
- [ ] Upload unlisted to YouTube or to Google Drive ("anyone with the link can view") and test the link in a private window.
