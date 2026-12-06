// Checks the landing site (site/) against a real node: serves the folder
// over HTTP, opens it in headless Chromium at desktop and phone widths
// pointed at the node's RPC, and compares everything it shows with what
// the realm returns. Then checks the offline fallback.
//
// With KEYS, KEY and ADDR (a gnokey home, an unlocked key with an empty
// password, and its address) it also plays a forecast through the page:
// a stand-in for the Adena wallet signs the exact message the page builds
// with gnokey, and the result is read back from the realm.
//
//   RPC=http://127.0.0.1:26657 PKG=gno.land/r/<ns>/seerhall/hall \
//   SCORE=gno.land/p/<ns>/seerhall/score CHAIN=dev \
//   [KEYS=dir KEY=name ADDR=g1...] [SHOTS=dir] node tests/site-check.js
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const http = require('http');
const fs = require('fs');
const path = require('path');

const SITE = path.resolve(__dirname, '..', 'site');
const { RPC, PKG, SCORE, SHOTS, KEYS, KEY, ADDR } = process.env;
const CHAIN = process.env.CHAIN || 'dev';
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
async function abciRaw(p, data) {
  const res = await fetch(RPC, {
    method: 'POST',
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'abci_query', params: { path: p, data: Buffer.from(data).toString('base64') } }),
  });
  const base = (await res.json()).result.response.ResponseBase;
  if (base.Error) throw new Error(`${data}: ${base.Log}`);
  return Buffer.from(base.Data || '', 'base64').toString();
}
const str2 = (s) => s;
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

    const qs = `?rpc=${encodeURIComponent(RPC)}&pkg=${encodeURIComponent(PKG)}&chain=${CHAIN}`;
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
        href: a.querySelector('.q__title').href, title: a.querySelector('.q__title').textContent,
        form: !!a.querySelector('form.play input[type=range]'),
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
      seers: [...document.querySelectorAll('#seers tr')].map((r) => ({
        cells: [...r.cells].map((c) => c.textContent.trim()), href: (r.querySelector('a') || {}).href || '',
      })),
      logo: (document.querySelector('.brand__logo') || {}).naturalWidth || 0,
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
      check(q && c.form === (q.status === 'open'), `${name}: card #${id} forecast form ${c.form ? 'shown' : 'missing'}`);
    }
    // The site's gnomes must be drawn exactly like the realm's.
    for (const g of seen.gnomes) {
      const realm = str(await qeval(`${SCORE}.Gnome(${JSON.stringify(g.seed)}, ${g.level}).String()`));
      check(g.svg && shape(g.svg) === shape(realm), `${name}: gnome ${g.seed}/${g.level} differs from the realm's`);
    }
    // The seers' table must match the realm's leaderboard page.
    const board = str2(await abciRaw('vm/qrender', `${PKG}:board`)).split('\n')
      .map((l) => /^\|\s*(\d+)\s*\|\s*\[([^\]]+)\]\([^)]*:p\/(g1[0-9a-z]+)\)\s*\|\s*(\d+)\s+([^|]+?)\s*\|\s*([+-]?\d+)\s*\|/.exec(l.trim()))
      .filter(Boolean).slice(0, 10);
    if (board.length) {
      check(seen.seers.length === board.length, `${name}: ${seen.seers.length} seers shown, realm has ${board.length}`);
      board.forEach((m, i) => {
        const row = seen.seers[i] || { cells: [], href: '' };
        const rating = (+m[6] > 0 ? '+' : +m[6] < 0 ? '−' : '') + Math.abs(+m[6]).toLocaleString('en');
        check(row.cells[0] === m[1] && row.cells[1] === m[2] && row.href.endsWith(`:p/${m[3]}`) && row.cells[3] === rating,
          `${name}: seer row ${i + 1} ${JSON.stringify(row.cells)} vs realm ${m.slice(1, 7)}`);
      });
    } else {
      check(seen.seers.length === 1 && /No one has been scored/.test(seen.seers[0].cells[0]), `${name}: empty leaderboard message`);
    }
    check(seen.logo > 0, `${name}: logo did not load`);
    check(seen.gnomes.length >= 4, `${name}: only ${seen.gnomes.length} gnomes`);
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


  // Without a wallet, connecting explains how to get one.
  {
    const page = await browser.newPage({ viewport: { width: 1366, height: 900 } });
    await page.route((url) => !url.href.startsWith(origin) && !url.href.startsWith(RPC),
      (r) => r.fulfill({ status: 200, contentType: 'text/css', body: '' }));
    await page.goto(`${origin}/?rpc=${encodeURIComponent(RPC)}&pkg=${encodeURIComponent(PKG)}&chain=${CHAIN}`);
    await page.click('#wallet-btn');
    const text = await page.locator('#seat').innerText();
    check(/No gno.land wallet found/.test(text) && (await page.locator('#seat a[href="https://adena.app"]').count()) === 1,
      `no-wallet prompt: "${text}"`);
    await page.close();
  }

  // With a wallet: connect, forecast, and read the forecast back from the realm.
  const target = questions.find((q) => q.status === 'open');
  if (KEYS && KEY && ADDR && target) {
    const page = await browser.newPage({ viewport: { width: 1366, height: 900 } });
    const errors = [];
    page.on('pageerror', (e) => errors.push(e.message));
    await page.route((url) => !url.href.startsWith(origin) && !url.href.startsWith(RPC),
      (r) => r.fulfill({ status: 200, contentType: 'text/css', body: '' }));
    let reject = false;
    const sent = [];
    // signAndSend checks the message the page built, then signs and
    // broadcasts it with gnokey, as Adena would.
    await page.exposeFunction('__signAndSend', (json) => {
      const tx = JSON.parse(json);
      sent.push(tx);
      if (reject) return { status: 'failure', code: 4001, type: 'TRANSACTION_REJECTED', message: 'rejected' };
      const m = tx.messages[0];
      if (m.type !== '/vm.m_call' || m.value.caller !== ADDR || m.value.pkg_path !== PKG) {
        return { status: 'failure', code: 1, type: 'INVALID_FORMAT', message: `bad message ${JSON.stringify(m)}` };
      }
      const args = m.value.args.flatMap((a) => ['-args', a]);
      try {
        const out = execFileSync('gnokey', ['maketx', 'call', '-home', KEYS, '-pkgpath', m.value.pkg_path, '-func', m.value.func,
          ...args, '-gas-fee', `${tx.gasFee}ugnot`, '-gas-wanted', String(tx.gasWanted), '-broadcast',
          '-chainid', tx.networkInfo.chainId, '-remote', RPC.replace(/^http/, 'tcp'), '-insecure-password-stdin', KEY],
        { input: '\n', encoding: 'utf8', stdio: ['pipe', 'pipe', 'pipe'] });
        const hash = (/TX HASH:\s*(\S+)/.exec(out) || [])[1] || '';
        return { status: 'success', code: 0, type: 'TRANSACTION_SUCCESS', message: '', data: { hash } };
      } catch (e) {
        return { status: 'failure', code: 4000, type: 'TRANSACTION_FAILED', message: String(e.stderr || e.stdout || e.message) };
      }
    });
    await page.addInitScript(([addr, chain]) => {
      const okRes = (type, data) => ({ status: 'success', code: 0, type, message: '', data });
      window.adena = {
        AddEstablish: async () => okRes('CONNECTION_SUCCESS', true),
        SwitchNetwork: async (c) => (c === chain ? okRes('SWITCH_NETWORK_SUCCESS')
          : { status: 'failure', code: 4000, type: 'UNADDED_NETWORK', message: 'unknown network' }),
        AddNetwork: async () => okRes('ADD_NETWORK_SUCCESS'),
        GetAccount: async () => okRes('GET_ACCOUNT', { address: addr, chainId: chain, status: 'ACTIVE' }),
        DoContract: async (p) => window.__signAndSend(JSON.stringify(p)),
        On: () => {},
      };
    }, [ADDR, CHAIN]);
    await page.goto(`${origin}/?rpc=${encodeURIComponent(RPC)}&pkg=${encodeURIComponent(PKG)}&chain=${CHAIN}`);
    await page.waitForSelector(`#q-${target.id} form.play`);

    const prob = 37;
    const forecast = async (value) => {
      await page.$eval(`#q-${target.id} input[type=range]`, (r, v) => {
        r.value = String(v); r.dispatchEvent(new Event('input', { bubbles: true }));
      }, value);
      await page.click(`#q-${target.id} .play__btn`);
      await page.waitForFunction((id) => {
        const m = document.querySelector(`#q-${id} .play__msg`);
        return m && /play__msg--(ok|err)/.test(m.className);
      }, target.id, { timeout: 60000 });
      return page.$eval(`#q-${target.id} .play__msg`, (m) => ({ text: m.textContent, ok: m.classList.contains('play__msg--ok') }));
    };

    const first = await forecast(prob);
    check(first.ok && first.text.includes(`${prob}%`), `forecast through the page: ${JSON.stringify(first)}`);
    const onChain = parseInt(/\((\d+) int\)/.exec(await qeval(`${PKG}.ForecastOf(${target.id}, "${ADDR}")`))[1], 10);
    check(onChain === prob, `realm recorded ${onChain}%, expected ${prob}%`);
    const tx = sent[0];
    check(tx && tx.messages[0].value.func === 'Forecast' && tx.messages[0].value.args.join(',') === `${target.id},${prob}`
      && tx.messages[0].value.send === '', `message sent: ${JSON.stringify(tx && tx.messages[0])}`);
    await page.waitForFunction(() => /Level \d/.test(document.getElementById('seat').textContent), null, { timeout: 15000 })
      .catch(() => failures.push(`seat never showed the player's level: ${'' }`));
    await page.waitForFunction((args) => {
      const l = document.querySelector(`#q-${args[0]} .play__label`);
      return l && l.textContent.includes(`${args[1]}%`);
    }, [target.id, prob], { timeout: 15000 }).catch(() => failures.push('card never showed "Your forecast"'));
    check((await page.locator('#wallet-btn').innerText()).startsWith(ADDR.slice(0, 7)), 'nav button does not show the address');

    reject = true;
    const second = await forecast(55);
    check(!second.ok && /cancelled/.test(second.text), `rejected signature: ${JSON.stringify(second)}`);
    check(!errors.length, `wallet flow errors: ${errors.join(' | ')}`);
    if (SHOTS) {
      await page.locator('#tavern').screenshot({ path: path.join(SHOTS, 'site-forecast.png') });
    }
    await page.close();
  }

  await browser.close();
  server.close();
  if (failures.length) {
    for (const f of failures) console.log(`✘ ${f}`);
    process.exit(1);
  }
  console.log(`site matches the chain at desktop and phone widths (${count} questions, ${total} forecasts); offline fallback, wallet prompt${KEYS ? ' and a forecast signed through the page' : ''} work`);
})().catch((e) => { console.error(e); process.exit(1); });
