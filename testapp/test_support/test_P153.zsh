#!/usr/bin/env zsh
# Launches P153, the live picture of the camera: CameraPreview.
#   zsh testapp/test.zsh P153                 show the app; its button starts the camera
#   zsh testapp/test.zsh P153 --actionfile    run the action files, then expect P153 PASS
#
# 啟動 P153,相機的即時畫面:CameraPreview。
#   zsh testapp/test.zsh P153                 顯示 app;它的按鈕會啟動相機
#   zsh testapp/test.zsh P153 --actionfile    執行動作檔，然後預期 P153 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P153"
export TEST_TITLE="P153 Camera preview"
export TEST_LOG_NAME="p153-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P153"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
