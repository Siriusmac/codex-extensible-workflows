#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
fail() { echo "$1" >&2; exit 1; }
[[ $(sw_vers -productVersion | cut -d. -f1) -ge 15 ]] || fail "Serve macOS 15 o successivo."
[[ $(uname -m) == arm64 || $(sysctl -n hw.optional.arm64 2>/dev/null || true) == 1 ]] || fail "Serve un Mac con Apple Silicon."
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
node_bin=${CODEX_WORKFLOWS_NODE:-$(command -v node || true)}
if [[ ! -x "$node_bin" ]]; then node_bin="$HOME/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/bin/node"; fi
[[ -x "$node_bin" ]] && "$node_bin" -e 'let [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||a===22&&b>=19?0:1)' || fail "Serve Node.js 22.19 o successivo."
git --version >/dev/null || fail "Serve Git."
app="Extensible Workflows.app"
codesign --verify --deep --strict "$app"
dest="$HOME/Applications/$app"
legacy="$HOME/Applications/Workflow.app"
mkdir -p "$HOME/Applications"
previous="$dest"
if [[ ! -e "$dest" && ! -L "$dest" && -d "$legacy" && ! -L "$legacy" ]] &&
  [[ $(/usr/libexec/PlistBuddy -c Print:CFBundleIdentifier "$legacy/Contents/Info.plist" 2>/dev/null) == local.codex.extensible-workflows ]]; then
  previous="$legacy"
fi
backup=""
if [[ -e "$previous" || -L "$previous" ]]; then
  [[ ! -L "$previous" && $(/usr/libexec/PlistBuddy -c Print:CFBundleIdentifier "$previous/Contents/Info.plist") == local.codex.extensible-workflows ]] || fail "Esiste un'altra app con questo nome."
  backup=$(mktemp -d "$HOME/Applications/Workflow-backup.XXXXXXXX")
  mv "$previous" "$backup/"
  echo "Versione precedente conservata in $backup"
fi
restore() {
  echo "Installazione non riuscita."
  if [[ -n "$backup" && -d "$backup/${previous##*/}" ]]; then
    [[ ! -e "$dest" ]] || mv "$dest" "$backup/Installazione-incompleta.app"
    mv "$backup/${previous##*/}" "$previous"
  fi
}
trap restore ERR
ditto "$app" "$dest"
codesign --verify --deep --strict "$dest"
# Existing toolbar actions and local marketplace registrations use the old path.
if [[ "$previous" == "$legacy" ]]; then ln -s "$dest" "$legacy"; fi
trap - ERR
echo "Extensible Workflows installata in $dest."
echo "Apri Impostazioni (⌘,) per scegliere tra API e plugin. Usa Installa o aggiorna plugin anche se avevi una versione precedente."
