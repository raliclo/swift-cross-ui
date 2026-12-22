#!/usr/bin/env zsh
# P147's permission dialog and P148 on the Android emulator, driven from outside the app: the system's
# dialogs are found with uiautomator, fingers are `adb emu finger touch`.
#
#   zsh testapp/test_support/p148_android.zsh      after P147 and P148 are packaged (the sweep does it)
#
# 1. P147: Android's own dialog, refused, then allowed. While P147's streams run, and after they were
#    cancelled, `dumpsys location` says who has asked for the location.
# 2. P148: a PIN and a finger are set up through Settings; then a finger that is known, one that is
#    not until Android locks the reader, the PIN, a wrong PIN and Back, and the app closing the dialog.
# For a throwaway emulator: it ends with the PIN removed.
#
# P147 的權限對話框與 Android 模擬器上的 P148,從 app 之外驅動：系統對話框以 uiautomator 尋找，指紋用 `adb emu finger touch`。
# 1. P147:Android 自己的對話框，先拒絕、再允許。P147 的串流執行期間與取消之後，由 `dumpsys location` 說明誰要求了位置。2. P148:經由設定
# 建立 PIN 與指紋；然後是認得的指紋、不認得的指紋直到 Android 鎖住辨識器、PIN、錯的 PIN 後返回，以及由 app 關閉對話框。供用完即丟的
# 模擬器使用：結束時會移除 PIN。
set -u
testapp="${0:A:h:h}"
output="$testapp/output"
mkdir -p "$output/screenshots"
android_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-${testapp:h:h}/.android-sdk}}"
adb=("$android_root/platform-tools/adb" -s "${ANDROID_SERIAL:-emulator-5554}")
pin=1379
failures=0

