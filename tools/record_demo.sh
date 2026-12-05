#!/usr/bin/env bash
# Records one demo take: the three device screens over USB (scrcpy) and the
# Mac's camera + microphone (ffmpeg), all started together.
#
#   tools/record_demo.sh start <take-name>   # e.g. 01-join
#   tools/record_demo.sh stop                # finalises every file
#   tools/record_demo.sh check               # devices, camera, free disk
#
# Files go to ~/Movies/devicemesh-demo/<take-name>/{oneplus,tablet,m13,camera}.mkv
# (.mkv survives an abrupt stop). Edit them together afterwards; the sync mark
# is the firm tap on the OnePlus at the start of every take.
set -euo pipefail

OUT="${DEMO_OUT:-$HOME/Movies/devicemesh-demo}"
PIDS="$OUT/.pids"
declare -a NAMES=(oneplus tablet m13)
declare -a SERIALS=(caf45e35 R9ZW8077BAN RZCTA0CPF5H)
# avfoundation "video:audio". Default: the Mac's screen (index 2, where Photo
# Booth shows the camera; crop it in the edit) + the built-in microphone. Use
# DEMO_CAM=0:0 to record the camera directly where this app has camera access.
CAM="${DEMO_CAM:-2:0}"

check() {
  adb devices -l | tail -n +2
  for i in 0 1 2; do
    if adb -s "${SERIALS[$i]}" get-state >/dev/null 2>&1; then
      echo "ok  ${NAMES[$i]} (${SERIALS[$i]})"
    else
      echo "MISSING  ${NAMES[$i]} (${SERIALS[$i]})"
    fi
  done
  ffmpeg -hide_banner -f avfoundation -list_devices true -i "" 2>&1 | grep -E '^\[AVF.*\] \[[0-9]\]' || true
  df -h "$HOME" | tail -1
}

start() {
  local take="${1:?take name, e.g. 01-join}"
  local dir="$OUT/$take"
  [[ -f "$PIDS" ]] && { echo "A take is still recording: run '$0 stop' first." >&2; exit 1; }
  mkdir -p "$dir"
  : >"$PIDS"
  for i in 0 1 2; do
    if ! adb -s "${SERIALS[$i]}" get-state >/dev/null 2>&1; then
      echo "skipping ${NAMES[$i]}: not connected" >&2
      continue
    fi
    # Screen only (no phone audio), 8 Mbit/s, original resolution, no window.
    scrcpy -s "${SERIALS[$i]}" --no-window --no-audio --video-bit-rate=8M \
      --record="$dir/${NAMES[$i]}.mkv" >"$dir/${NAMES[$i]}.log" 2>&1 &
    echo $! >>"$PIDS"
  done
  local inopts=(-pixel_format nv12 -framerate 30 -video_size 1920x1080)
  [[ "$CAM" == 2:* ]] && inopts=(-capture_cursor 0 -framerate 30)
  ffmpeg -hide_banner -loglevel warning -f avfoundation "${inopts[@]}" \
    -i "$CAM" -c:v h264_videotoolbox -b:v 16M -c:a aac -b:a 160k \
    "$dir/camera.mkv" >"$dir/camera.log" 2>&1 </dev/null &
  echo $! >>"$PIDS"
  sleep 3
  local bad=0
  while read -r pid; do kill -0 "$pid" 2>/dev/null || bad=1; done <"$PIDS"
  if [[ ! -s "$dir/camera.mkv" ]]; then
    echo "The Mac camera/screen is not recording: allow Screen Recording (or Camera) for this app in" \
      "System Settings > Privacy & Security." >&2
    bad=1
  fi
  if ((bad)); then
    echo "Something did not start; see the .log files in $dir" >&2
    stop
    exit 1
  fi
  echo "RECORDING $take -> $dir"
}

stop() {
  [[ -f "$PIDS" ]] || { echo "Nothing is recording."; return 0; }
  # SIGTERM lets scrcpy and ffmpeg write their file trailers (background jobs
  # of a script ignore SIGINT).
  while read -r pid; do kill -TERM "$pid" 2>/dev/null || true; done <"$PIDS"
  for _ in $(seq 1 20); do
    local alive=0
    while read -r pid; do kill -0 "$pid" 2>/dev/null && alive=1; done <"$PIDS"
    ((alive)) || break
    sleep 0.5
  done
  while read -r pid; do kill -9 "$pid" 2>/dev/null && echo "had to kill $pid" || true; done <"$PIDS"
  rm -f "$PIDS"
  echo "Stopped. Takes so far:"
  ls -1 "$OUT" | sed 's/^/  /'
}

case "${1:-}" in
  start) start "${2:-}" ;;
  stop) stop ;;
  check) check ;;
  *) sed -n '2,11p' "$0"; exit 1 ;;
esac
