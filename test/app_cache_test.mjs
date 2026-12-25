// The service worker's logic with a pretend browser. Run: node --test test/app_cache_test.mjs
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';

const web = new URL('../web/', import.meta.url);
const origin = 'https://gym.test';
const ISO = {
  'cross-origin-opener-policy': 'same-origin',
  'cross-origin-embedder-policy': 'require-corp',
  'cross-origin-resource-policy': 'same-origin',
};
const hash = (s) => createHash('sha256').update(s).digest().subarray(0, 18).toString('base64url');

const build = (v, extra = {}) => ({
  'flutter_bootstrap.js': 'loader',
  'main.dart.js': `js ${v}`,
  'main.dart.wasm': `wasm ${v}`,
  'main.dart.mjs': `mjs ${v}`,
  'canvaskit/canvaskit.js': 'ck',
  'canvaskit/canvaskit.wasm': 'ck wasm',
  'canvaskit/skwasm.js': 'sk',
  'canvaskit/skwasm.wasm': 'sk wasm',
  'assets/AssetManifest.bin': `assets ${v}`,
  'assets/assets/audio/a.wav': '0123456789',
  'assets/assets/art/squat.txt': `squat ${v}`,
  'assets/assets/food/rice.webp': 'rice',
  ...extra,
});

/** One browser and one server for the whole origin. */
function world() {
  const stores = new Map();
  const w = { files: build(1), id: 'b1', online: true, signedIn: true, missing: false, room: Infinity, asked: [], fonts: [], stores };
  w.used = () => [...stores.values()].reduce((n, c) => n + [...c.values()].reduce((m, r) => m + r.size, 0), 0);
  w.caches = {
    open: async (name) => {
      if (!stores.has(name)) stores.set(name, new Map());
      const c = stores.get(name);
      const key = (k) => (typeof k === 'string' ? k : k.url);
      return {
        match: async (k) => c.get(key(k))?.res.clone(),
        put: async (k, res) => {
          const size = (await res.clone().arrayBuffer()).byteLength;
          // Notes are tiny; only the app's files count here.
          if (name.includes('files') && w.used() + size > w.room) throw new DOMException('full', 'QuotaExceededError');
          c.set(key(k), { res, size });
        },
        delete: async (k) => c.delete(key(k)),
        keys: async () => [...c.keys()].map((url) => ({ url })),
      };
    },
    keys: async () => [...stores.keys()],
    delete: async (n) => stores.delete(n),
  };
  w.serve = (url) => {
    const [, person, path] = /^\/(\w+)\/(.*)$/.exec(decodeURIComponent(new URL(url).pathname));
    w.asked.push(`${person}/${path}`);
    w.onAsk?.(path);
    if (!w.online) throw new TypeError('offline');
    const res = (body, type = 'text/plain', headers = {}, status = 200) =>
      new Response(body, { status, headers: { 'content-type': type, ...ISO, ...headers } });
    if (path === 'app_files.json') {
      if (w.missing) return res('', 'text/plain', w.missing === 'proxy' ? {} : { 'x-gymmane-app': 'none' }, 404);
      return res(JSON.stringify({
        build: `${w.id}-${person}`,
        files: Object.fromEntries(Object.entries(w.files).map(([p, s]) => [p, [hash(s), s.length]])),
      }), 'application/json');
    }
    if (path === '' || path === 'index.html') {
      return w.signedIn ? res(`app ${w.id} ${person}`, 'text/html', { 'x-gymmane-build': `${w.id}-${person}` }) : res('sign in', 'text/html');
    }
    if (path === 'login' || path === 'logout') return res(path, 'text/html');
    if (path === 'api/fonts') return w.signedIn ? res(JSON.stringify(w.fonts), 'application/json') : res('{}', 'application/json', {}, 401);
    if (path.startsWith('api/fonts/')) return res('glyphs', 'font/ttf');
    if (path.startsWith('api/')) return res('{"rev":1}', 'application/json');
    if (path === w.taken) return new Response(null, { status: 204 });
    if (path === w.stuck) throw new DOMException('timeout', 'AbortError');
    return Object.hasOwn(w.files, path) ? res(w.files[path], 'x/y') : res('', 'text/plain', {}, 404);
  };
  return w;
}

