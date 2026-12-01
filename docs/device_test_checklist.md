# Physical-device test plan

Tick each box; write observations in the Result column. Build: `flutter build apk --release`, install on every phone.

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
| Sound | [ ] | Classes shown | Mic consent |
| Airplane mode on worker | [ ] | Red within about 3 s, work reroutes | OS keeps socket open: wait for 15 s chunk timeout |
| Airplane mode off | [ ] | Node rejoins automatically | Backoff up to 5 s; Wi-Fi not reconnected |
| Kill worker app | [ ] | Same as above | Manufacturer relaunch |
| Restart coordinator app | [ ] | Workers auto-rejoin (Rejoin) | Coordinator IP changed; rescan QR |
| Bench with kill mid-run | [ ] | Finishes, lost = 0, CSV exported | Fewer than 2 alive nodes |
| Rotate code | [ ] | New joins need new code, pinned nodes reconnect | |
| 30-minute soak (Vision running) | [ ] | No crash, fps stable, battery drop noted | Thermal throttling; battery saver |

## Background and OEM notes
- Disable battery saver on all phones; set app battery to Unrestricted.
- Xiaomi/MIUI: enable Autostart, "No restrictions" battery, lock app in recents.
- Samsung: remove app from "Sleeping apps", turn off "Put unused apps to sleep".
- Keep screens on (the app holds a wakelock while active).

## Record results
Fill the README "Real phones" table: wall time for 1/2/3 phones, throughput, fps in/out, failure detection time, chunks lost, device models, date, Wi-Fi band.
