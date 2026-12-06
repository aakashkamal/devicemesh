#!/usr/bin/env bash
# On-device smoke test on three Android emulators (AVDs dm-1, dm-2, dm-3).
# Usage: tools/e2e_emulators.sh [--vision] [--no-build]
#
# Automated: boot emulators, install debug APK, start coordinator via deep link,
#   read DM_INVITE from logcat, join the two workers via deep link, assert the
#   coordinator's /mesh endpoint answers, assert no handler/FATAL errors in logs,
#   save screenshots to /tmp/dm_e2e/*.png for a human to look at.
# NOT automated (manual, or use --vision): camera toggle on the worker, Mesh Vision
#   tab and Start button. --vision performs these via `adb shell input tap` using
#   coordinates for a 1080x2400 emulator (worker camera toggle ~ (162,1932);
#   coordinator Vision tab ~ (461,2195), Start ~ (540,1862)) and then asserts a
#   DM_DET log line appears on any device within 30 s.
set -u
export ANDROID_SDK_ROOT=${ANDROID_SDK_ROOT:-/opt/homebrew/share/android-commandlinetools}
export JAVA_HOME=${JAVA_HOME:-/opt/homebrew/opt/openjdk@17}
ADB="$ANDROID_SDK_ROOT/platform-tools/adb"
EMU="$ANDROID_SDK_ROOT/emulator/emulator"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG=com.devicemesh.devicemesh
OUT=/tmp/dm_e2e
VISION=0; BUILD=1
for a in "$@"; do case "$a" in --vision) VISION=1;; --no-build) BUILD=0;; esac; done
mkdir -p "$OUT"; rm -f "$OUT"/*.png "$OUT"/*.log

PASS=0; FAIL=0
ok()  { echo "PASS  $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $1"; FAIL=$((FAIL+1)); }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }
step() { echo "--- $*"; }

AVDS=(dm-1 dm-2 dm-3); PORTS=(5554 5556 5558)

step "boot emulators"
for i in 0 1 2; do
  S="emulator-${PORTS[$i]}"
  if "$ADB" devices | grep -q "^$S"; then continue; fi
  nohup "$EMU" -avd "${AVDS[$i]}" -port "${PORTS[$i]}" -no-snapshot-save -no-boot-anim \
    -gpu swiftshader_indirect >"$OUT/${AVDS[$i]}-emulator.log" 2>&1 &
done
for i in 0 1 2; do
  S="emulator-${PORTS[$i]}"; t=0
  until [ "$("$ADB" -s "$S" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; do
    sleep 3; t=$((t+3)); [ $t -gt 240 ] && { bad "boot $S timed out"; break; }
  done
done
check "3 emulators booted" '[ "$("$ADB" devices | grep -c "device$")" -ge 3 ]'

APK="$ROOT/app/build/app/outputs/flutter-apk/app-debug.apk"
if [ $BUILD = 1 ]; then
  step "build debug apk"
  (cd "$ROOT/app" && flutter build apk --debug 2>&1 | tail -n 3)
fi
[ -f "$APK" ] || { bad "debug apk missing"; echo "FAIL ($FAIL)"; exit 1; }

step "install"
for p in "${PORTS[@]}"; do
  S="emulator-$p"
  for try in 1 2 3; do "$ADB" -s "$S" install -r "$APK" >/dev/null 2>&1 && break; sleep 3; done
  for perm in CAMERA RECORD_AUDIO POST_NOTIFICATIONS; do "$ADB" -s "$S" shell pm grant $PKG android.permission.$perm >/dev/null 2>&1; done
  "$ADB" -s "$S" shell am force-stop $PKG
  "$ADB" -s "$S" logcat -c
  "$ADB" -s "$S" shell input keyevent KEYCODE_WAKEUP
done
check "app installed on all" '[ "$(for p in "${PORTS[@]}"; do "$ADB" -s emulator-$p shell pm list packages $PKG; done | grep -c $PKG)" = 3 ]'

step "start coordinator on 5554"
C=emulator-5554
"$ADB" -s $C shell am start -a android.intent.action.VIEW -d devicemesh://coordinate $PKG >/dev/null
INV=""
for _ in $(seq 1 30); do
  INV="$("$ADB" -s $C logcat -d -s flutter:V 2>/dev/null | tr -d '\r' | grep -o 'DM_INVITE [^ ]*' | tail -1 | cut -d' ' -f2)"
  [ -n "$INV" ] && break; sleep 2
done
check "coordinator printed DM_INVITE" '[ -n "$INV" ]'
[ -z "$INV" ] && { echo "FAIL (no invite)"; exit 1; }
"$ADB" -s $C forward tcp:47800 tcp:47800 >/dev/null
INV="$(echo "$INV" | sed -E 's/host=[^&]*/host=10.0.2.2/')"
echo "invite: ${INV%%code=*}code=****"

step "join workers"
for p in 5556 5558; do
  "$ADB" -s emulator-$p shell am start -a android.intent.action.VIEW -d "'$INV'" $PKG >/dev/null
  sleep 4
done

step "assert mesh"
MESH=""
for _ in 1 2 3 4 5; do MESH="$(curl -s -m 5 http://127.0.0.1:47800/mesh)"; echo "$MESH" | grep -q pub && break; sleep 2; done
check "GET /mesh returns pub" 'echo "$MESH" | grep -q pub'
sleep 10
# The app logs nothing on pairing, so count ESTABLISHED sockets on the coordinator's port
# 47800 (hex BAB8) from /proc/net/tcp6 + tcp inside the coordinator emulator.
NCONN=0
for _ in 1 2 3 4 5 6; do
  NCONN=$("$ADB" -s $C shell 'cat /proc/net/tcp /proc/net/tcp6' 2>/dev/null | tr -d '\r' \
    | awk '$2 ~ /:BAB8$/ && $4 == "01" {n++} END {print n+0}')
  [ "$NCONN" -ge 2 ] && break; sleep 3
done
check "2 workers connected to coordinator (established sockets=$NCONN)" '[ "$NCONN" -ge 2 ]'

if [ $VISION = 1 ]; then
  step "vision (adb taps, 1080x2400)"
  "$ADB" -s emulator-5556 shell input tap 162 1932; sleep 2
  "$ADB" -s $C shell input tap 461 2195; sleep 2
  "$ADB" -s $C shell input tap 540 1862
  DET=0
  for _ in $(seq 1 15); do
    for p in "${PORTS[@]}"; do
      "$ADB" -s emulator-$p logcat -d -s flutter:V 2>/dev/null | grep -q DM_DET && DET=1
    done
    [ $DET = 1 ] && break; sleep 2
  done
  check "DM_DET seen within 30 s" '[ $DET = 1 ]'
fi

step "screenshots + log assertions"
for p in "${PORTS[@]}"; do
  S="emulator-$p"
  "$ADB" -s $S exec-out screencap -p >"$OUT/$S.png" 2>/dev/null
  "$ADB" -s $S logcat -d >"$OUT/$S.log" 2>/dev/null
done
ls "$OUT"/*.png >/dev/null 2>&1 && ok "screenshots in $OUT" || bad "screenshots"
check "no 'DM_C local handler failed'" '! grep -hE "DM_C local handler .* failed" "$OUT"/*.log | grep -q .'
check "no 'DM_W handler failed'" '! grep -h "DM_W handler failed" "$OUT"/*.log | grep -q .'
check "no FATAL EXCEPTION" '! grep -h "FATAL EXCEPTION" "$OUT"/*.log | grep -q .'

echo; echo "SUMMARY: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ] && { echo "E2E PASS"; exit 0; } || { echo "E2E FAIL"; exit 1; }