/** The worker of one person. Calling it again is the same worker after the browser stopped and restarted it. */
function worker(w, person = 'ali', windows = new Map()) {
  const scope = `${origin}/${person}/`;
  const on = {};
  const shown = [];
  const self = {
    registration: { scope, showNotification: async (title) => shown.push(title) },
    addEventListener: (type, f) => (on[type] ??= []).push(f),
    skipWaiting: () => {},
    clients: {
      matchAll: async () => [...windows.values()],
      get: async (id) => windows.get(id) ?? (id === 'thread' ? { id, type: 'worker' } : undefined),
    },
  };
  const box = vm.createContext({
    self, caches: w.caches, navigator: { storage: { estimate: async () => ({ quota: 1e12, usage: 0 }) } },
    fetch: async (r) => w.serve(typeof r === 'string' ? r : r.url),
    Response, Headers, URL, AbortController, setTimeout, clearTimeout, crypto, btoa, TextDecoder, Uint8Array, console,
  });
  box.importScripts = (f) => vm.runInContext(readFileSync(new URL(f, web), 'utf8'), box);
  box.importScripts('push_sw.js');

  const fire = async (type, event) => {
    const waits = [];
    let answer;
    event.waitUntil = (p) => waits.push(p);
    event.respondWith = (p) => (answer = p);
    for (const f of on[type] ?? []) f(event);
    const res = answer === undefined ? 'untouched' : await Promise.resolve(answer).catch((e) => e);
    for (let i = 0; i < waits.length; i++) await waits[i];
    return res;
  };
  const text = async (r) => (r instanceof Response ? r.text() : r);
  const request = (path, mode, headers = {}, method = 'GET') => ({ url: scope + path, mode, method, headers: new Headers(headers) });
  return {
    windows, shown, fire,
    raw: (page, path, headers) => fire('fetch', { request: request(path, 'cors', headers), clientId: page }),
    async get(page, path) { return text(await this.raw(page, path)); },
    async go(page, path = '', method = 'GET', blind = false) {
      const res = await fire('fetch', { request: request(path, 'navigate', {}, method), clientId: '', resultingClientId: blind ? undefined : page });
      windows.set(page, { id: page, type: 'window' });
      return text(res);
    },
    close: (page) => windows.delete(page),
    async ask(page, used = ['main.dart.js', 'canvaskit/canvaskit.js', 'canvaskit/canvaskit.wasm']) {
      let done;
      await fire('message', { data: { gm: 'app', used: used.map((u) => scope + u) }, source: { id: page, postMessage: (m) => (done = m.done) } });
      return done;
    },
    files: () => [...(w.stores.get(`gymmane|/${person}/|files-1`)?.keys() ?? [])].map((k) => k.slice(scope.length)),
  };
}

/** The browser shows this as a failed request. */
const offline = (r) => typeof r !== 'string';

test('opens without internet after one visit, with the isolation headers', async () => {
  const w = world();
  const sw = worker(w);
  assert.equal(await sw.go('p1'), 'app b1 ali');
  assert.equal(await sw.ask('p1'), true);
  w.online = false;
  const later = worker(w);
  assert.equal(await later.go('p2'), 'app b1 ali');
  const js = await later.raw('p2', 'main.dart.js');
  for (const [k, v] of Object.entries(ISO)) assert.equal(js.headers.get(k), v);
  assert.equal(await js.text(), 'js 1');
  assert.equal(await later.get('p2', 'assets/assets/art/squat.txt'), 'squat 1');
  assert.equal(await later.get('thread', 'canvaskit/canvaskit.js'), 'ck');
});

test('stores only the compiled version this browser uses', async () => {
  const w = world();
  const sw = worker(w);
  await sw.ask('p1');
  const files = sw.files().join('\n');
  assert.match(files, /main\.dart\.js/);
  assert.match(files, /canvaskit\.wasm/);
  assert.doesNotMatch(files, /main\.dart\.wasm|skwasm/);
  // Another loader may choose differently: everything until a page has told.
  w.files = build(2, { 'flutter_bootstrap.js': 'loader 2' });
  w.id = 'b2';
  const next = worker(w);
  await next.go('p2');
  await next.ask('p2');
  assert.match(next.files().join('\n'), /skwasm/);
  const after = worker(w);
  after.windows.clear();
  await after.go('p3');
  await after.ask('p3', ['main.dart.wasm', 'main.dart.mjs', 'canvaskit/skwasm.js']);
  assert.ok(!after.files().some((f) => f.endsWith('main.dart.js') && f.includes(hash('js 2'))));
  assert.ok(after.files().some((f) => f.endsWith('skwasm.wasm')));
});

