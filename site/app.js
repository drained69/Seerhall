// Seerhall website: reads the live realm on gno.land mainnet, draws the gnomes, and lets
// players forecast from the page with the Adena wallet.
//
// Everything shown comes from read-only `vm/qeval` queries against the public
// gno.land mainnet RPC; there is no backend. Forecasts are ordinary `Forecast(id, prob)`
// calls signed in the player's wallet. If the RPC can't be reached, the page
// says so and links to the realm instead of showing made-up numbers.
//
// For local testing only (the page is served from localhost), the query
// string can point it at another node: ?rpc=<url>&pkg=<realm path>&chain=<id>.
(() => {
  "use strict";

  const LOCAL = ["localhost", "127.0.0.1"].includes(location.hostname);
  const params = LOCAL ? new URLSearchParams(location.search) : new URLSearchParams();
  const RPC = params.get("rpc") || "https://rpc.gno.land:443";
  const PKG = params.get("pkg") || "gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall";
  const CHAIN = params.get("chain") || "gnoland-1";
  const WEB = "https://gno.land/" + PKG.replace(/^gno\.land\//, "");
  const MAX_QUESTIONS = 24; // newest questions read for the board and stats
  // A forecast uses about 8M gas; the minimum price is 1 ugnot per 1000 gas.
  const GAS_WANTED = 30000000;
  const GAS_FEE = 60000; // ugnot (0.06 GNOT): twice the minimum for 30M gas

  // ---------- gnomes (a port of score/gnome.gno) ----------

  const HATS = ["#c0392b", "#2e86c1", "#28b463", "#8e44ad", "#d68910", "#17a589", "#cb4335", "#2c3e50"];
  const ROBES = ["#5d6d7e", "#7d6608", "#1d8348", "#6c3483", "#1f618d", "#784212"];

  // fnv1a returns the 32-bit FNV-1a hash of s, as the Gno package computes it.
  function fnv1a(s) {
    let h = 0x811c9dc5;
    for (const b of new TextEncoder().encode(s)) {
      h ^= b;
      h = Math.imul(h, 0x01000193) >>> 0;
    }
    return h >>> 0;
  }

  // gnomeSVG draws the same gnome the realm draws for seed at level.
  function gnomeSVG(seed, level) {
    const h = fnv1a(seed);
    const hat = HATS[h % HATS.length];
    const robe = ROBES[Math.floor(h / 7) % ROBES.length];
    const tip = 54 - 5 * level;
    const parts = [
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 140" role="img" aria-hidden="true">',
      '<circle cx="60" cy="76" r="58" fill="#f4ecd8"/>',
      `<polygon points="30,134 60,78 90,134" fill="${robe}"/>`,
    ];
    if (level >= 7) parts.push('<polygon points="30,134 36,122 84,122 90,134" fill="#d4ac0d"/>');
    parts.push(
      '<circle cx="60" cy="74" r="15" fill="#f5cba7"/>',
      '<polygon points="45,76 60,112 75,76" fill="#fdfefe"/>',
      '<circle cx="54" cy="71" r="2" fill="#1b2631"/>',
      '<circle cx="66" cy="71" r="2" fill="#1b2631"/>',
      '<circle cx="60" cy="77" r="4" fill="#e59866"/>',
      `<polygon points="42,66 60,${tip} 78,66" fill="${hat}"/>`,
      `<rect x="40" y="63" width="40" height="5" fill="${hat}"/>`
    );
    if (level >= 5) parts.push(`<circle cx="60" cy="${tip}" r="5" fill="#f7dc6f"/>`);
    if (level >= 3) {
      parts.push(
        '<rect x="96" y="92" width="2" height="14" fill="#566573"/>',
        '<rect x="91" y="104" width="12" height="14" fill="#566573"/>',
        '<circle cx="97" cy="111" r="4" fill="#f9e79f"/>'
      );
    }
    parts.push("</svg>");
    return parts.join("");
  }

  function drawGnomes() {
    for (const el of document.querySelectorAll("[data-gnome]")) {
      const level = Math.max(1, Math.min(10, parseInt(el.dataset.level, 10) || 1));
      el.innerHTML = gnomeSVG(el.dataset.gnome, level);
    }
  }

  // ---------- chain queries ----------

  function b64encode(str) {
    const bytes = new TextEncoder().encode(str);
    let bin = "";
    for (const b of bytes) bin += String.fromCharCode(b);
    return btoa(bin);
  }

  function b64decode(b64) {
    const bin = atob(b64);
    const bytes = Uint8Array.from(bin, (c) => c.charCodeAt(0));
    return new TextDecoder().decode(bytes);
  }

  // qeval evaluates expr in the realm and returns the raw result text,
  // e.g. `("1|open|…" string)` or `(4 int)`.
  async function qeval(expr) {
    return abci("vm/qeval", `${PKG}.${expr}`);
  }

  // qrender returns the markdown the realm renders for path (as gnoweb shows it).
  async function qrender(path) {
    return abci("vm/qrender", `${PKG}:${path}`);
  }

  async function abci(queryPath, data) {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 15000); // the public RPC is sometimes slow
    try {
      // A plain string body keeps this a "simple" CORS request (no preflight).
      const res = await fetch(RPC, {
        method: "POST",
        body: JSON.stringify({
          jsonrpc: "2.0",
          id: 1,
          method: "abci_query",
          params: { path: queryPath, data: b64encode(data) },
        }),
        signal: ctrl.signal,
      });
      if (!res.ok) throw new Error(`RPC returned HTTP ${res.status}`);
      const body = await res.json();
      const resp = body && body.result && body.result.response;
      const base = resp && resp.ResponseBase;
      if (!base) throw new Error("unexpected RPC response");
      if (base.Error) throw new Error(base.Log || "query failed");
      return b64decode(base.Data || "");
    } finally {
      clearTimeout(timer);
    }
  }

  async function qevalInt(expr) {
    const m = /^\((-?\d+) int\)/.exec((await qeval(expr)).trim());
    if (!m) throw new Error(`not an int: ${expr}`);
    return parseInt(m[1], 10);
  }

  async function qevalString(expr) {
    const out = (await qeval(expr)).trim();
    const m = /^\(("(?:[^"\\]|\\.)*") string\)$/s.exec(out);
    if (!m) throw new Error(`not a string: ${expr}`);
    try {
      return JSON.parse(m[1]);
    } catch {
      return m[1].slice(1, -1);
    }
  }

  // parseInfo turns an Info() line into an object. The title is last and
  // may itself contain "|".
  function parseInfo(line) {
    const f = line.split("|");
    if (f.length < 8) return null;
    return {
      id: parseInt(f[0], 10),
      status: f[1],
      closeAt: parseInt(f[2], 10),
      resolveAt: parseInt(f[3], 10),
      crowd: parseInt(f[4], 10),
      forecasts: parseInt(f[5], 10),
      bond: parseInt(f[6], 10),
      title: f.slice(7).join("|"),
    };
  }

  // ---------- rendering helpers ----------

  const $ = (id) => document.getElementById(id);
  const fmt = new Intl.NumberFormat("en");

  function statusClass(status) {
    if (status === "open") return "tag--open";
    if (status === "final") return "tag--final";
    if (status === "disputed" || status === "reported") return "tag--disputed";
    return "";
  }

  function relTime(unix) {
    const diff = unix - Date.now() / 1000;
    const abs = Math.abs(diff);
    const units = [["year", 31536000], ["month", 2592000], ["day", 86400], ["hour", 3600], ["minute", 60]];
    const rtf = new Intl.RelativeTimeFormat("en", { numeric: "auto" });
    for (const [unit, secs] of units) {
      if (abs >= secs) return rtf.format(Math.round(diff / secs), unit);
    }
    return rtf.format(Math.round(diff), "second");
  }

  function timing(q) {
    if (q.status === "open") return `closes ${relTime(q.closeAt)}`;
    if (q.status === "closed") return `resolves ${relTime(q.resolveAt)}`;
    if (q.status === "final") return "settled";
    if (q.status === "annulled") return "annulled";
    return q.status;
  }

  function seers(n) {
    return `${fmt.format(n)} ${n === 1 ? "seer" : "seers"}`;
  }

  function el(tag, cls, text) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }

  function link(href, cls, text) {
    const a = el("a", cls, text);
    a.href = href;
    return a;
  }

  const short = (addr) => `${addr.slice(0, 7)}…${addr.slice(-4)}`;

  // ---------- state ----------

  const state = {
    questions: [],
    loaded: false,
    address: null, // connected wallet address
    mine: new Map(), // question id → the player's current forecast (0 = none)
    drafts: new Map(), // question id → slider value the player picked
    busy: new Set(), // question ids with a transaction in flight
    notes: new Map(), // question id → { kind, text } shown under the card
    seers: [], // leaderboard rows
  };

  // ---------- hero, stats, board ----------

  function renderHero(q) {
    const status = $("hero-status");
    status.textContent = q.status;
    status.className = `tag ${statusClass(q.status)}`;
    $("hero-id").textContent = `#${q.id}`;
    $("hero-title").textContent = q.title;
    $("hero-crowd").textContent = q.forecasts ? `${q.crowd}%` : "No forecasts yet";
    const say = $("hero-crowd-say");
    if (say) say.hidden = !q.forecasts;
    $("hero-fill").style.width = `${q.forecasts ? q.crowd : 0}%`;
    $("hero-seers").textContent = `${q.forecasts ? seers(q.forecasts) : "be the first"} · ${timing(q)}`;
    $("hero-link").href = `${WEB}:q/${q.id}`;
    const play = $("hero-play");
    if (play) {
      play.hidden = q.status !== "open";
      play.href = `#q-${q.id}`;
    }
  }

  // forecastForm builds the slider and button that send Forecast(id, prob).
  function forecastForm(q) {
    const form = el("form", "play");
    form.noValidate = true;
    const mine = state.mine.get(q.id) || 0;
    const value = state.drafts.get(q.id) ?? (mine || (q.forecasts ? q.crowd : 50));

    const label = el("label", "play__label");
    const inputId = `prob-${q.id}`;
    label.htmlFor = inputId;
    label.textContent = mine ? `Your forecast: ${mine}% · change it` : "Your forecast";

    const row = el("div", "play__row");
    const range = el("input", "play__range");
    Object.assign(range, { type: "range", min: 1, max: 99, step: 1, value, id: inputId, name: "prob" });
    range.setAttribute("aria-describedby", `msg-${q.id}`);
    const out = el("output", "play__value mono", `${value}%`);
    out.htmlFor = inputId;
    range.addEventListener("input", () => {
      out.textContent = `${range.value}%`;
      state.drafts.set(q.id, +range.value);
    });

    const btn = el("button", "btn btn--primary btn--sm play__btn");
    btn.type = "submit";
    btn.textContent = state.busy.has(q.id) ? "Signing…" : state.address ? "Forecast" : "Connect & forecast";
    btn.disabled = state.busy.has(q.id);
    row.append(range, out, btn);

    const note = state.notes.get(q.id);
    const msg = el("p", `play__msg${note ? ` play__msg--${note.kind}` : ""}`);
    msg.id = `msg-${q.id}`;
    msg.setAttribute("role", "status");
    if (note) {
      msg.textContent = note.text;
      if (note.href) msg.append(" ", link(note.href, "", note.linkText));
    }

    form.append(label, row, msg);
    form.addEventListener("submit", (e) => {
      e.preventDefault();
      submitForecast(q.id, +range.value);
    });
    return form;
  }

  function questionCard(q) {
    const card = el("article", "q");
    card.id = `q-${q.id}`;

    const head = el("div", "q__head");
    head.append(el("span", `tag ${statusClass(q.status)}`, q.status), el("span", "mono muted", `#${q.id}`));

    const title = link(`${WEB}:q/${q.id}`, "q__title", q.title);

    const bar = el("div", "crowd__bar");
    const fill = el("div", "crowd__fill");
    fill.style.width = `${q.forecasts ? q.crowd : 0}%`;
    bar.append(fill);

    const foot = el("div", "q__foot");
    const crowd = el("span");
    if (q.forecasts) {
      crowd.append(el("strong", "", `${q.crowd}%`), document.createTextNode(" YES"));
    } else {
      crowd.append(el("strong", "", "No forecasts yet"));
    }
    foot.append(crowd, el("span", "", `${q.forecasts ? seers(q.forecasts) : "be the first"} · ${timing(q)}`));

    card.append(head, title, bar, foot);
    if (q.status === "open") {
      card.append(forecastForm(q));
    } else {
      const next = {
        "awaiting report": "Report the outcome",
        reported: "Challenge or follow",
        disputed: "Jury vote in progress",
        closed: "Closed for forecasts",
      }[q.status] || "See the result";
      card.append(link(`${WEB}:q/${q.id}`, "q__more mono", `${next} on gnoweb →`));
    }
    return card;
  }

  function renderBoard() {
    const box = $("questions");
    // Don't redraw under the player's hand: a dragged slider or pending
    // signature would be reset.
    if (box.contains(document.activeElement) && document.activeElement.type === "range") return;
    box.replaceChildren();
    if (!state.questions.length) {
      box.append(el("p", "notice", "No questions yet. The first host to ask one opens the tavern."));
      return;
    }
    // Open questions first, then the most recent.
    const order = { open: 0, closed: 1, "awaiting report": 1, reported: 2, disputed: 2, final: 3, annulled: 4 };
    const sorted = [...state.questions].sort((a, b) => (order[a.status] ?? 5) - (order[b.status] ?? 5) || b.id - a.id);
    for (const q of sorted.slice(0, 6)) box.append(questionCard(q));
  }

  function renderOffline(err) {
    // A realm that was submitted but not yet enabled by the network's approval
    // oracle answers "package not found": the chain is fine, the game isn't
    // open yet.
    const pending = /package not found/i.test(String(err && err.message));
    const status = $("hero-status");
    status.textContent = pending ? "opening soon" : "offline";
    status.className = "tag";
    $("hero-title").textContent = pending
      ? "The tavern is deployed and waiting for gno.land to approve it."
      : "Couldn't reach the gno.land RPC from this browser.";
    $("hero-seers").textContent = pending ? "the board opens once it's live" : "open the realm directly";
    $("hero-link").href = WEB;
    if ($("hero-crowd-say")) $("hero-crowd-say").hidden = true;
    $("stat-questions").textContent = "–";
    $("stat-forecasts").textContent = "–";
    $("stats-src").textContent = pending
      ? "Deployed to gno.land mainnet; numbers appear once the network enables the realm."
      : "gno.land RPC unreachable right now; numbers appear when it responds.";

    const box = $("questions");
    box.replaceChildren();
    const p = el("p", "notice");
    if (pending) {
      p.append("Seerhall is deployed on gno.land mainnet and waiting for the network's code approval. ",
        "Questions appear here as soon as it is enabled.");
    } else {
      p.append("The live board couldn't be loaded. ", link(WEB, "", "Open the tavern on gnoweb →"));
    }
    box.append(p);
    console.warn("seerhall: live data unavailable:", err);
  }

  async function load() {
    try {
      const count = await qevalInt("QuestionCount()");
      const ids = [];
      for (let id = count; id >= 1 && ids.length < MAX_QUESTIONS; id--) ids.push(id);
      const infos = await Promise.all(ids.map((id) => qevalString(`Info(${id})`).then(parseInfo, () => null)));
      state.questions = infos.filter(Boolean);

      $("stat-questions").textContent = fmt.format(count);
      const total = state.questions.reduce((s, q) => s + q.forecasts, 0);
      $("stat-forecasts").textContent = fmt.format(total);
      $("stats-src").textContent =
        count > state.questions.length
          ? `live from ${new URL(RPC).hostname} · forecasts across the newest ${state.questions.length} questions`
          : `live from ${new URL(RPC).hostname}`;

      // Feature the open question with the most forecasts, else the newest.
      const open = state.questions.filter((q) => q.status === "open");
      const hero = [...open].sort((a, b) => b.forecasts - a.forecasts || b.id - a.id)[0] || state.questions[0];
      if (hero) {
        renderHero(hero);
      } else {
        $("hero-status").textContent = "empty";
        $("hero-title").textContent = "No questions yet.";
      }
      if (state.address) await loadMine();
      renderBoard();
      state.loaded = true;
      loadSeers();
    } catch (err) {
      // A failed refresh keeps the last good data on screen.
      if (!state.loaded) {
        renderOffline(err);
        // Until the first load succeeds, try again soon rather than waiting
        // for the minute-long refresh.
        if (!state.retry) state.retry = setTimeout(() => { state.retry = null; load(); }, 10000);
      }
    }
  }

  // ---------- top seers ----------

  // parseBoard reads the leaderboard table the realm renders at ":board":
  //   | 1 | [name](/r/…/hall:p/g1…) | 2 Hedge Seer | +4500 | +1 |
  function parseBoard(md) {
    const rows = [];
    const re = /^\|\s*(\d+)\s*\|\s*\[([^\]]+)\]\([^)]*:p\/(g1[0-9a-z]+)\)\s*\|\s*(\d+)\s+([^|]+?)\s*\|\s*([+-]?\d+)\s*\|\s*([+-]?\d+)\s*\|/;
    for (const line of md.split("\n")) {
      const m = re.exec(line.trim());
      if (m) rows.push({ rank: +m[1], name: m[2], address: m[3], level: +m[4], title: m[5], rating: +m[6], honor: +m[7] });
    }
    return rows;
  }

  const signed = (n) => `${n > 0 ? "+" : n < 0 ? "−" : ""}${fmt.format(Math.abs(n))}`;

  function renderSeers() {
    const body = $("seers");
    if (!body) return;
    body.replaceChildren();
    if (!state.seers.length) {
      const tr = el("tr");
      const td = el("td", "muted", "No one has been scored yet. Forecast an open question and be the first on the table.");
      td.colSpan = 5;
      tr.append(td);
      body.append(tr);
      return;
    }
    for (const r of state.seers.slice(0, 10)) {
      const tr = el("tr", r.address === state.address ? "is-you" : "");
      const who = el("td");
      const seer = el("div", "seer");
      const g = el("span", "seer__gnome");
      g.setAttribute("aria-hidden", "true");
      g.innerHTML = gnomeSVG(r.address, r.level);
      seer.append(g, link(`${WEB}:p/${r.address}`, "", r.name));
      who.append(seer);
      tr.append(el("td", "", String(r.rank)), who, el("td", "", `Lv ${r.level} · ${r.title}`),
        el("td", `num ${r.rating > 0 ? "pos" : r.rating < 0 ? "neg" : ""}`, signed(r.rating)),
        el("td", "num", signed(r.honor)));
      body.append(tr);
    }
  }

  async function loadSeers() {
    try {
      state.seers = parseBoard(await qrender("board"));
      renderSeers();
    } catch (err) {
      if (!state.seers.length) {
        const body = $("seers");
        if (body) body.innerHTML = '<tr><td colspan="5" class="muted">The leaderboard couldn\'t be loaded right now.</td></tr>';
      }
    }
  }

  // ---------- the player's seat ----------

  // loadMine reads the connected player's forecasts on the open questions.
  async function loadMine() {
    const open = state.questions.filter((q) => q.status === "open");
    await Promise.all(open.map(async (q) => {
      try {
        state.mine.set(q.id, await qevalInt(`ForecastOf(${q.id}, ${JSON.stringify(state.address)})`));
      } catch { /* keep what we had */ }
    }));
  }

  async function renderSeat() {
    const seat = $("seat");
    if (!seat) return;
    seat.replaceChildren();
    if (!state.address) {
      seat.className = "seat";
      const text = el("div", "seat__text");
      text.append(el("strong", "", "Forecast right here."),
        el("span", "muted", " Connect the Adena wallet to sign forecasts on gno.land. Browsing needs nothing."));
      const btn = el("button", "btn btn--primary btn--sm", "Connect wallet");
      btn.type = "button";
      btn.addEventListener("click", () => connect().catch(() => {}));
      seat.append(text, btn);
      return;
    }
    seat.className = "seat seat--in";
    const gnome = el("span", "seat__gnome");
    gnome.setAttribute("aria-hidden", "true");
    const text = el("div", "seat__text");
    text.append(el("strong", "mono", short(state.address)), el("span", "muted", " reading your record…"));
    seat.append(gnome, text, link(`${WEB}:p/${state.address}`, "btn btn--sm", "Your page →"));
    gnome.innerHTML = gnomeSVG(state.address, 1);
    try {
      const [rating, level, title, honor, forecasts, scored] = (await qevalString(`PlayerInfo(${JSON.stringify(state.address)})`)).split("|");
      gnome.innerHTML = gnomeSVG(state.address, +level);
      text.replaceChildren(
        el("strong", "", `Level ${level} · ${title}`),
        el("span", "muted mono", ` ${short(state.address)} · rating ${+rating > 0 ? "+" : ""}${fmt.format(+rating)} · ${forecasts} forecast${forecasts === "1" ? "" : "s"}, ${scored} scored · honor ${honor}`)
      );
    } catch {
      text.lastChild.textContent = " couldn't read your record right now.";
    }
  }

  // ---------- wallet (Adena) ----------

  const wallet = () => window.adena;

  function setWalletButton() {
    const btn = $("wallet-btn");
    if (!btn) return;
    btn.textContent = state.address ? short(state.address) : "connect_wallet";
    btn.title = state.address ? `Connected: ${state.address}` : "Connect the Adena wallet";
  }

  function showNoWallet() {
    const seat = $("seat");
    if (!seat) return;
    seat.className = "seat seat--warn";
    seat.replaceChildren();
    const text = el("div", "seat__text");
    text.append(el("strong", "", "No gno.land wallet found."),
      el("span", "muted", " Install Adena, create an account, then reload this page."));
    seat.append(text, link("https://adena.app", "btn btn--primary btn--sm", "Get Adena →"));
    seat.scrollIntoView({ behavior: "smooth", block: "center" });
  }

  const ok = (res) => res && (res.status === "success" || res.code === 0);

  // ensureNetwork makes the wallet use this page's chain, adding gno.land
  // mainnet to the wallet first if it doesn't know it.
  async function ensureNetwork(adena) {
    let res = await adena.SwitchNetwork(CHAIN);
    if (ok(res) || res.type === "REDUNDANT_CHANGE_REQUEST") return;
    if (res.type === "UNADDED_NETWORK") {
      res = await adena.AddNetwork({ chainId: CHAIN, chainName: "gno.land mainnet", rpcUrl: RPC });
      if (!ok(res) && res.type !== "NETWORK_ALREADY_EXISTS") throw new Error(res.message || "couldn't add the gno.land mainnet network");
      res = await adena.SwitchNetwork(CHAIN);
      if (ok(res) || res.type === "REDUNDANT_CHANGE_REQUEST") return;
    }
    throw new Error(res.message || `switch the wallet to ${CHAIN}`);
  }

  async function connect() {
    const adena = wallet();
    if (!adena) {
      showNoWallet();
      throw new Error("no wallet");
    }
    const est = await adena.AddEstablish("Seerhall");
    if (!ok(est) && est.type !== "ALREADY_CONNECTED") throw new Error(est.message || "connection refused");
    await ensureNetwork(adena);
    const acc = await adena.GetAccount();
    if (!ok(acc) || !acc.data || !acc.data.address) throw new Error(acc.message || "no account");
    await setAddress(acc.data.address);
    return acc.data;
  }

  async function setAddress(addr) {
    state.address = addr;
    state.mine.clear();
    state.notes.clear();
    setWalletButton();
    renderSeat();
    renderSeers();
    if (state.loaded) {
      await loadMine();
      renderBoard();
    }
  }

  // explain turns a wallet or chain failure into one plain sentence.
  function explain(res) {
    const tx = res && res.data && (res.data.deliver_tx || res.data.check_tx);
    const log = [res && res.message, tx && tx.ResponseBase && tx.ResponseBase.Log].filter(Boolean).join(" ");
    if (res && (res.type === "TRANSACTION_REJECTED" || res.type === "SIGN_REJECTED")) return "You cancelled the signature. Nothing was sent.";
    if (res && res.type === "WALLET_LOCKED") return "Unlock Adena and try again.";
    const known = [
      "forecasting is closed", "hosts cannot forecast", "probability must be between 1 and 99",
      "insufficient funds", "insufficient fee", "account not found",
    ].find((m) => log.toLowerCase().includes(m));
    if (known === "account not found" || known === "insufficient funds") {
      return "This account needs GNOT on gno.land mainnet: a first forecast on a question takes up to about 0.5 GNOT (a 0.06 GNOT fee plus a storage deposit of 0.1–0.45 GNOT). Fund it, then try again.";
    }
    if (known) return known[0].toUpperCase() + known.slice(1) + ".";
    const line = log.split("\n").map((s) => s.trim()).find(Boolean);
    return line ? line.slice(0, 160) : "The transaction failed.";
  }

  async function submitForecast(id, prob) {
    state.drafts.set(id, prob);
    const note = (kind, text, extra) => {
      state.notes.set(id, { kind, text, ...extra });
      renderBoard();
    };
    try {
      if (!state.address) await connect();
    } catch (err) {
      if (wallet()) note("err", `Couldn't connect: ${err.message}.`);
      return;
    }
    const adena = wallet();
    state.busy.add(id);
    note("info", "Confirm the forecast in Adena…");
    try {
      await ensureNetwork(adena);
      const res = await adena.DoContract({
        messages: [{
          type: "/vm.m_call",
          value: { caller: state.address, send: "", pkg_path: PKG, func: "Forecast", args: [String(id), String(prob)] },
        }],
        gasFee: GAS_FEE,
        gasWanted: GAS_WANTED,
        memo: "seerhall",
        networkInfo: { chainId: CHAIN, rpcUrl: RPC },
      });
      state.busy.delete(id);
      if (!ok(res)) return note("err", explain(res));
      state.mine.set(id, prob);
      state.drafts.delete(id);
      note("ok", `Forecast saved: ${prob}% on #${id}.`, { href: `${WEB}:p/${state.address}`, linkText: "Your page →" });
      load();
      renderSeat();
    } catch (err) {
      state.busy.delete(id);
      note("err", explain({ message: err && err.message }));
    }
  }

  function initWallet() {
    const btn = $("wallet-btn");
    if (btn) btn.addEventListener("click", () => {
      if (state.address) {
        document.getElementById("tavern").scrollIntoView({ behavior: "smooth" });
        return;
      }
      connect().catch(() => {});
    });
    renderSeat();
    // Adena injects itself after the page loads; follow account changes.
    const hook = () => {
      const adena = wallet();
      if (!adena || typeof adena.On !== "function") return;
      adena.On("changedAccount", (addr) => { if (state.address && typeof addr === "string") setAddress(addr); });
      adena.On("changedNetwork", () => { if (state.address) load(); });
    };
    if (document.readyState === "complete") hook(); else window.addEventListener("load", hook);
  }

  drawGnomes();
  if ($("seers-link")) $("seers-link").href = `${WEB}:board`;
  initWallet();
  load();
  // Keep the board current while the tab is visible.
  setInterval(() => { if (!document.hidden && !state.busy.size) load(); }, 60000);
})();
