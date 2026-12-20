#!/bin/bash
# Run on a disposable macOS runner. Never launch the application in a developer's account.
set -euo pipefail
file=${1:?Expected disk image path}
[[ -f "$file" && -f "$file.sha256" ]]
expected=$(awk 'NR == 1 {print $1}' "$file.sha256")
[[ "$expected" =~ ^[a-f0-9]{64}$ && "$(shasum -a 256 "$file" | cut -d ' ' -f1)" == "$expected" ]]
xcrun stapler validate "$file"
spctl --assess --type open --context context:primary-signature -vv "$file"
work=$(mktemp -d)
mounted=false
cleanup() {
  if "$mounted"; then hdiutil detach "$work/image" || return 1; fi
  rm -rf "$work"
}
trap cleanup EXIT
mkdir "$work/image" "$work/Applications" "$work/empty"
hdiutil attach -readonly -nobrowse -mountpoint "$work/image" "$file" >/dev/null
mounted=true
app="$work/Applications/Nano GPG.app"
test -s "$work/image/Third-party notices/README.md"
test -s "$work/image/Nano GPG License"
ditto "$work/image/Nano GPG.app" "$app"
hdiutil detach "$work/image"
mounted=false
codesign --verify --deep --strict -R='anchor apple generic and identifier "com.cpheinrich.SimpleGPG" and certificate leaf[subject.OU] = "D495224G8R"' "$app"
xcrun stapler validate "$app"
spctl --assess --type execute -vv "$app"
test "$(uname -m)" = arm64
test "$(lipo -archs "$app/Contents/MacOS/NanoGPG")" = arm64
runtime="$app/Contents/Helpers/GnuPG/arm64"
env -i HOME="$work/empty" PATH=/usr/bin:/bin TMPDIR=/private/tmp \
  /usr/bin/python3 "$(dirname "$0")/test-bundled-gnupg.py" "$runtime"
