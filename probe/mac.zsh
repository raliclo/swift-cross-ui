#!/usr/bin/env zsh
set -uo pipefail
here="${0:A:h}"
mkdir -p /tmp/probe; cd /tmp/probe
sw_vers; csrutil status
swiftc -swift-version 5 -o screen "$here/screen.swift" 2>&1 | grep -E "error" ; ls -l screen
swiftc -swift-version 5 -o probe-bin "$here/probe.swift" 2>&1 | grep -E "error"; ls -l probe-bin
nm -u probe-bin | grep OBJC_CLASS | grep -E "CN|PH"
app=Probe.app; mkdir -p $app/Contents/MacOS; cp probe-bin $app/Contents/MacOS/Probe
plist=$app/Contents/Info.plist
for kv in "CFBundleIdentifier string dev.swiftcrossui.probe" "CFBundleExecutable string Probe" "CFBundlePackageType string APPL" "CFBundleName string Probe" "NSContactsUsageDescription string probe" ; do
  /usr/libexec/PlistBuddy -c "Add :${kv%% *} ${${kv#* }}" $plist; done
codesign -f -s - $app
shot() { screencapture -x "/tmp/probe/$1.png"; echo "--- $1"; ./screen dump | head -60; }
db="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
echo "== contacts: without access, picker"
open -n $app --args contacts; sleep 8; shot contacts-empty; pkill Probe; sleep 1
echo "== add contacts"
open -n $app --args add-contacts; sleep 6; shot add-dialog
./screen text "Allow" ; sleep 1; ./screen dump | head -20; sleep 4; shot add-after; pkill Probe
echo "== contacts picker"
open -n $app --args contacts; sleep 6; shot contacts-1
./screen text Aurelia; sleep 2; shot contacts-2; ./screen text Bartolo; sleep 2; shot contacts-3
osascript -e 'tell application "System Events" to key code 36'; sleep 2; shot contacts-4
osascript -e 'tell application "System Events" to key code 53'; sleep 2; shot contacts-5; pkill Probe
echo "== contacts values"; open -n $app --args contacts-values; sleep 5; ./screen text Aurelia; sleep 2; shot values-1; ./screen text "555 0100"; sleep 2; shot values-2; pkill Probe; echo "== photos"
python3 - <<'PY'
import struct, zlib
def png(path, w, h, rgb):
    row = b"\0" + bytes(rgb) * w
    c = zlib.compressobj(6); d = b"".join(c.compress(row) for _ in range(h)) + c.flush()
    ch = lambda t, b: struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b))
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + ch(b"IDAT", d) + ch(b"IEND", b""))
png("/tmp/probe/orange.png", 640, 480, (240, 120, 0)); png("/tmp/probe/teal.png", 800, 600, (0, 150, 140)); png("/tmp/probe/big.png", 9000, 7000, (90, 60, 200))
PY
open -n $app --args photos; sleep 8; shot photos-empty; pkill Probe
( osascript -e 'with timeout of 60 seconds' -e 'tell application "Photos"' -e 'activate' -e 'delay 5' -e 'import {POSIX file "/tmp/probe/orange.png", POSIX file "/tmp/probe/teal.png", POSIX file "/tmp/probe/big.png"} skip check duplicates yes' -e 'end tell' -e 'end timeout' 2>&1 ) & imp=$!
sleep 15; shot photos-import; sleep 20; shot photos-import2; kill $imp 2>/dev/null
osascript -e 'with timeout of 10 seconds' -e 'tell application "Photos" to count media items' -e 'end timeout'; osascript -e 'tell application "Photos" to quit'; sleep 3; pkill -x Photos
open -n $app --args photos; sleep 10; shot photos-1
./screen color f07800; sleep 2; ./screen color 00968c; sleep 2; shot photos-2
./screen text Add; sleep 6; shot photos-3; pkill Probe
echo "== app log"; cat app.log
