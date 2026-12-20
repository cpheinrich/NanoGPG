#!/bin/bash
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
configuration=${CONFIGURATION:-release}
signing_identity=${NANO_GPG_SIGNING_IDENTITY:-}
provisioning_profile=${NANO_GPG_PROVISIONING_PROFILE:-}
distribution=${NANO_GPG_DISTRIBUTION:-developer-id}
runtime_root=${NANO_GPG_RUNTIME_ROOT:-}
case "$distribution" in
  developer-id) set -- ;;
  app-store) set -- -Xswiftc -DAPP_STORE ;;
  *) echo "Unknown NANO_GPG_DISTRIBUTION: $distribution" >&2; exit 1 ;;
esac
if [ -z "$signing_identity" ] || [ "$signing_identity" = "-" ] || [ ! -f "$provisioning_profile" ]; then
  echo "Building a runnable app requires NANO_GPG_SIGNING_IDENTITY and NANO_GPG_PROVISIONING_PROFILE." >&2
  echo "Use 'swift build' for an unsigned compile check." >&2
  exit 1
fi
cd "$root"
test "$(uname -m)" = arm64 || { echo "Apple silicon required." >&2; exit 1; }
swift build --configuration "$configuration" --arch arm64 "$@" >&2
binary_dir=$(swift build --show-bin-path --configuration "$configuration" --arch arm64)
app="$root/.build/Nano GPG.app"
python3 - "$app" "$root/.build" <<'PY'
from pathlib import Path
import shutil
import sys
target = Path(sys.argv[1])
build = Path(sys.argv[2])
if target != build / "Nano GPG.app":
    raise SystemExit("Refusing to clean an unexpected app path")
if target.exists():
    shutil.rmtree(target)
PY
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary_dir/NanoGPG" "$app/Contents/MacOS/NanoGPG"
cp "$root/Resources/Info.plist" "$app/Contents/Info.plist"
cp "$root/Resources/NanoGPG.icns" "$app/Contents/Resources/NanoGPG.icns"
cp "$provisioning_profile" "$app/Contents/embedded.provisionprofile"
if [ -n "$runtime_root" ]; then
  mkdir -p "$app/Contents/Helpers/GnuPG"
  ditto "$runtime_root/arm64" "$app/Contents/Helpers/GnuPG/arm64"
else
  python3 "$root/scripts/bundle-gnupg.py" "$app/Contents/Helpers/GnuPG"
fi
test -x "$app/Contents/Helpers/GnuPG/arm64/bin/gpg"
mv "$app/Contents/Helpers/GnuPG/arm64/manifest.json" "$app/Contents/Resources/GnuPG-arm64-manifest.json"
if [ "$distribution" = "app-store" ]; then
  app_entitlements="$root/Resources/NanoGPGAppStore.entitlements"
  helper_entitlements="$root/Resources/NanoGPGHelper.entitlements"
else
  app_entitlements="$root/Resources/NanoGPG.entitlements"
  helper_entitlements=""
fi
find "$app/Contents/Helpers/GnuPG" -name '*.dylib' -type f -print0 | while IFS= read -r -d '' library; do
  codesign --force --options runtime --timestamp --sign "$signing_identity" "$library"
done
find "$app/Contents/Helpers/GnuPG" -path '*/bin/*' -type f -print0 | while IFS= read -r -d '' helper; do
  if [ -n "$helper_entitlements" ]; then
    codesign --force --options runtime --timestamp --entitlements "$helper_entitlements" --sign "$signing_identity" "$helper"
  else
    codesign --force --options runtime --timestamp --sign "$signing_identity" "$helper"
  fi
done
codesign --force --options runtime --timestamp --generate-entitlement-der \
  --entitlements "$app_entitlements" --sign "$signing_identity" "$app"
printf '%s\n' "$app"
