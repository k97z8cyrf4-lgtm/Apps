// Läuft in jeder Instagram-Seite, bevor deren eigener Code startet.
// Orientiert sich an Links und Struktur, nicht an Klassennamen (die ändern sich ständig).
(function () {
  'use strict';
  if (window.__kg) return;

  const config = Object.assign({ postsPerPage: 10, css: '' }, window.__KG_CONFIG);
  const root = document.documentElement;

  // Erste Pfadteile, die keine Profile sind.
  const RESERVED = new Set([
    'about', 'accounts', 'api', 'ar', 'auth_platform', 'challenge', 'create', 'developer',
    'direct', 'directory', 'emails', 'explore', 'help', 'legal', 'notifications', 'p',
    'press', 'privacy', 'reel', 'reels', 'stories', 'terms', 'tv', 'web', 'your_activity',
  ]);

  // Einzige Stelle mit Texten: Der Knopf zum Posten hat keinen Link.
  const CREATE_LABELS = new Set([
    'new post', 'create', 'neuer beitrag', 'neuer post', 'erstellen', 'beitrag erstellen',
  ]);

  let limit = config.postsPerPage;
  let nextIndex = 0;
  let indexByCode = new Map();
  let infoByElement = new WeakMap();
  let lastAllowed = null;
  let atLimit = false;
  let reportedProfile = null;
  let bar = null;

  const isHome = () => location.pathname === '/';

  function post(message) {
    const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.kg;
    if (handler) handler.postMessage(message);
  }

  // --- Aussehen ---------------------------------------------------------------

  let style = null;
  function ensureStyle() {
    if (style && style.isConnected) return;
    style = document.createElement('style');
    style.textContent = config.css;
    (document.head || root).appendChild(style);
    // Verbietet die Seite <style>-Elemente, geht es über ein Stylesheet-Objekt.
    if (!style.sheet && 'adoptedStyleSheets' in document) {
      const sheet = new CSSStyleSheet();
      sheet.replaceSync(config.css);
      document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
    }
  }

  function setFlag(element, name, on) {
    if (on && !element.hasAttribute(name)) element.setAttribute(name, '');
    if (!on && element.hasAttribute(name)) element.removeAttribute(name);
  }

  // --- Leiste von Instagram ---------------------------------------------------

  function isBottomBar(element) {
    const box = element.getBoundingClientRect();
    return box.height > 0 && box.height < 140 && box.bottom >= innerHeight - 40;
  }

  // Nur der Pfad zählt: Instagram hängt je nach Seite Zusätze an oder schreibt die Adresse aus.
  function pathOf(anchor) {
    try {
      const url = new URL(anchor.getAttribute('href'), location.origin);
      return url.origin === location.origin ? url.pathname : null;
    } catch {
      return null;
    }
  }

  const linksTo = (node, pattern) =>
    [...node.querySelectorAll('a[href]')].filter((anchor) => pattern.test(pathOf(anchor) || ''));

  function findNav() {
    const marked = document.querySelector('[data-kg-nav]');
    if (marked) return marked;

    for (const anchor of linksTo(document, /^\/(reels|explore)\/?$/)) {
      let node = anchor.parentElement;
      while (node && node !== document.body && !linksTo(node, /^\/$/).length) {
        node = node.parentElement;
      }
      // Das größte Element nehmen, das noch flach ist und unten sitzt. Je nach Seite klebt
      // die Leiste per position oder steht einfach am Ende des Layouts.
      let nav = null;
      while (node && node !== document.body && isBottomBar(node)) {
        nav = node;
        node = node.parentElement;
      }
      if (nav) {
        nav.setAttribute('data-kg-nav', '');
        return nav;
      }
    }
    return null;
  }

  function updateNav() {
    const nav = findNav();
    if (!nav) return;
    for (const anchor of nav.querySelectorAll('a[href]')) {
      const match = /^\/([A-Za-z0-9._]{1,30})\/$/.exec(pathOf(anchor) || '');
      if (!match || RESERVED.has(match[1])) continue;
      const path = match[0];
      if (path !== reportedProfile) {
        reportedProfile = path;
        post({ type: 'profile', path });
      }
      return;
    }
  }

  // --- Feed -------------------------------------------------------------------

  function resetFeed() {
    limit = config.postsPerPage;
    nextIndex = 0;
    indexByCode = new Map();
    infoByElement = new WeakMap();
  }

  function codeOf(article) {
    const link = article.querySelector('a[href*="/p/"], a[href*="/reel/"]');
    const match = link && /\/(?:p|reel)\/([A-Za-z0-9_-]+)/.exec(link.getAttribute('href'));
    return match ? match[1] : null;
  }

  // Jeder Post behält seine Nummer, auch wenn Instagram Elemente entfernt oder wiederverwendet.
  function indexOf(article) {
    const code = codeOf(article);
    const known = infoByElement.get(article);

    if (code && indexByCode.has(code)) {
      const index = indexByCode.get(code);
      infoByElement.set(article, { code, index });
      return index;
    }
    if (known && (!code || !known.code)) {
      // Platzhalter, der inzwischen (oder noch nicht) einen Link hat.
      if (code) indexByCode.set(code, known.index);
      infoByElement.set(article, { code: code || known.code, index: known.index });
      return known.index;
    }
    const index = nextIndex++;
    if (code) indexByCode.set(code, index);
    infoByElement.set(article, { code, index });
    return index;
  }

  const isKnown = (article) => {
    const code = codeOf(article);
    return code ? indexByCode.has(code) : infoByElement.has(article);
  };

  function mustStay(element) {
    const keep = '[role="dialog"], [data-kg-nav], #kg-more';
    return element.matches(keep) || element.querySelector(keep) !== null;
  }

  function updateFeed() {
    const articles = [...document.querySelectorAll('main article')]
      .filter((article) => !article.parentElement.closest('article'));

    if (!articles.length) {
      atLimit = false;
      lastAllowed = null;
      return;
    }

    // Komplett neue Posts heißt: Der Feed wurde neu geladen, also von vorn zählen.
    if (nextIndex > 0 && !articles.some(isKnown)) resetFeed();

    const allowed = [];
    const cut = new Set();
    for (const article of articles) {
      if (indexOf(article) < limit) allowed.push(article);
      else cut.add(article);
    }

    atLimit = nextIndex >= limit;
    const last = allowed[allowed.length - 1] || null;

    if (atLimit && last) {
      // Alles hinter dem letzten Post ausblenden, auch das Element, das neue Posts nachlädt.
      const end = last.closest('main');
      for (let node = last; node && node !== end; node = node.parentElement) {
        for (let next = node.nextElementSibling; next; next = next.nextElementSibling) {
          if (!mustStay(next)) cut.add(next);
        }
      }
    }

    for (const element of document.querySelectorAll('[data-kg-cut]')) {
      if (!cut.has(element)) element.removeAttribute('data-kg-cut');
    }
    cut.forEach((element) => setFlag(element, 'data-kg-cut', true));

    if (lastAllowed && lastAllowed !== last) lastAllowed.removeAttribute('data-kg-last');
    if (last) setFlag(last, 'data-kg-last', atLimit);
    lastAllowed = last;
  }

  const distanceToEnd = () =>
    lastAllowed && lastAllowed.isConnected
      ? lastAllowed.getBoundingClientRect().bottom - innerHeight
      : Infinity;

  function updateBar() {
    const visible = isHome() && atLimit && distanceToEnd() < 0;
    if (!bar) {
      if (!visible) return;
      bar = document.createElement('div');
      bar.id = 'kg-more';
      const text = document.createElement('span');
      const button = document.createElement('button');
      button.type = 'button';
      button.textContent = 'Weiter';
      button.addEventListener('click', showMore);
      bar.append(text, button);
    }
    if (!bar.isConnected) root.appendChild(bar);
    if (visible) bar.firstChild.textContent = `${limit} Posts gesehen. Noch ${config.postsPerPage}?`;
    bar.classList.toggle('kg-visible', visible);
  }

  function showMore() {
    limit += config.postsPerPage;
    update();
    // Falls Instagram auf Scrollen statt auf Sichtbarkeit reagiert.
    window.dispatchEvent(new Event('scroll'));
  }

  // Als Erster registriert: Am Seitenende erfährt Instagram nichts vom Scrollen und lädt nichts nach.
  window.addEventListener('scroll', (event) => {
    if (!isHome()) return;
    updateBar();
    if (atLimit && distanceToEnd() < innerHeight * 2) event.stopImmediatePropagation();
  }, { capture: true, passive: true });

  // --- Ablauf -----------------------------------------------------------------

  // Ein Fehler im Filter darf weder die Seite noch den nativen Feed lahmlegen.
  let filterError = null;
  function update() {
    try {
      applyFilter();
    } catch (error) {
      filterError = String(error);
    }
  }

  let shownPath = null;
  function applyFilter() {
    ensureStyle();
    shownPath = location.pathname;
    root.classList.toggle('kg-home', isHome());
    root.classList.toggle('kg-explore', /^\/explore\/?$/.test(shownPath));
    updateNav();
    if (isHome()) updateFeed();
    updateBar();
  }

  let scheduled = false;
  function schedule() {
    if (scheduled) return;
    scheduled = true;
    requestAnimationFrame(() => {
      scheduled = false;
      update();
    });
  }

  new MutationObserver(schedule).observe(root, { childList: true, subtree: true });
  window.addEventListener('popstate', schedule);
  window.addEventListener('resize', schedule);
  setInterval(() => { if (location.pathname !== shownPath) schedule(); }, 300);
  update();

  // --- Wird von der App aufgerufen ----------------------------------------------

  function create() {
    for (const icon of document.querySelectorAll('svg[aria-label]')) {
      if (!CREATE_LABELS.has(icon.getAttribute('aria-label').trim().toLowerCase())) continue;
      const target = icon.closest('a, button, [role="button"], [role="link"]');
      if (!target) continue;
      target.click();
      return true;
    }
    return false;
  }

  function showNav(on) {
    root.classList.toggle('kg-show-nav', on);
  }

  // Beschreibt nur den Aufbau der Seite. Keine Texte, Namen, Bilder oder Kennungen.
  const PATH_WORDS = new Set([
    ...RESERVED, 'activity', 'audio', 'edit', 'followers', 'following', 'highlights', 'inbox',
    'locations', 'login', 'people', 'saved', 'search', 'select', 't', 'tagged', 'tags',
  ]);

  function pathPattern(href) {
    let url;
    try { url = new URL(href, location.origin); } catch { return '?'; }
    if (url.origin !== location.origin) return 'extern';
    const parts = url.pathname.split('/').filter(Boolean);
    // Von Zusätzen nur die Namen, nie die Werte.
    const extras = [...url.searchParams.keys()].filter((key) => /^[a-z_]{1,20}$/.test(key)).slice(0, 4);
    return '/' + parts.map((part) => (PATH_WORDS.has(part) ? part : '*') + '/').join('')
      + (extras.length ? `?${extras.join('&')}` : '') + (url.hash ? '#' : '');
  }

  function diagnose() {
    const lines = [
      `Seite ${pathPattern(location.href)}`,
      `Fenster ${innerWidth}x${innerHeight}`,
      `Filterfehler ${filterError || 'keiner'}`,
      `Posts ${nextIndex}, erlaubt ${limit}, Ende ${atLimit}`,
      `Leiste ${findNav() ? 'gefunden' : 'fehlt'}, Profil ${reportedProfile ? 'gefunden' : 'fehlt'}`,
    ];
    const skip = new Set(['SCRIPT', 'STYLE', 'LINK', 'TEMPLATE', 'NOSCRIPT', 'path', 'g', 'circle', 'line', 'polygon', 'polyline', 'rect']);

    (function walk(element, depth, wrappers) {
      if (lines.length > 500 || skip.has(element.tagName) || element.id === 'kg-more') return;
      const facts = [];
      const role = element.getAttribute('role');
      if (role && /^[a-z]+$/.test(role)) facts.push(`role=${role}`);
      if (element.tagName === 'A') facts.push(pathPattern(element.getAttribute('href') || ''));
      for (const flag of ['nav', 'cut', 'last']) {
        if (element.hasAttribute(`data-kg-${flag}`)) facts.push(`kg-${flag}`);
      }
      const position = getComputedStyle(element).position;
      if (position === 'fixed' || position === 'sticky') facts.push(position);

      const children = [...element.children];
      if (element.tagName === 'DIV' && !facts.length && children.length === 1) {
        walk(children[0], depth, wrappers + 1);
        return;
      }
      const box = element.getBoundingClientRect();
      const prefix = wrappers ? `div*${wrappers} > ` : '';
      const size = `${Math.round(box.width)}x${Math.round(box.height)}`;
      lines.push(`${' '.repeat(depth)}${prefix}${element.tagName.toLowerCase()} ${size} ${facts.join(' ')}`.trimEnd());
      children.forEach((child) => walk(child, depth + 1, 0));
    })(document.body, 0, 0);

    return lines.join('\n');
  }

  // Für den nativen Feed. Nur lesend und nur diese drei Adressen, wie die Website selbst sie nutzt.
  const READABLE = /^\/api\/v1\/feed\/(timeline|reels_tray|reels_media)\/(\?|$)/;

  async function api(path) {
    if (!READABLE.test(path)) throw new Error('Adresse nicht erlaubt');
    const token = /(?:^|; )csrftoken=([^;]+)/.exec(document.cookie);
    const response = await fetch(path, {
      credentials: 'same-origin',
      headers: {
        'X-CSRFToken': token ? token[1] : '',
        'X-IG-App-ID': '936619743392459',
        'X-Requested-With': 'XMLHttpRequest',
      },
      signal: AbortSignal.timeout(20000),
    });
    return { status: response.status, body: await response.text() };
  }

  window.__kg = { create, showNav, diagnose, api };
})();
