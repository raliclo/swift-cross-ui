#!/usr/bin/env zsh
# Launches P164, a TextEditor on an AttributedString.
#   zsh testapp/test.zsh P164                 show the app; the verdict is in its window
#   zsh testapp/test.zsh P164 --actionfile    type, then expect P164 PASS
#
# 啟動 P164:編輯 AttributedString 的 TextEditor。
#   zsh testapp/test.zsh P164                 顯示 app,結果在視窗裡
#   zsh testapp/test.zsh P164 --actionfile    輸入，預期 P164 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P164"
export TEST_TITLE="P164 attributed TextEditor"
export TEST_LOG_NAME="p164-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P164"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
