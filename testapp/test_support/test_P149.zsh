#!/usr/bin/env zsh
# Launches P149: the photo picker of the OS opens and closes; no photo is chosen.
#   zsh testapp/test.zsh P149                 show the app; its button opens the picker on your own data
#   zsh testapp/test.zsh P149 --actionfile    tap the button, then expect P149 PASS
#
# 啟動 P149:作業系統的照片選擇器開啟再關閉；不選擇任何照片。
#   zsh testapp/test.zsh P149                 顯示 app;它的按鈕會以你自己的資料開啟選擇器
#   zsh testapp/test.zsh P149 --actionfile    點按按鈕，預期 P149 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P149"
export TEST_TITLE="P149 Photo picker"
export TEST_LOG_NAME="p149-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P149"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
