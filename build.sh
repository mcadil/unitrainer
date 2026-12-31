#!/usr/bin/env sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"

if ! command -v dart >/dev/null 2>&1; then
  echo "ERROR: 'dart' was not found on PATH. Install Flutter/Dart first." >&2
  exit 1
fi

exec dart run "$SCRIPT_DIR/tool/build.dart" "$@"
