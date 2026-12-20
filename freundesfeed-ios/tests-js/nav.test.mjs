// Testet Freundesfeed/nav.js in Chromium: meldet es Seitenwechsel wie erwartet?
// Ausführen: node freundesfeed-ios/tests-js/nav.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const navScript = fileURLToPath(new URL('../Freundesfeed/nav.js', import.meta.url));

// Stellt den nativen Message-Handler nach und sammelt die Meldungen.
const stubHandler = () => {
  window.__msgs = [];
  window.webkit = { messageHandlers: { ff: { postMessage: (m) => window.__msgs.push(m) } } };
};

async function openPage(browser, path = '/direct/inbox/') {
  const page = await browser.newPage();
  await page.route('https://www.instagram.com/**', (route) =>
    route.fulfill({ contentType: 'text/html', body: '<!DOCTYPE html><video id="v"></video>' }));
  await page.addInitScript(stubHandler);
  await page.addInitScript({ path: navScript });
  await page.goto(`https://www.instagram.com${path}`);
  return page;
}

const messages = (page) => page.evaluate(() => window.__msgs.map(({ kind, path }) => `${kind} ${path}`));

test('nav.js', async (t) => {
  const browser = await chromium.launch();
  t.after(() => browser.close());

  await t.test('meldet den ersten Seitenaufruf mit Host', async () => {
    const page = await openPage(browser);
    const all = await page.evaluate(() => window.__msgs);
    assert.deepEqual(all, [{ kind: 'load', path: '/direct/inbox/', host: 'www.instagram.com' }]);
  });

  await t.test('meldet push, replace und pop – aber keine reinen Query-Wechsel', async () => {
    const page = await openPage(browser);
    await page.evaluate(() => {
      history.pushState({}, '', '/direct/t/42/');
      history.pushState({}, '', '/direct/t/42/?foo=1');
      history.replaceState({}, '', '/reel/ABC/');
    });
    await page.evaluate(() => new Promise((resolve) => {
      addEventListener('popstate', () => setTimeout(resolve, 0), { once: true });
      history.back();
    }));
    assert.deepEqual(await messages(page), [
      'load /direct/inbox/',
      'push /direct/t/42/',
      'replace /reel/ABC/',
      'pop /direct/t/42/',
    ]);
  });

  await t.test('erkennt per Abfrage auch Wechsel am Hook vorbei', async () => {
    const page = await openPage(browser);
    await page.evaluate(() => History.prototype.pushState.call(history, {}, '', '/explore/'));
    await page.waitForFunction(() => window.__msgs.length === 2, null, { timeout: 3000 });
    assert.deepEqual(await messages(page), ['load /direct/inbox/', 'poll /explore/']);
  });

  await t.test('wird nicht doppelt installiert', async () => {
    const page = await openPage(browser);
    await page.addScriptTag({ path: navScript });
    await page.evaluate(() => history.pushState({}, '', '/reels/'));
    assert.deepEqual(await messages(page), ['load /direct/inbox/', 'push /reels/']);
  });

  await t.test('__ffPause pausiert Videos', async () => {
    const page = await openPage(browser);
    const paused = await page.evaluate(() => {
      let calls = 0;
      document.getElementById('v').pause = () => { calls += 1; };
      window.__ffPause();
      return calls;
    });
    assert.equal(paused, 1);
  });
});
