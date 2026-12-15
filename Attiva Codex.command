#!/bin/zsh
set -eu
cd "${0:A:h}"
export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
[[ -x bin/mac-use && -x bin/mac-use-menu ]] || ./build.sh
bin/mac-use --selftest
if codex mcp get mac-use >/dev/null 2>&1; then
    echo "Configurazione mac-use già presente, non viene sovrascritta."
    codex mcp get mac-use
else
    codex mcp add mac-use -- "$PWD/bin/mac-use"
fi
echo "macOS può chiedere Accessibilità e Registrazione schermo. Concedile solo al processo usato per questa configurazione."
bin/mac-use --permissions
./'Menu MCP.command'
echo "Riavvia Codex e chiedi di usare mac-use status. Il permesso del Terminale può differire da quello richiesto da Codex."
echo "Accesso remoto disattivato."
