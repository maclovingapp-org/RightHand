#!/bin/bash
# Headless acceptance checks against the Debug build with sample data. Every command goes through the real
# channel the Finder extension uses (a request file in the shared folder + a righthand://perform link), and the
# results are checked on disk. Nothing comes to the front, Finder is not touched, the real clipboard and settings
# are not used. Build first: ./script/build_and_run.sh --no-launch
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/RightHand-local"
DBG="$DERIVED/rh-debug"
APP="$DERIVED/Build/Products/Debug/RightHand.app"
[[ -x "$DBG" && "$DBG" -nt "$ROOT/script/rh-debug.swift" ]] || swiftc -O -o "$DBG" "$ROOT/script/rh-debug.swift"

pkill -x RightHand 2>/dev/null; sleep 0.5
open -g "$APP" --args -RightHandFixtures YES
sleep 3

PASS=0; FAIL=0
check() { if eval "$2"; then echo "  ✓ $1"; PASS=$((PASS+1)); else echo "  ✗ $1"; FAIL=$((FAIL+1)); fi; }
json() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }
state() { "$DBG" cmd=state; }
enqueue() { "$DBG" cmd=enqueue "$@" >/dev/null; sleep 1.2; }

STATE=$(state)
SETTINGS=$(echo "$STATE" | json "d['settingsFile']")
FIX=$(dirname "$(dirname "$SETTINGS")")
WORK="$FIX/Work"
check "Fixture mode is on and isolated" "[[ \"$(echo "$STATE" | json "d['fixtures']")\" == True && \"$FIX\" == *RightHandFixtures ]]"

echo "▸ Journey 1: the menu for a file, a folder, several items and the background"
menu() { "$DBG" cmd=resolve "$@" | json "json.dumps(d['menu'])"; }
FILE_MENU=$(menu items="$WORK/Notes.txt" folder="$WORK")
FOLDER_MENU=$(menu items="$WORK/Projects" folder="$WORK")
SEVERAL_MENU=$(menu items="$WORK/Notes.txt\n$WORK/Projects" folder="$WORK")
BG_MENU=$(menu background=1 folder="$WORK")
check "File menu has Copy Path, Move To, Cut" "[[ '$FILE_MENU' == *'Copy Path'* && '$FILE_MENU' == *'Move To'* && '$FILE_MENU' == *'\"Cut\"'* ]]"
check "Folder menu has New File and Open In" "[[ '$FOLDER_MENU' == *'New File'* && '$FOLDER_MENU' == *'Open In'* ]]"
check "Several items get plural Copy Paths" "[[ '$SEVERAL_MENU' == *'Copy Paths'* ]]"
check "Background menu has New File and Settings, not Cut" "[[ '$BG_MENU' == *'New File'* && '$BG_MENU' == *'Settings'* && '$BG_MENU' != *'\"Cut\"'* ]]"

echo "▸ Journey 2: every built-in command (local folder)"
enqueue payload='{"newFile":{"templateID":"builtin.txt"}}' background=1 folder="$WORK"
check "New File makes untitled.txt" "[[ -f '$WORK/untitled.txt' ]]"
enqueue payload='{"newFile":{"templateID":"builtin.txt"}}' background=1 folder="$WORK"
check "Again makes untitled 2.txt, nothing overwritten" "[[ -f '$WORK/untitled 2.txt' ]]"
TEMPLATE_ID="file:$FIX/Support/Templates/Invoice.rtf"
enqueue payload="{\"newFile\":{\"templateID\":\"$TEMPLATE_ID\"}}" items="$WORK/Projects" folder="$WORK"
check "New File from a template copies it into the selected folder" "[[ -f '$WORK/Projects/Invoice.rtf' ]]"
check "The new file is selected in Finder" "[[ \"$(state | json "d['lastRevealed'][0]")\" == '$WORK/Projects/Invoice.rtf' ]]"

enqueue payload='{"copyPath":{"_0":"shellEscaped"}}' items="$WORK/Notes.txt\n$WORK/untitled 2.txt" folder="$WORK"
check "Copy Path for Terminal quotes and joins paths" "[[ \"$(state | json "d['clipboard']")\" == \"$WORK/Notes.txt '$WORK/untitled 2.txt'\" ]]"

