#!/usr/bin/env zsh
# Launches P161, which reads the accessibility tree of its own window.
#   zsh testapp/test.zsh P161                 show the app
#   zsh testapp/test.zsh P161 --actionfile    run the action files, then expect P161 PASS
#
# 啟動 P161。
#   zsh testapp/test.zsh P161                 顯示 app
#   zsh testapp/test.zsh P161 --actionfile    執行動作檔，然後預期 P161 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P161"
export TEST_TITLE="P161 Accessibility"
export TEST_LOG_NAME="p161-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P161"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
