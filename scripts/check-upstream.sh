#!/usr/bin/env bash
# Compare the files this plugin deliberately keeps identical to the stock
# Omarchy dock/services. A difference means upstream moved and this fork
# should be re-synced (see the appendix in README.md). Exits 1 on drift.
set -uo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
upstream="${OMARCHY_PATH:-/usr/share/omarchy}"
status=0

check() {
  local ours="$1" theirs="$2"
  if [[ ! -f "$theirs" ]]; then
    echo "MISSING upstream: $theirs"
    status=1
  elif ! diff -q "$ours" "$theirs" >/dev/null; then
    echo "DRIFT: ${ours#"$repo"/} differs from ${theirs#"$upstream"/}"
    diff -u "$theirs" "$ours" | head -n 40 || true
    status=1
  else
    echo "same: ${ours#"$repo"/}"
  fi
}

check "$repo/DockModel.js" "$upstream/shell/plugins/dock/DockModel.js"
check "$repo/AppSearch.js" "$upstream/shell/services/AppSearch.js"

exit "$status"