enqueue payload="{\"copyTo\":{\"path\":\"$WORK/Archive\"}}" items="$WORK/Notes.txt" folder="$WORK"
check "Copy To copies and keeps the original" "[[ -f '$WORK/Archive/Notes.txt' && -f '$WORK/Notes.txt' ]]"
check "The destination becomes a recent folder" "[[ \"$(state | json "d['recents'][0]")\" == '$WORK/Archive' ]]"

enqueue payload="{\"moveTo\":{\"path\":\"$WORK/Clients\"}}" items="$WORK/untitled.txt" folder="$WORK"
check "Move To moves" "[[ -f '$WORK/Clients/untitled.txt' && ! -e '$WORK/untitled.txt' ]]"

enqueue payload='{"cut":{}}' items="$WORK/untitled 2.txt" folder="$WORK"
check "Cut remembers the item" "[[ \"$(state | json "len(d['cut'])")\" == 1 ]]"
check "Paste Here shows after Cut" "[[ '$(menu background=1 folder="$WORK/Projects")' == *'Paste 1 Item Here'* ]]"
enqueue payload='{"paste":{}}' background=1 folder="$WORK/Projects"
check "Paste Here moves it and clears the cut" "[[ -f '$WORK/Projects/untitled 2.txt' && ! -e '$WORK/untitled 2.txt' && \"$(state | json "len(d['cut'])")\" == 0 ]]"

printf 'a' > "$WORK/a.txt"; printf 'b' > "$WORK/b.txt"
enqueue payload='{"newFolderWithSelection":{}}' items="$WORK/a.txt\n$WORK/b.txt" folder="$WORK"
check "New Folder with Selection" "[[ -f '$WORK/New Folder With Items/a.txt' && -f '$WORK/New Folder With Items/b.txt' ]]"

enqueue payload='{"makeSymlink":{}}' items="$WORK/Notes.txt" folder="$WORK"
check "Make Symbolic Link points at the original" "[[ -L '$WORK/Notes link.txt' && \"$(readlink "$WORK/Notes link.txt")\" == '$WORK/Notes.txt' ]]"

printf 'abc' > "$WORK/abc.txt"
enqueue payload='{"copySHA256":{}}' items="$WORK/abc.txt" folder="$WORK"
check "Copy SHA-256" "[[ \"$(state | json "d['clipboard']")\" == ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad ]]"

echo "▸ Journey 2b: an external disk (a disk image attached without Finder seeing it)"
DMG="$FIX/disk.dmg"
hdiutil create -size 20m -fs APFS -volname RightHandTestDisk "$DMG" -quiet && \
  MOUNT=$(hdiutil attach -nobrowse -noverify "$DMG" | awk -F'\t' '/RightHandTestDisk/{print $NF}' | tail -1)
if [[ -n "${MOUNT:-}" && -d "$MOUNT" ]]; then
  enqueue payload="{\"copyTo\":{\"path\":\"$MOUNT\"}}" items="$WORK/Archive" folder="$WORK"
  check "Copy To an external disk" "[[ -f '$MOUNT/Archive/Notes.txt' ]]"
  enqueue payload='{"newFile":{"templateID":"builtin.md"}}' background=1 folder="$MOUNT"
  check "New File on an external disk" "[[ -f '$MOUNT/untitled.md' ]]"
  enqueue payload="{\"moveTo\":{\"path\":\"$WORK/Clients\"}}" items="$MOUNT/untitled.md" folder="$MOUNT"
  check "Move from the external disk back to the Mac" "[[ -f '$WORK/Clients/untitled.md' && ! -e '$MOUNT/untitled.md' ]]"
  enqueue payload='{"makeSymlink":{}}' items="$MOUNT/Archive" folder="$MOUNT"
  check "Symbolic link on an external disk" "[[ -L '$MOUNT/Archive link' ]]"
  hdiutil detach "$MOUNT" -quiet
else
  echo "  ✗ couldn't attach a test disk"; FAIL=$((FAIL+1))
fi

