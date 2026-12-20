#!/bin/bash
# Run on the trusted signer after stapling the app. No account secrets in the public tree.
set -euo pipefail
: "${NANO_GPG_SIGNING_IDENTITY:?Developer ID Application identity required}"
: "${APPLE_API_KEY_PATH:?Notarization key required}"
: "${APPLE_API_KEY_ID:?Notarization key ID required}"
: "${APPLE_API_ISSUER_ID:?Notarization issuer required}"
app=${1:?Expected a signed Nano GPG.app}
version=${2:?Expected x.y.z}
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist") == "$version" ]]
codesign --verify --deep --strict "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose=2 "$app"
notices=${3:?Expected matching third-party notices}
test -s "$notices/README.md"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p dist
file="Nano-GPG-$version.dmg"
ditto "$app" "$stage/Nano GPG.app"
ditto "$notices" "$stage/Third-party notices"
cp LICENSE "$stage/Nano GPG License"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "Nano GPG" -srcfolder "$stage" -format UDZO "dist/$file"
codesign --timestamp --sign "$NANO_GPG_SIGNING_IDENTITY" "dist/$file"
xcrun notarytool submit "dist/$file" --key "$APPLE_API_KEY_PATH" \
    --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER_ID" --wait
xcrun stapler staple "dist/$file"
xcrun stapler validate "dist/$file"
spctl --assess --type open --context context:primary-signature --verbose=2 "dist/$file"
(cd dist && shasum -a 256 "$file" > "$file.sha256")
