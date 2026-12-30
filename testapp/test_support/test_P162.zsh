#!/usr/bin/env zsh
# Launches P162, documents: saving, a failed save, exporting, closing with unsaved changes.
#   zsh testapp/test.zsh P162                 show the app
#   zsh testapp/test.zsh P162 --actionfile    run the action files, then expect P162 PASS
#
# 啟動 P162。
#   zsh testapp/test.zsh P162                 顯示 app
#   zsh testapp/test.zsh P162 --actionfile    執行動作檔，然後預期 P162 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P162"
export TEST_TITLE="Untitled"
export TEST_LOG_NAME="p162-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P162"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
