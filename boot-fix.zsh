# API 37's image without a GPU: surfaceflinger aborts whenever something samples the screen's brightness, and
# takes the system with it. The gesture bar and the lock screen do; both are turned off here. Each command is
# repeated on the device, without a pause, until the system was up long enough to take it.
adb root; sleep 3; adb wait-for-device
cat > fix.sh <<'SH'
try() { i=0; until "$@" >/dev/null 2>&1; do i=$((i + 1)); [ $i -gt 600 ] && { echo "gave up: $*"; return; }; sleep 0.2; done; echo "after $i tries: $*"; }
try settings put secure navigation_mode 0
try cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.threebutton
try locksettings set-disabled true
try settings put global policy_control immersive.full='*'
try svc bluetooth disable
sync
SH
adb push fix.sh /data/local/tmp/fix.sh
adb shell sh /data/local/tmp/fix.sh
same=0 last=
for i in {1..60}; do
    adb shell 'wm dismiss-keyguard; input keyevent 3' >/dev/null 2>&1
    pid=$(adb shell pidof system_server | tr -d '\r')
    [[ -n "$pid" && "$pid" == "$last" ]] && same=$((same + 1)) || same=0
    last=$pid
    print "$i: system_server $pid, unchanged $same times"
    (( same >= 12 )) && break
    (( i == 25 )) && adb shell sh /data/local/tmp/fix.sh
    sleep 7
done
adb logcat -d -b crash | grep -E "Fatal|Abort message" | cut -c1-200 | tail -8
adb logcat -d | grep -E "FATAL EXCEPTION IN SYSTEM|\*\*\* FATAL" -A6 | tail -20
(( same >= 12 )) || { print "::error::the API 37 image does not stay up"; exit 1; }
adb unroot; sleep 3; adb wait-for-device
