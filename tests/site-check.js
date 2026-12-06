// Checks the landing site (site/) against a real node: serves the folder
// over HTTP, opens it in headless Chromium at desktop and phone widths
// pointed at the node's RPC, and compares everything it shows with what
// the realm returns. Then checks the offline fallback.
//
//   RPC=http://127.0.0.1:26657 PKG=gno.land/r/<ns>/seerhall/hall \
//   SCORE=gno.land/p/<ns>/seerhall/score [SHOTS=dir] node tests/site-check.js
const { chromium } = require('playwright');
const http = require('http');
const fs = require('fs');
const path = require('path');

const SITE = path.resolve(__dirname, '..', 'site');
const { RPC, PKG, SCORE, SHOTS } = process.env;
if (!RPC || !PKG || !SCORE) { console.error('set RPC, PKG and SCORE'); process.exit(2); }

const TYPES = { '.html': 'text/html', '.css': 'text/css', '.js': 'text/javascript', '.svg': 'image/svg+xml', '.png': 'image/png' };

// serve starts a static file server for site/ on a free port.
function serve() {
  const server = http.createServer((req, res) => {
    const url = new URL(req.url, 'http://x');
    const file = path.join(SITE, url.pathname === '/' ? 'index.html' : decodeURIComponent(url.pathname));
    if (!file.startsWith(SITE) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) {
      res.writeHead(404); return res.end('not found');
    }
    res.writeHead(200, { 'content-type': TYPES[path.extname(file)] || 'application/octet-stream' });
    fs.createReadStream(file).pipe(res);
  });
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

// qeval runs a read-only query the same way the site does.
async function qeval(expr) {
  const res = await fetch(RPC, {
    method: 'POST',
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'abci_query',
      params: { path: 'vm/qeval', data: Buffer.from(expr).toString('base64') } }),
  });
  const base = (await res.json()).result.response.ResponseBase;
  if (base.Error) throw new Error(`${expr}: ${base.Log}`);
  return Buffer.from(base.Data || '', 'base64').toString();
}
const str = (out) => JSON.parse(/^\(("(?:[^"\\]|\\.)*") string\)$/s.exec(out.trim())[1]);

// shape reduces an SVG to its drawing: element names, geometry and colours,
// so markup differences (attribute order, quoting) don't matter.
function shape(svg) {
  const out = [];
  for (const m of svg.matchAll(/<(circle|polygon|rect)\b([^>]*)>/g)) {
    const attrs = Object.fromEntries([...m[2].matchAll(/([a-z-]+)="([^"]*)"/g)].map((a) => [a[1], a[2]]));
    const keys = { circle: ['cx', 'cy', 'r'], polygon: ['points'], rect: ['x', 'y', 'width', 'height'] }[m[1]];
    out.push([m[1], ...keys.map((k) => attrs[k]), attrs.fill].join(' '));
  }
  return out.join('\n');
}

(async () => {
  const failures = [];
  const check = (cond, msg) => { if (!cond) failures.push(msg); };

  // What the chain says.
  const count = parseInt(/\((\d+) int\)/.exec(await qeval(`${PKG}.QuestionCount()`))[1], 10);
  const questions = [];
  for (let id = count; id >= 1 && questions.length < 24; id--) {
    const f = str(await qeval(`${PKG}.Info(${id})`)).split('|');
    questions.push({ id, status: f[1], crowd: +f[4], forecasts: +f[5], title: f.slice(7).join('|') });
  }
  const total = questions.reduce((s, q) => s + q.forecasts, 0);
  const open = questions.filter((q) => q.status === 'open').sort((a, b) => b.forecasts - a.forecasts || b.id - a.id);
  const hero = open[0] || questions[0];

  const server = await serve();
  const origin = `http://127.0.0.1:${server.address().port}`;
  const browser = await chromium.launch();

  const views = [['desktop', { width: 1366, height: 900 }], ['phone', { width: 390, height: 844 }]];
  for (const [name, viewport] of views) {
    const page = await browser.newPage({ viewport });
    const errors = [];
    page.on('pageerror', (e) => errors.push(e.message));
    page.on('console', (m) => { if (m.type() === 'error' || m.type() === 'warning') errors.push(m.text()); });
    // Keep the test hermetic: only this server and the node.
    // Web fonts are answered with an empty stylesheet so the page falls back
    // to system fonts without logging a load error.
    await page.route((url) => !url.href.startsWith(origin) && !url.href.startsWith(RPC),
      (r) => r.fulfill({ status: 200, contentType: 'text/css', body: '' }));

    const qs = `?rpc=${encodeURIComponent(RPC)}&pkg=${encodeURIComponent(PKG)}`;
    const res = await page.goto(origin + '/' + qs);
    check(res.status() === 200, `${name}: HTTP ${res.status()}`);
    await page.waitForFunction(() => document.getElementById('stat-questions').textContent !== '–', null, { timeout: 15000 })
      .catch(() => failures.push(`${name}: live data never loaded`));
    await page.waitForTimeout(300);

    const seen = await page.evaluate(() => ({
      count: document.getElementById('stat-questions').textContent,
      forecasts: document.getElementById('stat-forecasts').textContent,
      heroId: document.getElementById('hero-id').textContent,
      heroTitle: document.getElementById('hero-title').textContent,
      heroStatus: document.getElementById('hero-status').textContent,
      heroLink: document.getElementById('hero-link').href,
      cards: [...document.querySelectorAll('#questions .q')].map((a) => ({
        href: a.href, title: a.querySelector('.q__title').textContent,
        status: a.querySelector('.tag').textContent, crowd: a.querySelector('strong').textContent,
      })),
      gnomes: [...document.querySelectorAll('[data-gnome]')].map((e) => ({
        seed: e.dataset.gnome, level: +e.dataset.level, svg: e.innerHTML,
      })),
      overflow: document.documentElement.scrollWidth - window.innerWidth,
      brokenAnchors: [...document.querySelectorAll('a[href^="#"]')].map((a) => a.getAttribute('href'))
        .filter((h) => h.length > 1 && !document.getElementById(h.slice(1))),
      relativeLinks: [...document.querySelectorAll('a[href]')].map((a) => a.getAttribute('href'))
        .filter((h) => !/^(https?:|#)/.test(h)),
      missingAlt: document.querySelectorAll('img:not([alt])').length,
    }));

    check(seen.count === String(count), `${name}: shows ${seen.count} questions, chain has ${count}`);
    check(seen.forecasts === String(total), `${name}: shows ${seen.forecasts} forecasts, chain has ${total}`);
    if (hero) {
      check(seen.heroId === `#${hero.id}`, `${name}: hero is ${seen.heroId}, expected #${hero.id}`);
      check(seen.heroTitle === hero.title, `${name}: hero title "${seen.heroTitle}"`);
      check(seen.heroStatus === hero.status, `${name}: hero status "${seen.heroStatus}"`);
      check(seen.heroLink.endsWith(`:q/${hero.id}`), `${name}: hero link ${seen.heroLink}`);
    }
    check(seen.cards.length === Math.min(6, questions.length), `${name}: ${seen.cards.length} cards`);
    for (const c of seen.cards) {
      const id = +/:q\/(\d+)$/.exec(c.href)[1];
      const q = questions.find((x) => x.id === id);
      check(q && c.title === q.title, `${name}: card #${id} title "${c.title}"`);
      check(q && c.status === q.status, `${name}: card #${id} status "${c.status}"`);
      check(q && c.crowd === (q.forecasts ? `${q.crowd}%` : '–'), `${name}: card #${id} crowd "${c.crowd}"`);
    }
    // The site's gnomes must be drawn exactly like the realm's.
    for (const g of seen.gnomes) {
      const realm = str(await qeval(`${SCORE}.Gnome(${JSON.stringify(g.seed)}, ${g.level}).String()`));
      check(g.svg && shape(g.svg) === shape(realm), `${name}: gnome ${g.seed}/${g.level} differs from the realm's`);
    }
    check(seen.gnomes.length >= 6, `${name}: only ${seen.gnomes.length} gnomes`);
    check(seen.overflow <= 0, `${name}: page scrolls sideways by ${seen.overflow}px`);
    check(!seen.brokenAnchors.length, `${name}: broken anchors ${seen.brokenAnchors}`);
    check(!seen.relativeLinks.length, `${name}: relative links ${seen.relativeLinks} (they break when hosted)`);
    check(!seen.missingAlt, `${name}: images without alt`);
    check(!errors.length, `${name}: console errors: ${errors.join(' | ')}`);

    if (SHOTS) await page.screenshot({ path: path.join(SHOTS, `site-${name}.png`) });
    await page.close();
  }

  // Offline: an unreachable RPC must say so, not invent numbers.
  const page = await browser.newPage({ viewport: { width: 1366, height: 900 } });
  await page.route((url) => !url.href.startsWith(origin), (r) => r.abort());
  await page.goto(`${origin}/?rpc=${encodeURIComponent('http://127.0.0.1:9')}&pkg=${encodeURIComponent(PKG)}`);
  await page.waitForFunction(() => document.getElementById('hero-status').textContent !== 'loading', null, { timeout: 15000 })
    .catch(() => {});
  const off = await page.evaluate(() => ({
    status: document.getElementById('hero-status').textContent,
    count: document.getElementById('stat-questions').textContent,
    notice: !!document.querySelector('#questions .notice a'),
  }));
  check(off.status === 'offline' && off.count === '–' && off.notice, `offline fallback: ${JSON.stringify(off)}`);

  await browser.close();
  server.close();
  if (failures.length) {
    for (const f of failures) console.log(`✘ ${f}`);
    process.exit(1);
  }
  console.log(`site matches the chain at desktop and phone widths (${count} questions, ${total} forecasts), offline fallback works`);
})().catch((e) => { console.error(e); process.exit(1); });
