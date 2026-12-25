// The one service worker of the app: notifications here, opening without internet in app_cache.js.
// Installing never waits for downloads, because switching notifications on waits for this worker.
importScripts('app_cache.js');
self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('push', (event) => {
  let data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch (_) {
    data = { body: event.data ? event.data.text() : '' };
  }
  const title = data.title || 'مربی هوشمند';
  event.waitUntil(
    self.registration.showNotification(title, {
      body: data.body || '',
      tag: data.tag || 'coach',
      renotify: true,
      dir: 'rtl',
      lang: 'fa',
      icon: 'icons/Icon-192.png',
      badge: 'icons/Icon-192.png',
      data: { url: data.url || './' },
    }),
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const scope = self.registration.scope;
  const url = new URL((event.notification.data && event.notification.data.url) || './', scope);
  const page = url.searchParams.get('open');
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((list) => {
      for (const c of list) {
        // Printable reports open in their own tab under api/; they cannot show a page of the app.
        if (!c.url.startsWith(scope) || c.url.startsWith(scope + 'api/') || !('focus' in c)) continue;
        if (page) c.postMessage({ open: page });
        return c.focus();
      }
      return self.clients.openWindow(url.href);
    }),
  );
});
