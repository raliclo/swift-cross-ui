#!/usr/bin/env zsh
set -euo pipefail
support_dir="${0:a:h}"
export TEST_APP="P116"
# P116 has no visible app number on phones; identify its solver fixture instead.
# P116 在手機上沒有可見的 app 編號，改以其 solver 測試內容辨識。
export TEST_INITIAL_TEXT="elmer"
export TEST_TITLE="P116 layout timing"
export TEST_LOG_NAME="p116-debug-events.log"
export TEST_MARKER="appear-to-hop"
export TEST_SUMMARY_PATTERN="onAppear|onChange|appear-to-hop"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
