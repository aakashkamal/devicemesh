# Demo video script (two phones, target 4:30, hard limit 5:00)

Phones: **A = OnePlus Nord CE4 Lite** (coordinator, faster) and **B = Samsung Galaxy M13** (camera + worker).
Record A's screen with its built-in screen recorder; film the table with a second camera (or B's screen) for
the physical moments (killing an app, Wi-Fi off). Each row names the SNH-AD-04 requirement it proves, so the
judges can tick them off.

| Time | On screen | Say | Proves |
|---|---|---|---|
| 0:00-0:20 | Both phones on the table, app role screens | "Phones around us each have a CPU, a camera and a mic, but apps treat every phone as an island. DeviceMesh lets nearby phones form one secure computer over plain Wi-Fi. No server, no account, nothing leaves the room." | Problem |
| 0:20-0:45 | A: *Start a mesh* (QR + code). B: *Join a mesh*, the mesh already listed under **Nearby** | "A starts a mesh. B finds it on its own: discovery over mDNS." | Device discovery |
| 0:45-1:05 | B: type a wrong code, "Not allowed to join". Then scan A's QR, B turns green on A's topology | "Wrong code: refused. The code never crosses the network; both sides prove they know it, then every message is AES-256-GCM encrypted." | Security controls |
| 1:05-1:20 | A: Nodes sheet, tap B: cores, benchmark score, battery, camera, mic, models | "When B joined it told A what it can do: cores, speed, battery, sensors, which AI models it has." | Capability negotiation |
| 1:20-1:35 | B: turn Camera sharing on (and show Microphone off) | "Each phone owner decides what is shared: camera, mic and compute are separate switches, enforced on both phones." | Privacy |
| 1:35-2:20 | A: Vision, Start. Live boxes; "computed by" pill switches between phones; "Who processed frames" bars; fps and p95 | "B's camera streams frames; both phones run the object detector; every result is tagged with the phone that computed it. One application, using B's camera and both phones' processors." | Task partitioning, distributed execution, latency |
| 2:20-2:50 | Pull B's Wi-Fi (or airplane mode) for ~10 s, then back | "B drops off: within 3 seconds A marks it offline and keeps going alone. B comes back by itself, no code needed." | Intermittent connectivity |
| 2:50-3:30 | A: Bench. Run on both phones (100 frames, ~7 s). Run again and force-stop B mid-run: "0 lost", "detected in 3 s, recovered in 0.3 s". Show Scaling bars | "Batch work: 100 frames split across the phones. Kill a phone mid-run: its frames move to the other phone and nothing is lost." | Workload distribution, device failure, workload migration, result aggregation |
| 3:30-4:00 | Force-stop the app on A (the coordinator). B shows "took over" and becomes coordinator; reopen A, it joins B | "Even the coordinator can die: the surviving phone takes over in seconds and the other phone rejoins it." | Device failure (coordinator) |
| 4:00-4:15 | A: Sound screen with mic sharing on | "The same pipeline works for audio: a sound classifier on microphone windows." | Sensing mesh |
| 4:15-4:30 | README results table or closing slide: 3.8 + 10.3 fps alone -> 14.0 fps together; 0 lost; encryption cost ~0 | "Measured on these two phones: together they do 99 % of the sum of each alone, with zero lost work. DeviceMesh: phones that cooperatively become one computer." | Impact |

## Pre-recording checklist
- [ ] Latest release APK on both phones (`flutter build apk --release --target-platform android-arm,android-arm64`, `adb install -r`).
- [ ] Both phones on the same Wi-Fi; the laptop hotspot / other saved networks set to not auto-connect (after a Wi-Fi toggle the OnePlus once joined the laptop hotspot instead).
- [ ] Do Not Disturb on, screen timeout 10 min+, brightness high, both phones charged or on power.
- [ ] Notification permission allowed (the "DeviceMesh" notification keeps the mesh alive in the background).
- [ ] Camera and microphone permissions granted on both phones beforehand.
- [ ] Bench dataset captured beforehand (Bench tab, 100 frames, camera pointing at a room with people/objects).
- [ ] "Reset mesh" on the coordinator once, so no test phones from earlier sessions are listed.
- [ ] One full rehearsal; keep the takes short, cut between sections.
- [ ] Upload unlisted to YouTube or to Google Drive ("anyone with the link can view") and test the link in a private window.
