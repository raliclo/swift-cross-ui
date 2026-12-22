#!/usr/bin/env zsh
# Launches P142; the action file swipes P142's List rows, whose actions must run.
#   zsh testapp/test.zsh P142                 show the app; the verdict is in its window
#   zsh testapp/test.zsh P142 --actionfile    replay the input, then expect P142 PASS
#
# 啟動 P142;動作檔重播輸入後，預期 P142 PASS。
#   zsh testapp/test.zsh P142                 顯示 app,結果在視窗裡
#   zsh testapp/test.zsh P142 --actionfile    重播輸入，預期 P142 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P142"
export TEST_TITLE="P142 Swipe actions"
export TEST_LOG_NAME="p142-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P142"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
