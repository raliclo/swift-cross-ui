#!/usr/bin/env zsh
# Launches P163, a WebPage the app loads, drives and observes.
#   zsh testapp/test.zsh P163                 show the app; the verdict is in its window
#   zsh testapp/test.zsh P163 --actionfile    wait, then expect P163 PASS
#
# 啟動 P163:由 app 載入、驅動並觀察的 WebPage。
#   zsh testapp/test.zsh P163                 顯示 app,結果在視窗裡
#   zsh testapp/test.zsh P163 --actionfile    等待，預期 P163 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P163"
export TEST_TITLE="P163 WebPage"
export TEST_LOG_NAME="p163-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P163"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