echo "▸ Journey 3: a custom script limited to images"
cp /System/Library/Desktop\ Pictures/*.heic "$WORK/Pictures/" 2>/dev/null || sips -s format png /System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericDocumentIcon.icns --out "$WORK/Pictures/photo.png" >/dev/null 2>&1
printf 'x' > "$WORK/Pictures/photo.jpg"
LOG="$WORK/script.log"
ACTION=$("$DBG" cmd=addAction name="Log Images" kinds=images approve=1 script="printf '%s\n' \"\$@\" > '$LOG'; pwd >> '$LOG'" | json "d['id']")
check "Shows for an image" "[[ '$(menu items="$WORK/Pictures/photo.jpg" folder="$WORK/Pictures")' == *'Log Images'* ]]"
check "Hidden for a text file" "[[ '$(menu items="$WORK/Notes.txt" folder="$WORK")' != *'Log Images'* ]]"
check "Hidden for an image plus a text file" "[[ '$(menu items="$WORK/Pictures/photo.jpg\n$WORK/Notes.txt" folder="$WORK")' != *'Log Images'* ]]"
enqueue payload="{\"custom\":{\"_0\":\"$ACTION\"}}" items="$WORK/Pictures/photo.jpg" folder="$WORK/Pictures"
sleep 2
check "The script received the image's path and ran in its folder" "[[ \"$(head -1 "$LOG" 2>/dev/null)\" == '$WORK/Pictures/photo.jpg' && \"$(tail -1 "$LOG" 2>/dev/null)\" == *'/Pictures' ]]"

echo "▸ Journey 4: reorder and hide, published at once"
SNAP=$(echo "$STATE" | json "d['snapshotFile']")
"$DBG" cmd=edit op=hide command=cut >/dev/null
check "Hidden Cut is gone from the menu" "[[ '$(menu items="$WORK/Notes.txt" folder="$WORK")' != *'\"Cut\"'* ]]"
check "The snapshot the extension reads says so" "python3 -c \"import json; d=json.load(open('$SNAP')); e=[x for x in d['layout']['entries'] if x['kind'].get('command',{}).get('_0')=='cut']; exit(0 if e and e[0]['isHidden'] else 1)\""
"$DBG" cmd=edit op=top command=makeSymlink >/dev/null
check "Moved to the top" "[[ \"$("$DBG" cmd=resolve items="$WORK/Notes.txt" folder="$WORK" | json "d['menu'][0]")\" == 'Make Symbolic Link' ]]"
"$DBG" cmd=undo >/dev/null; "$DBG" cmd=undo >/dev/null
check "Undo puts both back" "[[ '$(menu items="$WORK/Notes.txt" folder="$WORK")' == *'\"Cut\"'* ]]"

echo "▸ Journey 5 (host side): a request left while RightHand was not running"
REQ_DIR=$(echo "$STATE" | json "d['requestsFolder']")
pkill -x RightHand; sleep 0.5
ID=$(uuidgen)
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
mkdir -p "$REQ_DIR"
cat > "$REQ_DIR/$ID.json" <<JSON
{"createdAt":"$NOW","folder":"$WORK","format":1,"id":"$ID","isBackground":true,"items":[],"payload":{"newFile":{"templateID":"builtin.md"}}}
JSON
OLD=$(uuidgen)
cat > "$REQ_DIR/$OLD.json" <<JSON
{"createdAt":"2026-01-01T00:00:00Z","folder":"$WORK","format":1,"id":"$OLD","isBackground":true,"items":[],"payload":{"newFile":{"templateID":"builtin.txt"}}}
JSON
open -g "$APP" --args -RightHandFixtures YES -RightHandFixturesKeep YES
sleep 4
check "On launch RightHand performs the waiting request" "[[ -f '$WORK/untitled.md' ]]"
check "An old request is dropped, not performed" "[[ ! -e '$WORK/untitled 3.txt' && ! -e '$WORK/untitled.txt' ]]"
check "The queue is empty again" "[[ \"$(state | json "d['pendingRequests']")\" == 0 ]]"

MEM=$(state | json "d['memoryMB']")
echo "▸ Memory now: ${MEM} MB (Debug build)"
echo
echo "Passed $PASS, failed $FAIL"
[[ $FAIL -eq 0 ]]
