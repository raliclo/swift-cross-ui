#!/bin/zsh
set -euo pipefail
support_dir="${0:a:h}"
export TEST_APP="P97"
export TEST_TITLE="P97 timing control"
export TEST_LOG_NAME="p97-timing.log"  # where the app writes; without it no expect line can be UNMET / app 寫入之處；少了它 expect 永遠不會判 UNMET
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
