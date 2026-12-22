#!/usr/bin/env zsh
# The targets of GtkBackend's own share sheet on Linux, chosen for real. The sweep only opens and
# closes the sheet, on a machine where nothing handles the items. This registers a stand-in
# application for text files and mailto: that writes what it is handed to a file, so nothing is sent:
#   1. choose Copy: the file must be on the clipboard as text/uri-list
#   2. choose the application: it must be handed the shared file's URI
# and photographs the sheet. Needs xvfb-run, openbox, xdotool, xclip, ImageMagick and
# desktop-file-utils.
#   zsh testapp/test_support/ci_p144_targets.zsh testapp/output/P144 OUTPUT_DIR
#
# GtkBackend 自己的 Linux 分享表單中的目標，真的去選。sweep 只在沒有東西會處理這些項目的機器上開啟並關閉表單。這裡為文字檔與
# mailto: 登記一個替身 app,它只把收到的東西寫進檔案，所以什麼都不會送出:1. 選 Copy:檔案必須以 text/uri-list 出現在剪貼簿。
# 2. 選該 app:它必須收到所分享檔案的 URI。並拍下表單。
set -uo pipefail
if [[ "${1:-}" != --inside ]]; then
    exec xvfb-run --auto-servernum -s "-screen 0 1280x800x24" zsh "${0:A}" --inside "$@"
fi
app="${2:A}" out="${3:A}" here="${0:A:h}"
mkdir -p "$out/data/applications"
export XDG_DATA_HOME="$out/data"
{
    print '[Desktop Entry]'
    print 'Type=Application'
    print 'Name=P144 Probe'
    print "Exec=$out/probe.sh %U"
    print 'MimeType=text/plain;x-scheme-handler/https;x-scheme-handler/mailto;'
} > "$out/data/applications/p144-probe.desktop"
{ print '#!/bin/sh'; print "printf '%s\\n' \"\$@\" >> '$out/handed.txt'"; } > "$out/probe.sh"
chmod +x "$out/probe.sh"
update-desktop-database "$out/data/applications"
openbox >/dev/null 2>&1 &
for i in {1..60}; do xprop -root _NET_SUPPORTING_WM_CHECK | grep -q 'window id' && break; sleep 0.5; done

failures=0
expect() { # what, file, pattern
    if grep -qaE -- "$3" "$2"; then print "ok: $1"; else
        print "::error::$1: $2 lacks $3"; failures=$((failures + 1)); tail -20 "$2"
    fi
}
choose() { # name, how many Tabs to the button
    local log="$out/$1.log"
    mkdir -p "$out/$1"
    SCUI_DEBUG_EVENTS_DIR="$out/$1" GDK_BACKEND=x11 timeout 20 "$app" -p144 hold \
        -actionfile "$here/../actions/wsl/P144-2-hold.actions" > "$log" 2>&1 &  # opens at (32, 32) / 開在 (32, 32)
    app_pid=$!
    for i in {1..150}; do grep -qa 'P144 PASS (held)\|P144 FAIL' "$log" && break; sleep 0.1; done
    sleep 1
    import -window root "$out/$1.png"
    xdotool search --name '^Share$' windowactivate --sync
    for ((i = 0; i < $2; i++)); do xdotool key Tab; sleep 0.1; done
    xdotool key Return
    sleep 2
    grep -a '^P144' "$log"
}

print "== 1. Copy"
choose copy 0
expect "Copy ended as completed" "$out/copy.log" 'held file ended: success.*completed\(target: Optional\("Copy"\)\)'
expect "every target is listed" "$out/copy.log" 'targets \["Copy", "P144 Probe"\]'
timeout 5 xclip -selection clipboard -o -t text/uri-list > "$out/clipboard.txt"
expect "the file is on the clipboard" "$out/clipboard.txt" '^file:///.*p144-note\.txt'
wait $app_pid

print "== 2. the application"
choose application 1
expect "the application ended as completed" "$out/application.log" 'held file ended: success.*completed\(target: Optional\("P144 Probe"\)\)'
expect "the application was handed the file" "$out/handed.txt" 'p144-note\.txt'
cat "$out/handed.txt"
exit $(( failures > 0 ))
