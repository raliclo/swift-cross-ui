#!/usr/bin/env zsh
# P149 and P150 on the Android emulator with a choice made in the system's pickers, driven from outside the
# app with uiautomator. The sweep only opens and closes them. Everything chosen is made here: three images,
# and invented contacts. For a throwaway emulator: its photos and contacts are replaced.
#   zsh testapp/test_support/p149_p150_android.zsh [P149] [P150]     after they are packaged (the sweep does it)
#
# 在 Android 模擬器上、於系統的選擇器中真的做出選擇的 P149 與 P150,從 app 之外以 uiautomator 驅動。sweep 只開啟並關閉它們。被選擇的一切都在
# 這裡產生：三張圖片與虛構的聯絡人。供用完即丟的模擬器使用：它的照片與聯絡人會被取代。
set -u
testapp="${0:A:h:h}"
output="$testapp/output"
mkdir -p "$output/screenshots"
android_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-${testapp:h:h}/.android-sdk}}"
adb=("$android_root/platform-tools/adb" -s "${ANDROID_SERIAL:-emulator-5554}")
[[ "${ANDROID_SERIAL:-emulator-5554}" == emulator-* ]] || { print -u2 "an emulator only"; exit 2; }
apps=("${@:-P149}"); (( $# )) || apps=(P149 P150)
failures=0
level="$("${adb[@]}" shell getprop ro.build.version.sdk | tr -d '\r')"

say() { print -r -- "p149-p150-android: $*"; }
app_log() { "${adb[@]}" logcat -d 2>/dev/null | tr -d '\r' | grep -aoE "P1(49|50) .*"; }
wait_for() { # pattern, seconds
    local i
    for (( i = 0; i < $2; i++ )); do app_log | grep -qE -- "$1" && return 0; sleep 1; done
    return 1
}
screen() {
    "${adb[@]}" shell uiautomator dump /sdcard/p149.xml >/dev/null 2>&1
    "${adb[@]}" exec-out cat /sdcard/p149.xml 2>/dev/null
}
words() { screen | grep -oE '(text|content-desc)="[^"]+"' | sort -u | head -40; } # what is on screen / 畫面上的文字
shot() { "${adb[@]}" exec-out screencap -p > "$output/screenshots/p149-p150-android-$1.png"; }
# Taps the node whose text or description matches, waiting for it. / 等待並點按文字或描述相符的節點。
tap() { # extended regular expression of a whole text, which match (1)
    # `.*` must stay inside one attribute: the dump is a single line. / `.*` 必須留在同一個屬性內:dump 只有一行。
    local i bounds ui pattern="${1//.\*/[^\"]*}"
    for i in {1..12}; do
        ui="$(screen)"
        bounds="$(print -r -- "$ui" | grep -oiE "(text|content-desc)=\"($pattern)\"[^>]*bounds=\"[^\"]*\"" \
            | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]' | awk '!seen[$0]++' | sed -n "${2:-1}p")"
        if [ -n "$bounds" ]; then
            local -a n=(${(s:,:)${${bounds//\[/}//\]/,}})
            "${adb[@]}" shell input tap $(( (n[1] + n[3]) / 2 )) $(( (n[2] + n[4]) / 2 ))
            sleep 1.5
            return 0
        fi
        sleep 1
    done
    say "::error::nothing on screen matches: $1"; failures=$((failures + 1))
    print -r -- "$ui" | grep -oE '(text|content-desc)="[^"]+"' | sort -u | head -40
    return 1
}
# Taps the photo in that column (1 to 3) of the picker's first row, by the middle of its node: on API 37 a
# photo and its parts share a description, so counting them misleads.
# 點按選擇器第一列中該欄(1 到 3)的照片，依節點的中心判斷：在 API 37 上，照片與它的各部分有相同的描述，用數的會出錯。
photo() {
    local i spot nodes width="$("${adb[@]}" shell wm size | tr -d '\r' | grep -oE '[0-9]+x' | tail -1)"
    for i in {1..12}; do
        nodes="$(screen | grep -oE 'content-desc="(Selected )?(Photo|Media) taken[^>]*bounds="[^"]*"' | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]')"
        spot="$(print -r -- "$nodes" | awk -F'[][,]+' -v column=$1 -v width=${width%x} '
            $4 - $2 > 0 && $4 - $2 < width / 2 && int(($2 + $4) / 2 / (width / 3)) + 1 == column {
                if (top == "" || $3 < top) { top = $3; x = int(($2 + $4) / 2); y = int(($3 + $5) / 2) }
            } END { if (top != "") print x, y }')"
        if [ -n "$spot" ]; then
            say "photo in column $1 at $spot, of ${nodes//$'\n'/ }"
            "${adb[@]}" shell input tap ${=spot}; sleep 1.5; return 0
        fi
        sleep 1
    done
    say "::error::no photo in column $1; photos at: ${nodes//$'\n'/ }"; failures=$((failures + 1))
    return 1
}
# One photo is taken at the tap before API 37, whose picker wants Done for one as well.
# API 37 之前點一下就選定一張照片;API 37 的選擇器選一張也要按 Done。
only_photo() { photo $1; (( level < 37 )) || tap 'Add.*|Done.*'; }
back() { "${adb[@]}" shell input keyevent KEYCODE_BACK; sleep 1; }
# PICKER_ONLY=choose or =wrong runs that part alone, for an emulator that does not last through both.
# PICKER_ONLY=choose 或 =wrong 只執行該部分，供撐不過兩者的模擬器使用。
skipped() { [[ -n "${PICKER_ONLY:-}" && "$1" != *-$PICKER_ONLY ]]; }
run_app() { # name, app, steps, then what to do for each picker
    skipped "$1" && return 0
    local name=$1 app=$2 steps=$3 number=0 action; shift 3
    print "== $name: $steps"
    "${adb[@]}" shell am force-stop dev.swiftcrossui.testapp.${app:l}
    "${adb[@]}" logcat -c
    "${adb[@]}" shell am start -W -n "dev.swiftcrossui.testapp.${app:l}/dev.swiftcrossui.testapp.MainActivity" \
        --es scui_args "'--debug -${app:l} $steps'" >/dev/null
    for action in "$@"; do
        number=$((number + 1))
        wait_for "$app (ASKING $number |PASS|FAIL)" 40
        sleep 2.5; shot "$name-$number"
        eval "$action"
    done
    wait_for "$app (PASS|FAIL)" 60
    shot "$name-end"
    app_log > "$output/$name-android.log"
    "${adb[@]}" logcat -d > "$output/$name-android-system.log"
    cat "$output/$name-android.log"
}
expect() { # name, pattern
    skipped "$1" && return 0
    if grep -qE -- "$2" "$output/$1-android.log"; then say "ok: $1 has: $2"
    else say "::error::$1 lacks: $2"; failures=$((failures + 1)); fi
}
install() {
    "${adb[@]}" install -r "$testapp/.androidApk/$1.apk" >/dev/null || { say "::error::$1 is not packaged"; exit 1; }
    # Neither may hold, or even name, a permission for this. / 兩者都不可以持有、甚至宣告相關的權限。
    if "${adb[@]}" shell dumpsys package dev.swiftcrossui.testapp.${1:l} | grep -E 'READ_CONTACTS|READ_MEDIA|READ_EXTERNAL'; then
        say "::error::$1 names a permission a picker does not need"; failures=$((failures + 1))
    fi
}

if (( ${apps[(Ie)P149]} )); then
    install P149
    photos="$output/p149-photos"
    python3 -I "$testapp/test_support/make_p149_photos.py" "$photos"
    "${adb[@]}" shell 'rm -rf /sdcard/Pictures/* /sdcard/DCIM/* /sdcard/Download/*'
    # Newest first in the picker: large, teal, orange. / 選擇器中最新的在前:large、teal、orange。
    for name in orange teal large; do
        "${adb[@]}" push "$photos/p149-$name.png" "/sdcard/Pictures/p149-$name.png" >/dev/null
        sleep 2; "${adb[@]}" shell touch "/sdcard/Pictures/p149-$name.png"
    done
    "${adb[@]}" shell content call --uri content://media --method scan_volume --arg external_primary
    sleep 3
    "${adb[@]}" shell content query --uri content://media/external/images/media --projection _display_name:width:height
    run_app p149-choose P149 one=640x480,several=640x480+4000x3000,cancelled \
        "only_photo 3" \
        "photo 3; photo 1; shot p149-chosen; tap 'Add.*|Done.*'" back
    expect p149-choose 'P149 PASS'
    run_app p149-wrong P149 one=800x600 "only_photo 1"
    expect p149-wrong 'P149 FAIL .*4000x3000'
fi

if (( ${apps[(Ie)P150]} )); then
    install P150
    "${adb[@]}" shell content delete --uri content://com.android.contacts/raw_contacts
    add() { # given name, phone or -, address
        local id kind
        "${adb[@]}" shell content insert --uri content://com.android.contacts/raw_contacts \
            --bind account_type:n: --bind account_name:n:
        id="$("${adb[@]}" shell content query --uri content://com.android.contacts/raw_contacts --projection _id \
            | tr -d '\r' | grep -oE '_id=[0-9]+' | cut -d= -f2 | sort -n | tail -1)"
        local data=(shell content insert --uri content://com.android.contacts/data --bind raw_contact_id:i:$id)
        "${adb[@]}" $data --bind mimetype:s:vnd.android.cursor.item/name \
            --bind data1:s:"'$1 Testperson'" --bind data2:s:$1 --bind data3:s:Testperson
        [ "$2" = - ] || "${adb[@]}" $data --bind mimetype:s:vnd.android.cursor.item/phone_v2 --bind data1:s:"$2" --bind data2:i:1
        "${adb[@]}" $data --bind mimetype:s:vnd.android.cursor.item/email_v2 --bind data1:s:"$3" --bind data2:i:2
    }
    add Aurelia +15550100 aurelia@example.com
    add Bartolo +15550101 bartolo@example.com
    add Cosima - cosima@example.com
    aurelia=Aurelia_Testperson/15550100/aurelia@example.com
    bartolo=Bartolo_Testperson/15550101
    if (( level >= 37 )); then
        run_app p150-choose P150 "one=$aurelia,several=$aurelia+$bartolo/bartolo@example.com,emails=Cosima_Testperson//cosima@example.com,cancelled" \
            "words; tap 'Aurelia Testperson'; words; tap 'Done|Add.*|Share.*'" \
            "tap 'Aurelia Testperson'; tap 'Bartolo Testperson'; shot p150-both; tap 'Done|Add.*|Share.*'" \
            "tap 'Cosima Testperson|cosima@example.com'; tap 'Done|Add.*|Share.*'" back
    else
        run_app p150-choose P150 "one=$aurelia,several=$aurelia+$bartolo/,phones=Aurelia_Testperson/15550100/,cancelled" \
            "tap 'Aurelia Testperson'; shot p150-more; tap 'Add e-mail'; tap 'Aurelia Testperson'" \
            "tap 'Aurelia Testperson'; tap 'Add e-mail'; tap 'Aurelia Testperson'; tap 'Add contact'; tap 'Bartolo Testperson'; shot p150-both; tap Done" \
            "tap 'Aurelia Testperson'" back
    fi
    expect p150-choose 'P150 PASS'
    run_app p150-wrong P150 phones=Aurelia_Testperson/15550100/ \
        "tap 'Bartolo Testperson'; (( level >= 37 )) && tap 'Done|Add.*|Share.*'"
    expect p150-wrong 'P150 FAIL .*Bartolo'
fi
exit $(( failures > 0 ))
