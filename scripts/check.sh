#!/bin/sh
# Builds both apps and runs the Mac tests in a background-only host.
# Usage: scripts/check.sh [build folder]
set -u
cd "$(dirname "$0")/.." && out="${1:-build}" && mkdir -p "$out" && xcodegen generate -q || exit 1

mac_tests() {
    xcodebuild -scheme OrivBoard -destination 'platform=macOS' -derivedDataPath "$out/mac" \
        PRODUCT_BUNDLE_IDENTIFIER=dev.oriv.board.dev INFOPLIST_KEY_LSBackgroundOnly=YES build-for-testing || return 1
    info="$out/mac/Build/Products/Debug/Oriv Board.app/Contents/Info.plist"
    if [ "$(plutil -extract LSBackgroundOnly raw -expect bool "$info")" != true ]; then
        echo "error: The Mac test host is not background-only. Tests were not launched."
        return 1
    fi
    xcodebuild -scheme OrivBoard -destination 'platform=macOS' -derivedDataPath "$out/mac" \
        PRODUCT_BUNDLE_IDENTIFIER=dev.oriv.board.dev INFOPLIST_KEY_LSBackgroundOnly=YES test-without-building
}

# One after the other, so a small Mac runs one build at a time.
status=0
mac_tests > "$out/mac.log" 2>&1 || status=1
xcodebuild -scheme OrivBoardPhone -destination 'generic/platform=iOS Simulator' -derivedDataPath "$out/ios" ARCHS=arm64 build > "$out/ios.log" 2>&1 || status=1
grep -hE "error:|warning:|✘|Test run" "$out/mac.log" "$out/ios.log" | grep -vE "Metadata extraction|\[Connection\]" | sort -u
exit $status
