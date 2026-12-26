#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=desktop/Workflow.app
root="$app/Contents"
market="$root/Resources/marketplace"
plugin="$market/plugins/workflow"
mkdir -p "$root/MacOS" "$plugin/bin" "$plugin/desktop" "$market/.agents/plugins"
cp desktop/Info.plist "$root/"
cp desktop/marketplace.json "$market/.agents/plugins/"
cp -R .codex-plugin skills "$plugin/"
cp .mcp.json package.json server.mjs anthropic-review.mjs anthropic-models.json LICENSE NOTICE.md README.md "$plugin/"
cp bin/codex-workflows-mcp "$plugin/bin/"
cp desktop/bridge.mjs "$plugin/desktop/"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
icons="$tmp/Workflow.iconset"
mkdir "$icons"
for n in 16 32 128 256 512; do
  for scale in 1 2; do
    suffix=""
    if [[ $scale == 2 ]]; then suffix=@2x; fi
    size=$((n*scale))
    sips -z "$size" "$size" desktop/Workflow.png --out "$icons/icon_${n}x${n}${suffix}.png" >/dev/null
  done
done
node scripts/icon.mjs "$icons" "$root/Resources/Workflow.icns"
for arch in arm64 x86_64; do
  swiftc -target "$arch-apple-macosx15.0" desktop/AnthropicKeychain.swift -o "$tmp/helper-$arch"
  swiftc -target "$arch-apple-macosx15.0" -parse-as-library desktop/Workflow.swift -o "$tmp/window-$arch"
done
lipo -create "$tmp"/helper-* -output "$plugin/bin/AnthropicKeychain"
lipo -create "$tmp"/window-* -output "$root/MacOS/Workflow"
codesign --force -s - "$plugin/bin/AnthropicKeychain"
codesign --force -s - "$app"
codesign --verify --deep --strict "$app"
