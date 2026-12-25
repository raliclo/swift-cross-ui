#!/usr/bin/env zsh
# Launches P155, what the user is doing: .userActivity and .onContinueUserActivity.
#   zsh testapp/test.zsh P155                 show the app; it drives itself
#   zsh testapp/test.zsh P155 --actionfile    run the action files, then expect P155 PASS
#
# 啟動 P155,使用者正在做什麼:.userActivity 與 .onContinueUserActivity。
#   zsh testapp/test.zsh P155                 顯示 app;它會自行進行
#   zsh testapp/test.zsh P155 --actionfile    執行動作檔，然後預期 P155 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P155"
export TEST_TITLE="P155 Handoff"
export TEST_LOG_NAME="p155-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P155"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
