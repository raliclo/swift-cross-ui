#!/usr/bin/env zsh
# P149 and P150 on the iOS simulator with a choice made in the system's pickers, by the XCUITest runner.
# The sweep only opens and closes them. Everything chosen is made here: three images, and the invented
# contacts of p150_contacts.vcf. For a simulator only.
#   zsh testapp/test_support/p149_p150_ios.zsh     after both are built for iOS (the sweep does it)
#
# 在 iOS 模擬器上，由 XCUITest runner 於系統的選擇器中真的做出選擇的 P149 與 P150。sweep 只開啟並關閉它們。被選擇的一切都在這裡產生：三張
# 圖片，以及 p150_contacts.vcf 中虛構的聯絡人。只供模擬器使用。
set -uo pipefail
testapp="${0:A:h:h}"
here="$testapp/test_support"
device="${IOS_SIM_DEVICE:-swift-cross-ui}"
out="$testapp/output"
failures=0
mkdir -p "$out/screenshots"

run_app() { # name, app, steps; the actions are in NAME.actions beside this script / 動作在本腳本旁的 NAME.actions
    print "== $1: $3"
    TEST_APP_ARGS="--debug -${2:l} $3" zsh "$testapp/test.zsh" $2 --ios -n --showtime 2 \
        --actionfile "$here/$1.actions" > "$out/$1-run.log" 2>&1
    print "test.zsh: exit $?"
    cp "$out/${2:l}-ios-stdout.log" "$out/$1.log"
    grep -aE "^$2 " "$out/$1.log"
    grep -a "actionfile: failed\|taplabel" "$out/$1-run.log" | head -5
    xcrun simctl io "$device" screenshot "$out/screenshots/$1-ios-end.png" >/dev/null 2>&1
}
expect() { # name, pattern
    if grep -qaE -- "$2" "$out/$1.log"; then print "ok: $1 has: $2"
    else print "::error::$1 lacks: $2"; failures=$((failures + 1)); tail -30 "$out/$1-run.log"; fi
}

photos="$out/p149-photos"
python3 -I "$here/make_p149_photos.py" "$photos"
for name in orange teal large; do xcrun simctl addmedia "$device" "$photos/p149-$name.png"; sleep 1; done
xcrun simctl addmedia "$device" "$here/p150_contacts.vcf"

run_app p149_ios_choose P149 one=640x480,several=800x600+4000x3000,cancelled
expect p149_ios_choose 'P149 PASS'
run_app p150_ios_choose P150 "one=Aurelia_Testperson/15550100/aurelia@example.com,several=Aurelia_Testperson/15550100/aurelia@example.com+Bartolo_Testperson/15550101/bartolo@example.com,cancelled"
expect p150_ios_choose 'P150 PASS'
run_app p150_ios_wrong P150 one=Bartolo_Testperson/15550101/bartolo@example.com
expect p150_ios_wrong 'P150 FAIL .*gave .*Aurelia'
exit $(( failures > 0 ))
