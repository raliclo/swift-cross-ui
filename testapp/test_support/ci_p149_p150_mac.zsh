#!/usr/bin/env zsh
# P149 and P150 on macOS with a choice made in the system's pickers, by clicks on what the screen shows.
# The sweep only opens and closes them. Everything chosen is made here: three images, and the invented
# contacts of p150_contacts.vcf. For CI only: it adds them to the machine's photos and contacts.
#   zsh testapp/test_support/ci_p149_p150_mac.zsh testapp/output/P149 testapp/output/P150 OUTPUT_DIR
#
# 在 macOS 上，依畫面所示點擊，於系統的選擇器中真的做出選擇的 P149 與 P150。sweep 只開啟並關閉它們。被選擇的一切都在這裡產生：三張圖片，以及
# p150_contacts.vcf 中虛構的聯絡人。僅供 CI 使用：它會把它們加進這台機器的照片與聯絡人。
set -uo pipefail
[[ "${CI:-}" == true ]] || { print -u2 "for CI only: it adds photos and contacts to this machine"; exit 2; }
app149="${1:A}" app150="${2:A}" out="${3:A}" here="${0:A:h}"
mkdir -p "$out"
failures=0

# Xcode's own swiftc: the toolchain the apps are built with did not build these (CI run 51468723696).
# 用 Xcode 自己的 swiftc:建置 app 所用的 toolchain 無法建置這兩個(CI run 51468723696)。
for tool in screen_click p150_mac_contacts; do
    env -u TOOLCHAINS xcrun --toolchain XcodeDefault swiftc -swift-version 5 -o "$out/$tool" "$here/$tool.swift" > "$out/build-$tool.log" 2>&1
    [[ -x "$out/$tool" ]] || { print "::error::$tool did not build"; tail -40 "$out/build-$tool.log"; exit 1; }
done
see() { "$out/screen_click" "$@"; }
shot() { screencapture -x "$out/$1.png"; }
key() { osascript -e "tell application \"System Events\" to key code $1"; }
# macOS' own questions, always in the same place at 1920x1080. / macOS 自己的詢問，在 1920x1080 下位置固定。
allow_contacts() { see at 1018 356; }
allow_control() { see at 1018 420; }
# Searches for a name and clicks the first row; both stay in one place in the popover. After a choice the
# search field has no focus, so it is clicked first. / 搜尋名稱並點擊第一列，兩者在 popover 中的位置固定。選擇之後搜尋欄沒有焦點，所以先點擊它。
person() {
    see window debugTarget 306 35; sleep 0.5
    # Not Command-A, which needs the Edit menu a GTK app does not have. / 不用 Command-A,它需要 GTK app 所沒有的 Edit 選單。
    osascript -e 'tell application "System Events" to repeat 24 times' -e 'key code 51' -e 'end repeat' 2>/dev/null
    osascript -e "tell application \"System Events\" to keystroke \"$1\""
    sleep 2; shot "$name-$number-$1"; see window debugTarget 230 82; sleep 2
}
photo() { see color debugTarget $1; sleep 1.5; }
# The rightmost button of the picker's bottom bar. / 選擇器底部列最右邊的按鈕。
confirm() { shot "$name-$number-chosen"; see window debugTarget 711 511; }
bundle() { # executable, a word of its own -> prints the path inside its bundle
    local root="$out/${1:t}-$2.app"
    rm -rf "$root"; mkdir -p "$root/Contents/MacOS"
    cp "$here/../macContainer/appTemplate.app/Info.plist" "$root/Contents/Info.plist"
    local name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$root/Contents/Info.plist")"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier dev.swiftcrossui.testapp.ci.$2" "$root/Contents/Info.plist"
    # Only the helper that adds contacts may ask for them; P150 must work without it.
    # 只有加入聯絡人的輔助程式可以要求存取;P150 沒有它也必須能運作。
    [[ "$2" == addcontacts ]] && /usr/libexec/PlistBuddy \
        -c "Add :NSContactsUsageDescription string adds invented contacts" "$root/Contents/Info.plist"
    cp "$1" "$root/Contents/MacOS/$name"
    codesign --force --sign - "$root" >/dev/null 2>&1
    print -r -- "$root"
}
expect() { # name, pattern
    if grep -qaE -- "$2" "$out/$1.log"; then print "ok: $1 has: $2"
    else print "::error::$1 lacks: $2"; failures=$((failures + 1)); tail -20 "$out/$1.log"; fi
}
run_app() { # name, app, executable, steps, then what to do for each picker
    local name=$1 app=$2 exe=$3 steps=$4 number=0 action i; shift 4
    local log="$out/$name.log"
    print "== $name: $steps"
    # Through `open`, so that macOS holds the app itself responsible: started from here it would have the
    # access to contacts that this script asks for. / 經由 `open`,讓 macOS 視 app 自己為負責者：從這裡直接啟動時，它會擁有本腳本所要求的聯絡人存取權。
    : > "$log"
    open -n --stdout "$log" --stderr "$log" --env SCUI_DEBUG_EVENTS_DIR="$out" "$exe" --args -${app:l} "$steps" \
        -actionfile "$here/../actions/mac/$app-2-hold.actions"  # opens at (32, 32) / 開在 (32, 32)
    for action in "$@"; do
        number=$((number + 1))
        for i in {1..300}; do grep -qaE "$app (ASKING $number |PASS|FAIL)" "$log" && break; sleep 0.1; done
        sleep 3; shot "$name-$number"
        eval "$action"
        shot "$name-$number-after"
    done
    for i in {1..200}; do grep -qaE "$app (PASS|FAIL)" "$log" && break; sleep 0.2; done
    shot "$name-end"
    pkill -x debugTarget; sleep 1
    grep -aE "^$app " "$log"
}

