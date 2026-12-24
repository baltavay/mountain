#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
if [ -z "${STONEC:-}" ]; then
  if command -v stonec >/dev/null 2>&1; then
    STONEC="$(command -v stonec)"
  else
    STONEC="$ROOT/../stone/build/stonec"
  fi
fi
export STONEC
cd "$ROOT"
exec "$STONEC" spec "$@"
