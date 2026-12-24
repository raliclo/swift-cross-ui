#!/usr/bin/env zsh
# P149 and P150 on Linux with a choice made in the picker. The sweep only opens and closes them. Everything
# chosen is made here: three images, and invented contacts from p150_contacts.vcf. For CI only.
#   zsh testapp/test_support/ci_p149_p150_linux.zsh OUTPUT_DIR photos       GTK's own dialog
#   zsh testapp/test_support/ci_p149_p150_linux.zsh OUTPUT_DIR portal       the desktop portal's
#   zsh testapp/test_support/ci_p149_p150_linux.zsh OUTPUT_DIR vcard        P150 without an address book service
#   zsh testapp/test_support/ci_p149_p150_linux.zsh OUTPUT_DIR contacts     P150 with Evolution Data Server
# Each is a step of its own in ci.yml, because the portal and the server are installed in between.
#
# 在 Linux 上於選擇器中真的做出選擇的 P149 與 P150;sweep 只開啟並關閉它們。被選擇的一切都在這裡產生：三張圖片，以及 p150_contacts.vcf 中
# 虛構的聯絡人。僅供 CI 使用。ci.yml 中各為一個步驟，因為其間會安裝 portal 與 server。
set -uo pipefail
[[ "${CI:-}" == true ]] || { print -u2 "for CI only"; exit 2; }
here="${0:A:h}" out="${1:A}" part="$2"
if [[ "${3:-}" != --inside ]]; then
    mkdir -p "$out"
    export XDG_CONFIG_HOME="$out/config" XDG_DATA_HOME="$out/data" XDG_CACHE_HOME="$out/cache"
    mkdir -p "$XDG_CONFIG_HOME/xdg-desktop-portal" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$out/Pictures"
    print "XDG_PICTURES_DIR=\"$out/Pictures\"" > "$XDG_CONFIG_HOME/user-dirs.dirs"
    print '[preferred]\ndefault=gtk' > "$XDG_CONFIG_HOME/xdg-desktop-portal/portals.conf"
    python3 -I "$here/make_p149_photos.py" "$out/Pictures"
    print 'not a photo' > "$out/Pictures/note.txt"
    # The home folder of the vcard part: where the dialog starts, with these two in it.
    # vcard 部分的家目錄：對話框從這裡開始，裡面有這兩個檔案。
    mkdir -p "$out/home"
    print 'no contact' > "$out/home/empty.vcf"
    cp "$here/p150_contacts.vcf" "$out/home/people.vcf"
    exec dbus-run-session -- xvfb-run --auto-servernum -s "-screen 0 1280x800x24" \
        zsh "${0:A}" "$out" "$part" --inside
fi
export GDK_BACKEND=x11
openbox >/dev/null 2>&1 &
for i in {1..60}; do xprop -root _NET_SUPPORTING_WM_CHECK | grep -q 'window id' && break; sleep 0.5; done
dbus-update-activation-environment DISPLAY XAUTHORITY XDG_CONFIG_HOME XDG_DATA_HOME >/dev/null 2>&1

