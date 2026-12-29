#!/usr/bin/env bash
# check_sweep_lists.sh -- every test app runs on every platform in CI, with action files.
#
# P139 and P140 were once in the desktop lists but not in the iOS and Android ones, so those jobs were
# green without ever running them (2026-12-22); P101 was in the macOS and iOS lists with no action file
# there (2026-12-23). CI now finds the apps by their files (ci_plan.py) and runs them in groups of ten,
# so for each testapp/Pn.swift this fails unless
#   - it has an action file for mac, ios, android, win and wsl (from P120 on with an `# expect:` line);
#   - its group of ten has a step, by name and by command, in each of the six jobs that name them;
#   - ci_plan.py --apps all gives it to every platform's job, except the exemptions it prints.
# Reads files only; bash 3.2 and python3 are enough.
#
# 每支測試 app 都要在 CI 的每個平台上執行，並備有動作檔。P139、P140 曾只列在桌面清單，沒列在 iOS 與 Android(2026-12-22);
# P101 曾列在 macOS 與 iOS 清單卻沒有那裡的動作檔(2026-12-23);那些工作沒跑過它們卻是綠燈。現在 CI 由檔案找出 app(ci_plan.py),
# 每十支一組執行，所以每支 testapp/Pn.swift 只要缺少下列任一項就失敗：五個平台的動作檔(P120 起須含 `# expect:` 行);它那一組在
# 六個列出步驟的工作裡都有同名且指令相符的步驟；ci_plan.py --apps all 把它排進每個平台的工作(印出的例外除外)。只讀檔案。
#
# usage: bash testapp/test_support/check_sweep_lists.sh [ci.yml]   (from the repository root)
set -euo pipefail
yml=${1:-.github/workflows/ci.yml}
expect_from=120
fail=0
problem() { echo "!! $1"; fail=1; }

# The lines of one job, from its "  name:" to the next key at that depth. / 某個工作的各行。
job() { awk -v j="  $1:" '$0 == j {on=1; next} on && /^  [A-Za-z]/ {on=0} on' "$yml"; }

plan=$(python3 -I testapp/test_support/ci_plan.py --apps all 2>/dev/null)
jobs="macos macos-gtk linux windows windows-gtk ios android"
# <job> <its flag for ci_group.zsh>; android runs one group a job and names the step from the plan.
flag() { case "$1" in macos-gtk) echo macos-gtk4 ;; windows-gtk) echo windows-gtk4 ;; *) echo "$1" ;; esac; }

# An app that imports a platform's own toolkit is built only there: P6 imports WinUI (its GTK twin is
# P6-v2, which imports Gtk). / 匯入某平台自身工具組的 app 只在那裡建置:P6 匯入 WinUI(其 GTK 版 P6-v2 匯入 Gtk)。
exempt() {
  case "$1:$2" in
    P6:macos-gtk|P6:windows-gtk|P6:linux|P6-v2:*) return 0 ;;
  esac
  return 1
}

count=0
groups=""
for file in testapp/P*.swift; do
  app=$(basename "$file" .swift)
  number=${app#P}; number=${number%%-*}
  case "$number" in ''|*[!0-9]*) continue ;; esac
  count=$((count + 1))
  first=$(( number == 0 ? 1 : (number - 1) / 10 * 10 + 1 ))
  group="P$first-P$((first + 9))"
  case " $groups " in *" $group "*) ;; *) groups="$groups $group" ;; esac
  for name in $jobs; do
    exempt "$app" "$name" && continue
    grep -q "^$name=.*[ ]$app " <<< "$plan" || problem "$app: ci_plan.py gives it to no $name job"
  done
  [ "$app" = P6-v2 ] && continue
  for platform in mac ios android win wsl; do
    files=$(ls testapp/actions/$platform/"$app"-*.actions 2>/dev/null || true)
    if [ -z "$files" ]; then
      problem "$app has no action file in testapp/actions/$platform"
    elif [ "$number" -ge "$expect_from" ] && ! grep -q '^# expect:' $files; then
      problem "$app: no '# expect:' line in its testapp/actions/$platform files"
    fi
  done
done
for name in $jobs; do
  [ "$name" = android ] && continue
  text=$(job "$name")
  # Not `printf | grep -q`: grep leaves at the first match, printf then dies of SIGPIPE, and pipefail calls
  # that a missing step (run 52445289544). / 不用管線:grep 一找到就離開,printf 收到 SIGPIPE,pipefail 便誤報缺少步驟。
  for group in $groups; do
    grep -qF "contains(matrix.groups, '$group,')" <<< "$text" &&
      grep -qE "ci_group\.zsh --$(flag "$name") $group\$" <<< "$text" ||
      problem "$group has no step in the $name job ($yml)"
  done
done
[ "$count" -gt 0 ] || problem "no testapp/P<n>.swift was found; run this from the repository root"
[ "$fail" -eq 0 ] && echo "$count apps in$groups: every platform's steps and action files are there"
exit "$fail"
