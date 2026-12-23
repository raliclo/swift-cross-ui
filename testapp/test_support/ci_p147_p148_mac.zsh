#!/usr/bin/env zsh
# P147 and P148 on macOS, beyond what the sweep can do without a prompt. For CI only: it answers the
# system's own dialogs and turns the machine's location on.
#   zsh testapp/test_support/ci_p147_p148_mac.zsh testapp/output/P147 testapp/output/P148 OUTPUT_DIR [--before]
#
# With --before, ahead of the sweep: a runner comes with location off for the whole machine, so P147 must
# say .servicesDisabled; then location is turned on, and P147's row in the sweep sees "not asked".
#
# 1. P147: Core Location's dialog, refused, then allowed. A runner has no way to know where it is, and
#    macOS has no tool that tells it, so "allowed" is checked up to the permission.
# 2. P148: LocalAuthentication's dialog with a wrong password, cancelled, and closed by the app. The right
#    password is not tried: the runner's is unknown, and macOS lets not even root change it.
#
# macOS 上的 P147 與 P148,補足 sweep 在不出現詢問時做不到的部分。僅供 CI 使用：它會回答系統自己的對話框，並開啟這台機器的定位。加上 --before
# 時在 sweep 之前執行:runner 原本關閉了整台機器的定位，所以 P147 必須回答 .servicesDisabled;接著開啟定位,sweep 中的 P147 才會看到「尚未詢問」。
# 1. P147:Core Location 的對話框，先拒絕、再允許。runner 無從得知自己在哪裡,macOS 也沒有工具能告訴它，所以「允許」只檢查到權限為止。
# 2. P148:LocalAuthentication 的對話框，測試錯誤密碼、取消，以及由 app 關閉。沒有測試正確的密碼:runner 的密碼未知,macOS 連 root 也不讓更改。
set -uo pipefail
[[ "${CI:-}" == true ]] || { print -u2 "for CI only: it answers the system's dialogs"; exit 2; }
app147="${1:A}" app148="${2:A}" out="${3:A}" here="${0:A:h}"
mkdir -p "$out"
failures=0

# A bundle like test_common.zsh's: the usage strings are read from it, and it has to be sealed.
# 與 test_common.zsh 相同的 bundle:用途說明字串由它讀取，而且必須封存。
bundle() { # executable, a word of its own for the permission -> prints the path inside its bundle
    local root="$out/${1:t}-$2.app"
    rm -rf "$root"; mkdir -p "$root/Contents/MacOS"
    cp "$here/../macContainer/appTemplate.app/Info.plist" "$root/Contents/Info.plist"
    local name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$root/Contents/Info.plist")"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier dev.swiftcrossui.testapp.ci.$2" "$root/Contents/Info.plist"
    cp "$1" "$root/Contents/MacOS/$name"
    codesign --force --sign - "$root" >/dev/null 2>&1
    print -r -- "$root/Contents/MacOS/$name"
}
expect() { # name, pattern
    if grep -qaE -- "$2" "$out/$1.log"; then print "ok: $1 has: $2"
    else print "::error::$1 lacks: $2"; failures=$((failures + 1)); tail -20 "$out/$1.log"; fi
}
start() { # name, executable, arguments...
    local name=$1 exe=$2; shift 2
    print "== $name: $*"
    # An action-file run opens at (32, 32). / 動作檔執行會開在 (32, 32)。
    SCUI_DEBUG_EVENTS_DIR="$out" "$exe" "$@" -actionfile "$here/../actions/mac/P148-query.actions" \
        > "$out/$name.log" 2>&1 &
    app=$!
}
finish() { # name, seconds
    local i
    for (( i = 0; i < $2 * 5; i++ )); do grep -qaE 'P14[78] (PASS|FAIL)' "$out/$1.log" && break; sleep 0.2; done
    kill $app 2>/dev/null; wait $app 2>/dev/null
    grep -aE '^P14[78] ' "$out/$1.log" | grep -vE 'P147 (every|far) [0-9]+:'
}
# The question comes from a process System Events does not list, always in the same place at 1920x1080.
# 詢問來自 System Events 沒有列出的行程，在 1920x1080 下位置固定。
click() { # x, y
    swift -e "import CoreGraphics; import Foundation
let p = CGPoint(x: $1, y: $2)
for t in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
    CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(150_000)
}"
}


sw_vers; csrutil status
if [[ "${4:-}" == --before ]]; then
# As the runner comes: location is off for the whole machine. / runner 原本的狀態：整台機器的定位是關閉的。
start p147-off "$(bundle "$app147" off)" -p147 off
finish p147-off 30
expect p147-off 'P147 PASS \(off\)'
sudo defaults write /var/db/locationd/Library/Preferences/ByHost/com.apple.locationd LocationServicesEnabled -int 1
sudo killall locationd; sleep 5
rm -rf "$out"/*.app
exit $(( failures > 0 ))
fi

print "== 1. the location dialog"
start p147-refused "$(bundle "$app147" refused)" -p147 refused
sleep 4; screencapture -x "$out/p147-prompt.png"
click 901 420  # Don't Allow
finish p147-refused 30
expect p147-refused 'P147 PASS \(refused\)'
sudo plutil -p /var/db/locationd/clients.plist 2>&1 | grep -A12 'swiftcrossui' | head -30

# Another identifier, so Core Location has not been answered for it. / 換一個 identifier,讓 Core Location 尚未得到它的答案。
start p147-allowed "$(bundle "$app147" allowed)" -p147 allowed
sleep 4; screencapture -x "$out/p147-prompt-allow.png"
click 1019 420  # Allow
finish p147-allowed 60
expect p147-allowed 'P147 PASS \(allowed\)'

print "== 2. the authentication dialog"
exe148="$(bundle "$app148" authenticate)"
# name, steps, what to type for the first dialog, the verdict. / 名稱、步驟、對第一個對話框輸入什麼、預期結果。
authenticate() {
    local name=$1 steps=$2 typed=$3 expected=$4 i word
    start $name "$exe148" -p148 "$steps"
    if [[ -n "$typed" ]]; then
        for i in {1..200}; do grep -qa 'P148 ASKING 1 ' "$out/$name.log" && break; sleep 0.1; done
        sleep 3; screencapture -x "$out/$name.png"
        for word in ${=typed}; do
            if [[ $word == Escape ]]; then osascript -e 'tell application "System Events" to key code 53'
            else osascript -e 'on run {t}' -e 'tell application "System Events"' -e 'keystroke t' -e 'delay 0.5' -e 'key code 36' -e 'end tell' -e 'end run' "$word"; fi
            sleep 4
        done
        screencapture -x "$out/$name-after.png"
    fi
    finish $name 40
    expect $name "$expected"
}
authenticate p148-app-cancels both=appCancels '' 'P148 PASS'
authenticate p148-cancelled both=cancelled Escape 'P148 PASS'
# LocalAuthentication keeps asking after a wrong password, so it ends with Escape: cancelled, not matched.
# LocalAuthentication 在密碼錯誤後會繼續詢問，所以以 Escape 結束：是取消，不是相符。
authenticate p148-wrong both=cancelled "wrong1 wrong2 wrong3 Escape" "P148 PASS"
authenticate p148-wrong-expected-right both=matched "wrong1 Escape" "P148 FAIL .*was cancelled"
rm -rf "$out"/*.app
exit $(( failures > 0 ))
