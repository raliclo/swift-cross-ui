#!/usr/bin/env zsh
# The user of P152 on the Android emulator: beside the sweep, until it is killed, it answers Android's question
# about the camera, and in the camera app presses the shutter and Done, or Back when P152 says "mode cancel".
#   zsh testapp/test_support/p152_android.zsh          beside the sweep (ci_group.zsh starts it)
#
# `--check`, after the sweep, runs what the sweep's rows cannot say:
#   1. P153 with the front camera, which is shown the picture turned by 180 degrees: must FAIL, naming the corners
#   2. P153 goes to the background: Android says that no one has the camera; in front again, the picture goes on
#
# Android 模擬器上 P152 的使用者：與 sweep 同時執行直到被終止，回答 Android 關於相機的詢問，並在相機 app 中按下快門與「完成」;P152 說「mode cancel」時則按返回。`--check` 在 sweep 之後執行
# sweep 那幾列說不出來的部分:1. 以前相機執行 P153,它看到的是旋轉 180 度的圖：必須 FAIL 並說出角落。2. P153 進入背景:Android 說沒有人持有相機；回到前景後畫面繼續。
set -u
testapp="${0:A:h:h}"
output="$testapp/output"
mkdir -p "$output/screenshots"
android_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-${testapp:h:h}/.android-sdk}}"
adb=("$android_root/platform-tools/adb" -s "${ANDROID_SERIAL:-emulator-5554}")
say() { print -r -- "$(date +%T) p152-android: $*"; }
app_log() { "${adb[@]}" logcat -d 2>/dev/null | tr -d '\r' | grep -aoE 'P15[23] .*'; }
shot() { "${adb[@]}" exec-out screencap -p > "$output/screenshots/p152-android-$1.png"; }
tap_id() { # the end of a resource id; false when it is not on the screen / 不在畫面上時為 false
    local bounds
    "${adb[@]}" shell uiautomator dump /sdcard/p152.xml >/dev/null 2>&1
    bounds="$("${adb[@]}" exec-out cat /sdcard/p152.xml 2>/dev/null | grep -oE "resource-id=\"[^\"]*$1\"[^>]*bounds=\"[^\"]*\"" |
        grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]' | head -1)"
    [ -n "$bounds" ] || return 1
    local -a n=(${(s:,:)${${bounds//\[/}//\]/,}})
    "${adb[@]}" shell input tap $(( (n[1] + n[3]) / 2 )) $(( (n[2] + n[4]) / 2 ))
}

if [[ "${1:-}" != --check ]]; then
    count=0
    while true; do
        top="$("${adb[@]}" shell dumpsys activity activities 2>/dev/null | grep -m1 -oE 'topResumedActivity=.*')"
        case "$top" in
            *GrantPermissionsActivity*)
                say "Android asks"; shot asks
                tap_id permission_allow_foreground_only_button && say "allowed while using the app"
                ;;
            *camera*CaptureActivity*)
                if [[ "$(app_log | grep 'P152 mode' | tail -1)" == *cancel* ]]; then
                    say "Back"; "${adb[@]}" shell input keyevent KEYCODE_BACK
                else
                    count=$((count + 1)); shot camera-$count
                    if tap_id done_button; then say "Done"; sleep 6
                        "${adb[@]}" logcat -d 2>/dev/null | tr -d '\r' | grep -aE 'P152 |captureMedia|CAM_|FileProvider|AndroidRuntime' | tail -80 > "$output/p152-android-taken-$count.log"
                    elif tap_id shutter_button; then say "shutter"; sleep 2
                    fi
                fi
                ;;
        esac
        sleep 2
    done
fi

failures=0
fail() { say "::error::$*"; failures=$((failures + 1)); }
package=dev.swiftcrossui.testapp.p153
start() { "${adb[@]}" shell am start -W -n "$package/dev.swiftcrossui.testapp.MainActivity" "$@" >/dev/null; }
launch() { # arguments
    "${adb[@]}" shell am force-stop $package
    "${adb[@]}" logcat -c
    start --es scui_args "'--debug $1'"
}
clients() { "${adb[@]}" shell dumpsys media.camera | tr -d '\r' | sed -n '/^Active Camera Clients/,/^Allowed/p' | grep -c "$package"; }
lit() { app_log | grep -cE 'P153 hold [0-9]+ s: middle (white|black)'; }
"${adb[@]}" install -r "$testapp/.androidApk/P153.apk" >/dev/null || { fail "P153 is not packaged"; exit 1; }
"${adb[@]}" shell pm grant $package android.permission.CAMERA

say "1. the front camera, which sees the wrong picture"
launch '-p153 pattern -camera front'
for i in {1..60}; do app_log | grep -qE 'P153 (PASS|FAIL)' && break; sleep 1; done
app_log | tee "$output/p153-android-front.log"
grep -qE 'P153 FAIL \(fit: corners yellow blue green red' "$output/p153-android-front.log" ||
    fail "the wrong picture did not fail as it should"

say "2. the background"
launch '-p153 hold'
sleep 12
"${adb[@]}" shell dumpsys media.camera > "$output/p153-android-camera-front.txt"
front=$(clients) first=$(lit)
shot p153-hold
"${adb[@]}" shell input keyevent KEYCODE_HOME
sleep 4
"${adb[@]}" shell dumpsys media.camera > "$output/p153-android-camera-behind.txt"
behind=$(clients)
start
sleep 8
again=$(clients) last=$(lit)
app_log > "$output/p153-android-hold.log"
tail -5 "$output/p153-android-hold.log"
say "clients of the camera: $front in front, $behind behind, $again in front again; pictures seen: $first, then $last"
(( front > 0 )) || fail "Android does not list P153 as using the camera while it does"
(( front > 0 && behind == 0 )) || fail "the camera is still open in the background"
(( again > 0 )) || fail "the camera did not open again"
[[ "$(tail -1 "$output/p153-android-hold.log")" == *middle\ (white|black)* ]] || fail "no picture after coming back"
exit $(( failures > 0 ))
