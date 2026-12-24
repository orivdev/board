#!/bin/sh
# Builds signed apps for your own devices, with the iCloud link.
# Usage: ORIV_TEAM=<Apple team id> [ORIV_CLOUD_CONTAINER=iCloud.<yours>] [ORIV_APP_ID=<yours>] scripts/build-signed.sh [build folder]
set -eu
: "${ORIV_TEAM:?Set ORIV_TEAM to your Apple developer team id}"
container="${ORIV_CLOUD_CONTAINER:-iCloud.dev.oriv.board}"
app="${ORIV_APP_ID:-dev.oriv.board}"
cd "$(dirname "$0")/.." && out="${1:-build}" && mkdir -p "$out" && xcodegen generate -q
out="$(cd "$out" && pwd)"
sign() {
  # Xcode only creates the container when the file names it outright.
  sed "s/\$(ORIV_CLOUD_CONTAINER)/$container/" "App/$4-iCloud.entitlements" > "$out/$4.entitlements"
  xcodebuild -scheme "$1" -configuration Release -destination "generic/platform=$2" -derivedDataPath "$out/$3" -allowProvisioningUpdates \
    DEVELOPMENT_TEAM="$ORIV_TEAM" CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" PRODUCT_BUNDLE_IDENTIFIER="$app" \
    ORIV_CLOUD_CONTAINER="$container" CODE_SIGN_ENTITLEMENTS="$out/$4.entitlements" build > "$out/$3.log" 2>&1
}
status=0
sign OrivBoard macOS signed-mac Mac & mac=$!
sign OrivBoardPhone iOS signed-ios Phone & phone=$!
wait $mac || status=1
wait $phone || status=1
grep -hE "error:|warning:" "$out/signed-mac.log" "$out/signed-ios.log" | grep -vE "Metadata extraction|Stale file" | sort -u
exit $status
