#!/usr/bin/env zsh
# P155 on Linux between two devices: two KDE Connect services on this machine, each in a network of its own, with its own
# home folder and session bus, paired as a user's two computers are. What the sweep's row proves is the machine without it.
#   1. the first device's share sheet lists the second; choosing it sends page 7, and P155 on the second goes on with it: PASS
#   2. the same with page 8: must FAIL there, so 1 compared what arrived
#   3. a link that is not an activity: P155 on the second hears nothing and must FAIL
#   4. .userActivity's status on the first names the second device
#   5. the link opened with `gio open`, for a scheme registered in a .desktop file, starts the app: PASS
# Needs sudo, kdeconnect, Xvfb, openbox, xdotool and desktop-file-utils; for CI only.
#   zsh testapp/test_support/ci_p155_linux.zsh testapp/output/P155 OUTPUT_DIR
#
# Linux 上兩台裝置之間的 P155:這台機器上的兩個 KDE Connect 服務，各自有自己的網路、家目錄與 session bus,並像使用者的兩台電腦一樣配對。sweep 那一列證明的是沒有它的機器。
# 1. 第一台裝置的分享表單列出第二台；選擇它會送出第 7 頁，第二台上的 P155 繼續它:PASS。2. 改為第 8 頁：在那裡必須 FAIL。3. 不是活動的連結：第二台上的 P155 什麼都沒收到，必須 FAIL。
# 4. 第一台上 .userActivity 的狀態說出第二台裝置的名稱。5. 以 `gio open` 開啟連結(scheme 登記在 .desktop 檔)會啟動 app:PASS。僅供 CI 使用。
set -uo pipefail
app="${1:A}" out="${2:A}" here="${0:A:h}"
mkdir -p "$out"
failures=0
expect() { # what, file, pattern
    if grep -qaE -- "$3" "$2"; then print "ok: $1"; else
        print "::error::$1: $2 lacks $3"; failures=$((failures + 1)); tail -20 "$2"
    fi
}

# ------------------------------------------------------------- the two devices / 兩台裝置
service="$(command -v kdeconnectd || print -l /usr/lib/*/libexec/kdeconnectd(N) | head -1)"
print "KDE Connect: ${service:?not installed}, $(kdeconnect-cli --version 2>/dev/null)"
sudo ip link add scui-a type veth peer name scui-b
for pair in a:1 b:2; do
    n=${pair%:*} home="$out/device-$n"
    sudo ip netns add "scui-$n"
    sudo ip link set "scui-$n" netns "scui-$n"
    sudo ip netns exec "scui-$n" ip addr add "10.55.0.${pair#*:}/24" broadcast 10.55.0.255 dev "scui-$n"
    sudo ip netns exec "scui-$n" ip link set "scui-$n" up
    sudo ip netns exec "scui-$n" ip link set lo up
    mkdir -p "$home"/{config,data,run}; chmod 700 "$home/run"
    { print "export HOME='$home' XDG_CONFIG_HOME='$home/config' XDG_DATA_HOME='$home/data' XDG_RUNTIME_DIR='$home/run'"
      print "[ -e '$home/bus' ] && export DBUS_SESSION_BUS_ADDRESS=\"\$(cat '$home/bus')\""
    } > "$home/env.sh"
done
on() { # device, command ...: as this user, in the device's network and session / 以本使用者在該裝置的網路與 session 中執行
    local device=$1; shift
    sudo ip netns exec "scui-$device" sudo -u "$USER" --preserve-env=PATH,DISPLAY,XAUTHORITY \
        sh -c ". '$out/device-$device/env.sh'; exec \"\$@\"" sh "$@"
}
kde() { # device, object, method, arguments / 裝置、物件、方法、引數
    on "$1" gdbus call --session --dest org.kde.kdeconnect --object-path "/modules/kdeconnect$2" --method "$3" "${@:4}"
}
start_service() { # device
    on "$1" sh -c "QT_QPA_PLATFORM=offscreen nohup '$service' > '$out/device-$1/service.log' 2>&1 &"
}
for n in a b; do
    on $n dbus-daemon --session --fork --print-address=1 > "$out/device-$n/bus"
    start_service $n
done
typeset -A id
for n in a b; do
    for i in {1..40}; do
        id[$n]="$(kde $n '' org.kde.kdeconnect.daemon.selfId 2>/dev/null | tr -dc 0-9A-Za-z_)"
        [[ -n "${id[$n]}" ]] && break; sleep 0.5
    done
done
print "device a is ${id[a]:?}, device b is ${id[b]:?}"
# Paired by giving each the other's certificate, which is what pairing stores: with the two on one machine, a request and its
# answer cross and each side drops the pair again (2026-12-25). / 以互相交換憑證的方式配對，配對所儲存的正是它：兩者在同一台機器上時，要求與回答會交錯，雙方又各自取消配對(2026-12-25)。
sudo pkill -x kdeconnectd; sleep 1
for pair in a:b b:a; do
    n=${pair%:*} peer=${pair#*:}
    pem="$(sed ':a;N;$!ba;s/\n/\\n/g' "$out/device-$peer/config/kdeconnect/certificate.pem")"
    print -r -- "[${id[$peer]}]
certificate=\"$pem\\n\"
name=Device $peer
type=desktop
protocolVersion=8" > "$out/device-$n/config/kdeconnect/trusted_devices"
    on $n kwriteconfig6 --version >/dev/null 2>&1 || true
    start_service $n
done
devices=""
for i in {1..60}; do
    devices="$(kde a '' org.kde.kdeconnect.daemon.deviceNames true true 2>/dev/null)"
    [[ "$devices" == *"${id[b]}"* && "$(kde b '' org.kde.kdeconnect.daemon.deviceNames true true 2>/dev/null)" == *"${id[a]}"* ]] && break
    sleep 0.5
done
print "device a sees $devices"
name="$(print -r -- "$devices" | sed -E "s/.*: '([^']*)'.*/\1/")"

