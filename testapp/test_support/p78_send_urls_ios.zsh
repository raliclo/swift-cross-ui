#!/usr/bin/env zsh
# p78_send_urls_ios.zsh -- P78's pass condition on iOS: open it cold with one URL, send a second
# while it is in front, and check its log for "received 2", launch then running.
#
#   zsh testapp/test_support/p78_send_urls_ios.zsh            the simulator IOS_SIM_DEVICE names
#   zsh testapp/test_support/p78_send_urls_ios.zsh --help
#
# Builds and installs P78 (test_ios.zsh P78). Under the scene life cycle the two URLs reach the app
# in different places -- the launch URL in the scene's connection options, the second in
# scene(_:openURLContexts:) -- and before 2026-12-17 neither was delivered (A2), which is why both are
# sent. A URL launch passes no arguments, so a p78-debug file in the app's Documents turns its log on.
# Exit 0 on a pass.
#
# P78 在 iOS 上的通過條件：以一個 URL 冷啟動，app 在前景時再送第二個，檢查紀錄有「received 2」,先 launch 後
# running。在 scene 生命週期下兩個 URL 從不同地方進來(啟動 URL 在 scene 的連線選項裡，第二個經
# scene(_:openURLContexts:)),2026-12-17 之前兩者都沒有被傳遞(A2),所以兩個都送。URL 啟動不帶參數，因此由 app
# Documents 裡的 p78-debug 檔開啟紀錄。通過時以 0 結束。
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,12p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
set -uo pipefail
testapp="${script_path:h:h}"
shots="$testapp/output/screenshots"
mkdir -p "$shots"
device="${IOS_SIM_DEVICE:-swift-cross-ui}"
bundle=dev.swiftcrossui.testapp.debugTarget
fail() { print -u2 -r -- "ios: FAIL -- $*"; exit 1; }

zsh "$testapp/test_ios.zsh" P78 --no-showtime || fail "build or install failed"
xcrun simctl terminate "$device" "$bundle" >/dev/null 2>&1
data="$(xcrun simctl get_app_container "$device" "$bundle" data)" || fail "no data container for $bundle"
mkdir -p "$data/Documents"
log="$data/Documents/p78-debug-events.log"
rm -f "$log"
: > "$data/Documents/p78-debug"

# Cold: the app is not running, so the URL arrives with the scene's connection.
# 冷啟動:app 未執行，所以 URL 隨 scene 的連線一起進來。
xcrun simctl openurl "$device" scui-testapp://launch || fail "openurl launch"
SECONDS=0
until grep -aq 'RENDER COMPLETE' "$log" 2>/dev/null; do
    [ "$SECONDS" -lt 60 ] || fail "P78 did not render within 60 s"
    sleep 1
done
sleep 2
# Running: the scene is connected, so the URL goes to scene(_:openURLContexts:).
# 執行中:scene 已連線，所以 URL 交給 scene(_:openURLContexts:)。
xcrun simctl openurl "$device" scui-testapp://running || fail "openurl running"
sleep 4

xcrun simctl io "$device" screenshot --type=png "$shots/p78-ios-final-$(date +%Y%m%d-%H%M%S).png" >/dev/null 2>&1
xcrun simctl terminate "$device" "$bundle" >/dev/null 2>&1
rm -f "$data/Documents/p78-debug"
got="$(grep -ao 'received [0-9]*: .*' "$log" 2>/dev/null | tr '\n' ';')"
if [[ "$got" == "received 1: scui-testapp://launch;received 2: scui-testapp://running;" ]]; then
    print -r -- "ios: PASS -- $got"
    exit 0
fi
fail "got \"${got:-nothing}\""
