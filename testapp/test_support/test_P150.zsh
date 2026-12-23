#!/usr/bin/env zsh
# Launches P150: the contact picker opens and closes; no contact is chosen.
#   zsh testapp/test.zsh P150                 show the app; its button opens the picker on your own data
#   zsh testapp/test.zsh P150 --actionfile    tap the button, then expect P150 PASS
#
# 啟動 P150:聯絡人選擇器開啟再關閉；不選擇任何聯絡人。
#   zsh testapp/test.zsh P150                 顯示 app;它的按鈕會以你自己的資料開啟選擇器
#   zsh testapp/test.zsh P150 --actionfile    點按按鈕，預期 P150 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P150"
export TEST_TITLE="P150 Contact picker"
export TEST_LOG_NAME="p150-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P150"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
