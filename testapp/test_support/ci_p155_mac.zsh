#!/usr/bin/env zsh
# P155 on macOS, started by the system with an activity. The sweep's row proves the rest; this needs an app that Launch
# Services knows, so it makes one round the built P155, with a scheme of its own and P155's activity types.
#   1. `open LINK` with the app not running: macOS starts it and page 7 arrives: PASS
#   2. `open LINK` of page 8 while it waits: must FAIL, so 1 compared what arrived
#   3. what the system's own service, useractivityd, notes of the activity that P155 advertises
# No other device takes part: Handoff needs a second one with the same Apple Account, which no CI machine has.
#   zsh testapp/test_support/ci_p155_mac.zsh testapp/output/P155[-gtk4] OUTPUT_DIR
#
# macOS 上由系統以活動啟動的 P155。其餘由 sweep 那一列證明；這裡需要 Launch Services 認得的 app,所以以建好的 P155 做一個，帶有自己的 scheme 與 P155 的活動類型。
# 1. app 沒有執行時 `open LINK`:macOS 啟動它，第 7 頁送達:PASS。2. 它在等待時 `open` 第 8 頁的連結：必須 FAIL,所以 1 確實比較了內容。3. 系統自己的服務 useractivityd 對 P155 所公布活動的紀錄。
# 沒有其他裝置參與:Handoff 需要第二台使用相同 Apple 帳號的裝置，CI 機器沒有。
set -uo pipefail
binary="${1:A}" out="${2:A}" here="${0:A:h}"
mkdir -p "$out"
failures=0
scheme="scui-p155-${${binary:t:l}//-/}"
bundle="$out/${binary:t}.app"
plist="$bundle/Contents/Info.plist"
rm -rf "$bundle"; mkdir -p "$bundle/Contents/MacOS"
cp "$here/../macContainer/appTemplate.app/Info.plist" "$plist"
cp "$binary" "$bundle/Contents/MacOS/debugTarget"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier dev.swiftcrossui.testapp.ci.${${binary:t:l}//-/}" \
    -c "Add :CFBundleURLTypes array" -c "Add :CFBundleURLTypes:0 dict" \
    -c "Add :CFBundleURLTypes:0:CFBundleURLName string p155" \
    -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes array" \
    -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string $scheme" "$plist"
codesign --force --sign - "$bundle"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$bundle"

link="$(sed -n 's/^# launch-args: -p155 listen scui-testapp//p' "$here/../actions/wsl/P155-launched-by-its-link.actions")"
wrong="$(python3 -I - "$link" <<'P'
import base64, sys
head, payload = sys.argv[1].split("?a=")
data = base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)).replace(b'"int":7', b'"int":8')
print(head + "?a=" + base64.urlsafe_b64encode(data).decode().rstrip("="))
P
)"
events="$out/${binary:t}-events"
launchctl setenv SCUI_DEBUG_EVENTS_DIR "$events"  # `open` gives an app no environment / `open` 不會給 app 環境變數
run() { # name, link, pattern
    rm -rf "$events"; mkdir -p "$events"
    print "== $1: open $scheme$2" | cut -c1-120
    open "$scheme$2" || { print "::error::open failed"; failures=$((failures + 1)); }
    for i in {1..80}; do grep -qaE 'P155 (PASS|FAIL)' "$events/p155-debug-events.log" 2>/dev/null && break; sleep 0.5; done
    cat "$events/p155-debug-events.log"
    screencapture -x "$out/${binary:t}-$1.png"
    if grep -qaE -- "$3" "$events/p155-debug-events.log"; then print "ok: $1"; else
        print "::error::$1: no $3"; failures=$((failures + 1)); fi
    pkill -f "$bundle/Contents/MacOS/debugTarget"; sleep 2
}
run launched "$link" 'P155 PASS \(continued from outside'
run page8 "$wrong" 'P155 FAIL \(from outside: .*page is 8'
launchctl unsetenv SCUI_DEBUG_EVENTS_DIR

print "== useractivityd"
rm -rf "$events"; mkdir -p "$events"
SCUI_DEBUG_EVENTS_DIR="$events" "$bundle/Contents/MacOS/debugTarget" -p155 listen > "$out/${binary:t}-advertise.log" 2>&1 &
sleep 8
kill $! 2>/dev/null
/usr/bin/log show --last 1m --info --debug --style compact \
    --predicate 'process == "useractivityd" OR eventMessage CONTAINS "p155.reading"' > "$out/${binary:t}-useractivityd.log" 2>&1
grep -c . "$out/${binary:t}-useractivityd.log"
grep -a 'p155' "$out/${binary:t}-useractivityd.log" | cut -c1-240 | head -20
exit $(( failures > 0 ))
