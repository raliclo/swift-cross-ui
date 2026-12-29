#!/usr/bin/env zsh
# Launches P156, materials and Liquid Glass over a striped sheet.
#   zsh testapp/test.zsh P156                 show the app: thirteen rows, all but the last blurring the stripes
#   zsh testapp/test.zsh P156 --actionfile    run the action files, then expect P156 PASS
# The look is checked by test_support/check_p156_screenshot.py, given all three final screenshots.
#
# 啟動 P156,條紋底圖上的材質與 Liquid Glass。
#   zsh testapp/test.zsh P156                 顯示 app:十三列，除最後一列外都模糊了條紋
#   zsh testapp/test.zsh P156 --actionfile    執行動作檔，然後預期 P156 PASS
# 外觀由 test_support/check_p156_screenshot.py 檢查，需給它全部三張最終截圖。
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,10p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P156"
export TEST_TITLE="P156 Materials and glass"
export TEST_LOG_NAME="p156-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P156"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
