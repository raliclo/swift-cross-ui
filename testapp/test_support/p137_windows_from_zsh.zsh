#!/usr/bin/env zsh
# p137_windows_from_zsh.zsh -- P137-WinUI.exe launched from zsh, as the sweep launches it, in
# variants that separate what differs between the sweep (Setting ELEMENT_NOT_FOUND, toast never
# in the history) and PowerShell's Start-Process (Setting 0, P137 PASS; CI run 50987665512).
# Log only: prints each variant's verdict and AUMID probe, and the environment names that
# PowerShell has and zsh does not, and the other way round.
#
# 以 sweep 的方式由 zsh 啟動 P137-WinUI.exe,分成數種變體，分辨 sweep(Setting 回 ELEMENT_NOT_FOUND、toast 從未進歷程)與
# PowerShell 的 Start-Process(Setting 0、P137 PASS;CI run 50987665512)之間的差異。只記錄。
set -u
script_dir="${0:A:h}"
out_dir="${script_dir:h}/output"
exe=P137-WinUI.exe
[ -f "$out_dir/$exe" ] || { print -r -- "no $out_dir/$exe"; exit 0; }
action_file="$(cygpath -m "${script_dir:h}/actions/win/P137-notification.actions")"

run_variant() {
    local name="$1"; shift
    local dir="${RUNNER_TEMP:-/tmp}/p137-zsh-$name"
    mkdir -p "$dir"
    print -r -- "--- P137 from zsh: $name"
    ( cd "$out_dir" && "$@" > "$dir/stdout.txt" 2>&1 & echo $! > "$dir/pid" )
    sleep 35
    taskkill.exe //F //IM "$exe" > /dev/null 2>&1
    grep -aE "P137 (status|authorization|PASS|FAIL|delivered)|AUMID probe" "$dir/stdout.txt" | sed 's/^/    /'
}

events="$(cygpath -m "${RUNNER_TEMP:-/tmp}")"
run_variant plain env SCUI_DEBUG_EVENTS_DIR="$events" "./$exe"
run_variant sweep-arguments env SCUI_DEBUG_EVENTS_DIR="$events" SCUI_GTK_COLOR_SCHEME=dark \
    "./$exe" -actionfile "$action_file" --simulate-notification-response=p137-reminder --simulate-notification-delay=3
run_variant through-cmd-start cmd.exe //c start "" //wait "$exe"
run_variant through-powershell powershell.exe -NoProfile -Command \
    "Start-Process -FilePath .\\$exe -Wait"

print -r -- "--- environment names in PowerShell and not in zsh"
powershell.exe -NoProfile -Command 'Get-ChildItem env: | ForEach-Object { $_.Name.ToUpper() }' | tr -d '\r' | sort -u > "${RUNNER_TEMP:-/tmp}/env-ps.txt"
env | sed 's/=.*//' | tr 'a-z' 'A-Z' | sort -u > "${RUNNER_TEMP:-/tmp}/env-zsh.txt"
comm -23 "${RUNNER_TEMP:-/tmp}/env-ps.txt" "${RUNNER_TEMP:-/tmp}/env-zsh.txt" | sed 's/^/    /'
print -r -- "--- environment names in zsh and not in PowerShell"
comm -13 "${RUNNER_TEMP:-/tmp}/env-ps.txt" "${RUNNER_TEMP:-/tmp}/env-zsh.txt" | sed 's/^/    /'
exit 0
