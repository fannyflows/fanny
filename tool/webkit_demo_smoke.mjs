#!/usr/bin/env node
/**
 * Smoke: serve the example web release build under Playwright WebKit with an
 * iPhone device profile. Checks that no service worker stays registered and
 * that the Flutter view mounts. Flow execution is covered by
 * example/test/demo_pace_flows_test.dart; this script is the WebKit/Safari
 * surface check for deploy caching.
 *
 * Usage (from repo root, after building the example):
 *   cd example && flutter build web --release --base-href / --pwa-strategy=none
 *   node tool/webkit_demo_smoke.mjs
 */
import { createServer } from 'node:http';
import { readFileSync, existsSync, statSync } from 'node:fs';
import { extname, join, normalize } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium, webkit, devices } from 'playwright';

const root = fileURLToPath(new URL('..', import.meta.url));
const webRoot = join(root, 'example', 'build', 'web');
const port = Number(process.env.WEBKIT_SMOKE_PORT || 8765);

if (!existsSync(join(webRoot, 'index.html'))) {
  console.error(
    'Missing example/build/web. Run:\n' +
      '  cd example && flutter build web --release --base-href / --pwa-strategy=none',
  );
  process.exit(1);
}

const mime = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.json': 'application/json',
  '.wasm': 'application/wasm',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.css': 'text/css; charset=utf-8',
};

function serve() {
  return new Promise((resolve) => {
    const server = createServer((req, res) => {
      const urlPath = decodeURIComponent((req.url || '/').split('?')[0]);
      let rel = urlPath === '/' ? '/index.html' : urlPath;
      const filePath = normalize(join(webRoot, rel));
      if (!filePath.startsWith(webRoot) || !existsSync(filePath) || !statSync(filePath).isFile()) {
        res.writeHead(404);
        res.end('not found');
        return;
      }
      res.writeHead(200, {
        'content-type': mime[extname(filePath)] || 'application/octet-stream',
        'cache-control': 'no-store',
      });
      res.end(readFileSync(filePath));
    });
    server.listen(port, '127.0.0.1', () => resolve(server));
  });
}

async function runBrowser(browserType, label, contextOptions) {
  const browser = await browserType.launch({ headless: true });
  const context = await browser.newContext(contextOptions);
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (err) => errors.push(String(err)));
  await page.goto(`http://127.0.0.1:${port}/`, {
    waitUntil: 'load',
    timeout: 120_000,
  });
  // Flutter boots asynchronously.
  await page.waitForTimeout(8000);
  const swCount = await page.evaluate(async () => {
    if (!('serviceWorker' in navigator)) return -1;
    const regs = await navigator.serviceWorker.getRegistrations();
    return regs.length;
  });
  const hasFlutter = await page.evaluate(() => {
    return !!(
      document.querySelector('flt-glass-pane') ||
      document.querySelector('flutter-view') ||
      document.querySelector('canvas')
    );
  });
  await page.screenshot({
    path: join(root, `build/webkit-smoke-${label}.png`),
    fullPage: true,
  });
  await browser.close();
  return { label, swCount, hasFlutter, errors };
}

const server = await serve();
try {
  const iphone = devices['iPhone 13'];
  const results = [];
  results.push(
    await runBrowser(webkit, 'webkit-iphone', {
      ...iphone,
    }),
  );
  // Chromium iPhone profile as a second signal when WebKit engines differ.
  results.push(
    await runBrowser(chromium, 'chromium-iphone', {
      ...iphone,
    }),
  );

  let failed = false;
  for (const r of results) {
    console.log(
      `${r.label}: sw=${r.swCount} flutter=${r.hasFlutter} errors=${r.errors.length}`,
    );
    if (r.swCount > 0) {
      console.error(`${r.label}: expected 0 service workers, got ${r.swCount}`);
      failed = true;
    }
    if (!r.hasFlutter) {
      console.error(`${r.label}: Flutter view did not mount`);
      failed = true;
    }
  }
  if (failed) process.exit(1);
  console.log('webkit demo smoke ok');
} finally {
  server.close();
}
