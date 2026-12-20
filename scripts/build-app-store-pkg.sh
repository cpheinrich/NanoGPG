#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
: "${NANO_GPG_INSTALLER_IDENTITY:?Set NANO_GPG_INSTALLER_IDENTITY to your Mac Installer Distribution certificate}"
: "${NANO_GPG_SIGNING_IDENTITY:?Set NANO_GPG_SIGNING_IDENTITY to your Apple Distribution certificate}"
: "${NANO_GPG_PROVISIONING_PROFILE:?Set NANO_GPG_PROVISIONING_PROFILE to your Mac App Store profile path}"
: "${NANO_GPG_RUNTIME_ROOT:?Set NANO_GPG_RUNTIME_ROOT to a staged arm64 GnuPG runtime}"
test -x "$NANO_GPG_RUNTIME_ROOT/arm64/bin/gpg"

NANO_GPG_DISTRIBUTION=app-store "$root/scripts/build-app.sh"
app="$root/.build/Nano GPG.app"
codesign --verify --deep --strict --verbose=2 "$app"

version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
mkdir -p "$root/dist"
package="$root/dist/Nano-GPG-$version-App-Store.pkg"
productbuild --sign "$NANO_GPG_INSTALLER_IDENTITY" --component "$app" /Applications "$package"
pkgutil --check-signature "$package"
printf '%s\n' "$package"
