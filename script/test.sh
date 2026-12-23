#!/bin/bash
# Run RightHand's tests: the core package (Swift Testing) and the app's own tests (design tokens, identity,
# the host's request handling). Neither drives the mouse or keyboard.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/RightHand-local"
# Automatic signing registers the App ID and App Group with the team's App Store Connect API key when it exists.
KEY="${ASC_KEY_PATH:-}"
AUTH=(-allowProvisioningUpdates)
[[ -f "$KEY" ]] && AUTH+=(-authenticationKeyPath "$KEY" -authenticationKeyID "${ASC_KEY_ID:-}" -authenticationKeyIssuerID "${ASC_ISSUER_ID:-}")
run() { if [[ -x "$SLOT" ]]; then "$SLOT" RightHand -- "$@"; else "$@"; fi; }

echo "▸ Core package tests"
(cd "$ROOT/Packages/RightHandCore" && swift test --scratch-path "$DERIVED/core-spm")

echo "▸ App tests"
cd "$ROOT"
run xcodebuild test -project RightHand.xcodeproj -scheme RightHand -configuration Debug -derivedDataPath "$DERIVED" \
  -destination 'platform=macOS,arch=arm64' "${AUTH[@]}" -only-testing:RightHandTests 2>&1 \
  | grep -E "error:|passed|failed|Test Suite|Executed|✔|✘" | tail -40
