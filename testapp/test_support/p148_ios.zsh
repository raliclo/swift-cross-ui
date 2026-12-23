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
# The first dialog after a boot is slow to come, and a face shown before it is lost or ends the evaluation
# with LAErrorInternal, -1000 (CI runs 51151639270, 51224488043). So the dialog is opened and closed once
# first, and the face waits for it.
# 開機後的第一個對話框出現得慢，在它之前給的臉會遺失，或讓驗證以 LAErrorInternal(-1000)結束(CI run 51151639270、51224488043)。所以先開關一次
# 對話框，並讓臉等它出現。
until_answered() { local i; sleep 3; for i in {1..5}; do $1; sleep 4; grep -qa "P148 ANSWER" "$log" && break; done; }
run_app app-cancels "biometrics=appCancels,biometrics=appCancels"
expect app-cancels "P148 PASS"
run_app match "type=face,biometrics=biometricsMatched" "until_answered match"
expect match "P148 PASS"
run_app both "both=matched" "until_answered match"
expect both "P148 PASS"

# The wrong face, again and again. The simulator then offers "Try Face ID Again" for ever, without the lockout
# of a device, so the XCUITest runner presses that once and Cancel the next time: never a match.
# 一次又一次不相符的臉。模擬器會一直提供「Try Face ID Again」,沒有實機的鎖定，所以由 XCUITest runner 先按一次它，下一次按 Cancel:
# 絕不會是相符。
print "== nomatch"
( while sleep 3; do nomatch; done ) >/dev/null 2>&1 &
wrong=$!
TEST_APP_ARGS="--debug -p148 biometrics=cancelled" zsh "$testapp/test.zsh" P148 --ios -n --showtime 2 \
    --actionfile "$testapp/test_support/p148_ios_retry.actions" > "$out/p148-ios-nomatch-run.log" 2>&1
print "test.zsh: exit $?"
kill $wrong
cp "$out/p148-ios-stdout.log" "$out/p148-ios-nomatch.log"
grep -a "P148 " "$out/p148-ios-nomatch.log"
expect nomatch "P148 PASS"
enrol 0
exit $(( failures > 0 ))
