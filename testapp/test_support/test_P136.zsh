#!/usr/bin/env zsh
# Launches P136, SecureStorage across a restart. The action files pass -p136 write, then -p136 read.
#   zsh testapp/test.zsh P136                 show the app; Write, Read and Remove by hand
#   zsh testapp/test.zsh P136 --actionfile    write then read back: expect P136 WRITE PASS, P136 READBACK PASS
#
# 啟動 P136:跨重啟的 SecureStorage。動作檔先傳 -p136 write,再傳 -p136 read。
#   zsh testapp/test.zsh P136                 顯示 app,手動按 Write、Read、Remove
#   zsh testapp/test.zsh P136 --actionfile    先寫再讀回：預期 P136 WRITE PASS、P136 READBACK PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P136"
export TEST_TITLE="P136 Secure storage"
export TEST_LOG_NAME="p136-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P136"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
