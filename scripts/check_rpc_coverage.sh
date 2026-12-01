#!/usr/bin/env bash
# Verify the RPC contract surface stays wired.
#
# Every `METHOD_*` constant declared in packages/contracts must be referenced
# by a server-side package (host, runtime node/transport, providers) and no two
# constants may share the same wire string. This catches a method added to the
# contract but never dispatched, which unit tests alone cannot see.
#
# Usage: scripts/check_rpc_coverage.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

grep -rhoE 'pub const METHOD_[A-Z0-9_]+ *: *String *= *"[^"]+"' packages/contracts/*.mbt |
  sed -E 's/^pub const ([A-Z0-9_]+) *: *String *= *"([^"]+)"$/\1	\2/' |
  sort -u >"$tmp/methods.tsv"

if [[ ! -s "$tmp/methods.tsv" ]]; then
  echo "check_rpc_coverage: no METHOD_* constants found" >&2
  exit 1
fi

cut -f2 "$tmp/methods.tsv" | sort | uniq -d >"$tmp/dups"
if [[ -s "$tmp/dups" ]]; then
  echo "check_rpc_coverage: duplicate method strings:" >&2
  sed 's/^/  /' "$tmp/dups" >&2
  fail=1
fi

# Methods that are deliberately contract-only: they are listed in the
# contracts so the node-local CLI/API can share the name, but they are never
# dispatched over the paired transport. Keep this list short and documented.
#   runtime.credential.enroll — node-local registration; the primary must never
#   send a secret, so the node enrolls through its CLI instead of an RPC
#   handler (see contracts/credential.mbt: runtime_credential_control_methods).
local_only=" METHOD_RUNTIME_CREDENTIAL_ENROLL "

while IFS=$'\t' read -r name wire; do
  case "$local_only" in
    *" $name "*)
      continue
      ;;
  esac
  if ! grep -rq "$name" --include='*.mbt' services packages/providers packages/host-client; then
    echo "check_rpc_coverage: $name ($wire) has no server-side handler" >&2
    fail=1
  fi
done <"$tmp/methods.tsv"

count="$(wc -l <"$tmp/methods.tsv" | tr -d ' ')"
if [[ "$fail" -eq 0 ]]; then
  echo "check_rpc_coverage: $count method constants are wired"
fi
exit "$fail"
