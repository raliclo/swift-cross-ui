#!/usr/bin/env zsh
# Launches P151, the motion sensors: accelerometer, gyroscope, magnetometer and attitude.
#   zsh testapp/test.zsh P151                 show the app; its button shows live numbers
#   zsh testapp/test.zsh P151 --actionfile    run the action files, then expect P151 PASS
#
# 啟動 P151,動作感測器：加速度計、陀螺儀、磁力計與姿態。
#   zsh testapp/test.zsh P151                 顯示 app;它的按鈕會顯示即時數字
#   zsh testapp/test.zsh P151 --actionfile    執行動作檔，然後預期 P151 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P151"
export TEST_TITLE="P151 Motion sensors"
export TEST_LOG_NAME="p151-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P151"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
