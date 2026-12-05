# Recording runbook (operator steps)

The story, captions and voice-over are in [demo_script.md](demo_script.md). This file is what to *do*, in order,
take by take. Claude starts and stops each take and checks the phones between steps; you do the steps.

**Devices.** A = OnePlus Nord CE4 Lite (coordinator), B = Galaxy Tab A8 (camera), C = Galaxy M13 (mic). All three
stay on USB for the whole recording.

**Rules for every step**
- Move slowly. Tap, then keep your hands still for 2 seconds so the result is on screen. The edit speeds it up.
- Don't talk over taps: the voice-over is recorded afterwards. Speak only where a step says so (Sound, Scene, Sentry).
- When a step says *wait for*, wait until you see it, even if it takes a few seconds.
- Each take starts with one firm tap on A's screen in view of the camera (sync mark). If a take goes wrong, say
  "cut", Claude stops it and you redo that take only.

**Recording commands (Claude runs these)**

```bash
tools/record_demo.sh check
```

```bash
tools/record_demo.sh start 01-start
```

```bash
tools/record_demo.sh stop
```

Files: `~/Movies/devicemesh-demo/<take>/{oneplus,tablet,m13,camera}.mkv`.

---

## 0. Before recording (not filmed)

1. Mac: allow camera access for the app that runs Claude (System Settings > Privacy & Security > Camera), Center
   Stage off, Do Not Disturb on, on power. Camera placed so the three devices, your hands and your upper body are in
   frame.
2. All three devices: Do Not Disturb on, brightness high, screen timeout 10 min+, on the same Wi-Fi
   (JioFiber-udCu5_5G), the Windows laptop hotspot off.
3. A: put the DeviceMesh icon on the home screen (needed for the takeover take).
4. A: Bench tab shows a dataset of 100 frames (capture one if not: Camera sharing on B, Bench > Capture).
5. Get to a clean start: A: Settings > **Reset mesh**, then **Stop the mesh** (back to the role screen). B and C:
   **Leave mesh** (back to the role screen).
6. Prop B (tablet) up about 1 m from you, front camera facing you, at chest height. Put C (M13) near you, within
   arm's reach. A lies flat in front of you.
7. Put objects for Vision on the desk: a cup or bottle, a phone, a book or laptop.

Claude checks: all three on the role screen, Wi-Fi name, recorder ready.

---

## Take 01-start: start a mesh (~30 s)
1. Sync tap on A. All three show the role screen ("Spare phones. One mesh."). Hold 3 s.
2. A: tap **Start a mesh**. *Wait for* "Waiting for phones" and the empty ring.
3. A: tap **Show the code**. The invite sheet with the QR and the join code opens. Hold 3 s. Leave it open.

