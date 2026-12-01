#!/usr/bin/env bash
# Regression gate: run before every commit. Usage: tools/check.sh [--apk]
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAILS=0
step() { # name, dir, cmd...
  local name="$1" dir="$2"; shift 2
  local out; out="$(mktemp)"
  if (cd "$ROOT/$dir" && "$@") >"$out" 2>&1; then
    echo "PASS  $name"
  else
    echo "FAIL  $name"; tail -n 15 "$out" | sed 's/^/      /'; FAILS=$((FAILS+1))
  fi
  rm -f "$out"
}
sim() { # name, expected-grep, args...
  local name="$1" pat="$2"; shift 2
  local out; out="$(mktemp)"
  if (cd "$ROOT/tools/sim" && dart run bin/sim.dart "$@") >"$out" 2>&1 && { [ -z "$pat" ] || grep -Eq "$pat" "$out"; }; then
    echo "PASS  sim $name"
  else
    echo "FAIL  sim $name"; tail -n 12 "$out" | sed 's/^/      /'; FAILS=$((FAILS+1))
  fi
  rm -f "$out"
}

step "mesh_core analyze" packages/mesh_core dart analyze
for i in 1 2 3; do step "mesh_core test run $i/3" packages/mesh_core dart test; done
step "sim analyze" tools/sim dart analyze
sim crash "lost[ =:]*0" --kill-at 100
sim hang "lost[ =:]*0" --mode hang --kill-at 100
sim crypto-compare "" --crypto-compare
sim stream "" --stream
sim failover "" --failover
sim scale "^ *3 .* 0$" --scale
step "app analyze" app flutter analyze
step "app test" app flutter test
if [ "${1:-}" = "--apk" ]; then
  step "app release apk" app flutter build apk --release
fi
echo
if [ $FAILS -eq 0 ]; then echo "ALL CHECKS PASSED"; else echo "$FAILS CHECK(S) FAILED"; exit 1; fi
