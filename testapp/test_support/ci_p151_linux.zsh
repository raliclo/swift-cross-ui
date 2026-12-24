#!/usr/bin/env zsh
# P151 on Linux with a sensor hub. The sweep's machine has none, so its row proves "unavailable". This makes
# one through /dev/uhid (p151_uhid.py), which the kernel's own HID sensor drivers turn into IIO devices:
#   1. no hub: "inject" must FAIL -- the check needs numbers from outside
#   2. three poses: must PASS; and once the app has stopped its sensors the hub is asked for nothing
#   3. one pose only: must FAIL, so a pass means that the numbers came through
#   4. the accelerometer's sign the other way round: must FAIL, so the check sees signs
#   5. files the app may not read: .notAuthorized(.denied), not "unavailable"
#   6. iio-sensor-proxy calls a screen "normal" in the pose this library reads as y = +9.81: the sign taken
#      from the hub is the one Linux desktops use
# Needs sudo, Xvfb, python3, iio-sensor-proxy and the kernel's HID sensor modules; for CI only.
#   zsh testapp/test_support/ci_p151_linux.zsh testapp/output/P151 OUTPUT_DIR
#
# 在 Linux 上以 sensor hub 執行 P151。sweep 的機器沒有 hub,那一列證明「unavailable」。本腳本經由 /dev/uhid 建立一個(p151_uhid.py),由核心自己的 HID sensor driver 轉成
# IIO 裝置:1. 沒有 hub:「inject」必須 FAIL。2. 三個姿勢：必須 PASS;app 停止感測器後 hub 不再被詢問。3. 只有一個姿勢：必須 FAIL。4. 加速度正負號相反：必須 FAIL。
# 5. app 無權讀取的檔案:.notAuthorized(.denied),不是 unavailable。6. 本函式庫讀到 y = +9.81 的姿勢,iio-sensor-proxy 稱螢幕為「normal」:取自 hub 的正負號
# 就是 Linux 桌面所用的。僅供 CI 使用。
set -uo pipefail
app="${1:A}" out="${2:A}" here="${0:A:h}"
mkdir -p "$out"
failures=0

run_app() { # name, mode, seconds
    mkdir -p "$out/$1"
    SCUI_DEBUG_EVENTS_DIR="$out/$1" GDK_BACKEND=x11 timeout "$3" \
        xvfb-run --auto-servernum -s "-screen 0 1280x800x24" "$app" -p151 "$2" \
        -actionfile "$here/../actions/wsl/P151-unavailable.actions" > "$out/$1.log" 2>&1  # opens at (32, 32) / 開在 (32, 32)
    grep -aE '^P151 ' "$out/$1.log"
}
expect() { # file, pattern
    if grep -qaE -- "$2" "$out/$1"; then
        print "ok: $1 has: $2"
    else
        print "::error::$1 lacks: $2"; failures=$((failures + 1))
        tail -40 "$out/$1"
    fi
}
hub() { # mode; the old one goes first / 先移除舊的
    unhub
    sudo python3 -I "$here/p151_uhid.py" "$1" > "$out/hub-$1.log" 2>&1 &
    for i in {1..100}; do
        (( $(ls /sys/bus/iio/devices 2>/dev/null | grep -c '^iio:device') >= 3 )) && break; sleep 0.1
    done
    sudo udevadm settle
    for device in /sys/bus/iio/devices/iio:device*(N); do print "${device:t} $(<$device/name)"; done
}
unhub() {
    sudo pkill -f '[p]151_uhid.py' && sleep 1  # not this line's own sudo / 不含這一行自己的 sudo
    return 0
}

for module in uhid hid-sensor-hub hid-sensor-accel-3d hid-sensor-gyro-3d hid-sensor-magn-3d; do
    sudo modprobe "$module" || { print "::error::no $module on $(uname -r)"; failures=$((failures + 1)); }
done

print "== 1. no hub"
run_app nothing inject 70
expect nothing.log 'P151 FAIL .*never reported pose A'

print "== 2. three poses"
hub poses
grep -H . /sys/bus/iio/devices/iio:device*/in_{accel,anglvel,magn}_{x_raw,y_raw,z_raw,scale,offset}(N)
run_app poses inject 70
expect poses.log 'P151 PASS \(inject\)'
# The app stops everything four seconds before its verdict and then lives on until its action file ends.
# app 在宣布結果前四秒停止一切，之後仍活到動作檔結束。
verdict="$(grep -a "P151 PASS" "$out/poses/p151-debug-events.log" | head -1 | cut -c12-19)"  # HH:MM:SS, UTC as on the runner / 與 runner 同為 UTC
before=0 after=() 
expect hub-poses.log 'asked for [1-9][0-9]+ readings'
expect hub-poses.log 'sensor 1 power state [^1]'
while read -r at _ _ count _; do
    [[ "$at" < "$verdict" ]] && before=$((before + count))
    [[ "$at" > "$verdict" ]] && (( ${#after} < 8 )) && after+=($count)
done < <(grep -a "asked for" "$out/hub-poses.log")
print "verdict at $verdict; readings the hub was asked for: $before before it, then each second: $after"
if (( before > 100 && ${#after} == 8 && ${(j:+:)after} == 0 )); then
    print "ok: the hub is no longer read, while the app runs on"
else
    print "::error::the hub is still being read"; failures=$((failures + 1)); tail -20 "$out/hub-poses.log"
fi

print "== 3. one pose"
hub still
run_app still inject 70
expect still.log 'P151 FAIL .*accelerometer never reported pose B'
expect still.log 'gyroscope: .*A [1-9]'

print "== 4. the other sign"
hub kernel-doc
run_app kernel-doc inject 70
expect kernel-doc.log 'P151 FAIL .*accelerometer never reported pose A'
expect kernel-doc.log 'gyroscope: .*A [1-9]'

print "== 5. not allowed"
hub poses
sudo chmod 0600 /sys/bus/iio/devices/iio:device*/in_accel_x_raw
run_app refused refused 25
expect refused.log 'P151 PASS \(refused\)'
expect refused.log 'in_accel_x_raw -> Permission denied'

print "== 6. what iio-sensor-proxy calls the same sign"
hub upright
sudo systemctl restart iio-sensor-proxy; sleep 2
sudo timeout 6 monitor-sensor --accel > "$out/proxy.log" 2>&1  # polkit lets only a local session claim it / polkit 只允許本機 session 取用
head -5 "$out/proxy.log"
expect proxy.log 'orientation changed: normal'
unhub

exit $(( failures > 0 ))
