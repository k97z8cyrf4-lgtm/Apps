// Freundesfeed: passt die Instagram-Website an die App an.
// - blendet Instagrams Tableiste unten aus (die App hat eine eigene)
// - sperrt das Zoomen (sonst bleibt die Seite z. B. nach dem Tippen gezoomt)
// - passt bildschirmhohe Reels, die rechts überstehen, in die Bildschirmbreite ein
// - __ffGo(pfad): wechselt per Klick auf Instagrams eigenen Link, ohne neu zu laden
(() => {
  if (window.__ffUI) return;
  window.__ffUI = true;

  // --- Zoom sperren --------------------------------------------------------
  const lockViewport = () => {
    if (!document.head) return;
    let meta = document.querySelector('meta[name="viewport"]');
    if (!meta) {
      meta = document.createElement('meta');
      meta.name = 'viewport';
      document.head.appendChild(meta);
    }
    const content = meta.getAttribute('content') || '';
    if (/user-scalable\s*=\s*no/.test(content) && /maximum-scale\s*=\s*1(\.0)?(\s|,|$)/.test(content)) return;
    const parts = content.split(',').map((p) => p.trim())
      .filter((p) => p && !/^(minimum-scale|maximum-scale|user-scalable)\s*=/.test(p));
    if (!parts.some((p) => p.startsWith('width='))) parts.unshift('width=device-width');
    if (!parts.some((p) => p.startsWith('initial-scale='))) parts.push('initial-scale=1');
    parts.push('minimum-scale=1', 'maximum-scale=1', 'user-scalable=no');
    meta.setAttribute('content', parts.join(', '));
  };

  // --- Instagrams Tableiste ausblenden ----------------------------------------
  const NAV_LINKS = 'a[href="/"], a[href="/explore/"], a[href="/reels/"]';
  let hiddenBar = null;

  const hideTabBar = () => {
    if (hiddenBar && hiddenBar.isConnected && hiddenBar.style.display === 'none') return;
    hiddenBar = null;
    const vh = window.innerHeight;
    for (const link of document.querySelectorAll(NAV_LINKS)) {
      for (let el = link.parentElement; el && el !== document.body; el = el.parentElement) {
        const position = getComputedStyle(el).position;
        if (position !== 'fixed' && position !== 'sticky') continue;
        const rect = el.getBoundingClientRect();
        if (rect.bottom >= vh - 4 && rect.height > 0 && rect.height <= 140 && el.querySelectorAll('a[href]').length >= 3) {
          el.style.setProperty('display', 'none', 'important');
          el.setAttribute('data-ff-hidden', 'tabbar');
          hiddenBar = el;
          return;
        }
      }
    }
  };

  // --- Reels einpassen --------------------------------------------------------
  const fitted = new Set();

  const fitReels = () => {
    const vw = document.documentElement.clientWidth || window.innerWidth;
    const vh = window.innerHeight;
    const chosen = new Set();

    for (const video of document.querySelectorAll('video')) {
      const vr = video.getBoundingClientRect();
      // Nur große Player (Reels-Ansicht), keine kleinen Feed- oder Chat-Vorschauen.
      if (vr.height < vh * 0.55 || vr.bottom <= 0 || vr.top >= vh) continue;

      let target = null;
      for (let el = video.parentElement; el && el !== document.body; el = el.parentElement) {
        const width = el.offsetWidth; // Breite ohne Transform
        if (width > vw * 1.6) { target = null; break; } // Karussell o. Ä. – nicht anfassen
        if (width > vw + 1) { target = el; continue; }
        if (target) break;
      }
      if (target) chosen.add(target);
    }

    for (const el of fitted) {
      if (!chosen.has(el)) {
        el.style.removeProperty('transform');
        el.style.removeProperty('transform-origin');
        fitted.delete(el);
      }
    }
    for (const el of chosen) {
      el.style.removeProperty('transform');
      const rect = el.getBoundingClientRect();
      const scale = vw / rect.width;
      el.style.setProperty('transform-origin', '0 0', 'important');
      el.style.setProperty('transform', `translateX(${-rect.left}px) scale(${scale})`, 'important');
      fitted.add(el);
    }
  };

  // --- Schneller Tabwechsel ---------------------------------------------------
  window.__ffGo = (path) => {
    if (location.pathname === path) {
      window.scrollTo({ top: 0, behavior: 'smooth' });
      return true;
    }
    const link = document.querySelector(`a[href="${path}"]`);
    if (!link) return false;
    link.click();
    return true;
  };
  // --- Gedrosselt ausführen ---------------------------------------------------
  let timer = 0;
  let lastRun = 0;
  const run = () => {
    timer = 0;
    lastRun = Date.now();
    try { lockViewport(); } catch (_) {}
    try { hideTabBar(); } catch (_) {}
    try { fitReels(); } catch (_) {}
  };
  const schedule = () => {
    if (timer) return;
    const wait = Math.max(0, 500 - (Date.now() - lastRun));
    timer = setTimeout(() => requestAnimationFrame(run), wait);
  };
  window.__ffRunUI = run; // für Tests

  new MutationObserver(schedule).observe(document, { childList: true, subtree: true });
  addEventListener('DOMContentLoaded', run);
  addEventListener('resize', schedule);
  document.addEventListener('loadedmetadata', schedule, true);
  document.addEventListener('play', schedule, true);

})();