failures=0
expect() { # name, pattern
    if grep -qaE -- "$2" "$out/$1.log"; then print "ok: $1 has: $2"; else
        print "::error::$1 lacks: $2"; failures=$((failures + 1)); tail -20 "$out/$1.log"
    fi
}
keys() { local key; for key in "$@"; do xdotool key --clearmodifiers "$key"; sleep 0.4; done; }
# The nth file, by name, of the folder the dialog starts in: GTK's own dialog puts the focus above the list
# and the portal's (GTK 3) in it. / 對話框起始資料夾中依名稱排序的第 n 個檔案:GTK 自己的對話框把焦點放在清單之上,portal 的(GTK 3)則在清單中。
nth() { [[ "$part" == portal ]] || keys Tab; keys Home; repeat $(( $1 - 1 )) keys Down; keys Return; }
all() { [[ "$part" == portal ]] || keys Tab; keys Home ctrl+a; import -window root "$out/$1.png"; keys Return; }
# name, app, its steps, then what to do for each picker. / 名稱、app、它的步驟，然後是對每個選擇器要做的事。
run_app() {
    local name=$1 app=$2 steps=$3 number=0 action i; shift 3
    local log="$out/$name.log"
    mkdir -p "$out/$name"
    print "== $name: $steps"
    SCUI_DEBUG_EVENTS_DIR="$out/$name" timeout 150 "$here/../output/$app" -${app:l} "$steps" \
        -actionfile "$here/../actions/wsl/$app-2-hold.actions" > "$log" 2>&1 &  # opens at (32, 32) / 開在 (32, 32)
    for action in "$@"; do
        number=$((number + 1))
        for i in {1..300}; do grep -qaE "$app (ASKING $number|PASS|FAIL)" "$log" && break; sleep 0.1; done
        sleep 1.5
        import -window root "$out/$name-$number.png"
        eval "$action"
    done
    for i in {1..300}; do grep -qaE "$app (PASS|FAIL)" "$log" && break; sleep 0.1; done
    import -window root "$out/$name-end.png"
    pkill -x "$app"
    grep -aE "^$app " "$log"
}
orange=640x480 teal=800x600 large=4000x3000
aurelia=Aurelia_Testperson/15550100/aurelia@example.com
bartolo=Bartolo_Testperson/15550101/bartolo@example.com

case "$part" in
    photos|portal)
        run_app "$part-choose" P149 "one=$orange,one=$large,cancelled" \
            "nth 2" "nth 1" "keys Escape"
        expect "$part-choose" 'P149 PASS'
        # All of the folder: the three photos and not the text file, which the filter hides.
        # 整個資料夾：三張照片，而不包括被過濾器隱藏的文字檔。
        run_app "$part-several" P149 "several=$orange+$teal+$large" \
            "all $part-several-all"
        expect "$part-several" 'P149 PASS'
        [[ "$part" == portal ]] && expect portal-choose 'ASKING 1 .*portal'
        # Three where two are allowed: refused, and then closed by hand. / 只允許兩張卻選了三張：被拒絕，然後以手動關閉。
        run_app "$part-too-many" P149 "two" \
            "all $part-too-many-all; sleep 1.5; import -window root '$out/$part-too-many-refused.png'; keys Return; sleep 1.5; keys Escape"
        expect "$part-too-many" 'P149 PASS'
        # The check can fail: the wrong photo. / 檢查可以失敗：錯的照片。
        run_app "$part-wrong" P149 "one=$teal" "nth 2"
        expect "$part-wrong" 'P149 FAIL .*640x480'
        ;;
    vcard)
        export HOME="$out/home"
        run_app vcard P150 "one=$aurelia,failed,cancelled" \
            "nth 2; sleep 1.5; import -window root '$out/vcard-list.png'; xdotool type Aurelia; sleep 1; keys Return Return" \
            "nth 1" "keys Escape"
        expect vcard 'P150 PASS'
        expect vcard 'ASKING 1 .*libebook'
        ;;
    contacts)
        python3 -I "$here/p150_eds.py" "$here/p150_contacts.vcf" || failures=$((failures + 1))
        run_app contacts P150 "one=$aurelia,several=$aurelia+$bartolo,emails=Cosima_Testperson//cosima@example.com,cancelled" \
            "xdotool type Aurelia; sleep 1; keys Return Return" \
            "xdotool type Aurelia; sleep 1; keys Return ctrl+a; xdotool type Bartolo; sleep 1; import -window root '$out/contacts-both.png'; keys Return Return" \
            "xdotool type Cosima; sleep 1; keys Return Return" "keys Escape"
        expect contacts 'P150 PASS'
        expect contacts 'ASKING 1 .*Evolution Data Server'
        run_app contacts-wrong P150 "one=$aurelia" "xdotool type Bartolo; sleep 1; keys Return Return"
        expect contacts-wrong 'P150 FAIL .*Bartolo'
        ;;
    *) print -u2 "photos, portal, vcard or contacts"; exit 64 ;;
esac
exit $(( failures > 0 ))
