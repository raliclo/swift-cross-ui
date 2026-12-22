#!/usr/bin/env zsh
# Launches P146, which checks that a focused text field stays visible while the on-screen keyboard is open.
#   zsh testapp/test.zsh P146                 show the app; press the field at the bottom
#   zsh testapp/test.zsh P146 --actionfile    press it from the action file, then expect P146 PASS
#
# 啟動 P146:檢查螢幕鍵盤開啟時，取得焦點的文字欄位仍然可見。
#   zsh testapp/test.zsh P146                 顯示 app,由人按下方的欄位
#   zsh testapp/test.zsh P146 --actionfile    由動作檔按下它，預期 P146 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P146"
export TEST_TITLE="P146 Keyboard"
export TEST_LOG_NAME="p146-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P146"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
