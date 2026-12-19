#!/usr/bin/env zsh
# Runs a command with a working Secret Service, for SecureStorage on Linux (P136, SecureStorageTests):
#
#   zsh testapp/test_support/with_secret_service.zsh <command> [args...]
#
# A private session bus (dbus-run-session) with gnome-keyring on it, and a probe through secret-tool
# before the command runs, so a keyring that did not come up fails here, named, and not later as a
# P136 failure. Everything lives as long as the command: CI ends a step by killing its orphans
# (run 50421317194 showed dbus-daemon and gnome-keyring-daemon terminated after the step that
# started them), so a daemon started in one step is gone in the next.
#
# **The login collection is written first, unencrypted.** `gnome-keyring-daemon --unlock` on a fresh
# home does not create it: the same run failed with "Object does not exist at path
# /org/freedesktop/secrets/collection/login". A plain-text keyring file (gnome-keyring reads that
# format for keyrings with no password) and the `default` alias pointing at it are what a desktop
# login would have made. Only when there is none: an existing keyring is left alone.
#
# 以可用的 Secret Service 執行一個指令，供 Linux 上的 SecureStorage 使用(P136、SecureStorageTests)。私有的 session bus
# (dbus-run-session)上跑 gnome-keyring,指令執行前先以 secret-tool 探測，keyring 沒起來就在這裡具名失敗。一切與指令同壽：CI 在
# 步驟結束時會殺掉孤兒行程(run 50421317194 中,dbus-daemon 與 gnome-keyring-daemon 在啟動它們的步驟後被終止),所以在一個
# 步驟啟動的 daemon 到下一步就不在了。**先寫入未加密的 login collection。** 在全新的 home 上 `gnome-keyring-daemon --unlock`
# 不會建立它：同一次執行失敗於「Object does not exist at path /org/freedesktop/secrets/collection/login」。純文字 keyring
# 檔(gnome-keyring 對沒有密碼的 keyring 讀這種格式)與指向它的 `default` 別名，就是桌面登入時會建立的東西。只在沒有時寫入。
set -eu
keyrings="${XDG_DATA_HOME:-$HOME/.local/share}/keyrings"
mkdir -p "$keyrings"
if [ ! -e "$keyrings/login.keyring" ] && [ ! -e "$keyrings/default" ]; then
    printf "%s\n" "[keyring]" "display-name=login" "ctime=0" "mtime=0" "lock-on-idle=false" "lock-after=false" \
        > "$keyrings/login.keyring"
    printf "%s\n" login > "$keyrings/default"
fi
exec dbus-run-session -- zsh -c '
    set -eu
    printf %s "" | gnome-keyring-daemon --unlock --components=secrets > /dev/null
    printf %s ci-probe | secret-tool store --label="CI probe" scui-ci probe
    if [ "$(secret-tool lookup scui-ci probe)" != ci-probe ]; then
        printf "%s\n" "!! the Secret Service did not keep the probe" >&2
        exit 1
    fi
    secret-tool clear scui-ci probe
    printf "%s\n" "==> Secret Service: gnome-keyring on $DBUS_SESSION_BUS_ADDRESS"
    exec "$@"' with_secret_service "$@"