test('an update waits for the next page and never mixes builds', async () => {
  const w = world();
  await worker(w).ask('p0');
  const sw = worker(w);
  await sw.go('p1');
  w.files = build(2);
  w.id = 'b2';
  w.asked = [];
  assert.equal(await sw.ask('p1'), true);
  assert.ok(!w.asked.includes('ali/assets/assets/food/rice.webp'), 'unchanged files are not loaded again');
  // The open page, for example a workout, stays on its build.
  assert.equal(await sw.get('p1', 'main.dart.js'), 'js 1');
  assert.equal(await sw.go('p2'), 'app b2 ali');
  assert.equal(await sw.get('p2', 'main.dart.js'), 'js 2');
  assert.equal(await sw.get('p1', 'assets/assets/art/squat.txt'), 'squat 1');
});

test('a file of another build is refused, and the next start is repaired from the server', async () => {
  const w = world();
  await worker(w).ask('p0');
  const sw = worker(w);
  await sw.go('p1');
  const store = w.stores.get('gymmane|/ali/|files-1');
  for (const k of [...store.keys()]) if (k.endsWith('main.dart.js') || k.endsWith('squat.txt')) store.delete(k);
  w.files = build(2);
  w.id = 'b2';
  assert.ok(offline(await sw.get('p1', 'assets/assets/art/squat.txt')));
  assert.ok(offline(await sw.get('p1', 'main.dart.js')));
  assert.equal(await sw.go('p2'), 'app b2 ali');
});

test('a server update in the middle of the download is not taken as a build', async () => {
  const w = world();
  const sw = worker(w);
  w.onAsk = (path) => {
    if (path === 'index.html') { w.files = build(2); w.id = 'b2'; }
  };
  assert.equal(await sw.ask('p1'), false);
  w.onAsk = null;
  assert.equal(await sw.ask('p1'), true);
  w.online = false;
  assert.equal(await sw.go('p2'), 'app b2 ali');
});

test('goes on where a lost connection stopped it', async () => {
  const w = world();
  w.onAsk = (path) => { if (path === 'canvaskit/canvaskit.wasm') w.online = false; };
  assert.equal(await worker(w).ask('p1'), false);
  assert.ok(offline(await worker(w).go('p2')), 'half a build is never opened');
  w.onAsk = null;
  w.online = true;
  w.asked = [];
  assert.equal(await worker(w).ask('p1'), true);
  assert.ok(!w.asked.includes('ali/flutter_bootstrap.js'));
});

test('a proxy that says 404 for a stopped server does not cost the stored app', async () => {
  const w = world();
  await worker(w).ask('p1');
  w.missing = 'proxy';
  const sw = worker(w);
  assert.equal(await sw.ask('p1'), false);
  w.online = false;
  assert.equal(await sw.go('p2'), 'app b1 ali');
});

test('the sign-in page never becomes the app', async () => {
  const w = world();
  w.signedIn = false;
  const sw = worker(w);
  assert.equal(await sw.ask('p1'), false);
  assert.equal(sw.files().length, 0);
  w.signedIn = true;
  await sw.ask('p1');
  for (const path of ['login', 'api/state', 'api/media/a.jpg', 'app_files.json', 'foo/bar']) {
    assert.equal(await sw.go('p2', path), 'untouched', path);
  }
  assert.equal(await sw.get('p2', 'api/state'), 'untouched');
  assert.equal(await sw.go('p2', 'login', 'POST'), 'untouched');
  // After signing out the server decides again.
  assert.equal(await sw.go('p2', 'logout'), 'logout');
  w.signedIn = false;
  assert.equal(await sw.go('p3'), 'sign in');
  w.signedIn = true;
  assert.equal(await sw.go('p4'), 'app b1 ali');
  w.online = false;
  assert.equal(await sw.go('p5'), 'app b1 ali');
});

test('people on one address never get each other\'s page', async () => {
  const w = world();
  const ali = worker(w, 'ali');
  await ali.ask('p1');
  const reza = worker(w, 'reza');
  w.online = false;
  assert.ok(offline(await reza.go('q1')));
  w.online = true;
  await reza.ask('q1');
  await reza.fire('activate', {});
  w.missing = true;
  assert.equal(await worker(w, 'reza').ask('q1'), true);
  w.online = false;
  assert.ok(offline(await worker(w, 'reza').go('q2')));
  assert.equal(await worker(w, 'ali').go('p2'), 'app b1 ali');
});

