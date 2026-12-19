#!/usr/bin/env zsh
# Launches P137, local notifications: schedule, OS delivery, cancel, and the tap.
#   zsh testapp/test.zsh P137                 show the app; the verdict is in its window
#   zsh testapp/test.zsh P137 --actionfile    wait, then expect P137 PASS
#
# 啟動 P137:本機通知：排程、OS 送達、取消與點擊。
#   zsh testapp/test.zsh P137                 顯示 app,結果在視窗裡
#   zsh testapp/test.zsh P137 --actionfile    等待，預期 P137 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P137"
export TEST_TITLE="P137 Local notifications"
export TEST_LOG_NAME="p137-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P137"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
