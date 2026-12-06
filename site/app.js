// Seerhall landing page: reads the live realm on Onyx and draws the gnomes.
//
// Everything shown here comes from read-only `vm/qeval` queries against the
// public Onyx RPC; there is no backend. If the RPC can't be reached, the page
// says so and links to the realm instead of showing made-up numbers.
//
// For local testing, ?rpc=<url>&pkg=<realm path> points it at another node.
(() => {
  "use strict";

  const params = new URLSearchParams(location.search);
  const RPC = params.get("rpc") || "https://rpc.onyx.testnets.gno.land:443";
  const PKG = params.get("pkg") || "gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall";
  const WEB = "https://onyx.testnets.gno.land/" + PKG.replace(/^gno\.land\//, "");
  const MAX_QUESTIONS = 24; // newest questions read for the board and stats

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
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 8000);
    try {
      // A plain string body keeps this a "simple" CORS request (no preflight).
      const res = await fetch(RPC, {
        method: "POST",
        body: JSON.stringify({
          jsonrpc: "2.0",
          id: 1,
          method: "abci_query",
          params: { path: "vm/qeval", data: b64encode(`${PKG}.${expr}`) },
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

  // ---------- rendering ----------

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

  function renderHero(q) {
    const status = $("hero-status");
    status.textContent = q.status;
    status.className = `tag ${statusClass(q.status)}`;
    $("hero-id").textContent = `#${q.id}`;
    $("hero-title").textContent = q.title;
    $("hero-crowd").textContent = q.forecasts ? `${q.crowd}%` : "–";
    $("hero-fill").style.width = `${q.forecasts ? q.crowd : 0}%`;
    $("hero-seers").textContent = `${seers(q.forecasts)} · ${timing(q)}`;
    $("hero-link").href = `${WEB}:q/${q.id}`;
  }

  function questionCard(q) {
    const a = el("a", "q");
    a.href = `${WEB}:q/${q.id}`;

    const head = el("div", "q__head");
    head.append(el("span", `tag ${statusClass(q.status)}`, q.status), el("span", "mono muted", `#${q.id}`));

    const bar = el("div", "crowd__bar");
    const fill = el("div", "crowd__fill");
    fill.style.width = `${q.forecasts ? q.crowd : 0}%`;
    bar.append(fill);

    const foot = el("div", "q__foot");
    const crowd = el("span");
    crowd.append(el("strong", "", q.forecasts ? `${q.crowd}%` : "–"), document.createTextNode(" YES"));
    foot.append(crowd, el("span", "", `${seers(q.forecasts)} · ${timing(q)}`));

    a.append(head, el("span", "q__title", q.title), bar, foot);
    return a;
  }

  function renderBoard(questions) {
    const box = $("questions");
    box.replaceChildren();
    if (!questions.length) {
      box.append(el("p", "notice", "No questions yet. The first host to ask one opens the tavern."));
      return;
    }
    // Open questions first, then the most recent.
    const order = { open: 0, closed: 1, "awaiting report": 1, reported: 2, disputed: 2, final: 3, annulled: 4 };
    const sorted = [...questions].sort((a, b) => (order[a.status] ?? 5) - (order[b.status] ?? 5) || b.id - a.id);
    for (const q of sorted.slice(0, 6)) box.append(questionCard(q));
  }

  function renderOffline(err) {
    const status = $("hero-status");
    status.textContent = "offline";
    status.className = "tag";
    $("hero-title").textContent = "Couldn't reach the Onyx RPC from this browser.";
    $("hero-seers").textContent = "open the realm directly";
    $("hero-link").href = WEB;
    $("stat-questions").textContent = "–";
    $("stat-forecasts").textContent = "–";
    $("stats-src").textContent = "Onyx RPC unreachable right now; numbers appear when it responds.";

    const box = $("questions");
    box.replaceChildren();
    const p = el("p", "notice");
    p.append(document.createTextNode("The live board couldn't be loaded. "));
    const a = el("a", "", "Open the tavern on gnoweb →");
    a.href = WEB;
    p.append(a);
    box.append(p);
    console.warn("seerhall: live data unavailable:", err);
  }

  let loaded = false;

  async function load() {
    try {
      const count = await qevalInt("QuestionCount()");
      const ids = [];
      for (let id = count; id >= 1 && ids.length < MAX_QUESTIONS; id--) ids.push(id);
      const infos = await Promise.all(ids.map((id) => qevalString(`Info(${id})`).then(parseInfo, () => null)));
      const questions = infos.filter(Boolean);

      $("stat-questions").textContent = fmt.format(count);
      const total = questions.reduce((s, q) => s + q.forecasts, 0);
      $("stat-forecasts").textContent = fmt.format(total);
      $("stats-src").textContent =
        count > questions.length
          ? `live from ${new URL(RPC).hostname} · forecasts across the newest ${questions.length} questions`
          : `live from ${new URL(RPC).hostname}`;

      // Feature the open question with the most forecasts, else the newest.
      const open = questions.filter((q) => q.status === "open");
      const hero = open.sort((a, b) => b.forecasts - a.forecasts || b.id - a.id)[0] || questions[0];
      if (hero) {
        renderHero(hero);
      } else {
        $("hero-status").textContent = "empty";
        $("hero-title").textContent = "No questions yet.";
      }
      renderBoard(questions);
      loaded = true;
    } catch (err) {
      // A failed refresh keeps the last good data on screen.
      if (!loaded) renderOffline(err);
    }
  }

  drawGnomes();
  load();
  // Keep the board current while the tab is visible.
  setInterval(() => { if (!document.hidden) load(); }, 60000);
})();
