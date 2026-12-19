#!/usr/bin/env zsh
# p138_push_ios.zsh -- P138's push delivery on the iOS simulator: a push sent with
# `xcrun simctl push` while P138 is in front must reach `.onRemoteNotification`.
#
#   zsh testapp/test_support/p138_push_ios.zsh          after P138 is built for iOS (sweep or test_ios.zsh P138)
#   zsh testapp/test_support/p138_push_ios.zsh --help
#
# The simulator delivers `simctl push` to the app by bundle id without an APNs token, so
# this exercises the app-delegate path (didReceiveRemoteNotification) without the paid
# developer account a real token needs. First it waits WITHOUT sending and requires
# "received 0" -- the check seen to fail when no push comes -- then sends one and requires
# "received 1: P138 title|P138 body|p138=ci". The log is the app's own, read from its
# Documents with `simctl get_app_container`. Exit 0 on a pass.
#
# P138 在 iOS 模擬器上的推播送達：P138 在前景時以 `xcrun simctl push` 送出的推播必須到達 `.onRemoteNotification`。
# 模擬器以 bundle id 送達 `simctl push`,不需要 APNs token,所以不需要真正 token 所要的付費開發者帳號就能走過 app delegate 路徑。
# 先「不送」等待並要求「received 0」(沒有推播時檢查會失敗),再送一則並要求「received 1: P138 title|P138 body|p138=ci」。通過時以 0 結束。
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,13p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
testapp="${script_path:h:h}"
device="${IOS_SIM_DEVICE:-swift-cross-ui}"
bundle=dev.swiftcrossui.testapp.debugTarget
out="$testapp/output"
mkdir -p "$out"

zsh "$testapp/test_ios.zsh" P138 -n --no-showtime
data="$(xcrun simctl get_app_container "$device" "$bundle" data)"
log="$data/Documents/p138-debug-events.log"

wait_for() { # pattern seconds
    local i
    for i in {1..$2}; do
        grep -aEq -- "$1" "$log" 2>/dev/null && return 0
        sleep 1
    done
    return 1
}
fail() {
    print -r -- "ios: FAIL -- $1"
    print -r -- "---- $log"
    cat "$log" 2>/dev/null || print "(no log)"
    xcrun simctl io "$device" screenshot "$out/p138-ios-fail-$(date +%Y%m%d-%H%M%S).png" >/dev/null 2>&1 || true
    exit 1
}

wait_for 'RENDER COMPLETE' 60 || fail "P138 never rendered"
wait_for 'P138 (PASS|FAIL)' 70 || fail "registration never answered"
grep -a 'register failed\|token \|P138 PASS\|P138 FAIL' "$log" | sed 's/^/ios: /'

# Negative control: nothing sent, nothing may arrive. / 負向對照：沒送就不可有東西抵達。
sleep 5
if grep -aq 'received 1:' "$log"; then fail "a push arrived before one was sent"; fi
print -r -- "ios: negative control -- nothing sent, received 0 (the check fails without a push)"

payload="$out/p138.apns"
print -r -- '{"aps":{"alert":{"title":"P138 title","body":"P138 body"},"sound":"default"},"p138":"ci"}' >"$payload"
xcrun simctl push "$device" "$bundle" "$payload"
wait_for 'received 1:' 15 || fail "the push sent with simctl push did not reach .onRemoteNotification"
got="$(grep -ao 'received 1: [^(]*' "$log" | head -1 | sed 's/ *$//')"
if [[ "$got" == "received 1: P138 title|P138 body|p138=ci" ]]; then
    print -r -- "ios: PASS -- $got"
    exit 0
fi
fail "got \"$got\""
