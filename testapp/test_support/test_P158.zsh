#!/usr/bin/env zsh
# Launches P158, the toolbar's bottom bar, spacers, overflow and visibility.
#   zsh testapp/test.zsh P158                 show the app
#   zsh testapp/test.zsh P158 --actionfile    run the action files, then expect P158 PASS
#
# 啟動 P158。
#   zsh testapp/test.zsh P158                 顯示 app
#   zsh testapp/test.zsh P158 --actionfile    執行動作檔，然後預期 P158 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P158"
export TEST_TITLE="P158 Bars"
export TEST_LOG_NAME="p158-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P158"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