## Take 02-join: discovery, wrong code, QR (~90 s)
1. Sync tap on A (on the sheet's empty area, not a button).
2. B (tablet): tap **Join a mesh**. *Wait for* A's mesh to appear under **Nearby** (a few seconds). Hold 2 s.
3. B: tap the mesh under Nearby. Type the join code shown on A, slowly. Tap **Join**.
   *Wait for* B's worker screen (ring, Camera / Mic / Compute) and B on A's topology.
4. C (M13): tap **Join a mesh**, tap the mesh under Nearby, type a **wrong** code (e.g. change the last group),
   tap **Join**. *Wait for* "Not allowed to join — wrong or expired code". Hold 3 s.
5. C: go back to the role screen (**Leave mesh** or back), tap **Join a mesh**, point C's camera at A's QR.
   *Wait for* C's worker screen and C on A's topology. A now shows **2** phones.
6. A: close the invite sheet (swipe it down). Hold 3 s on the topology with three devices.

## Take 03-capabilities: Nodes, security, event log (~45 s)
1. Sync tap on A.
2. A: tap the **Nodes** tile, then tap **Galaxy Tab A8**: cores, score, battery, RAM, round trip, allowed to use.
   Hold 4 s. Swipe down. Tap **Galaxy M13**, hold 3 s, swipe down.
3. A: tap the **Security** tile: "Encrypted", rejected attempts **1** (the wrong code from take 02), paired phones
   with their key fingerprints. Hold 4 s. Swipe down.
4. A: tap the **bell** (top right): the event log (joins, the refused attempt). Hold 3 s. Close it.

## Take 04-consent: sharing switches (~25 s)
1. Sync tap on A.
2. B (tablet): turn **Camera** on. *Wait for* "Sharing camera". Hold 2 s. Then turn **Mic** on too (backup).
3. C (M13): turn **Mic** on. Hold 2 s. Then turn **Camera** on too (backup).
4. A: Nodes > Galaxy Tab A8: "Allowed to use" now includes Camera and Microphone. Hold 3 s. Close.

## Take 05-vision: Mesh Vision (~60 s)
1. Sync tap on A.
2. A: **Vision** tab (camera icon in the dock). Pick **Galaxy Tab A8**, **Back camera**, tap **Start**.
3. Turn the tablet slowly toward the objects on the desk. *Wait for* boxes ("cup", "bottle", "laptop"...). Hold 5 s.
   Point it at one object at a time, 3 s each.
4. A: tap **Front camera**. Turn the tablet back to face you, 1 m away. *Wait for* a "person" box. Hold 4 s.
5. A: scroll down to show fps, p95 and "who processed" if visible. Hold 3 s.
6. A: tap **Stop**. Put the tablet back on its stand facing you.

## Take 06-sound: Mesh Sound (~40 s)
1. Sync tap on A.
2. A: **Mesh** tab, tap the **Sound** tile. Pick **Galaxy M13**, tap **Start**.
3. Stay silent 3 s ("Silence" / room sounds). Then say a few sentences near the M13. *Wait for* "Speech" on top.
4. Clap 3 times, slowly. *Wait for* "Clapping" or "Hands". Hold 2 s.
5. A: tap **Stop**. Go back to the Mesh tab.

## Take 07-scene: Mesh Scene + Sentry + Wi-Fi drop (~3 min, the main take)
1. Sync tap on A.
2. A: tap **Mesh Scene**. Camera: **Galaxy Tab A8**, **Front camera**. Microphone: **Galaxy M13**.
   Tap **Start scene**. *Wait for* the live picture, the Hearing panel and the route chips.
3. Face the tablet and talk near the M13 for ~10 s. *Wait for* "person" boxes, "Hearing: Speech", and the timeline
   filling ("Galaxy Tab A8 camera → computed on …", "Galaxy M13 mic · computed …").
4. A: scroll down to the **Sentry** card. Turn **Sentry** on. **Voice** is selected. Hold 2 s.
5. Lean fully out of the tablet's view and stay **silent for 12 s** (Claude counts). Both pills are dark.
6. Lean back into view, face the tablet and say a sentence near the M13.
   *Wait for* both pills to light up and the **Sentry alert** to slide in at the top with your snapshot. Hold 4 s.
   Tap the alert to dismiss it.
7. A: tap **Loud noise**. Lean out of view, silent, **15 s**.
8. Lean back into view and clap twice, loudly, near the M13. *Wait for* "Person + Clapping". Hold 4 s.
9. Scroll to the **timeline**: the Sentry rows sit between the camera and mic events. Hold 3 s.
10. B (tablet): turn **Camera** off. *Wait for* (1–2 s) A's camera chip to switch to **Galaxy M13** and the
    timeline row "Camera moved to Galaxy M13 · Galaxy Tab A8 stopped sharing". Hold 4 s.
    B: turn **Camera** on again.
11. C (M13): swipe down the quick settings and turn **Wi-Fi off**. Hold 10 s: A marks the M13 offline, and
    because the M13 was giving both the camera and the mic, **both move to the tablet** ("Camera moved to
    Galaxy Tab A8 · Galaxy M13 went offline", "Mic moved to Galaxy Tab A8"). The M13 says it is offline and
    not taking over.
12. C: turn **Wi-Fi on**. *Wait for* the M13 back on A (a few seconds; check it rejoined JioFiber, not the hotspot).
    The streams stay on the tablet. Hold 3 s.
13. A: scroll up, tap **Stop scene**. Both streams end. Hold 2 s.

## Take 08-bench: batch work, kill test, scaling (~90 s)
1. Sync tap on A.
2. A: **Bench** tab (gauge icon). Show the dataset (100 frames). All three phones ticked under "Phones that take part".
3. Tap **Run detection on 3 phones**. *Wait for* the result: wall time, ~22 fps, share per phone, "0 lost". Hold 5 s.
   Scroll slowly through the result.
4. Turn **Kill test** on. A names the phone to cut ("Turn on airplane mode on … now"). On *that* phone, swipe
   down the quick settings first, so the airplane button is ready.
5. A: tap **Run**. Right away, tap **Airplane mode** on the named phone.
   *Wait for* the result: "0 lost", "detected in … ms, recovered …". Hold 5 s.
6. Turn airplane mode off on that phone. *Wait for* it back on A's topology.
7. A: Bench, tap **Run scaling test**. *Wait for* the 1 / 2 / 3 phone bars. Hold 5 s.

## Take 09-background: survives the background (~25 s)
1. Sync tap on A.
2. C (M13): press **Home**. Swipe down the notifications: the DeviceMesh notification says it is still in the mesh.
   Hold 3 s.
3. A: the M13 stays online on the topology. Hold 3 s.
4. C: tap the notification to come back to the app.

## Take 10-settings (~30 s)
1. Sync tap on A.
2. A: **Settings** tab. Slowly scroll: device name, benchmark score, "This phone also computes", **Encryption On**
   (don't switch it), network address, mesh id, Live metrics, version 1.0.0. Hold 2 s at each part.

## Take 11-takeover: the coordinator dies (~60 s)
1. Sync tap on A.
2. A: go Home, long-press **DeviceMesh** > **App info** > **Force stop** > **OK**.
3. *Wait for* (≈3 s) the M13 or the tablet to show **Coordinating**, and the other's header to name it. Hold 5 s.
4. A: open DeviceMesh, tap **Start a mesh**. *Wait for* A to join the new coordinator by itself (the banner
   "… took over this mesh" may show first; tap **Join** if it offers). Hold 4 s on the new topology.

That's everything. Claude then checks every take, and builds the split-screen edit from the files.

## If something goes wrong
- A phone shows "Reconnecting" for more than 10 s: check its Wi-Fi name; if wrong, switch it back to JioFiber.
- Camera or Mic sharing off after an app restart: they default to off; turn them on again (take 04).
- A Sentry alert doesn't come: you were not out of view long enough (event gap 10 s) or too close to the tablet
  (a face filling the frame can read as "cat"/"dog"); step back to about 1 m and repeat.
- A screen goes dark: tap it; Claude can wake it.