test('server fonts work offline, other api answers do not', async () => {
  const w = world();
  w.fonts = [{ file: 'My Font.ttf', weight: 400 }];
  await worker(w).ask('p1');
  w.online = false;
  const sw = worker(w);
  assert.deepEqual(JSON.parse(await sw.get('p2', 'api/fonts')), w.fonts);
  assert.equal(await sw.get('p2', 'api/fonts/My%20Font.ttf'), 'glyphs');
  const all = [...w.stores.values()].flatMap((c) => [...c.keys()]);
  assert.ok(!all.some((k) => k.includes('/api/') && !k.includes('/api/fonts')));
});

test('a full phone keeps the app and drops the pictures', async () => {
  const w = world();
  w.files = build(1, { 'assets/assets/art/big.txt': 'x'.repeat(5000) });
  w.room = 3000;
  const sw = worker(w);
  assert.equal(await sw.ask('p1'), true);
  assert.ok(!sw.files().some((f) => f.includes('/art/')));
  w.online = false;
  assert.equal(await sw.go('p2'), 'app b1 ali');
});

test('without room for the app itself it comes from the server', async () => {
  const w = world();
  const sw = worker(w);
  await sw.ask('p1');
  w.files = build(2, { 'main.dart.js': 'x'.repeat(5000) });
  w.id = 'b2';
  w.room = 3000;
  const next = worker(w);
  assert.equal(await next.ask('p1'), true);
  assert.equal(await next.go('p2'), 'app b2 ali');
  w.asked = [];
  await worker(w).ask('p2');
  assert.ok(!w.asked.includes('ali/main.dart.js'), 'does not try again all the time');
});

test('a download manager that takes a sound file does not stop the rest', async () => {
  const w = world();
  w.taken = 'assets/assets/audio/a.wav';
  await worker(w).ask('p1');
  w.online = false;
  assert.equal(await worker(w).go('p2'), 'app b1 ali');
});

test('a stuck sound file is asked for again and holds up nothing', async () => {
  const w = world();
  w.stuck = 'assets/assets/audio/a.wav';
  const sw = worker(w);
  assert.equal(await sw.ask('p1'), false);
  assert.ok(sw.files().some((f) => f.endsWith('squat.txt')));
  w.stuck = null;
  assert.equal(await sw.ask('p1'), true);
  assert.ok(sw.files().some((f) => f.endsWith('a.wav')));
});

test('a build without one of its main files is never used', async () => {
  const w = world();
  await worker(w).ask('p1');
  w.files = build(2);
  w.id = 'b2';
  w.taken = 'assets/AssetManifest.bin.json';
  w.files[w.taken] = 'json 2';
  assert.equal(await worker(w).ask('p1'), false);
  assert.equal(await worker(w).go('p2'), 'app b1 ali');
});

test('an old browser that does not name its pages keeps the open page on its build', async () => {
  const w = world();
  await worker(w).ask('p0');
  const sw = worker(w);
  await sw.go('p1', '', 'GET', true);
  w.files = build(2);
  w.id = 'b2';
  assert.equal(await sw.ask('p1'), true);
  assert.equal(await sw.get('p1', 'main.dart.js'), 'js 1');
  assert.equal(await sw.get('p1', 'assets/assets/art/squat.txt'), 'squat 1');
});

test('sound files can be read in ranges', async () => {
  const w = world();
  await worker(w).ask('p0');
  const sw = worker(w);
  await sw.go('p1');
  const res = await sw.raw('p1', 'assets/assets/audio/a.wav', { range: 'bytes=2-4' });
  assert.equal(res.status, 206);
  assert.equal(res.headers.get('content-range'), 'bytes 2-4/10');
  assert.equal(await res.text(), '234');
});

test('notifications work without any download', async () => {
  const w = world();
  w.online = false;
  const sw = worker(w);
  await sw.fire('install', {});
  await sw.fire('activate', {});
  await sw.fire('push', { data: { json: () => ({ title: 'x', body: 'y' }) } });
  assert.deepEqual(sw.shown, ['x']);
});