say() { print -r -- "p148-android: $*"; }
fail() { say "::error::$*"; failures=$((failures + 1)); }
app_log() { "${adb[@]}" logcat -d 2>/dev/null | tr -d '\r' | grep -aoE "P14[78] .*"; }
wait_for() { # pattern, seconds
    local i
    for (( i = 0; i < $2; i++ )); do
        app_log | grep -qE -- "$1" && return 0
        sleep 1
    done
    return 1
}
screen() { # the texts and bounds on screen / 畫面上的文字與範圍
    "${adb[@]}" shell uiautomator dump /sdcard/p148.xml >/dev/null 2>&1
    "${adb[@]}" exec-out cat /sdcard/p148.xml 2>/dev/null
}
tap_text() { # extended regular expression of a whole text; false when it is not there
    local bounds
    bounds="$(print -r -- "${ui:-$(screen)}" | grep -oiE "text=\"($1)\"[^>]*bounds=\"[^\"]*\"" | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]' | head -1)"
    [ -n "$bounds" ] || return 1
    local -a n=(${(s:,:)${${bounds//\[/}//\]/,}})
    "${adb[@]}" shell input tap $(( (n[1] + n[3]) / 2 )) $(( (n[2] + n[4]) / 2 ))
}
shot() { "${adb[@]}" exec-out screencap -p > "$output/screenshots/p148-android-$1.png"; }
launch() { # app, arguments
    "${adb[@]}" shell am force-stop dev.swiftcrossui.testapp.$1
    "${adb[@]}" logcat -c
    "${adb[@]}" shell am start -W -n "dev.swiftcrossui.testapp.$1/dev.swiftcrossui.testapp.MainActivity" \
        --es scui_args "'--debug $2'" >/dev/null
}
verdict() { # name, pattern
    app_log > "$output/p148-android-$1.log"
    if grep -qE -- "$2" "$output/p148-android-$1.log"; then say "ok: $1 has: $2"
    else fail "$1 lacks: $2"; fi
    grep -vE 'P147 (every|far) [0-9]+:' "$output/p148-android-$1.log"
}

# --------------------------------------------------------------------- P147's dialog
"${adb[@]}" install -r "$testapp/.androidApk/P147.apk" >/dev/null || { fail "P147 is not packaged"; exit 1; }
p147=dev.swiftcrossui.testapp.p147
"${adb[@]}" shell pm clear $p147 >/dev/null
for permission in ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION; do
    "${adb[@]}" shell pm revoke $p147 android.permission.$permission 2>/dev/null
done
launch p147 '-p147 refused'
for i in {1..15}; do ui="$(screen)"; tap_text "Don.?t allow" && break; sleep 1; done
[ $i -lt 15 ] || { fail "no \"Don't allow\" in Android's dialog"; print -r -- "$ui" | grep -oE 'text="[^"]+"' | head -20; }
unset ui
wait_for 'P147 (PASS|FAIL)' 30
verdict refused 'P147 PASS \(refused\)'

"${adb[@]}" shell pm clear $p147 >/dev/null
zsh "$testapp/test_support/p147_route.zsh" android > "$output/p147-route-android.log" 2>&1 < /dev/null &
mover=$!
launch p147 '-p147 route'
for i in {1..15}; do ui="$(screen)"; tap_text "While using the app" && break; sleep 1; done
[ $i -lt 15 ] || { fail "no \"While using the app\" in Android's dialog"; print -r -- "$ui" | grep -oE 'text="[^"]+"' | head -20; }
unset ui
wait_for 'P147 every 2:' 40
"${adb[@]}" shell dumpsys location > "$output/p147-dumpsys-running.log"
wait_for 'P147 all stopped' 60
"${adb[@]}" shell dumpsys location > "$output/p147-dumpsys-stopped.log"
wait_for 'P147 (PASS|FAIL)' 30
kill $mover
verdict route 'P147 PASS \(route\)'
# Registrations are listed under "listeners:" of each provider, by package. History comes later.
# 註冊列在每個 provider 的「listeners:」之下，以 package 表示。歷史紀錄在更後面。
registered() { sed "/Historical\|Event Log/,\$d" "$output/p147-dumpsys-$1.log" | grep -aF "$p147" | grep -c "Request" ; }
say "dumpsys location: $(registered running) registrations while running, $(registered stopped) after"
sed '/Historical\|Event Log/,$d' "$output/p147-dumpsys-running.log" | grep "$p147" | head -4
[ "$(registered running)" -gt 0 ] || fail "dumpsys never listed P147 while it ran"
[ "$(registered stopped)" -eq 0 ] || fail "dumpsys still lists P147 after both streams were cancelled"

# ------------------------------------------------------------------------ PIN and finger
# The emulator turned its screen off while the reader was being touched, and that cancels the prompt
# (error 5), before the fifth miss (CI run 51151639270).
# 觸碰辨識器期間模擬器關掉了螢幕，這會取消提示(錯誤 5),早於第五次失敗(CI run 51151639270)。
"${adb[@]}" shell svc power stayon true
"${adb[@]}" shell settings put system screen_off_timeout 1800000
"${adb[@]}" shell locksettings set-pin $pin
enrolled() { "${adb[@]}" shell dumpsys fingerprint | tr -d '\r' | grep -qE '"count":[1-9]'; }
"${adb[@]}" shell am start -W -a android.settings.FINGERPRINT_ENROLL >/dev/null
for i in {1..60}; do
    enrolled && break
    ui="$(screen)"
    [ $(( i % 10 )) = 1 ] && shot "enrol-$i"
    if print -r -- "$ui" | grep -qiE 'text="[^"]*(re-?enter|enter|confirm)[^"]*PIN'; then
        "${adb[@]}" shell input text $pin; "${adb[@]}" shell input keyevent 66; sleep 2
    elif tap_text "More|I agree|Agree|Next|Start|Continue|Got it|OK"; then sleep 1
    else "${adb[@]}" emu finger touch 1 >/dev/null; sleep 0.5; "${adb[@]}" emu finger remove >/dev/null 2>&1
    fi
    unset ui
    sleep 0.5
done
if enrolled; then say "a finger is enrolled after $i steps"; else
    fail "no finger could be enrolled"; shot enrol-failed; screen | grep -oE 'text="[^"]+"' | head -20
fi
"${adb[@]}" shell input keyevent KEYCODE_HOME

# ------------------------------------------------------------------------------- P148
"${adb[@]}" install -r "$testapp/.androidApk/P148.apk" >/dev/null || { fail "P148 is not packaged"; exit 1; }
asked() { wait_for "P148 ASKING $1 " 30; sleep 3; }
finger() { "${adb[@]}" emu finger touch $1 >/dev/null; sleep 1; "${adb[@]}" emu finger remove >/dev/null 2>&1; }
type_pin() { "${adb[@]}" shell input text $1; "${adb[@]}" shell input keyevent 66; }

launch p148 '-p148 type=fingerprint,biometrics=biometricsMatched'
asked 1; shot asking; finger 1; wait_for 'P148 (PASS|FAIL)' 30
verdict match 'P148 PASS'

launch p148 '-p148 both=passcodeMatched'
asked 1; ui="$(screen)"; tap_text "Use (PIN|screen lock|pattern or PIN)"; unset ui; sleep 2; shot pin
type_pin $pin; wait_for 'P148 (PASS|FAIL)' 30
verdict pin 'P148 PASS'

launch p148 '-p148 both=cancelled'
asked 1; ui="$(screen)"; tap_text "Use (PIN|screen lock|pattern or PIN)"; unset ui; sleep 2
type_pin 0000; sleep 3; shot wrong-pin
"${adb[@]}" shell input keyevent KEYCODE_BACK; sleep 1; "${adb[@]}" shell input keyevent KEYCODE_BACK
wait_for 'P148 (PASS|FAIL)' 30
verdict wrong-pin 'P148 PASS'

launch p148 '-p148 biometrics=appCancels'
wait_for 'P148 (PASS|FAIL)' 30
verdict app-cancels 'P148 PASS'

# Last: Android keeps the reader locked for 30 seconds. / 最後才做:Android 會把辨識器鎖住 30 秒。
launch p148 '-p148 biometrics=lockedOut'
asked 1
for i in {1..6}; do finger 9; sleep 1; done
shot wrong-finger; wait_for 'P148 (PASS|FAIL)' 30
verdict wrong-finger 'P148 PASS'
verdict wrong-finger 'onAuthenticationError 7 .*5 misses|onAuthenticationError 7 '

"${adb[@]}" shell locksettings clear --old $pin
exit $(( failures > 0 ))
