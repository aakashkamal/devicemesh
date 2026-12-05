# Helpers for driving DeviceMesh on real Android phones over adb. Source this file:
#   P1=<serial> P2=<serial> source tools/phone/adb_helpers.sh
# Serials: `adb devices`. ADB defaults to `adb` on PATH (on Windows set ADB to the SDK's
# platform-tools/adb.exe; an old adb elsewhere on PATH keeps killing the server).
export MSYS_NO_PATHCONV=1           # Git Bash on Windows: don't rewrite /sdcard paths
export ADB="${ADB:-adb}"
export PKG=com.devicemesh.devicemesh
export OUT="${OUT:-/tmp/dm_phone}"
mkdir -p "$OUT"

a() { local s=$1; shift; "$ADB" -s "$s" "$@"; }

# UI dump -> "text|desc @ cx,cy" (Flutter exposes semantics to uiautomator).
# On some OEMs (OnePlus) the dump can be stale: confirm with a screenshot.
ui() {
  local s=$1
  a "$s" shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
  a "$s" exec-out cat /sdcard/ui.xml | tr '>' '\n' \
    | grep -oE '(text|content-desc)="[^"]+"[^/]*bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' \
    | sed -E 's/^(text|content-desc)="([^"]*)".*bounds="\[([0-9]+),([0-9]+)\]\[([0-9]+),([0-9]+)\]"/\2 @ \3 \4 \5 \6/' \
    | awk '{n=NF; x=int(($(n-3)+$(n-1))/2); y=int(($(n-2)+$n)/2); $(n-3)=""; $(n-2)=""; $(n-1)=""; $n=""; sub(/ @ *$/,""); print $0 " @ " x "," y}'
}

# Tap the first element whose text/description contains $2.
tapt() {
  local s=$1 q=$2 line xy
  line=$(ui "$s" | grep -F -m1 -- "$q")
  [ -z "$line" ] && { echo "NOT FOUND: $q"; return 1; }
  xy=${line##*@ }
  a "$s" shell input tap "${xy%,*}" "${xy#*,}"
  echo "tapped: $line"
}

shot() { a "$1" exec-out screencap -p > "$OUT/$2.png"; echo "$OUT/$2.png"; }

# App logs (debug builds print DM_C / DM_W / DM_DET / DM_INVITE lines).
flog() { a "$1" logcat -d -v time -s flutter:V AndroidRuntime:E | tr -d '\r' | grep -v "Tensor{"; }

# Latest invite printed by a debug coordinator (contains the join code: keep private).
invite() { a "$1" logcat -d -s flutter:V | tr -d '\r' | grep -o 'DM_INVITE [^ ]*' | tail -1 | cut -d' ' -f2; }

# Join phone $1 with an invite URI $2 (same as scanning the QR).
join() { a "$1" shell am start -a android.intent.action.VIEW -d "\"$2\"" "$PKG" >/dev/null; }

# Wi-Fi off/on on a phone (cmd wifi needs Android 11+).
wifi() { a "$1" shell cmd wifi set-wifi-enabled "$2"; }   # $2 = enabled|disabled
