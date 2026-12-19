#!/usr/bin/env zsh
# Launches P138, remote push: registers with the OS's push service and shows pushes that arrive.
#   zsh testapp/test.zsh P138                 show the app; the token or the service's answer is in its window
#   zsh testapp/test.zsh P138 --actionfile    wait, then expect P138 PASS (registration answered)
# Delivering a push needs a sender: testapp/test_support/p138_push_{ios,android,linux}.zsh.
#
# 啟動 P138(遠端推播):向 OS 的推播服務註冊，顯示抵達的推播。動作檔模式預期 P138 PASS(註冊有回答)。
# 送達推播需要寄送端:testapp/test_support/p138_push_{ios,android,linux}.zsh。
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P138"
export TEST_TITLE="P138 remote push"
export TEST_LOG_NAME="p138-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P138"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
