#!/usr/bin/env bash
# Runs the regression gate, then builds split-per-ABI and universal release APKs.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/tools/check.sh"
cd "$ROOT/app"
flutter build apk --release --split-per-abi
# Universal APK for phones only: x86_64 (emulators) adds ~27 MB and emulator
# testing uses debug builds anyway.
flutter build apk --release --target-platform android-arm,android-arm64
echo
echo "Release APKs:"
for f in "$ROOT"/app/build/app/outputs/flutter-apk/*-release.apk; do
  printf '  %6s  %s\n' "$(du -h "$f" | cut -f1)" "$f"
done
