#!/usr/bin/env zsh
# P151 in the background on the Android emulator, asked of Android itself: `dumpsys sensorservice` lists who
# has a sensor on. In front the app has one; after Home it has none and gets no reading; back in front it
# has it again, and the readings go on in the same sequence.
#   zsh testapp/test_support/p151_android.zsh      after P151 is packaged (the sweep does it)
#
# P151 在 Android 模擬器上進入背景時的行為，直接問 Android:`dumpsys sensorservice` 會列出誰開著感測器。在前景時 app 開著一個；按 Home 之後沒有，也不再收到讀數；回到前景
# 後又開著，讀數在同一個序列中繼續。
set -u
testapp="${0:A:h:h}"
output="$testapp/output"
android_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-${testapp:h:h}/.android-sdk}}"
adb=("$android_root/platform-tools/adb" -s "${ANDROID_SERIAL:-emulator-5554}")
package=dev.swiftcrossui.testapp.p151
failures=0
start() { "${adb[@]}" shell am start -W -n "$package/dev.swiftcrossui.testapp.MainActivity" "$@" >/dev/null; }
app_log() { "${adb[@]}" logcat -d 2>/dev/null | tr -d '\r' | grep -aoE 'P151 .*'; }
count() { app_log | grep -oE 'P151 hold [0-9]+ s: [0-9]+ readings' | tail -1 | grep -oE '[0-9]+ readings' | cut -d' ' -f1; }
# Connections that are open now, by uid: an NDK queue is listed as "unknown_package_pid_...". The history comes later in the dump.
# 目前開啟的連線，以 uid 辨認:NDK 的 queue 會列為「unknown_package_pid_...」。歷史在 dump 的後面。
connections() {
    "${adb[@]}" shell dumpsys sensorservice | tr -d '\r' > "$output/p151-sensorservice-$1.log"
    sed -n '/open event connections/,/Previous Registrations/p' "$output/p151-sensorservice-$1.log" |
        grep -c "| uid $uid |"
}
check() { # what, test
    if (( $2 )); then print "p151-android: ok: $1"
    else print "p151-android: ::error::$1 is not so ($2)"; failures=$((failures + 1)); fi
}

# The sweep's run first, for the record: it cleared the log when it began. / 先留下 sweep 那次執行的紀錄；它開始時清過 log。
app_log | tee "$output/p151-android-inject.log"
"${adb[@]}" install -r "$testapp/.androidApk/P151.apk" >/dev/null || { print "::error::P151 is not packaged"; exit 1; }
uid="$("${adb[@]}" shell pm list packages -U $package | tr -d "\r" | sed -n "s/.*uid://p" | head -1)"
print "p151-android: $package is uid ${uid:?}"
"${adb[@]}" shell am force-stop $package
"${adb[@]}" logcat -c
start --es scui_args "'--debug -p151 hold'"
sleep 8
front=$(connections front) first=$(count)
"${adb[@]}" shell input keyevent KEYCODE_HOME
sleep 3
behind=$(connections behind) held=$(count)
sleep 6
later=$(count)
start
sleep 6
again=$(connections again) last=$(count)
print "p151-android: connections $front in front, $behind behind, $again in front again; readings $first, $held, $later, $last"
check "a sensor is on in front" $(( front > 0 && ${first:-0} > 20 ))
check "none is on in the background" $(( front > 0 && behind == 0 ))
check "no reading arrives in the background" $(( ${later:-1} == ${held:-0} ))
check "the same sequence goes on afterwards" $(( again > 0 && ${last:-0} > ${later:-0} + 20 ))
app_log > "$output/p151-android-hold.log"
exit $(( failures > 0 ))
