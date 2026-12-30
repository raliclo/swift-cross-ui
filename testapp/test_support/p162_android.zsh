#!/usr/bin/env zsh
# P162 on the Android emulator through the system's own dialogs, driven from outside the app with uiautomator:
# the documents are in Downloads, which belongs to another app, and adb reads their bytes there. The sweep's action
# file keeps to the app's own folder. For a throwaway emulator: Downloads is emptied.
#   zsh testapp/test_support/p162_android.zsh     after P162 is packaged (the sweep does it)
#
# 在 Android 模擬器上經由系統自己的對話框執行 P162,從 app 之外以 uiautomator 驅動：文件位於屬於另一個 app 的 Downloads,由 adb 在那裡讀取位元組。
# sweep 的動作檔則只用 app 自己的資料夾。供用完即丟的模擬器使用:Downloads 會被清空。
set -u
testapp="${0:A:h:h}"
output="$testapp/output"
mkdir -p "$output/screenshots"
android_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-${testapp:h:h}/.android-sdk}}"
adb=("$android_root/platform-tools/adb" -s "${ANDROID_SERIAL:-emulator-5554}")
[[ "${ANDROID_SERIAL:-emulator-5554}" == emulator-* ]] || { print -u2 "an emulator only"; exit 2; }
app=dev.swiftcrossui.testapp.p162
failures=0

say() { print -r -- "p162-android: $*"; }
fail() { say "::error::$*"; failures=$((failures + 1)); }
app_log() { "${adb[@]}" logcat -d 2>/dev/null | tr -d '\r' | grep -aoE "P162 .*"; }
wait_for() { # pattern, seconds
    local i
    for (( i = 0; i < $2; i++ )); do app_log | grep -qE -- "$1" && return 0; sleep 1; done
    fail "never logged: $1"; return 1
}
screen() {
    "${adb[@]}" shell uiautomator dump /sdcard/p162.xml >/dev/null 2>&1
    "${adb[@]}" exec-out cat /sdcard/p162.xml 2>/dev/null
}
shot() { "${adb[@]}" exec-out screencap -p > "$output/screenshots/p162-android-$1.png"; }
# Taps the node whose text matches, waiting for it. / 等待並點按文字相符的節點。
tap() { # extended regular expression of a whole text
    local i bounds ui
    for i in {1..12}; do
        ui="$(screen)"
        bounds="$(print -r -- "$ui" | grep -oiE "text=\"($1)\"[^>]*bounds=\"[^\"]*\"" \
            | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]' | sed -n 1p)"
        if [ -n "$bounds" ]; then
            local -a n=(${(s:,:)${${bounds//\[/}//\]/,}})
            "${adb[@]}" shell input tap $(( (n[1] + n[3]) / 2 )) $(( (n[2] + n[4]) / 2 ))
            sleep 1.5
            return 0
        fi
        sleep 1
    done
    fail "nothing on screen reads: $1"
    print -r -- "$ui" | grep -oE '(text|content-desc)="[^"]+"' | sort -u | head -40
    return 1
}
holds() { # file in Downloads, what it must hold, step
    local i held
    for i in {1..15}; do
        held="$("${adb[@]}" exec-out cat "/sdcard/Download/$1" 2>/dev/null; print -n x)"
        [[ "$held" == "$2x" ]] && { say "ok: $3: $1 holds ${#2} bytes"; return 0; }
        sleep 1
    done
    fail "$3: $1 holds '${held%x}', not '$2'"
}

"${adb[@]}" install -r "$testapp/.androidApk/P162.apk" >/dev/null || { say "::error::P162 is not packaged"; exit 1; }
"${adb[@]}" shell 'rm -rf /sdcard/Download/*'
print -r -- other > "$output/p162-other.txt"
"${adb[@]}" push "$output/p162-other.txt" /sdcard/Download/other.txt >/dev/null
"${adb[@]}" shell content call --uri content://media --method scan_volume --arg external_primary >/dev/null
"${adb[@]}" shell am force-stop $app
"${adb[@]}" logcat -c
"${adb[@]}" shell am start -W -n "$app/dev.swiftcrossui.testapp.MainActivity" --es scui_args "'--debug'" >/dev/null
wait_for 'P162 ready' 40

one=$'first line\n' two=$'first line\nsecond line\n' three=$'first line\nsecond line\nthird line, lost half way\n'
tap 'Write first'; shot 1-save-dialog; tap SAVE
wait_for 'P162 step: saved$' 20; holds Untitled.txt "$one" "the first save"
tap 'Write again'; wait_for 'P162 step: saved again' 20; holds Untitled.txt "$two" "the second save"
tap 'Write half'; shot 2-failed-save; tap OK
wait_for 'P162 step: a failed save' 20; holds Untitled.txt "$two" "the failed save"
# The third line is still unsaved. Leaving the screen saves it, as Android may end the app there.
# 第三行仍未儲存。離開畫面會儲存它，因為 Android 可能在那時結束 app。
"${adb[@]}" shell input keyevent KEYCODE_HOME; holds Untitled.txt "$three" "leaving the screen"
"${adb[@]}" shell am start -W -n "$app/dev.swiftcrossui.testapp.MainActivity" >/dev/null; sleep 2
tap Export; tap SAVE
wait_for 'P162 step: exported' 20; holds Copy.txt "$three" "the export"
tap Import; shot 3-open-dialog; tap 'other\.txt'
wait_for 'P162 IMPORTED other.txt other' 20; wait_for 'P162 other.txt is open' 20; sleep 2
"${adb[@]}" shell input keyevent KEYCODE_BACK; sleep 2; shot 4-question
tap Cancel; tap 'Still here'; holds other.txt $'other\n' "Cancel"
"${adb[@]}" shell input keyevent KEYCODE_BACK; sleep 2; tap Save
wait_for 'P162 (PASS|FAIL)' 20; holds other.txt $'other\nedited\n' "Save while closing"
sleep 1; shot 5-end
app_log > "$output/p162-dialogs-android.log"; cat "$output/p162-dialogs-android.log"
"${adb[@]}" logcat -d > "$output/p162-dialogs-android-system.log"
grep -q 'P162 PASS (.*exported.*saved on close)' "$output/p162-dialogs-android.log" || fail "no P162 PASS"
"${adb[@]}" shell am force-stop $app
exit $(( failures > 0 ))
