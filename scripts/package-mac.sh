#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-mac.sh
version=$(node -p 'require("./package.json").version')
mkdir -p dist
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pkg="$tmp/Workflow-$version"
mkdir "$pkg"
ditto desktop/Workflow.app "$pkg/Workflow.app"
cp desktop/Installa.command desktop/LEGGIMI.txt "$pkg/"
ditto -c -k --norsrc --keepParent "$pkg" "dist/Workflow-$version-macOS.zip"
