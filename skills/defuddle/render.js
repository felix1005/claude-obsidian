// render.js — print the fully-rendered HTML of a page using headless chromium.
//
// The JS-page fallback for the defuddle skill: static fetch can't see content
// that a SPA/JS-heavy page injects at runtime, so we drive a real browser,
// let scripts run, and emit the resulting DOM for defuddle to clean.
//
// Usage:   NODE_PATH="$(npm root -g)" node render.js <url>
// Browsers resolve via PLAYWRIGHT_BROWSERS_PATH (shared /ms-playwright path).

const { chromium } = require('playwright');

const url = process.argv[2];
if (!url) {
  console.error('usage: render.js <url>');
  process.exit(2);
}

// The bundled chromium is Chrome 149-era; keep the UA in step with it so we
// don't advertise a mismatched engine to bot-detection.
const UA =
  'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 ' +
  '(KHTML, like Gecko) Chrome/149.0.0.0 Safari/537.36';

// Hard watchdog: page.goto's timeout only starts after the browser is up, so a
// stall in chromium.launch() (first-run sandbox race, etc.) would otherwise hang
// forever. This bounds the whole run. unref() so it never keeps the loop alive.
const HARD_TIMEOUT_MS = 60000;
let browser;
const watchdog = setTimeout(() => {
  console.error('render failed: hard timeout after ' + HARD_TIMEOUT_MS + 'ms');
  if (browser) browser.close().catch(() => {});
  process.exit(1);
}, HARD_TIMEOUT_MS);
watchdog.unref();

(async () => {
  browser = await chromium.launch();
  try {
    const page = await browser.newPage({ userAgent: UA });
    // 'load' fires once the page + its subresources are in; then give late
    // XHR/fetch-driven content a bounded chance to settle. networkidle can
    // never fire on pages with long-poll sockets, so it's best-effort only.
    await page.goto(url, { waitUntil: 'load', timeout: 45000 });
    try {
      await page.waitForLoadState('networkidle', { timeout: 8000 });
    } catch (_) {
      /* content already usable; don't block on a chatty page */
    }
    process.stdout.write(await page.content());
  } finally {
    clearTimeout(watchdog);
    await browser.close();
  }
})().catch((e) => {
  console.error('render failed:', e.message);
  process.exit(1);
});
