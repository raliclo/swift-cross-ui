#!/usr/bin/env zsh
# P155 on iOS, started by its link: with page 7, a PASS, and with page 8, which must FAIL. That a link and an NSUserActivity reach
# the app while it runs is in the sweep's row. An app that a URL starts has no arguments and no stdout: its log is in Documents.
#   zsh testapp/test_support/p155_ios.zsh            the simulator IOS_SIM_DEVICE names
#
# iOS 上由連結啟動的 P155:第 7 頁為 PASS,第 8 頁必須 FAIL。執行中收到連結與 NSUserActivity 的情況在 sweep 那一列。由 URL 啟動的 app 沒有參數也沒有 stdout:紀錄在 Documents 裡。
set -uo pipefail
testapp="${0:A:h:h}"
device="${IOS_SIM_DEVICE:-swift-cross-ui}" bundle=dev.swiftcrossui.testapp.debugTarget
output="$testapp/output"; mkdir -p "$output/screenshots"
failures=0
for run in cold page8; do
    zsh "$testapp/test_ios.zsh" P155 --no-build --actionfile "$testapp/test_support/p155_ios_$run.actions" > "$output/p155-ios-$run.log" 2>&1 \
        || { print "::error::the replay of p155_ios_$run.actions failed"; tail -30 "$output/p155-ios-$run.log"; failures=$((failures + 1)); }
    data="$(xcrun simctl get_app_container "$device" "$bundle" data)"
    log="$data/Documents/p155-debug-events.log"
    print "== $run"; cat "$log"; cp "$log" "$output/p155-ios-$run-events.log"
    xcrun simctl io "$device" screenshot --type=png "$output/screenshots/p155-ios-$run.png" >/dev/null 2>&1
    pattern='P155 PASS \(continued from outside'; [[ $run == page8 ]] && pattern='P155 FAIL \(from outside: .*page is 8'
    if grep -qaE -- "$pattern" "$log"; then print "ok: $run"; else print "::error::$run: no $pattern"; failures=$((failures + 1)); fi
    rm -f "$log"
done
exit $(( failures > 0 ))
