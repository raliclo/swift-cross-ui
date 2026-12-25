#!/usr/bin/env zsh
# P152 and P153 on Linux with a camera. The sweep's machine has none, so its rows prove "unavailable". This makes
# one, a V4L2 device whose picture is p152_pattern.py's (v4l2loopback), and runs both apps:
#   1. no camera: "pattern" must FAIL
#   2. V4L2, without PipeWire: the preview, a photo, a cancelled one must PASS; and while the preview is away the app
#      has the device closed, as the kernel tells it
#   3. a picture turned by 180 degrees, and a black one: must FAIL, so a pass means that the picture came through
#   4. a camera the user may not open: refused, not "unavailable"
#   5. the same camera through PipeWire
#   6. through xdg-desktop-portal, which asks (p152_portal.py answers): yes shows the picture, no is a refusal
# Needs sudo, v4l2loopback-dkms, GStreamer with PipeWire's plugin, PipeWire, WirePlumber, xdg-desktop-portal, openbox and
# python3-gi; under a session bus and an X server; for CI only.
#   xvfb-run ... dbus-run-session zsh testapp/test_support/ci_p152_linux.zsh testapp/output/P152 testapp/output/P153 OUTPUT_DIR
#
# 在 Linux 上以相機執行 P152 與 P153。sweep 的機器沒有相機，那兩列證明「unavailable」。本腳本建立一個 V4L2 裝置，畫面來自 p152_pattern.py(v4l2loopback),並執行兩支 app:1. 沒有相機：
# 「pattern」必須 FAIL。2. 沒有 PipeWire 的 V4L2:預覽、拍照、取消都必須 PASS;而且預覽消失期間 app 已關閉裝置(由核心告知)。3. 旋轉 180 度的畫面與全黑的畫面：必須 FAIL,所以通過就表示畫面確實
# 傳過來了。4. 使用者無權開啟的相機：回報拒絕，而不是 unavailable。5. 同一個相機經由 PipeWire。6. 經由會詢問的 xdg-desktop-portal(由 p152_portal.py 回答):yes 顯示畫面，no 為拒絕。
# 僅供 CI 使用。
set -uo pipefail
p152="${1:A}" p153="${2:A}" out="${3:A}" here="${0:A:h}"
mkdir -p "$out"
failures=0
device=/dev/video9
export GDK_BACKEND=x11 XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-$out/run}" XDG_CURRENT_DESKTOP=scui
mkdir -p -m 700 "$XDG_RUNTIME_DIR"
openbox > /dev/null 2>&1 &
sleep 1

run_app() { # name, app, mode, action file, seconds
    local name=$1 app=$2 mode=$3 actions=$4 seconds=$5 flag=-${${2:t}:l} pid
    print "-- $name: $flag $mode"
    mkdir -p "$out/$name"
    SCUI_DEBUG_EVENTS_DIR="$out/$name" "$app" $flag $=mode -actionfile "$actions" > "$out/$name.log" 2>&1 &
    pid=$!
    for (( i = 0; i < seconds * 2; i++ )); do
        # Whether the app has the camera open. / app 是否開著相機。
        print "$(ls -l /proc/$pid/fd 2>/dev/null | grep -c "$device\$") $(tail -1 "$out/$name.log" | cut -c1-60)" >> "$out/$name.fds"
        grep -qaE '^P15[23] (PASS|FAIL)' "$out/$name.log" && break
        (( i == 24 )) && import -window root "$out/$name.png"
        kill -0 $pid 2>/dev/null || break
        sleep 0.5
    done
    import -window root "$out/$name-end.png"
    kill $pid 2>/dev/null; wait $pid 2>/dev/null
    grep -aE '^P15[23] ' "$out/$name.log"
}
expect() { # file, pattern
    if grep -qaE -- "$2" "$out/$1"; then print "ok: $1 has: $2"
    else
        print "::error::$1 lacks: $2"; failures=$((failures + 1))
        tail -30 "$out/$1"
    fi
}
feed() { # pattern; the old one goes first / 先結束舊的
    pkill -f '[p]152_pattern.py' && sleep 2
    python3 -I "$here/p152_pattern.py" "$1" 1280 720 15 | gst-launch-1.0 -q fdsrc ! rawvideoparse width=1280 height=720 \
        framerate=15/1 format=bgrx ! videoconvert ! video/x-raw,format=YUY2 ! v4l2sink device=$device > "$out/feed-$1.log" 2>&1 &
    sleep 3
    [[ -s "$out/feed-$1.log" ]] && { print "::error::the pattern $1 is not on $device"; cat "$out/feed-$1.log"; failures=$((failures + 1)); }
}
sleep_file="$here/../actions/wsl/P153-unavailable.actions"  # opens at (32, 32); the verdict ends the run / 開在 (32, 32);出現結果就結束
long="$out/long.actions"
sed 's/^sleep,,,,,,9000000/sleep,,,,,,90000000/' "$sleep_file" > "$long"
grep -q 90000000 "$long" || { print "::error::$sleep_file changed"; exit 1; }

