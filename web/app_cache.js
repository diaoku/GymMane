// Keeps the app on the phone so it opens without internet. Loaded by push_sw.js.
//
// The app's files have the same names in every build. The server lists them with their hashes (app_files.json), and a
// file is stored under its hash after checking it. A page gets only files of the build it was opened with: a new
// build is completed in the background and used by the next page that opens. Nothing here ever reloads a page.
(() => {
  const scope = self.registration.scope;
  const root = new URL(scope).pathname;
  // Several people share one origin, each with an own path.
  const prefix = `gymmane|${root}|`;
  const names = { files: `${prefix}files-1`, notes: `${prefix}notes-1`, fonts: `${prefix}fonts-1` };

  const MB = 1024 * 1024;
  const HOUR = 3600 * 1000;
  // Left free for the person's own data, which matters more than the pictures.
  const RESERVE = 150 * MB;
  const CALM = 10 * 60 * 1000;

  const open = (name) => caches.open(names[name]);
  const enc = (path) => path.split('/').map(encodeURIComponent).join('/');
  const fileKey = (hash, path) => `${scope}__app/file/${hash}/${enc(path)}`;
  const pageKey = (build) => `${scope}__app/page/${build}`;
  const listKey = (build) => `${scope}__app/list/${build}`;
  const notesKey = `${scope}__app/notes`;

  const isEngine = (path) => path.startsWith('main.dart.') || path.startsWith('canvaskit/');
  // The app opens without these. Sounds and AssetManifest.bin (the web app reads the .json one) are here because
  // download managers on computers take or hold up such files.
  const isExtra = (path) =>
    /^(assets\/assets\/(audio|art|badges|badges3d|food|seasonal)\/|assets\/(NOTICES|AssetManifest\.bin)$|icons\/)/.test(path);

  /** Browsers use one of several compiled versions; the parts of one version belong together. */
  const family = (path) => {
    if (path.startsWith('main.dart.js')) return 'main-js';
    if (path.startsWith('main.dart.')) return 'main-wasm';
    return path.replace(/\.[^/]*$/, '');
  };

  // ---- Notes: which build is current and which page uses which one ----

  let notesLoad;
  const notes = () => (notesLoad ??= (async () => {
    const hit = await (await open('notes')).match(notesKey);
    return { clients: {}, ...(hit ? await hit.json() : {}) };
  })().catch(() => ({ clients: {} })));

  let saving = Promise.resolve();
  const save = () => (saving = saving.then(async () => {
    const n = await notes();
    await (await open('notes')).put(notesKey, new Response(JSON.stringify(n)));
  }).catch(() => {}));

  const lists = new Map();
  async function listOf(build) {
    if (!build) return null;
    if (!lists.has(build)) {
      const hit = await (await open('notes')).match(listKey(build));
      if (!hit) return null;
      lists.set(build, await hit.json());
    }
    return lists.get(build);
  }

  const entry = (list, path) => (list && Object.hasOwn(list, path) ? list[path] : null);

  // ---- Downloading ----

  const problem = (kind) => Object.assign(new Error(kind), { kind });
  const isFull = (e) => e && (e.name === 'QuotaExceededError' || e.code === 22);

  async function get(url, options, limit = 60000) {
    const stop = new AbortController();
    const timer = setTimeout(() => stop.abort(), limit);
    try {
      const res = await fetch(url, { credentials: 'same-origin', redirect: 'error', signal: stop.signal, ...options });
      const body = res.ok ? await res.arrayBuffer() : null;
      return { res, body };
    } finally {
      clearTimeout(timer);
    }
  }

  /** The isolation headers have to stay: without them the wasm renderer does not get its threads. */
  function keepable(res, body) {
    const headers = new Headers({ 'cache-control': 'no-cache' });
    for (const h of ['content-type', 'cross-origin-opener-policy', 'cross-origin-embedder-policy',
      'cross-origin-resource-policy', 'x-content-type-options', 'referrer-policy']) {
      const v = res.headers.get(h);
      if (v) headers.set(h, v);
    }
    return new Response(body, { status: 200, headers });
  }

  async function hashOf(body) {
    const all = new Uint8Array(await crypto.subtle.digest('SHA-256', body));
    return btoa(String.fromCharCode(...all.subarray(0, 18))).replace(/\+/g, '-').replace(/\//g, '_');
  }

  async function download(path, [hash, size], limit = Math.min(30000 + size / 10, 280000)) {
    // The second try is for a browser cache that holds the file of another build.
    for (const cache of ['no-cache', 'reload']) {
      // Slow connections get their time, at 10 kB/s, but one stuck file does not hold up everything for long.
      const { res, body } = await get(scope + enc(path), { cache }, limit);
      if (res.status === 404) throw problem('changed');
      // The server never says this: a download manager on the computer took the file (they do so with .bin and .wav).
      if (res.status === 204) throw problem('taken');
      if (!body) throw problem('network');
      if (await hashOf(body) === hash) return keepable(res, body);
    }
    throw problem('changed');
  }

  async function store(path, want) {
    let res;
    try {
      res = await download(path, want);
    } catch (e) {
      if (e.kind === 'taken' && isExtra(path)) return;
      throw e;
    }
    await (await open('files')).put(fileKey(want[0], path), res);
  }

  /** Runs a few downloads at a time. The first error stops the rest and is thrown when none is running any more. */
  async function each(items, work) {
    const queue = [...items];
    const errors = [];
    await Promise.all([1, 2, 3, 4].map(async () => {
      while (queue.length && !errors.length) await work(queue.shift()).catch((e) => errors.push(e));
    }));
    if (errors.length) throw errors[0];
  }

  // ---- Bringing a build to the phone ----

  /** The files this phone needs of a build. Until a page told which compiled version it uses, all of them. */
  function needed(list, n) {
    const known = n.used && n.used.key === (entry(list, 'flutter_bootstrap.js') || [])[0] ? n.used.families : null;
    const all = Object.keys(list).filter((p) => !isEngine(p) || !known || known.includes(family(p)));
    return { core: all.filter((p) => !isExtra(p)), extra: all.filter(isExtra) };
  }

  /** Deletes what neither the current build nor an open page needs. */
  async function prune({ alsoKeep, extras = true } = {}) {
    const n = await notes();
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const alive = new Set(windows.map((c) => c.id));
    // Where pages cannot be told apart, the open one uses the build given out last.
    const keep = new Set([n.current, alsoKeep, n.blind && n.last].filter(Boolean));
    for (const [id, [build, at]] of Object.entries(n.clients)) {
      const age = Date.now() - at;
      // A page that is just opening is not in the list of windows yet.
      if (alive.has(id) || age < 60000) keep.add(build);
      else if (age > 24 * HOUR) delete n.clients[id];
    }
    await save();
    const wanted = new Set([notesKey]);
    for (const build of keep) {
      const list = await listOf(build);
      if (!list) continue;
      wanted.add(pageKey(build)).add(listKey(build));
      const parts = needed(list, n);
      for (const p of extras ? [...parts.core, ...parts.extra] : parts.core) wanted.add(fileKey(list[p][0], p));
    }
    for (const name of ['files', 'notes']) {
      const cache = await open(name);
      for (const req of await cache.keys()) if (!wanted.has(req.url)) await cache.delete(req);
    }
    for (const build of [...lists.keys()]) if (!keep.has(build)) lists.delete(build);
  }

  async function missing(list, paths) {
    const have = new Set((await (await open('files')).keys()).map((r) => r.url));
    return paths.filter((p) => !have.has(fileKey(list[p][0], p)));
  }

  async function roomFor(list, paths) {
    if (!navigator.storage || !navigator.storage.estimate) return true;
    const { quota, usage } = await navigator.storage.estimate();
    if (!quota) return true;
    return quota - usage > paths.reduce((sum, p) => sum + list[p][1], 0) + RESERVE;
  }

  /** Returns true when there is nothing left to do for now. */
  async function bring(client, used) {
    const n = await notes();
    const { res, body } = await get(`${scope}app_files.json`, { cache: 'no-cache' }, 60000);
    // A proxy also says 404 while the server is restarting; that must not cost the stored app.
    if (res.status === 404 && res.headers.get('x-gymmane-app') === 'none') {
      // No app at this address any more, for example a server that now has one path for each person.
      n.current = null;
      await prune();
      return true;
    }
    if (!body) return false;
    const { build, files: list } = JSON.parse(new TextDecoder().decode(body));
    if (typeof build !== 'string' || !entry(list, 'flutter_bootstrap.js')) return false;
    const files = await open('files');

    const families = [...new Set(used.map(family))];
    if (families.some((f) => f.startsWith('main-')) && families.some((f) => f.startsWith('canvaskit/'))) {
      const own = await listOf((n.clients[client] || [])[0]);
      // The same loader chooses the same version again; another loader may choose differently.
      n.used = { key: (entry(own || list, 'flutter_bootstrap.js') || [])[0], families };
      await save();
    }

    if (n.full && n.full.build === build && Date.now() < n.full.until) return true;

    const complete = async () => {
      await (await open('notes')).put(listKey(build), new Response(JSON.stringify(list)));
      lists.set(build, list);
      if (!await files.match(pageKey(build))) {
        const page = await get(`${scope}index.html`, { cache: 'no-cache' });
        // The sign-in page has the same address and status, but no build.
        if (!page.body || page.res.headers.get('x-gymmane-build') !== build) return false;
        await files.put(pageKey(build), keepable(page.res, page.body));
      }
      await each(await missing(list, needed(list, n).core), (p) => store(p, list[p]));
      return true;
    };
    try {
      if (!await complete()) return false;
    } catch (e) {
      if (!isFull(e)) throw e;
      try {
        await prune({ alsoKeep: build, extras: false });
        if (!await complete()) return false;
      } catch (e2) {
        if (!isFull(e2)) throw e2;
        // Rather no copy than an old one for ever: the app comes from the server again.
        n.current = null;
        n.full = { build, until: Date.now() + 24 * HOUR };
        await prune({ extras: false });
        return true;
      }
    }
    if (n.current !== build) {
      n.current = build;
      await save();
    }
    await prune({ extras: !(n.tight > Date.now()) });
    await freshFonts().catch(() => {});

    const saver = navigator.connection && navigator.connection.saveData;
    if (saver || n.tight > Date.now()) return true;
    const rest = await missing(list, needed(list, n).extra);
    if (!rest.length || !await roomFor(list, rest)) return true;
    // Sounds first: the end of a rest is heard, pictures can wait.
    rest.sort((a, b) => b.includes('/audio/') - a.includes('/audio/'));
    let stuck = false;
    try {
      await each(rest, (p) => store(p, list[p]).catch((e) => {
        if (e.name !== 'AbortError') throw e;
        stuck = true;
      }));
    } catch (e) {
      if (!isFull(e)) throw e;
      n.tight = Date.now() + 7 * 24 * HOUR;
      await prune({ extras: false });
    }
    return !stuck;
  }

  let running;
  let calmUntil = 0;
  function update(client, used) {
    if (running) return running;
    if (Date.now() < calmUntil) return Promise.resolve(true);
    running = bring(client, used)
      .then((done) => {
        if (done) calmUntil = Date.now() + CALM;
        return done;
      }, () => false)
      .finally(() => { running = null; });
    return running;
  }

  // ---- Fonts the owner of the server installed ----

  const fontsUrl = `${scope}api/fonts`;

  let freshening;
  /** Stores the list only after its files, so a stored list can always be used. */
  const freshFonts = () => (freshening ??= (async () => {
    const answer = await get(fontsUrl, { cache: 'no-cache' }, 60000);
    if (!answer.body || !/json/.test(answer.res.headers.get('content-type') || '')) return;
    const list = JSON.parse(new TextDecoder().decode(answer.body));
    if (!Array.isArray(list)) return;
    const cache = await open('fonts');
    const wanted = new Set([fontsUrl]);
    for (const f of list) {
      const url = `${fontsUrl}/${encodeURIComponent(f.file)}`;
      const font = await get(url, {});
      if (!font.body || !/^font\//.test(font.res.headers.get('content-type') || '')) return;
      await cache.put(url, keepable(font.res, font.body));
      wanted.add(url);
    }
    await cache.put(fontsUrl, keepable(answer.res, answer.body));
    for (const req of await cache.keys()) if (!wanted.has(req.url)) await cache.delete(req);
  })().finally(() => { freshening = null; }));

  async function font(event, url) {
    const hit = await open('fonts').then((c) => c.match(url)).catch(() => null);
    return hit || fetch(event.request);
  }

  // ---- Answering the page ----

  async function page(event) {
    const n = await notes();
    if (n.signedOut) {
      const res = await fetch(event.request);
      if (res.headers.get('x-gymmane-build')) {
        n.signedOut = false;
        event.waitUntil(save());
      }
      return res;
    }
    // A broken browser storage must not keep the app from opening.
    const hit = await (async () =>
      n.current && await listOf(n.current) && await (await open('files')).match(pageKey(n.current)))().catch(() => null);
    if (!hit) return fetch(event.request);
    n.last = n.current;
    if (event.resultingClientId) n.clients[event.resultingClientId] = [n.current, Date.now()];
    else n.blind = true; // Old browsers do not tell which page is opening.
    event.waitUntil(save());
    return hit;
  }

  async function leave(event) {
    const res = await fetch(event.request);
    const n = await notes();
    n.signedOut = true;
    event.waitUntil(save());
    return res;
  }

  async function buildOf(event) {
    const n = await notes();
    const own = n.clients[event.clientId];
    if (own) return own[0];
    if (!n.last) return null;
    if (n.blind) return n.last;
    // The renderer's threads are clients of their own and start with the page.
    const client = event.clientId && await self.clients.get(event.clientId);
    return client && client.type === 'window' ? null : n.last;
  }

  /** Safari asks for sound files in ranges and refuses a whole answer. */
  async function part(request, res) {
    const range = /^bytes=(\d+)-(\d*)$/.exec(request.headers.get('range') || '');
    if (!range) return res;
    const body = await res.arrayBuffer();
    const from = Number(range[1]);
    const to = Math.min(range[2] ? Number(range[2]) : Infinity, body.byteLength - 1);
    const headers = new Headers(res.headers);
    if (from > to) {
      headers.set('content-range', `bytes */${body.byteLength}`);
      return new Response(null, { status: 416, headers });
    }
    headers.set('content-range', `bytes ${from}-${to}/${body.byteLength}`);
    headers.set('accept-ranges', 'bytes');
    return new Response(body.slice(from, to + 1), { status: 206, headers });
  }

  async function file(event, path) {
    const build = await buildOf(event).catch(() => null);
    const want = build && entry(await listOf(build).catch(() => null), path);
    // A page that came from the server goes on with the server.
    if (!want) return fetch(event.request);
    const key = fileKey(want[0], path);
    const hit = await open('files').then((c) => c.match(key)).catch(() => null);
    if (hit) return part(event.request, hit);
    try {
      // The app may wait for a sound or picture while it starts.
      const res = await download(path, want, isExtra(path) ? 8000 : undefined);
      const copy = res.clone();
      event.waitUntil(open('files').then((c) => c.put(key, copy)).catch(() => {}));
      return part(event.request, res);
    } catch (e) {
      if (e.kind === 'taken') return fetch(event.request);
      const n = await notes();
      if (e.kind === 'changed' && !isExtra(path) && n.current === build) {
        // This copy cannot be completed any more: the next start takes the app from the server.
        n.current = null;
        calmUntil = 0;
        event.waitUntil(save());
      }
      throw e;
    }
  }

  self.addEventListener('activate', (event) => event.waitUntil((async () => {
    const own = Object.values(names);
    for (const name of await caches.keys()) if (name.startsWith(prefix) && !own.includes(name)) await caches.delete(name);
  })().catch(() => {})));

  self.addEventListener('message', (event) => {
    if (!event.data || event.data.gm !== 'app') return;
    const used = [];
    for (const url of event.data.used || []) {
      if (`${url}`.startsWith(scope)) used.push(decodeURIComponent(new URL(url).pathname.slice(root.length)));
    }
    const from = event.source;
    event.waitUntil(update(from && from.id, used).then((done) => from && from.postMessage({ gm: 'app', done })));
  });

  self.addEventListener('fetch', (event) => {
    const { request } = event;
    if (request.method !== 'GET') return;
    const url = new URL(request.url);
    if (url.origin !== new URL(scope).origin || !url.pathname.startsWith(root)) return;
    let path;
    try {
      path = decodeURIComponent(url.pathname.slice(root.length));
    } catch (_) {
      return;
    }
    if (request.mode === 'navigate') {
      if (path === '' || path === 'index.html') event.respondWith(page(event));
      else if (path === 'logout') event.respondWith(leave(event));
      return;
    }
    if (path === 'api/fonts' || path.startsWith('api/fonts/')) {
      event.respondWith(font(event, url.origin + url.pathname));
      return;
    }
    if (path === '' || path === 'app_files.json' || path.startsWith('api/')) return;
    event.respondWith(file(event, path));
  });
})();
