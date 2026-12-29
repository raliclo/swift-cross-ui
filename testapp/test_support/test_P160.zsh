#!/usr/bin/env zsh
# Launches P160, text that follows the user's text size.
#   zsh testapp/test.zsh P160                 show the app: samples at the default, xSmall and accessibility3 sizes
#   zsh testapp/test.zsh P160 --actionfile    run the action files, then expect P160 PASS
# The system's own setting is changed by test_support/p160_live.zsh and p160_windows.ps1, on CI only.
#
# 啟動 P160,跟隨使用者文字大小的文字。
#   zsh testapp/test.zsh P160                 顯示 app:預設、xSmall 與 accessibility3 大小的樣本
#   zsh testapp/test.zsh P160 --actionfile    執行動作檔，然後預期 P160 PASS
# 系統本身的設定由 test_support/p160_live.zsh 與 p160_windows.ps1 改變，只在 CI 上執行。
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,10p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P160"
export TEST_TITLE="P160 Dynamic Type"
export TEST_LOG_NAME="p160-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P160"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
