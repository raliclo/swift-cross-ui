#!/usr/bin/env zsh
# P148 on Linux: a finger through fprintd (a stand-in, p148_fprintd.py, on a private system bus) and
# the account's password through the real PAM. Each expected answer needs the app to have asked: the
# wrong finger and the wrong password must be told from the right ones.
# Sets the password of the current user; for CI only.
#   zsh testapp/test_support/ci_p148_linux.zsh testapp/output/P148 OUTPUT_DIR
#
# 在 Linux 上執行 P148:指紋經由 fprintd(替身，p148_fprintd.py,在私有的 system bus 上),帳號密碼經由真正的 PAM。每個預期的回答都需要 app
# 真的詢問過：錯的指紋、錯的密碼必須與對的區分開來。會設定目前使用者的密碼；僅供 CI 使用。
set -uo pipefail
app="${1:A}" out="${2:A}" here="${0:A:h}"
mkdir -p "$out"
failures=0
password="scui-$RANDOM$RANDOM"

expect() { # file, pattern
    if grep -qaE -- "$2" "$out/$1"; then
        print "ok: $1 has: $2"
    else
        print "::error::$1 lacks: $2"; failures=$((failures + 1))
        tail -40 "$out/$1"
    fi
}
# name, the app's steps, then what to type for each dialog ("" for nothing). A dialog is answered
# when the app has logged that it asks. / 名稱、app 的步驟，然後是對每個對話框要輸入的內容(""表示不輸入)。app 記下要詢問時才回答對話框。
run_app() {
    local name=$1 steps=$2; shift 2
    mkdir -p "$out/$name"
    APP="$app" STEPS="$steps" LOG="$out/$name.log" SHOT="$out/$name.png" \
    ACTIONS="$here/../actions/wsl/P148-query.actions" SCUI_DEBUG_EVENTS_DIR="$out/$name" \
        GDK_BACKEND=x11 xvfb-run --auto-servernum -s "-screen 0 1280x800x24" zsh -c '
        openbox >/dev/null 2>&1 &
        sleep 1
        timeout 60 "$APP" -p148 "$STEPS" -actionfile "$ACTIONS" > "$LOG" 2>&1 &  # opens at (32, 32) / 開在 (32, 32)
        number=0
        for text in "$@"; do
            number=$((number + 1))
            for i in {1..150}; do grep -qa "P148 ASKING $number " "$LOG" && break; sleep 0.1; done
            sleep 2
            [ $number = 1 ] && import -window root "$SHOT" 2>/dev/null
            case "$text" in
                "") ;;
                Escape) xdotool key Escape ;;
                *) for word in ${=text}; do xdotool type --delay 40 "$word"; xdotool key Return; sleep 4; done ;;
            esac
        done
        for i in {1..300}; do grep -qaE "P148 (PASS|FAIL)" "$LOG" && break; sleep 0.1; done
        pkill -x P148; exit 0' run "$@"
    grep -aE '^P148 ' "$out/$name.log"
}
with_fprintd() { # answers... -- run_app arguments
    local -a answers=()
    while [[ $1 != -- ]]; do answers+=("$1"); shift; done
    shift
    python3 "$here/p148_fprintd.py" $answers > "$out/$1-fprintd.log" 2>&1 &
    local service=$!
    sleep 1
    run_app "$@"
    kill $service; wait $service 2>/dev/null
}

# A bus of our own in the place of the system bus, where the stand-in may take fprintd's name.
# 以自己的 bus 取代 system bus,讓替身可以取得 fprintd 的名稱。
export DBUS_SYSTEM_BUS_ADDRESS="$(dbus-daemon --session --fork --print-address)"

print "== the password, before there is one"
passwd -S "$USER"
with_fprintd none -- no-password 'type=none,biometrics=unavailable,both=passcodeNotSet'
expect no-password.log 'P148 PASS'

print "$USER:$password" | sudo chpasswd
passwd -S "$USER"

print "== the finger"
with_fprintd match -- finger 'type=fingerprint,biometrics=biometricsMatched'
expect finger.log 'P148 PASS'
expect finger-fprintd.log "^Release"
with_fprintd no-match match -- finger-second-try 'biometrics=biometricsMatched'
expect finger-second-try.log 'P148 PASS'
with_fprintd no-match no-match no-match -- finger-wrong 'biometrics=rejected'
expect finger-wrong.log 'P148 PASS'
with_fprintd empty -- finger-not-enrolled 'type=fingerprint,biometrics=notEnrolled'
expect finger-not-enrolled.log 'P148 PASS'

print "== the password"
with_fprintd none -- password 'both=passcodeMatched' "$password"
expect password.log 'P148 PASS'
with_fprintd none -- password-second-try 'both=passcodeMatched' "wrong $password"
expect password-second-try.log 'P148 PASS'
with_fprintd none -- password-wrong 'both=rejected' "wrong wrong2 wrong3"
expect password-wrong.log 'P148 PASS'
with_fprintd no-match no-match no-match -- password-after-finger 'both=passcodeMatched' "$password"
expect password-after-finger.log 'P148 PASS'
with_fprintd none -- cancelled 'both=cancelled' Escape
expect cancelled.log 'P148 PASS'
with_fprintd none -- app-cancels 'both=appCancels'
expect app-cancels.log 'P148 PASS'

print "== the check itself can fail"
with_fprintd none -- wrong-but-expected-right 'both=passcodeMatched' "wrong wrong2 wrong3"
expect wrong-but-expected-right.log 'P148 FAIL .*was rejected'

if grep -rqaF -- "$password" "$out"; then
    print "::error::the password is in a log"; failures=$((failures + 1))
fi
exit $(( failures > 0 ))
