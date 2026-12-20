#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for name in signer public; do
  git init -q "$work/$name"
  (
    cd "$work/$name"
    printf '%s\n' 'example' >Package.swift
    git add Package.swift
    git -c user.name=Fixture -c user.email=fixture@example.test commit -qm "Create $name fixture"
  )
done
cd "$work/signer"
compare="$root/scripts/compare-release-inputs.sh"
"$compare" "$work/public" >/dev/null
reject() {
  if "$@" >"$work/out" 2>&1; then echo "Unexpected acceptance: $1" >&2; exit 1; fi
}
reject "$compare" "$work/signer"
echo 'changed' >>"$work/public/Package.swift"
reject "$compare" "$work/public"
git -C "$work/public" -c user.name=Fixture -c user.email=fixture@example.test commit -qam 'Change package'
reject "$compare" "$work/public"
echo 'invalid' >candidate.dmg
printf '%064d  candidate.dmg\n' 0 >candidate.dmg.sha256
reject "$root/scripts/test-install.sh" candidate.dmg
echo "Release input and checksum guards passed"
