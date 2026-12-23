#!/usr/bin/env zsh
# Feeds an Android emulator's sensors P151's three poses, over and over, until it is killed: A for two
# seconds, B for two, C for twelve. P151.swift has the same numbers. For CI.
#   zsh testapp/test_support/p151_inject.zsh
# Android's units and signs are P151's: m/s², rad/s, µT, and +9.81 out of a screen that faces up.
#
# 反覆餵給 Android 模擬器的感測器 P151 的三個姿勢，直到被終止:A 兩秒、B 兩秒、C 十二秒。P151.swift 有相同的數字。供 CI 使用。
# Android 的單位與正負號和 P151 相同:m/s²、rad/s、µT,螢幕朝上時向外為 +9.81。
set -u
adb="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}/platform-tools/adb"
emu() { "$adb" -s "${ANDROID_SERIAL:-emulator-5554}" emu "$@"; }
pose() { # name, acceleration, gyroscope, magnetic field, seconds
    emu sensor set acceleration "$2"; emu sensor set gyroscope "$3"; emu sensor set magnetic-field "$4"
    print "$(date +%T) pose $1"
    sleep "$5"
}
emu sensor status
while true; do
    pose A 1:2:9.5 0.5:-1:1.5 20:-30:-45 2
    pose B -3:8:-4 -1.5:0.5:-0.25 -12:35:22 2
    pose C 2.942:-4.903:7.967 0:0:0 5:25:-40 12
done
