// Freundesfeed: meldet Seitenwechsel der Instagram-Web-App an die native App.
// Instagram wechselt Seiten meist per history.pushState, ohne neu zu laden –
// deshalb werden pushState/replaceState/popstate abgefangen (plus Abfrage als Sicherheitsnetz).
(() => {
  if (window.__ffInstalled) return;
  window.__ffInstalled = true;

  let last = null;
  const report = (kind) => {
    const path = location.pathname;
    if (kind !== 'load' && path === last) return;
    last = path;
    try {
      window.webkit.messageHandlers.ff.postMessage({ kind, path, host: location.hostname });
    } catch (_) {
      // Außerhalb der App (kein Message-Handler) – ignorieren.
    }
  };

  for (const [name, kind] of [['pushState', 'push'], ['replaceState', 'replace']]) {
    const original = history[name];
    history[name] = function (...args) {
      const result = original.apply(this, args);
      report(kind);
      return result;
    };
  }

  addEventListener('popstate', () => report('pop'));
  setInterval(() => report('poll'), 1000);

  window.__ffPause = () => {
    document.querySelectorAll('video, audio').forEach((media) => {
      try { media.pause(); } catch (_) {}
    });
  };

  report('load');
})();
