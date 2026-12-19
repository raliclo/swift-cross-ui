#!/usr/bin/env zsh
# Launches P135, a page in a WebView asking getUserMedia for camera and microphone.
#   zsh testapp/test.zsh P135                 show the app; the verdict is in its window
#   zsh testapp/test.zsh P135 --actionfile    wait, then expect P135 PASS grant
#
# 啟動 P135:WebView 中的頁面以 getUserMedia 索取相機與麥克風。
#   zsh testapp/test.zsh P135                 顯示 app,結果在視窗裡
#   zsh testapp/test.zsh P135 --actionfile    等待，預期 P135 PASS grant
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P135"
export TEST_TITLE="P135 WebView camera and microphone"
export TEST_LOG_NAME="p135-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P135"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
