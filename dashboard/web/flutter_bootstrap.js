{{flutter_js}}
{{flutter_build_config}}

// Sem service worker: com ele o navegador segurava a versão antiga depois de cada deploy.
// O cache agora é controlado pelos cabeçalhos do Firebase Hosting (firebase.json).
if ('serviceWorker' in navigator) {
  navigator.serviceWorker.getRegistrations().then((rs) => rs.forEach((r) => r.unregister()));
}
_flutter.loader.load();
