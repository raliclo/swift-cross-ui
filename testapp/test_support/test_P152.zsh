#!/usr/bin/env zsh
# Launches P152, taking a photo with captureMedia.
#   zsh testapp/test.zsh P152                 show the app; its button opens the camera
#   zsh testapp/test.zsh P152 --actionfile    run the action files, then expect P152 PASS
#
# 啟動 P152,以 captureMedia 拍照。
#   zsh testapp/test.zsh P152                 顯示 app;它的按鈕會開啟相機
#   zsh testapp/test.zsh P152 --actionfile    執行動作檔，然後預期 P152 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P152"
export TEST_TITLE="P152 Take a photo"
export TEST_LOG_NAME="p152-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P152"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
