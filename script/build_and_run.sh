#!/bin/bash
# Build RightHand and launch the real .app bundle.
#
#   ./script/build_and_run.sh              Debug build, quit any running RightHand, launch it.
#   ./script/build_and_run.sh --release    Build the Release configuration instead.
#   ./script/build_and_run.sh --fixtures   Launch with Debug sample data (never your real settings).
#   ./script/build_and_run.sh --no-launch  Build only.
#
# DerivedData lives outside this SMB folder (code signing fails inside it). Heavy builds go through the
# shared build-slot script when it exists, so parallel sessions don't overload the Mac.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
CONFIGURATION="Debug"
LAUNCH=1
ARGS=()
for arg in "$@"; do
  case "$arg" in
    --release) CONFIGURATION="Release" ;;
    --fixtures) ARGS+=(--args -RightHandFixtures YES) ;;
    --no-launch) LAUNCH=0 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

DERIVED="$HOME/Library/Developer/Xcode/DerivedData/RightHand-local"
APP="$DERIVED/Build/Products/$CONFIGURATION/RightHand.app"
LOG="$DERIVED/last-build.log"
# Automatic signing registers the App ID and App Group with the team's App Store Connect API key when it exists.
KEY="${ASC_KEY_PATH:-}"
AUTH=(-allowProvisioningUpdates)
[[ -f "$KEY" ]] && AUTH+=(-authenticationKeyPath "$KEY" -authenticationKeyID "${ASC_KEY_ID:-}" -authenticationKeyIssuerID "${ASC_ISSUER_ID:-}")
mkdir -p "$DERIVED"

BUILD=(xcodebuild -project RightHand.xcodeproj -scheme RightHand -configuration "$CONFIGURATION"
       -derivedDataPath "$DERIVED" -destination 'platform=macOS,arch=arm64' "${AUTH[@]}" build)
echo "▸ Building ($CONFIGURATION)"
set +e
if [[ -x "$SLOT" ]]; then "$SLOT" RightHand -- "${BUILD[@]}" > "$LOG" 2>&1; else "${BUILD[@]}" > "$LOG" 2>&1; fi
STATUS=$?
set -e
if [[ $STATUS -ne 0 ]]; then
  grep -E "error:" "$LOG" | sort -u | head -40 >&2 || true
  echo "✗ Build failed. Full log: $LOG" >&2
  exit $STATUS
fi
WARNINGS=$( { grep -E "warning:" "$LOG" || true; } | { grep -v -e appintentsmetadataprocessor -e "Run script build phase" || true; } | sort -u | wc -l | tr -d ' ')
echo "✓ Built ($WARNINGS warnings) → $APP"
[[ $LAUNCH -eq 1 ]] || exit 0

if pgrep -x RightHand >/dev/null; then
  osascript -e 'tell application id "com.macloving.righthand" to quit' >/dev/null 2>&1 || true
  for _ in $(seq 1 30); do pgrep -x RightHand >/dev/null || break; sleep 0.1; done
  pkill -x RightHand 2>/dev/null || true
fi
echo "▸ Launching RightHand.app"
open "$APP" "${ARGS[@]}"
