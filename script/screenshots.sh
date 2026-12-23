#!/bin/bash
# Renders RightHand's screens off screen (no window comes to the front, nothing is clicked) with Debug sample data,
# in light and dark, at the smallest and the normal window size, into docs/design-review/ (or the folder given).
set -euo pipefail
# Build first: ./script/build_and_run.sh --no-launch
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FINAL="$ROOT/docs/design-review"
[[ -n "${1:-}" && "$1" != --* ]] && FINAL="$1"
# The app renders into a local temp folder (writing straight to a network volume makes macOS ask for access),
# then the files are copied to the destination.
OUT="/tmp/righthand-screens"
rm -rf "$OUT"
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/RightHand-local"
DBG="$DERIVED/rh-debug"
APP="$DERIVED/Build/Products/Debug/RightHand.app"
mkdir -p "$OUT"
[[ -x "$DBG" && "$DBG" -nt "$ROOT/script/rh-debug.swift" ]] || swiftc -O -o "$DBG" "$ROOT/script/rh-debug.swift"
pkill -x RightHand 2>/dev/null || true; sleep 0.5
open -g "$APP" --args -RightHandFixtures YES
sleep 3
shot() { "$DBG" cmd=window "$@" >/dev/null && echo "  ✓ ${*: -1}"; }
for look in light dark; do
  shot appearance=$look tab=menu select=copyPath preview=file out="$OUT/menu-$look.png"
  shot appearance=$look tab=menu select=copyPath preview=file width=940 height=640 out="$OUT/menu-small-$look.png"
  shot appearance=$look tab=menu select=More preview=picture out="$OUT/menu-submenu-$look.png"
  shot appearance=$look tab=actions out="$OUT/actions-$look.png"
  shot appearance=$look tab=places out="$OUT/places-$look.png"
  shot appearance=$look tab=general out="$OUT/general-$look.png"
  shot appearance=$look tab=menu select=copySHA256 contrast=high out="$OUT/menu-high-contrast-$look.png"
done
shot appearance=light tab=menu select=newFile scale=1.3 out="$OUT/menu-largest-text-light.png"
# Onboarding snapshots bring RightHand to the front for a few seconds (the template draws them as the active
# app), so they only run when asked: ./script/screenshots.sh [dir] --onboarding
if [[ " $* " == *" --onboarding "* ]]; then
  "$DBG" cmd=onboarding out="$OUT/onboarding" >/dev/null && echo "  ✓ onboarding pages"
fi
mkdir -p "$FINAL"
cp -R "$OUT/" "$FINAL/"
echo "→ $FINAL"
