#!/bin/zsh
# Liga o monitor da câmera. O dashboard fica publicado no Firebase: https://monitoria-17714.web.app
cd "$(dirname "$0")"

if [ ! -f firebase-key.json ]; then
  echo "⚠️  firebase-key.json não encontrado: as entradas ficam só no banco local e NÃO aparecem no dashboard online."
fi
echo "Dashboard: https://monitoria-17714.web.app"
open https://monitoria-17714.web.app 2>/dev/null
.venv/bin/python monitorar.py
