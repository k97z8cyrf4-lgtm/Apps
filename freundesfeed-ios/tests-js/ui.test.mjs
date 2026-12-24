// Testet Freundesfeed/ui.js in Chromium mit nachgebauten Instagram-Layouts (iPhone-Größe).
// Ausführen: node freundesfeed-ios/tests-js/ui.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const uiScript = fileURLToPath(new URL('../Freundesfeed/ui.js', import.meta.url));

const VW = 393;
const VH = 700;
const links = (hrefs) => hrefs.map((h) => `<a href="${h}" style="display:inline-block;width:40px;height:40px">x</a>`).join('');

async function openPage(browser, body, { path = '/', head = '' } = {}) {
  const page = await browser.newPage({ viewport: { width: VW, height: VH } });
  const html = `<!DOCTYPE html><html><head>${head}<style>body{margin:0}</style></head><body>${body}</body></html>`;
  await page.route('https://www.instagram.com/**', (route) => route.fulfill({ contentType: 'text/html', body: html }));
  await page.addInitScript({ path: uiScript });
  await page.goto(`https://www.instagram.com${path}`);
  await page.evaluate(() => window.__ffRunUI());
  return page;
}

const rect = (page, selector) => page.$eval(selector, (el) => {
  const r = el.getBoundingClientRect();
  return { left: r.left, right: r.right, width: r.width };
});
const display = (page, selector) => page.$eval(selector, (el) => getComputedStyle(el).display);

test('ui.js', async (t) => {
  const browser = await chromium.launch();
  t.after(() => browser.close());

  await t.test('blendet die Tableiste unten aus, nicht aber die Kopfzeile', async () => {
    const page = await openPage(browser, `
      <div id="header" style="position:fixed;top:0;left:0;right:0;height:44px">${links(['/', '/direct/inbox/'])}</div>
      <main style="height:2000px"></main>
      <div id="tabbar" style="position:fixed;bottom:0;left:0;right:0;height:50px">
        ${links(['/', '/explore/', '/reels/', '/create/', '/anna/'])}
      </div>`);
    assert.equal(await display(page, '#tabbar'), 'none');
    assert.notEqual(await display(page, '#header'), 'none');
  });

  await t.test('lässt Linklisten im Inhalt in Ruhe', async () => {
    const page = await openPage(browser, `<div id="list" style="margin-top:600px">${links(['/', '/explore/', '/reels/'])}</div>`);
    assert.notEqual(await display(page, '#list'), 'none');
  });

  await t.test('sperrt das Zoomen und behält viewport-fit', async () => {
    const page = await openPage(browser, '<p>hi</p>', {
      head: '<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=2, viewport-fit=cover">',
    });
    const content = await page.$eval('meta[name=viewport]', (m) => m.content);
    assert.match(content, /viewport-fit=cover/);
    assert.match(content, /maximum-scale=1(,|$)/);
    assert.match(content, /user-scalable=no/);
    assert.doesNotMatch(content, /maximum-scale=2/);
  });

  await t.test('passt ein rechts überstehendes Reel in die Bildschirmbreite ein', async () => {
    const page = await openPage(browser, `
      <div style="width:${VW}px">
        <div id="row" style="display:flex;width:460px;height:${VH}px">
          <video style="width:400px;height:${VH}px;display:block"></video>
          <div style="width:60px"><button id="mute" style="width:40px;height:40px">🔊</button></div>
        </div>
      </div>`, { path: '/reel/ABC/' });
    const row = await rect(page, '#row');
    const mute = await rect(page, '#mute');
    assert.ok(Math.abs(row.left) < 0.5, `left ${row.left}`);
    assert.ok(Math.abs(row.right - VW) < 0.5, `right ${row.right}`);
    assert.ok(mute.right <= VW + 0.5, `Ton-Knopf rechts bei ${mute.right}`);
  });

  await t.test('zentriertes, überstehendes Reel beginnt danach links bei 0', async () => {
    const page = await openPage(browser, `
      <div style="width:${VW}px;display:flex;justify-content:center">
        <div id="row" style="flex:none;width:480px;height:${VH}px"><video style="width:480px;height:${VH}px;display:block"></video></div>
      </div>`, { path: '/reels/XYZ/' });
    const row = await rect(page, '#row');
    assert.ok(Math.abs(row.left) < 0.5 && Math.abs(row.right - VW) < 0.5, JSON.stringify(row));
  });

  await t.test('rührt passende Reels, Karussells und kleine Videos nicht an', async () => {
    const page = await openPage(browser, `
      <div id="fit" style="width:${VW}px;height:${VH}px"><video style="width:${VW}px;height:${VH}px;display:block"></video></div>
      <div style="width:${VW}px;overflow:hidden">
        <div id="track" style="display:flex;width:${VW * 3}px">
          <div style="width:${VW}px"><video style="width:${VW}px;height:650px;display:block"></video></div>
        </div>
      </div>
      <div id="small" style="width:500px"><video style="width:500px;height:200px;display:block"></video></div>`);
    await page.evaluate(() => window.scrollTo(0, 0));
    for (const id of ['#fit', '#track', '#small']) {
      const transform = await page.$eval(id, (el) => el.style.transform);
      assert.equal(transform, '', `${id} wurde verändert`);
    }
  });

  await t.test('nimmt die Anpassung zurück, wenn das Reel wieder passt', async () => {
    const page = await openPage(browser, `
      <div style="width:${VW}px"><div id="row" style="width:460px;height:${VH}px"><video style="width:460px;height:${VH}px;display:block"></video></div></div>`);
    assert.notEqual(await page.$eval('#row', (el) => el.style.transform), '');
    await page.evaluate(() => {
      const row = document.getElementById('row');
      row.style.width = '393px';
      row.querySelector('video').style.width = '393px';
      window.__ffRunUI();
    });
    assert.equal(await page.$eval('#row', (el) => el.style.transform), '');
  });

  await t.test('__ffGo wechselt per Klick auf den (versteckten) Link ohne Neuladen', async () => {
    const page = await openPage(browser, `
      <div style="display:none"><a id="reels" href="/reels/">Reels</a></div>
      <script>
        document.getElementById('reels').addEventListener('click', (e) => {
          e.preventDefault();
          history.pushState({}, '', '/reels/');
        });
        window.__loads = (window.__loads || 0) + 1;
      </script>`);
    assert.equal(await page.evaluate(() => window.__ffGo('/reels/')), true);
    assert.equal(await page.evaluate(() => location.pathname), '/reels/');
    assert.equal(await page.evaluate(() => window.__loads), 1, 'Seite wurde neu geladen');
    assert.equal(await page.evaluate(() => window.__ffGo('/reels/')), true, 'gleicher Tab → nach oben scrollen');
    assert.equal(await page.evaluate(() => window.__ffGo('/gibtsnicht/')), false);
  });
});
