#!/usr/bin/env zsh
# Launches P140, which checks that a child's @State model is made once over three parent rebuilds.
#   zsh testapp/test.zsh P140                 show the app; the verdict is in its window
#   zsh testapp/test.zsh P140 --actionfile    wait, then expect P140 PASS
#
# 啟動 P140:檢查父 view 重建三次時，子 view 的 @State model 只建一次。
#   zsh testapp/test.zsh P140                 顯示 app,結果在視窗裡
#   zsh testapp/test.zsh P140 --actionfile    等待，預期 P140 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P140"
export TEST_TITLE="P140 State made once"
export TEST_LOG_NAME="p140-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P140"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
