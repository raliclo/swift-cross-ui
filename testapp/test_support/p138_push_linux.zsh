#!/usr/bin/env zsh
# p138_push_linux.zsh -- P138's push delivery on Linux (GtkBackend): UnifiedPush over D-Bus,
# with KUnifiedPush as the distributor and ntfy.sh as its push server.
#
#   dbus-run-session -- zsh testapp/test_support/p138_push_linux.zsh [P138 binary]
#       (under an X display: CI wraps it in xvfb-run; default binary testapp/output/P138)
#   zsh testapp/test_support/p138_push_linux.zsh --help
#
# Steps: start openbox (so P138's window is the active one, and a push goes to
# .onRemoteNotification rather than to a GNotification), configure and start
# kunifiedpush-distributor on this session bus, launch P138, which registers with it
# (Distributor2.Register; the endpoint arrives through Connector NewEndpoint), wait
# WITHOUT sending and require "received 0" -- the check seen to fail when no push comes --
# then POST a push to the endpoint P138 logged, and require
# "received 1: P138 title|P138 body|p138=ci". Exit 0 on a pass.
#
# P138 在 Linux(GtkBackend)上的推播送達：經 D-Bus 的 UnifiedPush,KUnifiedPush 為 distributor、ntfy.sh 為其推播伺服器。
# 步驟：啟動 openbox(讓 P138 的視窗是作用中視窗，推播送到 .onRemoteNotification 而非 GNotification)、在此 session bus 上設定並
# 啟動 kunifiedpush-distributor、啟動 P138 向它註冊(Distributor2.Register;端點經 Connector NewEndpoint 送來)、先「不送」等待並
# 要求「received 0」(沒有推播時檢查會失敗),再 POST 一則推播到 P138 記下的端點，要求「received 1: P138 title|P138 body|p138=ci」。
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,15p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
testapp="${script_path:h:h}"
app="${1:-$testapp/output/P138}"
out="$testapp/output"
events="$out/p138-linux-events"
log="$events/p138-debug-events.log"
mkdir -p "$events"
rm -f "$log"
[[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]] || { print -r -- "linux: FAIL -- no session bus (run under dbus-run-session)"; exit 1; }
[[ -x "$app" ]] || { print -r -- "linux: FAIL -- $app is not built"; exit 1; }

pids=()
cleanup() { for p in "${pids[@]}"; do kill "$p" 2>/dev/null || true; done }
trap cleanup EXIT

fail() {
    print -r -- "linux: FAIL -- $1"
    for f in "$log" "$out/p138-linux-stdout.log" "$out/p138-linux-distributor.log"; do
        print -r -- "---- $f"
        tail -40 "$f" 2>/dev/null || print "(none)"
    done
    import -window root "$out/p138-linux-fail-$(date +%Y%m%d-%H%M%S).png" 2>/dev/null || true
    exit 1
}
wait_for() { # file pattern seconds
    local i
    for i in {1..$3}; do
        grep -aEq -- "$2" "$1" 2>/dev/null && return 0
        sleep 1
    done
    return 1
}

openbox >/dev/null 2>&1 &
pids+=($!)
for i in {1..60}; do
    xprop -root _NET_SUPPORTING_WM_CHECK 2>/dev/null | grep -q "window id" && break
    sleep 0.5
done

# KUnifiedPush reads its push provider from QSettings (organization KDE, application
# kunifiedpush-distributor). / KUnifiedPush 由 QSettings 讀取推播服務設定。
distributor=""
for candidate in /usr/bin/kunifiedpush-distributor /usr/libexec/kunifiedpush-distributor \
    /usr/lib/x86_64-linux-gnu/libexec/kunifiedpush-distributor; do
    [[ -x "$candidate" ]] && { distributor="$candidate"; break; }
done
[[ -n "$distributor" ]] || distributor="$(dpkg -L kunifiedpush 2>/dev/null | grep -m1 '/kunifiedpush-distributor$' || true)"
[[ -x "$distributor" ]] || fail "kunifiedpush-distributor is not installed"
mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/KDE"
print -rl -- '[PushProvider]' 'Type=Ntfy' '' '[Ntfy]' "Url=${P138_NTFY_URL:-https://ntfy.sh}" \
    >"${XDG_CONFIG_HOME:-$HOME/.config}/KDE/kunifiedpush-distributor.conf"
QT_QPA_PLATFORM=offscreen QT_LOGGING_RULES='org.kde.kunifiedpush*=true' \
    "$distributor" >"$out/p138-linux-distributor.log" 2>&1 &
pids+=($!)
for i in {1..60}; do
    gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.ListNames 2>/dev/null | grep -q "org.unifiedpush.Distributor" && break
    sleep 0.5
done
gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.ListNames | grep -o "org.unifiedpush.Distributor[.A-Za-z0-9_]*" \
    | sed 's/^/linux: distributor on the bus: /' || fail "no UnifiedPush distributor appeared on the session bus"

GDK_BACKEND=x11 SCUI_DEBUG_EVENTS_DIR="$events" "$app" >"$out/p138-linux-stdout.log" 2>&1 &
pids+=($!)
wait_for "$log" 'RENDER COMPLETE' 60 || fail "P138 never rendered"
wait_for "$log" 'P138 (PASS|FAIL)' 100 || fail "registration never answered"
grep -a 'register failed\|token \|P138 PASS\|P138 FAIL' "$log" | sed 's/^/linux: /'
endpoint="$(grep -ao 'token unifiedPush [^ ]*' "$log" | head -1 | awk '{print $3}')"
[[ "$endpoint" == http* ]] || fail "no UnifiedPush endpoint (the distributor did not answer with one)"

# Negative control. / 負向對照。
sleep 5
if grep -aq 'received 1:' "$log"; then fail "a push arrived before one was sent"; fi
print -r -- "linux: negative control -- nothing sent, received 0 (the check fails without a push)"

# ntfy answers 507 (error 50701) to a UnifiedPush topic until the distributor's subscription is
# live, so retry for up to 90 s. / ntfy 在 distributor 的訂閱生效前對 UnifiedPush topic 回 507(50701),最多重試 90 秒。
for attempt in {1..18}; do
    code=$(curl -sS -o "$out/p138-linux-post.txt" -w '%{http_code}' -X POST \
        --data-binary '{"title":"P138 title","body":"P138 body","p138":"ci"}' "$endpoint" || echo 000)
    print -r -- "linux: POST attempt $attempt -> HTTP $code $(head -c 200 "$out/p138-linux-post.txt" 2>/dev/null)"
    [[ "$code" == 2* ]] && break
    sleep 5
done
[[ "$code" == 2* ]] || fail "the push server did not accept the push (HTTP $code)"
wait_for "$log" 'received 1:' 30 || fail "the push POSTed to $endpoint did not reach .onRemoteNotification"
got="$(grep -ao 'received 1: [^(]*' "$log" | head -1 | sed 's/ *$//')"
if [[ "$got" == "received 1: P138 title|P138 body|p138=ci" ]]; then
    print -r -- "linux: PASS -- $got"
    exit 0
fi
fail "got \"$got\""