print "== 1. no camera"
run_app none "$p153" pattern "$long" 40
expect none.log 'P153 FAIL .*no camera'

print "== 2. V4L2"
sudo modprobe v4l2loopback video_nr=9 card_label='P152 pattern' exclusive_caps=1 || { print "::error::no v4l2loopback on $(uname -r)"; exit 1; }
sudo chmod 666 $device
feed right
run_app v4l2 "$p153" pattern "$long" 90
expect v4l2.log 'P153 PASS \(pattern\)'
expect v4l2.log 'fit: P152 pattern .*corners \["red green blue yellow"\]'
# Open in the lines before "the camera is off", closed in that one's. / 在「the camera is off」之前的行開著，在那一行期間關閉。
before=$(sed -n '/P153 the camera is off/q;p' "$out/v4l2.fds" | grep -c '^[1-9]')
during=$(grep -a 'P153 the camera is off' "$out/v4l2.fds" | grep -c '^0')
wrong=$(grep -a 'P153 the camera is off' "$out/v4l2.fds" | grep -vc '^0')
if (( before > 5 && during > 3 && wrong == 0 )); then print "ok: the app had $device open $before times before, and never of $during while the view was away"
else print "::error::the device: open $before times before, closed $during and open $wrong while the view was away"; failures=$((failures + 1)); fi
run_app take "$p152" take "$here/p152_take_linux.actions" 40
expect take.log 'P152 PASS \(take\)'
expect take.log 'P152 photo: 1280x720'
run_app cancel "$p152" cancel "$here/p152_cancel_linux.actions" 40
expect cancel.log 'P152 PASS \(cancel\)'

print "== 3. the wrong picture"
feed wrong
run_app wrong "$p153" pattern "$long" 90
expect wrong.log 'P153 FAIL \(fit: corners yellow blue green red'
run_app take-wrong "$p152" take "$here/p152_take_linux.actions" 40
expect take-wrong.log "P152 FAIL .*corners are yellow, blue, green, red"
feed black
run_app black "$p153" pattern "$long" 90
expect black.log 'P153 FAIL \(fit: corners black black black black; fit: the middle was only black'
feed right

print "== 4. not allowed"
sudo chmod 600 $device
run_app locked "$p153" refused "$long" 25
expect locked.log 'P153 PASS \(refused\)'
run_app take-locked "$p152" refused "$long" 25
expect take-locked.log 'P152 PASS \(refused\)'
expect take-locked.log "open\($device\) -> Permission denied"
sudo chmod 666 $device

print "== 5. PipeWire"
pipewire > "$out/pipewire.log" 2>&1 &
sleep 1
wireplumber > "$out/wireplumber.log" 2>&1 &
sleep 3
wpctl status | sed -n '/^Video/,/^Settings/p'
run_app pipewire "$p153" pattern "$long" 90
expect pipewire.log 'P153 PASS \(pattern\)'
expect pipewire.log 'fit: P152 pattern \(V4L2\)'  # PipeWire's name for it / PipeWire 給它的名稱

print "== 6. the portal"
data="$out/portal-data/xdg-desktop-portal"
mkdir -p "$data/portals"
print '[portal]\nDBusName=org.freedesktop.impl.portal.desktop.scui\nInterfaces=org.freedesktop.impl.portal.Access;\nUseIn=scui' > "$data/portals/scui.portal"
print '[preferred]\ndefault=scui' > "$data/scui-portals.conf"
portal() { # yes or no / 是或否
    [[ -n "${answerer:-}" ]] && kill $answerer $portal_pid
    sleep 1
    python3 -I "$here/p152_portal.py" "$1" > "$out/asked-$1.log" 2>&1 &
    answerer=$!
    sleep 1
    XDG_DESKTOP_PORTAL_DIR="$data/portals" XDG_DATA_DIRS="$out/portal-data:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}" \
        /usr/libexec/xdg-desktop-portal --replace -v > "$out/xdg-desktop-portal-$1.log" 2>&1 &
    portal_pid=$!
    sleep 3
}
export SCUI_CAMERA_PORTAL=1
portal no
run_app portal-no "$p153" refused "$long" 25
expect portal-no.log 'P153 PASS \(refused\)'
expect portal-no.log 'xdg-desktop-portal: Camera.AccessCamera -> Response'
# The "no" is remembered. / 「不」會被記住。
gdbus call --session --dest org.freedesktop.impl.portal.PermissionStore --object-path /org/freedesktop/impl/portal/PermissionStore \
    --method org.freedesktop.impl.portal.PermissionStore.Delete devices camera
portal yes
run_app portal-yes "$p153" pattern "$long" 90
expect portal-yes.log 'P153 PASS \(pattern\)'
expect portal-yes.log "fit: the portal's camera"
run_app portal-take "$p152" take "$here/p152_take_linux.actions" 40
expect portal-take.log 'P152 PASS \(take\)'
grep -h '^asked' "$out"/asked-*.log

kill $answerer $portal_pid 2>/dev/null
pkill -f '[p]152_pattern.py'
print "ci_p152_linux: $failures failed"
exit $(( failures > 0 ))
