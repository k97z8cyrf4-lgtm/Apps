const { describe, test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const playwright = require('playwright');

const read = (file) => fs.readFileSync(path.join(__dirname, file), 'utf8');
const config = { postsPerPage: 10, css: read('../Web/filter.css') };
const filter = `window.__KG_CONFIG = ${JSON.stringify(config)};\n${read('../Web/filter.js')}`;
// iOS startet das Skript, sobald <html> existiert. Playwright ist früher dran, deshalb hier warten.
const script = `(function () {
  const start = () => { ${filter} };
  if (document.documentElement) return start();
  new MutationObserver((_, observer) => {
    if (document.documentElement) { observer.disconnect(); start(); }
  }).observe(document, { childList: true });
})();`;
const mock = read('mock.html');
const browserName = process.env.BROWSER || 'chromium';

let browser;
before(async () => { browser = await playwright[browserName].launch(); });
after(async () => { await browser.close(); });

async function open(url, options = {}) {
  const context = await browser.newContext({ viewport: { width: 390, height: 700 }, ...options.context });
  const page = await context.newPage();
  page.errors = [];
  page.on('pageerror', (error) => page.errors.push(error.message));
  await page.route('**/*', (route) => route.fulfill({
    contentType: 'text/html; charset=utf-8', body: (options.html || ((text) => text))(mock), headers: options.headers || {},
  }));
  await page.addInitScript(() => {
    window.sent = [];
    window.webkit = { messageHandlers: { kg: { postMessage: (m) => window.sent.push(m) } } };
  });
  if (options.before) await page.addInitScript(options.before);
  await page.addInitScript(script);
  await page.goto(`https://www.instagram.com${url}`);
  await page.waitForTimeout(200);
  return page;
}

const visiblePosts = (page) => page.$$eval('article', (all) =>
  all.filter((a) => a.getClientRects().length).map((a) => Number(a.dataset.n)));

async function scrollToEnd(page, rounds = 25) {
  for (let i = 0; i < rounds; i++) {
    await page.evaluate(() => scrollTo(0, document.documentElement.scrollHeight));
    await page.waitForTimeout(90);
  }
}

const range = (from, to) => Array.from({ length: to - from }, (_, i) => from + i);

describe('Filter', { concurrency: 4 }, () => {
  for (const mode of ['observer', 'scroll']) {
    test(`Feed stoppt bei 10 und lädt erst nach "Weiter" nach (${mode})`, async () => {
      const page = await open(`/?mode=${mode}`);
      await scrollToEnd(page);
      assert.deepEqual(await visiblePosts(page), range(0, 10));

      const loads = await page.evaluate(() => window.loads);
      await scrollToEnd(page);
      assert.equal(await page.evaluate(() => window.loads), loads, 'ohne Tippen wird nichts geladen');

      await page.click('#kg-more button');
      await scrollToEnd(page);
      assert.deepEqual(await visiblePosts(page), range(0, 20));
      assert.ok(await page.evaluate(() => window.loads) > loads);
      assert.deepEqual(page.errors, []);
    });
  }

  test('Zählung stimmt, wenn alte Posts aus der Seite entfernt werden', async () => {
    const page = await open('/?virtual');
    await scrollToEnd(page);
    assert.equal(Math.max(...await visiblePosts(page)), 9);
    await page.click('#kg-more button');
    await scrollToEnd(page);
    assert.equal(Math.max(...await visiblePosts(page)), 19);
  });

  test('"Weiter" erscheint erst am Ende und verdeckt den letzten Post nicht', async () => {
    const page = await open('/');
    assert.equal(await page.locator('#kg-more').isVisible(), false);
    await scrollToEnd(page);
    assert.equal(await page.locator('#kg-more').isVisible(), true);
    const gap = await page.evaluate(() => {
      const posts = [...document.querySelectorAll('article')].filter((a) => a.getClientRects().length);
      return document.getElementById('kg-more').getBoundingClientRect().top
        - posts.at(-1).getBoundingClientRect().bottom;
    });
    assert.ok(gap >= 0, `Abstand ${gap}`);
  });

  test('neu geladener Feed zählt von vorn', async () => {
    const page = await open('/');
    await scrollToEnd(page);
    await page.click('#kg-more button');
    await scrollToEnd(page);
    await page.evaluate(() => { scrollTo(0, 0); window.mount('B'); });
    await scrollToEnd(page);
    assert.deepEqual(await visiblePosts(page), range(0, 10));
  });

  test('Reels, Explore und die doppelte Leiste sind weg, Stories bleiben', async () => {
    const page = await open('/');
    for (const href of ['/reels/', '/explore/', '/geheimer.name/']) {
      assert.equal(await page.locator(`a[href="${href}"]`).isVisible(), false, href);
    }
    assert.equal(await page.locator('.stories a').isVisible(), true);
    assert.equal(await page.locator('header a[href="/notifications/"]').isVisible(), true);

    await page.evaluate(() => window.__kg.showNav(true));
    assert.equal(await page.locator('a[href="/geheimer.name/"]').isVisible(), true);
    assert.equal(await page.locator('a[href="/reels/"]').isVisible(), false);
  });

  test('doppelte Leiste wird auch ohne feste Position erkannt', async () => {
    const page = await open('/explore/?nav=layout');
    assert.equal(await page.locator('.bottom a[href="/direct/inbox/"]').isVisible(), false);
    assert.equal(await page.locator('#q').isVisible(), true);
  });

  for (const [nav, before, after] of [['Zusatz', '', '?hl=geheim'], ['ausgeschrieben', 'https://www.instagram.com', '']]) {
    test(`doppelte Leiste wird auch mit anderen Adressen erkannt (${nav})`, async () => {
      const html = (text) => text.replace(/<div class="bottom">[^]*?<\/div>/, (part) =>
        part.replace(/href="([^"]*)"/g, `href="${before}$1${after}"`));
      const page = await open('/', { html });
      assert.equal(await page.locator('.bottom').isVisible(), false);
      assert.deepEqual(await page.evaluate(() => window.sent), [{ type: 'profile', path: '/geheimer.name/' }]);
      const report = await page.evaluate(() => window.__kg.diagnose());
      assert.ok(!report.includes('geheim'));
      assert.equal(report.includes('/reels/?hl'), nav === 'Zusatz');
    });
  }

  test('eigenes Profil wird gemeldet', async () => {
    const page = await open('/');
    assert.deepEqual(await page.evaluate(() => window.sent), [{ type: 'profile', path: '/geheimer.name/' }]);
  });

  test('Posten drückt den Knopf der Seite', async () => {
    const page = await open('/');
    assert.equal(await page.evaluate(() => window.__kg.create()), true);
    assert.equal(await page.evaluate(() => window.created), 1);
  });

  test('auf /explore/ bleibt nur die Suche', async () => {
    const page = await open('/explore/');
    assert.equal(await page.locator('#q').isVisible(), true);
    assert.equal(await page.locator('a[href="/jemand/"]').isVisible(), true);
    assert.equal(await page.locator('a[href="/p/X1/"]').isVisible(), false);
  });

  test('Wechsel ohne Neuladen schaltet den Feed-Filter ab', async () => {
    const page = await open('/');
    await scrollToEnd(page);
    await page.evaluate(() => {
      history.pushState({}, '', '/jemand/');
      document.querySelector('main').innerHTML = '<article data-n="1"><a href="/p/Z/">Z</a></article>';
    });
    await page.waitForTimeout(500);
    assert.equal(await page.locator('#kg-more').isVisible(), false);
    assert.deepEqual(await visiblePosts(page), [1]);
  });

  test('Aussehen greift auch, wenn die Seite <style> verbietet', async () => {
    const page = await open('/', {
      headers: { 'content-security-policy': "default-src 'self'; script-src 'unsafe-inline'; style-src 'self'" },
    });
    assert.equal(await page.locator('a[href="/reels/"]').isVisible(), false);
  });

  test('Diagnose enthält keine persönlichen Daten', async () => {
    const page = await open('/');
    const report = await page.evaluate(() => window.__kg.diagnose());
    assert.match(report, /article/);
    assert.match(report, /\/p\/\*\//);
    for (const secret of ['geheimer', 'Geheimer', 'A0', 'Profilbild', 'Post 1', 'Logo']) {
      assert.ok(!report.includes(secret), secret);
    }
  });

  test('Fehler im Filter legt den nativen Feed nicht lahm', async () => {
    const page = await open('/', { before: () => {
      Element.prototype.getBoundingClientRect = () => { throw new Error('kaputt'); };
    } });
    await page.route('**/api/**', (route) => route.fulfill({ body: '{}' }));
    const answer = await page.evaluate(() => window.__kg.api('/api/v1/feed/reels_tray/'));
    assert.deepEqual(answer, { status: 200, body: '{}' });
  });

  test('nativer Feed darf nur lesen und nur drei Adressen', async () => {
    const page = await open('/');
    const seen = [];
    await page.route('**/api/**', (route) => {
      seen.push([route.request().method(), new URL(route.request().url()).pathname, route.request().headers()['x-ig-app-id']]);
      return route.fulfill({ status: 429, contentType: 'application/json', body: '{"feed_items":[]}' });
    });
    const answer = await page.evaluate(() => window.__kg.api('/api/v1/feed/timeline/?max_id=a'));
    assert.deepEqual(answer, { status: 429, body: '{"feed_items":[]}' });
    assert.deepEqual(seen, [['GET', '/api/v1/feed/timeline/', '936619743392459']]);

    for (const path of ['/api/v1/web/likes/1/like/', '/api/v1/feed/user/1/', 'https://example.com/api/v1/feed/timeline/', '//example.com/api/v1/feed/timeline/']) {
      await assert.rejects(page.evaluate((p) => window.__kg.api(p), path), /nicht erlaubt/, path);
    }
    assert.equal(seen.length, 1);
  });
});
