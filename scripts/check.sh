#!/bin/sh
# Builds both apps and runs the Mac tests. Usage: scripts/check.sh [build folder]
set -u
cd "$(dirname "$0")/.." && out="${1:-build}" && mkdir -p "$out" && xcodegen generate -q || exit 1
xcodebuild -scheme OrivBoard -destination 'platform=macOS' -derivedDataPath "$out/mac" PRODUCT_BUNDLE_IDENTIFIER=dev.oriv.board.dev test > "$out/mac.log" 2>&1 & mac=$!
xcodebuild -scheme OrivBoardPhone -destination 'generic/platform=iOS Simulator' -derivedDataPath "$out/ios" ARCHS=arm64 build > "$out/ios.log" 2>&1 & ios=$!
status=0
wait $mac || status=1
wait $ios || status=1
grep -hE "error:|warning:|✘|Test run" "$out/mac.log" "$out/ios.log" | grep -vE "Metadata extraction|\[Connection\]" | sort -u
exit $status
