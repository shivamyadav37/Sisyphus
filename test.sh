#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
plugins="$(dirname "$(xcrun --find swiftc)")/../lib/swift/host/plugins/testing"
flags=()
if [[ -d "$plugins" ]]; then
    flags=(-Xswiftc -plugin-path -Xswiftc "$plugins")
fi
swift test --disable-sandbox ${flags[@]+"${flags[@]}"}
