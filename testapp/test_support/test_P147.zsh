#!/usr/bin/env zsh
# Launches P147, location: the permission, one location, a filtered stream, and a stream that stops when cancelled.
#   zsh testapp/test.zsh P147                 show the app; its buttons ask the system for real
#   zsh testapp/test.zsh P147 --actionfile    run the action files, then expect P147 PASS
#
# 啟動 P147,位置:權限、單一位置、帶篩選的串流，以及取消時會停止的串流。
#   zsh testapp/test.zsh P147                 顯示 app;它的按鈕會真的向系統提出要求
#   zsh testapp/test.zsh P147 --actionfile    執行動作檔，然後預期 P147 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P147"
export TEST_TITLE="P147 Location"
export TEST_LOG_NAME="p147-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P147"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
