#!/usr/bin/env zsh
# P161 with Orca running: what does Orca SAY when a rotor action moves it? P161 itself reads the AT-SPI tree, which tells
# where the focus is, not that a screen reader followed. Orca writes what it speaks to its debug file; no sound is needed.
#
#   xvfb-run ... dbus-run-session -- zsh testapp/test_support/p161_orca.zsh testapp/output/P161
#
# Passes when Orca spoke "Message 1", "Message 3" and, after "Flagged: previous", "Message 1" again.
#
# 在 Orca 執行時跑 P161:rotor 動作移動 Orca 時，它**說了**什麼？P161 自己讀的是 AT-SPI 樹，那只說明焦點在哪裡，不代表螢幕閱讀器跟了過去。Orca 會把所說的內容寫進 debug 檔，因此不需要聲音。
# Orca 依序說出「Message 1」、「Message 3」,並在「Flagged: previous」之後再說一次「Message 1」時通過。
set -uo pipefail
if [[ "${1:-}" == (--help|-h|) ]]; then sed -n '2,11p' "${0:A}" | sed 's/^# \{0,1\}//'; exit 0; fi
app="${1:A}" testapp="${0:A:h:h}"
log="$testapp/output/p161-orca.log" events="$testapp/output/p161-orca-events"
mkdir -p "$events"
gsettings set org.gnome.desktop.a11y.applications screen-reader-enabled true || true
openbox > /dev/null 2>&1 &
sleep 2
orca --version
# Line by line: Orca buffers its debug file, and stopping it loses the end. / 逐行寫入:Orca 會緩衝 debug 檔，停止它時會遺失結尾。
python3 -c '
import builtins, runpy, sys
log, plain = sys.argv[1], builtins.open
def lined(file, mode="r", buffering=-1, *rest, **named):
    return plain(file, mode, 1 if file == log else buffering, *rest, **named)
builtins.open = lined
sys.argv = ["/usr/bin/orca", "--replace", "--debug-file=" + log]
runpy.run_path("/usr/bin/orca", run_name="__main__")
' "$log" > "$testapp/output/p161-orca-stdout.log" 2>&1 &
orca=$!
for i in {1..40}; do [ -s "$log" ] && break; sleep 0.5; done
sleep 5
SCUI_DEBUG_EVENTS_DIR="$events" "$app" --debug -actionfile "$testapp/actions/wsl/P161-1-tree.actions" > "$testapp/output/p161-orca-app.log" 2>&1 &
pid=$!
for i in {1..80}; do grep -qsE 'P161 (PASS|FAIL)' "$events/p161-debug-events.log" && break; sleep 1; done
sleep 3
kill $pid $orca 2> /dev/null
grep -hE 'P161 (PASS|FAIL|Flagged|the reader)' "$events/p161-debug-events.log"
spoken=("${(@f)$(grep -aE "SPEECH OUTPUT: '" "$log" | sed -E "s/.*SPEECH OUTPUT: '//; s/'.*//")}")
print -r -- "==> Orca said:"; print -rl -- "    "$^spoken
order="$(print -rl -- $spoken | grep -oE '^Message [13]' | uniq | paste -sd, -)"
[[ "$order" == "Message 1,Message 3,Message 1" ]] && { print "==> Orca followed: $order"; exit 0; }
print "!! Orca did not follow: '${order}'"
exit 1
