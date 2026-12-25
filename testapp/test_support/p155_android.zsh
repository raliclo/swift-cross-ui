#!/usr/bin/env zsh
# P155 on Android, with what the system itself does. The sweep's row proves what the app is told.
#   1. the activity's link starts the app, by a VIEW intent: PASS
#   2. another device's Continue On starts it: the intent the system makes there, this activity with the activity's JSON as
#      an extra (HandoffActivityStarter, android17-release). With the app not running, and while it waits: PASS
#   3. the same with page 8: must FAIL
#   4. an assistant is chosen and asked for: Android calls onProvideAssistContent, and the assistant gets the page and the link
#   5. API 37: Home sends the app to the background, and Android asks it for the activity (onHandoffActivityDataRequested). The
#      extra it got then starts the app again: PASS. Below API 37 the app must have said that this Android lacks it.
# Continue On itself, from one device to another, needs two devices of one account; no CI machine has them.
#   zsh testapp/test_support/p155_android.zsh      after P155 is packaged (the sweep does it)
#
# Android 上的 P155,由系統自己動作。sweep 那一列證明 app 被告知了什麼。1. 活動的連結以 VIEW intent 啟動 app:PASS。2. 另一台裝置的 Continue On 啟動它：系統在那裡建立的 intent 是這個 activity 加上
# 活動 JSON 的 extra(HandoffActivityStarter,android17-release)。app 沒有執行時與等待中各一次:PASS。3. 改為第 8 頁：必須 FAIL。4. 選用助理並呼叫它:Android 呼叫 onProvideAssistContent,助理收到網頁與連結。
# 5. API 37:按 Home 讓 app 進入背景,Android 會向它索取活動(onHandoffActivityDataRequested);再以取得的 extra 啟動 app:PASS。低於 API 37 時,app 必須已說出這個 Android 沒有它。
# Continue On 本身(從一台裝置到另一台)需要同一帳號的兩台裝置，CI 機器沒有。
set -u
testapp="${0:A:h:h}"
output="$testapp/output"
mkdir -p "$output"
android_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-${testapp:h:h}/.android-sdk}}"
adb=("$android_root/platform-tools/adb" -s "${ANDROID_SERIAL:-emulator-5554}")
package=dev.swiftcrossui.testapp.p155 component="dev.swiftcrossui.testapp.p155/dev.swiftcrossui.testapp.MainActivity"
extra=dev.swiftcrossui.userActivity
failures=0
level="$("${adb[@]}" shell getprop ro.build.version.sdk | tr -d '\r')"
app_log() { "${adb[@]}" logcat -d 2>/dev/null | tr -d '\r' | grep -aoE '(P155|P155-assistant|SCUI-UserActivity)[ :].*'; }
expect() { # what, pattern, seconds
    for i in {1..$(( ${3:-20} * 2 ))}; do app_log | grep -qaE -- "$2" && { print "p155-android: ok: $1"; return 0; }; sleep 0.5; done
    print "p155-android: ::error::$1: no $2"; app_log | tail -20
    "${adb[@]}" logcat -d 2>/dev/null | grep -aE 'AndroidRuntime|ActivityTaskManager|VoiceInteraction' | tail -15
    failures=$((failures + 1)); return 1
}
fresh() { print "== $1"; "${adb[@]}" shell am force-stop $package; "${adb[@]}" logcat -c; }
start() { "${adb[@]}" shell am start -W -n $component --es scui_args "'--debug -p155 $1'" >/dev/null; expect "it is up" "P155 $2"; sleep 1; }
listen() { start listen LISTENING; }  # waits for an activity / 等待活動
hold() { start hold HOLDING; }  # keeps page 7 advertised / 持續公布第 7 頁

app_log | tee "$output/p155-android-sweep.log"
"${adb[@]}" install -r "$testapp/.androidApk/P155.apk" >/dev/null || { print "::error::P155 is not packaged"; exit 1; }
link="$(sed -n 's/^# launch-args: -p155 listen //p' "$testapp/actions/wsl/P155-launched-by-its-link.actions")"
decode() { python3 -I -c 'import base64,sys; p=sys.argv[1].split("?a=")[1]; print(base64.urlsafe_b64decode(p+"="*(-len(p)%4)).decode())' "$1"; }
json="$(decode "$link")"
pass='P155 PASS \(continued from outside'

