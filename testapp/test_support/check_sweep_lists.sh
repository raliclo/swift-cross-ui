#!/usr/bin/env bash
# check_sweep_lists.sh -- every newer test app runs on every platform in CI, with action files.
#
# P139 and P140 were in the desktop SWEEP_APPS lists but not in the iOS and Android matrix `apps:`
# lists, so those jobs were green without ever running them (2026-12-22). For each testapp/Pn.swift
# from P120 on, this fails unless the app is in all five SWEEP_APPS lists, in an iOS and in an
# Android `apps:` list, and has an action file with an `# expect:` line for mac, ios, android, win
# and wsl. Older apps predate the rule. Reads files only; bash 3.2 is enough.
#
# 每支較新的測試 app 都要在 CI 的每個平台上執行，並備有動作檔。P139、P140 曾只列在桌面的 SWEEP_APPS,沒列在 iOS 與
# Android 的 matrix `apps:`,那些工作因此沒跑過它們卻是綠燈(2026-12-22)。對 P120 起的每支 testapp/Pn.swift,只要不在五個
# SWEEP_APPS、iOS 與 Android 各一個 `apps:` 清單裡，或缺 mac、ios、android、win、wsl 任一平台含 `# expect:` 行的動作檔，
# 就失敗。更早的 app 早於這條規則。只讀檔案；bash 3.2 即可。
#
# usage: bash testapp/test_support/check_sweep_lists.sh [ci.yml]   (from the repository root)
set -euo pipefail
yml=${1:-.github/workflows/ci.yml}
first=120
fail=0
problem() { echo "!! $1"; fail=1; }

# The lines of one job, from its "  name:" to the next key at that depth. / 某個工作的各行。
job() { awk -v j="  $1:" '$0 == j {on=1; next} on && /^  [A-Za-z]/ {on=0} on' "$yml"; }
lists() { job "$1" | grep -E "^ +(SWEEP_APPS|apps): .*'P[0-9]+ " | tr -c 'P0-9' ' '; }

count=0
for file in testapp/P*.swift; do
  app=$(basename "$file" .swift)
  number=${app#P}
  case "$number" in ''|*[!0-9]*) continue ;; esac
  [ "$number" -ge "$first" ] || continue
  count=$((count + 1))
  for name in macos macos-gtk linux windows windows-gtk ios android; do
    case " $(lists "$name" | tr '\n' ' ') " in
      *" $app "*) ;;
      *) problem "$app is not in the $name job's app list ($yml)" ;;
    esac
  done
  for platform in mac ios android win wsl; do
    files=$(ls testapp/actions/$platform/"$app"-*.actions 2>/dev/null || true)
    if [ -z "$files" ]; then
      problem "$app has no action file in testapp/actions/$platform"
    elif ! grep -q '^# expect:' $files; then
      problem "$app: no '# expect:' line in its testapp/actions/$platform files"
    fi
  done
done
[ "$count" -gt 0 ] || problem "no testapp/P<n>.swift from P$first on was found; run this from the repository root"
[ "$fail" -eq 0 ] && echo "$count apps from P$first on: every platform's list and action files are there"
exit "$fail"
