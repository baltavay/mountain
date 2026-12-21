#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
STONEC="${STONEC:-$ROOT/../stone/build/stonec}"
cd "$ROOT"
exec "$STONEC" spec "$@"
