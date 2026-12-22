#!/usr/bin/env zsh
# Launches P141; the action file types into P141's search field, which must filter its List.
#   zsh testapp/test.zsh P141                 show the app; the verdict is in its window
#   zsh testapp/test.zsh P141 --actionfile    replay the input, then expect P141 PASS
#
# 啟動 P141;動作檔重播輸入後，預期 P141 PASS。
#   zsh testapp/test.zsh P141                 顯示 app,結果在視窗裡
#   zsh testapp/test.zsh P141 --actionfile    重播輸入，預期 P141 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P141"
export TEST_TITLE="P141 Searchable list"
export TEST_LOG_NAME="p141-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P141"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
