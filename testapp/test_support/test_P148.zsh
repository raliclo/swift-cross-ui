#!/usr/bin/env zsh
# Launches P148, authentication: success, rejection and cancellation, and what a device without a sensor says.
#   zsh testapp/test.zsh P148                 show the app; its buttons ask the system for real
#   zsh testapp/test.zsh P148 --actionfile    run the action files, then expect P148 PASS
#
# 啟動 P148,驗證:成功、拒絕與取消，以及沒有感測器的裝置怎麼回答。
#   zsh testapp/test.zsh P148                 顯示 app;它的按鈕會真的向系統提出要求
#   zsh testapp/test.zsh P148 --actionfile    執行動作檔，然後預期 P148 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P148"
export TEST_TITLE="P148 Authentication"
export TEST_LOG_NAME="p148-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P148"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
