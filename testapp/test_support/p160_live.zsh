#!/usr/bin/env zsh
# P160 while the system's text size changes. CI only: it changes the machine's own setting.
#   zsh testapp/test_support/p160_live.zsh macos testapp/output/P160          (or P160-gtk4)
#   zsh testapp/test_support/p160_live.zsh ios                                testapp/output/P160-ios.app on IOS_SIM_DEVICE
#   zsh testapp/test_support/p160_live.zsh android                            testapp/.androidApk/P160.apk
#   zsh testapp/test_support/p160_live.zsh linux-x11 testapp/output/P160      inside xvfb-run; the size comes from xsettingsd
#   zsh testapp/test_support/p160_live.zsh linux-wayland testapp/output/P160  inside dbus-run-session; from gsettings
#
#   1. live    the size grows while the app runs, and comes back: PASS
#   2. deaf    the same with the samples held at `.large`: must FAIL, so a PASS says that the text followed
#   3. launch  started while the size is large: PASS
#   4. launch  started at the default size: must FAIL
#   5. macOS   an app without `UISupportsDynamicType`, started while the size is large: must FAIL, its text stays
# 5. macOS:沒有 `UISupportsDynamicType` 的 app 在大字設定下啟動：必須 FAIL,其文字不變。
# How each platform's size is set is in `size` below. Windows has p160_windows.ps1.
#
# 系統文字大小改變時的 P160。僅供 CI 使用：會改變機器本身的設定。1. live:app 執行中大小變大再改回:PASS。2. deaf:同上，但樣本固定在 `.large`:必須 FAIL,所以 PASS 就代表文字確實跟隨。
# 3. launch:在大字設定下啟動:PASS。4. launch:在預設大小下啟動：必須 FAIL。各平台如何設定大小見下方的 `size`。Windows 用 p160_windows.ps1。
set -uo pipefail
[[ "${GITHUB_ACTIONS:-}" == true ]] || { print -u2 "p160_live.zsh changes the system's text size and runs on CI only"; exit 64; }
platform="$1" app="${2:+${2:A}}"
testapp="${0:A:h:h}"
out="$testapp/output/p160-live"
mkdir -p "$out"
failures=0
name="$platform${app:+-${app:t}}"
pid=""

