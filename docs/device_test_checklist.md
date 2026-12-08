# Physical-device test plan

Tick each box; write observations in the Result column. Build: `flutter build apk --release`, install on every phone.

## 0. Before the phones arrive / first install
| Step | Done | Expected | If it fails |
|---|---|---|---|
| `tools/check.sh --apk` on the laptop | [ ] | ALL CHECKS PASSED | Fix before testing on phones |
| Android: `adb install -r build/app/outputs/flutter-apk/app-release.apk` | [ ] | Installs | Uninstall an older debug build first (signature mismatch) |
| iPhone: open `app/ios/Runner.xcworkspace`, Runner > Signing & Capabilities, pick your Team | [ ] | Signing certificate created | Free Apple ID: change the bundle id to something unique (e.g. `com.<you>.devicemesh`) if "cannot be registered" |
| iPhone: enable Developer Mode (Settings > Privacy & Security) and trust the developer profile (Settings > General > VPN & Device Management) | [ ] | App launches | Free-account builds expire after 7 days: reinstall |
| iPhone: `flutter run --release` (or `--profile` for timings) | [ ] | App starts | Debug builds on iOS cannot be relaunched from the home screen; use release |
| iPhone: Allow the **Local Network** prompt (appears on first Coordinate/Join) | [ ] | Mesh visible / join works | Denied: Settings > Privacy & Security > Local Network > DeviceMesh |

## A. One phone
| Step | Done | Expected | If it fails |
|---|---|---|---|
| Install and open | [ ] | App starts, role screen | minSdk 26 needed; allow unknown sources |
| Grant camera/mic | [ ] | Prompts, then granted | Re-grant in system settings |
| Coordinate | [ ] | Name, code, QR shown | Wi-Fi off: no LAN address |
| Local compute | [ ] | Local node alive, bench score | ML model load failed: see logs |
| Vision with local camera | [ ] | Boxes, fps shown | Camera permission; thermal throttling |
| Sound | [ ] | Labels update about every second | Mic permission/in use by another app |
| Bench run | [ ] | Finishes, lost = 0 | Dataset not recorded |

## B. Three phones
| Step | Done | Expected | If it fails |
|---|---|---|---|
| All on same Wi-Fi | [ ] | Same subnet | Guest/AP isolation: use hotspot |
| Nearby discovery | [ ] | Mesh listed on phones 2/3 | Router blocks mDNS; use QR/manual |
| QR join | [ ] | Phone 2 joins, green | Camera permission; code rotated |
| Manual join (host, 47800, code) | [ ] | Phone 3 joins | Wrong IP; typo in code (I/L/O normalised) |
| Wrong code | [ ] | Rejected "unpaired" | If it joins: stop, file a bug |
| Camera stream from worker | [ ] | Boxes labelled per node | Consent off; worker camera busy |
| Camera image upright on coordinator (each phone model as worker, phone held portrait) | [ ] | Picture upright, boxes sit on objects | Sideways: note model + platform; rotation comes from `frameRotation` in `camera_source.dart` |
| iPhone worker tilted to landscape while streaming | [ ] | Image stays in the same orientation | Image flips: orientation lock not applied |
| iPhone as worker, lock the screen | [ ] | Goes red; rejoins after unlock | Expected on iOS (no background) |
| Sound | [ ] | Classes shown | Mic consent |
| Airplane mode on worker | [ ] | Red within about 3 s, work reroutes | OS keeps socket open: wait for 15 s chunk timeout |
| Airplane mode off | [ ] | Node rejoins automatically | Backoff up to 5 s; Wi-Fi not reconnected |
| Kill worker app | [ ] | Same as above | Manufacturer relaunch |
| Kill coordinator app (takeover) | [ ] | Within about 5 s the worker with the lowest node id shows the coordinator screen ("took over"); the other worker rejoins it on its own | Workers on different subnets; AP isolation; note the time |
| Reopen old coordinator, Start a mesh | [ ] | Banner "<phone> took over this mesh" with Join; tapping it joins as a worker | Nearby (mDNS) blocked: join the new coordinator by QR/manual instead |
| Airplane mode on coordinator for 10 s | [ ] | Same takeover as above; when it comes back it shows the banner | |
| Bench with kill mid-run | [ ] | Finishes, lost = 0, CSV exported | Fewer than 2 alive nodes |
| Bench on 1 worker, kill it, wait | [ ] | Run waits for it; "Cancel run" stops it and nothing is added to results | |
| Compute off on every phone (incl. "This phone also computes") | [ ] | Vision/Sound show "No phone is allowed to compute" | |
| Rotate code | [ ] | New joins need new code, pinned nodes reconnect | |
| 30-minute soak (Vision running) | [ ] | No crash, fps stable, battery drop noted | Thermal throttling; battery saver |

## Background and OEM notes
- Disable battery saver on all phones; set app battery to Unrestricted.
- Xiaomi/MIUI: enable Autostart, "No restrictions" battery, lock app in recents.
- Samsung: remove app from "Sleeping apps", turn off "Put unused apps to sleep".
- Keep screens on (the app holds a wakelock while active).

## Record results
Add new runs to the README "Real phones" results: wall time per phone count, throughput, fps in/out, failure detection time, chunks lost, device models, date, Wi-Fi band.
