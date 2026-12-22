#!/usr/bin/env zsh
# P147 on Linux with a real GeoClue, whose static source reads /etc/geolocation, and with a portal.
# The sweep's machine has no GeoClue, so its row proves "unavailable". Here:
#   1. GeoClue forbids the app: .notAuthorized(.denied), not "unavailable"
#   2. it allows the app and the route is moved: P147 passes; afterwards nobody uses GeoClue
#   3. nothing is moved: the same run must FAIL, so a pass means the locations came through
#   4. a desktop portal (a stand-in, p147_portal.py): the same, as in Flatpak
#   5. the portal's user says no: .notAuthorized(.denied)
# Changes /etc/geoclue and /etc/geolocation; for CI only. Run on a session bus.
#   dbus-run-session -- zsh testapp/test_support/ci_p147_linux.zsh testapp/output/P147 OUTPUT_DIR
#
# 在 Linux 上以真正的 GeoClue(其 static source 讀取 /etc/geolocation)與 portal 執行 P147。sweep 的機器沒有 GeoClue,那一列證明
# 「unavailable」。這裡：1. GeoClue 禁止此 app:.notAuthorized(.denied),不是 unavailable。2. 允許此 app 並移動路線:P147 通過，之後沒有人使用
# GeoClue。3. 不移動任何東西：同樣的執行必須 FAIL,所以通過就表示位置真的送達。4. 桌面 portal(替身,p147_portal.py):同上，如同在 Flatpak 中。
# 5. portal 的使用者拒絕:.notAuthorized(.denied)。會修改 /etc/geoclue 與 /etc/geolocation;僅供 CI 使用。
set -uo pipefail
app="${1:A}" out="${2:A}" here="${0:A:h}"
mkdir -p "$out"
failures=0

run_app() { # name, mode, seconds
    mkdir -p "$out/$1"
    SCUI_DEBUG_EVENTS_DIR="$out/$1" GDK_BACKEND=x11 timeout "$3" \
        xvfb-run --auto-servernum -s "-screen 0 1280x800x24" "$app" -p147 "$2" \
        -actionfile "$here/../actions/wsl/P147-location.actions" > "$out/$1.log" 2>&1  # opens at (32, 32) / 開在 (32, 32)
    grep -aE '^P147 ' "$out/$1.log" | grep -vE 'P147 (every|far) [0-9]+:'
}
expect() { # file, pattern
    if grep -qaE -- "$2" "$out/$1"; then
        print "ok: $1 has: $2"
    else
        print "::error::$1 lacks: $2"; failures=$((failures + 1))
        tail -40 "$out/$1"
    fi
}
configure() { # allowed?
    sudo tee /etc/geoclue/geoclue.conf >/dev/null <<CONF
[agent]
whitelist=geoclue-demo-agent
[network-nmea]
enable=false
[3g]
enable=false
[cdma]
enable=false
[modem-gps]
enable=false
[wifi]
enable=false
[compass]
enable=false
[static-source]
enable=true
[P147]
allowed=$1
system=$1
users=
CONF
    sudo systemctl restart geoclue; sleep 1
    systemctl is-active geoclue
    [[ -n "${agent_pid:-}" ]] && kill $agent_pid 2>/dev/null
    "$agent" >> "$out/agent.log" 2>&1 &
    agent_pid=$!
    sleep 2
}
# GeoClue's own count of clients, from its log. Its InUse property stayed false all the while (CI run 51181203662).
# GeoClue 自己的 client 數，取自它的 log。它的 InUse 屬性始終是 false(CI run 51181203662)。
clients() { sudo journalctl -u geoclue --no-pager -o cat | grep -a "Number of connected clients" | tail -1; }

# GeoClue answers CreateClient only once the user has an agent ("waiting for agent for user ID", its
# log in CI run 51162092794). A desktop's shell is one; here it is GeoClue's demo agent.
# GeoClue 要在使用者有 agent 之後才回答 CreateClient(CI run 51162092794 中它的 log:「waiting for agent for user ID」)。桌面的 shell
# 就是 agent;這裡用 GeoClue 的 demo agent。
sudo mkdir -p /etc/systemd/system/geoclue.service.d
printf '%s\n' '[Service]' 'Environment=G_MESSAGES_DEBUG=all' | sudo tee /etc/systemd/system/geoclue.service.d/debug.conf >/dev/null
sudo systemctl daemon-reload
agent="$(find /usr/lib /usr/libexec -path "*geoclue*" -name agent -type f | head -1)"
print "agent: $agent"

dpkg -l geoclue-2.0 | tail -1
printf '%s\n' 51.50800 -0.12800 15 5 | sudo tee /etc/geolocation >/dev/null

print "== 1. GeoClue says no"
configure false
run_app refused refused 40
expect refused.log 'P147 PASS \(refused\)'
expect refused.log 'GeoClue: Client.Start -> .*AccessDenied'

print "== 2. the route"
configure true
zsh "$here/p147_route.zsh" linux > "$out/route-linux.log" 2>&1 &
mover=$!
# Who uses GeoClue, once a second, beside the app's own words. / 每秒記錄誰在使用 GeoClue,與 app 自己的說法並列。
( while sleep 1; do print "$(date +%T) $(clients)"; done ) > "$out/in-use.log" 2>&1 &
watcher=$!
run_app route route 100
expect route.log 'P147 PASS \(route\)'
kill $watcher
expect in-use.log 'clients: 2$'
# The app lives on for most of a minute after its streams were cancelled, so this is not its exit.
# 串流取消後 app 還會存活將近一分鐘，所以這不是因為它結束。
[[ "$(tail -10 "$out/in-use.log" | head -1)" == *"clients: 0" ]] && print "ok: GeoClue has no client left while the app runs" \
    || { print "::error::GeoClue still has a client"; failures=$((failures + 1)); tail -12 "$out/in-use.log"; }

print "== 3. nothing moves"
kill $mover; sleep 1
printf '%s\n' 51.50800 -0.12800 15 5 | sudo tee /etc/geolocation >/dev/null
run_app still route 100
expect still.log 'P147 FAIL .*never went from one end to the other'

sudo journalctl -u geoclue --no-pager -o cat > "$out/geoclue.log"
kill $agent_pid
print "== 4. the portal"
export SCUI_LOCATION_PORTAL=1
python3 "$here/p147_portal.py" 0 > "$out/portal-service.log" 2>&1 &
portal=$!
sleep 1
run_app portal route 100
expect portal.log 'P147 PASS \(route\)'
expect portal-service.log '^CreateSession .*distance-threshold.*500'
expect portal-service.log '^Close '
kill $portal; sleep 1

print "== 5. the portal's user says no"
python3 "$here/p147_portal.py" 1 > "$out/portal-refused-service.log" 2>&1 &
portal=$!
sleep 1
run_app portal-refused refused 40
expect portal-refused.log 'P147 PASS \(refused\)'
expect portal-refused.log 'xdg-desktop-portal: Location.Start -> Response 1'
kill $portal

exit $(( failures > 0 ))
