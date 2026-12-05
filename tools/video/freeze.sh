#!/usr/bin/env bash
set -u
cd ~/Movies/devicemesh-demo
OUT="$(cd "$(dirname "$0")" && pwd)/freeze"
for d in */; do
  d=${d%/}
  ins=(); fl=""; n=0
  for p in oneplus tablet m13; do
    [[ -f $d/$p.mkv ]] || continue
    ins+=(-i "$d/$p.mkv")
    fl+="[${n}:v]fps=10,scale=-2:240,setsar=1[v${n}];"
    n=$((n+1))
  done
  st=""; for ((i=0;i<n;i++)); do st+="[v${i}]"; done
  ffmpeg -hide_banner -nostats "${ins[@]}" -filter_complex "${fl}${st}hstack=inputs=${n},freezedetect=n=0.002:d=2.5" -f null - 2>&1 \
    | grep -oE "freeze_(start|end): [0-9.]+" > "$OUT/$d.raw"
  echo "$d done"
done
