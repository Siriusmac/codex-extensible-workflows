#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-mac.sh
version=$(node -p 'require("./package.json").version')
mkdir -p dist
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pkg="$tmp/Extensible-Workflows-$version"
mkdir "$pkg"
ditto "desktop/Extensible Workflows.app" "$pkg/Extensible Workflows.app"
cp desktop/Installa.command desktop/LEGGIMI.txt "$pkg/"
ditto -c -k --norsrc --keepParent "$pkg" "dist/Extensible-Workflows-$version-arm64.zip"
