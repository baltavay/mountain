#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
TASHC="${TASHC:-$ROOT/../crystal/rubytest/build/tashc}"
cd "$ROOT"
exec "$TASHC" spec "$@"
