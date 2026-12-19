#!/usr/bin/env zsh
# p137_tap_android.zsh -- P137's real taps on Android: a notification the OS shows, tapped in the
# notification shade, reaching .onNotificationResponse (Notifications.responses) both while the app
# runs and after the app's process was killed before the notification fired.
#
#   zsh testapp/test_support/p137_tap_android.zsh            installs P137 (test_android.zsh) first
#   zsh testapp/test_support/p137_tap_android.zsh --help
#
# 1. warm: launch, wait for "P137 PASS", read the notification back from `dumpsys notification
#    --noredact`, open the shade, tap "P137 appointment" (found with uiautomator), expect
#    "P137 RESPONSE p137-reminder appointment=42 launched=false".
# 2. cold: launch with --p137-schedule-only (15 s), send the app to the background and kill its
#    process (`am kill`; `force-stop` would cancel the alarm), check no process is left, wait until
#    dumpsys shows the notification -- posted by SwiftNotificationReceiver with no Swift loaded --
#    tap it, expect "P137 RESPONSE p137-reminder appointment=42 launched=true afterTask=true".
#
# Exit 0 when both passed. Logs and dumps go to testapp/output/p137-android-*.
#
# P137 在 Android 上的真實點擊：OS 顯示的通知，在通知欄被點擊後送到 .onNotificationResponse(Notifications.responses),
# 分別在 app 執行中，以及 app 行程在通知觸發前就被殺掉之後。1 執行中：啟動、等「P137 PASS」、從 dumpsys 讀回通知、拉下
# 通知欄、點「P137 appointment」、預期 launched=false。2 冷啟動：以 --p137-schedule-only 啟動、送到背景並殺掉行程
# (`am kill`;`force-stop` 會取消 alarm)、確認行程已不在、等 dumpsys 出現由 SwiftNotificationReceiver 在沒有 Swift 的
# 情況下發出的通知、點擊、預期 launched=true afterTask=true。兩者都通過時以 0 結束。
set -u
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,19p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
testapp="${script_path:h:h}"
output="$testapp/output"
mkdir -p "$output"
android_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-${testapp:h:h}/.android-sdk}}"
adb=("$android_root/platform-tools/adb" -s "${ANDROID_SERIAL:-emulator-5554}")
pkg=dev.swiftcrossui.testapp.p137
activity="$pkg/dev.swiftcrossui.testapp.MainActivity"
failed=0

say() { print -r -- "p137-android: $*"; }
fail() { say "FAIL -- $*"; failed=1; }

zsh "$testapp/test_android.zsh" P137 --no-showtime > "$output/p137-android-install.log" 2>&1 \
    || { say "FAIL -- build or install failed (p137-android-install.log)"; exit 1; }
"${adb[@]}" shell pm grant $pkg android.permission.POST_NOTIFICATIONS

# The app's own lines (AndroidBackend sends stdout to logcat). / app 自己的行(stdout 導向 logcat)。
app_log() { "${adb[@]}" logcat -d 2>/dev/null | tr -d '\r'; }

# Waits up to $2 seconds for text $1 in the log. / 最多等 $2 秒，直到 log 出現 $1。
wait_for() {
    local text="$1" limit="$2" waited=0
    while (( waited < limit )); do
        grep -qF -- "$text" <<< "$(app_log)" && return 0
        sleep 1
        waited=$((waited + 1))
    done
    return 1
}

# Waits until dumpsys lists P137's notification; saves the dump. / 等到 dumpsys 列出 P137 的通知；存下 dump。
wait_for_posted() {
    local name="$1" waited=0
    while (( waited < 40 )); do
        "${adb[@]}" shell dumpsys notification --noredact | tr -d '\r' > "$output/p137-android-$name-dumpsys.txt"
        if grep -q "pkg=$pkg" "$output/p137-android-$name-dumpsys.txt" \
            && grep -q "P137 appointment" "$output/p137-android-$name-dumpsys.txt"; then
            grep -E "NotificationRecord.*pkg=$pkg|android.title=|android.text=" \
                "$output/p137-android-$name-dumpsys.txt" | grep -B1 -A2 "pkg=$pkg" | head -6 | sed 's/^/    dumpsys: /'
            return 0
        fi
        sleep 1
        waited=$((waited + 1))
    done
    return 1
}

