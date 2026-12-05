# DeviceMesh: handoff and submission plan

Written 5 December 2026 so work can continue from another machine / Claude account.
**Submission deadline: 6 December 2026** (form: https://snh.hiringspectov.com/submission/).
Everything below is in this repo on `main`.

## 1. Where things stand

### Done
- **Real-phone test campaign** (5 Dec, Samsung Galaxy M13 5G `SM-M136B` Android 14 32-bit + OnePlus Nord CE4 Lite
  `CPH2661` Android 16, same 5 GHz Wi-Fi, Battery Saver on). Functional, failure, security, load, performance and a
  10-minute soak. Results are in the README "Measured results / Real phones" table.
- **Fixes for everything the campaign found** (commits `4a81079`, `6a5c767`, `b562828` and the handoff commit):
  1. Split-brain: a worker only takes over after probing the coordinator (`GET /mesh`); never when it is itself
     offline (no LAN interface, or ENETUNREACH/EPERM, e.g. Battery Saver firewall), never while the coordinator
     still answers; time the worker itself was frozen does not count (`packages/mesh_core/lib/src/worker/worker.dart`).
  2. Split meshes heal: `/mesh` reports `nodeId`, `epoch`, `online`; `MeshCoordinator.shouldYieldTo`; a
     coordinator with no phones auto-joins the winner it sees over Nearby (`app/lib/services/coordinator_controller.dart` `_maybeMerge`).
  3. Android foreground service `MeshService.kt` (connectedDevice type, notification, low-latency Wi-Fi lock,
     partial wake lock) started while coordinating or working, so Battery Saver / OEM freezers don't cut a
     backgrounded phone off.
  4. Coordinator re-reads its LAN address every 5 s (invite/QR and Nearby advert follow Wi-Fi changes).
  5. Rejoin refreshes a stale coordinator key from `/mesh`; saved invite updated when key/code change; joins retry on
     timeouts/503 with a "busy" message; failed join releases the standby port.
  6. Live latency corrected for each phone's clock offset (NTP-style from heartbeats; phones were ~0.4 s apart).
  7. `taskCancelled` worker event: worker UI no longer stuck on "Working".
  8. Scheduler: score = battery x 1000 / ((inflight+1) x measured compute ms per task kind + RTT); unmeasured phones
     assumed as fast as the fastest measured one. (Old bench/RTT formula made the coordinator take ~all frames.)
  9. Left phones removed at once, dead ones after 10 min; "Forget" offline paired phones (Security sheet);
     topology shows at most 12 phones + "+N more".
  10. Flood limits: 4 unpaired connections per LAN host, oldest idle unpaired connection evicted when all 16 slots
      are full, HTTP idle timeout 10 s; worker standby port answers 503 until promoted.
  11. Rejection race (unit test that always failed) fixed.
  12. Build on current Flutter: `lucide_icons` (no longer compiles) replaced by `app/lib/ui/icons.dart` + bundled
      `app/assets/fonts/lucide.ttf`; `app/pubspec.lock` and `tools/sim/pubspec.lock` committed; gradle.properties
      fixes (tflite JVM target, Kotlin incremental across drives); universal release APK phone ABIs only.
  13. Tooling/UI: `tools/check.sh` runs pub get first and skips the SIGSTOP hang scenario on Windows; sim runs on
      Windows; goldens strict only on macOS; dock clearance includes the nav-bar inset; live fps reset when a stream
      stops; scaling speed-up against the fastest single phone, same encryption setting only.
- **Tests**: `tools/check.sh` passes on Windows (54 mesh_core tests x3, sim crash/stream/failover/scale/crypto,
  app analyze, 41 app tests). New tests: `packages/mesh_core/test/failover_guard_test.dart`, scheduler tests.
- **Submission kit**: `docs/submission.md` (paste-ready Problem statement / Proposed solution / Technologies used),
  `docs/demo_script.md` (two-phone script), README results, `docs/deck/` (14-slide deck source, see its README).

### Not done yet (in order below)
- Fixes are **not yet verified on the phones** (they were unplugged before the re-test).
- Mesh Scene feature (decided: build it).
- Re-measure, release APK, export deck, record video, submit.

## 2. Decisions already made by the owner
- **Build "Mesh Scene"** (section 4).
- **Push everything to `main`** (done with this commit).
- **Demo video: 50/50 split screen**: one half the phones' screen recordings, the other half a handheld camera
  filming the real phones (section 7).
- The personal form fields (Registration ID, Project ID, full name, email, mobile) are filled by the owner.

## 3. Setup on the new machine (Mac)
```
git clone https://github.com/aakashkamal/devicemesh.git && cd devicemesh
flutter --version          # was built/tested with Flutter 3.47.5 / Dart 3.13.4; any recent stable should work
tools/check.sh             # full gate; on macOS the screen goldens are compared strictly
```
- If a golden fails on macOS, open `app/test/failures/` and compare. Intentional changes since the goldens were made:
  the Security sheet can show a "Forget" button next to OFFLINE paired phones, and the topology caps at 12 phones.
  If the diff is only that, run `cd app && flutter test --update-goldens` and commit the new PNGs (`docs/screens/`).
- Android SDK + adb; `brew install scrcpy` for the demo recording (section 7).
- Phone test helpers: `P1=<serial> P2=<serial> source tools/phone/adb_helpers.sh` (`ui`, `tapt`, `shot`, `flog`,
  `invite`, `join`, `wifi`). Laptop-side probes: `tools/sim/bin/attack.dart` (wrongcode, nohello, flood, bigframe,
  garbage, halfopen, http) and `tools/sim/bin/stress.dart` (N simulated workers); both take a file holding an invite URI.
- Debug builds log `DM_C`/`DM_W`/`DM_DET`/`DM_INVITE` (the invite contains the join code: keep it private).
- The previously installed app on the phones was signed with another key; the current one is the debug key from the
  Windows laptop. Building on the Mac uses the Mac's debug key, so the first install needs `adb uninstall
  com.devicemesh.devicemesh` (wipes the app's data on that phone; ask the owner first).

## 4. Next: build Mesh Scene (feature)

**Why:** SNH-AD-04's example is phone A GPU + phone B camera + phone C microphone + phone D network executing
**one** distributed application. Today Vision and Sound are separate screens. Mesh Scene runs them together as one app.

**Spec**
- New screen `app/lib/screens/scene_screen.dart`, opened from a new "Scene" tile on the coordinator home
  (`coordinator_home.dart`; tiles grid next to Vision/Sound) and pushed like `SoundScreen` in `coordinator_shell.dart`.
- Two pickers (reuse `NodePicker` from `vision_screen.dart`): **Camera from** (phones with camera consent) and
  **Microphone from** (phones with mic consent). They may be the same phone, but the demo uses different phones.
- One **Start scene** button: starts `visionProvider` on the camera phone and `soundProvider` on the mic phone
  (`LiveController.start(nodeId)` in `app/lib/services/live_controller.dart`); **Stop** stops both. The engine
  already supports several live streams at once.
- Layout: the camera frame with boxes (reuse the Vision frame widget), a strip with the current top sound labels,
  and one **fused timeline**: the coordinator's scene log (`coordinatorProvider` `.scene`, fed by
  `LiveController.announce` from both controllers), newest first, each entry showing what, which sensor phone and
  which phone computed it. Plus "who processed" share bars across both streams, and fps/p95 per stream.
- Empty/error states like Vision ("Turn on Camera sharing on a phone" / "Microphone sharing").
- Tests: a golden in `app/test/new_golden_test.dart` style (`scene_live.png`, fake states) and a widget test that
  Start calls both controllers. Keep `tools/check.sh` green.
- Docs: README "What it does" bullet; deck: add a card to `docs/deck/slides/solution.html` (or a new slide after it);
  `docs/demo_script.md`: replace the 4:00 Sound row with a Mesh Scene moment.

**Accept when** on four real phones (A = coordinator + compute, the fastest phone; B = camera sharing; C = microphone
sharing; D = compute only; all four computing) the scene runs 2+ minutes with camera from B and mic from C both
live, one fused timeline shows vision and sound events labelled with the phone that computed them, and Stop ends
both. (Changed 5 Dec: the coordinator cannot share its own camera/mic, so with two phones the sensors had to be on
the same phone; the owner now has four phones.)

**Status (5 Dec, Mac):** built. `app/lib/screens/scene_screen.dart`, "Mesh Scene" card on the Mesh tab (below the
tiles), golden `docs/screens/scene_live.png`, tests `app/test/scene_test.dart`. Scene entries now carry the source
sensor, the sensor phone and the computing phone (`SceneEntry.source/what/sensorName/computedName`). Pickers default
the microphone to a different phone than the camera. Also fixed: after a Vision/Sound stream stopped, tapping another
phone in the picker did not change the selection.

## 5. Next: verify the fixes on the two phones
Build: `cd app && flutter build apk --debug` (logs) and later `--release` for numbers. Phones on the same Wi-Fi;
make sure the OnePlus does NOT auto-join another saved network (it once joined the laptop hotspot after a Wi-Fi toggle).

| # | Test | Expected now |
|---|---|---|
| 1 | Coordinator on OnePlus, M13 joins; press Home on the **worker** for 60 s (Battery Saver on) | stays online (notification "DeviceMesh · Working for …" visible); no takeover |
| 2 | Same, press Home on the **coordinator** for 60 s / switch to another app | mesh stays up; no takeover |
| 3 | `wifi <worker> disabled` 15 s, then `enabled` | coordinator shows it offline in ~3-8 s; worker log says "this phone is offline: not taking over"; it rejoins by itself after Wi-Fi returns |
| 4 | Force-stop the coordinator app | worker takes over in ~5-8 s; reopen old coordinator → "Start a mesh" → it auto-joins the new coordinator (or shows the banner) |
| 5 | After a takeover, force-stop + relaunch a worker, tap Rejoin | joins (stale key refreshed), no "wrong or expired code" |
| 6 | Coordinator Wi-Fi off/on | invite sheet shows the new address within ~5 s; QR works |
| 7 | Vision with camera on M13 | p95 is positive and plausible (~200-700 ms); "Who processed frames" shows both phones when the coordinator is busy |
| 8 | Stop a Vision stream mid-frame | worker returns to "Idle" (not stuck on "Working"); fps reset to 0 |
| 9 | `dart run bin/stress.dart <inviteFile> 30 30` from the laptop, then let them leave | joins retry; after they leave the node list shows only real phones |
| 10 | `dart run bin/attack.dart flood <inviteFile> 40` while a phone joins | the real phone still joins |
| 11 | Bench: M13 alone, OnePlus alone, both; then both with a kill mid-run | 0 lost; record wall time/fps |

Then update the README "Real phones" table and `docs/deck/slides/results.html` with the new numbers if they changed.

## 6. Next: release and repo polish
- `tools/build_release.sh` (or `flutter build apk --release --target-platform android-arm,android-arm64`).
- GitHub → Releases → new release `v1.0.0` on `main`, attach `app/build/app/outputs/flutter-apk/app-release.apk`
  (and the split APKs), notes = the fix list above + "Install: enable unknown sources, open the APK".
- Repo About: add topics (`flutter`, `distributed-computing`, `mesh-network`, `tflite`, `android`, `hackathon`) and
  link the demo video as the website.
- `tools/check.sh` green on `main` before the final push.

## 7. Demo video: 50/50 split screen (max 5:00)
Follow `docs/demo_script.md` for the beats; this is how to film and edit it.

**Canvas** 1920x1080. **Left half (960x1080): screens.** Both phones' screen recordings side by side (each scaled to
~1000 px tall, ~460 px wide; label "Coordinator · OnePlus" / "Worker · Galaxy M13" above them).
**Right half (960x1080): real life.** Handheld camera on the same two phones on the table, so viewers see the physical
actions (scanning the QR, pulling Wi-Fi, force-stopping the app, pointing the camera at people/objects).

**Recording**
- Screens: `scrcpy -s <serial> --record=coord.mp4 --no-playback` and the same for the second phone, both started from
  the Mac at the same time (works over USB; the phones stay usable). Fallback: each phone's built-in screen recorder.
- Camera: phone/camera on a steady hand or small tripod, 1080p30 or 4K, landscape, framed on both phones.
- **Sync**: after starting all recordings, tap a phone screen hard once while the camera sees it (a visible tap/flash
  in both halves) and clap; align on that frame in the editor.
- Keep each segment short; record each beat separately if needed and cut.

**Editing** (DaVinci Resolve, CapCut or iMovie): 16:9 timeline, left track = two screen recordings scaled and placed,
right track = camera cropped to 960x1080 (center on the phones), a thin divider line. Lower-third caption per beat
naming the SNH-AD-04 requirement it proves (Discovery, Capability exchange, Security, Distributed execution,
Device failure, Workload migration, Result aggregation, Privacy). Voice-over from the script; music low or none.
End card: GitHub link + "Measured on two real phones: 14.0 fps together, 0 lost". Export 1080p H.264, check length < 5:00.
Upload unlisted to YouTube (or Drive "anyone with the link") and test the link in a private window.

**Pre-flight**: release APK on both phones, "Reset mesh" once, bench dataset captured, Do Not Disturb, brightness high,
screen timeout 10 min, both phones charged, notification permission allowed, camera pointed at a lively scene.

## 8. Submission checklist (form fields)
- Registration ID, Project ID, Full name, Email, Mobile: owner.
- Problem statement / Proposed solution / Technologies used: paste from `docs/submission.md`
  (update the numbers if section 5 changed them; mention Mesh Scene once built).
- PPT (Drive link): deck PDF (see `docs/deck/README.md`; fill name + Project ID + video link first).
- GitHub: https://github.com/aakashkamal/devicemesh (`main`, release v1.0.0 with APK).
- Demo video: the split-screen video link.
- Open every link in a private window before pressing Submit.

## 9. Judging weights (from the site) and where we score
Technical implementation 25 % (engine, security, failover, tests) · Innovation 20 % (serverless phone mesh,
self-healing coordinator, Mesh Scene) · Problem solving & impact 20 % (all 8 critical requirements, real-phone
numbers) · UX 15 % (designed app, consent, clear states) · Scalability 10 % (measured-speed scheduler, 30-worker
load test) · Presentation & demo 10 % (deck + split-screen video).