case "$platform" in
    macos)
        # What System Settings > Accessibility > Display > Text size writes. / 系統設定 > 輔助使用 > 顯示器 > 文字大小所寫入的值。
        size() {
            if [[ $1 == large ]]; then defaults write com.apple.universalaccess FontSizeCategory -dict global AX1
            else defaults write com.apple.universalaccess FontSizeCategory -dict global DEFAULT; fi
        }
        shot() { screencapture -x "$1"; }
        # The app declares that it supports larger text; the bare executable, which step 5 runs, does not.
        # app 宣告支援大字；第 5 步執行的單一執行檔則沒有。
        undeclared="$app"
        bundle="$out/${app:t}.app"
        rm -rf "$bundle"; mkdir -p "$bundle/Contents/MacOS"
        cp "$testapp/macContainer/appTemplate.app/Info.plist" "$bundle/Contents/Info.plist"
        cp "$app" "$bundle/Contents/MacOS/debugTarget"
        /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier dev.swiftcrossui.testapp.ci.${${app:t:l}//-/}" \
            -c "Add :UISupportsDynamicType bool true" "$bundle/Contents/Info.plist" || exit 1
        codesign --force --sign - "$bundle"
        app="$bundle/Contents/MacOS/debugTarget" ;;
    ios)
        device="${IOS_SIM_DEVICE:-swift-cross-ui}" app="$testapp/output/P160-ios.app"
        # The app's own identifier. test_ios.zsh installs every app as "debugTarget", so that one is whichever app ran last.
        # app 自己的識別碼。test_ios.zsh 把每個 app 都以「debugTarget」安裝，因此那個是最後執行的 app。
        bundle="$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" || exit 1
        xcrun simctl install "$device" "$app" || { print "::error::P160 is not installed"; exit 1; }
        size() { xcrun simctl ui "$device" content_size "$([[ $1 == large ]] && print accessibility-medium || print large)"; }
        shot() { xcrun simctl io "$device" screenshot --type=png "$1" > /dev/null 2>&1; } ;;
    android)
        android_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-${testapp:h:h}/.android-sdk}}"
        adb=("$android_root/platform-tools/adb" -s "${ANDROID_SERIAL:-emulator-5554}")
        package=dev.swiftcrossui.testapp.p160
        "${adb[@]}" install -r "$testapp/.androidApk/P160.apk" > /dev/null || { print "::error::P160 is not packaged"; exit 1; }
        size() { "${adb[@]}" shell settings put system font_scale "$([[ $1 == large ]] && print 1.5 || print 1.0)"; }
        shot() { "${adb[@]}" exec-out screencap -p > "$1"; } ;;
    linux-x11)
        export GDK_BACKEND=x11
        openbox > /dev/null 2>&1 &
        size() {
            print "Xft/DPI $([[ $1 == large ]] && print 147456 || print 98304)" > "$out/xsettingsd.conf"
            if pgrep -x xsettingsd > /dev/null; then pkill -HUP -x xsettingsd
            else xsettingsd -c "$out/xsettingsd.conf" > "$out/xsettingsd.log" 2>&1 & sleep 1; fi
        }
        shot() { import -window root "$1"; } ;;
    linux-wayland)
        export XDG_RUNTIME_DIR="${RUNNER_TEMP:-$out}/p160-run" WAYLAND_DISPLAY=p160 GDK_BACKEND=wayland GSK_RENDERER=cairo
        unset DISPLAY
        mkdir -p -m 700 "$XDG_RUNTIME_DIR"
        weston --backend=headless --renderer=pixman --socket=p160 --width=1280 --height=900 --idle-time=0 --debug > "$out/weston.log" 2>&1 &
        sleep 3
        [[ -S "$XDG_RUNTIME_DIR/p160" ]] || { print "::error::weston did not start"; cat "$out/weston.log"; exit 1; }
        # GTK 4.22 on Wayland reads GNOME's settings only through the settings portal, which every GNOME session has. Without
        # one gtk-xft-dpi stays -1, for every GTK app (CI, 2026-12-29).
        # Wayland 上的 GTK 4.22 只透過設定 portal 讀取 GNOME 的設定，而每個 GNOME session 都有它；沒有 portal 時，對每個 GTK app 來說 gtk-xft-dpi 都維持 -1(CI,2026-12-29)。
        export XDG_CONFIG_HOME="$XDG_RUNTIME_DIR/config" XDG_CURRENT_DESKTOP=GNOME
        mkdir -p "$XDG_CONFIG_HOME/xdg-desktop-portal"
        print '[preferred]\ndefault=gtk' > "$XDG_CONFIG_HOME/xdg-desktop-portal/portals.conf"
        dbus-update-activation-environment XDG_RUNTIME_DIR WAYLAND_DISPLAY GDK_BACKEND GSK_RENDERER XDG_CONFIG_HOME XDG_CURRENT_DESKTOP
        size() { gsettings set org.gnome.desktop.interface text-scaling-factor "$([[ $1 == large ]] && print 1.5 || print 1.0)"; sleep 1; print "text-scaling-factor: $(gsettings get org.gnome.desktop.interface text-scaling-factor)"; }
        # What GTK makes of the setting, apart from the app. / 撇開 app,GTK 自己從設定得到什麼。
        print -r -- '#include <gtk/gtk.h>
