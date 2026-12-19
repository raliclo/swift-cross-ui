#!/usr/bin/env zsh
# Launches P139, which checks that arguments holding a space, a quote or nothing arrive whole.
#   zsh testapp/test.zsh P139                 show the app; the verdict is in its window
#   zsh testapp/test.zsh P139 --actionfile    wait, then expect P139 PASS
#
# 啟動 P139:檢查含空白、含引號或空的參數是否完整抵達。
#   zsh testapp/test.zsh P139                 顯示 app,結果在視窗裡
#   zsh testapp/test.zsh P139 --actionfile    等待，預期 P139 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P139"
export TEST_TITLE="P139 Launch arguments"
export TEST_LOG_NAME="p139-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P139"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