# Opens the shade and taps the notification titled "P137 appointment". / 拉下通知欄並點擊標題為「P137 appointment」的通知。
tap_notification() {
    local name="$1" bounds="" tries=0
    "${adb[@]}" shell cmd statusbar expand-notifications
    while [ -z "$bounds" ] && (( tries < 10 )); do
        sleep 1
        "${adb[@]}" shell uiautomator dump /sdcard/p137-ui.xml >/dev/null 2>&1
        "${adb[@]}" exec-out cat /sdcard/p137-ui.xml > "$output/p137-android-$name-ui.xml"
        bounds="$(grep -oE 'text="P137 appointment"[^>]*bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' \
            "$output/p137-android-$name-ui.xml" | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]' | head -1)"
        tries=$((tries + 1))
    done
    [ -n "$bounds" ] || return 1
    local -a n=(${(s:,:)${${bounds//\[/}//\]/,}})
    local x=$(( (n[1] + n[3]) / 2 )) y=$(( (n[2] + n[4]) / 2 ))
    say "$name: tapping \"P137 appointment\" at $x,$y (bounds $bounds)"
    "${adb[@]}" shell input tap $x $y
}

# 1. Warm. / 執行中。
"${adb[@]}" shell am force-stop $pkg
"${adb[@]}" shell cmd notification cancel_all $pkg >/dev/null 2>&1
"${adb[@]}" logcat -c
"${adb[@]}" shell am start -W -n "$activity" --es scui_args "--debug" >/dev/null
if wait_for "P137 PASS" 40; then
    say "warm: $(grep -F 'P137 PASS' <<< "$(app_log)" | sed 's/.*P137 PASS/P137 PASS/' | head -1)"
else
    fail "warm: no P137 PASS; $(grep -F 'P137 FAIL' <<< "$(app_log)" | sed 's/.*P137 FAIL/P137 FAIL/' | head -1)"
fi
wait_for_posted warm || fail "warm: dumpsys notification never listed P137 appointment for $pkg"
if tap_notification warm && wait_for "P137 RESPONSE p137-reminder appointment=42 launched=false" 20; then
    say "warm: $(grep -F 'P137 RESPONSE' <<< "$(app_log)" | sed 's/.*P137 RESPONSE/P137 RESPONSE/' | head -1)"
else
    fail "warm: no P137 RESPONSE after the tap; got: $(grep -F 'P137 RESPONSE' <<< "$(app_log)" | sed 's/.*P137 RESPONSE/P137 RESPONSE/' | head -1)"
fi
app_log > "$output/p137-android-warm-logcat.txt"

# 2. Cold: the app is not running when the notification fires and when it is tapped.
# 冷啟動：通知觸發與被點擊時 app 都沒有執行。
"${adb[@]}" shell cmd statusbar collapse
"${adb[@]}" shell am force-stop $pkg
"${adb[@]}" shell cmd notification cancel_all $pkg >/dev/null 2>&1
"${adb[@]}" logcat -c
"${adb[@]}" shell am start -W -n "$activity" --es scui_args "'--debug --p137-schedule-only'" >/dev/null
if ! wait_for "P137 SCHEDULED ONLY" 20; then
    fail "cold: the app did not schedule ($(grep -F 'P137 FAIL' <<< "$(app_log)" | head -1))"
fi
# Background, then kill: `am kill` ends only a background process, and unlike force-stop it keeps
# the app's alarms. / 先送到背景再殺:`am kill` 只結束背景行程，且不像 force-stop 會清掉 app 的 alarm。
"${adb[@]}" shell am start -W -a android.settings.SETTINGS >/dev/null 2>&1
sleep 2
"${adb[@]}" shell am kill $pkg
sleep 2
pid="$("${adb[@]}" shell pidof $pkg | tr -d '\r')"
if [ -n "$pid" ]; then
    fail "cold: the app's process $pid is still alive; the cold path would not be tested"
else
    say "cold: no process for $pkg before the notification fires"
fi
"${adb[@]}" logcat -c
if wait_for_posted cold; then
    pid="$("${adb[@]}" shell pidof $pkg | tr -d '\r')"
    say "cold: posted with the app's UI not running (process now: ${pid:-none}; a receiver-only process is expected)"
else
    fail "cold: dumpsys notification never listed P137 appointment for $pkg"
fi
if tap_notification cold \
    && wait_for "P137 RESPONSE p137-reminder appointment=42 launched=true afterTask=true" 40; then
    say "cold: $(grep -F 'P137 RESPONSE' <<< "$(app_log)" | sed 's/.*P137 RESPONSE/P137 RESPONSE/' | head -1)"
else
    fail "cold: no P137 RESPONSE ... launched=true afterTask=true after the tap; got: $(grep -F 'P137 RESPONSE' <<< "$(app_log)" | sed 's/.*P137 RESPONSE/P137 RESPONSE/' | head -1)"
fi
app_log > "$output/p137-android-cold-logcat.txt"
"${adb[@]}" shell am force-stop $pkg

(( failed )) && { say "FAIL"; exit 1; }
say "PASS -- warm and cold taps reached Notifications.responses"
exit 0
