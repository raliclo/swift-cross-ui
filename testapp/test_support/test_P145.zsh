#!/usr/bin/env zsh
# Launches P145, which checks that TabView is the platform's own tab bar and that pressing it works.
#   zsh testapp/test.zsh P145                 show the app; press the tabs by hand
#   zsh testapp/test.zsh P145 --actionfile    press them from the action file, then expect P145 PASS
#
# 啟動 P145:檢查 TabView 是平台自己的分頁列，且按下它有作用。
#   zsh testapp/test.zsh P145                 顯示 app,由人按分頁
#   zsh testapp/test.zsh P145 --actionfile    由動作檔按分頁，預期 P145 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P145"
export TEST_TITLE="P145 Native tab bar"
export TEST_LOG_NAME="p145-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P145"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
