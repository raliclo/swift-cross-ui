#!/usr/bin/env zsh
# p78_send_urls_ios.zsh -- P78's pass condition on iOS: open it cold with one URL, send a second
# while it is in front, and check its log for "received 2", launch then running.
#
#   zsh testapp/test_support/p78_send_urls_ios.zsh            the simulator IOS_SIM_DEVICE names
#   zsh testapp/test_support/p78_send_urls_ios.zsh --help
#
# Builds P78, then replays actions/ios/P78-received-twice.actions, whose openurl rows the XCUITest runner performs. Under the scene life cycle the two URLs reach the app
# in different places -- the launch URL in the scene's connection options, the second in
# scene(_:openURLContexts:) -- and before 2026-12-17 neither was delivered (A2), which is why both are
# sent. A URL launch passes no arguments, so a p78-debug file in the app's Documents turns its log on.
# Exit 0 on a pass.
#
# P78 在 iOS 上的通過條件：以一個 URL 冷啟動，app 在前景時再送第二個，檢查紀錄有「received 2」,先 launch 後
# running。在 scene 生命週期下兩個 URL 從不同地方進來(啟動 URL 在 scene 的連線選項裡，第二個經
# scene(_:openURLContexts:)),2026-12-17 之前兩者都沒有被傳遞(A2),所以兩個都送。URL 啟動不帶參數，因此由 app
# Documents 裡的 p78-debug 檔開啟紀錄。URL 由 XCUITest runner 依 actions/ios/P78-received-twice.actions 的 openurl 列開啟。通過時以 0 結束。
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
# On failure, what is needed to tell "the URL never launched the app" from "the app
# ran but wrote its log elsewhere", since nobody can watch the CI simulator: the
# installed URL types, Documents, whether the process is alive, the simulator log
# lines about the scheme or the app, and a screenshot (a system prompt shows there).
# 失敗時印出分辨「URL 沒把 app 叫起來」與「app 有跑但紀錄寫到別處」所需的資訊，因為沒人看得到 CI 的模擬器：
# 已安裝的 URL types、Documents、行程是否還在、模擬器 log 中有關此 scheme 或此 app 的行，以及一張截圖(系統確認框會出現在那裡)。
diagnose() {
    print -r -- "== P78 diagnostics"
    local app_dir
    app_dir="$(xcrun simctl get_app_container "$device" "$bundle" app 2>/dev/null)"
    print -r -- "-- installed URL types ($app_dir)"
    [ -n "$app_dir" ] && plutil -extract CFBundleURLTypes xml1 -o - "$app_dir/Info.plist" 2>&1
    print -r -- "-- Documents"
    [ -n "${data:-}" ] && ls -la "$data/Documents" 2>&1
    [ -n "${log:-}" ] && [ -f "$log" ] && { print -r -- "-- $log"; cat "$log"; }
    print -r -- "-- process"
    xcrun simctl spawn "$device" launchctl list 2>/dev/null | grep -i debugTarget
    print -r -- "-- simulator log, last 3 minutes"
    xcrun simctl spawn "$device" log show --last 3m --style compact \
        --predicate 'eventMessage CONTAINS[c] "scui-testapp" OR process == "debugTarget" OR (process == "SpringBoard" AND eventMessage CONTAINS[c] "openURL")' \
        2>&1 | grep -v -E "InterfaceStyle|KeyboardScene|ScenePostSettings" | tail -120
    xcrun simctl io "$device" screenshot --type=png "$shots/p78-ios-fail-$(date +%Y%m%d-%H%M%S).png" >/dev/null 2>&1
}
fail() { print -u2 -r -- "ios: FAIL -- $*"; diagnose; exit 1; }

zsh "$testapp/test_ios.zsh" P78 --no-showtime || fail "build or install failed"
xcrun simctl terminate "$device" "$bundle" >/dev/null 2>&1
data="$(xcrun simctl get_app_container "$device" "$bundle" data)" || fail "no data container for $bundle"
mkdir -p "$data/Documents"
log="$data/Documents/p78-debug-events.log"
rm -f "$log"
# The marker is not made here; see the replay below. 標記不在這裡建；見下方的重放。

# The URLs are opened by the XCUITest runner (openurl rows), not simctl openurl: on iOS 27 a
# custom scheme from simctl first asks "Open in debugTarget?" and nothing launches unattended
# (run 49968191518). The file ends the app, opens scui-testapp://launch cold, waits, then opens
# scui-testapp://running while it is in front.
# URL 由 XCUITest runner 開啟(openurl 列),不用 simctl openurl:iOS 27 上 simctl 的自訂 scheme 會先問
# 「Open in debugTarget?」,無人值守時什麼都不會啟動(run 49968191518)。動作檔先結束 app、以冷啟動開
# scui-testapp://launch、等待，再於前景時開 scui-testapp://running。
replay="$testapp/actions/ios/P78-received-twice.actions"
zsh "$testapp/test_ios.zsh" P78 --no-build --actionfile "$replay" || fail "replay of ${replay:t} failed"
# The data container is looked up again: the install in test_ios.zsh left the one above without
# its Documents (run 49980197356), and the p78-debug marker is made there by the action file's
# `# document-file` line. 重新查資料容器:test_ios.zsh 的安裝讓上面那個失去 Documents(run 49980197356),
# p78-debug 標記由動作檔的 `# document-file` 列在那裡建立。
data="$(xcrun simctl get_app_container "$device" "$bundle" data)" || fail "no data container for $bundle after the replay"
log="$data/Documents/p78-debug-events.log"
grep -aq 'RENDER COMPLETE' "$log" 2>/dev/null || fail "P78 never rendered with the marker set"
print -r -- "== $log"
cat "$log"
print -r -- "=="

xcrun simctl io "$device" screenshot --type=png "$shots/p78-ios-final-$(date +%Y%m%d-%H%M%S).png" >/dev/null 2>&1
xcrun simctl terminate "$device" "$bundle" >/dev/null 2>&1
rm -f "$data/Documents/p78-debug"
got="$(grep -ao 'received [0-9]*: .*' "$log" 2>/dev/null | tr '\n' ';')"
if [[ "$got" == "received 1: scui-testapp://launch;received 2: scui-testapp://running;" ]]; then
    print -r -- "ios: PASS -- $got"
    exit 0
fi
fail "got \"${got:-nothing}\""
