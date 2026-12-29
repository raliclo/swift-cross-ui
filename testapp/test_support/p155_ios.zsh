#!/usr/bin/env zsh
# P155 on iOS with what iOS brings: started by its link with page 7, a PASS, and with page 8, which must FAIL; and started by
# another URL, then given the link while it runs: its whole check, a PASS. The sweep's row has the rest. An app that a URL
# starts has no arguments and no stdout: its log is in Documents, and that log decides. For the link given to the running app
# XCTest can fail afterwards, "has not loaded accessibility", though iOS delivered it (run 52426167881): that is noted only.
#   zsh testapp/test_support/p155_ios.zsh            the simulator IOS_SIM_DEVICE names
#
# iOS 上由系統帶來的情況：以連結啟動，第 7 頁為 PASS,第 8 頁必須 FAIL;以及先由另一個 URL 啟動、執行中再收到連結：完整檢查，為 PASS。其餘在 sweep 那一列。由 URL 啟動的 app 沒有參數也沒有 stdout:
# 紀錄在 Documents 裡，並以它判定。把連結交給執行中的 app 之後,XCTest 可能以「has not loaded accessibility」失敗，但 iOS 已送達(run 52426167881):只註明，不算失敗。
set -uo pipefail
testapp="${0:A:h:h}"
device="${IOS_SIM_DEVICE:-swift-cross-ui}" bundle=dev.swiftcrossui.testapp.debugTarget
output="$testapp/output"; mkdir -p "$output/screenshots"
failures=0
for run in cold page8 running; do
    old="$(xcrun simctl get_app_container "$device" "$bundle" data 2>/dev/null)" && rm -f "$old/Documents/p155-debug-events.log"
    zsh "$testapp/test_ios.zsh" P155 --no-build --actionfile "$testapp/test_support/p155_ios_$run.actions" > "$output/p155-ios-$run.log" 2>&1 \
        || if [[ $run == running ]]; then print "note: the runner ended with an error after p155_ios_$run.actions"; grep -a "error: -\[" "$output/p155-ios-$run.log" | cut -c1-300
        else print "::error::the replay of p155_ios_$run.actions failed"; tail -30 "$output/p155-ios-$run.log"; failures=$((failures + 1)); fi
    data="$(xcrun simctl get_app_container "$device" "$bundle" data)"
    log="$data/Documents/p155-debug-events.log"
    print "== $run"; cat "$log"; cp "$log" "$output/p155-ios-$run-events.log"
    xcrun simctl io "$device" screenshot --type=png "$output/screenshots/p155-ios-$run.png" >/dev/null 2>&1
    pattern='P155 PASS \(continued from outside'; [[ $run == page8 ]] && pattern='P155 FAIL \(from outside: .*page is 8'
    [[ $run == running ]] && pattern='the link, opened from outside while the app runs: \["P155 page 7.*'
    if [[ $run == running ]] && ! grep -qaE 'P155 PASS \(advertised' "$log"; then print "::error::$run: the whole check did not pass"; failures=$((failures + 1)); fi
    if grep -qaE -- "$pattern" "$log"; then print "ok: $run"; else print "::error::$run: no $pattern"; failures=$((failures + 1)); fi
    rm -f "$log"
done
exit $(( failures > 0 ))
