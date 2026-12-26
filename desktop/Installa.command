#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
fail() { echo "$1" >&2; exit 1; }
[[ $(sw_vers -productVersion | cut -d. -f1) -ge 15 ]] || fail "Serve macOS 15 o successivo."
cli=${CODEX_BIN:-}
for f in "$cli" "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex" "/Applications/Codex.app/Contents/Resources/codex" "$(command -v codex || true)"; do
  if [[ -x "$f" && -f "$f" ]]; then cli="$f"; break; fi
done
[[ -x "$cli" ]] || fail "Installa prima ChatGPT con Codex oppure Codex CLI."
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
node_bin="${CODEX_WORKFLOWS_NODE:-$(command -v node || true)}"
if [[ ! -x "$node_bin" ]]; then node_bin="$HOME/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/bin/node"; fi
[[ -x "$node_bin" ]] && "$node_bin" -e 'let [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||a===22&&b>=19?0:1)' || fail "Serve Node.js 22.19 o successivo."
git --version >/dev/null || fail "Serve Git."
codesign --verify --deep --strict Workflow.app
dest="$HOME/Applications/Workflow.app"
mkdir -p "$HOME/Applications"
backup=""
if [[ -e "$dest" ]]; then
  [[ ! -L "$dest" && $(/usr/libexec/PlistBuddy -c Print:CFBundleIdentifier "$dest/Contents/Info.plist") == local.codex.extensible-workflows ]] || fail "Esiste un'altra app con questo nome."
  backup=$(mktemp -d "$HOME/Applications/Workflow-backup.XXXXXXXX")
  mv "$dest" "$backup/"
  echo "Versione precedente conservata in $backup"
fi
restore() {
  echo "Installazione non riuscita. Controlla il messaggio di Codex."
  if [[ -d "$backup/Workflow.app" && -n "$backup" ]]; then
    [[ ! -e "$dest" ]] || mv "$dest" "$backup/Installazione-incompleta.app"
    mv "$backup/Workflow.app" "$dest"
  fi
}
trap restore ERR
ditto Workflow.app "$dest"
codesign --verify --deep --strict "$dest"
market="$dest/Contents/Resources/marketplace"
"$cli" plugin marketplace add "$market" --json
"$cli" plugin add codex-extensible-workflows@workflow-desktop --json
trap - ERR
echo "Workflow installato. Avvia una nuova sessione Codex per caricare il plugin."
if "$cli" plugin list --json | "$node_bin" -e 'let list=JSON.parse(require("fs").readFileSync(0)).installed; process.exit(list.some(x=>x.enabled&&x.name==="codex-extensible-workflows"&&x.marketplaceName!=="workflow-desktop")?0:1)'; then
  echo "È attiva anche una versione precedente. Disattiva la copia del vecchio marketplace in Codex per evitare duplicati."
fi
echo "Apri Workflow da Applicazioni nella tua cartella utente. Configura Anthropic nelle impostazioni."
