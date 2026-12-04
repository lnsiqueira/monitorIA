{{flutter_js}}
{{flutter_build_config}}

// Sem service worker: com ele o navegador segurava a versão antiga depois de cada deploy.
// O cache agora é controlado pelos cabeçalhos do Firebase Hosting (firebase.json).
if ('serviceWorker' in navigator) {
  navigator.serviceWorker.getRegistrations().then((rs) => rs.forEach((r) => r.unregister()));
}
// Cada build tem um código próprio no endereço do main.dart.js: o navegador nunca reaproveita um app antigo.
for (const b of _flutter.buildConfig.builds) {
  if (b.mainJsPath) b.mainJsPath += '?v=' + {{flutter_service_worker_version}};
}
_flutter.loader.load();
