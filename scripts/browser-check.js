// Opens Seerhall's pages in gnoweb with a real browser, checks that the
// game UI renders (forms, gnome SVGs, tables) and saves screenshots.
const { chromium } = require('playwright');
const base = process.env.BASE, alice = process.env.ALICE, shots = process.env.SHOTS;

const pages = [
  { name: 'tavern', path: '', want: ['Seerhall', 'Open questions', 'Top seers'] },
  { name: 'question-open', path: ':q/3', want: ['The crowd says', 'Make your forecast'], form: true },
  { name: 'question-jury', path: ':q/2', want: ['decided by the jury', 'Forecasts'] },
  { name: 'player', path: `:p/${alice}`, want: ['Level 2', 'Hedge Seer', 'Recent results'], gnome: true },
  { name: 'rules', path: ':rules', want: ['Brier score', 'Settling outcomes'] },
  // Only while #2 is being voted on (ONLY=question-vote).
  { name: 'question-vote', path: ':q/2', want: ['Jury vote', 'Your verdict'], radios: 3, live: true },
];
const only = process.env.ONLY;

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1280, height: 900 }, deviceScaleFactor: 2 });
  let failed = false;
  for (const p of pages) {
    if (only ? p.name !== only : p.live) continue;
    const res = await page.goto(base + p.path, { waitUntil: 'networkidle' });
    const text = await page.innerText('body');
    const problems = [];
    if (!res || res.status() !== 200) problems.push(`HTTP ${res && res.status()}`);
    for (const w of p.want) if (!text.includes(w)) problems.push(`missing "${w}"`);
    if (p.form) {
      const inputs = await page.locator('form input[name="prob"]').count();
      if (inputs !== 1) problems.push('forecast form not rendered');
    }
    if (p.radios) {
      const radios = await page.locator('form input[type="radio"][name="outcome"]').count();
      if (radios !== p.radios) problems.push(`vote form has ${radios} options, want ${p.radios}`);
    }
    const svgs = await page.locator('img[src^="data:image/svg+xml"]').count();
    if (p.gnome && svgs < 1) problems.push('gnome image not rendered');
    if (/invalid tag|ErrForm/i.test(text)) problems.push('gnoweb reported a markup error');
    await page.screenshot({ path: `${shots}/${p.name}.png`, fullPage: true });
    console.log(`${problems.length ? '✘' : '✔'} ${p.name}${problems.length ? ': ' + problems.join(', ') : ''} (${svgs} svg)`);
    if (problems.length) failed = true;
  }
  await browser.close();
  process.exit(failed ? 1 : 0);
})();