# --------------------------------------------------------------------- P155
link="$(sed -n 's/^# launch-args: -p155 listen //p' "$here/../actions/wsl/P155-launched-by-its-link.actions")"
wrong="$(python3 -I - "$link" <<'P'
import base64, sys
head, payload = sys.argv[1].split("?a=")
data = base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)).replace(b'"int":7', b'"int":8')
print(head + "?a=" + base64.urlsafe_b64encode(data).decode().rstrip("="))
P
)"
export DISPLAY=:155
Xvfb $DISPLAY -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 &
screen=$!
for i in {1..60}; do xprop -root >/dev/null 2>&1 && break; sleep 0.25; done
openbox >/dev/null 2>&1 &
for i in {1..60}; do xprop -root _NET_SUPPORTING_WM_CHECK | grep -q 'window id' && break; sleep 0.5; done

listen() { # run: P155 on device b, waiting / 裝置 b 上等待中的 P155
    mkdir -p "$out/$1"
    on b env SCUI_DEBUG_EVENTS_DIR="$out/$1" GDK_BACKEND=x11 timeout 40 "$app" -p155 listen \
        -actionfile "$here/../actions/wsl/P155-advertise-and-continue.actions" > "$out/$1.log" 2>&1 &  # opens at (32, 32) / 開在 (32, 32)
    for i in {1..100}; do grep -qa 'P155 LISTENING' "$out/$1.log" && break; sleep 0.2; done
    sleep 1
}
verdict() { # run
    for i in {1..${2:-60}}; do grep -qaE '^P155 (PASS|FAIL)' "$out/$1.log" && break; sleep 0.5; done
    grep -aE '^P155 ' "$out/$1.log"
}
close_app() { sudo pkill -x P155; sleep 1; }

print "== 1. page 7, sent from the share sheet of device a"
listen received
mkdir -p "$out/sender"
on a env SCUI_DEBUG_EVENTS_DIR="$out/sender" GDK_BACKEND=x11 timeout 40 "$app" -p155 share \
    -actionfile "$here/../actions/wsl/P155-advertise-and-continue.actions" > "$out/sender.log" 2>&1 &
for i in {1..100}; do grep -qa 'P155 sheet up\|P155 FAIL' "$out/sender.log" && break; sleep 0.2; done
sleep 1
import -window root "$out/share-sheet.png"
expect "the sheet lists the other device" "$out/sender.log" "sheet up: \[\"Copy\", .*\"Send to $name\""
xdotool search --name '^Share$' windowactivate --sync
targets="$(grep -a 'sheet up' "$out/sender.log" | grep -oE '"[^"]*"' | grep -n "Send to $name" | cut -d: -f1)"
for ((i = 1; i < ${targets:-1}; i++)); do xdotool key Tab; sleep 0.1; done
xdotool key Return
verdict received
import -window root "$out/received.png"
for i in {1..20}; do grep -qa 'P155 SHARED' "$out/sender.log" && break; sleep 0.5; done
grep -a '^P155 ' "$out/sender.log"
expect "the sheet ended with the device" "$out/sender.log" "P155 SHARED completed\(target: Optional\(\"$name\"\)\)"
expect "device b goes on with page 7" "$out/received.log" 'P155 PASS \(continued from outside'
print "== 4. the status on device a"
expect "the status names the device" "$out/sender.log" "page 7: sent by the user to $name -- KDE Connect"
close_app

print "== 2. page 8"
listen page8
kde a "/devices/${id[b]}/share" org.kde.kdeconnect.device.share.shareUrl "$wrong"
verdict page8
expect "page 8 is not page 7" "$out/page8.log" 'P155 FAIL \(from outside: .*page is 8'
close_app

print "== 3. a link that is no activity"
listen other
kde a "/devices/${id[b]}/share" org.kde.kdeconnect.device.share.shareUrl "scui-testapp://something-else"
sleep 5
if grep -qaE '^P155 (PASS|FAIL)' "$out/other.log"; then
    print "::error::P155 took it for an activity"; failures=$((failures + 1)); grep -a '^P155' "$out/other.log"
else print "ok: P155 still waits"; fi
close_app
sudo pkill -x kdeconnectd

print "== 5. gio open, with the app not running"
mkdir -p "$out/data/applications" "$out/opened"
{
    print '[Desktop Entry]'
    print 'Type=Application'
    print 'Name=P155'
    print "Exec=env SCUI_DEBUG_EVENTS_DIR=$out/opened GDK_BACKEND=x11 $app -p155 listen %u"
    print 'MimeType=x-scheme-handler/scui-testapp;'
} > "$out/data/applications/p155.desktop"
update-desktop-database "$out/data/applications"
XDG_DATA_HOME="$out/data" dbus-run-session -- sh -c 'gio open "$1"; sleep 15' sh "$link" > "$out/opened.log" 2>&1
cat "$out/opened/p155-debug-events.log"
expect "the link starts the app with the activity" "$out/opened/p155-debug-events.log" 'P155 PASS \(continued from outside'
close_app
kill $screen 2>/dev/null
rm -rf "$out"/device-*/config/kdeconnect  # its private keys / 其中的私鑰
exit $(( failures > 0 ))