print "p155-android: API $level"
fresh "0. what the app is told"
"${adb[@]}" shell am start -W -n $component >/dev/null
expect "the app's own checks" 'P155 PASS \(advertised' 60
app_log | tee "$output/p155-android-told.log"

fresh "1. the link, with the app not running"
"${adb[@]}" shell am start -W -a android.intent.action.VIEW -d "'$link'" $package >/dev/null
expect "the link starts the app with page 7" "$pass"

fresh "2. the intent Continue On starts the app with, not running"
"${adb[@]}" shell am start -W -n $component --es $extra "'$json'" >/dev/null
expect "the extra starts the app with page 7" "$pass"
fresh "2. the same, while the app waits"
listen
"${adb[@]}" shell am start -W -n $component --es $extra "'$json'" >/dev/null
expect "the running app goes on with page 7" "$pass"

fresh "3. page 8"
"${adb[@]}" shell am start -W -n $component --es $extra "'${json/\"int\":7/\"int\":8}'" >/dev/null
expect "page 8 is not page 7" 'P155 FAIL \(from outside: .*page is 8'

fresh "4. the assistant"
before="$("${adb[@]}" shell settings get secure voice_interaction_service | tr -d '\r')"
"${adb[@]}" shell cmd role add-role-holder android.app.role.ASSISTANT $package
"${adb[@]}" shell settings put secure assistant "$package/dev.swiftcrossui.testapp.TestAssistant"
"${adb[@]}" shell settings put secure voice_interaction_service "$package/dev.swiftcrossui.testapp.TestAssistant"
sleep 3
print "voice_interaction_service: $("${adb[@]}" shell settings get secure voice_interaction_service)"
hold
"${adb[@]}" shell input keyevent KEYCODE_ASSIST
sleep 2
app_log | grep -qa 'P155-assistant' || "${adb[@]}" shell cmd voiceinteraction show
expect "the assistant gets the page and the link" 'P155-assistant *: web https://example.com/p155/7 \| link scui-testapp://continue-user-activity/' 15
"${adb[@]}" shell cmd role remove-role-holder android.app.role.ASSISTANT $package
"${adb[@]}" shell settings put secure voice_interaction_service "${before/null/}"

fresh "5. Continue On"
hold
if (( level >= 37 )); then
    "${adb[@]}" shell input keyevent KEYCODE_HOME
    if expect "Android asks for the activity" 'SCUI-UserActivity *: handoff data: ComponentInfo\{dev\.swiftcrossui\.testapp\.p155/' 15; then
        json="$(app_log | grep -a 'handoff data' | tail -1 | sed -E 's/^[^{]*\{[^}]*\} //')"
        print "Android has: $json"
        fresh "5. what Android got, as the other device would start the app with it"
        "${adb[@]}" shell am start -W -n $component --es $extra "'$json'" >/dev/null
        expect "it starts the app with page 7" "$pass"
        app_log | grep -a 'P155 '
    fi
    if grep -qaE "offered on the user.s other devices -- Continue On: .* -> isHandoffEnabled\(\) is true" "$output/p155-android-told.log"; then
        print "p155-android: ok: Android took it for the user's other devices"
    else print "p155-android: ::error::Android did not take it"; failures=$((failures + 1)); fi
    "${adb[@]}" shell dumpsys activity activities | tr -d '\r' | grep -i handoff | head -5
else
    # Section 0 has the answer. / 答案在第 0 節。
    if grep -qaE "Continue On: Activity.setHandoffEnabled\(true\) -> not in API $level; added in 37" "$output/p155-android-told.log"; then
        print "p155-android: ok: the app was told that API $level has no Continue On"
    else print "p155-android: ::error::the app was not told why there is no Continue On"; failures=$((failures + 1)); fi
fi
app_log > "$output/p155-android-last.log"
exit $(( failures > 0 ))
