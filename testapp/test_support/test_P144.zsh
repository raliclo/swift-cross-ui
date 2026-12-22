#!/usr/bin/env zsh
# Launches P144: the share sheet of the OS opens with an item and closes; nothing is sent.
#   zsh testapp/test.zsh P144                 show the app; the verdict is in its window
#   zsh testapp/test.zsh P144 --actionfile    tap the ShareLink, then expect P144 PASS
#
# 啟動 P144:作業系統的分享表單帶著項目開啟再關閉；不送出任何東西。
#   zsh testapp/test.zsh P144                 顯示 app,結果在視窗裡
#   zsh testapp/test.zsh P144 --actionfile    點按 ShareLink,預期 P144 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P144"
export TEST_TITLE="P144 Share sheet"
export TEST_LOG_NAME="p144-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P144"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
