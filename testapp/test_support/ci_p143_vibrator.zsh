#!/usr/bin/env zsh
# P143 on Linux with a vibrator. The sweep's machine has none, so its row proves only "unavailable".
# This makes one with /dev/uinput and runs P143 three times:
#   1. a vibrator the app may not open: must FAIL, naming the permission -- the check can fail, and
#      "no permission" is not reported as "no hardware"
#   2. the same vibrator, readable: must PASS as played, through the kernel's force feedback
#   3. with feedbackd running: must PASS as played, through org.sigxcpu.Feedback
# Needs sudo, cc, Xvfb, openbox and feedbackd; run under with_secret_service.zsh for a session bus.
#   zsh testapp/test_support/ci_p143_vibrator.zsh testapp/output/P143 OUTPUT_DIR
#
# 在 Linux 上以震動器執行 P143。sweep 的機器沒有震動器，那一列只能證明「unavailable」。本腳本以 /dev/uinput 建立一個，並執行 P143
# 三次:1. app 無權開啟的震動器：必須 FAIL 並指名權限——證明檢查會失敗，且「沒有權限」不會被報成「沒有硬體」。2. 同一個震動器、可讀寫：必須
# 以 played PASS,經由核心的 force feedback。3. feedbackd 執行中：必須以 played PASS,經由 org.sigxcpu.Feedback。
set -uo pipefail
app="${1:A}" out="${2:A}" here="${0:A:h}"
mkdir -p "$out"
failures=0

run_app() { # name, arguments...
    local name=$1; shift
    mkdir -p "$out/$name"
    SCUI_DEBUG_EVENTS_DIR="$out/$name" GDK_BACKEND=x11 timeout 25 \
        xvfb-run --auto-servernum -s "-screen 0 1280x800x24" "$app" "$@" \
        -actionfile "$here/../actions/wsl/P143-feedback.actions" > "$out/$name.log" 2>&1  # an action-file run opens at (32, 32) / 動作檔執行會開在 (32, 32)
    grep -aE '^P143 (PASS|FAIL|hardware)' "$out/$name.log"
}
expect() { # name, pattern
    if grep -qaE -- "$2" "$out/$1"; then
        print "ok: $1 has: $2"
    else
        print "::error::$1 lacks: $2"; failures=$((failures + 1))
        tail -40 "$out/$1"
    fi
}

sudo modprobe uinput || print "modprobe uinput: exit $?"
[[ -e /dev/uinput ]] || { print "::error::no /dev/uinput on $(uname -r)"; exit 1; }
cc -O1 -o "$out/uinput_vibrator" "$here/uinput_vibrator.c" || exit 1
sudo "$out/uinput_vibrator" > "$out/vibrator.log" 2>&1 &
for i in {1..50}; do grep -q '^ready' "$out/vibrator.log" && break; sleep 0.1; done
expect vibrator.log '^ready input'
sleep 1
node=/dev/input/$(cd /sys/class/input/$(sed -n 's/^ready //p' "$out/vibrator.log") && print -r -- event*)
ls -l "$node"

print "== 1. no permission"
sudo chmod 0600 "$node"
run_app no-permission -p143 played
expect no-permission.log "P143 FAIL .*$node: Permission denied"

print "== 2. the kernel's force feedback"
sudo chmod 0666 "$node"
run_app evdev -p143 played
expect evdev.log 'P143 PASS \(16 feedbacks played\)'
expect evdev.log 'took the FF_RUMBLE effect'
expect vibrator.log '^upload type 0x50 strong [1-9]'
expect vibrator.log '^play [0-9]+ value 1'

print "== 3. feedbackd"
if command -v feedbackd >/dev/null || [[ -x /usr/libexec/feedbackd ]]; then
    print 'SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="P143 vibrator", ENV{FEEDBACKD_TYPE}="vibra", MODE="0666"' |
        sudo tee /etc/udev/rules.d/99-p143.rules >/dev/null
    sudo udevadm control --reload && sudo udevadm trigger --action=change "/sys/class/input/${node:t}" && sudo udevadm settle
    udevadm info "$node" | grep -E 'FEEDBACKD|ID_INPUT'
    # The first run started feedbackd before the rule existed; a new one finds the vibrator.
    # 第一次執行時在規則存在之前就啟動了 feedbackd;新的 feedbackd 會找到震動器。
    pkill -x feedbackd; sleep 1
    run_app feedbackd -p143 played
    expect feedbackd.log 'P143 PASS \(16 feedbacks played\)'
    expect feedbackd.log 'feedbackd: true'
else
    print "::error::feedbackd is not installed"; failures=$((failures + 1))
fi

sudo pkill -f "$out/uinput_vibrator"
exit $(( failures > 0 ))
