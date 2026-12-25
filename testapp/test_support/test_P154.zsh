#!/usr/bin/env zsh
# Launches P154, photos shown the way their EXIF orientation says.
#   zsh testapp/test.zsh P154                 show the app: sixteen upright photos
#   zsh testapp/test.zsh P154 --actionfile    run the action files, then expect P154 PASS
#
# 啟動 P154,依 EXIF 方向顯示的照片。
#   zsh testapp/test.zsh P154                 顯示 app:十六張正立的照片
#   zsh testapp/test.zsh P154 --actionfile    執行動作檔，然後預期 P154 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P154"
export TEST_TITLE="P154 Photo orientation"
export TEST_LOG_NAME="p154-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P154"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
