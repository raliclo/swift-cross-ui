#!/usr/bin/env zsh
# Launches P121, @Observable, which checks that dependencies follow the latest body.
#   zsh testapp/test.zsh P121                 show the app; the verdict is in its window
#   zsh testapp/test.zsh P121 --actionfile    tap Use B then Bump B, then expect P121 PASS
#
# 啟動 P121:@Observable,它會檢查相依性跟著最新的 body。
#   zsh testapp/test.zsh P121                 顯示 app,結果在視窗裡
#   zsh testapp/test.zsh P121 --actionfile    點 Use B 再點 Bump B,預期 P121 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P121"
export TEST_TITLE="P121 Observation"
export TEST_LOG_NAME="p121-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P121"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