print "== contacts"
helper="$(bundle "$out/p150_mac_contacts" addcontacts)"
"$helper/Contents/MacOS/debugTarget" "$here/p150_contacts.vcf" > "$out/add-contacts.log" 2>&1 &
adder=$!
sleep 5; shot add-contacts; allow_contacts; sleep 3; shot add-contacts-after
for i in {1..20}; do kill -0 $adder 2>/dev/null || break; sleep 1; done
kill $adder 2>/dev/null
cat "$out/add-contacts.log"
grep -q saved "$out/add-contacts.log" || { print "::error::the invented contacts were not added"; failures=$((failures + 1)); }
aurelia=Aurelia_Testperson/15550100/aurelia@example.com
bartolo=Bartolo_Testperson/15550101/bartolo@example.com
exe150="$(bundle "$app150" p150)"
run_app p150-choose P150 "$exe150" "one=$aurelia,several=$aurelia+$bartolo,cancelled" \
    "person Aurelia" "person Aurelia; person Bartolo; key 53" "key 53"
expect p150-choose 'P150 PASS'
run_app p150-wrong P150 "$exe150" "one=$aurelia" "person Bartolo"
expect p150-wrong 'P150 FAIL .*Bartolo'

print "== photos"
python3 -I "$here/make_p149_photos.py" "$out/photos"
osascript -e 'with timeout of 90 seconds' -e 'tell application "Photos"' -e 'activate' -e 'delay 8' \
    -e "import {POSIX file \"$out/photos/p149-orange.png\", POSIX file \"$out/photos/p149-teal.png\", POSIX file \"$out/photos/p149-large.png\"} skip check duplicates yes" \
    -e 'end tell' -e 'end timeout' 2>&1 &
importer=$!
sleep 15; shot photos-question; allow_control
wait $importer; sleep 3; shot photos-import
osascript -e 'tell application "Photos" to quit'
exe149="$(bundle "$app149" p149)"
run_app p149-choose P149 "$exe149" one=640x480,several=800x600+4000x3000,cancelled \
    "photo f07800; confirm" \
    "photo 00968c; photo 7338d8; confirm" "key 53"
expect p149-choose 'P149 PASS'
run_app p149-wrong P149 "$exe149" one=640x480 "photo 00968c; confirm"
expect p149-wrong 'P149 FAIL .*800x600'
rm -rf "$out"/*.app "$out/photos"
exit $(( failures > 0 ))
