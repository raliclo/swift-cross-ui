#!/usr/bin/env zsh
# Launches P159, items dragged into a new order in stacks, lists and a scroll view.
#   zsh testapp/test.zsh P159                 show the app; drag the tiles
#   zsh testapp/test.zsh P159 --actionfile    replay the input, then expect P159 PASS
#
# 啟動 P159,在 stack、清單與捲動視圖中把項目拖成新的順序。
#   zsh testapp/test.zsh P159                 顯示 app;拖動方塊
#   zsh testapp/test.zsh P159 --actionfile    重播輸入，預期 P159 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P159"
export TEST_TITLE="P159 Reorder"
export TEST_LOG_NAME="p159-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P159"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
