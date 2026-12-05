#!/usr/bin/env zsh
set -euo pipefail
support="${0:A:h}"
source_file="$support/image_has_content.swift"
checker="$support/../output/helpers/image-has-content"
if [[ ! -x "$checker" || "$source_file" -nt "$checker" ]]; then
    mkdir -p "${checker:h}"
    xcrun swiftc "$source_file" -o "$checker"
fi
exec "$checker" "$@"
