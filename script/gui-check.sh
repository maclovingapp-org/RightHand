#!/bin/bash
# Checks that need the real Finder and screen. Run ONLY while holding the shared screen lock
# (../.parallel-build/screen-lock.sh). Uses the Debug build with your real RightHand settings.
# Turns the Finder extension on with pluginkit for the checks and off again at the end.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/RightHand-local"
APP="$DERIVED/Build/Products/Debug/RightHand.app"
DBG="$DERIVED/rh-debug"; WIN="$DERIVED/rh-windows"
OUT="/tmp/righthand-gui"; rm -rf "$OUT"; mkdir -p "$OUT"
EXT=com.macloving.righthand.findersync
PASS=0; FAIL=0
check() { if eval "$2"; then echo "  ✓ $1"; PASS=$((PASS+1)); else echo "  ✗ $1"; FAIL=$((FAIL+1)); fi; }
json() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }
ext_on() { "$DBG" cmd=state | json "d['extensionEnabled']"; }
wait_for() { for _ in $(seq 1 40); do eval "$1" && return 0; sleep 0.5; done; return 1; }

pkill -x RightHand; sleep 0.5
echo "▸ Opening RightHand normally (editor and first-run welcome)"
defaults delete com.macloving.righthand 2>/dev/null
open "$APP"; sleep 4
"$WIN" RightHand | tee "$OUT/windows.txt"
check "Editor and welcome windows are on screen" "[[ \$(wc -l < '$OUT/windows.txt') -ge 2 ]]"
while read -r id _ size _; do screencapture -x -o -l "$id" "$OUT/window-$id-$size.png"; done < "$OUT/windows.txt"
check "Runs as a regular app while the editor is open" "lsappinfo info -only ApplicationType -app com.macloving.righthand | grep -q Foreground"

echo "▸ Finder extension"
check "Off before" '[[ "$(ext_on)" == False ]]'
pluginkit -e use -i "$EXT"; sleep 3
pluginkit -m -i "$EXT" | tee "$OUT/pluginkit.txt"
check "pluginkit lists it as on" "grep -q '^+' '$OUT/pluginkit.txt'"
check "RightHand sees it on" "wait_for '[[ \"\$(ext_on)\" == True ]]'"
check "Finder loads the extension" "wait_for 'pgrep -x RightHandFinder >/dev/null'"
SNAP="$HOME/Library/Group Containers/YOURTEAMID.com.macloving.righthand/Menu/menu-snapshot.json"
check "The snapshot the extension reads exists" "[[ -s '$SNAP' ]]"

echo "▸ Journey 5: quit the host and relaunch Finder"
osascript -e 'tell application id "com.macloving.righthand" to quit' >/dev/null 2>&1 || pkill -x RightHand
sleep 1
OLD=$(pgrep -x RightHandFinder)
killall Finder; sleep 1
check "Finder comes back" "wait_for 'pgrep -x Finder >/dev/null'"
check "The extension comes back without the host" "wait_for '[[ -n \"\$(pgrep -x RightHandFinder)\" && \"\$(pgrep -x RightHandFinder)\" != \"$OLD\" ]]'"
check "The host is not running (it starts on the first command)" "! pgrep -x RightHand >/dev/null"

echo "▸ Where System Settings shows the extension"
open -g "$APP" --args -RightHandFixtures YES; sleep 3
"$DBG" cmd=extensionSettings >/dev/null; sleep 3
screencapture -x "$OUT/system-settings.png"
pkill -x "System Settings"

echo "▸ Clean up: extension off again, Finder restarted, RightHand quit"
pkill -x RightHand
pluginkit -e ignore -i "$EXT"; sleep 1
killall Finder
pluginkit -m -i "$EXT"
echo "Passed $PASS, failed $FAIL. Captures in $OUT"
