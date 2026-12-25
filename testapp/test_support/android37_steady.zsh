#!/usr/bin/env zsh
# Makes the API 37 emulator image stay up on a machine without a GPU. Its surfaceflinger aborts whenever something samples the
# brightness behind the gesture bar or the lock screen (RegionSampling), and takes the system with it, so both are turned off
# here. The commands are repeated on the device until the system was up long enough to take them. Exit 0 once system_server has
# kept its process for a while. (Measured 2026-12-24, with P149 and P150.)
#
# 讓 API 37 的模擬器映像在沒有 GPU 的機器上維持運作。手勢列或鎖定畫面後方的亮度被取樣時(RegionSampling),它的 surfaceflinger 會中止並連帶系統重啟，所以這裡把兩者關閉。指令在裝置上重複執行，直到系統
# 運作得夠久而收下它們。system_server 維持同一個行程一段時間後以 0 結束(2026-12-24 以 P149、P150 量測)。
set -u
android_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
adb=("$android_root/platform-tools/adb" -s "${ANDROID_SERIAL:-emulator-5554}")
fix="$(mktemp)"
print -r -- 'try() { i=0; until "$@" >/dev/null 2>&1; do i=$((i + 1)); [ $i -gt 600 ] && { echo "gave up: $*"; return; }; sleep 0.2; done; echo "after $i tries: $*"; }
try settings put secure navigation_mode 0
try cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.threebutton
try locksettings set-disabled true
try svc bluetooth disable
sync' > "$fix"
"${adb[@]}" root; sleep 3; "${adb[@]}" wait-for-device
"${adb[@]}" push "$fix" /data/local/tmp/fix.sh >/dev/null
"${adb[@]}" shell sh /data/local/tmp/fix.sh
same=0 last=
for i in {1..60}; do
    "${adb[@]}" shell 'wm dismiss-keyguard; input keyevent 3' >/dev/null 2>&1
    pid="$("${adb[@]}" shell pidof system_server | tr -d '\r')"
    [[ -n "$pid" && "$pid" == "$last" ]] && same=$((same + 1)) || same=0
    last=$pid
    (( same >= 10 )) && break
    (( i == 25 )) && "${adb[@]}" shell sh /data/local/tmp/fix.sh
    sleep 6
done
print "system_server $last, unchanged $same times"
(( same >= 10 )) || { print "::error::the API 37 image does not stay up"; exit 1; }
"${adb[@]}" unroot; sleep 3; "${adb[@]}" wait-for-device