int main(void) { int dpi = 0; gtk_init(); g_object_get(gtk_settings_get_default(), "gtk-xft-dpi", &dpi, NULL);
printf("gtk %d.%d.%d on %s, backend %s, factor %f, gtk-xft-dpi %d\n", gtk_get_major_version(), gtk_get_minor_version(), gtk_get_micro_version(),
G_OBJECT_TYPE_NAME(gdk_display_get_default()), G_OBJECT_TYPE_NAME(g_settings_backend_get_default()),
g_settings_get_double(g_settings_new("org.gnome.desktop.interface"), "text-scaling-factor"), dpi); return 0; }' > "$out/dpi.c"
        sed -i '1i #define G_SETTINGS_ENABLE_BACKEND\n#include <gio/gsettingsbackend.h>' "$out/dpi.c"
        clang "$out/dpi.c" -o "$out/dpi" $(pkg-config --cflags --libs gtk4) 2>&1 | grep error
        size large; GDK_DEBUG=settings "$out/dpi" 2>&1 | grep -v accessib; dconf dump / 2>&1 | head; size default
        shot() { (builtin cd "$out" && weston-screenshooter && mv wayland-screenshot-*.png "$1") > "$1.log" 2>&1 || print "note: no screenshot: $(tail -1 "$1.log")"; } ;;
    *) print -u2 "unknown platform: $platform"; exit 64 ;;
esac

start() { # run, mode
    log="$out/$name-$1.log"
    : > "$log"
    case "$platform" in
        ios) xcrun simctl launch --console-pty --terminate-running-process "$device" "$bundle" -p160 $2 > "$log" 2>&1 < /dev/null & pid=$! ;;
        android)
            "${adb[@]}" shell am force-stop $package
            "${adb[@]}" logcat -c
            "${adb[@]}" logcat > "$log" 2>&1 & pid=$!
            "${adb[@]}" shell am start -W -n $package/dev.swiftcrossui.testapp.MainActivity --es scui_args "'--debug -p160 $2'" > /dev/null ;;
        *) SCUI_DEBUG_EVENTS_DIR="$out" "$app" -p160 $2 > "$log" 2>&1 & pid=$! ;;
    esac
}
stop() {
    case "$platform" in
        ios) xcrun simctl terminate "$device" "$bundle" ;;
        android) "${adb[@]}" shell am force-stop $package ;;
    esac
    kill $pid 2>/dev/null; wait $pid 2>/dev/null
}
until_log() { # pattern, seconds
    for (( i = 0; i < $2 * 2; i++ )); do grep -qaE -- "$1" "$log" && return 0; sleep 0.5; done
    return 1
}
expect() { # what, pattern, seconds
    if until_log "$2" $3; then print "ok: $1"; return 0; fi
    print "::error::$name: $1: no $2"; tail -15 "$log" | cut -c1-300
    failures=$((failures + 1)); return 1
}
lines() { grep -aoE 'P160 [A-Z].*' "$log" | cut -c1-900; }

size default; sleep 2

print "== live"
start live live
if expect "live: it is up" 'P160 LIVE READY' 60; then
    shot "$out/$name-live-1-before.png"
    size large
    [[ $platform == macos ]] && { sleep 5; sample $pid 2 -file "$out/$name-live-sample.txt" > /dev/null 2>&1; }  # what it does then / 它此時在做什麼
    expect "live: the text grew" 'P160 (LIVE GREW|FAIL)' 40
    shot "$out/$name-live-2-large.png"
    size default
    expect "live: PASS" 'P160 PASS \(live: the text grew' 40
    shot "$out/$name-live-3-after.png"
fi
lines; stop
size default; sleep 1

print "== deaf (must FAIL)"
start deaf deaf
if expect "deaf: it is up" 'P160 LIVE READY' 60; then
    size large
    expect "deaf: FAIL" 'P160 FAIL .*the text did not grow' 40
fi
lines; stop

print "== launch, large"
size large; sleep 2
start launch-large launch
expect "launch, large: PASS" 'P160 PASS \(launched at' 60
shot "$out/$name-launch-large.png"
lines; stop

print "== launch, default (must FAIL)"
size default; sleep 2
start launch-default launch
expect "launch, default: FAIL" 'P160 FAIL \(the text size is the default' 60
lines; stop

if [[ -n "${undeclared:-}" ]]; then
    print "== undeclared, large (must FAIL)"
    app="$undeclared"
    size large; sleep 2
    start undeclared launch
    expect "undeclared: FAIL" 'P160 FAIL \(the text size is the default' 60
    lines; stop; size default
fi

[[ $platform == linux-* ]] && { pkill -x xsettingsd; pkill -x weston; }
print "$name: $failures not as expected"
exit $(( failures > 0 ))
