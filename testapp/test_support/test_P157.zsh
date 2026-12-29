#!/usr/bin/env zsh
# Launches P157, the item-driven alert and confirmation dialog, and concentric corners.
#   zsh testapp/test.zsh P157                 show the app
#   zsh testapp/test.zsh P157 --actionfile    run the action files, then expect P157 PASS
#
# 啟動 P157。
#   zsh testapp/test.zsh P157                 顯示 app
#   zsh testapp/test.zsh P157 --actionfile    執行動作檔，然後預期 P157 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P157"
export TEST_TITLE="P157 Item dialogs"
export TEST_LOG_NAME="p157-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P157"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
