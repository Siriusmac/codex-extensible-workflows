#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exe="$root/desktop/Extensible Workflows.app/Contents/MacOS/Workflow"
if [ "${1:-}" = "--build-only" ]; then exec "$root/scripts/build-mac.sh"; fi
if [ ! -x "$exe" ] || [ -n "$(find "$root/desktop" "$root/skills" "$root/bin" "$root/"*.mjs "$root/anthropic-models.json" -name '*.app' -prune -o -type f -newer "$exe" -print -quit)" ]; then
  "$root/scripts/build-mac.sh"
fi
cd "${1:-$root}"
exec "$exe" "$PWD"
