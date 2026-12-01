#!/usr/bin/env bash
# Runs the regression gate, then builds split-per-ABI and universal release APKs.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/tools/check.sh"
cd "$ROOT/app"
flutter build apk --release --split-per-abi
flutter build apk --release
echo
echo "Release APKs:"
for f in "$ROOT"/app/build/app/outputs/flutter-apk/*-release.apk; do
  printf '  %6s  %s\n' "$(du -h "$f" | cut -f1)" "$f"
done
