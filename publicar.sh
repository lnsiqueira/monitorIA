#!/bin/zsh
# Gera o dashboard web e publica no Firebase Hosting.
# Cada publicação ganha um código próprio no endereço do app, para o navegador nunca usar uma versão antiga.
set -e
cd "$(dirname "$0")"

(cd dashboard && flutter build web --release)

versao=$(date +%Y%m%d%H%M%S)
sed -i '' "s|src=\"flutter_bootstrap.js\"|src=\"flutter_bootstrap.js?v=$versao\"|" dashboard/build/web/index.html
grep -q "flutter_bootstrap.js?v=$versao" dashboard/build/web/index.html

firebase deploy --only hosting --project monitoria-17714
echo "Publicado: https://monitoria-17714.web.app (build $versao)"
