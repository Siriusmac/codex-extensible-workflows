#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-mac.sh
plist="desktop/Extensible Workflows.app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
if hotfix=$(plutil -extract EWHotfix raw "$plist" 2>/dev/null); then
  [[ "$hotfix" =~ ^[1-9][0-9]{0,5}$ ]] || exit 1
  version="$version.$hotfix"
fi
mkdir -p dist
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pkg="$tmp/Extensible-Workflows-$version"
mkdir "$pkg"
ditto "desktop/Extensible Workflows.app" "$pkg/Extensible Workflows.app"
cp desktop/Installa.command desktop/LEGGIMI.txt "$pkg/"
ditto -c -k --norsrc --keepParent "$pkg" "dist/Extensible-Workflows-$version-arm64.zip"
