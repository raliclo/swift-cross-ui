#!/usr/bin/env zsh
# P148 on the iOS simulator with a face: enrols Face ID, then a face that matches, faces that do not,
# and the app closing the dialog. The notifications are the ones Simulator's Features > Face ID menu
# posts.
#   zsh testapp/test_support/p148_ios.zsh     after P148 is built for iOS (sweep or test_ios.zsh P148)
#
# 在 iOS 模擬器上以臉部執行 P148:登錄 Face ID,然後是相符的臉、不相符的臉，以及由 app 關閉對話框。所用的通知就是 Simulator 的
# Features > Face ID 選單所發送的。
set -uo pipefail
testapp="${0:A:h:h}"
device="${IOS_SIM_DEVICE:-swift-cross-ui}"
bundle=dev.swiftcrossui.testapp.debugTarget
out="$testapp/output"
failures=0
mkdir -p "$out"

post() { xcrun simctl spawn "$device" notifyutil -p "$1"; }
enrol() { # 1 or 0
    xcrun simctl spawn "$device" notifyutil -s com.apple.BiometricKit.enrollmentChanged "$1"
    post com.apple.BiometricKit.enrollmentChanged
}
match() { post com.apple.BiometricKit_Sim.pearl.match; }
nomatch() { post com.apple.BiometricKit_Sim.pearl.nomatch; }

# name, steps, then a function for each dialog. / 名稱、步驟，然後是每個對話框各一個函式。
run_app() {
    local name=$1 steps=$2; shift 2
    local log="$out/p148-ios-$name.log" number=0 action i
    print "== $name: $steps"
    xcrun simctl launch --console-pty --terminate-running-process \
        "$device" "$bundle" --debug -p148 "$steps" > "$log" 2>&1 < /dev/null &
    for action in "$@"; do
        number=$((number + 1))
        for i in {1..300}; do grep -qa "P148 ASKING $number " "$log" && break; sleep 0.1; done
        sleep 2
        xcrun simctl io "$device" screenshot "$out/screenshots/p148-ios-$name-$number.png" >/dev/null 2>&1
        eval "$action"
    done
    for i in {1..200}; do grep -qaE 'P148 (PASS|FAIL)' "$log" && break; sleep 0.1; done
    xcrun simctl terminate "$device" "$bundle" 2>/dev/null
    grep -a '^P148 ' "$log"
}
expect() { # name, pattern
    if grep -qaE -- "$2" "$out/p148-ios-$1.log"; then print "ok: $1 has: $2"
    else print "::error::$1 lacks: $2"; failures=$((failures + 1)); fi
}

zsh "$testapp/test_ios.zsh" P148 -n --no-showtime
xcrun simctl privacy "$device" grant all "$bundle" 2>/dev/null || true
enrol 1
run_app match 'type=face,biometrics=biometricsMatched' match
expect match 'P148 PASS'
run_app nomatch 'biometrics=rejected' 'nomatch; sleep 3; xcrun simctl io "$device" screenshot "$out/screenshots/p148-ios-nomatch-after.png"; nomatch; sleep 3; nomatch'
expect nomatch 'P148 PASS'
run_app app-cancels 'biometrics=appCancels'
expect app-cancels 'P148 PASS'
run_app both 'both=matched' match
expect both 'P148 PASS'
# A face that does not match where a match is expected: the check can fail.
# 預期相符卻給不相符的臉：檢查會失敗。
run_app nomatch-expected-match 'biometrics=biometricsMatched' 'nomatch; sleep 3; nomatch; sleep 3; nomatch'
expect nomatch-expected-match 'P148 FAIL'
enrol 0
exit $(( failures > 0 ))
