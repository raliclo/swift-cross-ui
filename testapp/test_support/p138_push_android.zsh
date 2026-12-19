#!/usr/bin/env zsh
# p138_push_android.zsh -- P138's push delivery on Android: UnifiedPush, with the ntfy app as
# the distributor on the device and ntfy.sh as its push server.
#
#   zsh testapp/test_support/p138_push_android.zsh     after P138 is packaged (testapp/.androidApk/P138.apk),
#                                                      with one emulator or device on adb
#   zsh testapp/test_support/p138_push_android.zsh --help
#
# Steps: install P138 and launch it with no distributor on the device, and require
# ".serviceUnavailable" (the registration error when there is none); install ntfy
# (F-Droid build, no Play Services) and start it once (a fresh install is in the stopped
# state and receives no broadcast); launch P138 again, which REGISTERs with ntfy and logs
# the endpoint ntfy answers with (NEW_ENDPOINT); wait WITHOUT sending and require
# "received 0" -- the check seen to fail when no push comes -- then POST a push to that
# endpoint and require "received 1: P138 title|P138 body|p138=ci" in P138's log. The path
# is the real one end to end: ntfy.sh -> the ntfy app -> MESSAGE broadcast ->
# UnifiedPushReceiver -> Swift. FCM is not exercised (no Firebase config in this tree).
# Exit 0 on a pass.
#
# P138 在 Android 上的推播送達:UnifiedPush,裝置上以 ntfy app 為 distributor,ntfy.sh 為其推播伺服器。
# 步驟：裝置上沒有 distributor 時安裝並啟動 P138,要求「.serviceUnavailable」;安裝 ntfy(F-Droid 版，不需 Play Services)並啟動一次
# (剛安裝的 app 處於 stopped 狀態，收不到廣播);再啟動 P138,它向 ntfy REGISTER 並記下 ntfy 回應的端點(NEW_ENDPOINT);先「不送」
# 等待並要求「received 0」(沒有推播時檢查會失敗),再 POST 一則推播到該端點，要求 P138 的 log 有「received 1: P138 title|P138 body|p138=ci」。
# 路徑從頭到尾是真的:ntfy.sh -> ntfy app -> MESSAGE 廣播 -> UnifiedPushReceiver -> Swift。FCM 沒有被執行(本樹沒有 Firebase 設定)。
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,19p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
testapp="${script_path:h:h}"
out="$testapp/output"
apk="$testapp/.androidApk/P138.apk"
package=dev.swiftcrossui.testapp.p138
activity="$package/dev.swiftcrossui.testapp.MainActivity"
ntfy_version=1.25.2
ntfy_url="https://github.com/binwiederhier/ntfy-android/releases/download/v$ntfy_version/ntfy-$ntfy_version-fdroid-release.apk"
ntfy_package=io.heckel.ntfy
mkdir -p "$out"
applog="$out/p138-android-logcat.txt"
[[ -f "$apk" ]] || { print -r -- "android: FAIL -- $apk is not built"; exit 1; }

fail() {
    print -r -- "android: FAIL -- $1"
    print -r -- "---- P138 and UnifiedPush lines in logcat"
    adb logcat -d 2>/dev/null | grep -a 'P138\|UnifiedPush\|ntfy\|AndroidRuntime' | tail -60 || true
    adb exec-out screencap -p >"$out/p138-android-fail-$(date +%Y%m%d-%H%M%S).png" 2>/dev/null || true
    exit 1
}
# The P138 lines since the last launch (stdout goes to logcat). / 上次啟動以來的 P138 行(stdout 進 logcat)。
app_lines() { adb logcat -d 2>/dev/null | grep -a '\[P138\]' >"$applog" || true; }
wait_for() { # pattern seconds
    local i
    for i in {1..$2}; do
        app_lines
        grep -aEq -- "$1" "$applog" && return 0
        sleep 1
    done
    return 1
}
launch() {
    adb shell am force-stop "$package" >/dev/null 2>&1 || true
    adb logcat -c
    adb shell am start -W -n "$activity" >/dev/null
}

adb uninstall "$ntfy_package" >/dev/null 2>&1 || true
adb install -r -g "$apk" >/dev/null
adb shell pm grant "$package" android.permission.POST_NOTIFICATIONS 2>/dev/null || true

# 1. No distributor: the service's own answer. / 沒有 distributor:服務自己的回答。
launch
wait_for 'P138 (PASS|FAIL)' 60 || fail "registration never answered (no distributor)"
grep -a 'register failed\|P138 PASS\|P138 FAIL' "$applog" | sed 's/^.*\[P138\]/android: no distributor:/'
grep -aq 'serviceUnavailable' "$applog" || fail "with no distributor installed, registration did not answer .serviceUnavailable"

# 2. ntfy as the distributor. / ntfy 作為 distributor。
ntfy_apk="$out/ntfy-$ntfy_version-fdroid.apk"
[[ -s "$ntfy_apk" ]] || curl -fsSL --retry 5 --retry-all-errors -o "$ntfy_apk" "$ntfy_url"
print -r -- "android: ntfy apk sha256 $(sha256sum "$ntfy_apk" 2>/dev/null | cut -c1-64 || shasum -a 256 "$ntfy_apk" | cut -c1-64)"
adb install -r -g "$ntfy_apk" >/dev/null
adb shell monkey -p "$ntfy_package" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 8
adb shell input keyevent KEYCODE_HOME

launch
wait_for 'P138 (PASS|FAIL)' 90 || fail "registration never answered (ntfy installed)"
grep -a 'register failed\|token \|P138 PASS\|P138 FAIL' "$applog" | sed 's/^.*\[P138\]/android: ntfy:/'
endpoint="$(grep -ao 'token unifiedPush [^ ]*' "$applog" | head -1 | awk '{print $3}')"
[[ "$endpoint" == http* ]] || fail "ntfy did not answer REGISTER with an endpoint"
grep -aq "provider=$ntfy_package" "$applog" || fail "the endpoint did not come from $ntfy_package"

# Negative control. / 負向對照。
sleep 5
app_lines
if grep -aq 'received 1:' "$applog"; then fail "a push arrived before one was sent"; fi
print -r -- "android: negative control -- nothing sent, received 0 (the check fails without a push)"

# ntfy answers 507 (error 50701) to a UnifiedPush topic until the distributor's subscription is
# live, so retry for up to 90 s. / ntfy 在 distributor 的訂閱生效前對 UnifiedPush topic 回 507(50701),最多重試 90 秒。
for attempt in {1..18}; do
    code=$(curl -sS -o "$out/p138-android-post.txt" -w '%{http_code}' -X POST \
        --data-binary '{"title":"P138 title","body":"P138 body","p138":"ci"}' "$endpoint" || echo 000)
    print -r -- "android: POST attempt $attempt -> HTTP $code $(head -c 200 "$out/p138-android-post.txt" 2>/dev/null)"
    [[ "$code" == 2* ]] && break
    sleep 5
done
[[ "$code" == 2* ]] || fail "the push server did not accept the push (HTTP $code)"
wait_for 'received 1:' 45 || fail "the push POSTed to $endpoint did not reach .onRemoteNotification"
got="$(grep -ao 'received 1: [^(]*' "$applog" | head -1 | sed 's/ *$//')"
if [[ "$got" == "received 1: P138 title|P138 body|p138=ci" ]]; then
    print -r -- "android: PASS -- $got (ntfy.sh -> $ntfy_package -> UnifiedPushReceiver -> Swift)"
    adb uninstall "$ntfy_package" >/dev/null 2>&1 || true
    exit 0
fi
fail "got \"$got\""
