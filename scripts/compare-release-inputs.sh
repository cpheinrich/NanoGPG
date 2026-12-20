#!/bin/bash
# Compare tracked input paths, contents and executable bits, independent of repository history.
set -euo pipefail
private=$(git rev-parse --show-toplevel)
public=$(git -C "${1:?Specify the clean public source checkout}" rev-parse --show-toplevel)
[[ "$private" != "$public" ]] || { echo "Use two separate checkouts." >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
inputs=(Package.swift LICENSE Resources Sources Tests scripts)
inventory() {
  local root=$1
  local state
  state=$(git -C "$root" status --porcelain)
  [[ -z "$state" ]] || { echo "Dirty release checkout." >&2; exit 1; }
  git -C "$root" ls-tree -r HEAD -- "${inputs[@]}"
}
inventory "$private" >"$work/signer"
inventory "$public" >"$work/public"
test -s "$work/signer"
diff -u "$work/signer" "$work/public"
printf 'Signer %s\nPublic %s\n' "$(git -C "$private" rev-parse HEAD)" "$(git -C "$public" rev-parse HEAD)"
