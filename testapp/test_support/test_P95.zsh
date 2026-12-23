#!/bin/zsh
set -euo pipefail
support_dir="${0:a:h}"
export TEST_APP="P95"
export TEST_TITLE="P95 mesh resize"
export TEST_LOG_NAME="p95-mesh.log"  # where the app writes / app 寫入之處
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
