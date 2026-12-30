#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="desktop/Extensible Workflows.app"
root="$app/Contents"
market="$root/Resources/marketplace"
plugin="$market/plugins/workflow"
mkdir -p "$root/MacOS" "$plugin/bin" "$plugin/desktop" "$market/.agents/plugins"
cp desktop/plugin-manager.mjs "$root/Resources/"
cp desktop/Info.plist "$root/"
cp desktop/marketplace.json "$market/.agents/plugins/"
cp -R .codex-plugin skills "$plugin/"
cp .mcp.json package.json server.mjs usage.mjs claude-code.mjs anthropic-review.mjs anthropic-models.json LICENSE NOTICE.md README.md "$plugin/"
cp bin/codex-workflows-mcp "$plugin/bin/"
cp desktop/bridge.mjs desktop/repository.mjs "$plugin/desktop/"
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
cp desktop/AnthropicKeychain.swift "$tmp/main.swift"
swiftc -target arm64-apple-macosx15.0 "$tmp/main.swift" desktop/LocalKey.swift -o "$tmp/helper"
swiftc -target arm64-apple-macosx15.0 -parse-as-library desktop/{Workflow,Projects,GitHub,Issues,Sidebar,Preflight,Settings,Diagnostics,Updates}.swift -o "$tmp/window"
cp "$tmp/helper" "$plugin/bin/AnthropicKeychain"
cp "$tmp/window" "$root/MacOS/Workflow"
codesign --force -s - "$plugin/bin/AnthropicKeychain"
claudeMarket="$root/Resources/claude-marketplace"
claudePlugin="$claudeMarket/plugins/workflow"
mkdir -p "$claudeMarket/.claude-plugin" "$claudePlugin/.claude-plugin"
cp desktop/claude/marketplace.json "$claudeMarket/.claude-plugin/"
cp desktop/claude/plugin.json "$claudePlugin/.claude-plugin/"
cp -R desktop/claude/skills "$plugin/bin" "$plugin/.codex-plugin" "$claudePlugin/"
cp "$plugin/"*.mjs "$plugin/"*.json "$plugin/LICENSE" "$plugin/NOTICE.md" "$claudePlugin/"
codesign --force -s - "$app"
codesign --verify --deep --strict "$app"
# Reusing an existing bundle can leave macOS showing an earlier icon.
touch "$app"
