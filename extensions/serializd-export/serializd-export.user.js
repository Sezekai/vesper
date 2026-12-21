// ==UserScript==
// @name         Serializd export for Vesper
// @namespace    https://github.com/Sezekai/vesper
// @version      1.3.0
// @description  Saves everything from your Serializd account (diary, ratings, reviews, watched, watching, watchlist, paused and dropped) as a file Vesper can import.
// @match        https://www.serializd.com/*
// @match        https://serializd.com/*
// @icon         https://raw.githubusercontent.com/Sezekai/vesper/main/extensions/serializd-export/icons/icon-48.png
// @grant        GM_registerMenuCommand
// @grant        GM_addStyle
// @grant        GM_xmlhttpRequest
// @connect      serializddesktop.onrender.com
// @connect      serializd.com
// @run-at       document-idle
// @downloadURL  https://raw.githubusercontent.com/Sezekai/vesper/main/extensions/serializd-export/serializd-export.user.js
// @updateURL    https://raw.githubusercontent.com/Sezekai/vesper/main/extensions/serializd-export/serializd-export.user.js
// ==/UserScript==
// Built from export.js and panel.css by tools/build_userscript.py; edit those, not this.

GM_addStyle(".vx-panel {\n  position: fixed; right: 20px; bottom: 20px; z-index: 2147483647; width: 380px; box-sizing: border-box;\n  padding: 16px 18px; border-radius: 14px; border: 1px solid #2c332e;\n  background: #141816; color: #e8ece9; box-shadow: 0 12px 40px rgba(0, 0, 0, .55);\n  font: 13px/1.45 system-ui, -apple-system, \"Segoe UI\", sans-serif;\n}\n.vx-panel * { box-sizing: border-box; font: inherit; }\n.vx-head { display: flex; align-items: center; margin-bottom: 10px; }\n.vx-title { flex: 1; font-weight: 700; font-size: 15px; }\n.vx-x { background: none; border: 0; color: #8b958e; font-size: 20px; cursor: pointer; line-height: 1; padding: 0 4px; }\n.vx-x:hover { color: #e8ece9; }\n.vx-label { display: block; color: #8b958e; font-size: 12px; }\n.vx-label input {\n  display: block; width: 100%; margin-top: 4px; padding: 7px 10px; border-radius: 8px;\n  border: 1px solid #2c332e; background: #0d100e; color: #e8ece9; outline: none;\n}\n.vx-label input:focus { border-color: #b4e36c; }\n.vx-row { display: flex; gap: 8px; margin: 12px 0; }\n.vx-btn {\n  padding: 7px 14px; border-radius: 8px; border: 1px solid #2c332e; background: #1d221f; color: #e8ece9;\n  cursor: pointer; font-weight: 600;\n}\n.vx-btn:hover { background: #252b27; }\n.vx-primary { background: #b4e36c; border-color: #b4e36c; color: #11150f; }\n.vx-primary:hover { background: #c4ec85; }\n.vx-progress { margin: 4px 0 8px; }\n.vx-track { height: 8px; border-radius: 4px; background: #232925; overflow: hidden; }\n.vx-fill { height: 100%; width: 0; border-radius: 4px; background: linear-gradient(90deg, #6fd3a8, #b4e36c); transition: width .25s; }\n.vx-nums { display: flex; justify-content: space-between; margin-top: 4px; color: #8b958e; font-size: 12px; font-variant-numeric: tabular-nums; }\n.vx-step { color: #e8ece9; }\n.vx-counts { margin-top: 4px; color: #8b958e; font-size: 12px; }\n.vx-saved { margin-top: 8px; color: #b4e36c; }\n.vx-saved:empty { display: none; }\n.vx-panel > .vx-btn { margin-top: 8px; }\n\n.vx-fab {\n  position: fixed; right: 16px; bottom: 16px; z-index: 2147483646; padding: 7px 12px; border-radius: 999px;\n  border: 1px solid #2c332e; background: #141816; color: #b4e36c; cursor: pointer; opacity: .85;\n  font: 600 12px/1 system-ui, -apple-system, \"Segoe UI\", sans-serif; box-shadow: 0 4px 16px rgba(0, 0, 0, .4);\n}\n.vx-fab:hover { opacity: 1; }\n");
// Serializd export for Vesper.
// Runs on serializd.com, reads your account through the same API the site uses
// (so private profiles work while you're signed in), and saves:
//   serializd-<user>-<date>.csv      what Vesper imports (Import → Bring everything over → Serializd)
//   serializd-<user>-<date>-raw.json everything Serializd sent, untouched, in case anything needs checking
(() => {
  if (window.__vesperSerializd) return;
  window.__vesperSerializd = true;

  const HEADERS = { 'X-Requested-With': 'serializd_vercel', Accept: 'application/json, text/plain, */*' };
  const LISTS = [
    // [label, Vesper status word, candidate paths (the first that answers is used)]
    ['Watched', 'Watched', ['watchedpage_v2/{n}?sort_by=date_added_desc', 'watchedpage/{n}?sort_by=date_added_desc']],
    ['Currently watching', 'Watching', ['currently_watching_page/{n}?sort_by=date_added_desc', 'currentlywatchingpage_v2/{n}?sort_by=date_added_desc']],
    ['Watchlist', 'Watchlist', ['watchlistpage_v2/{n}?sort_by=date_added_desc', 'watchlistpage/{n}?sort_by=date_added_desc']],
    ['Paused', 'Paused', ['paused_page/{n}?sort_by=date_added_desc', 'pausedpage_v2/{n}?sort_by=date_added_desc']],
    ['Dropped', 'Dropped', ['dropped_page/{n}?sort_by=date_added_desc', 'droppedpage_v2/{n}?sort_by=date_added_desc']],
  ];
  // When a show is on more than one list, the first of these wins.
  const STATUS_ORDER = ['Watching', 'Paused', 'Dropped', 'Watched', 'Watchlist'];

  // Firefox gives content scripts `content.fetch`, which sends the request as the page itself (with its sign-in).
  // eslint-disable-next-line no-undef
  const pageFetch = typeof content !== 'undefined' && content && content.fetch ? content.fetch.bind(content) : window.fetch.bind(window);
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  // ------------------------------------------------------------------ learning
  // Serializd changes its addresses now and then. Rather than rely on guesses, the
  // script watches which /api/ addresses the site's own pages load (Firefox keeps a
  // list of them) and uses the same ones. They're remembered between pages.
  const SEEN_KEY = 'vesper-export-seen';
  function seenUrls() {
    let saved = [];
    try {
      saved = JSON.parse(localStorage.getItem(SEEN_KEY) || '[]');
    } catch (e) {}
    const now = performance.getEntriesByType('resource').map((e) => e.name).filter((u) => /\/api\//.test(u) && !/\.(js|css|png|jpe?g|webp|svg|woff2?)(\?|$)/.test(u));
    const all = [...new Set([...now, ...saved])].slice(-300);
    try {
      localStorage.setItem(SEEN_KEY, JSON.stringify(all));
    } catch (e) {}
    return all;
  }
  try {
    performance.setResourceTimingBufferSize(3000);
  } catch (e) {}
  seenUrls();
  setInterval(seenUrls, 3000);

  // An address the site loaded, made into a pattern: {u} for the user, {n} for the page.
  function template(url, user) {
    let x;
    try {
      x = new URL(url, location.origin);
    } catch (e) {
      return null;
    }
    const names = [user, encodeURIComponent(user)].map((n) => n.toLowerCase());
    const parts = x.pathname.split('/');
    let hasUser = false;
    for (let i = 0; i < parts.length; i++) {
      if (names.includes(decodeURIComponent(parts[i]).toLowerCase()) || names.includes(parts[i].toLowerCase())) {
        parts[i] = '{u}';
        hasUser = true;
      }
    }
    if (!hasUser) return null;
    let paged = false;
    for (const k of ['page', 'pageNumber', 'page_number', 'p']) {
      if (x.searchParams.has(k)) {
        x.searchParams.set(k, '{n}');
        paged = true;
      }
    }
    if (!paged && /^\d+$/.test(parts[parts.length - 1])) {
      parts[parts.length - 1] = '{n}';
      paged = true;
    }
    if (!paged) x.searchParams.set('page', '{n}');
    return `${x.origin}${parts.join('/')}${x.search.replace(/%7Bn%7D/g, '{n}')}`;
  }

  // Patterns the site has used for a list, from what it loaded: the ones naming the
  // list best first.
  function learned(user, want, avoid = []) {
    const out = [];
    for (const u of seenUrls()) {
      const low = u.toLowerCase().replace(user.toLowerCase(), '');
      if (!want.some((w) => low.includes(w)) || avoid.some((a) => low.includes(a))) continue;
      const t = template(u, user);
      if (t && !out.includes(t)) out.push(t);
    }
    return out;
  }

  // ------------------------------------------------------------------ panel
  let panel, els = {}, job = null;

  function el(tag, attrs = {}, ...kids) {
    const e = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs)) {
      if (k === 'class') e.className = v;
      else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
      else e.setAttribute(k, v);
    }
    for (const k of kids) e.append(k);
    return e;
  }

  function guessUser() {
    const fromUrl = location.pathname.match(/^\/user\/([^/]+)/);
    // The signed-in user's own profile link is in the site's menu.
    const links = [...document.querySelectorAll('a[href^="/user/"]')]
      .map((a) => a.getAttribute('href').match(/^\/user\/([^/?#]+)/))
      .filter(Boolean)
      .map((m) => decodeURIComponent(m[1]));
    const saved = localStorage.getItem('vesper-export-user');
    return saved || links[0] || (fromUrl && decodeURIComponent(fromUrl[1])) || '';
  }

  function openPanel() {
    if (panel) {
      panel.style.display = '';
      return;
    }
    els.user = el('input', { type: 'text', placeholder: 'your Serializd username', spellcheck: 'false' });
    els.user.value = guessUser();
    els.start = el('button', { class: 'vx-btn vx-primary', onclick: start }, 'Export');
    els.stop = el('button', { class: 'vx-btn', onclick: () => job && (job.stopped = true), style: 'display:none' }, 'Stop');
    els.bar = el('div', { class: 'vx-fill' });
    els.pct = el('span', { class: 'vx-pct' }, '0%');
    els.time = el('span', { class: 'vx-time' }, '');
    els.step = el('div', { class: 'vx-step' }, 'Ready. Your account is read the same way the site reads it; nothing is changed on Serializd.');
    els.counts = el('div', { class: 'vx-counts' });
    els.saved = el('div', { class: 'vx-saved' });
    els.again = el('button', { class: 'vx-btn', onclick: saveFiles, style: 'display:none' }, 'Save the files again');
    els.report = el('button', { class: 'vx-btn', onclick: copyReport, style: 'display:none' }, 'Copy report');
    panel = el(
      'div',
      { class: 'vx-panel' },
      el('div', { class: 'vx-head' },
        el('div', { class: 'vx-title' }, 'Export to Vesper'),
        el('button', { class: 'vx-x', title: 'Close', onclick: () => (panel.style.display = 'none') }, '×')),
      el('label', { class: 'vx-label' }, 'Username', els.user),
      el('div', { class: 'vx-row' }, els.start, els.stop),
      el('div', { class: 'vx-progress' }, el('div', { class: 'vx-track' }, els.bar), el('div', { class: 'vx-nums' }, els.pct, els.time)),
      els.step,
      els.counts,
      els.saved,
      el('div', { class: 'vx-row' }, els.again, els.report),
    );
    document.body.append(panel);
  }

  // What the site loaded and what the script tried, to work out new addresses.
  async function copyReport() {
    const user = els.user.value.trim();
    const hide = (t) => t.split(user).join('{user}');
    const text = [
      'Serializd export report',
      `page: ${hide(location.pathname)}`,
      '',
      'Serializd loaded:',
      ...seenUrls().map(hide),
      '',
      'The script tried:',
      ...((job && job.tried) || []).map(hide),
    ].join('\n');
    try {
      await navigator.clipboard.writeText(text);
      els.report.textContent = 'Copied';
    } catch (e) {
      download('serializd-export-report.txt', text, 'text/plain');
      els.report.textContent = 'Saved as a file';
    }
    setTimeout(() => (els.report.textContent = 'Copy report'), 2500);
  }

  function fmt(s) {
    s = Math.max(0, Math.round(s));
    const m = Math.floor(s / 60), r = s % 60;
    return m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m}:${String(r).padStart(2, '0')}`;
  }

  function show(done, total, step) {
    const p = total > 0 ? Math.min(1, done / total) : 0;
    els.bar.style.width = `${(p * 100).toFixed(1)}%`;
    els.pct.textContent = `${Math.floor(p * 100)}%  (${done} of ${total})`;
    const gone = (Date.now() - job.t0) / 1000;
    const left = p > 0.02 ? (gone / p) * (1 - p) : null;
    els.time.textContent = `${fmt(gone)} gone · ${left == null ? 'working out time left…' : fmt(left) + ' left'}`;
    if (step) els.step.textContent = step;
    els.counts.textContent = `${job.diary.length} diary entries · ${Object.keys(job.lists).length} shows on lists · ${Object.keys(job.shows).length} shows looked up · ${job.requests} requests${job.failed ? ` · ${job.failed} failed` : ''}`;
  }

  // ------------------------------------------------------------------ API
  // Serializd's pages are on serializd.com but their data comes from another server.
  const API_BASE = 'https://serializddesktop.onrender.com/api';
  // The server the site itself was last seen using, else the known one.
  function apiBase(user) {
    for (const u of seenUrls()) {
      if (!template(u, user)) continue;
      const m = u.match(/^(https?:\/\/[^/]+.*?\/api)\//);
      if (m) return m[1];
    }
    return API_BASE;
  }

  // Ways to ask, best first. A page isn't allowed to read another server's answer
  // unless that server agrees; Tampermonkey's own request doesn't have that limit.
  const WAYS = [];
  if (typeof GM_xmlhttpRequest === 'function') {
    WAYS.push(['tampermonkey', (url) => new Promise((resolve, reject) => {
      GM_xmlhttpRequest({
        method: 'GET', url, headers: HEADERS, timeout: 60000,
        onload: (r) => resolve({ status: r.status, text: r.responseText }),
        onerror: (r) => reject(new Error((r && r.error) || 'network error')),
        ontimeout: () => reject(new Error('timed out')),
      });
    })]);
  }
  const viaFetch = (credentials) => async (url) => {
    const r = await pageFetch(url, { headers: HEADERS, credentials });
    return { status: r.status, text: await r.text() };
  };
  WAYS.push(['page', viaFetch('omit')], ['page, signed in', viaFetch('include')]);

  // One address. The JSON it gave, or null when it isn't there or isn't allowed.
  async function api(path) {
    const url = /^https?:/.test(path) ? path : `${job.base}/${path}`;
    for (let attempt = 0; attempt < 3; attempt++) {
      let busy = false, answered = false;
      for (const way of [...WAYS].sort((x, y) => (y[0] === job.way) - (x[0] === job.way))) {
        if (job.stopped) throw new Error('stopped');
        job.requests++;
        let res;
        try {
          res = await way[1](url);
        } catch (e) {
          job.tried.push(`${way[0]}: ${e.message} ${url}`);
          continue;
        }
        if (res.status >= 200 && res.status < 300) {
          let j;
          try {
            j = JSON.parse(res.text);
          } catch (e) {
            job.tried.push(`${way[0]}: ${res.status}, not JSON ${url}`);
            answered = true;
            continue;
          }
          job.way = way[0];
          await sleep(120); // be gentle with the site
          return j;
        }
        job.tried.push(`${way[0]}: ${res.status} ${url}`);
        if (res.status === 429 || res.status >= 500) {
          busy = true;
          break;
        }
        answered = true;
        if (res.status !== 401 && res.status !== 403) return null; // not there
      }
      if (answered && !busy) return null;
      if (attempt < 2) {
        els.step.textContent = `Serializd isn't answering; trying again in ${3 * (attempt + 1)} s…`;
        await sleep(3000 * (attempt + 1));
      }
    }
    throw new Error(`no answer for ${url}`);
  }

  // Tries each pattern until one gives results; null when none do.
  async function readList(patterns, label, onItems) {
    const u = encodeURIComponent(job.user);
    for (const t of patterns) {
      const before = job.done;
      try {
        const raw = await allPages((n) => t.replace('{u}', u).replace('{n}', n), label, onItems);
        if (raw != null) return raw;
      } catch (e) {
        // Stopped, or it broke part-way: don't start over with another pattern.
        if (e.message === 'stopped' || job.done > before) throw e;
      }
    }
    return null;
  }

  // The list in a page of results, wherever it is.
  function items(j) {
    if (Array.isArray(j)) return j;
    if (!j || typeof j !== 'object') return [];
    let best = [];
    for (const v of Object.values(j)) if (Array.isArray(v) && v.length > best.length) best = v;
    return best;
  }
  function pages(j) {
    if (!j || typeof j !== 'object') return null;
    const v = j.totalPages ?? j.total_pages ?? j.numPages ?? j.pages ?? j.pageCount;
    return typeof v === 'number' ? v : null;
  }
  const first = (...v) => v.find((x) => x !== undefined && x !== null && x !== '');

  function day(v) {
    if (v == null || v === '') return '';
    if (typeof v === 'number') return new Date(v > 1e12 ? v : v * 1000).toISOString().slice(0, 10);
    const s = String(v);
    const m = s.match(/^(\d{4})-(\d{2})-(\d{2})/);
    if (m) return `${m[1]}-${m[2]}-${m[3]}`;
    const d = new Date(s);
    return isNaN(d) ? '' : d.toISOString().slice(0, 10);
  }

  // Reads every page of one paged list. `pathFor(n)` gives the path of page n.
  async function allPages(pathFor, label, onItems) {
    let n = 1, total = null, raw = [], last = '';
    for (;;) {
      const j = await api(pathFor(n));
      if (j == null) return n === 1 ? null : raw;
      const got = items(j);
      // A list without pages gives the same answer every time.
      const same = JSON.stringify(got);
      if (n > 1 && same === last) return raw;
      last = same;
      raw.push(j);
      onItems(got);
      total = pages(j) ?? total;
      if (total != null) job.known[label] = total;
      job.done++;
      show(job.done, job.total(), `${label}: page ${n}${total ? ` of ${total}` : ''}`);
      if (!got.length || (total != null && n >= total) || n > 1000) return raw;
      n++;
    }
  }

  // ------------------------------------------------------------------ export
  async function start() {
    const user = els.user.value.trim().replace(/^@/, '');
    if (!user) {
      els.step.textContent = 'Type your Serializd username first.';
      els.user.focus();
      return;
    }
    localStorage.setItem('vesper-export-user', user);
    els.start.style.display = 'none';
    els.stop.style.display = '';
    els.again.style.display = 'none';
    els.report.style.display = 'none';
    els.saved.textContent = '';
    job = {
      user, t0: Date.now(), stopped: false, requests: 0, failed: 0, done: 0, tried: [], missing: [], base: apiBase(user), way: null,
      known: {}, // label → pages
      showsToLook: 0,
      diary: [], lists: {}, shows: {}, raw: { user, exported: new Date().toISOString(), diary: [], lists: {}, shows: {} },
      total() {
        // Every list's pages (one each until its first page says how many), plus one per show.
        const listPages = ['Diary', ...LISTS.map((l) => l[0])].reduce((a, l) => a + (this.known[l] ?? 1), 0);
        return listPages + this.showsToLook;
      },
    };
    try {
      // The diary: every log and review, with dates and ratings.
      const d = await readList([
        ...learned(user, ['diary']),
        'user/{u}/diary?page={n}&include_target=ALL',
        'user/{u}/diary?page={n}',
      ], 'Diary', (got) => job.diary.push(...got));
      if (d == null) throw new Error('NODIARY');
      job.raw.diary = d;

      // The lists: watched, watching, watchlist, paused, dropped.
      for (const [label, status, paths] of LISTS) {
        const words = { Watched: [['watched'], ['currently']], 'Currently watching': [['currently', 'watching_page', 'watchingpage'], []], Watchlist: [['watchlist'], []], Paused: [['pause'], []], Dropped: [['drop'], []] }[label];
        const raw = await readList([...learned(user, words[0], words[1]), ...paths.map((x) => `user/{u}/${x}`)], label, (got) => {
            for (const it of got) {
              const id = first(it.showId, it.show_id, it.show?.id, it.id);
              if (id == null) continue;
              const e = (job.lists[id] ??= { statuses: [], added: '', name: '', item: it, seasons: {} });
              const ss = first(it.seasonIds, it.season_ids, it.watchedSeasonIds, it.seasons);
              if (Array.isArray(ss)) e.seasons[status] = [...(e.seasons[status] || []), ...ss.map((x) => String(x && typeof x === 'object' ? first(x.id, x.seasonId, x.season_id) : x))];
              e.statuses.push(status);
              e.added = e.added || day(first(it.dateAdded, it.date_added, it.createdAt, it.created_at));
              e.name = e.name || first(it.showName, it.show_name, it.show?.name, it.name, it.title) || '';
            }
        });
        if (raw == null) {
          job.missing.push(label);
          job.known[label] = 1;
          job.done++;
        }
        job.raw.lists[label] = raw ?? 'not available';
      }

      // Each show once: its name, first-air year and seasons.
      const ids = new Set([...job.diary.map((r) => first(r.showId, r.show_id, r.show?.id)), ...Object.keys(job.lists)].filter((x) => x != null).map(String));
      job.showsToLook = ids.size;
      let i = 0;
      for (const id of ids) {
        i++;
        try {
          const j = await api(`show/${id}`);
          if (j) {
            job.shows[id] = j;
            job.raw.shows[id] = j;
          }
        } catch (e) {
          if (e.message === 'stopped') throw e;
          job.failed++;
        }
        job.done++;
        show(job.done, job.total(), `Looking up shows: ${i} of ${ids.size}`);
      }
      show(job.total(), job.total(), 'Done.');
      saveFiles();
    } catch (e) {
      if (e.message === 'stopped') {
        els.step.textContent = 'Stopped. Nothing was saved.';
      } else if (e.message === 'NODIARY') {
        els.step.textContent = `Couldn't find where Serializd keeps your diary. Open your Diary page on Serializd (Profile → Diary), scroll down until more entries load, then press Export again: the script learns the address from what the page loads. If it still can't, press "Copy report" and send it to Claude.`;
        els.report.style.display = '';
      } else {
        els.step.textContent = `Couldn't finish: ${e.message}`;
        els.report.style.display = '';
        if (job.diary.length || Object.keys(job.lists).length) {
          els.step.textContent += ' Saving what was read so far.';
          saveFiles();
        }
      }
    } finally {
      els.start.style.display = '';
      els.start.textContent = 'Export again';
      els.stop.style.display = 'none';
    }
  }

  // ------------------------------------------------------------------ files
  function showInfo(id) {
    const j = job.shows[id] || {};
    const s = j.show && typeof j.show === 'object' ? j.show : j;
    const seasons = (s.seasons || j.seasons || []).map((x) => ({
      id: String(first(x.id, x.seasonId, x.season_id) ?? ''),
      n: first(x.seasonNumber, x.season_number, x.number),
      eps: first(x.episodeCount, x.episode_count, x.numberOfEpisodes),
      name: x.name,
    }));
    return {
      name: first(s.name, s.title, s.showName, s.original_name) || '',
      year: (String(first(s.premiereDate, s.premiere_date, s.firstAirDate, s.first_air_date, s.releaseDate) || '').match(/\d{4}/) || [''])[0],
      tmdb: first(s.tmdbId, s.tmdb_id, s.id, id),
      seasons,
    };
  }

  function buildRows() {
    // Ratings: Serializd keeps half stars as 1–10; if every rating is 5 or under with halves, it's out of 5.
    const rs = job.diary.map((r) => Number(first(r.rating, r.score))).filter((x) => x > 0);
    const outOf5 = rs.length > 0 && Math.max(...rs) <= 5 && rs.some((x) => x % 1 !== 0);
    const rate = (v) => (v == null || v === '' || Number(v) <= 0 ? '' : String(outOf5 ? Number(v) * 2 : Number(v)));

    const groups = {}; // showId|season → logs
    for (const r of job.diary) {
      const showId = String(first(r.showId, r.show_id, r.show?.id) ?? '');
      if (!showId) continue;
      const info = showInfo(showId);
      const seasonId = first(r.seasonId, r.season_id, r.season?.id);
      let season = first(r.seasonNumber, r.season_number, r.season?.seasonNumber);
      if (season == null) {
        // "Season 2", when the entry only has the season's name.
        const m = String(first(r.seasonName, r.season_name, r.season?.name) || '').match(/^\s*season\s+(\d+)/i);
        if (m) season = Number(m[1]);
      }
      if (season == null && seasonId != null) season = info.seasons.find((s) => s.id === String(seasonId))?.n;
      const key = `${showId}|${season ?? ''}`;
      const g = (groups[key] ??= { showId, season, logs: [] });
      g.logs.push({
        date: day(first(r.backdate, r.watchedDate, r.dateWatched, r.date_watched, r.loggedDate, r.dateAdded, r.date_added, r.createdAt, r.created_at)),
        rating: first(r.rating, r.score),
        review: first(r.reviewText, r.review_text, r.review, r.text) || '',
        episode: first(r.episodeNumber, r.episode_number, r.episode?.episodeNumber),
        rewatch: !!first(r.isRewatch, r.is_rewatch, r.rewatch),
        name: first(r.showName, r.show_name, r.show?.name) || '',
      });
    }

    const rows = [];
    const statusOf = (id) => {
      const st = job.lists[id]?.statuses || [];
      return STATUS_ORDER.find((s) => st.includes(s)) || '';
    };
    const withSeasons = new Set();
    // The latest season you logged, per show: "still watching" means that one.
    const latestSeason = {};
    for (const g of Object.values(groups)) {
      if (g.season != null) latestSeason[g.showId] = Math.max(latestSeason[g.showId] ?? -1, Number(g.season));
    }
    for (const g of Object.values(groups)) {
      const info = showInfo(g.showId);
      const logs = g.logs.filter((l) => l.date).sort((a, b) => a.date.localeCompare(b.date));
      const whole = g.logs.filter((l) => l.episode == null); // season or show reviews, not single episodes
      const eps = new Set(g.logs.filter((l) => l.episode != null).map((l) => Number(l.episode)));
      let status = statusOf(g.showId);
      if (g.season != null) {
        withSeasons.add(g.showId);
        if (status === 'Watching' && Number(g.season) < latestSeason[g.showId]) status = 'Watched';
        if (!status) status = whole.length ? 'Watched' : 'Watching';
        const total = info.seasons.find((s) => String(s.n) === String(g.season))?.eps;
        if (status === 'Watching' && total && eps.size >= total) status = 'Watched';
      } else if (!status) {
        status = 'Watched';
      }
      const rated = [...whole].reverse().find((l) => l.rating != null && Number(l.rating) > 0);
      const reviewed = [...whole].reverse().find((l) => l.review);
      rows.push({
        Title: info.name || g.logs.find((l) => l.name)?.name || job.lists[g.showId]?.name || `Serializd show ${g.showId}`,
        Year: info.year,
        Season: g.season ?? '',
        Status: status,
        'Rating out of 10': rate(rated?.rating),
        Started: logs[0]?.date || '',
        Finished: status === 'Watched' ? logs[logs.length - 1]?.date || '' : '',
        'Episodes watched': eps.size || '',
        Rewatches: g.logs.filter((l) => l.rewatch && l.episode == null).length || '',
        Review: reviewed?.review || '',
        'TMDB ID': info.tmdb ?? g.showId,
        'Serializd ID': g.showId,
      });
    }
    // Shows on a list: a row for each season marked there that has no diary entry,
    // or one row for the show when the list doesn't say which seasons.
    for (const [id, e] of Object.entries(job.lists)) {
      const info = showInfo(id);
      const row = (season, status) => rows.push({
        Title: info.name || e.name || `Serializd show ${id}`,
        Year: info.year,
        Season: season,
        Status: status,
        'TMDB ID': info.tmdb ?? id,
        'Serializd ID': id,
        'Date added': e.added,
      });
      const done = new Set(Object.values(groups).filter((g) => g.showId === String(id)).map((g) => String(g.season ?? '')));
      let any = done.size > 0;
      for (const status of STATUS_ORDER) {
        for (const sid of e.seasons[status] || []) {
          const n = info.seasons.find((x) => x.id === sid)?.n;
          if (n == null || done.has(String(n))) continue;
          done.add(String(n));
          any = true;
          row(n, status);
        }
      }
      if (!any) row('', statusOf(id));
    }
    rows.sort((a, b) => a.Title.localeCompare(b.Title) || String(a.Season).localeCompare(String(b.Season), undefined, { numeric: true }));
    return rows;
  }

  function csv(rows) {
    const cols = ['Title', 'Year', 'Season', 'Status', 'Rating out of 10', 'Started', 'Finished', 'Episodes watched', 'Rewatches', 'Review', 'TMDB ID', 'Serializd ID', 'Date added'];
    const q = (v) => {
      const s = v == null ? '' : String(v);
      return /[",\n\r]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
    };
    return '\ufeff' + [cols.join(','), ...rows.map((r) => cols.map((c) => q(r[c])).join(','))].join('\r\n') + '\r\n';
  }

  function download(name, text, type) {
    const url = URL.createObjectURL(new Blob([text], { type }));
    const a = el('a', { href: url, download: name, style: 'display:none' });
    document.body.append(a);
    a.click();
    setTimeout(() => {
      a.remove();
      URL.revokeObjectURL(url);
    }, 5000);
  }

  function saveFiles() {
    const rows = buildRows();
    const stamp = new Date().toISOString().slice(0, 10);
    const base = `serializd-${job.user.replace(/[^\w.-]+/g, '_')}-${stamp}`;
    download(`${base}.csv`, csv(rows), 'text/csv');
    setTimeout(() => download(`${base}-raw.json`, JSON.stringify(job.raw, null, 1), 'application/json'), 600);
    const seasons = rows.filter((r) => r.Season !== '').length;
    els.saved.textContent = `Saved ${base}.csv (${rows.length} rows: ${seasons} seasons, ${rows.length - seasons} shows) and ${base}-raw.json to your downloads. In Vesper: Import → Bring everything over → Serializd → Choose files…, and pick the .csv.`;
    if (job.missing.length) {
      els.saved.textContent += ` Not included, because Serializd's address for them wasn't found: ${job.missing.join(', ')}. Open each of those under Shows on your profile, then export again.`;
      els.report.style.display = '';
    }
    els.again.style.display = '';
  }

  if (typeof GM_info === 'undefined' && typeof browser !== 'undefined' && browser.runtime && browser.runtime.onMessage) {
    // The Firefox add-on: its toolbar button opens the panel.
    browser.runtime.onMessage.addListener((m) => {
      if (m && m.cmd === 'open') openPanel();
    });
  } else {
    // The Tampermonkey script: a small button in the corner, and the Tampermonkey menu.
    const fab = el('button', { class: 'vx-fab', title: 'Export your Serializd to Vesper', onclick: () => openPanel() }, 'Export to Vesper');
    document.body.append(fab);
    if (typeof GM_registerMenuCommand === 'function') GM_registerMenuCommand('Export to Vesper', () => openPanel());
  }
  if (location.search.includes('vesper-export=1')) openPanel();
})();
